import Foundation
import KorgiCore
import SwiftData

/// SwiftData-backed `OfflineCacheBackend` for iOS 17+ offline caching.
@ModelActor
public actor SwiftDataOfflineCacheBackend: OfflineCacheBackend {
    public static func makeModelContainer(
        inMemory: Bool = false,
        storeURL: URL? = nil
    ) throws -> ModelContainer {
        let schema = Schema([
            CachedChatSummary.self,
            CachedChatDetail.self,
            CachedBot.self,
        ])
        let configuration: ModelConfiguration
        if inMemory {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else if let storeURL {
            configuration = ModelConfiguration(schema: schema, url: storeURL)
        } else {
            configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        }
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    public static func makeStore(
        inMemory: Bool = false,
        storeURL: URL? = nil,
        maxCachedChats: Int = AppConstants.defaultMaxCachedChats,
        metadataStore: (any OfflineCacheMetadataStorage)? = nil
    ) throws -> OfflineCacheStore {
        let container = try makeModelContainer(inMemory: inMemory, storeURL: storeURL)
        let backend = SwiftDataOfflineCacheBackend(modelContainer: container)
        let resolvedMetadataStore = metadataStore ?? ((!inMemory && storeURL == nil) ? UserDefaultsOfflineCacheMetadataStore() : nil)
        return OfflineCacheStore(
            backend: backend,
            maxCachedChats: maxCachedChats,
            metadataStore: resolvedMetadataStore
        )
    }

    public func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws {
        let existingDescriptor = FetchDescriptor<CachedChatSummary>(
            predicate: #Predicate { $0.serverURL == serverURL }
        )
        for existing in try modelContext.fetch(existingDescriptor) {
            modelContext.delete(existing)
        }

        for record in records {
            let row = CachedChatSummary(
                serverURL: record.serverURL,
                chatId: record.chatId,
                botId: record.botId,
                bucket: record.bucket.rawValue,
                sortOrder: record.sortOrder,
                title: record.title,
                modelId: record.modelId,
                pinnedAt: record.pinnedAt,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt,
                unreadNotificationCount: record.unreadNotificationCount,
                waitingRunId: record.waitingRunId,
                activeGoalStatus: record.activeGoalStatus
            )
            modelContext.insert(row)
        }
        try modelContext.save()
    }

    public func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord] {
        let descriptor = FetchDescriptor<CachedChatSummary>(
            predicate: #Predicate { $0.serverURL == serverURL },
            sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map { row in
            StoredChatSummaryRecord(
                serverURL: row.serverURL,
                chatId: row.chatId,
                botId: row.botId,
                bucket: OfflineChatBucket(rawValue: row.bucket) ?? .older,
                sortOrder: row.sortOrder,
                title: row.title,
                modelId: row.modelId,
                pinnedAt: row.pinnedAt,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt,
                unreadNotificationCount: row.unreadNotificationCount,
                waitingRunId: row.waitingRunId,
                activeGoalStatus: row.activeGoalStatus
            )
        }
    }

    public func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws {
        let targetKey = "\(record.serverURL)::\(record.chatId)"
        let existingDescriptor = FetchDescriptor<CachedChatDetail>(
            predicate: #Predicate { $0.cacheKey == targetKey }
        )
        if let existing = try modelContext.fetch(existingDescriptor).first {
            existing.title = record.title
            existing.updatedAt = record.updatedAt
            existing.lastOpenedAt = record.lastOpenedAt
            existing.payloadData = record.payloadData
        } else {
            let row = CachedChatDetail(
                serverURL: record.serverURL,
                chatId: record.chatId,
                title: record.title,
                updatedAt: record.updatedAt,
                lastOpenedAt: record.lastOpenedAt,
                payloadData: record.payloadData
            )
            modelContext.insert(row)
        }

        let serverURL = record.serverURL
        let limit = max(0, maxCachedChats)
        let allDescriptor = FetchDescriptor<CachedChatDetail>(
            predicate: #Predicate { $0.serverURL == serverURL },
            sortBy: [SortDescriptor(\.lastOpenedAt, order: .reverse)]
        )
        let allRows = try modelContext.fetch(allDescriptor)
        if allRows.count > limit {
            for overflowRow in allRows.dropFirst(limit) {
                modelContext.delete(overflowRow)
            }
        }
        try modelContext.save()
    }

    public func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord? {
        let targetKey = "\(serverURL)::\(chatId)"
        let descriptor = FetchDescriptor<CachedChatDetail>(
            predicate: #Predicate { $0.cacheKey == targetKey }
        )
        guard let row = try modelContext.fetch(descriptor).first else {
            return nil
        }
        return StoredChatDetailRecord(
            serverURL: row.serverURL,
            chatId: row.chatId,
            title: row.title,
            updatedAt: row.updatedAt,
            lastOpenedAt: row.lastOpenedAt,
            payloadData: row.payloadData
        )
    }

    public func fetchChatDetailIDs(for serverURL: String) async throws -> [String] {
        let descriptor = FetchDescriptor<CachedChatDetail>(
            predicate: #Predicate { $0.serverURL == serverURL },
            sortBy: [SortDescriptor(\.lastOpenedAt, order: .reverse)]
        )
        return try modelContext.fetch(descriptor).map(\.chatId)
    }

    public func deleteChat(chatId: String, for serverURL: String) async throws {
        let targetKey = "\(serverURL)::\(chatId)"
        let detailDescriptor = FetchDescriptor<CachedChatDetail>(
            predicate: #Predicate { $0.cacheKey == targetKey }
        )
        for row in try modelContext.fetch(detailDescriptor) {
            modelContext.delete(row)
        }
        let summaryDescriptor = FetchDescriptor<CachedChatSummary>(
            predicate: #Predicate { $0.cacheKey == targetKey }
        )
        for row in try modelContext.fetch(summaryDescriptor) {
            modelContext.delete(row)
        }
        try modelContext.save()
    }

    public func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws {
        let existingDescriptor = FetchDescriptor<CachedBot>(
            predicate: #Predicate { $0.serverURL == serverURL }
        )
        for existing in try modelContext.fetch(existingDescriptor) {
            modelContext.delete(existing)
        }

        for record in records {
            let row = CachedBot(
                serverURL: record.serverURL,
                botId: record.botId,
                chatId: record.chatId,
                sortOrder: record.sortOrder,
                name: record.name,
                botDescription: record.botDescription,
                persona: record.persona,
                modelId: record.modelId,
                approvedMcpServerIds: record.approvedMcpServerIds,
                avatarEmoji: record.avatarEmoji,
                unreadNotificationCount: record.unreadNotificationCount,
                waitingRunId: record.waitingRunId,
                activeGoalStatus: record.activeGoalStatus,
                lastActivityAt: record.lastActivityAt,
                createdAt: record.createdAt,
                updatedAt: record.updatedAt
            )
            modelContext.insert(row)
        }
        try modelContext.save()
    }

    public func fetchBots(for serverURL: String) async throws -> [StoredBotRecord] {
        let descriptor = FetchDescriptor<CachedBot>(
            predicate: #Predicate { $0.serverURL == serverURL },
            sortBy: [SortDescriptor(\.sortOrder, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map { row in
            StoredBotRecord(
                serverURL: row.serverURL,
                botId: row.botId,
                chatId: row.chatId,
                sortOrder: row.sortOrder,
                name: row.name,
                botDescription: row.botDescription,
                persona: row.persona,
                modelId: row.modelId,
                approvedMcpServerIds: row.approvedMcpServerIds ?? [],
                avatarEmoji: row.avatarEmoji,
                unreadNotificationCount: row.unreadNotificationCount ?? 0,
                waitingRunId: row.waitingRunId,
                activeGoalStatus: row.activeGoalStatus,
                lastActivityAt: row.lastActivityAt,
                createdAt: row.createdAt,
                updatedAt: row.updatedAt
            )
        }
    }

    public func clearAll(for serverURL: String) async throws {
        for row in try modelContext.fetch(
            FetchDescriptor<CachedChatSummary>(predicate: #Predicate { $0.serverURL == serverURL })
        ) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(
            FetchDescriptor<CachedChatDetail>(predicate: #Predicate { $0.serverURL == serverURL })
        ) {
            modelContext.delete(row)
        }
        for row in try modelContext.fetch(
            FetchDescriptor<CachedBot>(predicate: #Predicate { $0.serverURL == serverURL })
        ) {
            modelContext.delete(row)
        }
        try modelContext.save()
    }

    public func clearEverything() async throws {
        try modelContext.delete(model: CachedChatSummary.self)
        try modelContext.delete(model: CachedChatDetail.self)
        try modelContext.delete(model: CachedBot.self)
        try modelContext.save()
    }
}
