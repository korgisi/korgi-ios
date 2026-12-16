import Foundation

public enum AppConstants {
    public static let bundleIdentifier = "si.korgi.app"
    public static let notificationServiceBundleIdentifier = "si.korgi.app.notification-service"
    public static let appGroupIdentifier = "group.si.korgi.app"
    public static let urlScheme = "korgi"
    public static let mcpOAuthCallbackHost = "mcp-auth"
    public static let keychainService = "si.korgi.app.credentials"
    public static let defaultMaxCachedChats = 20

    public static let githubURL = URL(string: "https://github.com/korgisi/korgi")!
    public static let selfHostingDocsURL = URL(string: "https://korgi.si/docs")!
    public static let privacyPolicyURL = URL(string: "https://korgi.si/privacy")!
    public static let termsURL = URL(string: "https://korgi.si/terms")!
    public static let supportURL = URL(string: "https://korgi.si/support")!
    public static let supportEmail = "sup@korgi.si"
    public static let supportMailtoURL = URL(string: "mailto:sup@korgi.si")!

    public static func appBuildNumber(bundle: Bundle = .main) -> String {
        if let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
           !build.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return build
        }
        return "1"
    }

    public static func resolvedAppGroupIdentifier(bundle: Bundle = .main) -> String {
        if let value = bundle.object(forInfoDictionaryKey: "KorgiAppGroup") as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return appGroupIdentifier
    }

    public static func resolvedKeychainAccessGroup(bundle: Bundle = .main) -> String? {
        if let value = bundle.object(forInfoDictionaryKey: "KorgiKeychainAccessGroup") as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") {
                return trimmed
            }
        }
        return nil
    }

    public static func debugDefaultServerURL(bundle: Bundle = .main) -> String? {
        #if DEBUG
        if let value = bundle.object(forInfoDictionaryKey: "KorgiDebugDefaultServerURL") as? String {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        #endif
        return nil
    }

    public static func resolvedAPSEnvironment(bundle: Bundle = .main) -> DeviceEnvironment {
        if let value = bundle.object(forInfoDictionaryKey: "KorgiAPSEnvironment") as? String {
            let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized == "production" {
                return .production
            }
            if normalized == "development" || normalized == "sandbox" {
                return .sandbox
            }
        }
        #if DEBUG
        return .sandbox
        #else
        return .production
        #endif
    }
}
