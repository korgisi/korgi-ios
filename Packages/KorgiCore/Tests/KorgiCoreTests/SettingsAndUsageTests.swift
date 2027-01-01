import Foundation
import KorgiCore
import Testing
import os

@Suite("Settings, Persona, Memory, Usage & Preferences Tests")
struct SettingsAndUsageTests {
    private func makeClient(
        serverURL: ServerURL,
        preferences: (any AppPreferencesStorage)? = nil,
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) throws -> KorgiAPIClient {
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-settings-test", for: serverURL)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let env = ClientEnvironment(
            appVersion: "0.1.0",
            acceptLanguageProvider: { preferences?.effectiveLanguage.rawValue ?? "en" },
            timezoneProvider: { "UTC" }
        )
        let http = KorgiHTTPClient(
            session: MockURLProtocol.makeSession(handler: handler),
            sessionStore: sessionStore,
            credentialStore: credentials,
            environment: env
        )
        return KorgiAPIClient(http: http)
    }

    @Test("UpdateUserSettingsRequest omits unchanged keys, sends null for resets, and encodes values")
    func updateSettingsPatchEncoding() throws {
        let partial = UpdateUserSettingsRequest(
            goalMaxCostUsd: .set(12.5),
            goalMaxSteps: .unchanged,
            goalMaxDurationSeconds: .resetToDefault,
            runMaxSteps: .set(40),
            runMaxCostUsd: .unchanged,
            retrievalModel: .set("google/gemini-3.5-flash-lite")
        )
        let data = try KorgiCoding.makeEncoder().encode(partial)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["goalMaxCostUsd"] as? Double == 12.5)
        #expect(json["goalMaxSteps"] == nil)
        #expect(json["goalMaxDurationSeconds"] is NSNull)
        #expect(json["runMaxSteps"] as? Int == 40)
        #expect(json["runMaxCostUsd"] == nil)
        #expect(json["retrievalModel"] as? String == "google/gemini-3.5-flash-lite")

        let resetRetrieval = UpdateUserSettingsRequest(retrievalModel: .resetToDefault)
        let resetRetrievalData = try KorgiCoding.makeEncoder().encode(resetRetrieval)
        let resetRetrievalJSON = try #require(JSONSerialization.jsonObject(with: resetRetrievalData) as? [String: Any])
        #expect(resetRetrievalJSON["retrievalModel"] is NSNull)
        #expect(resetRetrievalJSON["goalMaxCostUsd"] == nil)

        let resetData = try KorgiCoding.makeEncoder().encode(UpdateUserSettingsRequest.resetAllToDefaults)
        let resetJSON = try #require(JSONSerialization.jsonObject(with: resetData) as? [String: Any])
        #expect(resetJSON["goalMaxCostUsd"] is NSNull)
        #expect(resetJSON["goalMaxSteps"] is NSNull)
        #expect(resetJSON["goalMaxDurationSeconds"] is NSNull)
        #expect(resetJSON["runMaxSteps"] is NSNull)
        #expect(resetJSON["runMaxCostUsd"] is NSNull)
        #expect(resetJSON["retrievalModel"] == nil)
    }

    @Test("GET and PATCH /api/v1/settings decode caps and per-turn run limits")
    func getAndPatchUserSettings() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let captured = OSAllocatedUnfairLock<[(String, String, Data?)]>(initialState: [])

        let client = try makeClient(serverURL: serverURL) { request in
            let body = Self.readBody(from: request)
            captured.withLock {
                $0.append((request.httpMethod ?? "", request.url?.path ?? "", body))
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            if request.httpMethod == "PATCH" {
                let json = """
                {
                  "goalMaxCostUsd": 10.0,
                  "goalMaxSteps": 300,
                  "goalMaxDurationSeconds": 7200,
                  "runMaxSteps": 40,
                  "runMaxCostUsd": 2.0,
                  "retrievalModel": "google/gemini-3.8-flash",
                  "defaultRetrievalModel": "google/gemini-3.5-flash-lite"
                }
                """
                return (response, Data(json.utf8))
            }
            let json = """
            {
              "goalMaxCostUsd": 5.0,
              "goalMaxSteps": 200,
              "goalMaxDurationSeconds": 3600,
              "runMaxSteps": 40,
              "runMaxCostUsd": 2.0,
              "retrievalModel": "google/gemini-3.5-flash-lite",
              "defaultRetrievalModel": "google/gemini-3.5-flash-lite"
            }
            """
            return (response, Data(json.utf8))
        }

        let initial = try await client.getSettings()
        #expect(initial.goalMaxCostUsd == 5.0)
        #expect(initial.goalMaxSteps == 200)
        #expect(initial.goalMaxDurationSeconds == 3600)
        #expect(initial.runMaxSteps == 40)
        #expect(initial.runMaxCostUsd == 2.0)
        #expect(initial.retrievalModel == "google/gemini-3.5-flash-lite")
        #expect(initial.defaultRetrievalModel == "google/gemini-3.5-flash-lite")

        let updated = try await client.updateSettings(
            UpdateUserSettingsRequest(
                goalMaxCostUsd: .set(10.0),
                goalMaxSteps: .set(300),
                goalMaxDurationSeconds: .set(7200),
                retrievalModel: .set("google/gemini-3.8-flash")
            )
        )
        #expect(updated.goalMaxCostUsd == 10.0)
        #expect(updated.goalMaxSteps == 300)
        #expect(updated.goalMaxDurationSeconds == 7200)
        #expect(updated.retrievalModel == "google/gemini-3.8-flash")
        #expect(updated.defaultRetrievalModel == "google/gemini-3.5-flash-lite")

        let calls = captured.withLock { $0 }
        #expect(calls.count == 2)
        #expect(calls[0].0 == "GET")
        #expect(calls[0].1 == "/api/v1/settings")
        #expect(calls[1].0 == "PATCH")
        #expect(calls[1].1 == "/api/v1/settings")
    }

    @Test("PUT /api/v1/me/password handles success and validation error on currentPassword")
    func changePasswordEndpoints() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let failNext = OSAllocatedUnfairLock<Bool>(initialState: false)

        let client = try makeClient(serverURL: serverURL) { request in
            let shouldFail = failNext.withLock { $0 }
            if shouldFail {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 400,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                let errorJSON = """
                {
                  "error": {
                    "code": "validation_error",
                    "message": "Invalid password",
                    "details": [{ "path": "body.currentPassword", "message": "Incorrect password" }]
                  }
                }
                """
                return (response, Data(errorJSON.utf8))
            }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(#"{"ok":true,"signedOutSessions":2}"#.utf8))
        }

        let res = try await client.changePassword(
            ChangePasswordRequest(
                currentPassword: "old-password",
                newPassword: "new-password-123",
                signOutOtherSessions: true
            )
        )
        #expect(res.ok == true)
        #expect(res.signedOutSessions == 2)

        failNext.withLock { $0 = true }
        do {
            _ = try await client.changePassword(
                ChangePasswordRequest(currentPassword: "wrong", newPassword: "new-password-123")
            )
            Issue.record("Expected validation error")
        } catch let error {
            #expect(error.errorCode == .validationError)
            if case .serverError(_, let body) = error {
                #expect(body.details?[0]?["path"]?.stringValue == "body.currentPassword")
            } else {
                Issue.record("Expected .serverError")
            }
        }
    }

    @Test("Persona and Memory CRUD endpoints hit expected routes and handle 409 conflict")
    func personaAndMemoryEndpoints() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let calls = OSAllocatedUnfairLock<[(String, String)]>(initialState: [])

        let client = try makeClient(serverURL: serverURL) { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            calls.withLock { $0.append((method, path)) }

            let ok = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!

            switch (method, path) {
            case ("PUT", "/api/v1/persona"):
                return (ok, Data(#"{"content":"Be concise","updatedAt":"2026-12-04T10:00:00Z"}"#.utf8))
            case ("POST", "/api/v1/memory"):
                let body = Self.readBody(from: request).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                if body.contains("OVER_LIMIT") {
                    let conflict = HTTPURLResponse(
                        url: request.url!,
                        statusCode: 409,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"]
                    )!
                    return (conflict, Data(#"{"error":{"code":"conflict","message":"Memory limit reached"}}"#.utf8))
                }
                let created = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 201,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (created, Data(#"{"id":"mem-1","content":"Prefers Swift","sourceChatId":null,"createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:00:00Z"}"#.utf8))
            case ("PATCH", "/api/v1/memory/mem-1"):
                return (ok, Data(#"{"id":"mem-1","content":"Prefers Swift 6","sourceChatId":null,"createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:05:00Z"}"#.utf8))
            case ("DELETE", "/api/v1/memory/mem-1"), ("DELETE", "/api/v1/memory"):
                return (ok, Data(#"{"ok":true}"#.utf8))
            default:
                let notFound = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (notFound, Data(#"{"error":{"code":"not_found","message":"Not found"}}"#.utf8))
            }
        }

        let persona = try await client.updatePersona(content: "Be concise")
        #expect(persona.content == "Be concise")
        #expect(persona.updatedAt != nil)

        let created = try await client.createMemory(content: "Prefers Swift")
        #expect(created.id == "mem-1")

        let updated = try await client.updateMemory(id: "mem-1", content: "Prefers Swift 6")
        #expect(updated.content == "Prefers Swift 6")

        let deleted = try await client.deleteMemory(id: "mem-1")
        #expect(deleted.ok == true)

        let cleared = try await client.clearMemories()
        #expect(cleared.ok == true)

        do {
            _ = try await client.createMemory(content: "OVER_LIMIT")
            Issue.record("Expected 409 conflict")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }

        let recorded = calls.withLock { $0 }
        #expect(recorded.map(\.0) == ["PUT", "POST", "PATCH", "DELETE", "DELETE", "POST"])
    }

    @Test("UsageBreakdown aggregates accurately by UTC day, bot, and model")
    func usageBreakdownAggregation() {
        let entries = [
            UsageEntry(
                date: "2026-12-03",
                model: "anthropic/claude-sonnet-4",
                botId: "bot-1",
                botName: "Researcher",
                runs: 2,
                requests: 5,
                inputTokens: 1000,
                outputTokens: 500,
                totalTokens: 1500,
                costUsd: 0.015
            ),
            UsageEntry(
                date: "2026-12-04",
                model: "anthropic/claude-sonnet-4",
                botId: nil,
                botName: nil,
                runs: 3,
                requests: 6,
                inputTokens: 2000,
                outputTokens: 800,
                totalTokens: 2800,
                costUsd: 0.028
            ),
            UsageEntry(
                date: "2026-12-04",
                model: "openai/gpt-4o",
                botId: "bot-1",
                botName: "Researcher",
                runs: 1,
                requests: 2,
                inputTokens: 600,
                outputTokens: 400,
                totalTokens: 1000,
                costUsd: 0.005
            ),
        ]

        let breakdown = UsageBreakdown(entries: entries)

        // By Day: newest UTC day first
        #expect(breakdown.byDay.map(\.date) == ["2026-12-04", "2026-12-03"])
        #expect(breakdown.byDay[0].totals.totalTokens == 3800)
        #expect(abs(breakdown.byDay[0].totals.costUsd - 0.033) < 0.00001)
        #expect(breakdown.byDay[0].entries.count == 2)
        #expect(breakdown.byDay[1].totals.runs == 2)

        // By Bot: Regular chats ($0.028) vs Researcher ($0.020)
        #expect(breakdown.byBot.count == 2)
        #expect(breakdown.byBot[0].isRegularChats == true)
        #expect(breakdown.byBot[0].totals.totalTokens == 2800)
        #expect(breakdown.byBot[1].botId == "bot-1")
        #expect(breakdown.byBot[1].botName == "Researcher")
        #expect(breakdown.byBot[1].totals.totalTokens == 2500)
        #expect(abs(breakdown.byBot[1].totals.costUsd - 0.020) < 0.00001)
        #expect(breakdown.byBot[1].models == ["anthropic/claude-sonnet-4", "openai/gpt-4o"])

        // By Model: Claude Sonnet 4 ($0.043) vs GPT-4o ($0.005)
        #expect(breakdown.byModel.count == 2)
        #expect(breakdown.byModel[0].model == "anthropic/claude-sonnet-4")
        #expect(breakdown.byModel[0].totals.totalTokens == 4300)
        #expect(abs(breakdown.byModel[0].totals.costUsd - 0.043) < 0.00001)
        #expect(breakdown.byModel[1].model == "openai/gpt-4o")
        #expect(breakdown.byModel[1].totals.totalTokens == 1000)
    }

    @Test("UsageCostFormatter formats USD via NumberFormatter with sub-cent precision")
    func usageCostFormatting() {
        let usLocale = Locale(identifier: "en_US")
        #expect(UsageCostFormatter.formatUSD(0.0, locale: usLocale) == "$0.00")
        #expect(UsageCostFormatter.formatUSD(0.0042, locale: usLocale) == "$0.0042")
        #expect(UsageCostFormatter.formatUSD(5.0, locale: usLocale) == "$5.00")
        #expect(UsageCostFormatter.formatUSD(1234.56, locale: usLocale) == "$1,234.56")
        #expect(UsageCostFormatter.formatTokens(125_400, locale: usLocale) == "125,400")
    }

    @Test("UsageDateRangePreset computes inclusive UTC date bounds")
    func usageDateRangeUTC() throws {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(secondsFromGMT: 0)
        components.year = 2026
        components.month = 12
        components.day = 4
        components.hour = 1
        components.minute = 30
        let ref = try #require(components.date)

        let seven = UsageDateRangePreset.sevenDays.utcDateBounds(referenceDate: ref)
        #expect(seven.from == "2026-11-28")
        #expect(seven.to == "2026-12-04")

        let thirty = UsageDateRangePreset.thirtyDays.utcDateBounds(referenceDate: ref)
        #expect(thirty.from == "2026-11-05")
        #expect(thirty.to == "2026-12-04")
    }

    @Test("Preferences store persists appearance, language (with Accept-Language), and per-server default model")
    func appPreferencesPersistenceAndAcceptLanguage() async throws {
        let suiteName = "si.korgi.tests.prefs.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let store = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )
        let serverA = try ServerURL(rawValue: "https://a.korgi.example")
        let serverB = try ServerURL(rawValue: "https://b.korgi.example")

        #expect(store.appearance == .system)
        #expect(store.effectiveLanguage == .english)
        #expect(store.preferredDefaultModelId(for: serverA) == nil)

        store.setAppearance(.dark)
        store.setLanguage(.russian)
        store.setPreferredDefaultModelId("anthropic/claude-sonnet-4", for: serverA)
        store.setPreferredDefaultModelId("openai/gpt-4o", for: serverB)

        // Re-instantiate from same UserDefaults to verify persistence
        let reloaded = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )
        #expect(reloaded.appearance == .dark)
        #expect(reloaded.languageOverride == .russian)
        #expect(reloaded.effectiveLanguage == .russian)
        #expect(reloaded.preferredDefaultModelId(for: serverA) == "anthropic/claude-sonnet-4")
        #expect(reloaded.preferredDefaultModelId(for: serverB) == "openai/gpt-4o")

        // Verify Accept-Language header dynamically picks up persisted language
        let capturedHeader = OSAllocatedUnfairLock<String?>(initialState: nil)
        let client = try makeClient(serverURL: serverA, preferences: reloaded) { request in
            capturedHeader.withLock { $0 = request.value(forHTTPHeaderField: "Accept-Language") }
            let ok = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (ok, Data(#"{"id":"u1","username":"admin"}"#.utf8))
        }
        _ = try await client.getMe()
        #expect(capturedHeader.withLock { $0 } == "ru")

        reloaded.setLanguage(.english)
        _ = try await client.getMe()
        #expect(capturedHeader.withLock { $0 } == "en")

        reloaded.clearServerPreferences(for: serverA)
        #expect(reloaded.preferredDefaultModelId(for: serverA) == nil)
        #expect(reloaded.preferredDefaultModelId(for: serverB) == "openai/gpt-4o")
    }

    @Test("ActiveServerSession stores mcpFeatureEnabled from ServerInfo and ModelProviderInfo parses providers")
    func serverFeatureAndProviderParsing() throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let infoOff = ServerInfo(
            name: "Home",
            version: "0.2.0",
            minAppVersion: nil,
            features: ServerFeatures(push: true, mcp: false)
        )
        let session = ActiveServerSession(serverURL: serverURL).updatingServerInfo(infoOff)
        #expect(session.mcpFeatureEnabled == false)
        #expect(session.pushFeatureEnabled == true)

        let anthropic = ModelProviderInfo(modelId: "anthropic/claude-sonnet-4")
        #expect(anthropic.displayName == "Anthropic")
        #expect(anthropic.monogram == "A")
        #expect(anthropic.isOpenRouterNative == false)

        let openRouter = ModelProviderInfo(modelId: "openrouter/auto")
        #expect(openRouter.displayName == "OpenRouter")
        #expect(openRouter.isOpenRouterNative == true)

        let custom = ModelProviderInfo(modelId: "meta-llama/llama-4-maverick")
        #expect(custom.displayName == "Meta")
        #expect(ModelProviderInfo.shortModelName(for: "meta-llama/llama-4-maverick") == "llama-4-maverick")

        let deepseekAliased = ModelProviderInfo(modelId: "~deepseek/deepseek-flash-latest")
        #expect(deepseekAliased.slug == "deepseek")
        #expect(deepseekAliased.displayName == "DeepSeek")
        #expect(deepseekAliased.monogram == "D")
        #expect(ModelProviderInfo.shortModelName(for: "~deepseek/deepseek-flash-latest") == "deepseek-flash-latest")
    }

    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
        return data
    }
}
