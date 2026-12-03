import Foundation
import KorgiCore
import KorgiPersistence
import Observation

enum BotChatFilter: Equatable, Hashable {
    case all
    case regularOnly
    case bot(id: String)

    var queryParam: String? {
        switch self {
        case .all: nil
        case .regularOnly: "none"
        case .bot(let id): id
        }
    }
}

struct ChatUpdatedSignal: Equatable {
    let chatId: String
    let nonce: UUID
}

struct BookmarkChangedSignal: Equatable {
    let messageId: String
    let bookmarkedAt: Date?
    let chatId: String?
    let chatTitle: String?
    let nonce: UUID
}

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
    var unreadNotificationCount: Int = 0
    var activeBotFilter: BotChatFilter = .all
    var isOffline: Bool = false
    var isRefreshing: Bool = false
    var pendingDeepLink: KorgiDeepLink?
    var lastChatUpdatedSignal: ChatUpdatedSignal?
    var lastBookmarkChangedSignal: BookmarkChangedSignal?

    let sessionStore: UserDefaultsServerSessionStore
    let credentialStore: CredentialStore
    let coordinator: SessionStateCoordinator
    let apiClient: KorgiAPIClient
    let streamClient: KorgiStreamClient
    let signedURLCache: SignedURLCache
    let attachmentTransferManager: AttachmentTransferManager
    let offlineCache: OfflineCacheStore
    let sessionManager: SessionManager

    private var realtimeTask: Task<Void, Never>?
    private var authSessionGeneration: Int = 0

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
            environment: ClientEnvironment(
                acceptLanguageProvider: { AppLocalization.effectiveAcceptLanguage() }
            ),
            statusHandler: coordinator
        )
        let apiClient = KorgiAPIClient(http: httpClient)
        self.apiClient = apiClient
        let signedURLCache = SignedURLCache(signer: apiClient)
        self.signedURLCache = signedURLCache
        self.attachmentTransferManager = AttachmentTransferManager(signedURLCache: signedURLCache)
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
                    self.authSessionGeneration += 1
                    self.stopRealtimeEvents()
                    self.me = nil
                    self.cachedChatList = ChatList()
                    self.cachedBots = []
                    self.lastBookmarkChangedSignal = nil
                    self.isOffline = false
                    await self.attachmentTransferManager.clearAll()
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
        self.authSessionGeneration += 1
        self.activeSession = sessionStore.load()
        self.route = coordinator.currentRoute
        apply(snapshot)
    }

    // MARK: - Launch, Refresh & Realtime Events

    func bootstrapAuthenticatedSession(for serverURL: ServerURL) async {
        let cached = await sessionManager.loadCachedBootstrap(for: serverURL)
        cachedChatList = cached.chats
        cachedBots = cached.bots
        await refreshAuthenticatedSession(for: serverURL)
        await refreshUnreadNotifications()
        startRealtimeEvents(for: serverURL)
    }

    func refreshAuthenticatedSession(for serverURL: ServerURL) async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        let snapshot = await sessionManager.refreshSession(for: serverURL, fallbackMe: me)
        activeSession = sessionStore.load()
        apply(snapshot)
        if activeBotFilter != .all {
            await reloadFilteredChats()
        }
    }

    func setBotFilter(_ filter: BotChatFilter) async {
        activeBotFilter = filter
        await reloadFilteredChats()
    }

    func reloadFilteredChats() async {
        guard let serverURL = activeSession?.serverURL else { return }
        do {
            let list = try await apiClient.listChats(botId: activeBotFilter.queryParam)
            isOffline = false
            cachedChatList = list
            if activeBotFilter == .all {
                try? await offlineCache.saveChatList(list, for: serverURL)
            }
        } catch let error {
            if error.isOfflineError {
                isOffline = true
                if let cached = try? await offlineCache.loadChatList(for: serverURL) {
                    switch activeBotFilter {
                    case .all:
                        cachedChatList = cached
                    case .regularOnly:
                        cachedChatList = cached.filtered(query: "", regularOnly: true)
                    case .bot(let id):
                        cachedChatList = cached.filtered(query: "", botId: id)
                    }
                }
            }
        }
    }

    func refreshBots() async {
        guard let serverURL = activeSession?.serverURL else { return }
        if let bots = try? await apiClient.listBots() {
            cachedBots = bots
            try? await offlineCache.saveBots(bots, for: serverURL)
        }
    }

    func refreshUnreadNotifications() async {
        if let notifications = try? await apiClient.listNotifications() {
            unreadNotificationCount = notifications.filter { $0.readAt == nil }.count
        }
    }

    func startRealtimeEvents(for serverURL: ServerURL) {
        realtimeTask?.cancel()
        realtimeTask = Task { @MainActor [weak self] in
            var retryDelay: Double = 1.5
            while !Task.isCancelled {
                guard let self, self.activeSession?.serverURL == serverURL else { return }
                do {
                    let stream = try await self.streamClient.streamEvents()
                    retryDelay = 1.5
                    for try await event in stream {
                        if Task.isCancelled { return }
                        await self.handleRealtimeEvent(event)
                    }
                } catch let error as KorgiAPIError {
                    if error.errorCode == .unauthorized || error.errorCode == .appOutdated {
                        return
                    }
                } catch {
                    // Transient network/EOF disconnect; reconnect with backoff below.
                }

                if Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(retryDelay))
                retryDelay = min(retryDelay * 2, 30.0)
                if !Task.isCancelled {
                    await self.reloadFilteredChats()
                    await self.refreshBots()
                }
            }
        }
    }

    func stopRealtimeEvents() {
        realtimeTask?.cancel()
        realtimeTask = nil
    }

    private func handleRealtimeEvent(_ event: RealtimeEvent) async {
        switch event {
        case .chatUpdated(let chatId):
            await reloadFilteredChats()
            lastChatUpdatedSignal = ChatUpdatedSignal(chatId: chatId, nonce: UUID())

        case .botUpdated:
            await refreshBots()
            await reloadFilteredChats()

        case .goalUpdated:
            await reloadFilteredChats()

        case .notificationCreated:
            await refreshUnreadNotifications()
            await reloadFilteredChats()

        case .runStatus:
            await reloadFilteredChats()

        case .unknown:
            break
        }
    }

    // MARK: - Chat Management Actions

    func pinOrUnpinChat(_ chat: ChatListItem) async throws(KorgiAPIError) {
        if chat.isPinned {
            _ = try await apiClient.unpinChat(id: chat.id)
        } else {
            _ = try await apiClient.pinChat(id: chat.id)
        }
        await reloadFilteredChats()
    }

    func renameChat(id: String, title: String) async throws(KorgiAPIError) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        _ = try await apiClient.renameChat(id: id, title: String(trimmed.prefix(200)))
        lastChatUpdatedSignal = ChatUpdatedSignal(chatId: id, nonce: UUID())
        await reloadFilteredChats()
    }

    func deleteChat(id: String) async throws(KorgiAPIError) {
        _ = try await apiClient.deleteChat(id: id)
        if let serverURL = activeSession?.serverURL {
            try? await offlineCache.deleteChat(id: id, for: serverURL)
        }
        await reloadFilteredChats()
    }

    // MARK: - Bookmark Actions

    @discardableResult
    func addBookmark(
        messageId: String,
        chatId: String? = nil,
        chatTitle: String? = nil
    ) async throws(KorgiAPIError) -> BookmarkResponse {
        let startSessionGeneration = authSessionGeneration
        let response = try await apiClient.addBookmark(messageId: messageId)
        if authSessionGeneration == startSessionGeneration {
            lastBookmarkChangedSignal = BookmarkChangedSignal(
                messageId: messageId,
                bookmarkedAt: response.bookmarkedAt,
                chatId: chatId,
                chatTitle: chatTitle,
                nonce: UUID()
            )
        }
        return response
    }

    func removeBookmark(messageId: String) async throws(KorgiAPIError) {
        let startSessionGeneration = authSessionGeneration
        _ = try await apiClient.removeBookmark(messageId: messageId)
        if authSessionGeneration == startSessionGeneration {
            lastBookmarkChangedSignal = BookmarkChangedSignal(
                messageId: messageId,
                bookmarkedAt: nil,
                chatId: nil,
                chatTitle: nil,
                nonce: UUID()
            )
        }
    }

    // MARK: - Sign Out & Change Server

    func signOut() async {
        stopRealtimeEvents()
        await attachmentTransferManager.clearAll()
        await sessionManager.signOut(clearServerURL: false)
        clearInMemoryUserData(clearServer: false)
    }

    func changeServer() async {
        stopRealtimeEvents()
        await attachmentTransferManager.clearAll()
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
        authSessionGeneration += 1
        me = nil
        cachedChatList = ChatList()
        cachedBots = []
        models = nil
        unreadNotificationCount = 0
        activeBotFilter = .all
        isOffline = false
        lastBookmarkChangedSignal = nil
        if clearServer {
            verifiedServer = nil
            activeSession = nil
        } else {
            activeSession = sessionStore.load()
        }
        route = coordinator.currentRoute
    }
}
