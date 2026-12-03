import KorgiCore
import SwiftUI

@main
struct KorgiApp: App {
    @State private var sessionController: AppSessionController
    @AppStorage("korgi.appearance") private var appearanceRaw: String = KorgiAppearanceMode.system.rawValue
    @AppStorage(AppLocalization.storageKey) private var languageRaw: String = KorgiLanguageOverride.system.rawValue

    init() {
        if ProcessInfo.processInfo.arguments.contains("-uiTestCleanState") {
            Self.resetLocalStateForUITests()
            _sessionController = State(
                initialValue: AppSessionController(
                    credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
                    offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
                )
            )
        } else {
            _sessionController = State(initialValue: AppSessionController())
        }
    }

    private var colorScheme: ColorScheme? {
        (KorgiAppearanceMode(rawValue: appearanceRaw) ?? .system).colorScheme
    }

    private var appLanguage: KorgiLanguageOverride {
        KorgiLanguageOverride(rawValue: languageRaw) ?? .system
    }

    var body: some Scene {
        WindowGroup {
            RootView(controller: sessionController)
                .preferredColorScheme(colorScheme)
                .environment(\.locale, appLanguage.locale)
                .onOpenURL { url in
                    sessionController.handleIncomingURL(url)
                }
        }
    }

    private static func resetLocalStateForUITests() {
        if let bundleId = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleId)
        }
        UserDefaults(suiteName: AppConstants.appGroupIdentifier)?
            .removePersistentDomain(forName: AppConstants.appGroupIdentifier)
        URLCache.shared.removeAllCachedResponses()
        let keychain = SystemKeychainStore(
            service: AppConstants.keychainService,
            accessGroup: AppConstants.resolvedKeychainAccessGroup()
        )
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppConstants.keychainService,
        ]
        SecItemDelete(query as CFDictionary)
        _ = keychain
    }
}
