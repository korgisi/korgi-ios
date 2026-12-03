import Foundation
import KorgiCore
import UIKit
import UserNotifications

enum PushPermissionState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case provisional
    case ephemeral

    init(status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .authorized: self = .authorized
        case .denied: self = .denied
        case .provisional: self = .provisional
        case .ephemeral: self = .ephemeral
        @unknown default: self = .denied
        }
    }

    var canReceivePushes: Bool {
        switch self {
        case .authorized, .provisional, .ephemeral: true
        case .notDetermined, .denied: false
        }
    }
}

/// Coordinates UIKit APNs delegate callbacks and `UNUserNotificationCenterDelegate` events with
/// the SwiftUI `AppSessionController`, safely buffering cold-launch push taps and device tokens
/// received before the controller attaches.
@MainActor
final class AppPushBridge {
    static let shared = AppPushBridge()

    private(set) var latestDeviceTokenHex: String?
    private(set) var lastRegistrationError: String?
    private var pendingTaps: [PushNotificationPayload] = []

    var onDeviceToken: ((String) -> Void)?
    var onPushTap: ((PushNotificationPayload) -> Void)?
    var shouldSuppressForegroundBanner: ((PushNotificationPayload?) -> Bool)?

    private init() {}

    func attach(
        onDeviceToken: @escaping (String) -> Void,
        onPushTap: @escaping (PushNotificationPayload) -> Void,
        shouldSuppressForegroundBanner: @escaping (PushNotificationPayload?) -> Bool
    ) {
        self.onDeviceToken = onDeviceToken
        self.onPushTap = onPushTap
        self.shouldSuppressForegroundBanner = shouldSuppressForegroundBanner

        if let token = latestDeviceTokenHex {
            onDeviceToken(token)
        }
        if !pendingTaps.isEmpty {
            let queued = pendingTaps
            pendingTaps.removeAll()
            for payload in queued {
                onPushTap(payload)
            }
        }
    }

    func receiveDeviceToken(_ tokenHex: String) {
        latestDeviceTokenHex = tokenHex
        lastRegistrationError = nil
        onDeviceToken?(tokenHex)
    }

    func receiveRegistrationFailure(_ error: any Error) {
        lastRegistrationError = error.localizedDescription
    }

    func receivePushTap(_ payload: PushNotificationPayload) {
        if let onPushTap {
            onPushTap(payload)
        } else {
            pendingTaps.append(payload)
        }
    }

    func foregroundPresentationOptions(
        for payload: PushNotificationPayload?
    ) -> UNNotificationPresentationOptions {
        if shouldSuppressForegroundBanner?(payload) == true {
            return []
        }
        return [.banner, .sound, .badge]
    }
}

/// UIKit app delegate wired via `@UIApplicationDelegateAdaptor` for APNs registration and
/// `UNUserNotificationCenterDelegate` cold/warm tap routing.
final class KorgiAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let hex = deviceToken.apnsHexToken
        Task { @MainActor in
            AppPushBridge.shared.receiveDeviceToken(hex)
        }
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: any Error
    ) {
        Task { @MainActor in
            AppPushBridge.shared.receiveRegistrationFailure(error)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let payload = PushNotificationPayload.parse(userInfo: notification.request.content.userInfo)
        return await MainActor.run {
            AppPushBridge.shared.foregroundPresentationOptions(for: payload)
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier else {
            return
        }
        guard let payload = PushNotificationPayload.parse(userInfo: response.notification.request.content.userInfo) else {
            return
        }
        await MainActor.run {
            AppPushBridge.shared.receivePushTap(payload)
        }
    }
}

/// Helper wrapping `UNUserNotificationCenter` permissions, APNs registration trigger,
/// delivered-notification cleanup, and icon badge synchronization.
enum SystemPushManager {
    /// Nonisolated so `UNNotificationSettings` (non-`Sendable` on iOS 18 SDK / Xcode 16)
    /// is never sent across actor boundaries; only the `Sendable` `PushPermissionState` crosses.
    static func permissionState() async -> PushPermissionState {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return PushPermissionState(status: settings.authorizationStatus)
    }

    @MainActor
    static func requestAuthorizationAndRegister() async -> PushPermissionState {
        let center = UNUserNotificationCenter.current()
        let current = await permissionState()
        switch current {
        case .authorized, .provisional, .ephemeral:
            UIApplication.shared.registerForRemoteNotifications()
            return current
        case .denied:
            return .denied
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
            let updated = await permissionState()
            if granted || updated.canReceivePushes {
                UIApplication.shared.registerForRemoteNotifications()
            }
            return updated
        }
    }

    @MainActor
    static func registerIfAlreadyAuthorized() async -> PushPermissionState {
        let state = await permissionState()
        if state.canReceivePushes {
            UIApplication.shared.registerForRemoteNotifications()
        }
        return state
    }

    static func updateBadgeCount(_ count: Int) {
        let clamped = max(0, count)
        Task {
            try? await UNUserNotificationCenter.current().setBadgeCount(clamped)
        }
    }

    static func clearDeliveredNotification(notificationId: String) {
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let matchingIds = delivered.compactMap { notification -> String? in
                if notification.request.identifier == notificationId {
                    return notification.request.identifier
                }
                if (notification.request.content.userInfo["notificationId"] as? String) == notificationId {
                    return notification.request.identifier
                }
                return nil
            }
            if !matchingIds.isEmpty {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: matchingIds)
            }
        }
    }

    static func clearDeliveredNotifications(forChatId chatId: String) {
        UNUserNotificationCenter.current().getDeliveredNotifications { delivered in
            let matchingIds = delivered.compactMap { notification -> String? in
                let content = notification.request.content
                if content.threadIdentifier == chatId {
                    return notification.request.identifier
                }
                if (content.userInfo["chatId"] as? String) == chatId {
                    return notification.request.identifier
                }
                return nil
            }
            if !matchingIds.isEmpty {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: matchingIds)
            }
        }
    }

    static func clearAllDeliveredNotifications() {
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }
}
