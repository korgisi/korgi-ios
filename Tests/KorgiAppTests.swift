import Foundation
import KorgiCore
import KorgiPersistence
import Testing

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
