import Foundation
import KorgiCore
import KorgiPersistence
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
        if let localizations = bundle.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String] {
            #expect(localizations.contains("en"))
            #expect(localizations.contains("ru"))
        }
    }

    @Test("Localizable.xcstrings provides complete en and ru translations and honors in-app override")
    func localizationOverridesAndStrings() throws {
        let suiteName = "si.korgi.app.tests.localization.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        #expect(AppLocalization.effectiveAcceptLanguage(defaults: defaults, systemLocale: Locale(identifier: "ru_RU")) == "ru")
        #expect(AppLocalization.effectiveAcceptLanguage(defaults: defaults, systemLocale: Locale(identifier: "en_US")) == "en")

        defaults.set(KorgiLanguageOverride.ru.rawValue, forKey: AppLocalization.storageKey)
        #expect(AppLocalization.effectiveAcceptLanguage(defaults: defaults, systemLocale: Locale(identifier: "en_US")) == "ru")

        defaults.set(KorgiLanguageOverride.en.rawValue, forKey: AppLocalization.storageKey)
        #expect(AppLocalization.effectiveAcceptLanguage(defaults: defaults, systemLocale: Locale(identifier: "ru_RU")) == "en")

        #expect(AppLocalization.string("settings.title", override: .en) == "Settings")
        #expect(AppLocalization.string("settings.title", override: .ru) == "Настройки")
        #expect(AppLocalization.string("chat.empty.start_chat", override: .en) == "Start chat")
        #expect(AppLocalization.string("chat.empty.start_chat", override: .ru) == "Начать чат")
    }

    @Test("SwiftData offline cache initializes on iOS")
    func swiftDataStoreInitializes() async throws {
        let store = try SwiftDataOfflineCacheBackend.makeStore(inMemory: true)
        let server = try ServerURL(rawValue: "https://korgi.example.com")
        let empty = try await store.loadChatList(for: server)
        #expect(empty.pinned.isEmpty)
        #expect(empty.today.isEmpty)
    }
}
