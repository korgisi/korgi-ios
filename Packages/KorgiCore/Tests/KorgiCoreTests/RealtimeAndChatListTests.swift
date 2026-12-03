import Foundation
import KorgiCore
import Testing

@Suite("Realtime Events & Chat List Filtering Tests")
struct RealtimeAndChatListTests {
    @Test("RealtimeEvent decodes chat.updated, bot.updated, goal.updated, notification.created, run.status, and unknown events")
    func realtimeEventDecoding() {
        let chatFrame = SSEFrame(event: "chat.updated", data: #"{"chatId":"c-123"}"#)
        #expect(RealtimeEvent.decode(from: chatFrame) == .chatUpdated(chatId: "c-123"))

        let botFrame = SSEFrame(event: "bot.updated", data: #"{"botId":"b-7"}"#)
        #expect(RealtimeEvent.decode(from: botFrame) == .botUpdated(botId: "b-7"))

        let goalFrame = SSEFrame(event: "goal.updated", data: #"{"chatId":"c-1","goalId":"g-2"}"#)
        #expect(RealtimeEvent.decode(from: goalFrame) == .goalUpdated(chatId: "c-1", goalId: "g-2"))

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
}
