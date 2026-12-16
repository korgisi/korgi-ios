import CryptoKit
import Foundation
import os

/// Non-secret metadata tracking when the current server's push relay token expires and
/// which relay endpoint / APNs token / environment / serverId it was bound to.
///
/// Secrets (`relayToken`, `encryptionKey`, raw APNs token) are NEVER stored here.
public struct PushRegistrationMetadata: Equatable, Hashable, Sendable, Codable {
    public let relayEndpoint: String?
    public let serverId: String
    public let deviceTokenHash: String
    public let environment: DeviceEnvironment
    public let expiresAt: Date
    public let lastRegisteredAt: Date

    public init(
        relayEndpoint: String? = nil,
        serverId: String,
        deviceTokenHash: String,
        environment: DeviceEnvironment,
        expiresAt: Date,
        lastRegisteredAt: Date
    ) {
        self.relayEndpoint = relayEndpoint
        self.serverId = serverId
        self.deviceTokenHash = deviceTokenHash
        self.environment = environment
        self.expiresAt = expiresAt
        self.lastRegisteredAt = lastRegisteredAt
    }

    public static func hashDeviceToken(_ deviceTokenHex: String) -> String {
        let normalized = deviceTokenHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let digest = SHA256.hash(data: Data(normalized.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

public protocol PushRegistrationMetadataStore: Sendable {
    func load(for serverURL: ServerURL) -> PushRegistrationMetadata?
    func save(_ metadata: PushRegistrationMetadata, for serverURL: ServerURL)
    func clear(for serverURL: ServerURL)
}

public final class UserDefaultsPushRegistrationMetadataStore: PushRegistrationMetadataStore, @unchecked Sendable {
    private static let keyPrefix = "si.korgi.app.pushRegistrationMeta.v1::"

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

    public func load(for serverURL: ServerURL) -> PushRegistrationMetadata? {
        lock.withLock {
            guard let data = defaults.data(forKey: Self.key(for: serverURL)) else {
                return nil
            }
            return try? KorgiCoding.makeDecoder().decode(PushRegistrationMetadata.self, from: data)
        }
    }

    public func save(_ metadata: PushRegistrationMetadata, for serverURL: ServerURL) {
        guard let data = try? KorgiCoding.makeEncoder().encode(metadata) else { return }
        lock.withLock {
            defaults.set(data, forKey: Self.key(for: serverURL))
        }
    }

    public func clear(for serverURL: ServerURL) {
        lock.withLock {
            defaults.removeObject(forKey: Self.key(for: serverURL))
        }
    }

    private static func key(for serverURL: ServerURL) -> String {
        "\(keyPrefix)\(serverURL.absoluteString)"
    }
}

public final class InMemoryPushRegistrationMetadataStore: PushRegistrationMetadataStore, Sendable {
    private let storage = OSAllocatedUnfairLock<[ServerURL: PushRegistrationMetadata]>(initialState: [:])

    public init() {}

    public func load(for serverURL: ServerURL) -> PushRegistrationMetadata? {
        storage.withLock { $0[serverURL] }
    }

    public func save(_ metadata: PushRegistrationMetadata, for serverURL: ServerURL) {
        storage.withLock { $0[serverURL] = metadata }
    }

    public func clear(for serverURL: ServerURL) {
        storage.withLock { _ = $0.removeValue(forKey: serverURL) }
    }
}

public protocol DeviceRegistrationAPI: Sendable {
    func registerDevice(
        _ request: RegisterDeviceRequest,
        at serverURL: ServerURL?
    ) async throws(KorgiAPIError) -> Device

    func unregisterDevice(
        token: String,
        at serverURL: ServerURL?
    ) async throws(KorgiAPIError) -> OkResponse
}

extension KorgiAPIClient: DeviceRegistrationAPI {}

public enum PushRegistrationOutcome: Equatable, Sendable {
    case skippedPushDisabled
    case registered(device: Device, refreshedRelayToken: Bool, expiresAt: Date)
}

public enum PushRegistrationCoordinatorError: Error, Equatable, Sendable {
    case cancelled
    case relayFailed(PushRelayError)
    case serverFailed(KorgiAPIError)
    case keychainFailure
}

/// Formats a BCP 47 locale tag accepted by `POST /api/v1/devices` (`minLength: 2, maxLength: 35`).
public enum DeviceLocaleFormatter {
    public static func bcp47Identifier(from locale: Locale = .current) -> String {
        let raw = locale.identifier(.bcp47)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = raw.isEmpty ? "en" : raw
        if candidate.count < 2 {
            return "en"
        }
        return String(candidate.prefix(35))
    }
}

/// Orchestrates stateless push relay token acquisition/refresh, 32-byte AES-256 Keychain key
/// generation, and `POST /api/v1/devices` registration against the active Korgi server.
public final class PushRegistrationCoordinator: Sendable {
    /// Refresh relay tokens when they are within 7 days of expiry (or already expired).
    public static let defaultRefreshLeadTime: TimeInterval = 7 * 24 * 60 * 60

    private let relayClient: any PushRelayClientProtocol
    private let deviceAPI: any DeviceRegistrationAPI
    private let credentialStore: CredentialStore
    private let metadataStore: any PushRegistrationMetadataStore
    private let refreshLeadTime: TimeInterval
    private let now: @Sendable () -> Date

    public init(
        relayClient: any PushRelayClientProtocol = PushRelayClient(),
        deviceAPI: any DeviceRegistrationAPI,
        credentialStore: CredentialStore,
        metadataStore: any PushRegistrationMetadataStore = UserDefaultsPushRegistrationMetadataStore(),
        refreshLeadTime: TimeInterval = PushRegistrationCoordinator.defaultRefreshLeadTime,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.relayClient = relayClient
        self.deviceAPI = deviceAPI
        self.credentialStore = credentialStore
        self.metadataStore = metadataStore
        self.refreshLeadTime = max(0, refreshLeadTime)
        self.now = now
    }

    public static func isPushSupported(
        pushFeatureEnabled: Bool?,
        pushConfig: PushConfig?
    ) -> PushConfig? {
        guard pushFeatureEnabled == true,
              let pushConfig,
              !pushConfig.relayUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !pushConfig.serverId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return nil
        }
        return pushConfig
    }

    public func needsRelayRefresh(
        for serverURL: ServerURL,
        relayEndpoint: String,
        deviceTokenHex: String,
        environment: DeviceEnvironment,
        serverId: String
    ) -> Bool {
        guard let existingRelayToken = try? credentialStore.pushRelayToken(for: serverURL),
              !existingRelayToken.isEmpty,
              let meta = metadataStore.load(for: serverURL),
              let storedRelayEndpoint = meta.relayEndpoint,
              !storedRelayEndpoint.isEmpty
        else {
            return true
        }
        let normalizedServerId = serverId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokenHash = PushRegistrationMetadata.hashDeviceToken(deviceTokenHex)
        if storedRelayEndpoint != relayEndpoint ||
            meta.serverId != normalizedServerId ||
            meta.deviceTokenHash != tokenHash ||
            meta.environment != environment
        {
            return true
        }
        let refreshThreshold = meta.expiresAt.addingTimeInterval(-refreshLeadTime)
        return now() >= refreshThreshold
    }

    public func registerIfSupported(
        serverURL: ServerURL,
        pushFeatureEnabled: Bool?,
        pushConfig: PushConfig?,
        deviceTokenHex: String,
        environment: DeviceEnvironment,
        locale: String = DeviceLocaleFormatter.bcp47Identifier(),
        shouldCommit: @Sendable () -> Bool = { true }
    ) async throws(PushRegistrationCoordinatorError) -> PushRegistrationOutcome {
        guard let config = Self.isPushSupported(
            pushFeatureEnabled: pushFeatureEnabled,
            pushConfig: pushConfig
        ) else {
            return .skippedPushDisabled
        }

        let normalizedRelayEndpoint: String
        do {
            normalizedRelayEndpoint = try PushRelayClient.registerEndpointURL(from: config.relayUrl).absoluteString
        } catch let error {
            throw .relayFailed(error)
        }

        let normalizedServerId = config.serverId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tokenHash = PushRegistrationMetadata.hashDeviceToken(deviceTokenHex)

        let relayToken: String
        let expiresAt: Date
        let refreshedRelayToken: Bool

        if needsRelayRefresh(
            for: serverURL,
            relayEndpoint: normalizedRelayEndpoint,
            deviceTokenHex: deviceTokenHex,
            environment: environment,
            serverId: normalizedServerId
        ) {
            if Task.isCancelled || !shouldCommit() {
                throw .cancelled
            }
            let relayResponse: PushRelayRegisterResponse
            do {
                relayResponse = try await relayClient.register(
                    relayUrl: config.relayUrl,
                    request: PushRelayRegisterRequest(
                        deviceToken: deviceTokenHex,
                        environment: environment,
                        serverId: normalizedServerId
                    )
                )
            } catch let error {
                throw .relayFailed(error)
            }

            relayToken = relayResponse.relayToken
            expiresAt = relayResponse.expiresAt
            refreshedRelayToken = true
        } else {
            guard let storedToken = try? credentialStore.pushRelayToken(for: serverURL),
                  let meta = metadataStore.load(for: serverURL)
            else {
                throw .keychainFailure
            }
            relayToken = storedToken
            expiresAt = meta.expiresAt
            refreshedRelayToken = false
        }

        if Task.isCancelled || !shouldCommit() {
            throw .cancelled
        }

        // Never transmit a 32-byte AES preview key over plain HTTP (local network LAN servers).
        // Over HTTPS, prepare the key in memory and persist only after the server accepts the device
        // registration so cancelled/stale attempts cannot write secrets after logout.
        let pendingNewEncryptionKey: Data?
        let encryptionKeyBase64: String?
        if serverURL.scheme.lowercased() == "https" {
            let existingKey: Data?
            do {
                existingKey = try credentialStore.pushEncryptionKey(for: serverURL)
            } catch {
                throw .keychainFailure
            }
            if let existingKey {
                pendingNewEncryptionKey = nil
                encryptionKeyBase64 = existingKey.base64EncodedString()
            } else {
                let symmetricKey = SymmetricKey(size: .bits256)
                let generated = symmetricKey.withUnsafeBytes { Data($0) }
                pendingNewEncryptionKey = generated
                encryptionKeyBase64 = generated.base64EncodedString()
            }
        } else {
            pendingNewEncryptionKey = nil
            encryptionKeyBase64 = nil
        }

        let device: Device
        do {
            device = try await deviceAPI.registerDevice(
                RegisterDeviceRequest(
                    token: relayToken,
                    platform: "ios",
                    environment: environment,
                    locale: locale,
                    encryptionKey: encryptionKeyBase64
                ),
                at: serverURL
            )
        } catch let error {
            throw .serverFailed(error)
        }

        if Task.isCancelled || !shouldCommit() {
            throw .cancelled
        }

        // Commit new Keychain secrets & metadata only after POST /api/v1/devices succeeds
        // so a failed device POST never leaves a mismatched (relayToken, metadata) pair.
        do {
            if refreshedRelayToken {
                try credentialStore.savePushRelayToken(relayToken, for: serverURL)
            }
            if let pendingNewEncryptionKey {
                try credentialStore.savePushEncryptionKey(pendingNewEncryptionKey, for: serverURL)
            }
        } catch {
            throw .keychainFailure
        }

        metadataStore.save(
            PushRegistrationMetadata(
                relayEndpoint: normalizedRelayEndpoint,
                serverId: normalizedServerId,
                deviceTokenHash: tokenHash,
                environment: environment,
                expiresAt: expiresAt,
                lastRegisteredAt: now()
            ),
            for: serverURL
        )

        return .registered(
            device: device,
            refreshedRelayToken: refreshedRelayToken,
            expiresAt: expiresAt
        )
    }

    public func clearMetadata(for serverURL: ServerURL) {
        metadataStore.clear(for: serverURL)
    }
}
