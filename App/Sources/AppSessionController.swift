import AudioToolbox
import Foundation
import KorgiCore
import KorgiPersistence
import Observation
import os
import SwiftUI
import UIKit

struct ChatUpdatedSignal: Equatable {
    let chatId: String
    let nonce: UUID
}

struct BotConversationResetSignal: Equatable {
    let bot: BotSummary
    let nonce: UUID
}

struct RealtimeRunStatusSignal: Equatable {
    let runId: String
    let chatId: String
    let status: RunStatus
    let stopReason: String?
    let source: RunTruthSource
    let nonce: UUID

    init(
        runId: String,
        chatId: String,
        status: RunStatus,
        stopReason: String? = nil,
        source: RunTruthSource = .realtimeEvent,
        nonce: UUID = UUID()
    ) {
        self.runId = runId
        self.chatId = chatId
        self.status = status
        self.stopReason = stopReason
        self.source = source
        self.nonce = nonce
    }
}

struct RealtimeGoalUpdatedSignal: Equatable {
    let chatId: String
    let goalId: String?
    let status: String?
    let goal: GoalDetail?
    let nonce: UUID
}

struct PendingPushRoute: Equatable {
    let payload: PushNotificationPayload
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
    var cachedChatList: ChatList = ChatList() {
        didSet {
            if !isApplyingProjection {
                confirmedChatList = cachedChatList
            }
        }
    }
    var cachedBots: [BotSummary] = [] {
        didSet {
            if !isApplyingProjection {
                confirmedBots = cachedBots
            }
        }
    }
    var models: ModelList?

    var currentAuthSessionGeneration: Int {
        authSessionGeneration
    }

    // Local Preferences State (non-secret)
    var appAppearance: AppAppearance = .system
    var appLanguage: AppLanguage = .english
    var preferredDefaultModelId: String?
    var effectiveRetrievalModelId: String?
    var retrievalModelMutationVersion: Int = 0
    var inFlightRetrievalModelMutations: Int = 0

    var appLocale: Locale {
        appLanguage.locale
    }

    var effectiveDefaultModelId: String? {
        preferredDefaultModelId ?? models?.defaultModel
    }

    // Notifications & Push State
    var notifications: [NotificationDTO] = []
    var unreadNotificationCount: Int = 0
    var isLoadingNotifications: Bool = false
    var notificationsError: String?
    var isMarkingAllNotificationsRead: Bool = false
    var inAppNotificationBanner: NotificationDTO?
    var pushPermissionState: PushPermissionState = .notDetermined
    var isPushRegisteredOnServer: Bool = false

    // Realtime & Routing State
    var activeChatId: String? {
        didSet {
            if let activeChatId {
                chatTruthStore.touchConfirmedDetail(chatId: activeChatId)
            }
        }
    }
    var isOffline: Bool = false
    var isRefreshing: Bool = false
    var isRealtimeConnected: Bool = false
    var pendingDeepLink: KorgiDeepLink?
    var pendingPushRoute: PendingPushRoute?
    var lastChatUpdatedSignal: ChatUpdatedSignal?
    var lastBotUpdatedSignal: UUID?
    var lastBotConversationResetSignal: BotConversationResetSignal?
    var lastRunStatusSignal: RealtimeRunStatusSignal?
    var lastGoalUpdatedSignal: RealtimeGoalUpdatedSignal?
    var lastRealtimeReconnectSignal: UUID?
    var lastForegroundResumeSignal: UUID?
    var lastBookmarkChangedSignal: BookmarkChangedSignal?
    var lastBookmarksInvalidatedSignal: UUID?
    var liveRunStatusByChatId: [String: RealtimeRunStatusSignal] = [:]
    var liveGoalStatusByChatId: [String: RealtimeGoalUpdatedSignal] = [:]
    private(set) var chatTruthStore = ChatTruthStore()
    var runWatchdogConfig: RunWatchdogConfig = RunWatchdogConfig()
    var runWatchdogSleep: RunReconciliationWatchdog.SleepOperation = { seconds in
        try await Task.sleep(for: .seconds(seconds))
    }
    var nowProvider: @Sendable () -> Date = { Date() }

    let sessionStore: UserDefaultsServerSessionStore
    let preferencesStore: any AppPreferencesStorage
    let credentialStore: CredentialStore
    let coordinator: SessionStateCoordinator
    let apiClient: KorgiAPIClient
    let streamClient: KorgiStreamClient
    let pushCoordinator: PushRegistrationCoordinator
    let signedURLCache: SignedURLCache
    let attachmentTransferManager: AttachmentTransferManager
    let offlineCache: OfflineCacheStore
    let sessionManager: SessionManager

    private var isApplyingProjection: Bool = false
    private var confirmedChatList: ChatList = ChatList()
    private var confirmedBots: [BotSummary] = []
    private var realtimeTask: Task<Void, Never>?
    private var backgroundChatReloadTask: Task<Void, Never>?
    private var runWatchdogTask: Task<Void, Never>?
    private var runWatchdogToken: UUID?
    private var inFlightChatPrefetches: [String: Task<ChatDetail?, Never>] = [:]
    private var inFlightChatPrefetchTokens: [String: UUID] = [:]
    private var backgroundBotsReloadTask: Task<Void, Never>?
    private var backgroundNotificationsReloadTask: Task<Void, Never>?
    private var backgroundModelsReloadTask: Task<Void, Never>?
    private var backgroundSessionReloadTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?
    private var pushRegisterTask: Task<Void, Never>?
    @ObservationIgnored nonisolated(unsafe) private var memoryWarningObserver: (any NSObjectProtocol)?
    private let authGenerationLock = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var authSessionGeneration: Int = 0 {
        didSet {
            let current = authSessionGeneration
            authGenerationLock.withLock { $0 = current }
            inFlightRetrievalModelMutations = 0
            retrievalModelMutationVersion += 1
            pendingPinChatIds.removeAll()
            pendingDeletedChatIds.removeAll()
            pendingDeletedBotIds.removeAll()
            pendingInsertedChatsById.removeAll()
            pendingRenameTitlesByChatId.removeAll()
            pendingPinStatesByChatId.removeAll()
        }
    }
    private var pendingPinChatIds: Set<String> = []
    private var pendingDeletedChatIds: Set<String> = []
    private var pendingDeletedBotIds: Set<String> = []
    private var pendingInsertedChatsById: [String: ChatListItem] = [:]
    private var pendingRenameTitlesByChatId: [String: (token: UUID, title: String)] = [:]
    private var pendingPinStatesByChatId: [String: (token: UUID, pinnedAt: Date?)] = [:]
    private var notificationMutationVersion: Int = 0
    private let chatMutationLock = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var chatMutationVersion: Int = 0 {
        didSet {
            let current = chatMutationVersion
            chatMutationLock.withLock { $0 = current }
        }
    }
    private let botMutationLock = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var botMutationVersion: Int = 0 {
        didSet {
            let current = botMutationVersion
            botMutationLock.withLock { $0 = current }
        }
    }
    private let botDeletionLock = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var botDeletionVersion: Int = 0 {
        didSet {
            let current = botDeletionVersion
            botDeletionLock.withLock { $0 = current }
        }
    }
    private(set) var confirmedDeletedBotIds: Set<String> = []
    private var botRefreshGeneration: Int = 0
    private var inFlightDeleteTokensByBotId: [String: UUID] = [:]
    private var botEventSequence: Int = 0
    private var deleteAttemptEndSeqByBotId: [String: Int] = [:]
    private var chatListReloadSequence: Int = 0
    private var recentlyPresentedInAppNotifications: [String: Date] = [:]
    private var currentScenePhase: ScenePhase?
    private var wasBackgrounded: Bool = false
    private var isSigningOut: Bool = false
    private var hasRequestedPushPermissionThisSession: Bool = false
    private var latestAPNsDeviceTokenHex: String?

    init(
        sessionStore: UserDefaultsServerSessionStore = UserDefaultsServerSessionStore(
            suiteName: AppConstants.resolvedAppGroupIdentifier()
        ),
        preferencesStore: any AppPreferencesStorage = UserDefaultsAppPreferencesStore(
            suiteName: AppConstants.resolvedAppGroupIdentifier()
        ),
        credentialStore: CredentialStore = CredentialStore(
            keychain: SystemKeychainStore(
                service: AppConstants.keychainService,
                accessGroup: AppConstants.resolvedKeychainAccessGroup()
            )
        ),
        offlineCache: OfflineCacheStore? = nil,
        urlSession: URLSession = .shared,
        streamURLSession: URLSession = KorgiStreamClient.makeDefaultStreamSession()
    ) {
        self.sessionStore = sessionStore
        self.preferencesStore = preferencesStore
        self.credentialStore = credentialStore

        self.appAppearance = preferencesStore.appearance
        let resolvedLanguage = preferencesStore.effectiveLanguage
        self.appLanguage = resolvedLanguage
        KorgiLocalization.setLanguage(resolvedLanguage)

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
            session: urlSession,
            sessionStore: sessionStore,
            credentialStore: credentialStore,
            environment: ClientEnvironment(
                acceptLanguageProvider: { preferencesStore.effectiveLanguage.rawValue }
            ),
            statusHandler: coordinator
        )
        let apiClient = KorgiAPIClient(http: httpClient)
        self.apiClient = apiClient
        self.pushCoordinator = PushRegistrationCoordinator(
            relayClient: PushRelayClient(),
            deviceAPI: apiClient,
            credentialStore: credentialStore,
            metadataStore: UserDefaultsPushRegistrationMetadataStore(suiteName: AppConstants.resolvedAppGroupIdentifier())
        )
        let signedURLCache = SignedURLCache(signer: apiClient)
        self.signedURLCache = signedURLCache
        self.attachmentTransferManager = AttachmentTransferManager(signedURLCache: signedURLCache)
        self.streamClient = KorgiStreamClient(
            streamSession: streamURLSession,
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

        let loadedSession = sessionStore.load()
        self.activeSession = loadedSession
        if let activeURL = loadedSession?.serverURL {
            self.preferredDefaultModelId = preferencesStore.preferredDefaultModelId(for: activeURL)
        }
        self.route = coordinator.bootstrap(
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        if let session = loadedSession, let userId = session.userId, let username = session.username {
            self.me = Me(id: userId, username: username)
        }

        coordinator.setRouteChangeHandler { [weak self] newRoute in
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard self.coordinator.currentRoute == newRoute else { return }
                let previousServerURL = self.activeSession?.serverURL
                self.route = newRoute
                self.activeSession = self.sessionStore.load()
                if case .login(let loginServerURL, _) = newRoute {
                    let targetServerURL = previousServerURL ?? loginServerURL
                    self.authSessionGeneration += 1
                    let logoutGeneration = self.authSessionGeneration
                    self.chatMutationVersion += 1
                    self.chatListReloadSequence += 1
                    self.notificationMutationVersion += 1
                    self.botMutationVersion += 1
                    self.botDeletionVersion += 1
                    self.botRefreshGeneration += 1
                    self.inFlightDeleteTokensByBotId.removeAll()
                    self.deleteAttemptEndSeqByBotId.removeAll()
                    self.stopRealtimeEvents()
                    self.resetChatTruthAndWatchdog()
                    self.me = nil
                    self.cachedChatList = ChatList()
                    self.cachedBots = []
                    self.confirmedDeletedBotIds = []
                    self.lastBotUpdatedSignal = nil
                    self.lastBotConversationResetSignal = nil
                    self.lastBookmarkChangedSignal = nil
                    self.lastBookmarksInvalidatedSignal = nil
                    self.cancelBackgroundInvalidationTasks()
                    self.isOffline = false
                    self.notifications = []
                    self.unreadNotificationCount = 0
                    self.inAppNotificationBanner = nil
                    self.recentlyPresentedInAppNotifications = [:]
                    self.liveRunStatusByChatId = [:]
                    self.liveGoalStatusByChatId = [:]
                    self.isPushRegisteredOnServer = false
                    if let previousServerURL {
                        self.pushCoordinator.clearMetadata(for: previousServerURL)
                    }
                    SystemPushManager.updateBadgeCount(0)

                    // Unbind the offline cache before awaiting push quiescence so a new same-server
                    // sign-in completing while push cleanup awaits cannot have its binding removed.
                    if self.coordinator.currentRoute == newRoute,
                       self.sessionStore.load()?.userId == nil
                    {
                        await self.offlineCache.unbindAccount(for: targetServerURL)
                    }
                    await self.quiescePushRegistration()
                    guard self.authSessionGeneration == logoutGeneration,
                          self.coordinator.currentRoute == newRoute,
                          self.sessionStore.load()?.userId == nil
                    else {
                        return
                    }
                    await self.attachmentTransferManager.clearAll()
                }
            }
        }

        AppPushBridge.shared.attach(
            onDeviceToken: { [weak self] tokenHex in
                self?.handleAPNsDeviceToken(tokenHex)
            },
            onPushTap: { [weak self] payload in
                self?.handlePushTap(payload)
            },
            shouldSuppressForegroundBanner: { [weak self] payload in
                guard let self, let payload else { return false }
                if self.activeChatId == payload.chatId {
                    return true
                }
                // Suppress a follow-up system banner only when a matching in-app banner
                // was actually presented for that notification.
                if payload.kind == .scheduledFollowUpCompleted || payload.kind == .scheduledFollowUpFailed,
                   let notificationId = payload.notificationId,
                   self.hasPresentedInAppNotification(id: notificationId)
                {
                    return true
                }
                return false
            }
        )

        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleMemoryWarning()
            }
        }
    }

    deinit {
        if let memoryWarningObserver {
            NotificationCenter.default.removeObserver(memoryWarningObserver)
        }
    }

    func handleIncomingURL(_ url: URL) {
        pendingDeepLink = KorgiURLRouter.parse(url)
    }

    func handlePushTap(_ payload: PushNotificationPayload) {
        pendingPushRoute = PendingPushRoute(payload: payload, nonce: UUID())
    }

    func consumePendingPushRoute() -> PushNotificationPayload? {
        guard let pending = pendingPushRoute else { return nil }
        pendingPushRoute = nil
        return pending.payload
    }

    // MARK: - Scene Phase & Foreground Recovery

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        let previousPhase = currentScenePhase
        currentScenePhase = newPhase

        switch newPhase {
        case .background:
            wasBackgrounded = true
            stopRealtimeEvents()

        case .active:
            guard case .authenticated(let session) = route else { return }
            let returningFromBackground = wasBackgrounded || previousPhase == .background
            wasBackgrounded = false

            if returningFromBackground {
                startRealtimeEvents(for: session.serverURL)
                lastForegroundResumeSignal = UUID()
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.refreshAuthenticatedSession(for: session.serverURL)
                    _ = await self.refreshNotifications()
                    await self.reconcileActiveRuns(onlyStale: false)
                    await self.ensurePushRegistered(
                        for: session.serverURL,
                        requestPermissionIfNeeded: false
                    )
                }
            } else if realtimeTask == nil {
                startRealtimeEvents(for: session.serverURL)
            }
            ensureRunWatchdogIfNeeded()

        case .inactive:
            break

        @unknown default:
            break
        }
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
        self.isSigningOut = false
        self.authSessionGeneration += 1
        self.chatMutationVersion += 1
        self.chatListReloadSequence += 1
        self.notificationMutationVersion += 1
        self.botMutationVersion += 1
        self.botDeletionVersion += 1
        self.botRefreshGeneration += 1
        self.inFlightDeleteTokensByBotId.removeAll()
        self.deleteAttemptEndSeqByBotId.removeAll()
        self.confirmedDeletedBotIds = []
        self.resetChatTruthAndWatchdog()
        self.hasRequestedPushPermissionThisSession = false
        self.activeSession = sessionStore.load()
        self.preferredDefaultModelId = preferencesStore.preferredDefaultModelId(for: serverURL)
        self.route = coordinator.currentRoute
        apply(snapshot)
    }

    // MARK: - Launch, Refresh & Realtime Events

    func bootstrapAuthenticatedSession(for serverURL: ServerURL, scenePhase: ScenePhase) async {
        currentScenePhase = scenePhase
        if scenePhase == .background {
            wasBackgrounded = true
        }

        let cached = await sessionManager.loadCachedBootstrap(for: serverURL)
        cachedChatList = cached.chats
        cachedBots = cached.bots
        await refreshAuthenticatedSession(for: serverURL)
        _ = await refreshNotifications()
        if currentScenePhase == .active {
            startRealtimeEvents(for: serverURL)
        }
        await ensurePushRegistered(for: serverURL, requestPermissionIfNeeded: true)
    }

    func refreshAuthenticatedSession(for serverURL: ServerURL) async {
        guard !isRefreshing else { return }
        let generation = authSessionGeneration
        let expectedBotVersion = botMutationVersion
        let expectedDeletionVersion = botDeletionVersion
        let expectedChatVersion = chatMutationVersion
        let inventoryStartSeq = botEventSequence
        let botLock = botMutationLock
        let deletionLock = botDeletionLock
        let chatLock = chatMutationLock
        let authLock = authGenerationLock
        isRefreshing = true
        defer { isRefreshing = false }

        let snapshot = await sessionManager.refreshSession(
            for: serverURL,
            fallbackMe: me,
            shouldCommitBots: {
                botLock.withLock { $0 == expectedBotVersion }
            },
            shouldCommitChats: {
                deletionLock.withLock { $0 == expectedDeletionVersion }
                    && chatLock.withLock { $0 == expectedChatVersion }
            },
            shouldCommitSession: {
                authLock.withLock { $0 == generation }
            }
        )
        guard authSessionGeneration == generation else { return }
        activeSession = sessionStore.load()
        let installedConfirmedBots = apply(
            snapshot,
            expectedBotVersion: expectedBotVersion,
            expectedBotDeletionVersion: expectedDeletionVersion,
            expectedChatMutationVersion: expectedChatVersion
        )
        if let installedConfirmedBots {
            await finishPendingBotCleanupIfNeeded(
                validBotIds: Set(installedConfirmedBots.map(\.id)),
                inventoryStartSeq: inventoryStartSeq,
                expectedSessionGeneration: generation,
                for: serverURL
            )
            guard authSessionGeneration == generation else { return }
        }
    }

    func invalidate(
        _ mutation: CacheMutation,
        execution: CacheInvalidationExecution = .immediate
    ) async {
        let keys = CacheInvalidationRegistry.invalidatedQueries(for: mutation)
        guard !keys.isEmpty else { return }
        await invalidateQueries(keys, execution: execution)
    }

    func invalidateBackground(_ mutation: CacheMutation) {
        let keys = CacheInvalidationRegistry.invalidatedQueries(for: mutation)
        guard !keys.isEmpty else { return }
        let generation = authSessionGeneration
        if keys == [.chatList] {
            scheduleBackgroundChatListReload()
            return
        }
        Task { @MainActor [weak self] in
            guard let self, self.authSessionGeneration == generation else { return }
            await self.invalidateQueries(keys, execution: .background)
        }
    }

    private func invalidateQueries(
        _ keys: Set<AppQueryKey>,
        execution: CacheInvalidationExecution
    ) async {
        let generation = authSessionGeneration

        if keys.contains(.session), let serverURL = activeSession?.serverURL {
            switch execution {
            case .background:
                backgroundSessionReloadTask?.cancel()
                backgroundSessionReloadTask = Task { @MainActor [weak self] in
                    guard let self, !Task.isCancelled, self.authSessionGeneration == generation else { return }
                    await self.refreshAuthenticatedSession(for: serverURL)
                }
            case .immediate:
                await refreshAuthenticatedSession(for: serverURL)
            }
        } else {
            if keys.contains(.bots) {
                switch execution {
                case .background:
                    backgroundBotsReloadTask?.cancel()
                    backgroundBotsReloadTask = Task { @MainActor [weak self] in
                        guard let self, !Task.isCancelled, self.authSessionGeneration == generation else { return }
                        _ = await self.refreshBots()
                    }
                case .immediate:
                    _ = await refreshBots()
                }
            }

            if keys.contains(.chatList) {
                switch execution {
                case .background:
                    scheduleBackgroundChatListReload()
                case .immediate:
                    await reloadFilteredChats()
                }
            }

            if keys.contains(.notifications) {
                switch execution {
                case .background:
                    backgroundNotificationsReloadTask?.cancel()
                    backgroundNotificationsReloadTask = Task { @MainActor [weak self] in
                        guard let self, !Task.isCancelled, self.authSessionGeneration == generation else { return }
                        _ = await self.refreshNotifications()
                    }
                case .immediate:
                    _ = await refreshNotifications()
                }
            }

            if keys.contains(.models) {
                switch execution {
                case .background:
                    backgroundModelsReloadTask?.cancel()
                    backgroundModelsReloadTask = Task { @MainActor [weak self] in
                        guard let self, !Task.isCancelled, self.authSessionGeneration == generation else { return }
                        _ = try? await self.refreshModels()
                    }
                case .immediate:
                    _ = try? await refreshModels()
                }
            }
        }

        guard authSessionGeneration == generation else { return }

        for key in keys {
            if case .chatDetail(let chatId) = key {
                lastChatUpdatedSignal = ChatUpdatedSignal(chatId: chatId, nonce: UUID())
            }
        }

        if keys.contains(.bookmarks) {
            lastBookmarksInvalidatedSignal = UUID()
        }
    }

    private func cancelBackgroundInvalidationTasks() {
        backgroundChatReloadTask?.cancel()
        backgroundChatReloadTask = nil
        backgroundBotsReloadTask?.cancel()
        backgroundBotsReloadTask = nil
        backgroundNotificationsReloadTask?.cancel()
        backgroundNotificationsReloadTask = nil
        backgroundModelsReloadTask?.cancel()
        backgroundModelsReloadTask = nil
        backgroundSessionReloadTask?.cancel()
        backgroundSessionReloadTask = nil
    }

    func scheduleBackgroundChatListReload() {
        let generation = authSessionGeneration
        backgroundChatReloadTask?.cancel()
        backgroundChatReloadTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.authSessionGeneration == generation else { return }
            await self.reloadFilteredChats()
        }
    }

    func reloadFilteredChats() async {
        guard !Task.isCancelled, let serverURL = activeSession?.serverURL else { return }
        let generation = authSessionGeneration
        chatListReloadSequence += 1
        let expectedSequence = chatListReloadSequence

        do {
            let list = try await apiClient.listChats()
            guard authSessionGeneration == generation,
                  chatListReloadSequence == expectedSequence
            else {
                return
            }
            isOffline = false
            // Persist only server-confirmed state to disk; overlay pending optimistic mutations in memory only.
            try? await offlineCache.saveChatList(list, for: serverURL)
            guard authSessionGeneration == generation,
                  !Task.isCancelled,
                  chatListReloadSequence == expectedSequence
            else {
                return
            }
            setConfirmedChatList(list)
            reconcileLiveStatuses(against: cachedChatList)
        } catch let error {
            guard authSessionGeneration == generation,
                  !Task.isCancelled,
                  chatListReloadSequence == expectedSequence
            else {
                return
            }
            if error.isOfflineError {
                isOffline = true
                if let cached = try? await offlineCache.loadChatList(for: serverURL) {
                    guard authSessionGeneration == generation,
                          !Task.isCancelled,
                          chatListReloadSequence == expectedSequence
                    else {
                        return
                    }
                    setConfirmedChatList(cached.filtered(query: "", regularOnly: true))
                }
            }
        }
    }

    @discardableResult
    func refreshBots() async -> Result<[BotSummary], KorgiAPIError> {
        guard let serverURL = activeSession?.serverURL else {
            return .success(cachedBots)
        }
        let generation = authSessionGeneration
        botRefreshGeneration += 1
        let refreshGeneration = botRefreshGeneration

        for attempt in 0..<2 {
            let startMutationVersion = botMutationVersion
            let inventoryStartSeq = botEventSequence
            do {
                let bots = try await apiClient.fetchBots()
                guard authSessionGeneration == generation,
                      refreshGeneration == botRefreshGeneration
                else {
                    return .success(cachedBots)
                }
                isOffline = false
                if botMutationVersion == startMutationVersion {
                    botMutationVersion += 1
                    let previousIds = Set(confirmedBots.map(\.id))
                    let nextIds = Set(bots.map(\.id))
                    let removedIds = previousIds.subtracting(nextIds)
                    confirmedDeletedBotIds.subtract(nextIds)
                    confirmedDeletedBotIds.formUnion(removedIds)
                    if !removedIds.isEmpty {
                        botDeletionVersion += 1
                        updateConfirmedChatList { list in
                            removedIds.reduce(list) { partial, botId in
                                partial.removingChats(forBotId: botId)
                            }
                        }
                    }
                    setConfirmedBots(bots)
                    reconcileLiveBotStatuses(against: cachedBots)
                    try? await offlineCache.saveBots(confirmedBots, for: serverURL)
                    guard authSessionGeneration == generation,
                          refreshGeneration == botRefreshGeneration
                    else {
                        return .success(cachedBots)
                    }
                    await finishPendingBotCleanupIfNeeded(
                        validBotIds: nextIds,
                        inventoryStartSeq: inventoryStartSeq,
                        expectedSessionGeneration: generation,
                        for: serverURL
                    )
                    guard authSessionGeneration == generation,
                          refreshGeneration == botRefreshGeneration
                    else {
                        return .success(cachedBots)
                    }
                    lastBotUpdatedSignal = UUID()
                    return .success(bots)
                }
                if attempt == 1 {
                    // Concurrent mutations invalidated both fetches; retain mutation-produced cache.
                    return .success(cachedBots)
                }
            } catch let error {
                guard authSessionGeneration == generation else {
                    return .failure(error)
                }
                if error.isOfflineError {
                    isOffline = true
                }
                return .failure(error)
            }
        }
        return .success(cachedBots)
    }

    @discardableResult
    func createBot(_ request: CreateBotRequest) async throws(KorgiAPIError) -> BotSummary {
        let generation = authSessionGeneration
        let created = try await apiClient.createBot(request)
        if authSessionGeneration == generation {
            isOffline = false
            botMutationVersion += 1
            confirmedDeletedBotIds.remove(created.id)
            updateConfirmedBots { bots in
                bots.removeAll { $0.id == created.id }
                bots.append(created)
            }
            if let serverURL = activeSession?.serverURL {
                try? await offlineCache.saveBots(confirmedBots, for: serverURL)
            }
            lastBotUpdatedSignal = UUID()
        }
        return created
    }

    @discardableResult
    func updateBot(id: String, _ request: UpdateBotRequest) async throws(KorgiAPIError) -> BotSummary {
        let generation = authSessionGeneration
        let updated = try await apiClient.updateBot(id: id, request)
        if authSessionGeneration == generation {
            isOffline = false
            botMutationVersion += 1
            confirmedDeletedBotIds.remove(updated.id)
            updateConfirmedBots { bots in
                if let index = bots.firstIndex(where: { $0.id == id }) {
                    bots[index] = updated
                } else {
                    bots.append(updated)
                }
            }
            if let serverURL = activeSession?.serverURL {
                try? await offlineCache.saveBots(confirmedBots, for: serverURL)
            }
            lastBotUpdatedSignal = UUID()
            invalidateBackground(.botUpdated(botId: updated.id))
        }
        return updated
    }

    @discardableResult
    func resetBotConversation(id: String) async throws(KorgiAPIError) -> BotSummary {
        let generation = authSessionGeneration
        let reset = try await apiClient.resetBotConversation(id: id)
        guard authSessionGeneration == generation else { return reset }

        isOffline = false
        botMutationVersion += 1
        let wasDeleted = confirmedDeletedBotIds.contains(id)
        updateConfirmedBots { bots in
            if let index = bots.firstIndex(where: { $0.id == id }) {
                bots[index] = reset
            } else if !wasDeleted {
                bots.append(reset)
            }
        }
        if let resetChatId = reset.chatId {
            clearChatTruth(chatId: resetChatId)
            liveGoalStatusByChatId.removeValue(forKey: resetChatId)
        }
        if let serverURL = activeSession?.serverURL {
            if let resetChatId = reset.chatId {
                try? await offlineCache.deleteChat(id: resetChatId, for: serverURL)
                guard authSessionGeneration == generation else { return reset }
            }
            try? await offlineCache.saveBots(confirmedBots, for: serverURL)
            guard authSessionGeneration == generation else { return reset }
        }
        lastBotUpdatedSignal = UUID()
        if !wasDeleted {
            lastBotConversationResetSignal = BotConversationResetSignal(bot: reset, nonce: UUID())
        }
        await invalidate(.botConversationReset(botId: id, chatId: wasDeleted ? nil : reset.chatId))
        return reset
    }

    func deleteBot(id: String) async throws(KorgiAPIError) {
        let generation = authSessionGeneration
        let serverURL = activeSession?.serverURL
        let deleteToken = UUID()
        inFlightDeleteTokensByBotId[id] = deleteToken
        defer {
            botEventSequence += 1
            deleteAttemptEndSeqByBotId[id] = botEventSequence
            if inFlightDeleteTokensByBotId[id] == deleteToken {
                inFlightDeleteTokensByBotId.removeValue(forKey: id)
            }
        }

        // Speculative in-memory removal only: keep confirmedBots/confirmedChatList untouched
        // so sibling cache writes, active drafts, attachments, and uploads stay intact until
        // the server confirms deletion (or 404 absence).
        let deletedBotChatIds = confirmedBots
            .filter { $0.id == id }
            .compactMap(\.chatId)
        let confirmedBotChatIds = confirmedChatList.allItems
            .filter { $0.botId == id }
            .map(\.id)
        let affectedChatIds = Set(confirmedBotChatIds + deletedBotChatIds)

        botMutationVersion += 1
        chatMutationVersion += 1
        chatListReloadSequence += 1
        pendingDeletedBotIds.insert(id)
        republishProjectedBots()
        republishProjectedChats()

        if let serverURL {
            recordPendingBotCleanup(botId: id, for: serverURL)
        }
        do {
            _ = try await apiClient.deleteBot(id: id)
        } catch let error {
            if error.errorCode == .notFound {
                // Server confirmed the bot is already absent: commit confirmed deletion cleanly.
                if authSessionGeneration == generation {
                    await commitConfirmedBotDeletion(
                        id: id,
                        affectedChatIds: affectedChatIds,
                        expectedSessionGeneration: generation,
                        serverURL: serverURL
                    )
                }
                throw error
            }
            // Server did not delete (or failed before committing); clear pending marker unless
            // a transport drop leaves server outcome uncertain, and drop speculative overlay.
            if let serverURL, !error.isOfflineError {
                clearPendingBotCleanup(botId: id, for: serverURL)
            }
            if authSessionGeneration == generation {
                pendingDeletedBotIds.remove(id)
                botMutationVersion += 1
                chatMutationVersion += 1
                chatListReloadSequence += 1
                republishProjectedBots()
                republishProjectedChats()
            }
            throw error
        }
        if authSessionGeneration == generation {
            isOffline = false
            await commitConfirmedBotDeletion(
                id: id,
                affectedChatIds: affectedChatIds,
                expectedSessionGeneration: generation,
                serverURL: serverURL
            )
            guard authSessionGeneration == generation else { return }
            await invalidate(.botDeleted(botId: id))
        }
    }

    private func commitConfirmedBotDeletion(
        id: String,
        affectedChatIds: Set<String>,
        expectedSessionGeneration generation: Int,
        serverURL: ServerURL?
    ) async {
        guard authSessionGeneration == generation else { return }
        pendingDeletedBotIds.remove(id)
        confirmedDeletedBotIds.insert(id)
        botMutationVersion += 1
        botDeletionVersion += 1
        chatMutationVersion += 1
        chatListReloadSequence += 1
        updateConfirmedBots { bots in
            bots.removeAll { $0.id == id }
        }
        updateConfirmedChatList { $0.removingChats(forBotId: id) }
        for chatId in affectedChatIds {
            clearChatTruth(chatId: chatId)
            liveGoalStatusByChatId.removeValue(forKey: chatId)
        }

        if let serverURL {
            let purged = await purgeCachedChats(
                forBotIds: [id],
                validBotIds: nil,
                expectedSessionGeneration: generation,
                serverURL: serverURL
            )
            guard authSessionGeneration == generation else { return }
            if purged {
                clearPendingBotCleanup(botId: id, for: serverURL)
            }
            try? await offlineCache.saveBots(confirmedBots, for: serverURL)
            guard authSessionGeneration == generation else { return }
            try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
            guard authSessionGeneration == generation else { return }
        }
        lastBotUpdatedSignal = UUID()
    }

    private func pendingBotCleanupDefaultsKey(for serverURL: ServerURL) -> String {
        "korgi.pendingBotCleanup.\(serverURL.absoluteString)"
    }

    private func pendingBotCleanupIds(for serverURL: ServerURL) -> Set<String> {
        let key = pendingBotCleanupDefaultsKey(for: serverURL)
        let list = UserDefaults.standard.stringArray(forKey: key) ?? []
        return Set(list)
    }

    private func recordPendingBotCleanup(botId: String, for serverURL: ServerURL) {
        let key = pendingBotCleanupDefaultsKey(for: serverURL)
        var ids = pendingBotCleanupIds(for: serverURL)
        ids.insert(botId)
        UserDefaults.standard.set(Array(ids), forKey: key)
    }

    private func clearPendingBotCleanup(botId: String, for serverURL: ServerURL) {
        let key = pendingBotCleanupDefaultsKey(for: serverURL)
        var ids = pendingBotCleanupIds(for: serverURL)
        ids.remove(botId)
        if ids.isEmpty {
            UserDefaults.standard.removeObject(forKey: key)
        } else {
            UserDefaults.standard.set(Array(ids), forKey: key)
        }
    }

    private func finishPendingBotCleanupIfNeeded(
        validBotIds: Set<String>?,
        inventoryStartSeq: Int,
        expectedSessionGeneration: Int,
        for serverURL: ServerURL
    ) async {
        // Only reconcile pending markers or purge orphaned chats against a confirmed server inventory
        // belonging to the still-active authenticated session.
        guard let validBotIds, authSessionGeneration == expectedSessionGeneration else { return }

        let activePending = pendingBotCleanupIds(for: serverURL)
        let targetBotIds = activePending.subtracting(validBotIds)

        // Clear markers only for bots confirmed present on the server whose DELETE is not in flight
        // AND whose inventory request started after the bot's most recent delete attempt ended.
        let confirmedPresentAndFresh = activePending
            .intersection(validBotIds)
            .filter { id in
                guard inFlightDeleteTokensByBotId[id] == nil else { return false }
                if let lastDeleteEnd = deleteAttemptEndSeqByBotId[id], inventoryStartSeq < lastDeleteEnd {
                    return false
                }
                return true
            }
        for id in confirmedPresentAndFresh {
            clearPendingBotCleanup(botId: id, for: serverURL)
        }

        let succeeded = await purgeCachedChats(
            forBotIds: targetBotIds,
            validBotIds: validBotIds,
            expectedSessionGeneration: expectedSessionGeneration,
            serverURL: serverURL
        )
        guard authSessionGeneration == expectedSessionGeneration else { return }
        if succeeded {
            for id in targetBotIds where inFlightDeleteTokensByBotId[id] == nil {
                clearPendingBotCleanup(botId: id, for: serverURL)
            }
        }
    }

    @discardableResult
    private func purgeCachedChats(
        forBotIds targetBotIds: Set<String>,
        validBotIds: Set<String>?,
        expectedSessionGeneration: Int,
        serverURL: ServerURL
    ) async -> Bool {
        guard authSessionGeneration == expectedSessionGeneration else { return false }
        var chatIdsToDelete = Set<String>()
        var removedBotIds = Set<String>()
        for item in confirmedChatList.allItems {
            if let botId = item.botId,
               targetBotIds.contains(botId) || (validBotIds != nil && !validBotIds!.contains(botId))
            {
                chatIdsToDelete.insert(item.id)
                removedBotIds.insert(botId)
            }
        }
        if !removedBotIds.isEmpty {
            updateConfirmedChatList { list in
                removedBotIds.reduce(list) { partial, botId in
                    partial.removingChats(forBotId: botId)
                }
            }
        }

        var hadError = false
        do {
            let cachedSummaryList = try await offlineCache.loadChatList(for: serverURL)
            guard authSessionGeneration == expectedSessionGeneration else { return false }
            for item in cachedSummaryList.allItems {
                if let botId = item.botId,
                   targetBotIds.contains(botId) || (validBotIds != nil && !validBotIds!.contains(botId))
                {
                    chatIdsToDelete.insert(item.id)
                }
            }
        } catch {
            hadError = true
        }

        do {
            let cachedDetailIds = try await offlineCache.cachedChatDetailIDs(for: serverURL)
            guard authSessionGeneration == expectedSessionGeneration else { return false }
            for detailId in cachedDetailIds where !chatIdsToDelete.contains(detailId) {
                if let detail = try await offlineCache.loadChatDetail(id: detailId, for: serverURL),
                   let botId = detail.botId,
                   targetBotIds.contains(botId) || (validBotIds != nil && !validBotIds!.contains(botId))
                {
                    guard authSessionGeneration == expectedSessionGeneration else { return false }
                    chatIdsToDelete.insert(detailId)
                }
            }
        } catch {
            hadError = true
        }

        guard authSessionGeneration == expectedSessionGeneration else { return false }
        for chatId in chatIdsToDelete {
            guard authSessionGeneration == expectedSessionGeneration else { return false }
            do {
                try await offlineCache.deleteChat(id: chatId, for: serverURL)
                guard authSessionGeneration == expectedSessionGeneration else { return false }
                clearChatTruth(chatId: chatId)
                liveGoalStatusByChatId.removeValue(forKey: chatId)
            } catch {
                hadError = true
            }
        }
        return !hadError
    }

    private func reconcileLiveBotStatuses(against bots: [BotSummary]) {
        let botsByChatId = Dictionary(
            uniqueKeysWithValues: bots.compactMap { bot -> (String, BotSummary)? in
                guard let chatId = bot.chatId else { return nil }
                return (chatId, bot)
            }
        )
        for (chatId, goalSignal) in liveGoalStatusByChatId {
            if let bot = botsByChatId[chatId],
               bot.activeGoalStatus == goalSignal.status || bot.activeGoalStatus == nil
            {
                liveGoalStatusByChatId.removeValue(forKey: chatId)
            }
        }
        for (chatId, runSignal) in liveRunStatusByChatId where runSignal.status == .waitingInput {
            if let bot = botsByChatId[chatId], bot.waitingRunId == nil {
                liveRunStatusByChatId.removeValue(forKey: chatId)
                chatTruthStore.clearWaitingInput(chatId: chatId, runId: runSignal.runId)
            }
        }
        for bot in bots {
            if let chatId = bot.chatId,
               let waitingRunId = bot.waitingRunId,
               !waitingRunId.isEmpty,
               chatTruthStore.isChatRunning(chatId)
            {
                chatTruthStore.recordRunWaitingInput(
                    chatId: chatId,
                    runId: waitingRunId,
                    source: .serverReconcile,
                    now: nowProvider()
                )
                liveRunStatusByChatId[chatId] = RealtimeRunStatusSignal(
                    runId: waitingRunId,
                    chatId: chatId,
                    status: .waitingInput,
                    stopReason: nil,
                    source: .serverReconcile
                )
            }
        }
        stopRunWatchdogIfIdle()
    }

    // MARK: - Notifications

    /// Fetches `GET /api/v1/notifications` and returns `true` on success.
    /// Preserves local mutations (realtime arrivals or read updates) that occur while the GET is pending.
    @discardableResult
    func refreshNotifications() async -> Bool {
        let generation = authSessionGeneration
        isLoadingNotifications = true
        notificationsError = nil
        defer { isLoadingNotifications = false }

        for attempt in 0..<2 {
            let startMutationVersion = notificationMutationVersion
            let snapshotBeforeFetch = notifications
            do {
                let fetched = try await apiClient.listNotifications()
                guard authSessionGeneration == generation else { return false }
                isOffline = false

                if notificationMutationVersion == startMutationVersion {
                    applyNotifications(NotificationListOrder.sorted(fetched))
                    return true
                }

                // A local realtime insert or read action occurred while GET was in flight.
                // Retry once to get a clean server snapshot; if still overlapping, reconcile.
                if attempt == 0 {
                    continue
                }
                let reconciled = reconcileFetchedNotifications(
                    fetched,
                    againstBeforeFetch: snapshotBeforeFetch,
                    currentLocal: notifications
                )
                applyNotifications(reconciled)
                return true
            } catch let error {
                guard authSessionGeneration == generation else { return false }
                if error.isOfflineError {
                    isOffline = true
                    if notifications.isEmpty {
                        notificationsError = NSLocalizedString("offline.banner", comment: "")
                    }
                } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                    notificationsError = NSLocalizedString("notifications.error.load", comment: "")
                }
                return false
            }
        }
        return false
    }

    func refreshUnreadNotifications() async {
        _ = await refreshNotifications()
    }

    private func reconcileFetchedNotifications(
        _ fetched: [NotificationDTO],
        againstBeforeFetch before: [NotificationDTO],
        currentLocal: [NotificationDTO]
    ) -> [NotificationDTO] {
        let beforeById = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0) })
        let currentById = Dictionary(uniqueKeysWithValues: currentLocal.map { ($0.id, $0) })
        let fetchedIds = Set(fetched.map(\.id))

        // Preserve local read states applied while GET was in flight.
        var merged: [NotificationDTO] = fetched.map { item in
            if let local = currentById[item.id], !local.isUnread, item.isUnread {
                return local
            }
            return item
        }

        // Preserve newly arrived realtime notifications not present in the older GET snapshot.
        for local in currentLocal where !fetchedIds.contains(local.id) && beforeById[local.id] == nil {
            merged.append(local)
        }

        return NotificationListOrder.sorted(merged)
    }

    func markNotificationRead(_ notification: NotificationDTO) async {
        guard notification.isUnread else { return }
        let generation = authSessionGeneration
        notificationMutationVersion += 1
        applyNotifications(
            NotificationListOrder.markingRead(ids: [notification.id], in: notifications)
        )
        updateChatUnreadCountLocally(chatId: notification.chatId)
        SystemPushManager.clearDeliveredNotification(notificationId: notification.id)

        do {
            _ = try await apiClient.markNotificationsRead(ids: [notification.id])
            guard authSessionGeneration == generation else { return }
            let isBotChat = cachedBots.contains(where: { $0.chatId == notification.chatId })
            await invalidate(.notificationRead(chatId: notification.chatId, isBotChat: isBotChat))
        } catch {
            // Re-sync from server on failure so local unread state stays truthful.
            if authSessionGeneration == generation {
                _ = await refreshNotifications()
            }
        }
    }

    func markNotificationsRead(forChatId chatId: String) async {
        let generation = authSessionGeneration
        SystemPushManager.clearDeliveredNotifications(forChatId: chatId)

        var unreadIds = notifications
            .filter { $0.chatId == chatId && $0.isUnread }
            .map(\.id)

        // If the chat list or bot roster reports unread notifications we haven't loaded yet, fetch them first.
        let chatReportsUnread = (cachedChatList.allItems.first(where: { $0.id == chatId })?.unreadNotificationCount ?? 0) > 0
            || (cachedBots.first(where: { $0.chatId == chatId })?.unreadNotificationCount ?? 0) > 0
        var fetchSucceeded = true
        if unreadIds.isEmpty && chatReportsUnread {
            fetchSucceeded = await refreshNotifications()
            guard authSessionGeneration == generation else { return }
            unreadIds = notifications
                .filter { $0.chatId == chatId && $0.isUnread }
                .map(\.id)
        }

        guard !unreadIds.isEmpty else {
            // Only clear the chat's unread count when the inbox fetch succeeded and confirmed 0 unread.
            if chatReportsUnread && fetchSucceeded {
                updateConfirmedChatList { list in
                    list.updatingItem(id: chatId) { item in
                        item.updating(unreadNotificationCount: 0)
                    }
                }
                updateCachedBot(forChatId: chatId) { bot in
                    bot.updating(unreadNotificationCount: 0)
                }
            }
            return
        }

        let idSet = Set(unreadIds)
        notificationMutationVersion += 1
        applyNotifications(NotificationListOrder.markingRead(ids: idSet, in: notifications))
        updateConfirmedChatList { list in
            list.updatingItem(id: chatId) { item in
                item.updating(unreadNotificationCount: 0)
            }
        }
        updateCachedBot(forChatId: chatId) { bot in
            bot.updating(unreadNotificationCount: 0)
        }

        var hadFailure = false
        for batch in NotificationBatcher.chunkIds(unreadIds) {
            guard authSessionGeneration == generation else { return }
            do {
                _ = try await apiClient.markNotificationsRead(ids: batch)
            } catch {
                hadFailure = true
            }
        }

        guard authSessionGeneration == generation else { return }
        if hadFailure {
            _ = await refreshNotifications()
            _ = await refreshBots()
        }
        let isBotChat = cachedBots.contains(where: { $0.chatId == chatId })
        await invalidate(.notificationRead(chatId: chatId, isBotChat: isBotChat))
    }

    func markAllNotificationsRead() async {
        guard !isMarkingAllNotificationsRead else { return }
        let unreadIds = notifications.filter(\.isUnread).map(\.id)
        guard !unreadIds.isEmpty else { return }

        let generation = authSessionGeneration
        isMarkingAllNotificationsRead = true
        defer { isMarkingAllNotificationsRead = false }

        notificationMutationVersion += 1
        applyNotifications(NotificationListOrder.markingRead(ids: Set(unreadIds), in: notifications))
        updateConfirmedBots { bots in
            bots = bots.map { $0.updating(unreadNotificationCount: 0) }
        }
        SystemPushManager.clearAllDeliveredNotifications()

        var hadFailure = false
        for batch in NotificationBatcher.chunkIds(unreadIds) {
            guard authSessionGeneration == generation else { return }
            do {
                _ = try await apiClient.markNotificationsRead(ids: batch)
            } catch {
                hadFailure = true
            }
        }

        guard authSessionGeneration == generation else { return }
        if hadFailure {
            _ = await refreshNotifications()
            _ = await refreshBots()
        }
        await invalidate(.allNotificationsRead)
    }

    func dismissInAppNotificationBanner() {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        inAppNotificationBanner = nil
    }

    private func hasPresentedInAppNotification(id: String) -> Bool {
        if inAppNotificationBanner?.id == id {
            return true
        }
        pruneRecentlyPresentedInAppNotifications()
        return recentlyPresentedInAppNotifications[id] != nil
    }

    private func pruneRecentlyPresentedInAppNotifications(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-30)
        recentlyPresentedInAppNotifications = recentlyPresentedInAppNotifications.filter { $0.value >= cutoff }
    }

    private func showInAppNotificationBanner(_ notification: NotificationDTO) {
        let bannersEnabled = UserDefaults.standard.object(forKey: "korgi.inAppNotifications") as? Bool ?? true
        guard bannersEnabled else { return }

        pruneRecentlyPresentedInAppNotifications()
        recentlyPresentedInAppNotifications[notification.id] = Date()

        bannerDismissTask?.cancel()
        inAppNotificationBanner = notification

        let hapticsEnabled = UserDefaults.standard.object(forKey: "korgi.haptics") as? Bool ?? true
        if hapticsEnabled {
            UINotificationFeedbackGenerator().notificationOccurred(
                notification.kind == .scheduledFollowUpFailed ? .warning : .success
            )
        }
        AudioServicesPlaySystemSound(1007)

        bannerDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard let self, !Task.isCancelled else { return }
            if self.inAppNotificationBanner?.id == notification.id {
                self.inAppNotificationBanner = nil
            }
        }
    }

    private func applyNotifications(_ list: [NotificationDTO]) {
        notifications = list
        unreadNotificationCount = list.filter(\.isUnread).count
        SystemPushManager.updateBadgeCount(unreadNotificationCount)
    }

    private func updateChatUnreadCountLocally(chatId: String) {
        let remainingForChat = notifications.filter { $0.chatId == chatId && $0.isUnread }.count
        updateConfirmedChatList { list in
            list.updatingItem(id: chatId) { item in
                item.updating(unreadNotificationCount: remainingForChat)
            }
        }
        updateCachedBot(forChatId: chatId) { bot in
            bot.updating(unreadNotificationCount: remainingForChat)
        }
    }

    private func updateCachedBot(forChatId chatId: String, transform: (BotSummary) -> BotSummary) {
        updateConfirmedBots { bots in
            guard let index = bots.firstIndex(where: { $0.chatId == chatId }) else { return }
            bots[index] = transform(bots[index])
        }
    }

    // MARK: - Push Relay & APNs Registration

    func refreshPushPermissionState() async {
        pushPermissionState = await SystemPushManager.permissionState()
    }

    func requestPushPermissionAndRegister() async {
        guard !isSigningOut, let serverURL = activeSession?.serverURL else { return }
        hasRequestedPushPermissionThisSession = true
        pushPermissionState = await SystemPushManager.requestAuthorizationAndRegister()
        if pushPermissionState.canReceivePushes, let tokenHex = latestAPNsDeviceTokenHex {
            await schedulePushRegistration(for: serverURL, deviceTokenHex: tokenHex)
        }
    }

    func ensurePushRegistered(for serverURL: ServerURL, requestPermissionIfNeeded: Bool) async {
        guard !isSigningOut, activeSession?.serverURL == serverURL else { return }
        guard PushRegistrationCoordinator.isPushSupported(
            pushFeatureEnabled: activeSession?.pushFeatureEnabled,
            pushConfig: activeSession?.pushConfig
        ) != nil else {
            isPushRegisteredOnServer = false
            return
        }

        if requestPermissionIfNeeded && !hasRequestedPushPermissionThisSession {
            hasRequestedPushPermissionThisSession = true
            pushPermissionState = await SystemPushManager.requestAuthorizationAndRegister()
        } else {
            pushPermissionState = await SystemPushManager.registerIfAlreadyAuthorized()
        }

        guard !isSigningOut, activeSession?.serverURL == serverURL else { return }
        if pushPermissionState.canReceivePushes, let tokenHex = latestAPNsDeviceTokenHex {
            await schedulePushRegistration(for: serverURL, deviceTokenHex: tokenHex)
        }
    }

    private func handleAPNsDeviceToken(_ tokenHex: String) {
        latestAPNsDeviceTokenHex = tokenHex
        guard !isSigningOut, case .authenticated(let session) = route else { return }
        Task { @MainActor [weak self] in
            await self?.schedulePushRegistration(
                for: session.serverURL,
                deviceTokenHex: tokenHex
            )
        }
    }

    /// Single login-scoped owner for all push registration attempts so logout can cancel
    /// and quiesce any in-flight relay/device registration before clearing Keychain secrets.
    private func schedulePushRegistration(for serverURL: ServerURL, deviceTokenHex: String) async {
        guard !isSigningOut, activeSession?.serverURL == serverURL else { return }
        let generation = authSessionGeneration
        let pushFeatureEnabled = activeSession?.pushFeatureEnabled
        let pushConfig = activeSession?.pushConfig
        let generationLock = authGenerationLock

        let previousTask = pushRegisterTask
        previousTask?.cancel()
        let task = Task { @MainActor [weak self] in
            await previousTask?.value
            guard let self,
                  !Task.isCancelled,
                  !self.isSigningOut,
                  self.authSessionGeneration == generation,
                  self.activeSession?.serverURL == serverURL
            else {
                return
            }
            let outcome = try? await self.pushCoordinator.registerIfSupported(
                serverURL: serverURL,
                pushFeatureEnabled: pushFeatureEnabled,
                pushConfig: pushConfig,
                deviceTokenHex: deviceTokenHex,
                environment: AppConstants.resolvedAPSEnvironment(),
                locale: self.preferencesStore.effectiveLanguage.bcp47Identifier,
                shouldCommit: {
                    generationLock.withLock { $0 == generation }
                }
            )
            guard !Task.isCancelled,
                  !self.isSigningOut,
                  self.authSessionGeneration == generation,
                  self.activeSession?.serverURL == serverURL
            else {
                return
            }

            switch outcome {
            case .registered:
                self.isPushRegisteredOnServer = true
            case .skippedPushDisabled:
                self.isPushRegisteredOnServer = false
            case .none:
                break
            }
        }
        pushRegisterTask = task
        await task.value
    }

    private func quiescePushRegistration() async {
        let existing = pushRegisterTask
        pushRegisterTask = nil
        existing?.cancel()
        await existing?.value
    }

    func installPushRegistrationTaskForTesting(_ task: Task<Void, Never>) {
        pushRegisterTask = task
    }

    // MARK: - Realtime SSE Channel (`GET /api/v1/events`)

    func startRealtimeEvents(for serverURL: ServerURL) {
        realtimeTask?.cancel()
        let generation = authSessionGeneration
        let streamClient = self.streamClient
        let loop = RealtimeEventLoop(
            backoff: RealtimeBackoffPolicy(
                initialDelaySeconds: 1.0,
                maxDelaySeconds: 30.0,
                multiplier: 2.0
            )
        )

        realtimeTask = Task { @MainActor [weak self] in
            await loop.run(
                connect: {
                    try await streamClient.streamEvents()
                },
                onEvent: { [weak self] event in
                    await self?.handleRealtimeEventIfCurrent(
                        event,
                        serverURL: serverURL,
                        expectedGeneration: generation
                    )
                },
                onReconnect: { [weak self] in
                    await self?.reconcileAfterRealtimeReconnect(
                        for: serverURL,
                        expectedGeneration: generation
                    )
                },
                onStateChange: { [weak self] state in
                    await MainActor.run {
                        guard let self, self.authSessionGeneration == generation else { return }
                        switch state {
                        case .connected:
                            let wasOffline = self.isOffline
                            self.isRealtimeConnected = true
                            self.isOffline = false
                            self.ensureRunWatchdogIfNeeded()
                            if wasOffline {
                                self.lastRealtimeReconnectSignal = UUID()
                            }
                        case .disconnected(let offline):
                            self.isRealtimeConnected = false
                            if offline {
                                self.isOffline = true
                            }
                        case .event:
                            break
                        }
                    }
                }
            )
        }
    }

    func stopRealtimeEvents() {
        realtimeTask?.cancel()
        realtimeTask = nil
        cancelBackgroundInvalidationTasks()
        stopRunWatchdog()
        isRealtimeConnected = false
    }

    private func reconcileAfterRealtimeReconnect(
        for serverURL: ServerURL,
        expectedGeneration: Int
    ) async {
        guard authSessionGeneration == expectedGeneration,
              activeSession?.serverURL == serverURL
        else { return }

        await refreshAuthenticatedSession(for: serverURL)
        _ = await refreshNotifications()
        await reconcileActiveRuns(onlyStale: false)
        guard authSessionGeneration == expectedGeneration else { return }
        lastRealtimeReconnectSignal = UUID()
    }

    private func handleRealtimeEventIfCurrent(
        _ event: RealtimeEvent,
        serverURL: ServerURL,
        expectedGeneration: Int
    ) async {
        guard authSessionGeneration == expectedGeneration,
              activeSession?.serverURL == serverURL
        else { return }
        await handleRealtimeEvent(event)
    }

    private func handleRealtimeEvent(_ event: RealtimeEvent) async {
        switch event {
        case .chatUpdated(let chatId):
            chatTruthStore.markDetailStale(chatId: chatId)
            if chatId != activeChatId {
                scheduleBackgroundChatPrefetch(chatId: chatId)
            }
            let isBotChat = cachedBots.contains(where: { $0.chatId == chatId })
            await invalidate(.realtimeChatUpdated(chatId: chatId, isBotChat: isBotChat))

        case .botUpdated:
            await invalidate(.realtimeBotUpdated)

        case .goalUpdated(let chatId, let goalId, let status, let goal):
            let resolvedChatId = goal?.chatId ?? chatId
            if let resolvedChatId {
                chatListReloadSequence += 1
                let resolvedGoalId = goal?.id ?? goalId
                let normalizedStatus = (goal?.status.rawValue ?? status)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let parsedStatus = normalizedStatus.flatMap { $0.isEmpty ? nil : GoalStatus(rawValue: $0) }
                let sidebarStatus: String? = if let parsedStatus, parsedStatus.isNonTerminal {
                    parsedStatus.rawValue
                } else {
                    nil
                }
                let signal = RealtimeGoalUpdatedSignal(
                    chatId: resolvedChatId,
                    goalId: resolvedGoalId,
                    status: normalizedStatus,
                    goal: goal,
                    nonce: UUID()
                )
                if sidebarStatus != nil {
                    liveGoalStatusByChatId[resolvedChatId] = signal
                } else {
                    liveGoalStatusByChatId.removeValue(forKey: resolvedChatId)
                }
                updateConfirmedChatList { list in
                    list.updatingItem(id: resolvedChatId) { item in
                        item.updating(activeGoalStatus: .some(sidebarStatus))
                    }
                }
                updateCachedBot(forChatId: resolvedChatId) { bot in
                    bot.updating(activeGoalStatus: .some(sidebarStatus))
                }
                lastGoalUpdatedSignal = signal
            }
            let isBotChat = resolvedChatId.map { id in
                cachedBots.contains(where: { $0.chatId == id })
            } ?? false
            await invalidate(.realtimeGoalUpdated(chatId: resolvedChatId, isBotChat: isBotChat))

        case .notificationCreated(let notification):
            if let notification {
                let alreadyReadLocally = notifications.first(where: { $0.id == notification.id }).map { !$0.isUnread } ?? false
                notificationMutationVersion += 1
                applyNotifications(NotificationListOrder.inserting(notification, into: notifications))
                if notification.isUnread && !alreadyReadLocally {
                    if activeChatId == notification.chatId {
                        await markNotificationRead(notification)
                    } else {
                        updateChatUnreadCountLocally(chatId: notification.chatId)
                        showInAppNotificationBanner(notification)
                    }
                }
            }
            let isBotChat = notification.map { notif in
                cachedBots.contains(where: { $0.chatId == notif.chatId })
            } ?? false
            await invalidate(
                .realtimeNotificationCreated(
                    chatId: notification?.chatId,
                    isBotChat: isBotChat,
                    hasInlinePayload: notification != nil
                )
            )

        case .runStatus(let runId, let chatId, let status, let stopReason):
            chatListReloadSequence += 1
            let signal = RealtimeRunStatusSignal(
                runId: runId,
                chatId: chatId,
                status: status,
                stopReason: stopReason,
                source: .realtimeEvent,
                nonce: UUID()
            )
            switch status {
            case .running:
                let accepted = chatTruthStore.recordRunStarted(
                    chatId: chatId,
                    runId: runId,
                    source: .realtimeEvent,
                    now: nowProvider()
                )
                guard accepted else { return }
                liveRunStatusByChatId[chatId] = signal
                ensureRunWatchdogIfNeeded()
                updateConfirmedChatList { list in
                    list.updatingItem(id: chatId) { item in
                        item.updating(waitingRunId: .some(nil))
                    }
                }
                updateCachedBot(forChatId: chatId) { bot in
                    bot.updating(waitingRunId: .some(nil))
                }
            case .waitingInput:
                chatTruthStore.recordRunWaitingInput(
                    chatId: chatId,
                    runId: runId,
                    source: .realtimeEvent,
                    now: nowProvider()
                )
                stopRunWatchdogIfIdle()
                liveRunStatusByChatId[chatId] = signal
                updateConfirmedChatList { list in
                    list.updatingItem(id: chatId) { item in
                        item.updating(waitingRunId: .some(runId))
                    }
                }
                updateCachedBot(forChatId: chatId) { bot in
                    bot.updating(waitingRunId: .some(runId))
                }
            case .completed, .aborted, .failed, .interrupted, .unknown:
                recordRunTerminal(
                    chatId: chatId,
                    runId: runId,
                    status: status,
                    stopReason: stopReason,
                    source: .realtimeEvent
                )
                updateConfirmedChatList { list in
                    list.updatingItem(id: chatId) { item in
                        item.updating(waitingRunId: .some(nil))
                    }
                }
                updateCachedBot(forChatId: chatId) { bot in
                    bot.updating(waitingRunId: .some(nil))
                }
            }
            if chatId != activeChatId {
                switch status {
                case .waitingInput, .completed, .aborted, .failed, .interrupted:
                    scheduleBackgroundChatPrefetch(chatId: chatId)
                case .running, .unknown:
                    break
                }
            }
            lastRunStatusSignal = signal
            let isBotChat = cachedBots.contains(where: { $0.chatId == chatId })
            await invalidate(.realtimeRunStatus(chatId: chatId, isBotChat: isBotChat))

        case .unknown:
            break
        }
    }

    func effectiveGoalStatus(for chat: ChatListItem) -> String? {
        if let liveRaw = liveGoalStatusByChatId[chat.id]?.status?.trimmingCharacters(in: .whitespacesAndNewlines),
           !liveRaw.isEmpty
        {
            let liveStatus = GoalStatus(rawValue: liveRaw)
            if liveStatus.isNonTerminal {
                return liveStatus.rawValue
            }
        }
        if let serverStatus = chat.activeGoalStatusEnum,
           serverStatus.isNonTerminal
        {
            return serverStatus.rawValue
        }
        return nil
    }

    func effectiveGoalStatus(for bot: BotSummary) -> String? {
        if let botChatId = bot.chatId,
           let liveRaw = liveGoalStatusByChatId[botChatId]?.status?.trimmingCharacters(in: .whitespacesAndNewlines),
           !liveRaw.isEmpty
        {
            let liveStatus = GoalStatus(rawValue: liveRaw)
            if liveStatus.isNonTerminal {
                return liveStatus.rawValue
            }
        }
        if let serverStatus = bot.activeGoalStatusEnum,
           serverStatus.isNonTerminal
        {
            return serverStatus.rawValue
        }
        return nil
    }

    func updateLocalChatGoalStatus(chatId: String, goal: GoalDetail?) {
        chatListReloadSequence += 1
        let sidebarStatus: String? = if let goal, goal.status.isNonTerminal {
            goal.status.rawValue
        } else {
            nil
        }
        if let goal, let sidebarStatus {
            liveGoalStatusByChatId[chatId] = RealtimeGoalUpdatedSignal(
                chatId: chatId,
                goalId: goal.id,
                status: sidebarStatus,
                goal: goal,
                nonce: UUID()
            )
        } else {
            liveGoalStatusByChatId.removeValue(forKey: chatId)
        }
        updateConfirmedChatList { list in
            list.updatingItem(id: chatId) { item in
                item.updating(activeGoalStatus: .some(sidebarStatus))
            }
        }
        updateCachedBot(forChatId: chatId) { bot in
            bot.updating(activeGoalStatus: .some(sidebarStatus))
        }
    }

    func isChatRunning(_ chatId: String) -> Bool {
        chatTruthStore.isChatRunning(chatId)
    }

    func isChatWaitingInput(_ chat: ChatListItem) -> Bool {
        if liveRunStatusByChatId[chat.id]?.status == .waitingInput {
            return true
        }
        return chat.waitingRunId != nil
    }

    func isBotWaitingInput(_ bot: BotSummary) -> Bool {
        if let botChatId = bot.chatId,
           liveRunStatusByChatId[botChatId]?.status == .waitingInput
        {
            return true
        }
        return bot.waitingRunId != nil
    }

    func updateLocalChatWaitingState(chatId: String, waitingRunId: String?) {
        let normalized = waitingRunId?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let normalized, !normalized.isEmpty {
            chatTruthStore.recordRunWaitingInput(
                chatId: chatId,
                runId: normalized,
                source: .localSend,
                now: nowProvider()
            )
            stopRunWatchdogIfIdle()
            liveRunStatusByChatId[chatId] = RealtimeRunStatusSignal(
                runId: normalized,
                chatId: chatId,
                status: .waitingInput,
                stopReason: nil,
                source: .localSend,
                nonce: UUID()
            )
            updateConfirmedChatList { list in
                list.updatingItem(id: chatId) { item in
                    item.updating(waitingRunId: .some(normalized))
                }
            }
            updateCachedBot(forChatId: chatId) { bot in
                bot.updating(waitingRunId: .some(normalized))
            }
        } else {
            chatTruthStore.clearWaitingInput(chatId: chatId)
            if liveRunStatusByChatId[chatId]?.status == .waitingInput {
                liveRunStatusByChatId.removeValue(forKey: chatId)
            }
            updateConfirmedChatList { list in
                list.updatingItem(id: chatId) { item in
                    item.updating(waitingRunId: .some(nil))
                }
            }
            updateCachedBot(forChatId: chatId) { bot in
                bot.updating(waitingRunId: .some(nil))
            }
        }
    }

    private func reconcileLiveStatuses(against list: ChatList) {
        let itemsById = Dictionary(uniqueKeysWithValues: list.allItems.map { ($0.id, $0) })
        for (chatId, goalSignal) in liveGoalStatusByChatId {
            if let item = itemsById[chatId],
               item.activeGoalStatus == goalSignal.status || item.activeGoalStatus == nil
            {
                liveGoalStatusByChatId.removeValue(forKey: chatId)
            }
        }
        for (chatId, runSignal) in liveRunStatusByChatId where runSignal.status == .waitingInput {
            if let item = itemsById[chatId], item.waitingRunId == nil {
                liveRunStatusByChatId.removeValue(forKey: chatId)
                chatTruthStore.clearWaitingInput(chatId: chatId, runId: runSignal.runId)
            }
        }
        for item in list.allItems {
            if let waitingRunId = item.waitingRunId,
               !waitingRunId.isEmpty,
               chatTruthStore.isChatRunning(item.id)
            {
                chatTruthStore.recordRunWaitingInput(
                    chatId: item.id,
                    runId: waitingRunId,
                    source: .serverReconcile,
                    now: nowProvider()
                )
                liveRunStatusByChatId[item.id] = RealtimeRunStatusSignal(
                    runId: waitingRunId,
                    chatId: item.id,
                    status: .waitingInput,
                    stopReason: nil,
                    source: .serverReconcile
                )
            }
        }
        stopRunWatchdogIfIdle()
    }

    // MARK: - Chat Truth & Run Reconciliation Watchdog

    func handleMemoryWarning() {
        let retained: Set<String> = if let activeChatId { [activeChatId] } else { [] }
        chatTruthStore.evictCachedDetails(keeping: retained)
    }

    func cachedChatDetail(for chatId: String) -> ChatDetail? {
        chatTruthStore.confirmedDetail(for: chatId)
    }

    /// Returns a RAM-cached transcript only when it is fresh, offline fallback is needed, or a run
    /// is actively in flight (so multi-turn chats keep prior turns visible alongside the pending prompt).
    func seedableChatDetail(for chatId: String) -> ChatDetail? {
        guard let detail = chatTruthStore.confirmedDetail(for: chatId) else {
            return nil
        }
        if chatTruthStore.hasFreshDetail(for: chatId) || isOffline || chatTruthStore.isChatRunning(chatId) {
            return detail
        }
        return nil
    }

    func hasFreshChatDetail(for chatId: String) -> Bool {
        chatTruthStore.hasFreshDetail(for: chatId)
    }

    func isChatDetailStale(for chatId: String) -> Bool {
        chatTruthStore.isDetailStale(for: chatId)
    }

    func pendingUserMessages(for chatId: String) -> [PendingUserMessageEntry] {
        chatTruthStore.pendingUserMessages(for: chatId)
    }

    func recordPendingUserMessage(chatId: String, entry: PendingUserMessageEntry) {
        chatTruthStore.recordPendingUserMessage(chatId: chatId, entry: entry)
    }

    func removePendingUserMessage(chatId: String, messageId: String) {
        chatTruthStore.removePendingUserMessage(chatId: chatId, messageId: messageId)
    }

    func beginChatDetailFetch(for chatId: String) -> Int {
        chatTruthStore.beginDetailFetch(chatId: chatId)
    }

    func commitConfirmedChatDetail(
        _ detail: ChatDetail,
        fetchedAtVersion: Int,
        expectedSessionGeneration: Int,
        persistToOfflineCache: Bool = true
    ) async {
        guard authSessionGeneration == expectedSessionGeneration else { return }
        guard !pendingDeletedChatIds.contains(detail.id) else { return }
        if let botId = detail.botId,
           pendingDeletedBotIds.contains(botId) || confirmedDeletedBotIds.contains(botId)
        {
            return
        }
        let accepted = chatTruthStore.commitConfirmedDetail(detail, fetchedAtVersion: fetchedAtVersion)
        guard accepted else { return }
        if persistToOfflineCache, !detail.isIncognito, let serverURL = activeSession?.serverURL {
            _ = try? await offlineCache.saveChatDetail(detail, for: serverURL)
            guard authSessionGeneration == expectedSessionGeneration else { return }
        }
    }

    func clearChatTruth(chatId: String) {
        inFlightChatPrefetches[chatId]?.cancel()
        inFlightChatPrefetches.removeValue(forKey: chatId)
        inFlightChatPrefetchTokens.removeValue(forKey: chatId)
        chatTruthStore.clearChat(chatId: chatId)
        liveRunStatusByChatId.removeValue(forKey: chatId)
        stopRunWatchdogIfIdle()
    }

    func recordLocalRunStarted(chatId: String, runId: String, source: RunTruthSource) {
        let accepted = chatTruthStore.recordRunStarted(
            chatId: chatId,
            runId: runId,
            source: source,
            now: nowProvider()
        )
        guard accepted else { return }
        liveRunStatusByChatId[chatId] = RealtimeRunStatusSignal(
            runId: runId,
            chatId: chatId,
            status: .running,
            stopReason: nil,
            source: source,
            nonce: UUID()
        )
        ensureRunWatchdogIfNeeded()
    }

    func recordRunHeartbeat(chatId: String, runId: String?) {
        let now = nowProvider()
        guard chatTruthStore.needsRunHeartbeat(
            chatId: chatId,
            runId: runId,
            now: now,
            minInterval: 2.0
        ) else {
            return
        }
        chatTruthStore.recordRunHeartbeat(chatId: chatId, runId: runId, now: now)
    }

    func recordRunTransportDrop(chatId: String, runId: String?) {
        chatTruthStore.recordRunTransportInterrupted(chatId: chatId, runId: runId)
        if let runId, !runId.isEmpty {
            if liveRunStatusByChatId[chatId]?.runId == runId || liveRunStatusByChatId[chatId]?.status == .running {
                liveRunStatusByChatId.removeValue(forKey: chatId)
            }
        } else {
            liveRunStatusByChatId.removeValue(forKey: chatId)
        }
        stopRunWatchdogIfIdle()
    }

    func recordRunTerminal(
        chatId: String,
        runId: String?,
        status: RunStatus,
        stopReason: String? = nil,
        errorMessage: String? = nil,
        source: RunTruthSource
    ) {
        chatTruthStore.recordRunTerminal(
            chatId: chatId,
            runId: runId,
            status: status,
            stopReason: stopReason,
            errorMessage: errorMessage,
            source: source,
            now: nowProvider()
        )
        if !chatTruthStore.isChatRunning(chatId) {
            if let runId, !runId.isEmpty {
                if liveRunStatusByChatId[chatId]?.runId == runId || liveRunStatusByChatId[chatId]?.status == .running {
                    liveRunStatusByChatId.removeValue(forKey: chatId)
                }
            } else {
                liveRunStatusByChatId.removeValue(forKey: chatId)
            }
        }
        stopRunWatchdogIfIdle()
    }

    func recordNoActiveRunOnAttach(chatId: String) {
        guard chatTruthStore.isChatRunning(chatId) else { return }
        let runId = chatTruthStore.runningRunId(for: chatId)
        recordRunTerminal(
            chatId: chatId,
            runId: runId,
            status: .completed,
            source: .serverReconcile
        )
    }

    func scheduleBackgroundChatPrefetch(chatId: String) {
        guard !chatId.isEmpty, activeSession?.serverURL != nil else { return }
        _ = startOrJoinChatPrefetch(chatId: chatId, force: false)
    }

    func awaitInFlightPrefetchIfAny(for chatId: String) async -> ChatDetail? {
        guard let existingTask = inFlightChatPrefetches[chatId] else {
            return nil
        }
        return await existingTask.value
    }

    @discardableResult
    func prefetchChatDetail(chatId: String, force: Bool = false) async -> ChatDetail? {
        if !force && chatTruthStore.hasFreshDetail(for: chatId) {
            return chatTruthStore.confirmedDetail(for: chatId)
        }
        if let existingTask = inFlightChatPrefetches[chatId] {
            let result = await existingTask.value
            if !force || chatTruthStore.hasFreshDetail(for: chatId) {
                return result
            }
        }
        return await startOrJoinChatPrefetch(chatId: chatId, force: force).value
    }

    @discardableResult
    private func startOrJoinChatPrefetch(chatId: String, force: Bool) -> Task<ChatDetail?, Never> {
        if !force, let existingTask = inFlightChatPrefetches[chatId] {
            return existingTask
        }
        if force, let previous = inFlightChatPrefetches[chatId] {
            previous.cancel()
            inFlightChatPrefetches.removeValue(forKey: chatId)
            inFlightChatPrefetchTokens.removeValue(forKey: chatId)
        }
        let generation = authSessionGeneration
        let token = UUID()
        inFlightChatPrefetchTokens[chatId] = token
        let task = Task<ChatDetail?, Never> { @MainActor [weak self] in
            guard let self else { return nil }
            defer {
                if self.authSessionGeneration == generation,
                   self.inFlightChatPrefetchTokens[chatId] == token
                {
                    self.inFlightChatPrefetches.removeValue(forKey: chatId)
                    self.inFlightChatPrefetchTokens.removeValue(forKey: chatId)
                }
            }
            guard self.authSessionGeneration == generation,
                  !Task.isCancelled,
                  !self.pendingDeletedChatIds.contains(chatId)
            else {
                return nil
            }
            var latestDetail: ChatDetail?
            for _ in 0..<3 {
                guard self.authSessionGeneration == generation,
                      !Task.isCancelled,
                      !self.pendingDeletedChatIds.contains(chatId)
                else {
                    return latestDetail
                }
                let fetchVersion = self.chatTruthStore.beginDetailFetch(chatId: chatId)
                do {
                    let detail = try await self.apiClient.getChat(id: chatId)
                    guard self.authSessionGeneration == generation,
                          !Task.isCancelled,
                          !self.pendingDeletedChatIds.contains(chatId)
                    else {
                        return latestDetail
                    }
                    await self.commitConfirmedChatDetail(
                        detail,
                        fetchedAtVersion: fetchVersion,
                        expectedSessionGeneration: generation,
                        persistToOfflineCache: !detail.isIncognito
                    )
                    latestDetail = self.chatTruthStore.confirmedDetail(for: chatId) ?? detail
                    if !self.chatTruthStore.isDetailStale(for: chatId) {
                        return latestDetail
                    }
                } catch let error as KorgiAPIError {
                    if self.authSessionGeneration == generation, error.isOfflineError {
                        self.isOffline = true
                    }
                    return latestDetail
                } catch {
                    return latestDetail
                }
            }
            return latestDetail
        }
        inFlightChatPrefetches[chatId] = task
        return task
    }

    func ensureRunWatchdogIfNeeded() {
        guard runWatchdogTask == nil,
              chatTruthStore.hasRunningChats,
              activeSession?.serverURL != nil,
              !isSigningOut,
              currentScenePhase != .background
        else {
            return
        }
        let generation = authSessionGeneration
        let config = runWatchdogConfig
        let sleepOp = runWatchdogSleep
        let token = UUID()
        runWatchdogToken = token
        let watchdog = RunReconciliationWatchdog(config: config, sleep: sleepOp)
        runWatchdogTask = Task { @MainActor [weak self] in
            await watchdog.run { [weak self] in
                await self?.handleWatchdogTick(expectedGeneration: generation) ?? false
            }
            if let self, self.runWatchdogToken == token {
                self.runWatchdogTask = nil
                self.runWatchdogToken = nil
            }
        }
    }

    private func handleWatchdogTick(expectedGeneration: Int) async -> Bool {
        guard authSessionGeneration == expectedGeneration,
              !isSigningOut,
              currentScenePhase != .background
        else {
            return false
        }
        await reconcileActiveRuns(onlyStale: true)
        return chatTruthStore.hasRunningChats
            && authSessionGeneration == expectedGeneration
            && !isSigningOut
            && currentScenePhase != .background
    }

    private func stopRunWatchdogIfIdle() {
        if !chatTruthStore.hasRunningChats {
            stopRunWatchdog()
        }
    }

    private func stopRunWatchdog() {
        runWatchdogTask?.cancel()
        runWatchdogTask = nil
        runWatchdogToken = nil
    }

    func reconcileActiveRuns(onlyStale: Bool) async {
        let generation = authSessionGeneration
        guard activeSession?.serverURL != nil, !isSigningOut else { return }

        let targets = onlyStale
            ? chatTruthStore.staleRunningRuns(
                now: nowProvider(),
                staleThreshold: runWatchdogConfig.staleThresholdSeconds
            )
            : chatTruthStore.allRunsToReconcile()
        guard !targets.isEmpty else { return }

        for (chatId, runId) in targets {
            guard authSessionGeneration == generation, !Task.isCancelled else { return }
            let startRunVersion = chatTruthStore.runMutationVersion(for: chatId)
            do {
                let run = try await apiClient.getRun(id: runId)
                guard authSessionGeneration == generation, !Task.isCancelled else { return }
                guard chatTruthStore.runMutationVersion(for: chatId) == startRunVersion else { continue }
                isOffline = false

                if run.status == .running && run.active {
                    if chatTruthStore.isChatRunning(chatId) {
                        chatTruthStore.recordRunHeartbeat(chatId: chatId, runId: runId, now: nowProvider())
                    } else if chatTruthStore.unreachableRunIdsByChatId[chatId] == runId {
                        recordLocalRunStarted(chatId: chatId, runId: runId, source: .serverReconcile)
                        lastRunStatusSignal = RealtimeRunStatusSignal(
                            runId: runId,
                            chatId: chatId,
                            status: .running,
                            source: .serverReconcile
                        )
                    }
                } else if run.status == .waitingInput {
                    chatTruthStore.recordRunWaitingInput(
                        chatId: chatId,
                        runId: runId,
                        source: .serverReconcile,
                        now: nowProvider()
                    )
                    stopRunWatchdogIfIdle()
                    let signal = RealtimeRunStatusSignal(
                        runId: runId,
                        chatId: chatId,
                        status: .waitingInput,
                        stopReason: run.stopReason,
                        source: .serverReconcile
                    )
                    liveRunStatusByChatId[chatId] = signal
                    updateConfirmedChatList { list in
                        list.updatingItem(id: chatId) { item in
                            item.updating(waitingRunId: .some(runId))
                        }
                    }
                    updateCachedBot(forChatId: chatId) { bot in
                        bot.updating(waitingRunId: .some(runId))
                    }
                    lastRunStatusSignal = signal
                    if cachedBots.contains(where: { $0.chatId == chatId }) {
                        _ = await refreshBots()
                    } else {
                        await reloadFilteredChats()
                    }
                    await prefetchChatDetail(chatId: chatId, force: true)
                } else {
                    let resolvedStatus: RunStatus = (run.status == .running) ? .completed : run.status
                    recordRunTerminal(
                        chatId: chatId,
                        runId: runId,
                        status: resolvedStatus,
                        stopReason: run.stopReason,
                        errorMessage: run.error,
                        source: .serverReconcile
                    )
                    updateConfirmedChatList { list in
                        list.updatingItem(id: chatId) { item in
                            item.updating(waitingRunId: .some(nil))
                        }
                    }
                    updateCachedBot(forChatId: chatId) { bot in
                        bot.updating(waitingRunId: .some(nil))
                    }
                    let signal = RealtimeRunStatusSignal(
                        runId: runId,
                        chatId: chatId,
                        status: resolvedStatus,
                        stopReason: run.stopReason,
                        source: .serverReconcile
                    )
                    lastRunStatusSignal = signal
                    if cachedBots.contains(where: { $0.chatId == chatId }) {
                        _ = await refreshBots()
                    } else {
                        await reloadFilteredChats()
                    }
                    await prefetchChatDetail(chatId: chatId, force: true)
                }
            } catch let error {
                guard authSessionGeneration == generation, !Task.isCancelled else { return }
                guard chatTruthStore.runMutationVersion(for: chatId) == startRunVersion else { continue }
                if error.errorCode == .notFound || isBareNotFoundError(error) {
                    recordRunTerminal(
                        chatId: chatId,
                        runId: runId,
                        status: .completed,
                        source: .serverReconcile
                    )
                    updateConfirmedChatList { list in
                        list.updatingItem(id: chatId) { item in
                            item.updating(waitingRunId: .some(nil))
                        }
                    }
                    updateCachedBot(forChatId: chatId) { bot in
                        bot.updating(waitingRunId: .some(nil))
                    }
                    let signal = RealtimeRunStatusSignal(
                        runId: runId,
                        chatId: chatId,
                        status: .completed,
                        source: .serverReconcile
                    )
                    lastRunStatusSignal = signal
                    if cachedBots.contains(where: { $0.chatId == chatId }) {
                        _ = await refreshBots()
                    } else {
                        await reloadFilteredChats()
                    }
                    await prefetchChatDetail(chatId: chatId, force: true)
                } else if isTransientRunProbeError(error) {
                    if error.isOfflineError {
                        isOffline = true
                    }
                    let cleared = chatTruthStore.recordRunProbeFailure(
                        chatId: chatId,
                        runId: runId,
                        now: nowProvider(),
                        maxUnreachableDuration: runWatchdogConfig.maxUnreachableSeconds
                    )
                    if cleared {
                        liveRunStatusByChatId.removeValue(forKey: chatId)
                        stopRunWatchdogIfIdle()
                        lastRunStatusSignal = RealtimeRunStatusSignal(
                            runId: runId,
                            chatId: chatId,
                            status: .interrupted,
                            source: .serverReconcile
                        )
                    }
                }
            }
        }
    }

    private func isBareNotFoundError(_ error: KorgiAPIError) -> Bool {
        if case .unexpectedStatusCode(404, _) = error {
            return true
        }
        return false
    }

    private func isTransientRunProbeError(_ error: KorgiAPIError) -> Bool {
        if error.isOfflineError {
            return true
        }
        switch error {
        case .serverError(let statusCode, _), .unexpectedStatusCode(let statusCode, _):
            return statusCode >= 500
        case .rateLimited:
            return true
        case .transport:
            return true
        default:
            return false
        }
    }

    private func resetChatTruthAndWatchdog() {
        stopRunWatchdog()
        for task in inFlightChatPrefetches.values {
            task.cancel()
        }
        inFlightChatPrefetches.removeAll()
        inFlightChatPrefetchTokens.removeAll()
        chatTruthStore.resetAll()
    }

    // MARK: - Confirmed Base & Pure Optimistic Projection

    private func setConfirmedChatList(_ list: ChatList) {
        confirmedChatList = list
        republishProjectedChats()
    }

    private func updateConfirmedChatList(_ transform: (ChatList) -> ChatList) {
        confirmedChatList = transform(confirmedChatList)
        republishProjectedChats()
    }

    private func setConfirmedBots(_ bots: [BotSummary]) {
        confirmedBots = bots
        republishProjectedBots()
    }

    private func updateConfirmedBots(_ transform: (inout [BotSummary]) -> Void) {
        transform(&confirmedBots)
        republishProjectedBots()
    }

    private func republishProjectedChats() {
        isApplyingProjection = true
        defer { isApplyingProjection = false }
        cachedChatList = reconcilingPendingChatMutations(confirmedChatList)
    }

    private func republishProjectedBots() {
        isApplyingProjection = true
        defer { isApplyingProjection = false }
        cachedBots = confirmedBots.filter { !pendingDeletedBotIds.contains($0.id) }
    }

    private func reconcilingPendingChatMutations(_ list: ChatList) -> ChatList {
        var result = list
        for item in pendingInsertedChatsById.values {
            result = result.inserting(item)
        }
        for deletedBotId in pendingDeletedBotIds {
            result = result.removingChats(forBotId: deletedBotId)
        }
        for deletedId in pendingDeletedChatIds {
            result = result.removingChat(id: deletedId)
        }
        for (chatId, pendingRename) in pendingRenameTitlesByChatId {
            result = result.updatingItem(id: chatId) { $0.updating(title: pendingRename.title) }
        }
        for (chatId, pendingPin) in pendingPinStatesByChatId {
            result = result.settingPinnedAt(forChatId: chatId, pinnedAt: pendingPin.pinnedAt)
        }
        return result
    }

    // MARK: - Chat Management Actions

    /// Inserts a server-confirmed newly created chat (such as a completed branch) into the confirmed list.
    func insertConfirmedChat(_ summary: ChatSummary, expectedSessionGeneration: Int) {
        guard authSessionGeneration == expectedSessionGeneration, !summary.isIncognito else { return }
        chatMutationVersion += 1
        chatListReloadSequence += 1
        pendingDeletedChatIds.remove(summary.id)
        pendingInsertedChatsById.removeValue(forKey: summary.id)
        updateConfirmedChatList { $0.inserting(ChatListItem.from(summary)) }
    }

    /// Inserts a speculative first-send chat into the in-memory overlay only (never persisted to disk).
    func insertPendingChat(_ summary: ChatSummary, expectedSessionGeneration: Int) {
        guard authSessionGeneration == expectedSessionGeneration, !summary.isIncognito else { return }
        chatMutationVersion += 1
        chatListReloadSequence += 1
        pendingDeletedChatIds.remove(summary.id)
        pendingInsertedChatsById[summary.id] = ChatListItem.from(summary)
        republishProjectedChats()
    }

    /// Promotes a pending first-send chat into the confirmed list once the server accepts the run.
    func confirmPendingChat(id: String, expectedSessionGeneration: Int) {
        guard authSessionGeneration == expectedSessionGeneration else { return }
        guard let pendingItem = pendingInsertedChatsById.removeValue(forKey: id) else { return }
        chatMutationVersion += 1
        chatListReloadSequence += 1
        updateConfirmedChatList { $0.inserting(pendingItem) }
    }

    /// Rolls back a speculative first-send chat when the server rejects or fails before creating it.
    func removePendingChat(id: String, expectedSessionGeneration: Int) {
        guard authSessionGeneration == expectedSessionGeneration else { return }
        guard pendingInsertedChatsById.removeValue(forKey: id) != nil else { return }
        chatMutationVersion += 1
        chatListReloadSequence += 1
        republishProjectedChats()
    }

    /// Updates a server-confirmed chat's model in the confirmed list and offline cache.
    func updateConfirmedChatModel(
        id: String,
        modelId: String?,
        expectedSessionGeneration: Int
    ) async {
        guard authSessionGeneration == expectedSessionGeneration else { return }
        chatMutationVersion += 1
        chatListReloadSequence += 1
        updateConfirmedChatList { list in
            list.updatingItem(id: id) { $0.updating(modelId: .some(modelId)) }
        }
        if let serverURL = activeSession?.serverURL {
            try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
            guard authSessionGeneration == expectedSessionGeneration else { return }
        }
    }

    func pinOrUnpinChat(_ chat: ChatListItem) async throws(KorgiAPIError) {
        guard !pendingPinChatIds.contains(chat.id) else { return }
        let startSessionGeneration = authSessionGeneration
        let currentItem = cachedChatList.allItems.first(where: { $0.id == chat.id })
        let wasPinned = currentItem?.isPinned ?? chat.isPinned
        let targetPinnedAt: Date? = wasPinned ? nil : Date()
        let pinToken = UUID()

        pendingPinChatIds.insert(chat.id)
        pendingPinStatesByChatId[chat.id] = (pinToken, targetPinnedAt)
        chatMutationVersion += 1
        chatListReloadSequence += 1
        republishProjectedChats()
        defer {
            if authSessionGeneration == startSessionGeneration {
                pendingPinChatIds.remove(chat.id)
                if pendingPinStatesByChatId[chat.id]?.token == pinToken {
                    pendingPinStatesByChatId.removeValue(forKey: chat.id)
                }
            }
        }

        do {
            let confirmedPinnedAt: Date?
            if wasPinned {
                let response = try await apiClient.unpinChat(id: chat.id)
                confirmedPinnedAt = response.pinnedAt
            } else {
                let response = try await apiClient.pinChat(id: chat.id)
                confirmedPinnedAt = response.pinnedAt ?? targetPinnedAt
            }
            guard authSessionGeneration == startSessionGeneration else { return }
            if pendingPinStatesByChatId[chat.id]?.token == pinToken {
                pendingPinStatesByChatId.removeValue(forKey: chat.id)
            }
            chatMutationVersion += 1
            chatListReloadSequence += 1
            updateConfirmedChatList { list in
                list.settingPinnedAt(forChatId: chat.id, pinnedAt: confirmedPinnedAt)
            }
            if let serverURL = activeSession?.serverURL {
                try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
                guard authSessionGeneration == startSessionGeneration else { return }
            }
            await invalidate(.chatPinnedChanged(chatId: chat.id))
        } catch {
            if authSessionGeneration == startSessionGeneration,
               pendingPinStatesByChatId[chat.id]?.token == pinToken
            {
                pendingPinStatesByChatId.removeValue(forKey: chat.id)
                chatMutationVersion += 1
                chatListReloadSequence += 1
                republishProjectedChats()
            }
            throw error
        }
    }

    func renameChat(id: String, title: String) async throws(KorgiAPIError) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let nextTitle = String(trimmed.prefix(200))
        let startSessionGeneration = authSessionGeneration
        let renameToken = UUID()

        // Apply rename optimistically in the overlay only; confirmedChatList retains the last server-accepted title.
        chatMutationVersion += 1
        chatListReloadSequence += 1
        pendingRenameTitlesByChatId[id] = (renameToken, nextTitle)
        republishProjectedChats()
        lastChatUpdatedSignal = ChatUpdatedSignal(chatId: id, nonce: UUID())

        do {
            let response = try await apiClient.renameChat(id: id, title: nextTitle)
            guard authSessionGeneration == startSessionGeneration else { return }
            let acceptedTitle = response.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? nextTitle
                : response.title
            if pendingRenameTitlesByChatId[id]?.token == renameToken {
                pendingRenameTitlesByChatId.removeValue(forKey: id)
            }
            chatMutationVersion += 1
            chatListReloadSequence += 1
            updateConfirmedChatList { list in
                list.updatingItem(id: id) { $0.updating(title: acceptedTitle) }
            }
            if let serverURL = activeSession?.serverURL {
                try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
                guard authSessionGeneration == startSessionGeneration else { return }
            }
            await invalidate(.chatRenamed(chatId: id))
        } catch {
            if authSessionGeneration == startSessionGeneration,
               pendingRenameTitlesByChatId[id]?.token == renameToken
            {
                pendingRenameTitlesByChatId.removeValue(forKey: id)
                chatMutationVersion += 1
                chatListReloadSequence += 1
                republishProjectedChats()
                lastChatUpdatedSignal = ChatUpdatedSignal(chatId: id, nonce: UUID())
            }
            throw error
        }
    }

    func deleteChat(id: String) async throws(KorgiAPIError) {
        let startSessionGeneration = authSessionGeneration

        // Speculative in-memory removal only; confirmedChatList, offline cache, and live status stay untouched until confirmed.
        chatMutationVersion += 1
        chatListReloadSequence += 1
        pendingDeletedChatIds.insert(id)
        republishProjectedChats()

        do {
            _ = try await apiClient.deleteChat(id: id)
        } catch let error {
            guard authSessionGeneration == startSessionGeneration else { throw error }
            pendingDeletedChatIds.remove(id)
            if error.errorCode == .notFound {
                // Server confirmed absence: commit deletion to confirmed state and offline cache.
                pendingInsertedChatsById.removeValue(forKey: id)
                pendingRenameTitlesByChatId.removeValue(forKey: id)
                pendingPinStatesByChatId.removeValue(forKey: id)
                chatMutationVersion += 1
                chatListReloadSequence += 1
                clearChatTruth(chatId: id)
                liveGoalStatusByChatId.removeValue(forKey: id)
                updateConfirmedChatList { $0.removingChat(id: id) }
                if let serverURL = activeSession?.serverURL {
                    try? await offlineCache.deleteChat(id: id, for: serverURL)
                    guard authSessionGeneration == startSessionGeneration else { return }
                    try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
                }
                return
            }
            chatMutationVersion += 1
            chatListReloadSequence += 1
            republishProjectedChats()
            throw error
        }

        guard authSessionGeneration == startSessionGeneration else { return }
        pendingDeletedChatIds.remove(id)
        pendingInsertedChatsById.removeValue(forKey: id)
        pendingRenameTitlesByChatId.removeValue(forKey: id)
        pendingPinStatesByChatId.removeValue(forKey: id)
        chatMutationVersion += 1
        chatListReloadSequence += 1
        clearChatTruth(chatId: id)
        liveGoalStatusByChatId.removeValue(forKey: id)
        updateConfirmedChatList { $0.removingChat(id: id) }
        if let serverURL = activeSession?.serverURL {
            try? await offlineCache.deleteChat(id: id, for: serverURL)
            guard authSessionGeneration == startSessionGeneration else { return }
            try? await offlineCache.saveChatList(confirmedChatList, for: serverURL)
            guard authSessionGeneration == startSessionGeneration else { return }
        }
        await invalidate(.chatDeleted(chatId: id))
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

    // MARK: - Settings & Local Preferences

    func setAppearance(_ appearance: AppAppearance) {
        preferencesStore.setAppearance(appearance)
        appAppearance = appearance
    }

    func setLanguage(_ language: AppLanguage) {
        preferencesStore.setLanguage(language)
        KorgiLocalization.setLanguage(language)
        UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        appLanguage = language

        // Keep device push registration locale synchronized with the user's chosen language.
        if let serverURL = activeSession?.serverURL,
           let tokenHex = latestAPNsDeviceTokenHex,
           pushPermissionState.canReceivePushes
        {
            Task { @MainActor [weak self] in
                await self?.schedulePushRegistration(for: serverURL, deviceTokenHex: tokenHex)
            }
        }
    }

    func setPreferredDefaultModel(_ modelId: String?) {
        guard let serverURL = activeSession?.serverURL else { return }
        let normalized = modelId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effective = (normalized?.isEmpty == false) ? normalized : nil
        preferencesStore.setPreferredDefaultModelId(effective, for: serverURL)
        preferredDefaultModelId = effective
    }

    @discardableResult
    func refreshServerInfo() async -> Bool {
        guard let serverURL = activeSession?.serverURL else { return false }
        let generation = authSessionGeneration
        do {
            let info = try await apiClient.getServer(at: serverURL)
            guard authSessionGeneration == generation else { return false }
            isOffline = false
            if let existing = sessionStore.load(), existing.serverURL == serverURL {
                let updated = existing.updatingServerInfo(info)
                try? sessionStore.save(updated)
                activeSession = updated
            }
            return true
        } catch let error {
            guard authSessionGeneration == generation else { return false }
            if error.isOfflineError {
                isOffline = true
            }
            return false
        }
    }

    @discardableResult
    func refreshModels() async throws(KorgiAPIError) -> ModelList {
        let generation = authSessionGeneration
        let fetched = try await apiClient.listModels()
        if authSessionGeneration == generation {
            isOffline = false
            models = fetched
        }
        return fetched
    }

    // MARK: - Sign Out & Change Server

    func signOut() async {
        let serverURL = activeSession?.serverURL
        isSigningOut = true
        authSessionGeneration += 1
        chatListReloadSequence += 1
        notificationMutationVersion += 1
        stopRealtimeEvents()
        resetChatTruthAndWatchdog()
        await quiescePushRegistration()
        dismissInAppNotificationBanner()
        await attachmentTransferManager.clearAll()
        let cacheCleared = await sessionManager.signOut(clearServerURL: false)
        if let serverURL {
            pushCoordinator.clearMetadata(for: serverURL)
            preferencesStore.clearServerPreferences(for: serverURL)
            if cacheCleared {
                UserDefaults.standard.removeObject(forKey: pendingBotCleanupDefaultsKey(for: serverURL))
            }
        }
        SystemPushManager.clearAllDeliveredNotifications()
        SystemPushManager.updateBadgeCount(0)
        clearInMemoryUserData(clearServer: false)
        isSigningOut = false
    }

    func changeServer() async {
        let serverURL = activeSession?.serverURL
        isSigningOut = true
        authSessionGeneration += 1
        chatListReloadSequence += 1
        notificationMutationVersion += 1
        stopRealtimeEvents()
        resetChatTruthAndWatchdog()
        await quiescePushRegistration()
        dismissInAppNotificationBanner()
        await attachmentTransferManager.clearAll()
        let cacheCleared = await sessionManager.changeServer()
        if let serverURL {
            pushCoordinator.clearMetadata(for: serverURL)
            preferencesStore.clearServerPreferences(for: serverURL)
            if cacheCleared {
                UserDefaults.standard.removeObject(forKey: pendingBotCleanupDefaultsKey(for: serverURL))
            }
        }
        SystemPushManager.clearAllDeliveredNotifications()
        SystemPushManager.updateBadgeCount(0)
        clearInMemoryUserData(clearServer: true)
        isSigningOut = false
    }

    @discardableResult
    private func apply(
        _ snapshot: SessionBootstrapSnapshot,
        expectedBotVersion: Int? = nil,
        expectedBotDeletionVersion: Int? = nil,
        expectedChatMutationVersion: Int? = nil
    ) -> [BotSummary]? {
        // Evaluate chat eligibility against pre-snapshot botDeletionVersion and chatMutationVersion
        // so deletions discovered within this same snapshot do not invalidate its own chat list,
        // while any concurrent chat delete/rename/pin/insert rejects a stale snapshot.
        let chatsEligible = (expectedBotDeletionVersion == nil || expectedBotDeletionVersion == botDeletionVersion)
            && (expectedChatMutationVersion == nil || expectedChatMutationVersion == chatMutationVersion)

        if let me = snapshot.me {
            self.me = me
        }
        var installedConfirmedBots: [BotSummary]?
        if let bots = snapshot.bots,
           expectedBotVersion == nil || expectedBotVersion == botMutationVersion
        {
            if snapshot.botsConfirmed {
                let previousIds = Set(self.confirmedBots.map(\.id))
                let nextIds = Set(bots.map(\.id))
                let removedIds = previousIds.subtracting(nextIds)
                self.confirmedDeletedBotIds.subtract(nextIds)
                self.confirmedDeletedBotIds.formUnion(removedIds)
                if !removedIds.isEmpty {
                    self.botDeletionVersion += 1
                }
                installedConfirmedBots = bots
            }
            setConfirmedBots(bots)
            reconcileLiveBotStatuses(against: self.cachedBots)
            self.lastBotUpdatedSignal = UUID()
        }
        if let chats = snapshot.chats, chatsEligible {
            let sanitizedChats = confirmedDeletedBotIds.reduce(chats) { partial, deletedBotId in
                partial.removingChats(forBotId: deletedBotId)
            }
            chatListReloadSequence += 1
            setConfirmedChatList(sanitizedChats)
            reconcileLiveStatuses(against: self.cachedChatList)
        }
        if let models = snapshot.models {
            self.models = models
        }
        self.isOffline = snapshot.isOffline
        return installedConfirmedBots
    }

    private func clearInMemoryUserData(clearServer: Bool) {
        authSessionGeneration += 1
        chatMutationVersion += 1
        chatListReloadSequence += 1
        notificationMutationVersion += 1
        botMutationVersion += 1
        botDeletionVersion += 1
        botRefreshGeneration += 1
        inFlightDeleteTokensByBotId.removeAll()
        deleteAttemptEndSeqByBotId.removeAll()
        hasRequestedPushPermissionThisSession = false
        me = nil
        cachedChatList = ChatList()
        cachedBots = []
        confirmedDeletedBotIds = []
        models = nil
        preferredDefaultModelId = nil
        effectiveRetrievalModelId = nil
        retrievalModelMutationVersion = 0
        inFlightRetrievalModelMutations = 0
        notifications = []
        unreadNotificationCount = 0
        notificationsError = nil
        inAppNotificationBanner = nil
        recentlyPresentedInAppNotifications = [:]
        isPushRegisteredOnServer = false
        liveRunStatusByChatId = [:]
        liveGoalStatusByChatId = [:]
        resetChatTruthAndWatchdog()
        activeChatId = nil
        isOffline = false
        lastBookmarkChangedSignal = nil
        lastBookmarksInvalidatedSignal = nil
        lastChatUpdatedSignal = nil
        cancelBackgroundInvalidationTasks()
        lastBotUpdatedSignal = nil
        lastBotConversationResetSignal = nil
        lastRunStatusSignal = nil
        lastGoalUpdatedSignal = nil
        lastRealtimeReconnectSignal = nil
        lastForegroundResumeSignal = nil
        pendingPushRoute = nil
        if clearServer {
            verifiedServer = nil
            activeSession = nil
            preferredDefaultModelId = nil
        } else {
            activeSession = sessionStore.load()
        }
        route = coordinator.currentRoute
    }
}
