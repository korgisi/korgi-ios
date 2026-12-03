import AudioToolbox
import Foundation
import KorgiCore
import KorgiPersistence
import Observation
import SwiftUI
import UIKit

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

struct RealtimeRunStatusSignal: Equatable {
    let runId: String
    let chatId: String
    let status: RunStatus
    let stopReason: String?
    let nonce: UUID
}

struct RealtimeGoalUpdatedSignal: Equatable {
    let chatId: String
    let goalId: String?
    let status: String?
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
    var cachedChatList: ChatList = ChatList()
    var cachedBots: [BotSummary] = []
    var models: ModelList?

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
    var activeBotFilter: BotChatFilter = .all
    var activeChatId: String?
    var isOffline: Bool = false
    var isRefreshing: Bool = false
    var isRealtimeConnected: Bool = false
    var pendingDeepLink: KorgiDeepLink?
    var pendingPushRoute: PendingPushRoute?
    var lastChatUpdatedSignal: ChatUpdatedSignal?
    var lastRunStatusSignal: RealtimeRunStatusSignal?
    var lastGoalUpdatedSignal: RealtimeGoalUpdatedSignal?
    var lastRealtimeReconnectSignal: UUID?
    var lastBookmarkChangedSignal: BookmarkChangedSignal?
    var liveRunStatusByChatId: [String: RealtimeRunStatusSignal] = [:]
    var liveGoalStatusByChatId: [String: RealtimeGoalUpdatedSignal] = [:]

    let sessionStore: UserDefaultsServerSessionStore
    let credentialStore: CredentialStore
    let coordinator: SessionStateCoordinator
    let apiClient: KorgiAPIClient
    let streamClient: KorgiStreamClient
    let pushCoordinator: PushRegistrationCoordinator
    let signedURLCache: SignedURLCache
    let attachmentTransferManager: AttachmentTransferManager
    let offlineCache: OfflineCacheStore
    let sessionManager: SessionManager

    private var realtimeTask: Task<Void, Never>?
    private var bannerDismissTask: Task<Void, Never>?
    private var pushRegisterTask: Task<Void, Never>?
    private var authSessionGeneration: Int = 0
    private var currentScenePhase: ScenePhase = .active
    private var wasBackgrounded: Bool = false
    private var hasRequestedPushPermissionThisSession: Bool = false
    private var latestAPNsDeviceTokenHex: String?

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
        self.pushCoordinator = PushRegistrationCoordinator(
            relayClient: PushRelayClient(),
            deviceAPI: apiClient,
            credentialStore: credentialStore,
            metadataStore: UserDefaultsPushRegistrationMetadataStore(suiteName: AppConstants.appGroupIdentifier)
        )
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
                let previousServerURL = self.activeSession?.serverURL
                self.route = newRoute
                self.activeSession = self.sessionStore.load()
                if case .login = newRoute {
                    self.authSessionGeneration += 1
                    self.stopRealtimeEvents()
                    self.pushRegisterTask?.cancel()
                    self.pushRegisterTask = nil
                    self.me = nil
                    self.isOffline = false
                    self.notifications = []
                    self.unreadNotificationCount = 0
                    self.inAppNotificationBanner = nil
                    self.liveRunStatusByChatId = [:]
                    self.liveGoalStatusByChatId = [:]
                    self.isPushRegisteredOnServer = false
                    if let previousServerURL {
                        self.pushCoordinator.clearMetadata(for: previousServerURL)
                    }
                    SystemPushManager.updateBadgeCount(0)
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
                // Avoid double banner when SSE is already connected and displays our in-app banner
                // for stored follow-up notifications.
                if self.isRealtimeConnected,
                   payload.kind == .scheduledFollowUpCompleted || payload.kind == .scheduledFollowUpFailed
                {
                    return true
                }
                return false
            }
        )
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

            if realtimeTask == nil {
                startRealtimeEvents(for: session.serverURL)
            }

            if returningFromBackground {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    await self.refreshAuthenticatedSession(for: session.serverURL)
                    await self.refreshNotifications()
                    await self.ensurePushRegistered(
                        for: session.serverURL,
                        requestPermissionIfNeeded: false
                    )
                }
            }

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
        self.authSessionGeneration += 1
        self.hasRequestedPushPermissionThisSession = false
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
        await refreshNotifications()
        if currentScenePhase == .active {
            startRealtimeEvents(for: serverURL)
        }
        await ensurePushRegistered(for: serverURL, requestPermissionIfNeeded: true)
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
            reconcileLiveStatuses(against: list)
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

    // MARK: - Notifications

    func refreshNotifications() async {
        let generation = authSessionGeneration
        isLoadingNotifications = true
        notificationsError = nil
        defer { isLoadingNotifications = false }

        do {
            let fetched = try await apiClient.listNotifications()
            guard authSessionGeneration == generation else { return }
            isOffline = false
            applyNotifications(NotificationListOrder.sorted(fetched))
        } catch let error {
            guard authSessionGeneration == generation else { return }
            if error.isOfflineError {
                isOffline = true
                if notifications.isEmpty {
                    notificationsError = NSLocalizedString("offline.banner", comment: "")
                }
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                notificationsError = NSLocalizedString("notifications.error.load", comment: "")
            }
        }
    }

    func refreshUnreadNotifications() async {
        await refreshNotifications()
    }

    func markNotificationRead(_ notification: NotificationDTO) async {
        guard notification.isUnread else { return }
        let generation = authSessionGeneration
        applyNotifications(
            NotificationListOrder.markingRead(ids: [notification.id], in: notifications)
        )
        updateChatUnreadCountLocally(chatId: notification.chatId)
        SystemPushManager.clearDeliveredNotifications(forChatId: notification.chatId)

        do {
            _ = try await apiClient.markNotificationsRead(ids: [notification.id])
            guard authSessionGeneration == generation else { return }
            await reloadFilteredChats()
        } catch {
            // Re-sync from server on failure so local unread state stays truthful.
            if authSessionGeneration == generation {
                await refreshNotifications()
            }
        }
    }

    func markNotificationsRead(forChatId chatId: String) async {
        let generation = authSessionGeneration
        SystemPushManager.clearDeliveredNotifications(forChatId: chatId)

        var unreadIds = notifications
            .filter { $0.chatId == chatId && $0.isUnread }
            .map(\.id)

        // If the chat list reports unread notifications we haven't loaded yet, fetch them first.
        let chatReportsUnread = (cachedChatList.allItems.first(where: { $0.id == chatId })?.unreadNotificationCount ?? 0) > 0
        if unreadIds.isEmpty && chatReportsUnread {
            await refreshNotifications()
            guard authSessionGeneration == generation else { return }
            unreadIds = notifications
                .filter { $0.chatId == chatId && $0.isUnread }
                .map(\.id)
        }

        guard !unreadIds.isEmpty else {
            if chatReportsUnread {
                cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
                    item.updating(unreadNotificationCount: 0)
                }
            }
            return
        }

        let idSet = Set(unreadIds)
        applyNotifications(NotificationListOrder.markingRead(ids: idSet, in: notifications))
        cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
            item.updating(unreadNotificationCount: 0)
        }

        var hadFailure = false
        for batch in NotificationBatcher.chunkIds(unreadIds) {
            do {
                _ = try await apiClient.markNotificationsRead(ids: batch)
            } catch {
                hadFailure = true
            }
        }

        guard authSessionGeneration == generation else { return }
        if hadFailure {
            await refreshNotifications()
        }
        await reloadFilteredChats()
    }

    func markAllNotificationsRead() async {
        guard !isMarkingAllNotificationsRead else { return }
        let unreadIds = notifications.filter(\.isUnread).map(\.id)
        guard !unreadIds.isEmpty else { return }

        let generation = authSessionGeneration
        isMarkingAllNotificationsRead = true
        defer { isMarkingAllNotificationsRead = false }

        applyNotifications(NotificationListOrder.markingRead(ids: Set(unreadIds), in: notifications))
        SystemPushManager.clearAllDeliveredNotifications()

        var hadFailure = false
        for batch in NotificationBatcher.chunkIds(unreadIds) {
            do {
                _ = try await apiClient.markNotificationsRead(ids: batch)
            } catch {
                hadFailure = true
            }
        }

        guard authSessionGeneration == generation else { return }
        if hadFailure {
            await refreshNotifications()
        }
        await reloadFilteredChats()
    }

    func dismissInAppNotificationBanner() {
        bannerDismissTask?.cancel()
        bannerDismissTask = nil
        inAppNotificationBanner = nil
    }

    private func showInAppNotificationBanner(_ notification: NotificationDTO) {
        let bannersEnabled = UserDefaults.standard.object(forKey: "korgi.inAppNotifications") as? Bool ?? true
        guard bannersEnabled else { return }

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
        cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
            item.updating(unreadNotificationCount: remainingForChat)
        }
    }

    // MARK: - Push Relay & APNs Registration

    func refreshPushPermissionState() async {
        pushPermissionState = await SystemPushManager.permissionState()
    }

    func requestPushPermissionAndRegister() async {
        guard let serverURL = activeSession?.serverURL else { return }
        hasRequestedPushPermissionThisSession = true
        pushPermissionState = await SystemPushManager.requestAuthorizationAndRegister()
        if pushPermissionState.canReceivePushes, let tokenHex = latestAPNsDeviceTokenHex {
            await registerDeviceWithPushRelay(serverURL: serverURL, deviceTokenHex: tokenHex)
        }
    }

    func ensurePushRegistered(for serverURL: ServerURL, requestPermissionIfNeeded: Bool) async {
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

        if pushPermissionState.canReceivePushes, let tokenHex = latestAPNsDeviceTokenHex {
            await registerDeviceWithPushRelay(serverURL: serverURL, deviceTokenHex: tokenHex)
        }
    }

    private func handleAPNsDeviceToken(_ tokenHex: String) {
        latestAPNsDeviceTokenHex = tokenHex
        guard case .authenticated(let session) = route else { return }
        pushRegisterTask?.cancel()
        pushRegisterTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.registerDeviceWithPushRelay(
                serverURL: session.serverURL,
                deviceTokenHex: tokenHex
            )
        }
    }

    private func registerDeviceWithPushRelay(serverURL: ServerURL, deviceTokenHex: String) async {
        let generation = authSessionGeneration
        guard activeSession?.serverURL == serverURL else { return }

        let outcome = try? await pushCoordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: activeSession?.pushFeatureEnabled,
            pushConfig: activeSession?.pushConfig,
            deviceTokenHex: deviceTokenHex,
            environment: AppConstants.resolvedAPSEnvironment(),
            locale: DeviceLocaleFormatter.bcp47Identifier()
        )
        guard authSessionGeneration == generation else { return }

        switch outcome {
        case .registered:
            isPushRegisteredOnServer = true
        case .skippedPushDisabled, .none:
            if outcome == .skippedPushDisabled {
                isPushRegisteredOnServer = false
            }
        }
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
                            self.isRealtimeConnected = true
                            self.isOffline = false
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
        await refreshNotifications()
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
            await reloadFilteredChats()
            lastChatUpdatedSignal = ChatUpdatedSignal(chatId: chatId, nonce: UUID())

        case .botUpdated:
            await refreshBots()
            await reloadFilteredChats()

        case .goalUpdated(let chatId, let goalId, let status):
            if let chatId {
                let normalizedStatus = status?.trimmingCharacters(in: .whitespacesAndNewlines)
                let signal = RealtimeGoalUpdatedSignal(
                    chatId: chatId,
                    goalId: goalId,
                    status: normalizedStatus,
                    nonce: UUID()
                )
                if let normalizedStatus, !normalizedStatus.isEmpty {
                    liveGoalStatusByChatId[chatId] = signal
                } else {
                    liveGoalStatusByChatId.removeValue(forKey: chatId)
                }
                cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
                    item.updating(activeGoalStatus: .some(normalizedStatus))
                }
                lastGoalUpdatedSignal = signal
            }
            await reloadFilteredChats()

        case .notificationCreated(let notification):
            if let notification {
                applyNotifications(NotificationListOrder.inserting(notification, into: notifications))
                if notification.isUnread {
                    if activeChatId == notification.chatId {
                        await markNotificationRead(notification)
                    } else {
                        updateChatUnreadCountLocally(chatId: notification.chatId)
                        showInAppNotificationBanner(notification)
                    }
                }
            } else {
                await refreshNotifications()
            }
            await reloadFilteredChats()

        case .runStatus(let runId, let chatId, let status, let stopReason):
            let signal = RealtimeRunStatusSignal(
                runId: runId,
                chatId: chatId,
                status: status,
                stopReason: stopReason,
                nonce: UUID()
            )
            switch status {
            case .running:
                liveRunStatusByChatId[chatId] = signal
                cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
                    item.updating(waitingRunId: .some(nil))
                }
            case .waitingInput:
                liveRunStatusByChatId[chatId] = signal
                cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
                    item.updating(waitingRunId: .some(runId))
                }
            case .completed, .aborted, .failed, .interrupted, .unknown:
                liveRunStatusByChatId.removeValue(forKey: chatId)
                cachedChatList = cachedChatList.updatingItem(id: chatId) { item in
                    item.updating(waitingRunId: .some(nil))
                }
            }
            lastRunStatusSignal = signal
            await reloadFilteredChats()

        case .unknown:
            break
        }
    }

    func effectiveGoalStatus(for chat: ChatListItem) -> String? {
        if let serverStatus = chat.activeGoalStatus, !serverStatus.isEmpty {
            return serverStatus
        }
        return liveGoalStatusByChatId[chat.id]?.status
    }

    func isChatRunning(_ chatId: String) -> Bool {
        liveRunStatusByChatId[chatId]?.status == .running
    }

    func isChatWaitingInput(_ chat: ChatListItem) -> Bool {
        if liveRunStatusByChatId[chat.id]?.status == .waitingInput {
            return true
        }
        return chat.waitingRunId != nil
    }

    private func reconcileLiveStatuses(against list: ChatList) {
        let itemsById = Dictionary(uniqueKeysWithValues: list.allItems.map { ($0.id, $0) })
        for (chatId, goalSignal) in liveGoalStatusByChatId {
            if let item = itemsById[chatId], item.activeGoalStatus == goalSignal.status {
                liveGoalStatusByChatId.removeValue(forKey: chatId)
            }
        }
        for (chatId, runSignal) in liveRunStatusByChatId where runSignal.status == .waitingInput {
            if let item = itemsById[chatId], item.waitingRunId == nil {
                liveRunStatusByChatId.removeValue(forKey: chatId)
            }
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
        liveRunStatusByChatId.removeValue(forKey: id)
        liveGoalStatusByChatId.removeValue(forKey: id)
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
        let serverURL = activeSession?.serverURL
        stopRealtimeEvents()
        pushRegisterTask?.cancel()
        pushRegisterTask = nil
        dismissInAppNotificationBanner()
        await attachmentTransferManager.clearAll()
        await sessionManager.signOut(clearServerURL: false)
        if let serverURL {
            pushCoordinator.clearMetadata(for: serverURL)
        }
        SystemPushManager.clearAllDeliveredNotifications()
        SystemPushManager.updateBadgeCount(0)
        clearInMemoryUserData(clearServer: false)
    }

    func changeServer() async {
        let serverURL = activeSession?.serverURL
        stopRealtimeEvents()
        pushRegisterTask?.cancel()
        pushRegisterTask = nil
        dismissInAppNotificationBanner()
        await attachmentTransferManager.clearAll()
        await sessionManager.changeServer()
        if let serverURL {
            pushCoordinator.clearMetadata(for: serverURL)
        }
        SystemPushManager.clearAllDeliveredNotifications()
        SystemPushManager.updateBadgeCount(0)
        clearInMemoryUserData(clearServer: true)
    }

    private func apply(_ snapshot: SessionBootstrapSnapshot) {
        if let me = snapshot.me {
            self.me = me
        }
        if let chats = snapshot.chats {
            self.cachedChatList = chats
            reconcileLiveStatuses(against: chats)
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
        hasRequestedPushPermissionThisSession = false
        me = nil
        cachedChatList = ChatList()
        cachedBots = []
        models = nil
        notifications = []
        unreadNotificationCount = 0
        notificationsError = nil
        inAppNotificationBanner = nil
        isPushRegisteredOnServer = false
        liveRunStatusByChatId = [:]
        liveGoalStatusByChatId = [:]
        activeChatId = nil
        activeBotFilter = .all
        isOffline = false
        lastBookmarkChangedSignal = nil
        lastChatUpdatedSignal = nil
        lastRunStatusSignal = nil
        lastGoalUpdatedSignal = nil
        lastRealtimeReconnectSignal = nil
        pendingPushRoute = nil
        if clearServer {
            verifiedServer = nil
            activeSession = nil
        } else {
            activeSession = sessionStore.load()
        }
        route = coordinator.currentRoute
    }
}
