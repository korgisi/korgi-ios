import Foundation
import KorgiCore
import Testing
import os

@Suite("Server Onboarding, Login & Session Lifecycle Tests")
struct SessionManagerTests {
    private func makeHarness(
        appVersion: String = "0.1.0",
        initialSession: ActiveServerSession? = nil,
        offlineCache: OfflineCacheStore? = nil,
        urlCacheCleared: OSAllocatedUnfairLock<Int>? = nil,
        handler: @escaping MockURLProtocol.Handler
    ) -> (
        manager: SessionManager,
        urlSession: URLSession,
        sessionStore: InMemoryServerSessionStore,
        credentials: CredentialStore,
        cache: OfflineCacheStore,
        coordinator: SessionStateCoordinator
    ) {
        let urlSession = MockURLProtocol.makeSession(handler: handler)
        let sessionStore = InMemoryServerSessionStore(initial: initialSession)
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let cache = offlineCache ?? OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let coordinator = SessionStateCoordinator()
        let http = KorgiHTTPClient(
            session: urlSession,
            sessionStore: sessionStore,
            credentialStore: credentials,
            environment: ClientEnvironment(appVersion: appVersion),
            statusHandler: coordinator
        )
        let apiClient = KorgiAPIClient(http: http)
        let manager = SessionManager(
            apiClient: apiClient,
            sessionStore: sessionStore,
            credentialStore: credentials,
            offlineCache: cache,
            coordinator: coordinator,
            clearURLCache: {
                urlCacheCleared?.withLock { $0 += 1 }
            }
        )
        return (manager, urlSession, sessionStore, credentials, cache, coordinator)
    }

    @Test("SemanticVersion comparison handles 2- and 3-part versions and v-prefix")
    func semanticVersionComparison() {
        #expect(SemanticVersion.isSupported(current: "1.2.0", minimum: "1.2.0"))
        #expect(SemanticVersion.isSupported(current: "1.3.0", minimum: "1.2.9"))
        #expect(!SemanticVersion.isSupported(current: "0.1.0", minimum: "0.2.0"))
        #expect(!SemanticVersion.isSupported(current: "1.2", minimum: "v1.2.1"))
        #expect(SemanticVersion.isSupported(current: "0.1.0", minimum: nil))
    }

    @Test("Verify server normalizes URL, validates ServerInfo, and transitions to Login")
    func verifyServerSuccess() async throws {
        let (manager, _, sessionStore, _, _, coordinator) = makeHarness(appVersion: "1.0.0") { request in
            #expect(request.url?.absoluteString == "https://korgi.example.com/api/v1/server")
            let body = """
            {
              "name": "Home Korgi",
              "version": "0.4.2",
              "minAppVersion": "0.9.0",
              "features": { "push": true, "mcp": true },
              "push": { "relayUrl": "https://push.korgi.si", "serverId": "srv-hash" }
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let verified = try await manager.verifyServer(rawURL: "  korgi.example.com/// ")
        #expect(verified.serverURL.absoluteString == "https://korgi.example.com")
        #expect(verified.info.name == "Home Korgi")
        #expect(verified.info.version == "0.4.2")
        #expect(sessionStore.load()?.serverName == "Home Korgi")
        #expect(sessionStore.load()?.serverVersion == "0.4.2")
        #expect(coordinator.currentRoute == .login(serverURL: verified.serverURL, reason: nil))
    }

    @Test("Verify server maps invalid URL, unreachable, TLS failure, non-Korgi 404/HTML, and 426 cleanly")
    func verifyServerErrorStates() async throws {
        let (manager, urlSession, _, _, _, coordinator) = makeHarness(appVersion: "0.1.0") { _ in
            throw URLError(.cannotFindHost)
        }

        // Invalid URL
        await #expect(throws: ServerConnectionError.invalidURL(.empty)) {
            _ = try await manager.verifyServer(rawURL: "   ")
        }

        // DNS / unreachable
        await #expect(throws: ServerConnectionError.unreachable) {
            _ = try await manager.verifyServer(rawURL: "missing.local")
        }

        // TLS certificate failure
        MockURLProtocol.setHandler({ _ in throw URLError(.serverCertificateUntrusted) }, for: urlSession)
        await #expect(throws: ServerConnectionError.tlsFailure) {
            _ = try await manager.verifyServer(rawURL: "selfsigned.example.com")
        }

        // ATS blocked plain HTTP on non-local host
        MockURLProtocol.setHandler({ _ in throw URLError(.appTransportSecurityRequiresSecureConnection) }, for: urlSession)
        await #expect(throws: ServerConnectionError.httpsRequired) {
            _ = try await manager.verifyServer(rawURL: "http://public.example.com")
        }

        // Non-Korgi 404 / HTML
        MockURLProtocol.setHandler({ request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
            return (response, Data("<html>Not Found</html>".utf8))
        }, for: urlSession)
        await #expect(throws: ServerConnectionError.notAKorgiServer) {
            _ = try await manager.verifyServer(rawURL: "example.com")
        }

        // Non-Korgi JSON with invalid shape
        MockURLProtocol.setHandler({ request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"hello":"world"}"#.utf8))
        }, for: urlSession)
        await #expect(throws: ServerConnectionError.notAKorgiServer) {
            _ = try await manager.verifyServer(rawURL: "example.com")
        }

        // 426 app_outdated (inline on Step 1 without trapping global route)
        MockURLProtocol.setHandler({ request in
            let body = #"{"error":{"code":"app_outdated","message":"Old app","details":{"minVersion":"2.0.0"}}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 426, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }, for: urlSession)
        await #expect(throws: ServerConnectionError.appOutdated(minVersion: "2.0.0")) {
            _ = try await manager.verifyServer(rawURL: "korgi.example.com")
        }
        #expect(coordinator.currentRoute == .onboarding)

        // 200 OK with minAppVersion higher than current app version
        MockURLProtocol.setHandler({ request in
            let body = #"{"name":"Future Korgi","version":"2.0.0","minAppVersion":"1.5.0","features":{"push":false,"mcp":false}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }, for: urlSession)
        await #expect(throws: ServerConnectionError.appOutdated(minVersion: "1.5.0")) {
            _ = try await manager.verifyServer(rawURL: "korgi.example.com")
        }
    }

    @Test("Sign in stores token in Keychain, persists across restart, and bootstraps me/chats/bots/models")
    func signInAndBootstrapAndRestartPersistence() async throws {
        let serverURL = try ServerURL(rawValue: "http://192.168.1.50:8000")
        let requestedPaths = OSAllocatedUnfairLock<[String]>(initialState: [])

        let (manager, _, sessionStore, credentials, cache, coordinator) = makeHarness(
            initialSession: ActiveServerSession(serverURL: serverURL, serverName: "LAN Korgi", serverVersion: "0.2.0")
        ) { request in
            let path = request.url?.path ?? ""
            requestedPaths.withLock { $0.append(path) }

            let response = { (status: Int, json: String) -> (HTTPURLResponse, Data) in
                (
                    HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!,
                    Data(json.utf8)
                )
            }

            switch path {
            case "/api/v1/auth/login":
                return response(200, """
                {
                  "token": "session-token-60d",
                  "expiresAt": "2027-02-01T00:00:00Z",
                  "user": { "id": "u-1", "username": "admin" }
                }
                """)
            case "/api/v1/me":
                #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer session-token-60d")
                return response(200, #"{"id":"u-1","username":"admin"}"#)
            case "/api/v1/chats":
                return response(200, """
                {
                  "pinned": [],
                  "today": [
                    {
                      "id": "chat-1",
                      "title": "Welcome",
                      "modelId": "anthropic/claude-sonnet-4",
                      "isIncognito": false,
                      "pinnedAt": null,
                      "createdAt": "2026-12-03T09:00:00Z",
                      "updatedAt": "2026-12-03T09:05:00Z",
                      "unreadNotificationCount": 0,
                      "waitingRunId": null
                    }
                  ],
                  "thisWeek": [],
                  "thisMonth": [],
                  "older": []
                }
                """)
            case "/api/v1/bots":
                return response(404, #"{"error":{"code":"not_found","message":"Not found"}}"#)
            case "/api/v1/models":
                return response(200, """
                {
                  "defaultModel": "anthropic/claude-sonnet-4",
                  "models": []
                }
                """)
            default:
                return response(404, #"{"error":{"code":"not_found","message":"Not found"}}"#)
            }
        }

        let snapshot = try await manager.signIn(username: " admin ", password: "secret", to: serverURL)
        #expect(snapshot.me?.username == "admin")
        #expect(snapshot.chats?.today.map(\.id) == ["chat-1"])
        #expect(snapshot.bots == [])
        #expect(snapshot.models?.defaultModel == "anthropic/claude-sonnet-4")
        #expect(!snapshot.isOffline)

        #expect(try credentials.sessionToken(for: serverURL) == "session-token-60d")
        #expect(try await cache.loadChatList(for: serverURL).today.map(\.id) == ["chat-1"])

        let seen = Set(requestedPaths.withLock { $0 })
        #expect(seen.contains("/api/v1/auth/login"))
        #expect(seen.contains("/api/v1/me"))
        #expect(seen.contains("/api/v1/chats"))
        #expect(seen.contains("/api/v1/bots"))
        #expect(seen.contains("/api/v1/models"))

        // Simulated cold app restart resolves straight into .authenticated and opens cached UI immediately
        let restartedCoordinator = SessionStateCoordinator()
        let launchRoute = restartedCoordinator.bootstrap(sessionStore: sessionStore, credentialStore: credentials)
        guard case .authenticated(let persistedSession) = launchRoute else {
            Issue.record("Expected .authenticated on restart, got \(launchRoute)")
            return
        }
        #expect(persistedSession.serverURL == serverURL)
        #expect(persistedSession.username == "admin")
        #expect(coordinator.currentRoute == .authenticated(persistedSession))

        let cachedLaunch = await manager.loadCachedBootstrap(for: serverURL)
        #expect(cachedLaunch.chats.today.map(\.id) == ["chat-1"])
    }

    @Test("Sign in surfaces 401 invalid credentials and 429 cooldown seconds cleanly")
    func signIn401And429Handling() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let (manager, urlSession, _, _, _, _) = makeHarness(
            initialSession: ActiveServerSession(serverURL: serverURL)
        ) { request in
            let body = #"{"error":{"code":"unauthorized","message":"Invalid username or password"}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        await #expect(throws: LoginError.emptyCredentials) {
            _ = try await manager.signIn(username: "   ", password: "", to: serverURL)
        }

        await #expect(throws: LoginError.invalidCredentials) {
            _ = try await manager.signIn(username: "admin", password: "bad", to: serverURL)
        }

        MockURLProtocol.setHandler({ request in
            let body = #"{"error":{"code":"rate_limited","message":"Too many attempts","details":{"retryAfterSeconds":45}}}"#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["Retry-After": "45"]
            )!
            return (response, Data(body.utf8))
        }, for: urlSession)
        await #expect(throws: LoginError.rateLimited(retryAfterSeconds: 45)) {
            _ = try await manager.signIn(username: "admin", password: "bad", to: serverURL)
        }

        MockURLProtocol.setHandler({ request in
            let body = #"{"error":{"code":"rate_limited","message":"Too many attempts"}}"#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["Retry-After": "30"]
            )!
            return (response, Data(body.utf8))
        }, for: urlSession)
        await #expect(throws: LoginError.rateLimited(retryAfterSeconds: 30)) {
            _ = try await manager.signIn(username: "admin", password: "bad", to: serverURL)
        }
    }

    @Test("Sign out unregisters device, calls logout, wipes Keychain/cache/URLCache, and keeps server URL")
    func signOutWipesSecretsAndCacheButKeepsServer() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let urlCacheClears = OSAllocatedUnfairLock<Int>(initialState: 0)
        let calls = OSAllocatedUnfairLock<[String]>(initialState: [])

        let (manager, _, sessionStore, credentials, cache, coordinator) = makeHarness(
            initialSession: ActiveServerSession(
                serverURL: serverURL,
                serverName: "Home Korgi",
                userId: "u-1",
                username: "admin"
            ),
            urlCacheCleared: urlCacheClears
        ) { request in
            calls.withLock { $0.append("\(request.httpMethod ?? "") \(request.url?.path ?? "")") }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"ok":true}"#.utf8))
        }

        try credentials.saveSessionToken("live-token", for: serverURL)
        _ = try credentials.loadOrGeneratePushEncryptionKey(for: serverURL)
        try credentials.savePushRelayToken("relay-token-0123456789abcdef0123456789abcdef", for: serverURL)

        let now = Date()
        try await cache.saveChatList(
            ChatList(today: [
                ChatListItem(
                    id: "c-1",
                    title: "Private chat",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0
                )
            ]),
            for: serverURL
        )
        try await cache.saveBots([BotSummary(id: "b-1", name: "Helper")], for: serverURL)

        await manager.signOut()

        #expect(calls.withLock { $0 } == ["DELETE /api/v1/devices", "POST /api/v1/auth/logout"])
        #expect(try credentials.sessionToken(for: serverURL) == nil)
        #expect(try credentials.pushEncryptionKey(for: serverURL) == nil)
        #expect(try credentials.pushRelayToken(for: serverURL) == nil)
        #expect(try await cache.loadChatList(for: serverURL).today.isEmpty)
        #expect(try await cache.loadBots(for: serverURL).isEmpty)
        #expect(urlCacheClears.withLock { $0 } == 1)
        #expect(sessionStore.load()?.serverURL == serverURL)
        #expect(sessionStore.load()?.userId == nil)
        #expect(coordinator.currentRoute == .login(serverURL: serverURL, reason: .signedOut))
    }

    @Test("Change server runs Sign out and clears saved server URL, returning to onboarding")
    func changeServerWipesEverythingAndReturnsToOnboarding() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let urlCacheClears = OSAllocatedUnfairLock<Int>(initialState: 0)

        let (manager, _, sessionStore, credentials, cache, coordinator) = makeHarness(
            initialSession: ActiveServerSession(serverURL: serverURL, serverName: "Home Korgi", userId: "u-1", username: "admin"),
            urlCacheCleared: urlCacheClears
        ) { _ in
            throw URLError(.notConnectedToInternet)
        }

        try credentials.saveSessionToken("live-token", for: serverURL)
        try await cache.saveBots([BotSummary(id: "b-1", name: "Helper")], for: serverURL)

        await manager.changeServer()

        #expect(try credentials.sessionToken(for: serverURL) == nil)
        #expect(try await cache.loadBots(for: serverURL).isEmpty)
        #expect(sessionStore.load() == nil)
        #expect(urlCacheClears.withLock { $0 } == 1)
        #expect(coordinator.currentRoute == .onboarding)
    }

    @Test("signIn binds cache before saving session, loadCachedBootstrap retries global purge, and stale refresh does not rebind cache")
    func signInOrderingGlobalPurgeRetryAndStaleRefreshGuard() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let inner = InMemoryOfflineCacheBackend()
        let toggle = ToggleGlobalPurgeBackend(wrapping: inner)
        let suiteName = "si.korgi.tests.session_cache.\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let cache = OfflineCacheStore(
            backend: toggle,
            metadataStore: UserDefaultsOfflineCacheMetadataStore(suiteName: suiteName)
        )

        // Seed legacy unowned row and trigger failed global clearEverything
        let now = Date(timeIntervalSince1970: 1_796_372_000)
        try await inner.replaceChatSummaries(
            [
                StoredChatSummaryRecord(
                    serverURL: serverURL.absoluteString,
                    chatId: "legacy-c1",
                    botId: nil,
                    bucket: .today,
                    sortOrder: 0,
                    title: "Legacy",
                    modelId: nil,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0,
                    waitingRunId: nil,
                    activeGoalStatus: nil
                ),
            ],
            for: serverURL.absoluteString
        )
        await toggle.setFailClearEverything(true)
        try? await cache.clearEverything()
        await toggle.setFailClearEverything(false)

        // 1. Relaunched bootstrap retries global purge once storage recovers
        let relaunchedCache = OfflineCacheStore(
            backend: toggle,
            metadataStore: UserDefaultsOfflineCacheMetadataStore(suiteName: suiteName)
        )
        let (manager, urlSession, sessionStore, _, _, _) = makeHarness(
            initialSession: ActiveServerSession(serverURL: serverURL, userId: "u-2", username: "bob"),
            offlineCache: relaunchedCache
        ) { request in
            let path = request.url?.path ?? ""
            if path == "/api/v1/server" {
                let body = #"{"name":"Home Korgi","version":"0.2.0","minAppVersion":"0.1.0","features":{"push":false,"mcp":false}}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/me" {
                let body = #"{"id":"u-old","username":"olduser"}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/chats" {
                let body = #"{"pinned":[],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/bots" {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("[]".utf8))
            }
            if path == "/api/v1/models" {
                let body = #"{"defaultModel":"openai/gpt-5","models":[]}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data("{}".utf8))
        }

        let boot = await manager.loadCachedBootstrap(for: serverURL)
        #expect(boot.chats.allItems.isEmpty)
        #expect(!(await relaunchedCache.isQuarantined(for: serverURL)))

        // 2. Stale refresh (shouldCommitSession returns false) must NOT rebind owner to u-old or overwrite u-2 in sessionStore
        try await relaunchedCache.saveBots([BotSummary(id: "b-u2", name: "BobBot")], for: serverURL)
        _ = await manager.refreshSession(
            for: serverURL,
            fallbackMe: Me(id: "u-old", username: "olduser"),
            shouldCommitSession: { false }
        )
        #expect(sessionStore.load()?.userId == "u-2")
        #expect(try await relaunchedCache.loadBots(for: serverURL).map(\.id) == ["b-u2"])

        // 3. Re-signing in as u-new binds/purges before sessionStore is committed (via unowned row removal check)
        MockURLProtocol.setHandler({ request in
            let path = request.url?.path ?? ""
            if path == "/api/v1/auth/login" {
                let body = #"{"token":"tok-new","expiresAt":"2026-12-31T00:00:00Z","user":{"id":"u-new","username":"carol"}}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/me" {
                let body = #"{"id":"u-new","username":"carol"}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/server" {
                let body = #"{"name":"Home Korgi","version":"0.2.0","minAppVersion":"0.1.0","features":{"push":false,"mcp":false}}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/chats" {
                let body = #"{"pinned":[],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }
            if path == "/api/v1/bots" {
                return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data("[]".utf8))
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"defaultModel":"openai/gpt-5","models":[]}"#.utf8))
        }, for: urlSession)
        _ = try await manager.signIn(username: "carol", password: "secret", to: serverURL)
        #expect(sessionStore.load()?.userId == "u-new")
        #expect(try await relaunchedCache.loadBots(for: serverURL).isEmpty)
    }
}

private enum SessionCachePurgeError: Error {
    case simulatedFailure
}

private actor ToggleGlobalPurgeBackend: OfflineCacheBackend {
    private let inner: InMemoryOfflineCacheBackend
    private var failClearEverything = false

    init(wrapping inner: InMemoryOfflineCacheBackend) {
        self.inner = inner
    }

    func setFailClearEverything(_ value: Bool) {
        failClearEverything = value
    }

    func replaceChatSummaries(_ records: [StoredChatSummaryRecord], for serverURL: String) async throws {
        try await inner.replaceChatSummaries(records, for: serverURL)
    }

    func fetchChatSummaries(for serverURL: String) async throws -> [StoredChatSummaryRecord] {
        try await inner.fetchChatSummaries(for: serverURL)
    }

    func upsertChatDetail(_ record: StoredChatDetailRecord, maxCachedChats: Int) async throws {
        try await inner.upsertChatDetail(record, maxCachedChats: maxCachedChats)
    }

    func fetchChatDetail(chatId: String, for serverURL: String) async throws -> StoredChatDetailRecord? {
        try await inner.fetchChatDetail(chatId: chatId, for: serverURL)
    }

    func fetchChatDetailIDs(for serverURL: String) async throws -> [String] {
        try await inner.fetchChatDetailIDs(for: serverURL)
    }

    func deleteChat(chatId: String, for serverURL: String) async throws {
        try await inner.deleteChat(chatId: chatId, for: serverURL)
    }

    func replaceBots(_ records: [StoredBotRecord], for serverURL: String) async throws {
        try await inner.replaceBots(records, for: serverURL)
    }

    func fetchBots(for serverURL: String) async throws -> [StoredBotRecord] {
        try await inner.fetchBots(for: serverURL)
    }

    func clearAll(for serverURL: String) async throws {
        try await inner.clearAll(for: serverURL)
    }

    func clearEverything() async throws {
        if failClearEverything {
            throw SessionCachePurgeError.simulatedFailure
        }
        try await inner.clearEverything()
    }
}
