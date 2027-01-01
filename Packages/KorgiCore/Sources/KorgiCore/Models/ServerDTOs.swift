import Foundation

public struct PushConfig: Equatable, Hashable, Sendable, Codable {
    public let relayUrl: String
    public let serverId: String

    public init(relayUrl: String, serverId: String) {
        self.relayUrl = relayUrl
        self.serverId = serverId
    }
}

public struct ServerFeatures: Equatable, Hashable, Sendable, Codable {
    public let push: Bool
    public let mcp: Bool
    public let mcpApproval: Bool

    public init(push: Bool, mcp: Bool, mcpApproval: Bool = false) {
        self.push = push
        self.mcp = mcp
        self.mcpApproval = mcpApproval
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.push = try container.decode(Bool.self, forKey: .push)
        self.mcp = try container.decode(Bool.self, forKey: .mcp)
        self.mcpApproval = try container.decodeIfPresent(Bool.self, forKey: .mcpApproval) ?? false
    }
}

public struct ServerInfo: Equatable, Hashable, Sendable, Codable {
    public let name: String
    public let version: String
    public let minAppVersion: String?
    public let features: ServerFeatures
    public let push: PushConfig?

    public init(
        name: String,
        version: String,
        minAppVersion: String?,
        features: ServerFeatures,
        push: PushConfig? = nil
    ) {
        self.name = name
        self.version = version
        self.minAppVersion = minAppVersion
        self.features = features
        self.push = push
    }
}
