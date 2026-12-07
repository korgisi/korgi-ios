import Foundation

public struct UploadedFile: Equatable, Hashable, Sendable, Codable {
    public let key: String
    public let url: String
    public let name: String
    public let contentType: String

    public init(key: String, url: String, name: String, contentType: String) {
        self.key = key
        self.url = url
        self.name = name
        self.contentType = contentType
    }
}

public struct SignedUrl: Equatable, Hashable, Sendable, Codable {
    public let url: String

    public init(url: String) {
        self.url = url
    }
}

public enum DeviceEnvironment: Equatable, Hashable, Sendable, Codable {
    case sandbox
    case production
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "sandbox": self = .sandbox
        case "production": self = .production
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .sandbox: "sandbox"
        case .production: "production"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct Device: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let platform: String
    public let environment: DeviceEnvironment
    public let locale: String?
    public let hasEncryptionKey: Bool
    public let createdAt: Date
    public let lastSeenAt: Date

    public init(
        id: String,
        platform: String = "ios",
        environment: DeviceEnvironment,
        locale: String?,
        hasEncryptionKey: Bool = false,
        createdAt: Date,
        lastSeenAt: Date
    ) {
        self.id = id
        self.platform = platform
        self.environment = environment
        self.locale = locale
        self.hasEncryptionKey = hasEncryptionKey
        self.createdAt = createdAt
        self.lastSeenAt = lastSeenAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.platform = try container.decode(String.self, forKey: .platform)
        self.environment = try container.decode(DeviceEnvironment.self, forKey: .environment)
        self.locale = try container.decodeIfPresent(String.self, forKey: .locale)
        self.hasEncryptionKey = try container.decodeIfPresent(Bool.self, forKey: .hasEncryptionKey) ?? false
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.lastSeenAt = try container.decode(Date.self, forKey: .lastSeenAt)
    }
}

public struct RegisterDeviceRequest: Equatable, Hashable, Sendable, Codable {
    public let token: String
    public let platform: String
    public let environment: DeviceEnvironment
    public let locale: String?
    public let encryptionKey: String?

    public init(
        token: String,
        platform: String = "ios",
        environment: DeviceEnvironment,
        locale: String? = nil,
        encryptionKey: String? = nil
    ) {
        self.token = token
        self.platform = platform
        self.environment = environment
        self.locale = locale
        self.encryptionKey = encryptionKey
    }
}

public struct UnregisterDeviceRequest: Equatable, Hashable, Sendable, Codable {
    public let token: String

    public init(token: String) {
        self.token = token
    }
}

public enum NotificationKind: Equatable, Hashable, Sendable, Codable {
    case scheduledFollowUpCompleted
    case scheduledFollowUpFailed
    case goalCompleted
    case goalPaused
    case routineCompleted
    case routineFailed
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "scheduled_follow_up_completed": self = .scheduledFollowUpCompleted
        case "scheduled_follow_up_failed": self = .scheduledFollowUpFailed
        case "goal_completed": self = .goalCompleted
        case "goal_paused": self = .goalPaused
        case "routine_completed": self = .routineCompleted
        case "routine_failed": self = .routineFailed
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .scheduledFollowUpCompleted: "scheduled_follow_up_completed"
        case .scheduledFollowUpFailed: "scheduled_follow_up_failed"
        case .goalCompleted: "goal_completed"
        case .goalPaused: "goal_paused"
        case .routineCompleted: "routine_completed"
        case .routineFailed: "routine_failed"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct NotificationDTO: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String
    public let kind: NotificationKind
    public let title: String
    public let body: String?
    public let readAt: Date?
    public let createdAt: Date

    public init(
        id: String,
        chatId: String,
        kind: NotificationKind,
        title: String,
        body: String?,
        readAt: Date?,
        createdAt: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.kind = kind
        self.title = title
        self.body = body
        self.readAt = readAt
        self.createdAt = createdAt
    }
}

public struct MarkNotificationsReadRequest: Equatable, Hashable, Sendable, Codable {
    public let ids: [String]

    public init(ids: [String]) {
        self.ids = ids
    }
}
