import KorgiCore
import SwiftUI

@main
struct KorgiApp: App {
    @UIApplicationDelegateAdaptor(KorgiAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var sessionController: AppSessionController

    init() {
        if ProcessInfo.processInfo.arguments.contains("-uiTestCleanState") {
            Self.resetLocalStateForUITests()
            _sessionController = State(
                initialValue: AppSessionController(
                    preferencesStore: InMemoryAppPreferencesStore(
                        fallbackLanguage: AppLanguage.fromPreferredLanguages()
                    ),
                    credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
                    offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
                )
            )
        } else {
            _sessionController = State(initialValue: AppSessionController())
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView(controller: sessionController)
                .preferredColorScheme(sessionController.appAppearance.colorScheme)
                .environment(\.locale, sessionController.appLocale)
                .onOpenURL { url in
                    sessionController.handleIncomingURL(url)
                }
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    sessionController.handleScenePhaseChange(newPhase)
                }
        }
    }

    private static func resetLocalStateForUITests() {
        if let bundleId = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleId)
        }
        let appGroup = AppConstants.resolvedAppGroupIdentifier()
        UserDefaults(suiteName: appGroup)?
            .removePersistentDomain(forName: appGroup)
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
