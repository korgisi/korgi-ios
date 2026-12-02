import Foundation
import KorgiCore
import UserNotifications

/// Decrypts end-to-end AES-256-GCM notification previews using the 32-byte key stored
/// in the shared App Group Keychain for the active server.
///
/// Falls back to the generic alert provided by the server when decryption is unavailable.
final class NotificationService: UNNotificationServiceExtension {
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var bestAttemptContent: UNMutableNotificationContent?

    override func didReceive(
        _ request: UNNotificationRequest,
        withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
    ) {
        self.contentHandler = contentHandler
        let mutableContent = (request.content.mutableCopy() as? UNMutableNotificationContent)
            ?? UNMutableNotificationContent()
        self.bestAttemptContent = mutableContent

        defer {
            contentHandler(mutableContent)
        }

        guard let encrypted = request.content.userInfo["encrypted"] as? String,
              !encrypted.isEmpty
        else {
            return
        }

        let sessionStore = UserDefaultsServerSessionStore(suiteName: AppConstants.appGroupIdentifier)
        guard let activeServerURL = sessionStore.load()?.serverURL else {
            return
        }

        let credentials = CredentialStore(
            keychain: SystemKeychainStore(
                service: AppConstants.keychainService,
                accessGroup: AppConstants.resolvedKeychainAccessGroup()
            )
        )

        guard let key = try? credentials.pushEncryptionKey(for: activeServerURL),
              let preview = try? PushPreviewDecryptor.decrypt(encryptedBase64: encrypted, key: key)
        else {
            return
        }

        mutableContent.title = preview.title
        if let subtitle = preview.subtitle {
            mutableContent.subtitle = subtitle
        }
        if let body = preview.body {
            mutableContent.body = body
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttemptContent {
            contentHandler(bestAttemptContent)
        }
    }
}
