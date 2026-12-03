import Foundation

/// User-created Korgi bot returned by `/api/v1/bots`.
public struct BotSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let avatar: String?
    public let persona: String?
    public let defaultModelId: String?
    public let createdAt: Date?
    public let updatedAt: Date?

    /// Backwards-friendly aliases for UI layers.
    public var avatarEmoji: String? { avatar }
    public var modelId: String? { defaultModelId }

    public init(
        id: String,
        name: String,
        description: String? = nil,
        avatar: String? = nil,
        persona: String? = nil,
        defaultModelId: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.avatar = avatar
        self.persona = persona
        self.defaultModelId = defaultModelId
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(
        id: String,
        name: String,
        persona: String?,
        modelId: String?,
        avatarEmoji: String? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.init(
            id: id,
            name: name,
            description: nil,
            avatar: avatarEmoji,
            persona: persona,
            defaultModelId: modelId,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
