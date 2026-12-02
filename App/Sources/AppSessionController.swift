import Foundation
import KorgiCore
import KorgiPersistence
import Observation

@Observable
@MainActor
final class AppSessionController {
    var route: AppAuthRoute
    var isOffline: Bool = false
    var pendingDeepLink: KorgiDeepLink?
    var cachedChatList: ChatList = ChatList()

    let sessionStore: UserDefaultsServerSessionStore
    let credentialStore: CredentialStore
    let coordinator: SessionStateCoordinator
    let apiClient: KorgiAPIClient
    let offlineCache: OfflineCacheStore

    init(
        sessionStore: UserDefaultsServerSessionStore = UserDefaultsServerSessionStore(
            suiteName: AppConstants.appGroupIdentifier
        ),
        credentialStore: CredentialStore = CredentialStore(
            keychain: SystemKeychainStore(
                service: AppConstants.keychainService,
                accessGroup: AppConstants.resolvedKeychainAccessGroup()
            )
        ),
        offlineCache: OfflineCacheStore? = nil
    ) {
        self.sessionStore = sessionStore
        self.credentialStore = credentialStore

        if let offlineCache {
            self.offlineCache = offlineCache
        } else if let swiftDataCache = try? SwiftDataOfflineCacheBackend.makeStore() {
            self.offlineCache = swiftDataCache
        } else {
            self.offlineCache = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        }

        let coordinator = SessionStateCoordinator()
        self.coordinator = coordinator

        let httpClient = KorgiHTTPClient(
            session: .shared,
            sessionStore: sessionStore,
            credentialStore: credentialStore,
            environment: ClientEnvironment(),
            statusHandler: coordinator
        )
        self.apiClient = KorgiAPIClient(http: httpClient)
        self.route = coordinator.bootstrap(
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        coordinator.setRouteChangeHandler { [weak self] newRoute in
            Task { @MainActor [weak self] in
                self?.route = newRoute
            }
        }
    }

    func handleIncomingURL(_ url: URL) {
        pendingDeepLink = KorgiURLRouter.parse(url)
    }

    func loadCachedChats() async {
        guard let serverURL = sessionStore.load()?.serverURL else { return }
        if let list = try? await offlineCache.loadChatList(for: serverURL) {
            cachedChatList = list
        }
    }

    func refreshChats() async {
        guard let serverURL = sessionStore.load()?.serverURL else { return }
        do {
            let list = try await apiClient.listChats()
            isOffline = false
            cachedChatList = list
            try? await offlineCache.saveChatList(list, for: serverURL)
        } catch let error {
            if error.isOfflineError {
                isOffline = true
                await loadCachedChats()
            }
        }
    }
}
