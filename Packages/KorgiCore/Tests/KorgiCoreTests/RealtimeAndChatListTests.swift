import Foundation
import KorgiCore
import os
import Testing

@Suite("Realtime Events & Chat List Filtering Tests")
struct RealtimeAndChatListTests {
    @Test("RealtimeEvent decodes chat.updated, bot.updated, goal.updated, notification.created, run.status, and unknown events")
    func realtimeEventDecoding() {
        let chatFrame = SSEFrame(event: "chat.updated", data: #"{"chatId":"c-123"}"#)
        #expect(RealtimeEvent.decode(from: chatFrame) == .chatUpdated(chatId: "c-123"))

        let botFrame = SSEFrame(event: "bot.updated", data: #"{"botId":"b-7"}"#)
        #expect(RealtimeEvent.decode(from: botFrame) == .botUpdated(botId: "b-7"))

        let goalFrame = SSEFrame(
            event: "goal.updated",
            data: #"{"chatId":"c-1","goalId":"g-2","status":"completed"}"#
        )
        #expect(
            RealtimeEvent.decode(from: goalFrame)
                == .goalUpdated(chatId: "c-1", goalId: "g-2", status: "completed")
        )

        let goalWithoutStatusFrame = SSEFrame(event: "goal.updated", data: #"{"chatId":"c-1","goalId":"g-2"}"#)
        #expect(
            RealtimeEvent.decode(from: goalWithoutStatusFrame)
                == .goalUpdated(chatId: "c-1", goalId: "g-2", status: nil)
        )

        let runFrame = SSEFrame(
            event: "run.status",
            data: #"{"runId":"r-9","chatId":"c-1","status":"waiting_input","stopReason":"question"}"#
        )
        #expect(
            RealtimeEvent.decode(from: runFrame)
                == .runStatus(runId: "r-9", chatId: "c-1", status: .waitingInput, stopReason: "question")
        )

        let notifFrame = SSEFrame(
            event: "notification.created",
            data: """
            {"notification":{"id":"n-1","chatId":"c-1","kind":"scheduled_follow_up_completed","title":"Done","body":"All set","readAt":null,"createdAt":"2026-12-03T10:00:00Z"}}
            """
        )
        if case .notificationCreated(let notif) = RealtimeEvent.decode(from: notifFrame) {
            #expect(notif?.id == "n-1")
            #expect(notif?.title == "Done")
            #expect(notif?.isUnread == true)
        } else {
            Issue.record("Expected notificationCreated")
        }

        let unknownFrame = SSEFrame(event: "future.event", data: #"{"k":"v"}"#)
        if case .unknown(let name, let data) = RealtimeEvent.decode(from: unknownFrame) {
            #expect(name == "future.event")
            #expect(data["k"]?.stringValue == "v")
        } else {
            Issue.record("Expected unknown event")
        }
    }

    @Test("SSEByteParser ignores : keepalive comments on /api/v1/events and decodes subsequent events")
    func realtimeKeepaliveIgnored() {
        var parser = SSEByteParser()
        let wire = """
        : keepalive

        : keepalive

        event: chat.updated
        data: {"chatId":"c-42"}

        : keepalive

        event: goal.updated
        data: {"goalId":"g-1","chatId":"c-42","status":"paused"}

        """
        let frames = parser.feed(Data(wire.utf8)) + parser.finish()
        let events = frames.compactMap(RealtimeEvent.decode(from:))
        #expect(events == [
            .chatUpdated(chatId: "c-42"),
            .goalUpdated(chatId: "c-42", goalId: "g-1", status: "paused"),
        ])
    }

    @Test("RealtimeBackoffPolicy doubles from 1s to 30s cap and resets after success")
    func backoffExponentialSchedule() {
        var policy = RealtimeBackoffPolicy(initialDelaySeconds: 1.0, maxDelaySeconds: 30.0, multiplier: 2.0)
        let delays = (0..<7).map { _ in policy.nextDelay() }
        #expect(delays == [1.0, 2.0, 4.0, 8.0, 16.0, 30.0, 30.0])

        policy.reset()
        #expect(policy.nextDelay() == 1.0)
        #expect(policy.nextDelay() == 2.0)
    }

    @Test("RealtimeEventLoop reconnects with exponential backoff and triggers full reconciliation on reconnect")
    func realtimeLoopReconnectsAndReconciles() async {
        final class LoopProbe: Sendable {
            let attempt = OSAllocatedUnfairLock<Int>(initialState: 0)
            let recordedDelays = OSAllocatedUnfairLock<[Double]>(initialState: [])
            let recordedEvents = OSAllocatedUnfairLock<[RealtimeEvent]>(initialState: [])
            let reconnectCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        }

        let probe = LoopProbe()
        let loop = RealtimeEventLoop(
            backoff: RealtimeBackoffPolicy(initialDelaySeconds: 1.0, maxDelaySeconds: 30.0, multiplier: 2.0),
            sleep: { seconds in
                probe.recordedDelays.withLock { $0.append(seconds) }
            }
        )

        let task = Task {
            await loop.run(
                connect: {
                    let current = probe.attempt.withLock { count -> Int in
                        count += 1
                        return count
                    }
                    switch current {
                    case 1:
                        return AsyncThrowingStream { continuation in
                            continuation.yield(.chatUpdated(chatId: "c-1"))
                            continuation.finish(throwing: URLError(.networkConnectionLost))
                        }
                    case 2:
                        throw KorgiAPIError.transport(.notConnectedToInternet, description: "offline")
                    case 3:
                        return AsyncThrowingStream { continuation in
                            continuation.yield(.goalUpdated(chatId: "c-1", goalId: "g-1", status: "completed"))
                            continuation.finish()
                        }
                    default:
                        throw KorgiAPIError.unauthorized(ErrorBody(code: .unauthorized, message: "expired"))
                    }
                },
                onEvent: { event in
                    probe.recordedEvents.withLock { $0.append(event) }
                },
                onReconnect: {
                    probe.reconnectCount.withLock { $0 += 1 }
                }
            )
        }

        await task.value

        #expect(probe.recordedEvents.withLock { $0 } == [
            .chatUpdated(chatId: "c-1"),
            .goalUpdated(chatId: "c-1", goalId: "g-1", status: "completed"),
        ])
        // After attempt 1 fails: 1s. After attempt 2 fails: 2s. Attempt 3 succeeds (resets backoff),
        // then closes EOF -> 1s before attempt 4 which returns 401 and stops immediately.
        #expect(probe.recordedDelays.withLock { $0 } == [1.0, 2.0, 1.0])
        // Reconcile fired once on attempt 3 (reconnecting after drops on attempts 1 & 2).
        #expect(probe.reconnectCount.withLock { $0 } == 1)
    }

    @Test("RealtimeEventLoop stops immediately on 426 app_outdated without backoff retry")
    func realtimeLoopStopsOnAppOutdated() async {
        final class Counter: Sendable {
            let sleeps = OSAllocatedUnfairLock<Int>(initialState: 0)
            let attempts = OSAllocatedUnfairLock<Int>(initialState: 0)
        }
        let counter = Counter()
        let loop = RealtimeEventLoop(
            sleep: { _ in counter.sleeps.withLock { $0 += 1 } }
        )

        await loop.run(
            connect: {
                counter.attempts.withLock { $0 += 1 }
                throw KorgiAPIError.appOutdated(
                    minVersion: "2.0.0",
                    body: ErrorBody(code: .appOutdated, message: "Update required")
                )
            },
            onEvent: { _ in },
            onReconnect: {}
        )

        #expect(counter.attempts.withLock { $0 } == 1)
        #expect(counter.sleeps.withLock { $0 } == 0)
    }

    @Test("ChatList filters by search query, botId, and excludes incognito chats")
    func chatListFiltering() {
        let now = Date()
        let list = ChatList(
            pinned: [
                ChatListItem(
                    id: "c1",
                    title: "SwiftUI Architecture",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: now,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0,
                    botId: "bot-arch",
                    botName: "Architect",
                    botAvatar: "🏛️"
                )
            ],
            today: [
                ChatListItem(
                    id: "c2",
                    title: "Grocery List",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 1
                ),
                ChatListItem(
                    id: "c3",
                    title: "Hidden Incognito",
                    modelId: nil,
                    isIncognito: true,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0
                ),
            ]
        )

        #expect(list.filtered(query: "arch").pinned.map(\.id) == ["c1"])
        #expect(list.filtered(query: "arch").today.isEmpty)
        #expect(list.filtered(query: "", botId: "bot-arch").allItems.map(\.id) == ["c1"])
        #expect(list.filtered(query: "", regularOnly: true).allItems.map(\.id) == ["c2"])

        let updated = list.updatingItem(id: "c2") {
            $0.updating(unreadNotificationCount: 0, activeGoalStatus: .some("active"))
        }
        #expect(updated.today.first?.unreadNotificationCount == 0)
        #expect(updated.today.first?.activeGoalStatus == "active")
    }

    @Test("ChatList preserves pinned, today, thisWeek, thisMonth, and older date-group presentation")
    func chatListDateGroupPresentation() {
        let now = Date()
        func item(id: String, title: String, pinned: Bool = false, daysAgo: Double = 0) -> ChatListItem {
            let date = now.addingTimeInterval(-daysAgo * 86_400)
            return ChatListItem(
                id: id,
                title: title,
                modelId: nil,
                isIncognito: false,
                pinnedAt: pinned ? date : nil,
                createdAt: date,
                updatedAt: date,
                unreadNotificationCount: 0
            )
        }

        let list = ChatList(
            pinned: [item(id: "p1", title: "Pinned Topic", pinned: true, daysAgo: 20)],
            today: [item(id: "t1", title: "Today Topic", daysAgo: 0)],
            thisWeek: [item(id: "w1", title: "This Week Topic", daysAgo: 3)],
            thisMonth: [item(id: "m1", title: "This Month Topic", daysAgo: 14)],
            older: [item(id: "o1", title: "Older Topic", daysAgo: 45)]
        )

        #expect(!list.isEmpty)
        #expect(list.allItems.map(\.id) == ["p1", "t1", "w1", "m1", "o1"])

        let filtered = list.filtered(query: "Topic")
        #expect(filtered.pinned.map(\.id) == ["p1"])
        #expect(filtered.today.map(\.id) == ["t1"])
        #expect(filtered.thisWeek.map(\.id) == ["w1"])
        #expect(filtered.thisMonth.map(\.id) == ["m1"])
        #expect(filtered.older.map(\.id) == ["o1"])

        let monthOnly = list.filtered(query: "Month")
        #expect(monthOnly.pinned.isEmpty)
        #expect(monthOnly.today.isEmpty)
        #expect(monthOnly.thisWeek.isEmpty)
        #expect(monthOnly.thisMonth.map(\.id) == ["m1"])
        #expect(monthOnly.older.isEmpty)
        #expect(!monthOnly.isEmpty)

        #expect(list.filtered(query: "NoSuchChat").isEmpty)
    }

    @Test("ChatList.togglingPin moves items smoothly between pinned and recency buckets")
    func chatListTogglingPin() {
        let now = Date()
        let todayItem = ChatListItem(
            id: "t1",
            title: "Today Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0
        )
        let oldPinnedItem = ChatListItem(
            id: "p1",
            title: "Old Pinned Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: now.addingTimeInterval(-3600),
            createdAt: now.addingTimeInterval(-45 * 86_400),
            updatedAt: now.addingTimeInterval(-45 * 86_400),
            unreadNotificationCount: 0
        )
        let list = ChatList(pinned: [oldPinnedItem], today: [todayItem])

        let afterPin = list.togglingPin(for: todayItem, now: now)
        #expect(afterPin.pinned.map(\.id) == ["t1", "p1"])
        #expect(afterPin.pinned.first?.isPinned == true)
        #expect(afterPin.today.isEmpty)

        let afterUnpin = afterPin.togglingPin(for: oldPinnedItem, now: now)
        #expect(afterUnpin.pinned.map(\.id) == ["t1"])
        #expect(afterUnpin.older.map(\.id) == ["p1"])
        #expect(afterUnpin.older.first?.isPinned == false)

        // Surgical rollback/update ignores missing IDs and preserves other items' latest metadata.
        let renamedToday = afterUnpin.updatingItem(id: "t1") { $0.updating(title: "Renamed Chat") }
        let revertedMissing = renamedToday.settingPinnedAt(forChatId: "deleted-id", pinnedAt: now, now: now)
        #expect(revertedMissing == renamedToday)
        let revertedT1 = renamedToday.settingPinnedAt(forChatId: "t1", pinnedAt: nil, now: now)
        #expect(revertedT1.today.first?.title == "Renamed Chat")
        #expect(revertedT1.today.first?.isPinned == false)
    }

    @Test("ChatList.removingChat and inserting maintain recency buckets and deduplicate")
    func chatListRemoveAndInsert() {
        let now = Date()
        let olderDate = now.addingTimeInterval(-45 * 86_400)
        let todayItem = ChatListItem(
            id: "c1",
            title: "Today Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0
        )
        let olderItem = ChatListItem(
            id: "c2",
            title: "Older Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: olderDate,
            updatedAt: olderDate,
            unreadNotificationCount: 0
        )
        let summary = ChatSummary(
            id: "c3",
            title: "Branched Chat",
            modelId: "~deepseek/deepseek-flash-latest",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now.addingTimeInterval(10),
            updatedAt: now.addingTimeInterval(10)
        )

        let base = ChatList(today: [todayItem], older: [olderItem])
        let withoutC1 = base.removingChat(id: "c1")
        #expect(withoutC1.today.isEmpty)
        #expect(withoutC1.older.map(\.id) == ["c2"])

        let withBranch = base.inserting(ChatListItem.from(summary), now: now)
        #expect(withBranch.today.map(\.id) == ["c3", "c1"])
        #expect(withBranch.older.map(\.id) == ["c2"])

        let restored = withoutC1.inserting(todayItem, now: now)
        #expect(restored.today.map(\.id) == ["c1"])
    }
}
