import Foundation

/// Orchestrates server onboarding verification, login, post-auth bootstrap, background refresh,
/// sign out, and server switching.
public final class SessionManager: Sendable {
    public let apiClient: KorgiAPIClient
    public let sessionStore: any ServerSessionStorage
    public let credentialStore: CredentialStore
    public let offlineCache: OfflineCacheStore
    public let coordinator: SessionStateCoordinator
    private let clearURLCache: @Sendable () -> Void

    public init(
        apiClient: KorgiAPIClient,
        sessionStore: any ServerSessionStorage,
        credentialStore: CredentialStore,
        offlineCache: OfflineCacheStore,
        coordinator: SessionStateCoordinator,
        clearURLCache: @escaping @Sendable () -> Void = { URLCache.shared.removeAllCachedResponses() }
    ) {
        self.apiClient = apiClient
        self.sessionStore = sessionStore
        self.credentialStore = credentialStore
        self.offlineCache = offlineCache
        self.coordinator = coordinator
        self.clearURLCache = clearURLCache
    }

    // MARK: - Step 1: Verify Server URL

    public func verifyServer(rawURL: String) async throws(ServerConnectionError) -> VerifiedServer {
        let serverURL: ServerURL
        do {
            serverURL = try ServerURL(rawValue: rawURL)
        } catch let error {
            throw .invalidURL(error)
        }

        let info: ServerInfo
        do {
            info = try await apiClient.probeServer(at: serverURL)
        } catch let error {
            throw mapServerConnectionError(error)
        }

        let trimmedName = info.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedVersion = info.version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedVersion.isEmpty else {
            throw .notAKorgiServer
        }

        let appVersion = apiClient.http.environment.appVersion
        guard SemanticVersion.isSupported(current: appVersion, minimum: info.minAppVersion) else {
            throw .appOutdated(minVersion: info.minAppVersion)
        }

        let session = ActiveServerSession(serverURL: serverURL).updatingServerInfo(info)
        try? sessionStore.save(session)
        coordinator.transition(to: .login(serverURL: serverURL, reason: nil))
        return VerifiedServer(serverURL: serverURL, info: info)
    }

    // MARK: - Step 2: Login & Bootstrap

    public func signIn(
        username: String,
        password: String,
        to serverURL: ServerURL,
        serverInfo: ServerInfo? = nil
    ) async throws(LoginError) -> SessionBootstrapSnapshot {
        let trimmedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUsername.isEmpty, !password.isEmpty else {
            throw .emptyCredentials
        }

        let loginResponse: LoginResponse
        do {
            loginResponse = try await apiClient.login(
                LoginRequest(username: trimmedUsername, password: password),
                at: serverURL
            )
        } catch let error {
            throw mapLoginError(error)
        }

        do {
            try credentialStore.saveSessionToken(loginResponse.token, for: serverURL)
        } catch {
            throw .keychainFailure
        }

        let existingSession = sessionStore.load()
        let previousUserId = (existingSession?.serverURL == serverURL) ? existingSession?.userId : nil
        let baseSession: ActiveServerSession
        if let existing = existingSession, existing.serverURL == serverURL {
            baseSession = serverInfo.map { existing.updatingServerInfo($0) } ?? existing
        } else if let serverInfo {
            baseSession = ActiveServerSession(serverURL: serverURL).updatingServerInfo(serverInfo)
        } else {
            baseSession = ActiveServerSession(serverURL: serverURL)
        }

        let authenticatedSession = baseSession.updatingUser(
            loginResponse.user,
            expiresAt: loginResponse.expiresAt
        )
        // Bind/quarantine the offline cache BEFORE saving the authenticated session so an
        // interruption right after sign-in cannot expose unowned or prior-user rows on relaunch.
        await offlineCache.retryGlobalPurgeIfNeeded()
        await offlineCache.bindAccount(
            userId: loginResponse.user.id,
            previousUserId: previousUserId,
            forcePurgeIfUnowned: true,
            for: serverURL
        )
        try? sessionStore.save(authenticatedSession)
        coordinator.transition(to: .authenticated(authenticatedSession))

        return await refreshSession(for: serverURL, fallbackMe: loginResponse.user)
    }

    // MARK: - Launch & Background Refresh

    public func loadCachedBootstrap(for serverURL: ServerURL) async -> CachedBootstrapSnapshot {
        await offlineCache.retryGlobalPurgeIfNeeded()
        let existing = sessionStore.load()
        let sessionUserId = (existing?.serverURL == serverURL) ? existing?.userId : nil
        await offlineCache.bindAccount(
            userId: sessionUserId,
            previousUserId: sessionUserId,
            for: serverURL
        )
        let chats = (try? await offlineCache.loadChatList(for: serverURL)) ?? ChatList()
        let bots = (try? await offlineCache.loadBots(for: serverURL)) ?? []
        return CachedBootstrapSnapshot(chats: chats, bots: bots)
    }

    public func refreshSession(
        for serverURL: ServerURL,
        fallbackMe: Me? = nil,
        shouldCommitBots: (@Sendable () -> Bool)? = nil,
        shouldCommitChats: (@Sendable () -> Bool)? = nil,
        shouldCommitSession: (@Sendable () -> Bool)? = nil
    ) async -> SessionBootstrapSnapshot {
        let initialSession = sessionStore.load()
        let previousUserId = (initialSession?.serverURL == serverURL) ? initialSession?.userId : nil
        func isCurrentSessionValid() -> Bool {
            guard shouldCommitSession?() ?? true else { return false }
            guard let current = sessionStore.load(), current.serverURL == serverURL else {
                return false
            }
            if let previousUserId, current.userId != previousUserId {
                return false
            }
            return true
        }

        if shouldCommitSession?() ?? true {
            await offlineCache.retryGlobalPurgeIfNeeded()
        }

        async let serverInfoResult = capture { try await self.apiClient.getServer(at: serverURL) }
        async let meResult = capture { try await self.apiClient.getMe() }
        async let chatsResult = capture { try await self.apiClient.listChats() }
        async let botsResult = capture { try await self.apiClient.fetchBots() }
        async let modelsResult = capture { try await self.apiClient.listModels() }

        let (serverInfoRes, meRes, chatsRes, botsRes, modelsRes) = await (
            serverInfoResult,
            meResult,
            chatsResult,
            botsResult,
            modelsResult
        )

        var isOffline = false
        var resolvedServerInfo: ServerInfo?
        var resolvedMe = fallbackMe
        var resolvedChats: ChatList?
        var resolvedBots: [BotSummary]?
        var botsConfirmed = false
        var resolvedModels: ModelList?

        switch serverInfoRes {
        case .success(let info):
            resolvedServerInfo = info
            if isCurrentSessionValid(),
               let existing = sessionStore.load(),
               existing.serverURL == serverURL
            {
                try? sessionStore.save(existing.updatingServerInfo(info))
            }
        case .failure(let error):
            if error.isOfflineError { isOffline = true }
        }

        switch meRes {
        case .success(let me):
            resolvedMe = me
            if isCurrentSessionValid(),
               let existing = sessionStore.load(),
               existing.serverURL == serverURL
            {
                try? sessionStore.save(existing.updatingUser(me, expiresAt: existing.sessionExpiresAt))
            }
        case .failure(let error):
            if error.isOfflineError { isOffline = true }
        }

        guard isCurrentSessionValid() else {
            return SessionBootstrapSnapshot(
                serverInfo: resolvedServerInfo,
                me: resolvedMe,
                chats: nil,
                bots: nil,
                botsConfirmed: false,
                models: nil,
                isOffline: isOffline
            )
        }

        if let effectiveUserId = resolvedMe?.id ?? previousUserId {
            await offlineCache.bindAccount(
                userId: effectiveUserId,
                previousUserId: previousUserId,
                for: serverURL
            )
        }

        switch chatsRes {
        case .success(let chats):
            if isCurrentSessionValid() && (shouldCommitChats?() ?? true) {
                resolvedChats = chats
                try? await offlineCache.saveChatList(chats, for: serverURL)
            }
        case .failure(let error):
            if error.isOfflineError { isOffline = true }
        }

        switch botsRes {
        case .success(let bots):
            botsConfirmed = true
            if isCurrentSessionValid() && (shouldCommitBots?() ?? true) {
                resolvedBots = bots
                try? await offlineCache.saveBots(bots, for: serverURL)
            }
        case .failure(let error):
            if error.errorCode == .notFound {
                // Compatibility fallback for older servers without `/api/v1/bots`.
                if isCurrentSessionValid() && (shouldCommitBots?() ?? true) {
                    resolvedBots = []
                    try? await offlineCache.saveBots([], for: serverURL)
                }
            } else if error.isOfflineError {
                isOffline = true
            }
        }

        switch modelsRes {
        case .success(let models):
            resolvedModels = models
        case .failure(let error):
            if error.isOfflineError { isOffline = true }
        }

        return SessionBootstrapSnapshot(
            serverInfo: resolvedServerInfo,
            me: resolvedMe,
            chats: resolvedChats,
            bots: resolvedBots,
            botsConfirmed: botsConfirmed,
            models: resolvedModels,
            isOffline: isOffline
        )
    }

    // MARK: - Sign Out & Change Server

    /// Signs out of the active server:
    /// 1. Unregisters push device token (`DELETE /api/v1/devices`, best-effort).
    /// 2. Ends server session (`POST /api/v1/auth/logout`, best-effort).
    /// 3. Deletes all Keychain secrets scoped to that server.
    /// 4. Wipes local SwiftData/offline cache and `URLCache`.
    /// 5. Either keeps the server URL and returns to Login (`clearServerURL == false`),
    ///    or clears the saved server URL and returns to Step 1 onboarding (`clearServerURL == true`).
    /// Returns `true` when the offline cache clear completed without throwing.
    @discardableResult
    public func signOut(clearServerURL: Bool = false) async -> Bool {
        let activeSession = sessionStore.load()
        let cacheCleared: Bool

        if let activeSession {
            let serverURL = activeSession.serverURL
            let hasToken = (try? credentialStore.sessionToken(for: serverURL)) != nil

            if hasToken {
                if let pushToken = try? credentialStore.pushRelayToken(for: serverURL), !pushToken.isEmpty {
                    _ = try? await apiClient.unregisterDevice(token: pushToken)
                }
                _ = try? await apiClient.logout()
            }

            try? credentialStore.clearAllCredentials(for: serverURL)
            await offlineCache.unbindAccount(for: serverURL)
            do {
                try await offlineCache.clearAll(for: serverURL)
                cacheCleared = true
            } catch {
                cacheCleared = false
            }
            clearURLCache()

            if clearServerURL {
                sessionStore.clear()
                coordinator.transition(to: .onboarding)
            } else {
                try? sessionStore.save(activeSession.clearingUserSession())
                coordinator.transition(to: .login(serverURL: serverURL, reason: .signedOut))
            }
        } else {
            do {
                try await offlineCache.clearEverything()
                cacheCleared = true
            } catch {
                cacheCleared = false
            }
            clearURLCache()
            sessionStore.clear()
            coordinator.transition(to: .onboarding)
        }

        return cacheCleared
    }

    /// Runs full Sign out and clears the saved server URL, returning to Step 1 onboarding.
    /// Returns `true` when the offline cache clear completed without throwing.
    @discardableResult
    public func changeServer() async -> Bool {
        await signOut(clearServerURL: true)
    }

    // MARK: - Error Mapping

    private func mapServerConnectionError(_ error: KorgiAPIError) -> ServerConnectionError {
        switch error {
        case .appOutdated(let minVersion, _):
            return .appOutdated(minVersion: minVersion)
        case .transport:
            if error.isATSBlockedHTTP { return .httpsRequired }
            return error.isTLSError ? .tlsFailure : .unreachable
        case .decoding, .unexpectedStatusCode:
            return .notAKorgiServer
        case .serverError(let statusCode, let body):
            if body.code == .notFound || statusCode == 404 || statusCode == 405 {
                return .notAKorgiServer
            }
            return .serverError(body.code)
        case .unauthorized:
            return .notAKorgiServer
        case .rateLimited(_, let body):
            return .serverError(body.code)
        case .invalidURL, .noActiveServer:
            return .invalidURL(.invalidFormat)
        case .encoding:
            return .notAKorgiServer
        }
    }

    private func mapLoginError(_ error: KorgiAPIError) -> LoginError {
        switch error {
        case .unauthorized:
            return .invalidCredentials
        case .rateLimited(let retryAfterSeconds, _):
            return .rateLimited(retryAfterSeconds: retryAfterSeconds)
        case .appOutdated(let minVersion, _):
            return .appOutdated(minVersion: minVersion)
        case .transport:
            return (error.isTLSError || error.isATSBlockedHTTP) ? .tlsFailure : .unreachable
        case .serverError(_, let body):
            return .serverError(body.code)
        default:
            return .serverError(.internalError)
        }
    }

    private func capture<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async -> Result<T, KorgiAPIError> {
        do {
            return .success(try await operation())
        } catch let error as KorgiAPIError {
            return .failure(error)
        } catch {
            return .failure(.transport(.unknown, description: error.localizedDescription))
        }
    }
}
