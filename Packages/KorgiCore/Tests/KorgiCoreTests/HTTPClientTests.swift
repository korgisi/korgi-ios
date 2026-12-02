import Foundation
import KorgiCore
import Testing
import os

@Suite("HTTP Client, Error Envelope & Global Status Tests", .serialized)
struct HTTPClientTests {
    @Test("Attaches Authorization, Accept, Accept-Language, X-Timezone, and X-App-Version headers")
    func attachesStandardHeadersAndBearerToken() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-secret-123", for: serverURL)

        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let env = ClientEnvironment(
            appVersion: "1.4.2",
            acceptLanguageProvider: { ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "ru_RU")) },
            timezoneProvider: { "Europe/Ljubljana" }
        )

        let capturedRequest = OSAllocatedUnfairLock<URLRequest?>(initialState: nil)
        MockURLProtocol.setHandler { request in
            capturedRequest.withLock { $0 = request }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(#"{"id":"u1","username":"admin"}"#.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: sessionStore,
                credentialStore: credentials,
                environment: env
            )
        )

        let me = try await client.getMe()
        #expect(me.username == "admin")

        let request = try #require(capturedRequest.withLock { $0 })
        #expect(request.url?.absoluteString == "https://korgi.example.com/api/v1/me")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok-secret-123")
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "ru")
        #expect(request.value(forHTTPHeaderField: "X-Timezone") == "Europe/Ljubljana")
        #expect(request.value(forHTTPHeaderField: "X-App-Version") == "1.4.2")
    }

    @Test("Accept-Language maps locale strictly to en or ru")
    func acceptLanguageNormalization() {
        #expect(ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "ru_RU")) == "ru")
        #expect(ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "ru")) == "ru")
        #expect(ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "en_US")) == "en")
        #expect(ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "sl_SI")) == "en")
        #expect(ClientEnvironment.normalizedAcceptLanguage(for: Locale(identifier: "de_DE")) == "en")
    }

    @Test("Public endpoints omit Authorization header")
    func publicEndpointsOmitAuthorization() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-secret-123", for: serverURL)

        let capturedRequest = OSAllocatedUnfairLock<URLRequest?>(initialState: nil)
        MockURLProtocol.setHandler { request in
            capturedRequest.withLock { $0 = request }
            let body = #"{"name":"My Korgi","version":"0.1.0","minAppVersion":null,"features":{"push":false,"mcp":true}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL)),
                credentialStore: credentials
            )
        )

        let info = try await client.getServer()
        #expect(info.name == "My Korgi")
        let request = try #require(capturedRequest.withLock { $0 })
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test("Parses server error envelope and exposes error.code independent of message")
    func parsesErrorEnvelope() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())

        MockURLProtocol.setHandler { request in
            let body = """
            {
              "error": {
                "code": "conflict",
                "message": "Completely arbitrary localized wording",
                "details": { "activeRunId": "run-42" }
              }
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: sessionStore,
                credentialStore: credentials
            )
        )

        do {
            _ = try await client.deleteChat(id: "chat-1")
            Issue.record("Expected conflict error")
        } catch let error {
            #expect(error.errorCode == .conflict)
            #expect(error.errorBody?.details?["activeRunId"]?.stringValue == "run-42")
        }
    }

    @Test("401 clears Keychain token for active server and returns to Login for same server")
    func handles401SessionReset() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let activeServer = try ServerURL(rawValue: "https://home.korgi.example")
        let otherServer = try ServerURL(rawValue: "https://work.korgi.example")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("expired-token", for: activeServer)
        try credentials.saveSessionToken("other-server-token", for: otherServer)

        let sessionStore = InMemoryServerSessionStore(
            initial: ActiveServerSession(
                serverURL: activeServer,
                serverName: "Home Korgi",
                userId: "u1",
                username: "admin"
            )
        )
        let coordinator = SessionStateCoordinator(
            initialRoute: .authenticated(sessionStore.load()!)
        )

        MockURLProtocol.setHandler { request in
            let body = #"{"error":{"code":"unauthorized","message":"Session expired"}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: sessionStore,
                credentialStore: credentials,
                statusHandler: coordinator
            )
        )

        do {
            _ = try await client.listChats()
            Issue.record("Expected unauthorized error")
        } catch let error {
            #expect(error.errorCode == .unauthorized)
        }

        #expect(try credentials.sessionToken(for: activeServer) == nil)
        #expect(try credentials.sessionToken(for: otherServer) == "other-server-token")

        let updatedSession = try #require(sessionStore.load())
        #expect(updatedSession.serverURL == activeServer)
        #expect(updatedSession.serverName == "Home Korgi")
        #expect(updatedSession.userId == nil)
        #expect(updatedSession.username == nil)

        #expect(coordinator.currentRoute == .login(serverURL: activeServer, reason: .sessionExpired))
    }

    @Test("401 on login does not trigger global session-expired reset")
    func login401DoesNotTriggerSessionExpired() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let serverURL = try ServerURL(rawValue: "https://home.korgi.example")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let coordinator = SessionStateCoordinator(initialRoute: .login(serverURL: serverURL, reason: nil))

        MockURLProtocol.setHandler { request in
            let body = #"{"error":{"code":"unauthorized","message":"Invalid credentials"}}"#
            let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: sessionStore,
                credentialStore: credentials,
                statusHandler: coordinator
            )
        )

        do {
            _ = try await client.login(LoginRequest(username: "admin", password: "wrong"))
            Issue.record("Expected unauthorized error")
        } catch let error {
            #expect(error.errorCode == .unauthorized)
        }

        #expect(coordinator.currentRoute == .login(serverURL: serverURL, reason: nil))
    }

    @Test("426 app_outdated presents blocking Update Korgi route and preserves token")
    func handles426AppOutdated() async throws {
        defer { MockURLProtocol.setHandler(nil) }

        let serverURL = try ServerURL(rawValue: "https://home.korgi.example")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("valid-token", for: serverURL)

        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let coordinator = SessionStateCoordinator(
            initialRoute: .authenticated(sessionStore.load()!)
        )

        MockURLProtocol.setHandler { request in
            let body = """
            {
              "error": {
                "code": "app_outdated",
                "message": "Please update",
                "details": { "minVersion": "2.0.0" }
              }
            }
            """
            let response = HTTPURLResponse(url: request.url!, statusCode: 426, httpVersion: nil, headerFields: nil)!
            return (response, Data(body.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: MockURLProtocol.makeSession(),
                sessionStore: sessionStore,
                credentialStore: credentials,
                statusHandler: coordinator
            )
        )

        do {
            _ = try await client.listChats()
            Issue.record("Expected appOutdated error")
        } catch let error {
            guard case .appOutdated(let minVersion, let body) = error else {
                Issue.record("Expected .appOutdated, got \(error)")
                return
            }
            #expect(minVersion == "2.0.0")
            #expect(body.code == .appOutdated)
        }

        #expect(coordinator.currentRoute == .updateRequired(minVersion: "2.0.0"))
        #expect(try credentials.sessionToken(for: serverURL) == "valid-token")

        // Subsequent 401 should not replace the blocking update screen
        await coordinator.handleUnauthorized(
            serverURL: serverURL,
            error: ErrorBody(code: .unauthorized, message: "Unauthorized")
        )
        #expect(coordinator.currentRoute == .updateRequired(minVersion: "2.0.0"))
    }
}
