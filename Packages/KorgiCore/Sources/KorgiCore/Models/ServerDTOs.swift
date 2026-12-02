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

    public init(push: Bool, mcp: Bool) {
        self.push = push
        self.mcp = mcp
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
