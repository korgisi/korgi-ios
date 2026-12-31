import Foundation
import SwiftData

@Model
public final class CachedChatSummary {
    @Attribute(.unique) public var cacheKey: String
    public var serverURL: String
    public var chatId: String
    public var botId: String?
    public var bucket: String
    public var sortOrder: Int
    public var title: String
    public var modelId: String?
    public var pinnedAt: Date?
    public var createdAt: Date
    public var updatedAt: Date
    public var unreadNotificationCount: Int
    public var waitingRunId: String?
    public var activeGoalStatus: String?

    public init(
        serverURL: String,
        chatId: String,
        botId: String? = nil,
        bucket: String,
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
        self.cacheKey = "\(serverURL)::\(chatId)"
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

@Model
public final class CachedChatDetail {
    @Attribute(.unique) public var cacheKey: String
    public var serverURL: String
    public var chatId: String
    public var title: String
    public var updatedAt: Date
    public var lastOpenedAt: Date
    public var payloadData: Data

    public init(
        serverURL: String,
        chatId: String,
        title: String,
        updatedAt: Date,
        lastOpenedAt: Date,
        payloadData: Data
    ) {
        self.cacheKey = "\(serverURL)::\(chatId)"
        self.serverURL = serverURL
        self.chatId = chatId
        self.title = title
        self.updatedAt = updatedAt
        self.lastOpenedAt = lastOpenedAt
        self.payloadData = payloadData
    }
}

@Model
public final class CachedBot {
    @Attribute(.unique) public var cacheKey: String
    public var serverURL: String
    public var botId: String
    public var chatId: String?
    public var sortOrder: Int
    public var name: String
    public var botDescription: String?
    public var persona: String?
    public var modelId: String?
    public var approvedMcpServerIds: [String]?
    public var avatarEmoji: String?
    public var unreadNotificationCount: Int?
    public var waitingRunId: String?
    public var activeGoalStatus: String?
    public var lastActivityAt: Date?
    public var createdAt: Date?
    public var updatedAt: Date?

    public init(
        serverURL: String,
        botId: String,
        chatId: String? = nil,
        sortOrder: Int,
        name: String,
        botDescription: String? = nil,
        persona: String?,
        modelId: String?,
        approvedMcpServerIds: [String]? = nil,
        avatarEmoji: String?,
        unreadNotificationCount: Int? = nil,
        waitingRunId: String? = nil,
        activeGoalStatus: String? = nil,
        lastActivityAt: Date? = nil,
        createdAt: Date?,
        updatedAt: Date?
    ) {
        self.cacheKey = "\(serverURL)::\(botId)"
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
        self.unreadNotificationCount = unreadNotificationCount
        self.waitingRunId = waitingRunId
        self.activeGoalStatus = activeGoalStatus
        self.lastActivityAt = lastActivityAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
