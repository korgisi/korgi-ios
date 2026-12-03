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
}
