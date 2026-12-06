import Foundation

public struct VerifiedServer: Equatable, Hashable, Sendable {
    public let serverURL: ServerURL
    public let info: ServerInfo

    public init(serverURL: ServerURL, info: ServerInfo) {
        self.serverURL = serverURL
        self.info = info
    }
}

public enum ServerConnectionError: Error, Equatable, Sendable {
    case invalidURL(ServerURLError)
    case httpsRequired
    case unreachable
    case tlsFailure
    case notAKorgiServer
    case appOutdated(minVersion: String?)
    case serverError(ApiErrorCode)
}

public enum LoginError: Error, Equatable, Sendable {
    case emptyCredentials
    case invalidCredentials
    case rateLimited(retryAfterSeconds: Int?)
    case appOutdated(minVersion: String?)
    case unreachable
    case tlsFailure
    case keychainFailure
    case serverError(ApiErrorCode)
}

public struct CachedBootstrapSnapshot: Equatable, Sendable {
    public let chats: ChatList
    public let bots: [BotSummary]

    public init(chats: ChatList = ChatList(), bots: [BotSummary] = []) {
        self.chats = chats
        self.bots = bots
    }
}

public struct SessionBootstrapSnapshot: Equatable, Sendable {
    public let serverInfo: ServerInfo?
    public let me: Me?
    public let chats: ChatList?
    public let bots: [BotSummary]?
    public let botsConfirmed: Bool
    public let models: ModelList?
    public let isOffline: Bool

    public init(
        serverInfo: ServerInfo? = nil,
        me: Me? = nil,
        chats: ChatList? = nil,
        bots: [BotSummary]? = nil,
        botsConfirmed: Bool = false,
        models: ModelList? = nil,
        isOffline: Bool = false
    ) {
        self.serverInfo = serverInfo
        self.me = me
        self.chats = chats
        self.bots = bots
        self.botsConfirmed = botsConfirmed
        self.models = models
        self.isOffline = isOffline
    }
}
