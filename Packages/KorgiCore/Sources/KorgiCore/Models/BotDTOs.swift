import Foundation

/// Forward-compatible summary of a user-created Korgi bot used for directory and offline caching.
public struct BotSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let persona: String?
    public let modelId: String?
    public let avatarEmoji: String?
    public let createdAt: Date?
    public let updatedAt: Date?

    public init(
        id: String,
        name: String,
        persona: String? = nil,
        modelId: String? = nil,
        avatarEmoji: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.persona = persona
        self.modelId = modelId
        self.avatarEmoji = avatarEmoji
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
