import CryptoKit
import Foundation

public struct DecryptedPushPreview: Equatable, Hashable, Sendable, Codable {
    public let title: String
    public let subtitle: String?
    public let body: String?

    public init(title: String, subtitle: String? = nil, body: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
    }
}

public enum PushPreviewDecryptionError: Error, Equatable, Sendable {
    case invalidKeyLength(Int)
    case invalidBase64
    case invalidCiphertext
    case decryptionFailed
    case invalidPayloadJSON
}

/// Decrypts AES-256-GCM encrypted push previews produced by the Korgi server.
/// Wire format: `base64(12-byte nonce || ciphertext || 16-byte tag)`.
public enum PushPreviewDecryptor {
    public static func decrypt(
        encryptedBase64: String,
        key: Data
    ) throws(PushPreviewDecryptionError) -> DecryptedPushPreview {
        guard key.count == CredentialStore.pushEncryptionKeyByteCount else {
            throw .invalidKeyLength(key.count)
        }
        guard let combined = Data(base64Encoded: encryptedBase64.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw .invalidBase64
        }
        let sealedBox: AES.GCM.SealedBox
        do {
            sealedBox = try AES.GCM.SealedBox(combined: combined)
        } catch {
            throw .invalidCiphertext
        }
        let plaintext: Data
        do {
            plaintext = try AES.GCM.open(sealedBox, using: SymmetricKey(data: key))
        } catch {
            throw .decryptionFailed
        }
        do {
            return try KorgiCoding.makeDecoder().decode(DecryptedPushPreview.self, from: plaintext)
        } catch {
            throw .invalidPayloadJSON
        }
    }
}

/// Output produced for the Notification Service Extension when applying encrypted preview
/// decryption and thread grouping to an incoming APNs notification.
public struct ProcessedPushNotificationContent: Equatable, Hashable, Sendable {
    public let title: String
    public let subtitle: String
    public let body: String
    public let threadIdentifier: String?
    public let didDecryptPreview: Bool

    public init(
        title: String,
        subtitle: String,
        body: String,
        threadIdentifier: String?,
        didDecryptPreview: Bool
    ) {
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.threadIdentifier = threadIdentifier
        self.didDecryptPreview = didDecryptPreview
    }
}

/// Shared Notification Service Extension content processor.
/// Decrypts `userInfo["encrypted"]` offline using the active server's 32-byte key in
/// `CredentialStore`, and falls back to the generic `aps.alert` content whenever decryption
/// is unavailable or fails.
public enum PushNotificationContentProcessor {
    public static func process(
        userInfo: [AnyHashable: Any],
        fallbackTitle: String,
        fallbackSubtitle: String,
        fallbackBody: String,
        fallbackThreadIdentifier: String,
        sessionStore: any ServerSessionStorage,
        credentialStore: CredentialStore
    ) -> ProcessedPushNotificationContent {
        let payload = PushNotificationPayload.parse(userInfo: userInfo)
        let resolvedThreadId: String? = {
            if !fallbackThreadIdentifier.isEmpty {
                return fallbackThreadIdentifier
            }
            return payload?.threadId ?? payload?.chatId
        }()

        guard let encrypted = userInfo["encrypted"] as? String,
              !encrypted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let activeServerURL = sessionStore.load()?.serverURL,
              let key = try? credentialStore.pushEncryptionKey(for: activeServerURL),
              let preview = try? PushPreviewDecryptor.decrypt(encryptedBase64: encrypted, key: key)
        else {
            return ProcessedPushNotificationContent(
                title: fallbackTitle,
                subtitle: fallbackSubtitle,
                body: fallbackBody,
                threadIdentifier: resolvedThreadId,
                didDecryptPreview: false
            )
        }

        return ProcessedPushNotificationContent(
            title: preview.title,
            subtitle: preview.subtitle ?? "",
            body: preview.body ?? "",
            threadIdentifier: resolvedThreadId,
            didDecryptPreview: true
        )
    }
}
