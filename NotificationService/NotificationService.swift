import Foundation
import KorgiCore
import UserNotifications

/// Decrypts end-to-end AES-256-GCM notification previews using the 32-byte key stored
/// in the shared App Group Keychain for the active server.
///
/// Falls back to the generic `aps.alert` provided by the server when decryption is unavailable.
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

        let sessionStore = UserDefaultsServerSessionStore(suiteName: AppConstants.resolvedAppGroupIdentifier())
        let credentials = CredentialStore(
            keychain: SystemKeychainStore(
                service: AppConstants.keychainService,
                accessGroup: AppConstants.resolvedKeychainAccessGroup()
            )
        )

        let processed = PushNotificationContentProcessor.process(
            userInfo: request.content.userInfo,
            fallbackTitle: mutableContent.title,
            fallbackSubtitle: mutableContent.subtitle,
            fallbackBody: mutableContent.body,
            fallbackThreadIdentifier: mutableContent.threadIdentifier,
            sessionStore: sessionStore,
            credentialStore: credentials
        )

        mutableContent.title = processed.title
        mutableContent.subtitle = processed.subtitle
        mutableContent.body = processed.body
        if let threadIdentifier = processed.threadIdentifier, !threadIdentifier.isEmpty {
            mutableContent.threadIdentifier = threadIdentifier
        }
    }

    override func serviceExtensionTimeWillExpire() {
        if let contentHandler, let bestAttemptContent {
            contentHandler(bestAttemptContent)
        }
    }
}
