import Foundation
import KorgiCore
import KorgiPersistence
import Observation

@Observable
@MainActor
final class AppSessionController {
    var route: AppAuthRoute
    var activeSession: ActiveServerSession?
    var verifiedServer: VerifiedServer?
    var me: Me?
    var cachedChatList: ChatList = ChatList()
    var cachedBots: [BotSummary] = []
    var models: ModelList?
    var isOffline: Bool = false
    var isRefreshing: Bool = false
    var pendingDeepLink: KorgiDeepLink?

    let sessionStore: UserDefaultsServerSessionStore
    let credentialStore: CredentialStore
    let coordinator: SessionStateCoordinator
    let apiClient: KorgiAPIClient
    let streamClient: KorgiStreamClient
    let offlineCache: OfflineCacheStore
    let sessionManager: SessionManager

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
        let apiClient = KorgiAPIClient(http: httpClient)
        self.apiClient = apiClient
        self.streamClient = KorgiStreamClient(
            httpClient: httpClient,
            sessionStore: sessionStore,
            credentialStore: credentialStore,
            statusHandler: coordinator
        )

        self.sessionManager = SessionManager(
            apiClient: apiClient,
            sessionStore: sessionStore,
            credentialStore: credentialStore,
            offlineCache: self.offlineCache,
            coordinator: coordinator
        )

        self.activeSession = sessionStore.load()
        self.route = coordinator.bootstrap(
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        if let session = self.activeSession, let userId = session.userId, let username = session.username {
            self.me = Me(id: userId, username: username)
        }

        coordinator.setRouteChangeHandler { [weak self] newRoute in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.route = newRoute
                self.activeSession = self.sessionStore.load()
                if case .login = newRoute {
                    self.me = nil
                    self.isOffline = false
                }
            }
        }
    }

    func handleIncomingURL(_ url: URL) {
        pendingDeepLink = KorgiURLRouter.parse(url)
    }

    // MARK: - Step 1: Verify Server

    func verifyServer(rawURL: String) async throws(ServerConnectionError) {
        let verified = try await sessionManager.verifyServer(rawURL: rawURL)
        self.verifiedServer = verified
        self.activeSession = sessionStore.load()
        self.route = coordinator.currentRoute
    }

    // MARK: - Step 2: Login

    func signIn(username: String, password: String, to serverURL: ServerURL) async throws(LoginError) {
        let info = verifiedServer?.serverURL == serverURL ? verifiedServer?.info : nil
        let snapshot = try await sessionManager.signIn(
            username: username,
            password: password,
            to: serverURL,
            serverInfo: info
        )
        self.activeSession = sessionStore.load()
        self.route = coordinator.currentRoute
        apply(snapshot)
    }

    // MARK: - Launch & Background Refresh

    func bootstrapAuthenticatedSession(for serverURL: ServerURL) async {
        let cached = await sessionManager.loadCachedBootstrap(for: serverURL)
        cachedChatList = cached.chats
        cachedBots = cached.bots
        await refreshAuthenticatedSession(for: serverURL)
    }

    func refreshAuthenticatedSession(for serverURL: ServerURL) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let snapshot = await sessionManager.refreshSession(for: serverURL, fallbackMe: me)
        activeSession = sessionStore.load()
        apply(snapshot)
    }

    // MARK: - Sign Out & Change Server

    func signOut() async {
        await sessionManager.signOut(clearServerURL: false)
        clearInMemoryUserData(clearServer: false)
    }

    func changeServer() async {
        await sessionManager.changeServer()
        clearInMemoryUserData(clearServer: true)
    }

    private func apply(_ snapshot: SessionBootstrapSnapshot) {
        if let me = snapshot.me {
            self.me = me
        }
        if let chats = snapshot.chats {
            self.cachedChatList = chats
        }
        if let bots = snapshot.bots {
            self.cachedBots = bots
        }
        if let models = snapshot.models {
            self.models = models
        }
        self.isOffline = snapshot.isOffline
    }

    private func clearInMemoryUserData(clearServer: Bool) {
        me = nil
        cachedChatList = ChatList()
        cachedBots = []
        models = nil
        isOffline = false
        if clearServer {
            verifiedServer = nil
            activeSession = nil
        } else {
            activeSession = sessionStore.load()
        }
        route = coordinator.currentRoute
    }
}
