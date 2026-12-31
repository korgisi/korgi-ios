import Foundation
import os

public enum OfflineChatBucket: String, CaseIterable, Sendable, Codable {
    case pinned
    case today
    case thisWeek
    case thisMonth
    case older
}

public struct StoredChatSummaryRecord: Equatable, Sendable {
    public let serverURL: String
    public let chatId: String
    public let botId: String?
    public let bucket: OfflineChatBucket
    public let sortOrder: Int
    public let title: String
    public let modelId: String?
    public let pinnedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date
    public let unreadNotificationCount: Int
    public let waitingRunId: String?
    public let activeGoalStatus: String?

    public init(
        serverURL: String,
        chatId: String,
        botId: String? = nil,
        bucket: OfflineChatBucket,
        sortOrder: Int,
        title: String,
        modelId: String?,
        pinnedAt: Date?,
        createdAt: Date,
        updatedAt: Date,
        unreadNotificationCount: Int,
        waitingRunId: String?,
        activeGoalStatus: String? = nil
    ) {
        self.serverURL = serverURL
        self.chatId = chatId
        self.botId = botId
        self.bucket = bucket
        self.sortOrder = sortOrder
        self.title = title
        self.modelId = modelId
        self.pinnedAt = pinnedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.unreadNotificationCount = unreadNotificationCount
        self.waitingRunId = waitingRunId
        self.activeGoalStatus = activeGoalStatus
    }
}

public struct StoredChatDetailRecord: Equatable, Sendable {
    public let serverURL: String
    public let chatId: String
    public let title: String
    public let updatedAt: Date
    public let lastOpenedAt: Date
    public let payloadData: Data

    public init(
        serverURL: String,
        chatId: String,
        title: String,
        updatedAt: Date,
        lastOpenedAt: Date,
        payloadData: Data
    ) {
        self.serverURL = serverURL
        self.chatId = chatId
        self.title = title
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
        self.payloadData = payloadData
    }
}

public struct StoredBotRecord: Equatable, Sendable {
    public let serverURL: String
    public let botId: String
    public let chatId: String?
    public let sortOrder: Int
    public let name: String
    public let botDescription: String?
    public let persona: String?
    public let modelId: String?
    public let approvedMcpServerIds: [String]
    public let avatarEmoji: String?
    public let unreadNotificationCount: Int
    public let waitingRunId: String?
    public let activeGoalStatus: String?
    public let lastActivityAt: Date?
    public let createdAt: Date?
    public let updatedAt: Date?

    public init(
        serverURL: String,
        botId: String,
        chatId: String? = nil,
        sortOrder: Int,
        name: String,
        botDescription: String? = nil,
        persona: String?,
        modelId: String?,
        approvedMcpServerIds: [String] = [],
        avatarEmoji: String?,
        unreadNotificationCount: Int = 0,
        waitingRunId: String? = nil,
        activeGoalStatus: String? = nil,
        lastActivityAt: Date? = nil,
        createdAt: Date?,
        updatedAt: Date?
    ) {
        self.serverURL = serverURL
        self.botId = botId
        self.chatId = chatId
        self.sortOrder = sortOrder
        self.name = name
        self.botDescription = botDescription
        self.persona = persona
        self.modelId = modelId
        self.approvedMcpServerIds = approvedMcpServerIds
        self.avatarEmoji = avatarEmoji
        self.unreadNotificationCount = max(0, unreadNotificationCount)
        self.waitingRunId = waitingRunId
        self.activeGoalStatus = activeGoalStatus
        self.lastActivityAt = lastActivityAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// Persistence backend abstraction implemented by SwiftData (`KorgiPersistence`) in the app
/// and by `InMemoryOfflineCacheBackend` in unit tests.
public protocol OfflineCacheBackend: Sendable {
    func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws
    func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord]

    func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws
    func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord?
    func fetchChatDetailIDs(for serverURL: String) async throws -> [String]
    func deleteChat(chatId: String, for serverURL: String) async throws

    func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws
    func fetchBots(for serverURL: String) async throws -> [StoredBotRecord]

    func clearAll(for serverURL: String) async throws
    func clearEverything() async throws
}

/// Thread-safe in-memory backend for deterministic unit tests and SwiftUI previews.
public final class InMemoryOfflineCacheBackend: OfflineCacheBackend, Sendable {
    private struct State: Sendable {
        var summaries: [String: [StoredChatSummaryRecord]] = [:]
        var details: [String: [String: StoredChatDetailRecord]] = [:]
        var bots: [String: [StoredBotRecord]] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws {
        state.withLock { $0.summaries[serverURL] = records }
    }

    public func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord] {
        state.withLock {
            ($0.summaries[serverURL] ?? []).sorted { $0.sortOrder < $1.sortOrder }
        }
    }

    public func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws {
        state.withLock { state in
            var serverMap = state.details[record.serverURL] ?? [:]
            serverMap[record.chatId] = record
            let limit = max(0, maxCachedChats)
            if serverMap.count > limit {
                let sorted = serverMap.values.sorted { $0.lastOpenedAt > $1.lastOpenedAt }
                let keepIDs = Set(sorted.prefix(limit).map(\.chatId))
                serverMap = serverMap.filter { keepIDs.contains($0.key) }
            }
            state.details[record.serverURL] = serverMap
        }
    }

    public func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord? {
        state.withLock { $0.details[serverURL]?[chatId] }
    }

    public func fetchChatDetailIDs(for serverURL: String) async throws -> [String] {
        state.withLock { state in
            let records = state.details[serverURL]?.values.sorted { $0.lastOpenedAt > $1.lastOpenedAt } ?? []
            return records.map(\.chatId)
        }
    }

    public func deleteChat(chatId: String, for serverURL: String) async throws {
        state.withLock { state in
            state.details[serverURL]?.removeValue(forKey: chatId)
            state.summaries[serverURL]?.removeAll { $0.chatId == chatId }
        }
    }

    public func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws {
        state.withLock { $0.bots[serverURL] = records }
    }

    public func fetchBots(for serverURL: String) async throws -> [StoredBotRecord] {
        state.withLock {
            ($0.bots[serverURL] ?? []).sorted { $0.sortOrder < $1.sortOrder }
        }
    }

    public func clearAll(for serverURL: String) async throws {
        state.withLock { state in
            state.summaries.removeValue(forKey: serverURL)
            state.details.removeValue(forKey: serverURL)
            state.bots.removeValue(forKey: serverURL)
        }
    }

    public func clearEverything() async throws {
        state.withLock { $0 = State() }
    }
}
