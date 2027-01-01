import Foundation
import KorgiCore
import Testing
import os

@Suite("Bots CRUD, Validation & Per-Bot Memory Tests")
struct BotsTests {
    private func makeClient(
        serverURL: ServerURL,
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) throws -> KorgiAPIClient {
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-bots-test", for: serverURL)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let http = KorgiHTTPClient(
            session: MockURLProtocol.makeSession(handler: handler),
            sessionStore: sessionStore,
            credentialStore: credentials
        )
        return KorgiAPIClient(http: http)
    }

    @Test("BotDraft validates required name, length bounds, and case-insensitive uniqueness")
    func botDraftValidation() {
        let existing = [
            BotSummary(id: "bot-1", name: "Coder", description: "Writes Swift", avatar: "💻"),
            BotSummary(id: "bot-2", name: "Researcher", description: "Deep dives", avatar: "🔬"),
        ]

        // Empty / whitespace name
        let empty = BotDraft(name: "   ")
        #expect(empty.validate(existingBots: existing) == [.emptyName])

        // Case-insensitive duplicate on create
        let duplicate = BotDraft(name: "  cOdEr  ")
        #expect(duplicate.validate(existingBots: existing) == [.duplicateName(existingName: "Coder")])

        // Same name allowed when editing that same bot
        let editingSelf = BotDraft(name: "coder")
        #expect(editingSelf.validate(existingBots: existing, editingBotId: "bot-1").isEmpty)

        // Colliding with another bot when editing is rejected
        let editingCollision = BotDraft(name: "RESEARCHER")
        #expect(
            editingCollision.validate(existingBots: existing, editingBotId: "bot-1")
                == [.duplicateName(existingName: "Researcher")]
        )

        // Length bounds
        let overLimits = BotDraft(
            name: String(repeating: "a", count: BotLimits.maxNameChars + 1),
            description: String(repeating: "d", count: BotLimits.maxDescriptionChars + 1),
            avatar: String(repeating: "x", count: BotLimits.maxAvatarChars + 1),
            persona: String(repeating: "p", count: BotLimits.maxPersonaChars + 1)
        )
        let errors = overLimits.validate(existingBots: existing)
        #expect(errors.contains(.nameTooLong(max: BotLimits.maxNameChars)))
        #expect(errors.contains(.descriptionTooLong(max: BotLimits.maxDescriptionChars)))
        #expect(errors.contains(.avatarTooLong(max: BotLimits.maxAvatarChars)))
        #expect(errors.contains(.personaTooLong(max: BotLimits.maxPersonaChars)))
    }

    @Test("UpdateBotRequest encodes only changed fields and sends explicit null when clearing optional fields")
    func updateBotPatchEncoding() throws {
        let original = BotSummary(
            id: "bot-1",
            name: "Coder",
            description: "Writes Swift code",
            avatar: "💻",
            persona: "Be concise.",
            defaultModelId: "anthropic/claude-sonnet-4"
        )

        // Unchanged draft produces empty patch
        let unchangedDraft = BotDraft(bot: original)
        let emptyPatch = unchangedDraft.toUpdateRequest(from: original)
        #expect(emptyPatch.isEmpty)
        let emptyData = try KorgiCoding.makeEncoder().encode(emptyPatch)
        let emptyJSON = try #require(JSONSerialization.jsonObject(with: emptyData) as? [String: Any])
        #expect(emptyJSON.isEmpty)

        // Clearing defaultModelId & description while updating name sends explicit null for cleared fields
        // and omits untouched avatar & persona.
        var editedDraft = BotDraft(bot: original)
        editedDraft.name = "Swift Coder"
        editedDraft.description = "   "
        editedDraft.defaultModelId = nil
        let patch = editedDraft.toUpdateRequest(from: original)
        #expect(!patch.isEmpty)

        let data = try KorgiCoding.makeEncoder().encode(patch)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["name"] as? String == "Swift Coder")
        #expect(json["description"] is NSNull)
        #expect(json["defaultModelId"] is NSNull)
        #expect(json["avatar"] == nil)
        #expect(json["persona"] == nil)
    }

    @Test("BotAvatarRecipe round-trips all combinations under 64 chars and handles unknown tokens defensively")
    func botAvatarRecipeCodecAndResilience() {
        for coat in BotAvatarRecipe.CoatPalette.allCases {
            for headwear in BotAvatarRecipe.Headwear.allCases {
                for eyewear in BotAvatarRecipe.Eyewear.allCases {
                    for expression in BotAvatarRecipe.Expression.allCases {
                        let recipe = BotAvatarRecipe(
                            species: .corgi,
                            coat: coat,
                            headwear: headwear,
                            eyewear: eyewear,
                            expression: expression
                        )
                        let encoded = recipe.serialized
                        #expect(encoded.count <= BotLimits.maxAvatarChars)
                        #expect(BotAvatarRecipe.parse(encoded) == recipe)
                        #expect(BotAvatarValue(rawValue: encoded) == .recipe(recipe))
                    }
                }
            }
        }

        // Unknown future slots fall back gracefully per slot instead of failing.
        let futureToken = "kc:2:fox:galactic:jetpack:laser:overjoyed:extra"
        let parsedFuture = BotAvatarRecipe.parse(futureToken)
        #expect(parsedFuture == BotAvatarRecipe.default)

        // Partial known + unknown slots preserve valid slots and fall back unknown ones.
        let partial = BotAvatarRecipe.parse("  KC:1:corgi:midnight:future_hat:monocle:starry  ")
        #expect(
            partial == BotAvatarRecipe(
                species: .corgi,
                coat: .midnight,
                headwear: .none,
                eyewear: .monocle,
                expression: .starry
            )
        )

        // Non-recipe values resolve deterministically to a valid pixel corgi without crashing.
        #expect(BotAvatarRecipe.parse("🤖") == nil)
        #expect(BotAvatarRecipe.resolve(from: nil) == .default)
        #expect(BotAvatarRecipe.resolve(from: "   ") == .default)
        let seededA = BotAvatarRecipe.resolve(from: "🤖")
        let seededB = BotAvatarRecipe.resolve(from: "🤖")
        #expect(seededA == seededB)
        #expect(BotAvatarValue(rawValue: "🤖") == .defaultCorgi(seededA))

        // New BotDraft starts with a valid pixel corgi recipe within avatar char limit.
        let freshDraft = BotDraft(name: "Scout")
        #expect(freshDraft.avatar == BotAvatarRecipe.default.serialized)
        #expect(freshDraft.avatar.count <= BotLimits.maxAvatarChars)
        #expect(freshDraft.validate(existingBots: []).isEmpty)

        // Editing name/avatar without touching description preserves server description as .unchanged.
        let existingBot = BotSummary(
            id: "bot-9",
            name: "Scout",
            description: "Keeps existing summary",
            avatar: BotAvatarRecipe.default.serialized,
            persona: "Be helpful."
        )
        var edited = BotDraft(bot: existingBot)
        edited.name = "Scout Prime"
        edited.avatar = BotAvatarRecipe(coat: .matcha, headwear: .wizard, eyewear: .patch, expression: .blep).serialized
        let update = edited.toUpdateRequest(from: existingBot)
        #expect(update.name == .set("Scout Prime"))
        #expect(update.description == .unchanged)
        #expect(update.persona == .unchanged)
        #expect(update.defaultModelId == .unchanged)
    }

    @Test("Bot CRUD endpoints hit /api/v1/bots routes and surface 409 conflict on duplicate names and active runs")
    func botCrudEndpoints() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let calls = OSAllocatedUnfairLock<[(String, String, Data?)]>(initialState: [])

        let client = try makeClient(serverURL: serverURL) { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            let body = Self.readBody(from: request)
            calls.withLock { $0.append((method, path, body)) }

            let ok = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!

            switch (method, path) {
            case ("POST", "/api/v1/bots"):
                let bodyText = body.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                if bodyText.contains("Duplicate") {
                    let conflict = HTTPURLResponse(
                        url: request.url!,
                        statusCode: 409,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"]
                    )!
                    return (
                        conflict,
                        Data(#"{"error":{"code":"conflict","message":"A bot with that name already exists"}}"#.utf8)
                    )
                }
                let created = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 201,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (
                    created,
                    Data(
                        #"{"id":"bot-1","chatId":"chat-bot-1","name":"Coder","description":"Swift expert","avatar":"💻","persona":"Write clean Swift.","defaultModelId":"anthropic/claude-sonnet-4","unreadNotificationCount":0,"waitingRunId":null,"activeGoalStatus":null,"lastActivityAt":"2026-12-04T10:00:00Z","createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:00:00Z"}"#
                            .utf8
                    )
                )

            case ("GET", "/api/v1/bots/bot-1"):
                return (
                    ok,
                    Data(
                        #"{"id":"bot-1","chatId":"chat-bot-1","name":"Coder","description":"Swift expert","avatar":"💻","persona":"Write clean Swift.","defaultModelId":"anthropic/claude-sonnet-4","unreadNotificationCount":1,"waitingRunId":"run-1","activeGoalStatus":"active","lastActivityAt":"2026-12-04T10:01:00Z","createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:00:00Z"}"#
                            .utf8
                    )
                )

            case ("PATCH", "/api/v1/bots/bot-1"):
                return (
                    ok,
                    Data(
                        #"{"id":"bot-1","chatId":"chat-bot-1","name":"Coder","description":"Swift expert","avatar":"💻","persona":"Write clean Swift.","defaultModelId":null,"unreadNotificationCount":0,"waitingRunId":null,"activeGoalStatus":null,"lastActivityAt":"2026-12-04T10:05:00Z","createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:05:00Z"}"#
                            .utf8
                    )
                )

            case ("POST", "/api/v1/bots/bot-1/reset"):
                return (
                    ok,
                    Data(
                        #"{"id":"bot-1","chatId":"chat-bot-1","name":"Coder","description":"Swift expert","avatar":"💻","persona":"Write clean Swift.","defaultModelId":null,"unreadNotificationCount":0,"waitingRunId":null,"activeGoalStatus":null,"lastActivityAt":"2026-12-04T10:06:00Z","createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:05:00Z"}"#
                            .utf8
                    )
                )

            case ("POST", "/api/v1/bots/bot-busy/reset"):
                let conflict = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 409,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (
                    conflict,
                    Data(#"{"error":{"code":"conflict","message":"Bot has an active run"}}"#.utf8)
                )

            case ("DELETE", "/api/v1/bots/bot-1"):
                return (ok, Data(#"{"ok":true}"#.utf8))

            case ("DELETE", "/api/v1/bots/bot-busy"):
                let conflict = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 409,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (
                    conflict,
                    Data(#"{"error":{"code":"conflict","message":"Bot has an active run"}}"#.utf8)
                )

            default:
                let notFound = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (notFound, Data(#"{"error":{"code":"not_found","message":"Not found"}}"#.utf8))
            }
        }

        let created = try await client.createBot(
            CreateBotRequest(
                name: "Coder",
                description: "Swift expert",
                avatar: "💻",
                persona: "Write clean Swift.",
                defaultModelId: "anthropic/claude-sonnet-4"
            )
        )
        #expect(created.id == "bot-1")
        #expect(created.chatId == "chat-bot-1")
        #expect(created.defaultModelId == "anthropic/claude-sonnet-4")

        let fetched = try await client.getBot(id: "bot-1")
        #expect(fetched.name == "Coder")
        #expect(fetched.chatId == "chat-bot-1")
        #expect(fetched.unreadNotificationCount == 1)
        #expect(fetched.waitingRunId == "run-1")
        #expect(fetched.activeGoalStatusEnum == .active)

        let updated = try await client.updateBot(
            id: "bot-1",
            UpdateBotRequest(defaultModelId: .resetToDefault)
        )
        #expect(updated.defaultModelId == nil)

        // Verify PATCH body sent explicit null for defaultModelId
        let patchBody = try #require(calls.withLock { $0.first(where: { $0.0 == "PATCH" })?.2 })
        let patchJSON = try #require(JSONSerialization.jsonObject(with: patchBody) as? [String: Any])
        #expect(patchJSON["defaultModelId"] is NSNull)
        #expect(patchJSON.count == 1)

        let reset = try await client.resetBotConversation(id: "bot-1")
        #expect(reset.chatId == "chat-bot-1")
        #expect(reset.unreadNotificationCount == 0)

        let deleted = try await client.deleteBot(id: "bot-1")
        #expect(deleted.ok == true)

        do {
            _ = try await client.createBot(CreateBotRequest(name: "Duplicate"))
            Issue.record("Expected 409 conflict on duplicate bot name")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }

        do {
            _ = try await client.resetBotConversation(id: "bot-busy")
            Issue.record("Expected 409 conflict on resetting bot with active run")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }

        do {
            _ = try await client.deleteBot(id: "bot-busy")
            Issue.record("Expected 409 conflict on deleting bot with active run")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }
    }

    @Test("fetchBots surfaces 404 while listBots degrades 404 to empty array")
    func fetchBotsVsListBotsOn404() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let client = try makeClient(serverURL: serverURL) { request in
            let notFound = HTTPURLResponse(
                url: request.url!,
                statusCode: 404,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (notFound, Data(#"{"error":{"code":"not_found","message":"Not found"}}"#.utf8))
        }

        let compatibleList = try await client.listBots()
        #expect(compatibleList.isEmpty)

        do {
            _ = try await client.fetchBots()
            Issue.record("Expected fetchBots() to throw 404 not_found")
        } catch let error {
            #expect(error.errorCode == .notFound)
        }
    }

    @Test("Per-bot memory endpoints scope strictly to /api/v1/bots/{id}/memory and surface 409 limit conflict")
    func perBotMemoryEndpoints() async throws {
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
            case ("GET", "/api/v1/bots/bot-a/memory"):
                return (
                    ok,
                    Data(
                        #"[{"id":"bm-1","content":"Prefers Swift Testing","sourceChatId":"chat-a1","createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:00:00Z"}]"#
                            .utf8
                    )
                )
            case ("GET", "/api/v1/bots/bot-b/memory"):
                return (ok, Data("[]".utf8))
            case ("POST", "/api/v1/bots/bot-a/memory"):
                let body = Self.readBody(from: request).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                if body.contains("OVER_LIMIT") {
                    let conflict = HTTPURLResponse(
                        url: request.url!,
                        statusCode: 409,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"]
                    )!
                    return (
                        conflict,
                        Data(#"{"error":{"code":"conflict","message":"Memory limit reached"}}"#.utf8)
                    )
                }
                let created = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 201,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (
                    created,
                    Data(
                        #"{"id":"bm-2","content":"Uses XcodeGen","sourceChatId":null,"createdAt":"2026-12-04T10:02:00Z","updatedAt":"2026-12-04T10:02:00Z"}"#
                            .utf8
                    )
                )
            case ("PATCH", "/api/v1/bots/bot-a/memory/bm-2"):
                return (
                    ok,
                    Data(
                        #"{"id":"bm-2","content":"Uses XcodeGen 2","sourceChatId":null,"createdAt":"2026-12-04T10:02:00Z","updatedAt":"2026-12-04T10:04:00Z"}"#
                            .utf8
                    )
                )
            case ("DELETE", "/api/v1/bots/bot-a/memory/bm-2"), ("DELETE", "/api/v1/bots/bot-a/memory"):
                return (ok, Data(#"{"ok":true}"#.utf8))
            default:
                let notFound = HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!
                return (notFound, Data(#"{"error":{"code":"not_found","message":"Not found"}}"#.utf8))
            }
        }

        let botAMemories = try await client.listBotMemories(botId: "bot-a")
        let botBMemories = try await client.listBotMemories(botId: "bot-b")
        #expect(botAMemories.count == 1)
        #expect(botAMemories[0].content == "Prefers Swift Testing")
        #expect(botBMemories.isEmpty)

        let created = try await client.createBotMemory(botId: "bot-a", content: "Uses XcodeGen")
        #expect(created.id == "bm-2")

        let updated = try await client.updateBotMemory(botId: "bot-a", memoryId: "bm-2", content: "Uses XcodeGen 2")
        #expect(updated.content == "Uses XcodeGen 2")

        let deleted = try await client.deleteBotMemory(botId: "bot-a", memoryId: "bm-2")
        #expect(deleted.ok == true)

        let cleared = try await client.clearBotMemories(botId: "bot-a")
        #expect(cleared.ok == true)

        do {
            _ = try await client.createBotMemory(botId: "bot-a", content: "OVER_LIMIT")
            Issue.record("Expected 409 conflict when bot memory limit reached")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }

        let recorded = calls.withLock { $0 }
        #expect(
            recorded.map(\.1) == [
                "/api/v1/bots/bot-a/memory",
                "/api/v1/bots/bot-b/memory",
                "/api/v1/bots/bot-a/memory",
                "/api/v1/bots/bot-a/memory/bm-2",
                "/api/v1/bots/bot-a/memory/bm-2",
                "/api/v1/bots/bot-a/memory",
                "/api/v1/bots/bot-a/memory",
            ]
        )
    }

    @Test("BotDraft does not re-grant revoked MCP approvals on unrelated edits")
    func botDraftDoesNotRegrantRevokedMcpApprovals() {
        let initialBot = BotSummary(
            id: "bot-1",
            name: "Ops Bot",
            approvedMcpServerIds: ["srv-1", "srv-2"]
        )
        var draft = BotDraft(bot: initialBot)
        draft.name = "Ops Bot Renamed"

        // Simulate server state where approvals were revoked elsewhere before saving.
        let refreshedBot = BotSummary(
            id: "bot-1",
            name: "Ops Bot",
            approvedMcpServerIds: []
        )
        let unrelatedPatch = draft.toUpdateRequest(from: refreshedBot)
        #expect(unrelatedPatch.name == .set("Ops Bot Renamed"))
        #expect(unrelatedPatch.approvedMcpServerIds == .unchanged)

        // Explicitly resetting approvals in the editor still sends `.set([])`.
        draft.approvedMcpServerIds = []
        let resetPatch = draft.toUpdateRequest(from: initialBot)
        #expect(resetPatch.approvedMcpServerIds == .set([]))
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
