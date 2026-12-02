import Foundation
import KorgiCore
import KorgiPersistence
import Testing

@Suite("SwiftData Offline Cache Integration Tests")
struct SwiftDataOfflineCacheTests {
    @Test("SwiftData persists chat list, bots, and last N chats without incognito or signed URLs")
    func swiftDataRoundTripAndInvariants() async throws {
        let store = try SwiftDataOfflineCacheBackend.makeStore(inMemory: true, maxCachedChats: 2)
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let now = Date(timeIntervalSince1970: 1_763_317_345)

        let chatList = ChatList(
            pinned: [
                ChatListItem(
                    id: "chat-pinned",
                    title: "Pinned",
                    modelId: "anthropic/claude-sonnet-4",
                    isIncognito: false,
                    pinnedAt: now,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 1,
                    waitingRunId: nil
                )
            ],
            today: [
                ChatListItem(
                    id: "chat-incognito",
                    title: "Secret",
                    modelId: nil,
                    isIncognito: true,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0,
                    waitingRunId: nil
                )
            ]
        )
        try await store.saveChatList(chatList, for: serverURL)
        let loadedList = try await store.loadChatList(for: serverURL)
        #expect(loadedList.pinned.map(\.id) == ["chat-pinned"])
        #expect(loadedList.today.isEmpty)

        let bots = [BotSummary(id: "bot-1", name: "Researcher", persona: "Thorough")]
        try await store.saveBots(bots, for: serverURL)
        #expect(try await store.loadBots(for: serverURL) == bots)

        let signedURL = "https://s3.example.com/bucket/uploads/abc?X-Amz-Signature=deadbeef&X-Amz-Expires=3600"
        let detail = ChatDetail(
            id: "chat-1",
            title: "With File",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(
                    id: "msg-1",
                    role: .user,
                    parts: [
                        .file(.init(key: "uploads/abc", url: signedURL, contentType: "image/png", name: "pic.png"))
                    ]
                )
            ]
        )
        let saved = try await store.saveChatDetail(detail, for: serverURL, openedAt: now)
        #expect(saved)

        let raw = try await store.rawChatDetailPayload(id: "chat-1", for: serverURL)
        let rawString = try #require(raw.flatMap { String(data: $0, encoding: .utf8) })
        #expect(!rawString.contains("X-Amz-Signature"))
        #expect(rawString.contains("uploads/abc"))
    }
}
