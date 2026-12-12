import Foundation

/// Offline cache coordinator for instant launch and read-only offline viewing.
///
/// Hard invariants enforced before anything reaches the backing store:
/// - Incognito chats are **never** written to disk (and any pre-existing record for that id is removed).
/// - Signed file URLs are stripped by `SignedURLSanitizer` before encoding to disk.
/// - Only the last `maxCachedChats` opened non-incognito chats are kept per server.
public actor OfflineCacheStore {
    private let backend: any OfflineCacheBackend
    private let maxCachedChats: Int
    private var quarantinedServers: Set<String> = []
    private var isEverythingQuarantined = false

    public init(
        backend: any OfflineCacheBackend = InMemoryOfflineCacheBackend(),
        maxCachedChats: Int = AppConstants.defaultMaxCachedChats
    ) {
        self.backend = backend
        self.maxCachedChats = max(0, maxCachedChats)
    }

    // MARK: - Chat List

    public func saveChatList(_ chatList: ChatList, for serverURL: ServerURL) async throws {
        let serverKey = serverURL.absoluteString
        try await ensurePurgedIfQuarantined(serverKey: serverKey)
        let buckets: [(OfflineChatBucket, [ChatListItem])] = [
            (.pinned, chatList.pinned),
            (.today, chatList.today),
            (.thisWeek, chatList.thisWeek),
            (.thisMonth, chatList.thisMonth),
            (.older, chatList.older),
        ]

        var records: [StoredChatSummaryRecord] = []
        var seenIds: Set<String> = []

        for (bucket, items) in buckets {
            for (index, item) in items.enumerated() where !item.isIncognito {
                guard seenIds.insert(item.id).inserted else { continue }
                records.append(
                    StoredChatSummaryRecord(
                        serverURL: serverKey,
                        chatId: item.id,
                        botId: item.botId,
                        bucket: bucket,
                        sortOrder: index,
                        title: item.title,
                        modelId: item.modelId,
                        pinnedAt: item.pinnedAt,
                        createdAt: item.createdAt,
                        updatedAt: item.updatedAt,
                        unreadNotificationCount: item.unreadNotificationCount,
                        waitingRunId: item.waitingRunId,
                        activeGoalStatus: item.activeGoalStatus
                    )
                )
            }
        }

        try await backend.replaceChatSummaries(records, for: serverKey)
    }

    public func loadChatList(for serverURL: ServerURL) async throws -> ChatList {
        let serverKey = serverURL.absoluteString
        if isQuarantined(serverKey: serverKey) {
            return ChatList()
        }
        let records = try await backend.fetchChatSummaries(for: serverKey)

        var pinned: [ChatListItem] = []
        var today: [ChatListItem] = []
        var thisWeek: [ChatListItem] = []
        var thisMonth: [ChatListItem] = []
        var older: [ChatListItem] = []

        for row in records {
            let item = ChatListItem(
                id: row.chatId,
                title: row.title,
                modelId: row.modelId,
                isIncognito: false,
                pinnedAt: row.pinnedAt,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt,
                unreadNotificationCount: row.unreadNotificationCount,
                waitingRunId: row.waitingRunId,
                botId: row.botId,
                activeGoalStatus: row.activeGoalStatus
            )
            switch row.bucket {
            case .pinned: pinned.append(item)
            case .today: today.append(item)
            case .thisWeek: thisWeek.append(item)
            case .thisMonth: thisMonth.append(item)
            case .older: older.append(item)
            }
        }

        return ChatList(
            pinned: pinned,
            today: today,
            thisWeek: thisWeek,
            thisMonth: thisMonth,
            older: older
        )
    }

    // MARK: - Chat Details (Last N Non-Incognito Chats)

    /// Saves a sanitized non-incognito chat detail. Returns `false` if skipped because the chat is incognito.
    @discardableResult
    public func saveChatDetail(
        _ chat: ChatDetail,
        for serverURL: ServerURL,
        openedAt: Date = Date()
    ) async throws -> Bool {
        let serverKey = serverURL.absoluteString
        try await ensurePurgedIfQuarantined(serverKey: serverKey)

        if chat.isIncognito {
            try await backend.deleteChat(chatId: chat.id, for: serverKey)
            return false
        }

        let sanitized = SignedURLSanitizer.sanitize(chat)
        let payloadData = try KorgiCoding.makeEncoder().encode(sanitized)

        let record = StoredChatDetailRecord(
            serverURL: serverKey,
            chatId: sanitized.id,
            title: sanitized.title,
            updatedAt: sanitized.updatedAt,
            lastOpenedAt: openedAt,
            payloadData: payloadData
        )
        try await backend.upsertChatDetail(record, maxCachedChats: maxCachedChats)
        return true
    }

    public func loadChatDetail(id: String, for serverURL: ServerURL) async throws -> ChatDetail? {
        let serverKey = serverURL.absoluteString
        if isQuarantined(serverKey: serverKey) {
            return nil
        }
        guard let record = try await backend.fetchChatDetail(chatId: id, for: serverKey) else {
            return nil
        }
        return try KorgiCoding.makeDecoder().decode(ChatDetail.self, from: record.payloadData)
    }

    public func rawChatDetailPayload(id: String, for serverURL: ServerURL) async throws -> Data? {
        let serverKey = serverURL.absoluteString
        if isQuarantined(serverKey: serverKey) {
            return nil
        }
        return try await backend.fetchChatDetail(chatId: id, for: serverKey)?.payloadData
    }

    public func cachedChatDetailIDs(for serverURL: ServerURL) async throws -> [String] {
        let serverKey = serverURL.absoluteString
        if isQuarantined(serverKey: serverKey) {
            return []
        }
        return try await backend.fetchChatDetailIDs(for: serverKey)
    }

    public func deleteChat(id: String, for serverURL: ServerURL) async throws {
        try await backend.deleteChat(chatId: id, for: serverURL.absoluteString)
    }

    // MARK: - Bots List

    public func saveBots(_ bots: [BotSummary], for serverURL: ServerURL) async throws {
        let serverKey = serverURL.absoluteString
        try await ensurePurgedIfQuarantined(serverKey: serverKey)
        let records = bots.enumerated().map { index, bot in
            StoredBotRecord(
                serverURL: serverKey,
                botId: bot.id,
                chatId: bot.chatId,
                sortOrder: index,
                name: bot.name,
                botDescription: bot.description,
                persona: bot.persona,
                modelId: bot.defaultModelId,
                avatarEmoji: bot.avatar,
                unreadNotificationCount: bot.unreadNotificationCount,
                waitingRunId: bot.waitingRunId,
                activeGoalStatus: bot.activeGoalStatus,
                lastActivityAt: bot.lastActivityAt,
                createdAt: bot.createdAt,
                updatedAt: bot.updatedAt
            )
        }
        try await backend.replaceBots(records, for: serverKey)
    }

    public func loadBots(for serverURL: ServerURL) async throws -> [BotSummary] {
        let serverKey = serverURL.absoluteString
        if isQuarantined(serverKey: serverKey) {
            return []
        }
        let records = try await backend.fetchBots(for: serverKey)
        return records.map { row in
            BotSummary(
                id: row.botId,
                chatId: row.chatId,
                name: row.name,
                description: row.botDescription,
                avatar: row.avatarEmoji,
                persona: row.persona,
                defaultModelId: row.modelId,
                unreadNotificationCount: row.unreadNotificationCount,
                waitingRunId: row.waitingRunId,
                activeGoalStatus: row.activeGoalStatus,
                lastActivityAt: row.lastActivityAt,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt
            )
        }
    }

    // MARK: - Purge

    public func clearAll(for serverURL: ServerURL) async throws {
        let serverKey = serverURL.absoluteString
        quarantinedServers.insert(serverKey)
        try await backend.clearAll(for: serverKey)
        quarantinedServers.remove(serverKey)
    }

    public func clearEverything() async throws {
        isEverythingQuarantined = true
        try await backend.clearEverything()
        isEverythingQuarantined = false
        quarantinedServers.removeAll()
    }

    private func isQuarantined(serverKey: String) -> Bool {
        isEverythingQuarantined || quarantinedServers.contains(serverKey)
    }

    private func ensurePurgedIfQuarantined(serverKey: String) async throws {
        if isEverythingQuarantined {
            try await backend.clearEverything()
            isEverythingQuarantined = false
            quarantinedServers.removeAll()
        } else if quarantinedServers.contains(serverKey) {
            try await backend.clearAll(for: serverKey)
            quarantinedServers.remove(serverKey)
        }
    }
}
