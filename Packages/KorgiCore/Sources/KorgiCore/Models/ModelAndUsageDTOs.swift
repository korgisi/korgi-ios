import Foundation

public struct ModelCapabilities: Equatable, Hashable, Sendable, Codable {
    public let tools: Bool
    public let images: Bool
    public let reasoning: Bool

    public init(tools: Bool, images: Bool, reasoning: Bool) {
        self.tools = tools
        self.images = images
        self.reasoning = reasoning
    }
}

public struct ModelPricing: Equatable, Hashable, Sendable, Codable {
    public let prompt: Double?
    public let completion: Double?

    public init(prompt: Double?, completion: Double?) {
        self.prompt = prompt
        self.completion = completion
    }
}

public struct ModelOption: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let contextLength: Int?
    public let pricing: ModelPricing
    public let capabilities: ModelCapabilities

    public init(
        id: String,
        name: String,
        contextLength: Int?,
        pricing: ModelPricing,
        capabilities: ModelCapabilities
    ) {
        self.id = id
        self.name = name
        self.contextLength = contextLength
        self.pricing = pricing
        self.capabilities = capabilities
    }
}

public struct ModelList: Equatable, Hashable, Sendable, Codable {
    public let defaultModel: String
    public let models: [ModelOption]

    public init(defaultModel: String, models: [ModelOption]) {
        self.defaultModel = defaultModel
        self.models = models
    }
}

public struct UsageTotals: Equatable, Hashable, Sendable, Codable {
    public let runs: Int
    public let requests: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let totalTokens: Int
    public let costUsd: Double

    public init(
        runs: Int,
        requests: Int,
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        costUsd: Double
    ) {
        self.runs = runs
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.costUsd = costUsd
    }
}

public struct UsageEntry: Equatable, Hashable, Sendable, Codable {
    public let date: String
    public let model: String
    public let botId: String?
    public let botName: String?
    public let runs: Int
    public let requests: Int
    public let inputTokens: Int
    public let outputTokens: Int
    public let totalTokens: Int
    public let costUsd: Double

    public init(
        date: String,
        model: String,
        botId: String? = nil,
        botName: String? = nil,
        runs: Int,
        requests: Int,
        inputTokens: Int,
        outputTokens: Int,
        totalTokens: Int,
        costUsd: Double
    ) {
        self.date = date
        self.model = model
        self.botId = botId
        self.botName = botName
        self.runs = runs
        self.requests = requests
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.totalTokens = totalTokens
        self.costUsd = costUsd
    }
}

public struct Usage: Equatable, Hashable, Sendable, Codable {
    public let from: String
    public let to: String
    public let totals: UsageTotals
    public let entries: [UsageEntry]

    public init(from: String, to: String, totals: UsageTotals, entries: [UsageEntry]) {
        self.from = from
        self.to = to
        self.totals = totals
        self.entries = entries
    }
}
