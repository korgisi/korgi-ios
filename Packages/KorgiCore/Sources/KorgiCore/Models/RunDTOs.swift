import Foundation

public enum RunStatus: Equatable, Hashable, Sendable, Codable {
    case running
    case waitingInput
    case completed
    case aborted
    case failed
    case interrupted
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "running": self = .running
        case "waiting_input": self = .waitingInput
        case "completed": self = .completed
        case "aborted": self = .aborted
        case "failed": self = .failed
        case "interrupted": self = .interrupted
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .running: "running"
        case .waitingInput: "waiting_input"
        case .completed: "completed"
        case .aborted: "aborted"
        case .failed: "failed"
        case .interrupted: "interrupted"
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

public enum RunTrigger: Equatable, Hashable, Sendable, Codable {
    case user
    case scheduled
    case subagent
    case botConsult
    case goal
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "user": self = .user
        case "scheduled": self = .scheduled
        case "subagent": self = .subagent
        case "bot_consult": self = .botConsult
        case "goal": self = .goal
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .user: "user"
        case .scheduled: "scheduled"
        case .subagent: "subagent"
        case .botConsult: "bot_consult"
        case .goal: "goal"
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

public struct ChildRunSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let parentRunId: String
    public let trigger: RunTrigger?
    public let botId: String?
    public let botName: String?
    public let botAvatar: String?
    public let status: RunStatus
    public let stopReason: String?
    public let error: String?
    public let model: String?
    public let agentType: String?
    public let description: String?
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let requests: Int
    public let toolCalls: Int
    public let costUsd: Double?
    public let startedAt: Date
    public let completedAt: Date?
    public let active: Bool

    public var resolvedTrigger: RunTrigger {
        if let trigger {
            return trigger
        }
        if botId != nil || botName != nil {
            return .botConsult
        }
        return .subagent
    }

    public func duration(now: Date = Date()) -> TimeInterval? {
        if let completedAt {
            return max(0, completedAt.timeIntervalSince(startedAt))
        }
        if active {
            return max(0, now.timeIntervalSince(startedAt))
        }
        return nil
    }

    public init(
        id: String,
        parentRunId: String,
        trigger: RunTrigger? = nil,
        botId: String? = nil,
        botName: String? = nil,
        botAvatar: String? = nil,
        status: RunStatus,
        stopReason: String?,
        error: String?,
        model: String?,
        agentType: String? = nil,
        description: String? = nil,
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int,
        cacheWriteTokens: Int,
        totalTokens: Int,
        requests: Int,
        toolCalls: Int,
        costUsd: Double?,
        startedAt: Date,
        completedAt: Date?,
        active: Bool
    ) {
        self.id = id
        self.parentRunId = parentRunId
        self.trigger = trigger
        self.botId = botId
        self.botName = botName
        self.botAvatar = botAvatar
        self.status = status
        self.stopReason = stopReason
        self.error = error
        self.model = model
        self.agentType = agentType
        self.description = description
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.totalTokens = totalTokens
        self.requests = requests
        self.toolCalls = toolCalls
        self.costUsd = costUsd
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.active = active
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.parentRunId = try container.decode(String.self, forKey: .parentRunId)
        self.trigger = try container.decodeIfPresent(RunTrigger.self, forKey: .trigger)
        self.botId = try container.decodeIfPresent(String.self, forKey: .botId)
        self.botName = try container.decodeIfPresent(String.self, forKey: .botName)
        self.botAvatar = try container.decodeIfPresent(String.self, forKey: .botAvatar)
        self.status = try container.decode(RunStatus.self, forKey: .status)
        self.stopReason = try container.decodeIfPresent(String.self, forKey: .stopReason)
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
        self.model = try container.decodeIfPresent(String.self, forKey: .model)
        self.agentType = try container.decodeIfPresent(String.self, forKey: .agentType)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.inputTokens = try container.decode(Int.self, forKey: .inputTokens)
        self.outputTokens = try container.decode(Int.self, forKey: .outputTokens)
        self.cacheReadTokens = try container.decode(Int.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try container.decode(Int.self, forKey: .cacheWriteTokens)
        self.totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        self.requests = try container.decode(Int.self, forKey: .requests)
        self.toolCalls = try container.decode(Int.self, forKey: .toolCalls)
        self.costUsd = try container.decodeIfPresent(Double.self, forKey: .costUsd)
        self.startedAt = try container.decode(Date.self, forKey: .startedAt)
        self.completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        self.active = try container.decode(Bool.self, forKey: .active)
    }
}

public struct RunDetail: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String?
    public let parentRunId: String?
    public let botId: String?
    public let botName: String?
    public let botAvatar: String?
    public let goalId: String?
    public let status: RunStatus
    public let stopReason: String?
    public let trigger: RunTrigger
    public let agentType: String?
    public let description: String?
    public let error: String?
    public let model: String?
    public let inputTokens: Int
    public let outputTokens: Int
    public let cacheReadTokens: Int
    public let cacheWriteTokens: Int
    public let totalTokens: Int
    public let requests: Int
    public let toolCalls: Int
    public let costUsd: Double?
    public let startedAt: Date
    public let completedAt: Date?
    public let active: Bool
    public let pendingRequests: [PendingRunRequest]
    public let childRuns: [ChildRunSummary]

    public func duration(now: Date = Date()) -> TimeInterval? {
        if let completedAt {
            return max(0, completedAt.timeIntervalSince(startedAt))
        }
        if active {
            return max(0, now.timeIntervalSince(startedAt))
        }
        return nil
    }

    public init(
        id: String,
        chatId: String?,
        parentRunId: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        botAvatar: String? = nil,
        goalId: String? = nil,
        status: RunStatus,
        stopReason: String?,
        trigger: RunTrigger,
        agentType: String? = nil,
        description: String? = nil,
        error: String?,
        model: String?,
        inputTokens: Int,
        outputTokens: Int,
        cacheReadTokens: Int,
        cacheWriteTokens: Int,
        totalTokens: Int,
        requests: Int,
        toolCalls: Int,
        costUsd: Double?,
        startedAt: Date,
        completedAt: Date?,
        active: Bool,
        pendingRequests: [PendingRunRequest] = [],
        childRuns: [ChildRunSummary] = []
    ) {
        self.id = id
        self.chatId = chatId
        self.parentRunId = parentRunId
        self.botId = botId
        self.botName = botName
        self.botAvatar = botAvatar
        self.goalId = goalId
        self.status = status
        self.stopReason = stopReason
        self.trigger = trigger
        self.agentType = agentType
        self.description = description
        self.error = error
        self.model = model
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
        self.cacheWriteTokens = cacheWriteTokens
        self.totalTokens = totalTokens
        self.requests = requests
        self.toolCalls = toolCalls
        self.costUsd = costUsd
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.active = active
        self.pendingRequests = pendingRequests
        self.childRuns = childRuns
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.chatId = try container.decodeIfPresent(String.self, forKey: .chatId)
        self.parentRunId = try container.decodeIfPresent(String.self, forKey: .parentRunId)
        self.botId = try container.decodeIfPresent(String.self, forKey: .botId)
        self.botName = try container.decodeIfPresent(String.self, forKey: .botName)
        self.botAvatar = try container.decodeIfPresent(String.self, forKey: .botAvatar)
        self.goalId = try container.decodeIfPresent(String.self, forKey: .goalId)
        self.status = try container.decode(RunStatus.self, forKey: .status)
        self.stopReason = try container.decodeIfPresent(String.self, forKey: .stopReason)
        self.trigger = try container.decode(RunTrigger.self, forKey: .trigger)
        self.agentType = try container.decodeIfPresent(String.self, forKey: .agentType)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
        self.model = try container.decodeIfPresent(String.self, forKey: .model)
        self.inputTokens = try container.decode(Int.self, forKey: .inputTokens)
        self.outputTokens = try container.decode(Int.self, forKey: .outputTokens)
        self.cacheReadTokens = try container.decode(Int.self, forKey: .cacheReadTokens)
        self.cacheWriteTokens = try container.decode(Int.self, forKey: .cacheWriteTokens)
        self.totalTokens = try container.decode(Int.self, forKey: .totalTokens)
        self.requests = try container.decode(Int.self, forKey: .requests)
        self.toolCalls = try container.decode(Int.self, forKey: .toolCalls)
        self.costUsd = try container.decodeIfPresent(Double.self, forKey: .costUsd)
        self.startedAt = try container.decode(Date.self, forKey: .startedAt)
        self.completedAt = try container.decodeIfPresent(Date.self, forKey: .completedAt)
        self.active = try container.decode(Bool.self, forKey: .active)
        self.pendingRequests = try container.decodeIfPresent([PendingRunRequest].self, forKey: .pendingRequests) ?? []
        self.childRuns = try container.decodeIfPresent([ChildRunSummary].self, forKey: .childRuns) ?? []
    }
}

public struct StopRunResponse: Equatable, Hashable, Sendable, Codable {
    public let runId: String
    public let stopped: Bool

    public init(runId: String, stopped: Bool) {
        self.runId = runId
        self.stopped = stopped
    }
}

public struct RunAnswerRequest: Equatable, Hashable, Sendable, Codable {
    public let requestId: String
    public let answer: JSONValue

    public init(requestId: String, answer: JSONValue) {
        self.requestId = requestId
        self.answer = answer
    }
}
