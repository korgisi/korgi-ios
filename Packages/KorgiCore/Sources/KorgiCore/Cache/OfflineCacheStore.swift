import Foundation
import os

/// Errors thrown by `OfflineCacheStore` when cached rows are blocked by durable quarantine
/// (after an incomplete purge) or owned by a different user account.
public enum OfflineCacheError: Error, Equatable, Sendable {
    case quarantined
    case accountMismatch
}

/// Non-secret durable quarantine and account-ownership metadata for `OfflineCacheStore`.
public struct OfflineCacheMetadata: Codable, Equatable, Sendable {
    public var quarantinedServers: Set<String>
    public var isEverythingQuarantined: Bool
    public var accountOwnersByServer: [String: String]

    public init(
        quarantinedServers: Set<String> = [],
        isEverythingQuarantined: Bool = false,
        accountOwnersByServer: [String: String] = [:]
    ) {
        self.quarantinedServers = quarantinedServers
        self.isEverythingQuarantined = isEverythingQuarantined
        self.accountOwnersByServer = accountOwnersByServer
    }
}

public protocol OfflineCacheMetadataStorage: Sendable {
    func load() -> OfflineCacheMetadata
    func save(_ metadata: OfflineCacheMetadata)
}

/// Persists non-secret offline-cache quarantine flags and opaque `serverURL -> userId` ownership in `UserDefaults`.
public final class UserDefaultsOfflineCacheMetadataStore: OfflineCacheMetadataStorage, @unchecked Sendable {
    private static let quarantinedServersKey = "si.korgi.offline_cache.quarantined_servers"
    private static let quarantinedEverythingKey = "si.korgi.offline_cache.quarantined_everything"
    private static let accountOwnersKey = "si.korgi.offline_cache.account_owners"

    private let defaults: UserDefaults
    private let lock = OSAllocatedUnfairLock()

    public init(suiteName: String? = AppConstants.resolvedAppGroupIdentifier()) {
        if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
            self.defaults = suite
        } else {
            self.defaults = .standard
        }
    }

    public func load() -> OfflineCacheMetadata {
        lock.withLock {
            let savedServers = defaults.stringArray(forKey: Self.quarantinedServersKey) ?? []
            let isAll = defaults.bool(forKey: Self.quarantinedEverythingKey)
            let rawOwners = defaults.dictionary(forKey: Self.accountOwnersKey) ?? [:]
            var owners: [String: String] = [:]
            for (key, value) in rawOwners {
                if let userId = value as? String, !userId.isEmpty {
                    owners[key] = userId
                }
            }
            return OfflineCacheMetadata(
                quarantinedServers: Set(savedServers),
                isEverythingQuarantined: isAll,
                accountOwnersByServer: owners
            )
        }
    }

    public func save(_ metadata: OfflineCacheMetadata) {
        lock.withLock {
            defaults.set(Array(metadata.quarantinedServers).sorted(), forKey: Self.quarantinedServersKey)
            defaults.set(metadata.isEverythingQuarantined, forKey: Self.quarantinedEverythingKey)
            defaults.set(metadata.accountOwnersByServer, forKey: Self.accountOwnersKey)
        }
    }
}

/// Offline cache coordinator for instant launch and read-only offline viewing.
///
/// Hard invariants enforced before anything reaches the backing store:
/// - Incognito chats are **never** written to disk (and any pre-existing record for that id is removed).
/// - Signed file URLs are stripped by `SignedURLSanitizer` before encoding to disk.
/// - Only the last `maxCachedChats` opened non-incognito chats are kept per server.
/// - Quarantine flags and non-secret account owner bindings survive app relaunch via `metadataStore`,
///   and blocked reads throw `OfflineCacheError` so cleanup callers never mistake quarantine for an empty cache.
public actor OfflineCacheStore {
    private let backend: any OfflineCacheBackend
    private let maxCachedChats: Int
    private let metadataStore: (any OfflineCacheMetadataStorage)?
    private var quarantinedServers: Set<String>
    private var isEverythingQuarantined: Bool
    /// Non-secret mapping of normalized `serverURL -> opaque userId` owning cached rows on disk.
    private var accountOwnersByServer: [String: String]
    /// In-memory mapping of normalized `serverURL -> opaque userId` currently authenticated.
    private var activeAccountsByServer: [String: String] = [:]
    /// Per-server monotonic counter preventing stale async purges from overwriting newer bindings.
    private var bindGenerationByServer: [String: UInt64] = [:]

    public init(
        backend: any OfflineCacheBackend = InMemoryOfflineCacheBackend(),
        maxCachedChats: Int = AppConstants.defaultMaxCachedChats,
        metadataStore: (any OfflineCacheMetadataStorage)? = nil
    ) {
        self.backend = backend
        self.maxCachedChats = max(0, maxCachedChats)
        self.metadataStore = metadataStore
        if let loaded = metadataStore?.load() {
            self.quarantinedServers = loaded.quarantinedServers
            self.isEverythingQuarantined = loaded.isEverythingQuarantined
            self.accountOwnersByServer = loaded.accountOwnersByServer
        } else {
            self.quarantinedServers = []
            self.isEverythingQuarantined = false
            self.accountOwnersByServer = [:]
        }
    }

    public func isQuarantined(for serverURL: ServerURL) -> Bool {
        isQuarantined(serverKey: serverURL.absoluteString)
    }

    // MARK: - Account Binding

    /// Binds `serverURL`'s cache access to the authenticated `userId`, quarantining and purging any
    /// rows owned by a different user (or unowned rows when `forcePurgeIfUnowned` is `true`).
    public func bindAccount(
        userId: String?,
        previousUserId: String? = nil,
        forcePurgeIfUnowned: Bool = false,
        for serverURL: ServerURL
    ) async {
        let serverKey = serverURL.absoluteString
        let generation = advanceBindGeneration(for: serverKey)
        let normalizedUser = Self.normalizeUserId(userId)
        let normalizedPrev = Self.normalizeUserId(previousUserId)
        let previousOwner = accountOwnersByServer[serverKey] ?? normalizedPrev

        guard let normalizedUser else {
            activeAccountsByServer.removeValue(forKey: serverKey)
            return
        }

        activeAccountsByServer[serverKey] = normalizedUser

        let needsAccountPurge: Bool
        if let previousOwner {
            needsAccountPurge = (previousOwner != normalizedUser)
        } else {
            needsAccountPurge = forcePurgeIfUnowned
        }

        if needsAccountPurge {
            quarantinedServers.insert(serverKey)
            persistMetadata()
            do {
                try await backend.clearAll(for: serverKey)
                guard bindGenerationByServer[serverKey] == generation else { return }
                quarantinedServers.remove(serverKey)
                accountOwnersByServer[serverKey] = normalizedUser
                persistMetadata()
            } catch {
                // Keep `serverKey` durably quarantined and keep `accountOwnersByServer[serverKey]`
                // unchanged until a subsequent purge succeeds.
            }
            return
        }

        if accountOwnersByServer[serverKey] != normalizedUser && !isQuarantined(serverKey: serverKey) {
            accountOwnersByServer[serverKey] = normalizedUser
            persistMetadata()
        }

        if quarantinedServers.contains(serverKey) && !isEverythingQuarantined {
            do {
                try await backend.clearAll(for: serverKey)
                guard bindGenerationByServer[serverKey] == generation else { return }
                quarantinedServers.remove(serverKey)
                accountOwnersByServer[serverKey] = normalizedUser
                persistMetadata()
            } catch {
                // Remain durably quarantined until backend recovery succeeds.
            }
        }
    }

    /// Clears the in-memory active account binding for `serverURL` when a session signs out or expires.
    public func unbindAccount(for serverURL: ServerURL) {
        let serverKey = serverURL.absoluteString
        _ = advanceBindGeneration(for: serverKey)
        activeAccountsByServer.removeValue(forKey: serverKey)
    }

    /// Retries a previously failed global `clearEverything()` purge without running inside scoped writes.
    @discardableResult
    public func retryGlobalPurgeIfNeeded() async -> Bool {
        guard isEverythingQuarantined else { return true }
        do {
            try await backend.clearEverything()
            isEverythingQuarantined = false
            quarantinedServers.removeAll()
            accountOwnersByServer.removeAll()
            persistMetadata()
            return true
        } catch {
            return false
        }
    }

    // MARK: - Chat List

    public func saveChatList(_ chatList: ChatList, for serverURL: ServerURL) async throws {
        let serverKey = serverURL.absoluteString
        try prepareScopedWrite(serverKey: serverKey)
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
        recordOwnerAfterWriteIfBound(serverKey: serverKey)
    }

    public func loadChatList(for serverURL: ServerURL) async throws -> ChatList {
        let serverKey = serverURL.absoluteString
        try ensureReadable(serverKey: serverKey)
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
        try prepareScopedWrite(serverKey: serverKey)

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
        recordOwnerAfterWriteIfBound(serverKey: serverKey)
        return true
    }

    public func loadChatDetail(id: String, for serverURL: ServerURL) async throws -> ChatDetail? {
        let serverKey = serverURL.absoluteString
        try ensureReadable(serverKey: serverKey)
        guard let record = try await backend.fetchChatDetail(chatId: id, for: serverKey) else {
            return nil
        }
        return try KorgiCoding.makeDecoder().decode(ChatDetail.self, from: record.payloadData)
    }

    public func rawChatDetailPayload(id: String, for serverURL: ServerURL) async throws -> Data? {
        let serverKey = serverURL.absoluteString
        try ensureReadable(serverKey: serverKey)
        return try await backend.fetchChatDetail(chatId: id, for: serverKey)?.payloadData
    }

    public func cachedChatDetailIDs(for serverURL: ServerURL) async throws -> [String] {
        let serverKey = serverURL.absoluteString
        try ensureReadable(serverKey: serverKey)
        return try await backend.fetchChatDetailIDs(for: serverKey)
    }

    public func deleteChat(id: String, for serverURL: ServerURL) async throws {
        try await backend.deleteChat(chatId: id, for: serverURL.absoluteString)
    }

    // MARK: - Bots List

    public func saveBots(_ bots: [BotSummary], for serverURL: ServerURL) async throws {
        let serverKey = serverURL.absoluteString
        try prepareScopedWrite(serverKey: serverKey)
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
                approvedMcpServerIds: bot.approvedMcpServerIds,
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
        recordOwnerAfterWriteIfBound(serverKey: serverKey)
    }

    public func loadBots(for serverURL: ServerURL) async throws -> [BotSummary] {
        let serverKey = serverURL.absoluteString
        try ensureReadable(serverKey: serverKey)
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
                approvedMcpServerIds: row.approvedMcpServerIds,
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
        let generation = advanceBindGeneration(for: serverKey)
        activeAccountsByServer.removeValue(forKey: serverKey)
        quarantinedServers.insert(serverKey)
        persistMetadata()
        try await backend.clearAll(for: serverKey)
        guard bindGenerationByServer[serverKey] == generation else { return }
        quarantinedServers.remove(serverKey)
        accountOwnersByServer.removeValue(forKey: serverKey)
        persistMetadata()
    }

    public func clearEverything() async throws {
        for key in Array(bindGenerationByServer.keys) {
            _ = advanceBindGeneration(for: key)
        }
        activeAccountsByServer.removeAll()
        isEverythingQuarantined = true
        persistMetadata()
        try await backend.clearEverything()
        isEverythingQuarantined = false
        quarantinedServers.removeAll()
        accountOwnersByServer.removeAll()
        persistMetadata()
    }

    // MARK: - Internal Quarantine & Account Guards

    private func advanceBindGeneration(for serverKey: String) -> UInt64 {
        let next = (bindGenerationByServer[serverKey] ?? 0) &+ 1
        bindGenerationByServer[serverKey] = next
        return next
    }

    private func isQuarantined(serverKey: String) -> Bool {
        isEverythingQuarantined || quarantinedServers.contains(serverKey)
    }

    private func hasAccountMismatch(serverKey: String) -> Bool {
        guard let owner = accountOwnersByServer[serverKey] else { return false }
        return activeAccountsByServer[serverKey] != owner
    }

    private func ensureReadable(serverKey: String) throws {
        if isQuarantined(serverKey: serverKey) {
            throw OfflineCacheError.quarantined
        }
        if hasAccountMismatch(serverKey: serverKey) {
            throw OfflineCacheError.accountMismatch
        }
    }

    /// Guards server-scoped writes strictly: refuses writes while quarantined or account-mismatched
    /// instead of running bulk deletes from a single-item write path.
    private func prepareScopedWrite(serverKey: String) throws {
        try ensureReadable(serverKey: serverKey)
    }

    private func recordOwnerAfterWriteIfBound(serverKey: String) {
        guard let active = activeAccountsByServer[serverKey] else { return }
        if accountOwnersByServer[serverKey] != active {
            accountOwnersByServer[serverKey] = active
            persistMetadata()
        }
    }

    private func persistMetadata() {
        guard let metadataStore else { return }
        metadataStore.save(
            OfflineCacheMetadata(
                quarantinedServers: quarantinedServers,
                isEverythingQuarantined: isEverythingQuarantined,
                accountOwnersByServer: accountOwnersByServer
            )
        )
    }

    private static func normalizeUserId(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}
