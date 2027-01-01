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

    @Test("Quarantine survives relaunch, blocks cross-account reads, throws distinguishable error, and avoids global wipe on scoped save")
    func durableQuarantineAccountBindingAndScopedWriteIsolation() async throws {
        let suiteName = "si.korgi.tests.offline_cache.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let metadataStore = UserDefaultsOfflineCacheMetadataStore(suiteName: suiteName)

        let inner = InMemoryOfflineCacheBackend()
        let flaky = FallibleOfflineCacheBackend(wrapping: inner)
        let serverA = try ServerURL(rawValue: "https://a.example.com")
        let serverB = try ServerURL(rawValue: "https://b.example.com")

        // 1. User 1 populates server A
        let store1 = OfflineCacheStore(backend: flaky, metadataStore: metadataStore)
        await store1.bindAccount(userId: "user-1", forcePurgeIfUnowned: true, for: serverA)
        try await store1.saveChatList(ChatList(today: [makeChatItem(id: "c-u1", title: "User 1 Chat")]), for: serverA)
        try await store1.saveChatDetail(makeChatDetail(id: "c-u1", title: "User 1 Chat"), for: serverA)
        try await store1.saveBots(
            [BotSummary(id: "b-u1", name: "User 1 Bot", approvedMcpServerIds: ["srv-1", "srv-2"])],
            for: serverA
        )
        let cachedBots = try await store1.loadBots(for: serverA)
        #expect(cachedBots.first?.approvedMcpServerIds == ["srv-1", "srv-2"])

        // 2. Sign-out purge fails -> serverA is durably quarantined across relaunches and throws OfflineCacheError.quarantined
        await flaky.setFailClearAll(true)
        await store1.unbindAccount(for: serverA)
        await #expect(throws: TestBackendFailure.simulatedPurgeError) {
            try await store1.clearAll(for: serverA)
        }
        #expect(await store1.isQuarantined(for: serverA))
        await #expect(throws: OfflineCacheError.quarantined) {
            _ = try await store1.loadChatList(for: serverA)
        }
        await #expect(throws: OfflineCacheError.quarantined) {
            _ = try await store1.cachedChatDetailIDs(for: serverA)
        }

        // Simulate app relaunch with a fresh OfflineCacheStore backed by the same disk rows + metadataStore
        let relaunchedStore = OfflineCacheStore(
            backend: flaky,
            metadataStore: UserDefaultsOfflineCacheMetadataStore(suiteName: suiteName)
        )
        #expect(await relaunchedStore.isQuarantined(for: serverA))
        await #expect(throws: OfflineCacheError.quarantined) {
            _ = try await relaunchedStore.loadChatList(for: serverA)
        }
        await #expect(throws: OfflineCacheError.quarantined) {
            _ = try await relaunchedStore.loadChatDetail(id: "c-u1", for: serverA)
        }

        // User 2 signs in while purge still fails -> stays quarantined and never sees User 1's rows
        await relaunchedStore.bindAccount(userId: "user-2", previousUserId: "user-1", forcePurgeIfUnowned: true, for: serverA)
        await #expect(throws: OfflineCacheError.quarantined) {
            _ = try await relaunchedStore.loadBots(for: serverA)
        }

        // Backend recovers -> User 2 re-binds / writes cleanly and User 1's rows are gone
        await flaky.setFailClearAll(false)
        await relaunchedStore.bindAccount(userId: "user-2", forcePurgeIfUnowned: true, for: serverA)
        #expect(!(await relaunchedStore.isQuarantined(for: serverA)))
        #expect(try await relaunchedStore.loadChatList(for: serverA).today.isEmpty)
        #expect(try await relaunchedStore.loadChatDetail(id: "c-u1", for: serverA) == nil)

        // 3. Global clearEverything failure must NOT trigger a global wipe during a scoped save on serverB
        try await relaunchedStore.saveChatList(ChatList(today: [makeChatItem(id: "c-a2", title: "A2")]), for: serverA)
        await flaky.setFailClearEverything(true)
        await #expect(throws: TestBackendFailure.simulatedPurgeError) {
            try await relaunchedStore.clearEverything()
        }
        await flaky.setFailClearEverything(false)

        let clearEverythingCallsBeforeScopedSave = await flaky.clearEverythingCallCount()
        await #expect(throws: OfflineCacheError.quarantined) {
            try await relaunchedStore.saveChatList(ChatList(today: [makeChatItem(id: "c-b1", title: "B1")]), for: serverB)
        }
        #expect(await flaky.clearEverythingCallCount() == clearEverythingCallsBeforeScopedSave)
        // Server A's underlying rows were NOT silently wiped by a scoped serverB save
        #expect(try await inner.fetchChatSummaries(for: serverA.absoluteString).map(\.chatId) == ["c-a2"])

        // Explicit global purge recovery clears global quarantine cleanly
        #expect(await relaunchedStore.retryGlobalPurgeIfNeeded())
        #expect(try await inner.fetchChatSummaries(for: serverA.absoluteString).isEmpty)
    }

    @Test("Overlapping bindAccount purges do not let an older purge overwrite a newer owner, and quarantined scoped writes never call clearAll")
    func overlappingBindGenerationAndNoBulkPurgeOnScopedWrites() async throws {
        let server = try ServerURL(rawValue: "https://race.example.com")
        let inner = InMemoryOfflineCacheBackend()
        let backend = CoordinatedOfflineCacheBackend(wrapping: inner)
        let store = OfflineCacheStore(backend: backend)

        await store.bindAccount(userId: "user-A", forcePurgeIfUnowned: true, for: server)
        try await store.saveChatList(ChatList(today: [makeChatItem(id: "c-a", title: "A")]), for: server)

        // Scoped write while quarantined throws OfflineCacheError.quarantined without invoking clearAll
        await backend.setFailClearAll(true)
        await #expect(throws: TestBackendFailure.simulatedPurgeError) {
            try await store.clearAll(for: server)
        }
        await backend.setFailClearAll(false)
        let clearAllBeforeScopedWrite = await backend.clearAllCallCount()
        await #expect(throws: OfflineCacheError.quarantined) {
            try await store.saveChatList(ChatList(today: [makeChatItem(id: "c-x", title: "X")]), for: server)
        }
        #expect(await backend.clearAllCallCount() == clearAllBeforeScopedWrite)

        // Recover to owner user-A, then race bindAccount(user-B) [suspended in clearAll] against bindAccount(user-C)
        await store.bindAccount(userId: "user-A", forcePurgeIfUnowned: true, for: server)
        await backend.suspendNextClearAll(true)
        let bindB = Task {
            await store.bindAccount(userId: "user-B", forcePurgeIfUnowned: true, for: server)
        }
        await backend.waitUntilFirstClearAllStarted()

        let bindC = Task {
            await store.bindAccount(userId: "user-C", forcePurgeIfUnowned: true, for: server)
        }
        await bindC.value
        await backend.releaseSuspendedClearAll()
        await bindB.value

        // user-C bound last, so user-C must still own the server and never get overwritten by user-B's late completion
        #expect(!(await store.isQuarantined(for: server)))
        try await store.saveChatList(ChatList(today: [makeChatItem(id: "c-c", title: "C")]), for: server)
        #expect(try await store.loadChatList(for: server).today.map(\.id) == ["c-c"])
    }
}

private actor CoordinatedOfflineCacheBackend: OfflineCacheBackend {
    private let inner: InMemoryOfflineCacheBackend
    private var failClearAll = false
    private var suspendFirstClearAll = false
    private var clearAllCalls = 0
    private var startedWaiters: [CheckedContinuation<Void, Never>] = []
    private var releaseWaiters: [CheckedContinuation<Void, Never>] = []
    private var clearAllStarted = false

    init(wrapping inner: InMemoryOfflineCacheBackend) {
        self.inner = inner
    }

    func setFailClearAll(_ value: Bool) { failClearAll = value }
    func suspendNextClearAll(_ value: Bool) {
        suspendFirstClearAll = value
        clearAllStarted = false
    }
    func clearAllCallCount() -> Int { clearAllCalls }

    func waitUntilFirstClearAllStarted() async {
        if clearAllStarted { return }
        await withCheckedContinuation { continuation in
            startedWaiters.append(continuation)
        }
    }

    func releaseSuspendedClearAll() {
        for waiter in releaseWaiters {
            waiter.resume()
        }
        releaseWaiters.removeAll()
    }

    func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws {
        try await inner.replaceChatSummaries(records, for: serverURL)
    }

    func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord] {
        try await inner.fetchChatSummaries(for: serverURL)
    }

    func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws {
        try await inner.upsertChatDetail(record, maxCachedChats: maxCachedChats)
    }

    func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord? {
        try await inner.fetchChatDetail(chatId: chatId, for: serverURL)
    }

    func fetchChatDetailIDs(for serverURL: String) async throws -> [String] {
        try await inner.fetchChatDetailIDs(for: serverURL)
    }

    func deleteChat(chatId: String, for serverURL: String) async throws {
        try await inner.deleteChat(chatId: chatId, for: serverURL)
    }

    func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws {
        try await inner.replaceBots(records, for: serverURL)
    }

    func fetchBots(for serverURL: String) async throws -> [StoredBotRecord] {
        try await inner.fetchBots(for: serverURL)
    }

    func clearAll(for serverURL: String) async throws {
        clearAllCalls += 1
        if failClearAll {
            throw TestBackendFailure.simulatedPurgeError
        }
        if suspendFirstClearAll {
            suspendFirstClearAll = false
            clearAllStarted = true
            for waiter in startedWaiters {
                waiter.resume()
            }
            startedWaiters.removeAll()
            await withCheckedContinuation { continuation in
                releaseWaiters.append(continuation)
            }
        }
        try await inner.clearAll(for: serverURL)
    }

    func clearEverything() async throws {
        try await inner.clearEverything()
    }
}

private enum TestBackendFailure: Error, Equatable {
    case simulatedPurgeError
}

private actor FallibleOfflineCacheBackend: OfflineCacheBackend {
    private let inner: InMemoryOfflineCacheBackend
    private var failClearAll = false
    private var failClearEverything = false
    private var clearEverythingCalls = 0

    init(wrapping inner: InMemoryOfflineCacheBackend) {
        self.inner = inner
    }

    func setFailClearAll(_ value: Bool) {
        failClearAll = value
    }

    func setFailClearEverything(_ value: Bool) {
        failClearEverything = value
    }

    func clearEverythingCallCount() -> Int {
        clearEverythingCalls
    }

    func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws {
        try await inner.replaceChatSummaries(records, for: serverURL)
    }

    func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord] {
        try await inner.fetchChatSummaries(for: serverURL)
    }

    func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws {
        try await inner.upsertChatDetail(record, maxCachedChats: maxCachedChats)
    }

    func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord? {
        try await inner.fetchChatDetail(chatId: chatId, for: serverURL)
    }

    func fetchChatDetailIDs(for serverURL: String) async throws -> [String] {
        try await inner.fetchChatDetailIDs(for: serverURL)
    }

    func deleteChat(chatId: String, for serverURL: String) async throws {
        try await inner.deleteChat(chatId: chatId, for: serverURL)
    }

    func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws {
        try await inner.replaceBots(records, for: serverURL)
    }

    func fetchBots(for serverURL: String) async throws -> [StoredBotRecord] {
        try await inner.fetchBots(for: serverURL)
    }

    func clearAll(for serverURL: String) async throws {
        if failClearAll {
            throw TestBackendFailure.simulatedPurgeError
        }
        try await inner.clearAll(for: serverURL)
    }

    func clearEverything() async throws {
        clearEverythingCalls += 1
        if failClearEverything {
            throw TestBackendFailure.simulatedPurgeError
        }
        try await inner.clearEverything()
    }
}
