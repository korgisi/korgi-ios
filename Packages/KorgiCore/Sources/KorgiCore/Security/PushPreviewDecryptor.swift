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
