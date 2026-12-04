import Foundation
import KorgiCore
import KorgiPersistence
import SwiftUI
import Testing
@testable import Korgi

@Suite("Korgi iOS App Target Configuration Tests")
struct KorgiAppTests {
    @Test("App Info.plist configures ATS local networking, korgi URL scheme, and en/ru localizations")
    func infoPlistSecurityAndSchemes() throws {
        let bundle = Bundle.main
        if let ats = bundle.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any] {
            #expect(ats["NSAllowsArbitraryLoads"] as? Bool == false)
            #expect(ats["NSAllowsLocalNetworking"] as? Bool == true)
        }
        if let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
            let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            #expect(schemes.contains(AppConstants.urlScheme))
        }
        #expect((bundle.object(forInfoDictionaryKey: "KorgiAPSEnvironment") as? String) != nil)
        #expect(AppConstants.resolvedAPSEnvironment(bundle: bundle) == .sandbox)
        if let localizations = bundle.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String] {
            #expect(localizations.contains("en"))
            #expect(localizations.contains("ru"))
        }
    }

    @Test("Localizable.xcstrings compiles en and ru bundles with matching translations")
    func compiledLocalizationBundles() throws {
        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let ruPath = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let enBundle = try #require(Bundle(path: enPath))
        let ruBundle = try #require(Bundle(path: ruPath))

        #expect(enBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Settings")
        #expect(ruBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Настройки")
        #expect(enBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Start chat")
        #expect(ruBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Начать чат")
        #expect(enBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Notifications")
        #expect(ruBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Уведомления")
        #expect(enBundle.localizedString(forKey: "settings.row.goal_limits", value: nil, table: nil) == "Goal & Run Limits")
        #expect(ruBundle.localizedString(forKey: "settings.row.goal_limits", value: nil, table: nil) == "Лимиты целей и запусков")
        #expect(enBundle.localizedString(forKey: "settings.row.change_password", value: nil, table: nil) == "Change Password")
        #expect(ruBundle.localizedString(forKey: "settings.row.change_password", value: nil, table: nil) == "Сменить пароль")
    }

    @Test("KorgiLocalization switches NSLocalizedString live between English and Russian")
    @MainActor
    func liveLocalizationSwitching() {
        defer { KorgiLocalization.resetToSystem() }

        KorgiLocalization.setLanguage(.english)
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Settings")
        #expect(Korgi.NSLocalizedString("settings.row.usage", comment: "") == "Usage")

        KorgiLocalization.setLanguage(.russian)
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Настройки")
        #expect(Korgi.NSLocalizedString("settings.row.usage", comment: "") == "Использование")
    }

    @Test("AppSessionController persists appearance, language, and preferred default model")
    @MainActor
    func controllerPreferencesPersistence() throws {
        defer { KorgiLocalization.resetToSystem() }
        let suiteName = "si.korgi.apptests.prefs.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = UserDefaultsServerSessionStore(userDefaults: defaults)
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let prefsStore = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )

        let controller = AppSessionController(
            sessionStore: sessionStore,
            preferencesStore: prefsStore,
            credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
            offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        )

        controller.setAppearance(.dark)
        controller.setLanguage(.russian)
        controller.setPreferredDefaultModel("anthropic/claude-sonnet-4")

        #expect(controller.appAppearance == .dark)
        #expect(controller.appLanguage == .russian)
        #expect(controller.preferredDefaultModelId == "anthropic/claude-sonnet-4")
        #expect(controller.effectiveDefaultModelId == "anthropic/claude-sonnet-4")
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Настройки")

        let reloaded = AppSessionController(
            sessionStore: UserDefaultsServerSessionStore(userDefaults: defaults),
            preferencesStore: UserDefaultsAppPreferencesStore(
                userDefaults: defaults,
                fallbackLanguageProvider: { .english }
            ),
            credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
            offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        )
        #expect(reloaded.appAppearance == .dark)
        #expect(reloaded.appLanguage == .russian)
        #expect(reloaded.preferredDefaultModelId == "anthropic/claude-sonnet-4")
    }

    @Test("SwiftData offline cache initializes on iOS")
    func swiftDataStoreInitializes() async throws {
        let store = try SwiftDataOfflineCacheBackend.makeStore(inMemory: true)
        let server = try ServerURL(rawValue: "https://korgi.example.com")
        let empty = try await store.loadChatList(for: server)
        #expect(empty.pinned.isEmpty)
        #expect(empty.today.isEmpty)
    }

    @Test("ChatScrollMetrics detects overflow and bottom proximity accurately with safeAreaInsets")
    @MainActor
    func chatScrollMetricsSafeAreaInsets() throws {
        guard #available(iOS 18.0, *) else { return }

        // Real iOS ScrollGeometry shape when safeAreaInset(top/bottom) are active:
        // containerSize is the unobscured viewport height (already excluding contentInsets),
        // and contentOffset.y starts at -contentInsets.top.
        let insets = EdgeInsets(top: 134, leading: 0, bottom: 120, trailing: 0)
        let viewport = CGSize(width: 390, height: 590)

        // Short chat: content shorter than unobscured viewport.
        let shortChat = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 220),
            contentInsets: insets,
            containerSize: viewport
        )
        let shortMetrics = ChatScrollMetrics.make(from: shortChat)
        #expect(shortMetrics.isOverflowing == false)
        #expect(shortMetrics.isNearBottom == true)
        #expect(shortMetrics.needsBottomSnap == false)

        // Long chat at the very top.
        let longAtTop = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let topMetrics = ChatScrollMetrics.make(from: longAtTop)
        #expect(topMetrics.isOverflowing == true)
        #expect(topMetrics.isNearBottom == false)
        #expect(topMetrics.needsBottomSnap == true)

        // Long chat scrolled all the way to the bottom:
        // maxScrolledY = 1412 - 590 = 822 => contentOffset.y = 822 - 134 = 688.
        let longAtBottom = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 688),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let bottomMetrics = ChatScrollMetrics.make(from: longAtBottom)
        #expect(bottomMetrics.isOverflowing == true)
        #expect(bottomMetrics.isNearBottom == true)
        #expect(bottomMetrics.needsBottomSnap == false)

        // Long chat scrolled up by 100pt from bottom.
        let longScrolledUp = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 588),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let scrolledUpMetrics = ChatScrollMetrics.make(from: longScrolledUp)
        #expect(scrolledUpMetrics.isOverflowing == true)
        #expect(scrolledUpMetrics.isNearBottom == false)
        #expect(scrolledUpMetrics.needsBottomSnap == true)
    }
}
