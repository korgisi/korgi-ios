import Foundation

/// Validation limits mirroring the Korgi server's `/api/v1/bots` OpenAPI schema.
public enum BotLimits {
    public static let minNameChars: Int = 1
    public static let maxNameChars: Int = 80
    public static let maxDescriptionChars: Int = 500
    public static let maxAvatarChars: Int = 64
    public static let maxPersonaChars: Int = UserSettingsLimits.maxPersonaChars
}

/// User-created Korgi bot returned by `/api/v1/bots`.
public struct BotSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String?
    public let name: String
    public let description: String?
    public let avatar: String?
    public let persona: String?
    public let defaultModelId: String?
    public let approvedMcpServerIds: [String]
    public let unreadNotificationCount: Int
    public let waitingRunId: String?
    public let activeGoalStatus: String?
    public let lastActivityAt: Date?
    public let createdAt: Date?
    public let updatedAt: Date?

    /// Backwards-friendly aliases for UI layers.
    public var avatarEmoji: String? { avatar }
    public var modelId: String? { defaultModelId }

    public var activeGoalStatusEnum: GoalStatus? {
        guard let raw = activeGoalStatus?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        return GoalStatus(rawValue: raw)
    }

    public init(
        id: String,
        chatId: String? = nil,
        name: String,
        description: String? = nil,
        avatar: String? = nil,
        persona: String? = nil,
        defaultModelId: String? = nil,
        approvedMcpServerIds: [String] = [],
        unreadNotificationCount: Int = 0,
        waitingRunId: String? = nil,
        activeGoalStatus: String? = nil,
        lastActivityAt: Date? = nil,
        createdAt: Date? = nil,
        updatedAt: Date? = nil
    ) {
        self.id = id
        let trimmedChatId = chatId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.chatId = (trimmedChatId?.isEmpty == false) ? trimmedChatId : nil
        self.name = name
        self.description = description
        self.avatar = avatar
        self.persona = persona
        self.defaultModelId = defaultModelId
        self.approvedMcpServerIds = approvedMcpServerIds
        self.unreadNotificationCount = max(0, unreadNotificationCount)
        self.waitingRunId = waitingRunId
        self.activeGoalStatus = activeGoalStatus
        self.lastActivityAt = lastActivityAt ?? updatedAt ?? createdAt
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
            chatId: nil,
            name: name,
            description: nil,
            avatar: avatarEmoji,
            persona: persona,
            defaultModelId: modelId,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case chatId
        case name
        case description
        case avatar
        case persona
        case defaultModelId
        case approvedMcpServerIds
        case unreadNotificationCount
        case waitingRunId
        case activeGoalStatus
        case lastActivityAt
        case createdAt
        case updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedId = try container.decode(String.self, forKey: .id)
        let decodedChatId = try container.decodeIfPresent(String.self, forKey: .chatId)
        let decodedCreatedAt = try container.decodeIfPresent(Date.self, forKey: .createdAt)
        let decodedUpdatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt)
        let decodedLastActivity = try container.decodeIfPresent(Date.self, forKey: .lastActivityAt)

        self.id = decodedId
        let trimmedChatId = decodedChatId?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.chatId = (trimmedChatId?.isEmpty == false) ? trimmedChatId : nil
        self.name = try container.decode(String.self, forKey: .name)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.avatar = try container.decodeIfPresent(String.self, forKey: .avatar)
        self.persona = try container.decodeIfPresent(String.self, forKey: .persona)
        self.defaultModelId = try container.decodeIfPresent(String.self, forKey: .defaultModelId)
        self.approvedMcpServerIds = try container.decodeIfPresent([String].self, forKey: .approvedMcpServerIds) ?? []
        self.unreadNotificationCount = max(
            0,
            try container.decodeIfPresent(Int.self, forKey: .unreadNotificationCount) ?? 0
        )
        self.waitingRunId = try container.decodeIfPresent(String.self, forKey: .waitingRunId)
        self.activeGoalStatus = try container.decodeIfPresent(String.self, forKey: .activeGoalStatus)
        self.lastActivityAt = decodedLastActivity ?? decodedUpdatedAt ?? decodedCreatedAt
        self.createdAt = decodedCreatedAt
        self.updatedAt = decodedUpdatedAt
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(chatId, forKey: .chatId)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(avatar, forKey: .avatar)
        try container.encodeIfPresent(persona, forKey: .persona)
        try container.encodeIfPresent(defaultModelId, forKey: .defaultModelId)
        try container.encode(approvedMcpServerIds, forKey: .approvedMcpServerIds)
        try container.encode(unreadNotificationCount, forKey: .unreadNotificationCount)
        try container.encodeIfPresent(waitingRunId, forKey: .waitingRunId)
        try container.encodeIfPresent(activeGoalStatus, forKey: .activeGoalStatus)
        try container.encodeIfPresent(lastActivityAt ?? updatedAt ?? createdAt, forKey: .lastActivityAt)
        try container.encodeIfPresent(createdAt, forKey: .createdAt)
        try container.encodeIfPresent(updatedAt, forKey: .updatedAt)
    }

    public func updating(
        unreadNotificationCount: Int? = nil,
        waitingRunId: String?? = nil,
        activeGoalStatus: String?? = nil,
        lastActivityAt: Date? = nil
    ) -> BotSummary {
        BotSummary(
            id: id,
            chatId: chatId,
            name: name,
            description: description,
            avatar: avatar,
            persona: persona,
            defaultModelId: defaultModelId,
            approvedMcpServerIds: approvedMcpServerIds,
            unreadNotificationCount: unreadNotificationCount ?? self.unreadNotificationCount,
            waitingRunId: waitingRunId ?? self.waitingRunId,
            activeGoalStatus: activeGoalStatus ?? self.activeGoalStatus,
            lastActivityAt: lastActivityAt ?? self.lastActivityAt,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

/// Request body for `POST /api/v1/bots`.
public struct CreateBotRequest: Equatable, Hashable, Sendable, Codable {
    public let name: String
    public let description: String?
    public let avatar: String?
    public let persona: String?
    public let defaultModelId: String?

    public init(
        name: String,
        description: String? = nil,
        avatar: String? = nil,
        persona: String? = nil,
        defaultModelId: String? = nil
    ) {
        self.name = name
        self.description = description
        self.avatar = avatar
        self.persona = persona
        self.defaultModelId = defaultModelId
    }
}

/// Request body for `PATCH /api/v1/bots/{id}`.
/// Uses `PatchValue` so unchanged fields are omitted while cleared optional fields
/// explicitly serialize `null` (for example resetting `defaultModelId` to server default).
public struct UpdateBotRequest: Equatable, Hashable, Sendable, Encodable {
    public let name: PatchValue<String>
    public let description: PatchValue<String>
    public let avatar: PatchValue<String>
    public let persona: PatchValue<String>
    public let defaultModelId: PatchValue<String>
    public let approvedMcpServerIds: PatchValue<[String]>

    public init(
        name: PatchValue<String> = .unchanged,
        description: PatchValue<String> = .unchanged,
        avatar: PatchValue<String> = .unchanged,
        persona: PatchValue<String> = .unchanged,
        defaultModelId: PatchValue<String> = .unchanged,
        approvedMcpServerIds: PatchValue<[String]> = .unchanged
    ) {
        self.name = name
        self.description = description
        self.avatar = avatar
        self.persona = persona
        self.defaultModelId = defaultModelId
        self.approvedMcpServerIds = approvedMcpServerIds
    }

    public var isEmpty: Bool {
        name == .unchanged
            && description == .unchanged
            && avatar == .unchanged
            && persona == .unchanged
            && defaultModelId == .unchanged
            && approvedMcpServerIds == .unchanged
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case description
        case avatar
        case persona
        case defaultModelId
        case approvedMcpServerIds
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)

        func encodePatch<T: Encodable>(_ patch: PatchValue<T>, forKey key: CodingKeys) throws {
            switch patch {
            case .unchanged:
                break
            case .resetToDefault:
                try container.encodeNil(forKey: key)
            case .set(let value):
                try container.encode(value, forKey: key)
            }
        }

        try encodePatch(name, forKey: .name)
        try encodePatch(description, forKey: .description)
        try encodePatch(avatar, forKey: .avatar)
        try encodePatch(persona, forKey: .persona)
        try encodePatch(defaultModelId, forKey: .defaultModelId)
        try encodePatch(approvedMcpServerIds, forKey: .approvedMcpServerIds)
    }
}

/// Client-side validation errors for creating or editing a Korgi bot.
public enum BotDraftValidationError: Equatable, Hashable, Sendable {
    case emptyName
    case nameTooLong(max: Int)
    case duplicateName(existingName: String)
    case descriptionTooLong(max: Int)
    case avatarTooLong(max: Int)
    case personaTooLong(max: Int)
}

/// Editable form model for creating or updating a Korgi bot.
public struct BotDraft: Equatable, Hashable, Sendable {
    public var name: String
    public var description: String
    public var avatar: String
    public var persona: String
    public var defaultModelId: String?
    public var approvedMcpServerIds: [String]
    private let initialApprovedMcpServerIds: [String]

    public init(
        name: String = "",
        description: String = "",
        avatar: String = BotAvatarRecipe.default.serialized,
        persona: String = "",
        defaultModelId: String? = nil,
        approvedMcpServerIds: [String] = []
    ) {
        self.name = name
        self.description = description
        self.avatar = avatar
        self.persona = persona
        self.defaultModelId = defaultModelId
        self.approvedMcpServerIds = approvedMcpServerIds
        self.initialApprovedMcpServerIds = approvedMcpServerIds
    }

    public init(bot: BotSummary) {
        self.name = bot.name
        self.description = bot.description ?? ""
        self.avatar = bot.avatar ?? ""
        self.persona = bot.persona ?? ""
        self.defaultModelId = bot.defaultModelId
        self.approvedMcpServerIds = bot.approvedMcpServerIds
        self.initialApprovedMcpServerIds = bot.approvedMcpServerIds
    }

    public var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var normalizedDescription: String? {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public var normalizedAvatar: String? {
        let trimmed = avatar.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public var normalizedPersona: String? {
        let trimmed = persona.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : persona
    }

    public var normalizedDefaultModelId: String? {
        let trimmed = defaultModelId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Returns the colliding bot's display name if `name` duplicates another bot case-insensitively.
    public func conflictingBotName(
        in existingBots: [BotSummary],
        editingBotId: String? = nil
    ) -> String? {
        let candidate = trimmedName.lowercased()
        guard !candidate.isEmpty else { return nil }
        return existingBots.first(where: { bot in
            bot.id != editingBotId
                && bot.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == candidate
        })?.name
    }

    public func validate(
        existingBots: [BotSummary],
        editingBotId: String? = nil
    ) -> [BotDraftValidationError] {
        var errors: [BotDraftValidationError] = []

        if trimmedName.isEmpty {
            errors.append(.emptyName)
        } else if trimmedName.count > BotLimits.maxNameChars {
            errors.append(.nameTooLong(max: BotLimits.maxNameChars))
        } else if let duplicate = conflictingBotName(in: existingBots, editingBotId: editingBotId) {
            errors.append(.duplicateName(existingName: duplicate))
        }

        if let normalizedDescription, normalizedDescription.count > BotLimits.maxDescriptionChars {
            errors.append(.descriptionTooLong(max: BotLimits.maxDescriptionChars))
        }

        if let normalizedAvatar, normalizedAvatar.count > BotLimits.maxAvatarChars {
            errors.append(.avatarTooLong(max: BotLimits.maxAvatarChars))
        }

        if persona.count > BotLimits.maxPersonaChars {
            errors.append(.personaTooLong(max: BotLimits.maxPersonaChars))
        }

        return errors
    }

    public func toCreateRequest() -> CreateBotRequest {
        CreateBotRequest(
            name: trimmedName,
            description: normalizedDescription,
            avatar: normalizedAvatar,
            persona: normalizedPersona,
            defaultModelId: normalizedDefaultModelId
        )
    }

    public func toUpdateRequest(from original: BotSummary) -> UpdateBotRequest {
        let originalName = original.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let namePatch: PatchValue<String> = trimmedName == originalName ? .unchanged : .set(trimmedName)

        let originalDesc = original.description?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveOriginalDesc = (originalDesc?.isEmpty == false) ? originalDesc : nil
        let descPatch = Self.optionalPatch(from: effectiveOriginalDesc, to: normalizedDescription)

        let originalAvatar = original.avatar?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveOriginalAvatar = (originalAvatar?.isEmpty == false) ? originalAvatar : nil
        let avatarPatch = Self.optionalPatch(from: effectiveOriginalAvatar, to: normalizedAvatar)

        let originalPersona: String? = {
            guard let raw = original.persona,
                  !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                return nil
            }
            return raw
        }()
        let personaPatch = Self.optionalPatch(from: originalPersona, to: normalizedPersona)

        let originalModel = original.defaultModelId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveOriginalModel = (originalModel?.isEmpty == false) ? originalModel : nil
        let modelPatch = Self.optionalPatch(from: effectiveOriginalModel, to: normalizedDefaultModelId)

        let approvedMcpPatch: PatchValue<[String]> = approvedMcpServerIds == initialApprovedMcpServerIds
            ? .unchanged
            : .set(approvedMcpServerIds)

        return UpdateBotRequest(
            name: namePatch,
            description: descPatch,
            avatar: avatarPatch,
            persona: personaPatch,
            defaultModelId: modelPatch,
            approvedMcpServerIds: approvedMcpPatch
        )
    }

    private static func optionalPatch(from original: String?, to next: String?) -> PatchValue<String> {
        if original == next {
            return .unchanged
        }
        if let next {
            return .set(next)
        }
        return .resetToDefault
    }
}
