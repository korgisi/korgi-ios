import Foundation
import KorgiCore
import Testing

@Suite("Offline Cache Invariant Tests")
struct OfflineCacheTests {
    private let baseDate = Date(timeIntervalSince1970: 1_763_317_345)

    private func makeChatItem(id: String, title: String, isIncognito: Bool = false) -> ChatListItem {
        ChatListItem(
            id: id,
            title: title,
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: isIncognito,
            pinnedAt: nil,
            createdAt: baseDate,
            updatedAt: baseDate,
            unreadNotificationCount: 0,
            waitingRunId: nil
        )
    }

    private func makeChatDetail(
        id: String,
        title: String,
        isIncognito: Bool = false,
        messages: [ChatMessage] = []
    ) -> ChatDetail {
        ChatDetail(
            id: id,
            title: title,
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: isIncognito,
            pinnedAt: nil,
            createdAt: baseDate,
            updatedAt: baseDate,
            messages: messages
        )
    }

    @Test("Caches chat list buckets and excludes incognito chats")
    func cachesChatListExcludingIncognito() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let server = try ServerURL(rawValue: "https://korgi.example.com")

        let list = ChatList(
            pinned: [makeChatItem(id: "c-pin", title: "Pinned")],
            today: [
                makeChatItem(id: "c-today", title: "Today"),
                makeChatItem(id: "c-secret", title: "Incognito", isIncognito: true),
            ],
            thisWeek: [makeChatItem(id: "c-week", title: "This Week")],
            thisMonth: [makeChatItem(id: "c-month", title: "This Month")],
            older: [makeChatItem(id: "c-old", title: "Older")]
        )

        try await store.saveChatList(list, for: server)
        let loaded = try await store.loadChatList(for: server)

        #expect(loaded.pinned.map(\.id) == ["c-pin"])
        #expect(loaded.today.map(\.id) == ["c-today"])
        #expect(loaded.thisWeek.map(\.id) == ["c-week"])
        #expect(loaded.thisMonth.map(\.id) == ["c-month"])
        #expect(loaded.older.map(\.id) == ["c-old"])
    }

    @Test("Caches bots list scoped per server")
    func cachesBotsListPerServer() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let serverA = try ServerURL(rawValue: "https://a.example.com")
        let serverB = try ServerURL(rawValue: "https://b.example.com")

        let botsA = [
            BotSummary(id: "b1", name: "Researcher", persona: "Deep dives", modelId: "openai/gpt-5"),
            BotSummary(id: "b2", name: "Editor", persona: "Concise"),
        ]
        try await store.saveBots(botsA, for: serverA)

        #expect(try await store.loadBots(for: serverA) == botsA)
        #expect(try await store.loadBots(for: serverB).isEmpty)
    }

    @Test("Never persists incognito chat details")
    func neverPersistsIncognitoChat() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let server = try ServerURL(rawValue: "https://korgi.example.com")

        let incognito = makeChatDetail(
            id: "incognito-1",
            title: "Private",
            isIncognito: true,
            messages: [
                ChatMessage(id: "m1", role: .user, parts: [.text(.init(text: "Top secret"))])
            ]
        )

        let saved = try await store.saveChatDetail(incognito, for: server)
        #expect(!saved)
        #expect(try await store.loadChatDetail(id: "incognito-1", for: server) == nil)
        #expect(try await store.cachedChatDetailIDs(for: server).isEmpty)
    }

    @Test("Strips all signed file URLs before writing chat details to disk")
    func stripsSignedFileURLs() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let server = try ServerURL(rawValue: "https://korgi.example.com")

        let signedS3URL = "https://silo.local:9000/korgi/uploads/doc.pdf?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Signature=supersecret123"
        let signedGenericURL = "https://cdn.example.com/file.png?Expires=1800000000&Signature=abc987"

        let chat = makeChatDetail(
            id: "chat-files",
            title: "Files",
            messages: [
                ChatMessage(
                    id: "m1",
                    role: .user,
                    parts: [
                        .text(.init(text: "See attached")),
                        .file(.init(
                            key: "uploads/doc.pdf",
                            url: signedS3URL,
                            mediaType: "application/pdf",
                            contentType: "application/pdf",
                            filename: "doc.pdf",
                            extra: ["signedUrl": .string(signedGenericURL)]
                        )),
                        .data(.init(
                            type: "data-file-preview",
                            id: "fp-1",
                            data: .object([
                                "key": .string("generated/chart.png"),
                                "url": .string(signedGenericURL),
                                "signed_url": .string(signedS3URL),
                            ])
                        )),
                    ],
                    metadata: [
                        "files": .array([
                            .object([
                                "key": .string("generated/chart.png"),
                                "url": .string(signedS3URL),
                            ])
                        ])
                    ]
                )
            ]
        )

        let saved = try await store.saveChatDetail(chat, for: server)
        #expect(saved)

        let rawData = try #require(try await store.rawChatDetailPayload(id: "chat-files", for: server))
        let rawJSON = try #require(String(data: rawData, encoding: .utf8))
        #expect(!rawJSON.contains("X-Amz-Signature"))
        #expect(!rawJSON.contains("supersecret123"))
        #expect(!rawJSON.contains("Signature=abc987"))
        #expect(rawJSON.contains("uploads/doc.pdf"))
        #expect(rawJSON.contains("generated/chart.png"))

        let loaded = try #require(try await store.loadChatDetail(id: "chat-files", for: server))
        guard case .file(let cachedFile) = loaded.messages[0].parts[1] else {
            Issue.record("Expected cached file part")
            return
        }
        #expect(cachedFile.key == "uploads/doc.pdf")
        #expect(cachedFile.url == nil)
        #expect(cachedFile.extra["signedUrl"] == nil)
    }

    @Test("Preserves opaque S3 keys stored in file.url across offline cache round-trip")
    func preservesOpaqueStorageKeyInFileURL() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let server = try ServerURL(rawValue: "https://korgi.example.com")

        let chat = makeChatDetail(
            id: "chat-opaque-keys",
            title: "Opaque Keys",
            messages: [
                ChatMessage(
                    id: "m1",
                    role: .user,
                    parts: [
                        .file(.uploadReference(
                            key: "uploads/abc-123",
                            mediaType: "image/jpeg",
                            filename: "photo.jpg"
                        ))
                    ]
                ),
                ChatMessage(
                    id: "m2",
                    role: .assistant,
                    parts: [
                        .file(.init(
                            url: "generated/report-456",
                            mediaType: "application/pdf",
                            filename: "report.pdf"
                        ))
                    ]
                ),
            ]
        )

        let saved = try await store.saveChatDetail(chat, for: server)
        #expect(saved)

        let loaded = try #require(try await store.loadChatDetail(id: "chat-opaque-keys", for: server))
        let userFiles = ChatFileAttachment.extract(from: loaded.messages[0].parts)
        let assistantFiles = ChatFileAttachment.extract(from: loaded.messages[1].parts)
        #expect(userFiles.first?.storageKey == "uploads/abc-123")
        #expect(assistantFiles.first?.storageKey == "generated/report-456")
    }

    @Test("Keeps only the last N opened non-incognito chats per server")
    func evictsOldestOpenedChats() async throws {
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend(), maxCachedChats: 2)
        let server = try ServerURL(rawValue: "https://korgi.example.com")

        try await store.saveChatDetail(makeChatDetail(id: "c1", title: "One"), for: server, openedAt: baseDate.addingTimeInterval(10))
        try await store.saveChatDetail(makeChatDetail(id: "c2", title: "Two"), for: server, openedAt: baseDate.addingTimeInterval(20))
        try await store.saveChatDetail(makeChatDetail(id: "c3", title: "Three"), for: server, openedAt: baseDate.addingTimeInterval(30))

        #expect(try await store.cachedChatDetailIDs(for: server) == ["c3", "c2"])
        #expect(try await store.loadChatDetail(id: "c1", for: server) == nil)
        #expect(try await store.loadChatDetail(id: "c2", for: server) != nil)
        #expect(try await store.loadChatDetail(id: "c3", for: server) != nil)
    }
}
