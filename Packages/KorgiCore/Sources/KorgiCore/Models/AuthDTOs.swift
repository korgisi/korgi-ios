import Foundation

public struct Me: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let username: String

    public init(id: String, username: String) {
        self.id = id
        self.username = username
    }
}

public struct LoginRequest: Equatable, Hashable, Sendable, Codable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct LoginResponse: Equatable, Hashable, Sendable, Codable {
    public let token: String
    public let expiresAt: Date
    public let user: Me

    public init(token: String, expiresAt: Date, user: Me) {
        self.token = token
        self.expiresAt = expiresAt
        self.user = user
    }
}

public struct ChangePasswordRequest: Equatable, Hashable, Sendable, Codable {
    public let currentPassword: String
    public let newPassword: String
    public let signOutOtherSessions: Bool

    public init(
        currentPassword: String,
        newPassword: String,
        signOutOtherSessions: Bool = false
    ) {
        self.currentPassword = currentPassword
        self.newPassword = newPassword
        self.signOutOtherSessions = signOutOtherSessions
    }
}

public struct ChangePasswordResponse: Equatable, Hashable, Sendable, Codable {
    public let ok: Bool
    public let signedOutSessions: Int

    public init(ok: Bool = true, signedOutSessions: Int) {
        self.ok = ok
        self.signedOutSessions = signedOutSessions
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
        self.signedOutSessions = try container.decode(Int.self, forKey: .signedOutSessions)
    }
}

public struct OkResponse: Equatable, Hashable, Sendable, Codable {
    public let ok: Bool

    public init(ok: Bool = true) {
        self.ok = ok
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ok = try container.decodeIfPresent(Bool.self, forKey: .ok) ?? true
    }
}
