import Foundation
import os

/// Non-secret metadata for the single active self-hosted server.
/// Never contains bearer tokens or encryption keys (those live exclusively in `CredentialStore`).
public struct ActiveServerSession: Equatable, Hashable, Sendable, Codable {
    public let serverURL: ServerURL
    public let serverName: String?
    public let serverVersion: String?
    public let minAppVersion: String?
    public let pushFeatureEnabled: Bool?
    public let mcpFeatureEnabled: Bool?
    public let mcpApprovalFeatureEnabled: Bool?
    public let pushConfig: PushConfig?
    public let userId: String?
    public let username: String?
    public let sessionExpiresAt: Date?

    public init(
        serverURL: ServerURL,
        serverName: String? = nil,
        serverVersion: String? = nil,
        minAppVersion: String? = nil,
        pushFeatureEnabled: Bool? = nil,
        mcpFeatureEnabled: Bool? = nil,
        mcpApprovalFeatureEnabled: Bool? = nil,
        pushConfig: PushConfig? = nil,
        userId: String? = nil,
        username: String? = nil,
        sessionExpiresAt: Date? = nil
    ) {
        self.serverURL = serverURL
        self.serverName = serverName
        self.serverVersion = serverVersion
        self.minAppVersion = minAppVersion
        self.pushFeatureEnabled = pushFeatureEnabled
        self.mcpFeatureEnabled = mcpFeatureEnabled
        self.mcpApprovalFeatureEnabled = mcpApprovalFeatureEnabled
        self.pushConfig = pushConfig
        self.userId = userId
        self.username = username
        self.sessionExpiresAt = sessionExpiresAt
    }

    public func updatingServerInfo(_ info: ServerInfo) -> ActiveServerSession {
        ActiveServerSession(
            serverURL: serverURL,
            serverName: info.name,
            serverVersion: info.version,
            minAppVersion: info.minAppVersion,
            pushFeatureEnabled: info.features.push,
            mcpFeatureEnabled: info.features.mcp,
            mcpApprovalFeatureEnabled: info.features.mcpApproval,
            pushConfig: info.push,
            userId: userId,
            username: username,
            sessionExpiresAt: sessionExpiresAt
        )
    }

    public func updatingUser(_ user: Me, expiresAt: Date?) -> ActiveServerSession {
        ActiveServerSession(
            serverURL: serverURL,
            serverName: serverName,
            serverVersion: serverVersion,
            minAppVersion: minAppVersion,
            pushFeatureEnabled: pushFeatureEnabled,
            mcpFeatureEnabled: mcpFeatureEnabled,
            mcpApprovalFeatureEnabled: mcpApprovalFeatureEnabled,
            pushConfig: pushConfig,
            userId: user.id,
            username: user.username,
            sessionExpiresAt: expiresAt
        )
    }

    public func clearingUserSession() -> ActiveServerSession {
        ActiveServerSession(
            serverURL: serverURL,
            serverName: serverName,
            serverVersion: serverVersion,
            minAppVersion: minAppVersion,
            pushFeatureEnabled: pushFeatureEnabled,
            mcpFeatureEnabled: mcpFeatureEnabled,
            mcpApprovalFeatureEnabled: mcpApprovalFeatureEnabled,
            pushConfig: pushConfig,
            userId: nil,
            username: nil,
            sessionExpiresAt: nil
        )
    }
}

public protocol ServerSessionStorage: Sendable {
    func load() -> ActiveServerSession?
    func save(_ session: ActiveServerSession) throws
    func clear()
}

/// Persists non-secret active server metadata in the shared App Group `UserDefaults`
/// so both the main app and the Notification Service Extension agree on the active server URL.
public final class UserDefaultsServerSessionStore: ServerSessionStorage, @unchecked Sendable {
    private static let storageKey = "si.korgi.app.activeServerSession.v1"

    private let defaults: UserDefaults
    private let lock = OSAllocatedUnfairLock()

    public init(suiteName: String? = AppConstants.resolvedAppGroupIdentifier()) {
        if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
            self.defaults = suite
        } else {
            self.defaults = .standard
        }
    }

    public init(userDefaults: UserDefaults) {
        self.defaults = userDefaults
    }

    public func load() -> ActiveServerSession? {
        lock.withLock {
            guard let data = defaults.data(forKey: Self.storageKey) else {
                return nil
            }
            return try? KorgiCoding.makeDecoder().decode(ActiveServerSession.self, from: data)
        }
    }

    public func save(_ session: ActiveServerSession) throws {
        let data = try KorgiCoding.makeEncoder().encode(session)
        lock.withLock {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    public func clear() {
        lock.withLock {
            defaults.removeObject(forKey: Self.storageKey)
        }
    }
}

public final class InMemoryServerSessionStore: ServerSessionStorage, Sendable {
    private let state = OSAllocatedUnfairLock<ActiveServerSession?>(initialState: nil)

    public init(initial: ActiveServerSession? = nil) {
        if let initial {
            state.withLock { $0 = initial }
        }
    }

    public func load() -> ActiveServerSession? {
        state.withLock { $0 }
    }

    public func save(_ session: ActiveServerSession) throws {
        state.withLock { $0 = session }
    }

    public func clear() {
        state.withLock { $0 = nil }
    }
}
