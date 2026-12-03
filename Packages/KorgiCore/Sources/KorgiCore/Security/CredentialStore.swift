import CryptoKit
import Foundation

/// Server-scoped Keychain storage for sensitive secrets:
/// - Bearer session token (`token`)
/// - 32-byte AES-256-GCM push notification preview key (`encryptionKey`)
///
/// Secrets are strictly scoped to the normalized `ServerURL` and are never written to `UserDefaults`.
public final class CredentialStore: Sendable {
    public static let pushEncryptionKeyByteCount = 32

    private let keychain: any KeychainStore

    public init(keychain: any KeychainStore = SystemKeychainStore()) {
        self.keychain = keychain
    }

    // MARK: - Bearer Session Token

    public func saveSessionToken(_ token: String, for serverURL: ServerURL) throws {
        guard let data = token.data(using: .utf8), !data.isEmpty else {
            throw KeychainError.invalidData
        }
        try keychain.set(data, account: Self.sessionTokenAccount(for: serverURL))
    }

    public func sessionToken(for serverURL: ServerURL) throws -> String? {
        guard let data = try keychain.data(for: Self.sessionTokenAccount(for: serverURL)) else {
            return nil
        }
        guard let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw KeychainError.invalidData
        }
        return token
    }

    public func deleteSessionToken(for serverURL: ServerURL) throws {
        try keychain.delete(account: Self.sessionTokenAccount(for: serverURL))
    }

    // MARK: - Push Preview AES-256-GCM Encryption Key

    public func savePushEncryptionKey(_ key: Data, for serverURL: ServerURL) throws {
        guard key.count == Self.pushEncryptionKeyByteCount else {
            throw KeychainError.invalidEncryptionKeyLength(key.count)
        }
        try keychain.set(key, account: Self.pushEncryptionKeyAccount(for: serverURL))
    }

    public func pushEncryptionKey(for serverURL: ServerURL) throws -> Data? {
        guard let data = try keychain.data(for: Self.pushEncryptionKeyAccount(for: serverURL)) else {
            return nil
        }
        guard data.count == Self.pushEncryptionKeyByteCount else {
            throw KeychainError.invalidEncryptionKeyLength(data.count)
        }
        return data
    }

    public func pushEncryptionKeyBase64(for serverURL: ServerURL) throws -> String? {
        try pushEncryptionKey(for: serverURL)?.base64EncodedString()
    }

    /// Returns the existing 32-byte key for `serverURL`, or generates and persists a fresh one.
    @discardableResult
    public func loadOrGeneratePushEncryptionKey(for serverURL: ServerURL) throws -> Data {
        if let existing = try pushEncryptionKey(for: serverURL) {
            return existing
        }
        let symmetricKey = SymmetricKey(size: .bits256)
        let rawKey = symmetricKey.withUnsafeBytes { Data($0) }
        try savePushEncryptionKey(rawKey, for: serverURL)
        return rawKey
    }

    public func deletePushEncryptionKey(for serverURL: ServerURL) throws {
        try keychain.delete(account: Self.pushEncryptionKeyAccount(for: serverURL))
    }

    // MARK: - Push Relay Device Token

    public func savePushRelayToken(_ token: String, for serverURL: ServerURL) throws {
        guard let data = token.data(using: .utf8), !data.isEmpty else {
            throw KeychainError.invalidData
        }
        try keychain.set(data, account: Self.pushRelayTokenAccount(for: serverURL))
    }

    public func pushRelayToken(for serverURL: ServerURL) throws -> String? {
        guard let data = try keychain.data(for: Self.pushRelayTokenAccount(for: serverURL)) else {
            return nil
        }
        guard let token = String(data: data, encoding: .utf8), !token.isEmpty else {
            throw KeychainError.invalidData
        }
        return token
    }

    public func deletePushRelayToken(for serverURL: ServerURL) throws {
        try keychain.delete(account: Self.pushRelayTokenAccount(for: serverURL))
    }

    public func clearAllCredentials(for serverURL: ServerURL) throws {
        try deleteSessionToken(for: serverURL)
        try deletePushEncryptionKey(for: serverURL)
        try deletePushRelayToken(for: serverURL)
    }

    // MARK: - Scoped Account Keys

    public static func sessionTokenAccount(for serverURL: ServerURL) -> String {
        "session-token::\(serverURL.absoluteString)"
    }

    public static func pushEncryptionKeyAccount(for serverURL: ServerURL) -> String {
        "push-encryption-key::\(serverURL.absoluteString)"
    }

    public static func pushRelayTokenAccount(for serverURL: ServerURL) -> String {
        "push-relay-token::\(serverURL.absoluteString)"
    }
}
