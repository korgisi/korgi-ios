import Foundation

public enum GoalStatus: Equatable, Hashable, Sendable, Codable {
    case active
    case waitingInput
    case paused
    case completed
    case cancelled
    case failed
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "active": self = .active
        case "waiting_input": self = .waitingInput
        case "paused": self = .paused
        case "completed": self = .completed
        case "cancelled": self = .cancelled
        case "failed": self = .failed
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .active: "active"
        case .waitingInput: "waiting_input"
        case .paused: "paused"
        case .completed: "completed"
        case .cancelled: "cancelled"
        case .failed: "failed"
        case .unknown(let value): value
        }
    }

    /// Whether the goal is still live or resumable (`active`, `waiting_input`, or `paused`).
    public var isNonTerminal: Bool {
        switch self {
        case .active, .waitingInput, .paused: true
        case .completed, .cancelled, .failed, .unknown: false
        }
    }

    /// Whether the goal currently owns the chat (`active` or `waiting_input`).
    public var isActiveOrWaiting: Bool {
        switch self {
        case .active, .waitingInput: true
        case .paused, .completed, .cancelled, .failed, .unknown: false
        }
    }

    /// Whether the goal has reached a terminal state (`completed`, `cancelled`, or `failed`).
    public var isTerminal: Bool {
        switch self {
        case .completed, .cancelled, .failed: true
        case .active, .waitingInput, .paused, .unknown: false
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

public enum GoalPauseReason: Equatable, Hashable, Sendable, Codable {
    case budgetReached
    case stagnant
    case userPaused
    case error
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "budget_reached": self = .budgetReached
        case "stagnant": self = .stagnant
        case "user_paused": self = .userPaused
        case "error": self = .error
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .budgetReached: "budget_reached"
        case .stagnant: "stagnant"
        case .userPaused: "user_paused"
        case .error: "error"
        case .unknown(let value): value
        }
    }

    /// Whether resuming should offer a one-tap budget window extension (`+Continue`).
    public var supportsBudgetExtensionContinue: Bool {
        switch self {
        case .budgetReached, .stagnant: true
        case .userPaused, .error, .unknown: false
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

/// A checkpointed autonomous goal with snapshot caps and cumulative counters.
public struct GoalDetail: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String
    public let botId: String?
    public let objective: String
    public let status: GoalStatus
    public let pauseReason: GoalPauseReason?
    public let maxCostUsd: Double
    public let maxSteps: Int
    public let maxDurationSeconds: Int
    public let costUsd: Double
    public let totalSteps: Int
    public let totalTokens: Int
    public let runsCount: Int
    public let stagnantRuns: Int
    public let elapsedSeconds: Int
    public let summary: String?
    public let lastError: String?
    public let startedAt: Date
    public let completedAt: Date?
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        chatId: String,
        botId: String? = nil,
        objective: String,
        status: GoalStatus,
        pauseReason: GoalPauseReason? = nil,
        maxCostUsd: Double,
        maxSteps: Int,
        maxDurationSeconds: Int,
        costUsd: Double = 0,
        totalSteps: Int = 0,
        totalTokens: Int = 0,
        runsCount: Int = 0,
        stagnantRuns: Int = 0,
        elapsedSeconds: Int = 0,
        summary: String? = nil,
        lastError: String? = nil,
        startedAt: Date,
        completedAt: Date? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.botId = botId
        self.objective = objective
        self.status = status
        self.pauseReason = pauseReason
        self.maxCostUsd = maxCostUsd
        self.maxSteps = maxSteps
        self.maxDurationSeconds = maxDurationSeconds
        self.costUsd = costUsd
        self.totalSteps = totalSteps
        self.totalTokens = totalTokens
        self.runsCount = runsCount
        self.stagnantRuns = stagnantRuns
        self.elapsedSeconds = elapsedSeconds
        self.summary = summary
        self.lastError = lastError
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    /// 1-based segment count: while active or waiting, shows the in-flight segment (`runsCount + 1`);
    /// once paused or terminal, shows the number of settled segments (`runsCount`).
    public var displaySegmentCount: Int {
        if status.isActiveOrWaiting {
            return max(1, runsCount + 1)
        }
        return max(0, runsCount)
    }

    public var costProgress: Double {
        guard maxCostUsd > 0 else { return 0 }
        return min(1, max(0, costUsd / maxCostUsd))
    }

    public var stepProgress: Double {
        guard maxSteps > 0 else { return 0 }
        return min(1, max(0, Double(totalSteps) / Double(maxSteps)))
    }

    public var durationProgress: Double {
        guard maxDurationSeconds > 0 else { return 0 }
        return min(1, max(0, Double(elapsedSeconds) / Double(maxDurationSeconds)))
    }

    /// Highest utilization ratio across cost, step, and duration caps (0.0...1.0).
    public var highestBudgetProgress: Double {
        max(costProgress, max(stepProgress, durationProgress))
    }

    /// Decodes a `GoalDetail` from a `data-goal` SSE chunk payload or `goal.updated` JSON object.
    ///
    /// Streamed `data-goal` events rewrite `id` to `"goal:<uuid>"` and place the raw UUID in
    /// `goalId`; this helper normalizes `id` back to the canonical goal UUID before decoding.
    public static func fromStreamData(_ data: JSONValue) -> GoalDetail? {
        guard case .object(var dict) = data else { return nil }

        let canonicalId: String? = {
            if let goalId = dict["goalId"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !goalId.isEmpty
            {
                return goalId
            }
            if let rawId = dict["id"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawId.isEmpty
            {
                if rawId.hasPrefix("goal:") {
                    let stripped = String(rawId.dropFirst("goal:".count))
                    return stripped.isEmpty ? nil : stripped
                }
                return rawId
            }
            return nil
        }()

        guard let canonicalId else { return nil }
        dict["id"] = .string(canonicalId)

        guard let encoded = try? KorgiCoding.makeEncoder().encode(JSONValue.object(dict)) else {
            return nil
        }
        return try? KorgiCoding.makeDecoder().decode(GoalDetail.self, from: encoded)
    }
}

public struct CreateGoalRequest: Equatable, Hashable, Sendable, Codable {
    public let objective: String
    public let messageId: String?
    public let modelId: String?
    public let botId: String?

    public init(
        objective: String,
        messageId: String? = nil,
        modelId: String? = nil,
        botId: String? = nil
    ) {
        self.objective = objective
        self.messageId = messageId
        self.modelId = modelId
        self.botId = botId
    }
}

public struct ResumeGoalRequest: Equatable, Hashable, Sendable, Codable {
    public let extendBudget: Bool
    public let addCostUsd: Double?
    public let addSteps: Int?
    public let addDurationSeconds: Int?

    public init(
        extendBudget: Bool = false,
        addCostUsd: Double? = nil,
        addSteps: Int? = nil,
        addDurationSeconds: Int? = nil
    ) {
        self.extendBudget = extendBudget
        self.addCostUsd = addCostUsd
        self.addSteps = addSteps
        self.addDurationSeconds = addDurationSeconds
    }
}

/// Compact rollup of a chat's todo list for display in the Goal progress banner.
public struct GoalTodoProgress: Equatable, Hashable, Sendable {
    public let completed: Int
    public let inProgress: Int
    public let pending: Int
    public let totalActive: Int

    public var hasTodos: Bool { totalActive > 0 }

    public var fraction: Double {
        guard totalActive > 0 else { return 0 }
        return min(1, max(0, Double(completed) / Double(totalActive)))
    }

    public static func from(todos: [TodoItem]) -> GoalTodoProgress {
        var completed = 0
        var inProgress = 0
        var pending = 0
        for item in todos {
            switch item.status {
            case .completed: completed += 1
            case .inProgress: inProgress += 1
            case .pending, .unknown: pending += 1
            case .cancelled: break
            }
        }
        return GoalTodoProgress(
            completed: completed,
            inProgress: inProgress,
            pending: pending,
            totalActive: completed + inProgress + pending
        )
    }
}
