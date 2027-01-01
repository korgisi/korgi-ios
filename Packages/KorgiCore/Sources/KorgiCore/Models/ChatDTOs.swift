import Foundation

public enum MessageRole: Equatable, Hashable, Sendable, Codable {
    case system
    case user
    case assistant
    case data
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "system": self = .system
        case "user": self = .user
        case "assistant": self = .assistant
        case "data": self = .data
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .system: "system"
        case .user: "user"
        case .assistant: "assistant"
        case .data: "data"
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

public enum QueueMode: Equatable, Hashable, Sendable, Codable {
    case steer
    case queue
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "steer": self = .steer
        case "queue": self = .queue
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .steer: "steer"
        case .queue: "queue"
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

public enum TodoStatus: Equatable, Hashable, Sendable, Codable {
    case pending
    case inProgress
    case completed
    case cancelled
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "pending": self = .pending
        case "in_progress": self = .inProgress
        case "completed": self = .completed
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .pending: "pending"
        case .inProgress: "in_progress"
        case .completed: "completed"
        case .cancelled: "cancelled"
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

public enum TodoPriority: Equatable, Hashable, Sendable, Codable {
    case high
    case medium
    case low
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "high": self = .high
        case "medium": self = .medium
        case "low": self = .low
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .high: "high"
        case .medium: "medium"
        case .low: "low"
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

public enum RunRequestKind: Equatable, Hashable, Sendable, Codable {
    case question
    case permission
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "question": self = .question
        case "permission": self = .permission
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .question: "question"
        case .permission: "permission"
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

public enum RunRequestStatus: Equatable, Hashable, Sendable, Codable {
    case pending
    case answered
    case cancelled
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "pending": self = .pending
        case "answered": self = .answered
        case "cancelled": self = .cancelled
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .pending: "pending"
        case .answered: "answered"
        case .cancelled: "cancelled"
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

/// Defensive AI SDK UI message part. Unknown future server part types decode into `.unknown`
/// without failing the message or chat decode.
public enum MessagePart: Equatable, Hashable, Sendable, Codable {
    public struct TextPart: Equatable, Hashable, Sendable {
        public let text: String
        public let extra: [String: JSONValue]

        public init(text: String, extra: [String: JSONValue] = [:]) {
            self.text = text
            self.extra = extra
        }
    }

    public struct FilePart: Equatable, Hashable, Sendable {
        public let key: String?
        public let url: String?
        public let mediaType: String?
        public let contentType: String?
        public let filename: String?
        public let name: String?
        public let extra: [String: JSONValue]

        public init(
            key: String? = nil,
            url: String? = nil,
            mediaType: String? = nil,
            contentType: String? = nil,
            filename: String? = nil,
            name: String? = nil,
            extra: [String: JSONValue] = [:]
        ) {
            self.key = key
            self.url = url
            self.mediaType = mediaType
            self.contentType = contentType
            self.filename = filename
            self.name = name
            self.extra = extra
        }
    }

    public struct ReasoningPart: Equatable, Hashable, Sendable {
        public let text: String
        public let extra: [String: JSONValue]

        public init(text: String, extra: [String: JSONValue] = [:]) {
            self.text = text
            self.extra = extra
        }
    }

    public struct DataPart: Equatable, Hashable, Sendable {
        public let type: String
        public let id: String?
        public let data: JSONValue
        public let extra: [String: JSONValue]

        public init(
            type: String,
            id: String? = nil,
            data: JSONValue,
            extra: [String: JSONValue] = [:]
        ) {
            self.type = type
            self.id = id
            self.data = data
            self.extra = extra
        }
    }

    public struct UnknownPart: Equatable, Hashable, Sendable {
        public let type: String
        public let raw: [String: JSONValue]

        public init(type: String, raw: [String: JSONValue]) {
            self.type = type
            self.raw = raw
        }
    }

    case text(TextPart)
    case file(FilePart)
    case reasoning(ReasoningPart)
    case data(DataPart)
    case unknown(UnknownPart)

    public var partType: String {
        switch self {
        case .text: "text"
        case .file: "file"
        case .reasoning: "reasoning"
        case .data(let part): part.type
        case .unknown(let part): part.type
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode([String: JSONValue].self)
        let type = raw["type"]?.stringValue ?? ""

        switch type {
        case "text":
            let text = raw["text"]?.stringValue ?? ""
            var extra = raw
            extra.removeValue(forKey: "type")
            extra.removeValue(forKey: "text")
            self = .text(TextPart(text: text, extra: extra))
        case "file":
            var extra = raw
            extra.removeValue(forKey: "type")
            let key = extra.removeValue(forKey: "key")?.stringValue
            let url = extra.removeValue(forKey: "url")?.stringValue
            let mediaType = extra.removeValue(forKey: "mediaType")?.stringValue
            let contentType = extra.removeValue(forKey: "contentType")?.stringValue
            let filename = extra.removeValue(forKey: "filename")?.stringValue
            let name = extra.removeValue(forKey: "name")?.stringValue
            self = .file(
                FilePart(
                    key: key,
                    url: url,
                    mediaType: mediaType,
                    contentType: contentType,
                    filename: filename,
                    name: name,
                    extra: extra
                )
            )
        case "reasoning":
            let text = raw["text"]?.stringValue ?? ""
            var extra = raw
            extra.removeValue(forKey: "type")
            extra.removeValue(forKey: "text")
            self = .reasoning(ReasoningPart(text: text, extra: extra))
        default:
            if type.hasPrefix("data-") {
                var extra = raw
                extra.removeValue(forKey: "type")
                let id = extra.removeValue(forKey: "id")?.stringValue
                let data = extra.removeValue(forKey: "data") ?? .null
                self = .data(DataPart(type: type, id: id, data: data, extra: extra))
            } else {
                self = .unknown(UnknownPart(type: type, raw: raw))
            }
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var dict: [String: JSONValue]
        switch self {
        case .text(let part):
            dict = part.extra
            dict["type"] = .string("text")
            dict["text"] = .string(part.text)
        case .file(let part):
            dict = part.extra
            dict["type"] = .string("file")
            if let key = part.key { dict["key"] = .string(key) }
            if let url = part.url { dict["url"] = .string(url) }
            if let mediaType = part.mediaType { dict["mediaType"] = .string(mediaType) }
            if let contentType = part.contentType { dict["contentType"] = .string(contentType) }
            if let filename = part.filename { dict["filename"] = .string(filename) }
            if let name = part.name { dict["name"] = .string(name) }
        case .reasoning(let part):
            dict = part.extra
            dict["type"] = .string("reasoning")
            dict["text"] = .string(part.text)
        case .data(let part):
            dict = part.extra
            dict["type"] = .string(part.type)
            if let id = part.id { dict["id"] = .string(id) }
            dict["data"] = part.data
        case .unknown(let part):
            dict = part.raw
            if !part.type.isEmpty {
                dict["type"] = .string(part.type)
            }
        }
        var container = encoder.singleValueContainer()
        try container.encode(dict)
    }
}

public struct ChatListItem: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let title: String
    public let modelId: String?
    public let isIncognito: Bool
    public let pinnedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date
    public let unreadNotificationCount: Int
    public let waitingRunId: String?
    public let botId: String?
    public let botName: String?
    public let botAvatar: String?
    public let activeGoalStatus: String?

    public var isPinned: Bool { pinnedAt != nil }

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
        title: String,
        modelId: String?,
        isIncognito: Bool,
        pinnedAt: Date?,
        createdAt: Date,
        updatedAt: Date,
        unreadNotificationCount: Int,
        waitingRunId: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        botAvatar: String? = nil,
        activeGoalStatus: String? = nil
    ) {
        self.id = id
        self.title = title
        self.modelId = modelId
        self.isIncognito = isIncognito
        self.pinnedAt = pinnedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.unreadNotificationCount = unreadNotificationCount
        self.waitingRunId = waitingRunId
        self.botId = botId
        self.botName = botName
        self.botAvatar = botAvatar
        self.activeGoalStatus = activeGoalStatus
    }

    public static func from(_ summary: ChatSummary) -> ChatListItem {
        ChatListItem(
            id: summary.id,
            title: summary.title,
            modelId: summary.modelId,
            isIncognito: summary.isIncognito,
            pinnedAt: summary.pinnedAt,
            createdAt: summary.createdAt,
            updatedAt: summary.updatedAt,
            unreadNotificationCount: 0,
            waitingRunId: nil,
            botId: summary.botId,
            botName: nil,
            botAvatar: nil,
            activeGoalStatus: nil
        )
    }

    public func updating(
        title: String? = nil,
        modelId: String?? = nil,
        pinnedAt: Date?? = nil,
        unreadNotificationCount: Int? = nil,
        waitingRunId: String?? = nil,
        activeGoalStatus: String?? = nil
    ) -> ChatListItem {
        ChatListItem(
            id: id,
            title: title ?? self.title,
            modelId: modelId ?? self.modelId,
            isIncognito: isIncognito,
            pinnedAt: pinnedAt ?? self.pinnedAt,
            createdAt: createdAt,
            updatedAt: updatedAt,
            unreadNotificationCount: unreadNotificationCount ?? self.unreadNotificationCount,
            waitingRunId: waitingRunId ?? self.waitingRunId,
            botId: botId,
            botName: botName,
            botAvatar: botAvatar,
            activeGoalStatus: activeGoalStatus ?? self.activeGoalStatus
        )
    }
}

public struct ChatList: Equatable, Hashable, Sendable, Codable {
    public let pinned: [ChatListItem]
    public let today: [ChatListItem]
    public let thisWeek: [ChatListItem]
    public let thisMonth: [ChatListItem]
    public let older: [ChatListItem]

    public var isEmpty: Bool {
        pinned.isEmpty && today.isEmpty && thisWeek.isEmpty && thisMonth.isEmpty && older.isEmpty
    }

    public var allItems: [ChatListItem] {
        pinned + today + thisWeek + thisMonth + older
    }

    public init(
        pinned: [ChatListItem] = [],
        today: [ChatListItem] = [],
        thisWeek: [ChatListItem] = [],
        thisMonth: [ChatListItem] = [],
        older: [ChatListItem] = []
    ) {
        self.pinned = pinned
        self.today = today
        self.thisWeek = thisWeek
        self.thisMonth = thisMonth
        self.older = older
    }

    public func filtered(query: String, botId: String? = nil, regularOnly: Bool = false) -> ChatList {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filterItems: ([ChatListItem]) -> [ChatListItem] = { items in
            items.filter { item in
                if item.isIncognito { return false }
                if regularOnly && item.botId != nil { return false }
                if let botId, item.botId != botId { return false }
                if !trimmed.isEmpty {
                    let titleMatch = item.title.lowercased().contains(trimmed)
                    let botMatch = item.botName?.lowercased().contains(trimmed) ?? false
                    return titleMatch || botMatch
                }
                return true
            }
        }
        return ChatList(
            pinned: filterItems(pinned),
            today: filterItems(today),
            thisWeek: filterItems(thisWeek),
            thisMonth: filterItems(thisMonth),
            older: filterItems(older)
        )
    }

    public func updatingItem(id: String, _ transform: (ChatListItem) -> ChatListItem) -> ChatList {
        func mapItems(_ items: [ChatListItem]) -> [ChatListItem] {
            items.map { $0.id == id ? transform($0) : $0 }
        }
        return ChatList(
            pinned: mapItems(pinned),
            today: mapItems(today),
            thisWeek: mapItems(thisWeek),
            thisMonth: mapItems(thisMonth),
            older: mapItems(older)
        )
    }

    public func removingChat(id: String) -> ChatList {
        ChatList(
            pinned: pinned.filter { $0.id != id },
            today: today.filter { $0.id != id },
            thisWeek: thisWeek.filter { $0.id != id },
            thisMonth: thisMonth.filter { $0.id != id },
            older: older.filter { $0.id != id }
        )
    }

    public func inserting(
        _ item: ChatListItem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ChatList {
        var nextPinned = pinned.filter { $0.id != item.id }
        var nextToday = today.filter { $0.id != item.id }
        var nextThisWeek = thisWeek.filter { $0.id != item.id }
        var nextThisMonth = thisMonth.filter { $0.id != item.id }
        var nextOlder = older.filter { $0.id != item.id }

        if item.pinnedAt != nil {
            nextPinned.insert(item, at: 0)
            nextPinned.sort { ($0.pinnedAt ?? $0.updatedAt) > ($1.pinnedAt ?? $1.updatedAt) }
        } else {
            let startOfToday = calendar.startOfDay(for: now)
            let startOfWeek = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday
            let startOfMonth = calendar.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfWeek

            if item.updatedAt >= startOfToday {
                nextToday.append(item)
                nextToday.sort { $0.updatedAt > $1.updatedAt }
            } else if item.updatedAt >= startOfWeek {
                nextThisWeek.append(item)
                nextThisWeek.sort { $0.updatedAt > $1.updatedAt }
            } else if item.updatedAt >= startOfMonth {
                nextThisMonth.append(item)
                nextThisMonth.sort { $0.updatedAt > $1.updatedAt }
            } else {
                nextOlder.append(item)
                nextOlder.sort { $0.updatedAt > $1.updatedAt }
            }
        }

        return ChatList(
            pinned: nextPinned,
            today: nextToday,
            thisWeek: nextThisWeek,
            thisMonth: nextThisMonth,
            older: nextOlder
        )
    }

    public func removingChats(forBotId botId: String) -> ChatList {
        ChatList(
            pinned: pinned.filter { $0.botId != botId },
            today: today.filter { $0.botId != botId },
            thisWeek: thisWeek.filter { $0.botId != botId },
            thisMonth: thisMonth.filter { $0.botId != botId },
            older: older.filter { $0.botId != botId }
        )
    }

    public func togglingPin(
        for item: ChatListItem,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ChatList {
        settingPinnedAt(
            forChatId: item.id,
            pinnedAt: item.isPinned ? nil : now,
            now: now,
            calendar: calendar
        )
    }

    public func settingPinnedAt(
        forChatId id: String,
        pinnedAt: Date?,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ChatList {
        guard let currentItem = allItems.first(where: { $0.id == id }) else {
            return self
        }

        var nextPinned = pinned.filter { $0.id != id }
        var nextToday = today.filter { $0.id != id }
        var nextThisWeek = thisWeek.filter { $0.id != id }
        var nextThisMonth = thisMonth.filter { $0.id != id }
        var nextOlder = older.filter { $0.id != id }

        let updated = currentItem.updating(pinnedAt: .some(pinnedAt))

        if pinnedAt != nil {
            nextPinned.insert(updated, at: 0)
            nextPinned.sort { ($0.pinnedAt ?? $0.updatedAt) > ($1.pinnedAt ?? $1.updatedAt) }
        } else {
            let startOfToday = calendar.startOfDay(for: now)
            let startOfWeek = calendar.date(byAdding: .day, value: -7, to: startOfToday) ?? startOfToday
            let startOfMonth = calendar.date(byAdding: .day, value: -30, to: startOfToday) ?? startOfWeek

            if updated.updatedAt >= startOfToday {
                nextToday.append(updated)
                nextToday.sort { $0.updatedAt > $1.updatedAt }
            } else if updated.updatedAt >= startOfWeek {
                nextThisWeek.append(updated)
                nextThisWeek.sort { $0.updatedAt > $1.updatedAt }
            } else if updated.updatedAt >= startOfMonth {
                nextThisMonth.append(updated)
                nextThisMonth.sort { $0.updatedAt > $1.updatedAt }
            } else {
                nextOlder.append(updated)
                nextOlder.sort { $0.updatedAt > $1.updatedAt }
            }
        }

        return ChatList(
            pinned: nextPinned,
            today: nextToday,
            thisWeek: nextThisWeek,
            thisMonth: nextThisMonth,
            older: nextOlder
        )
    }
}

public struct ChatSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let botId: String?
    public let title: String
    public let modelId: String?
    public let isIncognito: Bool
    public let pinnedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        botId: String? = nil,
        title: String,
        modelId: String?,
        isIncognito: Bool,
        pinnedAt: Date?,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.botId = botId
        self.title = title
        self.modelId = modelId
        self.isIncognito = isIncognito
        self.pinnedAt = pinnedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct QuotedMessageReference: Equatable, Hashable, Sendable, Codable {
    public static let dataPartType = "data-quote"
    public static let maxSnippetCharacters = 240

    public let messageId: String
    public let role: MessageRole
    public let botId: String?
    public let botName: String?
    public let snippet: String

    public init(
        messageId: String,
        role: MessageRole,
        botId: String? = nil,
        botName: String? = nil,
        snippet: String
    ) {
        self.messageId = messageId
        self.role = role
        self.botId = botId
        self.botName = botName
        self.snippet = snippet
    }

    public func toDataPart() -> MessagePart.DataPart {
        var payload: [String: JSONValue] = [
            "messageId": .string(messageId),
            "role": .string(role.rawValue),
            "snippet": .string(snippet),
        ]
        if let botId, !botId.isEmpty {
            payload["botId"] = .string(botId)
        }
        if let botName, !botName.isEmpty {
            payload["botName"] = .string(botName)
        }
        return MessagePart.DataPart(type: Self.dataPartType, data: .object(payload))
    }

    public static func from(dataPart: MessagePart.DataPart) -> QuotedMessageReference? {
        guard dataPart.type == Self.dataPartType,
              case .object(let dict) = dataPart.data,
              let messageId = dict["messageId"]?.stringValue,
              !messageId.isEmpty
        else {
            return nil
        }
        let roleRaw = dict["role"]?.stringValue ?? "assistant"
        let snippet = dict["snippet"]?.stringValue ?? ""
        let botId = dict["botId"]?.stringValue
        let botName = dict["botName"]?.stringValue
        return QuotedMessageReference(
            messageId: messageId,
            role: MessageRole(rawValue: roleRaw),
            botId: botId,
            botName: botName,
            snippet: snippet
        )
    }

    public static func extract(from parts: [MessagePart]) -> QuotedMessageReference? {
        for part in parts {
            if case .data(let dataPart) = part,
               let quote = QuotedMessageReference.from(dataPart: dataPart)
            {
                return quote
            }
        }
        return nil
    }

    public static func normalizedSnippet(from text: String) -> String {
        let collapsed = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        guard collapsed.count > maxSnippetCharacters else {
            return collapsed
        }
        let prefix = String(collapsed.prefix(maxSnippetCharacters - 1))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix + "…"
    }
}

public struct ChatMessage: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let role: MessageRole
    public let parts: [MessagePart]
    public let metadata: [String: JSONValue]?
    public let runId: String?
    public let isForked: Bool
    public let createdAt: Date?
    public let bookmarkedAt: Date?

    public var quotedMessage: QuotedMessageReference? {
        QuotedMessageReference.extract(from: parts)
    }

    public init(
        id: String,
        role: MessageRole,
        parts: [MessagePart],
        metadata: [String: JSONValue]? = nil,
        runId: String? = nil,
        isForked: Bool = false,
        createdAt: Date? = nil,
        bookmarkedAt: Date? = nil
    ) {
        self.id = id
        self.role = role
        self.parts = parts
        self.metadata = metadata
        self.runId = runId
        self.isForked = isForked
        self.createdAt = createdAt
        self.bookmarkedAt = bookmarkedAt
    }
}

public struct QueuedMessage: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String
    public let runId: String?
    public let mode: QueueMode
    public let parts: [MessagePart]
    public let createdAt: Date

    public var quotedMessage: QuotedMessageReference? {
        QuotedMessageReference.extract(from: parts)
    }

    public init(
        id: String,
        chatId: String,
        runId: String?,
        mode: QueueMode,
        parts: [MessagePart],
        createdAt: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.runId = runId
        self.mode = mode
        self.parts = parts
        self.createdAt = createdAt
    }
}

public struct PendingFollowUp: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let jobId: String
    public let chatId: String
    public let title: String
    public let scheduledFor: Date
    public let timezone: String?
    public let createdAt: Date

    public var id: String { jobId }

    public init(
        jobId: String,
        chatId: String,
        title: String,
        scheduledFor: Date,
        timezone: String? = nil,
        createdAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.jobId = jobId
        self.chatId = chatId
        self.title = title
        self.scheduledFor = scheduledFor
        self.timezone = timezone
        self.createdAt = createdAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.jobId = try container.decode(String.self, forKey: .jobId)
        self.chatId = try container.decodeIfPresent(String.self, forKey: .chatId) ?? ""
        self.title = try container.decode(String.self, forKey: .title)
        self.scheduledFor = try container.decode(Date.self, forKey: .scheduledFor)
        self.timezone = try container.decodeIfPresent(String.self, forKey: .timezone)
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }
}

public struct TodoItem: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let content: String
    public let status: TodoStatus
    public let priority: TodoPriority
    public let position: Int
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        content: String,
        status: TodoStatus,
        priority: TodoPriority,
        position: Int,
        createdAt: Date = Date(timeIntervalSince1970: 0),
        updatedAt: Date = Date(timeIntervalSince1970: 0)
    ) {
        self.id = id
        self.content = content
        self.status = status
        self.priority = priority
        self.position = position
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.content = try container.decode(String.self, forKey: .content)
        self.status = try container.decodeIfPresent(TodoStatus.self, forKey: .status) ?? .pending
        self.priority = try container.decodeIfPresent(TodoPriority.self, forKey: .priority) ?? .medium
        self.position = try container.decodeIfPresent(Int.self, forKey: .position) ?? 0
        let epoch = Date(timeIntervalSince1970: 0)
        self.createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? epoch
        self.updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? self.createdAt
    }
}

public struct PendingRunRequest: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let runId: String
    public let kind: RunRequestKind
    public let status: RunRequestStatus
    public let toolCallId: String?
    public let toolName: String?
    public let payload: [String: JSONValue]
    public let answer: [String: JSONValue]?
    public let createdAt: Date
    public let answeredAt: Date?

    public init(
        id: String,
        runId: String,
        kind: RunRequestKind,
        status: RunRequestStatus,
        toolCallId: String?,
        toolName: String?,
        payload: [String: JSONValue],
        answer: [String: JSONValue]? = nil,
        createdAt: Date,
        answeredAt: Date? = nil
    ) {
        self.id = id
        self.runId = runId
        self.kind = kind
        self.status = status
        self.toolCallId = toolCallId
        self.toolName = toolName
        self.payload = payload
        self.answer = answer
        self.createdAt = createdAt
        self.answeredAt = answeredAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.runId = try container.decode(String.self, forKey: .runId)
        self.kind = try container.decode(RunRequestKind.self, forKey: .kind)
        self.status = try container.decode(RunRequestStatus.self, forKey: .status)
        self.toolCallId = try container.decodeIfPresent(String.self, forKey: .toolCallId)
        self.toolName = try container.decodeIfPresent(String.self, forKey: .toolName)
        self.payload = try container.decodeIfPresent([String: JSONValue].self, forKey: .payload) ?? [:]
        self.answer = try container.decodeIfPresent([String: JSONValue].self, forKey: .answer)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.answeredAt = try container.decodeIfPresent(Date.self, forKey: .answeredAt)
    }
}

public struct ChatMessagesPage: Equatable, Hashable, Sendable, Codable {
    public let messages: [ChatMessage]
    public let hasMore: Bool
    public let nextCursor: String?

    public init(
        messages: [ChatMessage],
        hasMore: Bool = false,
        nextCursor: String? = nil
    ) {
        self.messages = messages
        self.hasMore = hasMore
        self.nextCursor = nextCursor
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.messages = try container.decode([ChatMessage].self, forKey: .messages)
        self.hasMore = try container.decodeIfPresent(Bool.self, forKey: .hasMore) ?? false
        self.nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
    }
}

public struct ChatDetail: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let botId: String?
    public let title: String
    public let modelId: String?
    public let isIncognito: Bool
    public let pinnedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date
    public let messages: [ChatMessage]
    public let hasMoreMessages: Bool
    public let nextCursor: String?
    public let pendingRequests: [PendingRunRequest]
    public let answeredRequests: [PendingRunRequest]
    public let queuedMessages: [QueuedMessage]
    public let pendingFollowUps: [PendingFollowUp]
    public let todos: [TodoItem]
    public let artifacts: [ArtifactSummary]
    public let activeGoal: GoalDetail?

    public init(
        id: String,
        botId: String? = nil,
        title: String,
        modelId: String?,
        isIncognito: Bool,
        pinnedAt: Date?,
        createdAt: Date,
        updatedAt: Date,
        messages: [ChatMessage],
        hasMoreMessages: Bool = false,
        nextCursor: String? = nil,
        pendingRequests: [PendingRunRequest] = [],
        answeredRequests: [PendingRunRequest] = [],
        queuedMessages: [QueuedMessage] = [],
        pendingFollowUps: [PendingFollowUp] = [],
        todos: [TodoItem] = [],
        artifacts: [ArtifactSummary] = [],
        activeGoal: GoalDetail? = nil
    ) {
        self.id = id
        self.botId = botId
        self.title = title
        self.modelId = modelId
        self.isIncognito = isIncognito
        self.pinnedAt = pinnedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.messages = messages
        self.hasMoreMessages = hasMoreMessages
        self.nextCursor = nextCursor
        self.pendingRequests = pendingRequests
        self.answeredRequests = answeredRequests
        self.queuedMessages = queuedMessages
        self.pendingFollowUps = pendingFollowUps
        self.todos = todos
        self.artifacts = artifacts
        self.activeGoal = activeGoal
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.botId = try container.decodeIfPresent(String.self, forKey: .botId)
        self.title = try container.decode(String.self, forKey: .title)
        self.modelId = try container.decodeIfPresent(String.self, forKey: .modelId)
        self.isIncognito = try container.decode(Bool.self, forKey: .isIncognito)
        self.pinnedAt = try container.decodeIfPresent(Date.self, forKey: .pinnedAt)
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        self.messages = try container.decode([ChatMessage].self, forKey: .messages)
        self.hasMoreMessages = try container.decodeIfPresent(Bool.self, forKey: .hasMoreMessages) ?? false
        self.nextCursor = try container.decodeIfPresent(String.self, forKey: .nextCursor)
        self.pendingRequests = try container.decodeIfPresent([PendingRunRequest].self, forKey: .pendingRequests) ?? []
        self.answeredRequests = try container.decodeIfPresent([PendingRunRequest].self, forKey: .answeredRequests) ?? []
        self.queuedMessages = try container.decodeIfPresent([QueuedMessage].self, forKey: .queuedMessages) ?? []
        self.pendingFollowUps = try container.decodeIfPresent([PendingFollowUp].self, forKey: .pendingFollowUps) ?? []
        self.todos = try container.decodeIfPresent([TodoItem].self, forKey: .todos) ?? []
        self.artifacts = try container.decodeIfPresent([ArtifactSummary].self, forKey: .artifacts) ?? []
        self.activeGoal = try container.decodeIfPresent(GoalDetail.self, forKey: .activeGoal)
    }
}

public struct UiMessage: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let role: String
    public let parts: [MessagePart]

    public init(id: String, role: String = "user", parts: [MessagePart]) {
        self.id = id
        self.role = role
        self.parts = parts
    }
}

public struct SendMessageRequest: Equatable, Hashable, Sendable, Codable {
    public let message: UiMessage
    public let modelId: String?
    public let isIncognito: Bool
    public let mode: QueueMode
    public let botId: String?
    public let goal: Bool?
    public let replyToMessageId: String?

    public init(
        message: UiMessage,
        modelId: String? = nil,
        isIncognito: Bool = false,
        mode: QueueMode = .steer,
        botId: String? = nil,
        goal: Bool? = nil,
        replyToMessageId: String? = nil
    ) {
        self.message = message
        self.modelId = modelId
        self.isIncognito = isIncognito
        self.mode = mode
        self.botId = botId
        self.goal = goal
        self.replyToMessageId = replyToMessageId
    }
}

public struct BranchChatRequest: Equatable, Hashable, Sendable, Codable {
    public let messageId: String

    public init(messageId: String) {
        self.messageId = messageId
    }
}

public struct RenameChatRequest: Equatable, Hashable, Sendable, Codable {
    public let title: String

    public init(title: String) {
        self.title = title
    }
}

public struct RenameChatResponse: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let title: String

    public init(id: String, title: String) {
        self.id = id
        self.title = title
    }
}

public struct SetChatModelRequest: Equatable, Hashable, Sendable, Codable {
    public let modelId: String

    public init(modelId: String) {
        self.modelId = modelId
    }
}

public struct SetChatModelResponse: Equatable, Hashable, Sendable, Codable {
    public let modelId: String

    public init(modelId: String) {
        self.modelId = modelId
    }
}

public struct PinChatResponse: Equatable, Hashable, Sendable, Codable {
    public let pinnedAt: Date?

    public init(pinnedAt: Date?) {
        self.pinnedAt = pinnedAt
    }
}

public struct BookmarkResponse: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let bookmarkedAt: Date

    public init(id: String, bookmarkedAt: Date) {
        self.id = id
        self.bookmarkedAt = bookmarkedAt
    }
}
