import Foundation
import KorgiCore
import Testing

@Suite("OpenAPI Fixture & Defensive Decoding Tests")
struct OpenAPIFixtureTests {
    private let openAPISchemas: [String: [String: Any]]

    init() throws {
        let url = try #require(
            Bundle.module.url(forResource: "openapi", withExtension: "json", subdirectory: "Fixtures")
        )
        let data = try Data(contentsOf: url)
        let root = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let components = try #require(root["components"] as? [String: Any])
        self.openAPISchemas = try #require(components["schemas"] as? [String: [String: Any]])
    }

    private func requiredFields(for schemaName: String) throws -> Set<String> {
        let schema = try #require(openAPISchemas[schemaName])
        return Set(schema["required"] as? [String] ?? [])
    }

    private func enumValues(schema schemaName: String, property: String? = nil) throws -> [String] {
        let schema = try #require(openAPISchemas[schemaName])
        if let property {
            let props = try #require(schema["properties"] as? [String: Any])
            let prop = try #require(props[property] as? [String: Any])
            return try #require(prop["enum"] as? [String])
        }
        return try #require(schema["enum"] as? [String])
    }

    private func assertEncodedObjectContainsRequiredKeys<T: Encodable>(
        _ value: T,
        schemaName: String
    ) throws {
        let data = try KorgiCoding.makeEncoder().encode(value)
        let jsonObject = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let required = try requiredFields(for: schemaName)
        let encodedKeys = Set(jsonObject.keys)
        let schema = try #require(openAPISchemas[schemaName])
        let props = try #require(schema["properties"] as? [String: [String: Any]])

        for key in required {
            let propSchema = props[key] ?? [:]
            let isNullable = (propSchema["anyOf"] as? [[String: Any]])?.contains { ($0["type"] as? String) == "null" } ?? false
            if !isNullable {
                #expect(encodedKeys.contains(key), "Encoded \(schemaName) missing required key '\(key)'")
            }
        }
    }

    @Test("All OpenAPI enums match Swift enums and fall back on unknown values")
    func allOpenAPIEnumsMatchAndFallback() throws {
        let decoder = KorgiCoding.makeDecoder()

        for raw in try enumValues(schema: "ApiErrorCode") {
            let decoded = try decoder.decode(ApiErrorCode.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("ApiErrorCode missing '\(raw)'") }
        }
        #expect(try decoder.decode(ApiErrorCode.self, from: Data("\"future_error_code\"".utf8)) == .unknown("future_error_code"))

        for raw in try enumValues(schema: "ChatMessage", property: "role") {
            let decoded = try decoder.decode(MessageRole.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("MessageRole missing '\(raw)'") }
        }
        #expect(try decoder.decode(MessageRole.self, from: Data("\"tool\"".utf8)) == .unknown("tool"))

        for raw in try enumValues(schema: "QueuedMessage", property: "mode") {
            let decoded = try decoder.decode(QueueMode.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("QueueMode missing '\(raw)'") }
        }
        #expect(try decoder.decode(QueueMode.self, from: Data("\"priority\"".utf8)) == .unknown("priority"))

        for raw in try enumValues(schema: "TodoItem", property: "status") {
            let decoded = try decoder.decode(TodoStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("TodoStatus missing '\(raw)'") }
        }
        #expect(try decoder.decode(TodoStatus.self, from: Data("\"blocked\"".utf8)) == .unknown("blocked"))

        for raw in try enumValues(schema: "TodoItem", property: "priority") {
            let decoded = try decoder.decode(TodoPriority.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("TodoPriority missing '\(raw)'") }
        }
        #expect(try decoder.decode(TodoPriority.self, from: Data("\"urgent\"".utf8)) == .unknown("urgent"))

        for raw in try enumValues(schema: "PendingRunRequest", property: "kind") {
            let decoded = try decoder.decode(RunRequestKind.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("RunRequestKind missing '\(raw)'") }
        }
        #expect(try decoder.decode(RunRequestKind.self, from: Data("\"approval\"".utf8)) == .unknown("approval"))

        for raw in try enumValues(schema: "PendingRunRequest", property: "status") {
            let decoded = try decoder.decode(RunRequestStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("RunRequestStatus missing '\(raw)'") }
        }
        #expect(try decoder.decode(RunRequestStatus.self, from: Data("\"expired\"".utf8)) == .unknown("expired"))

        for raw in try enumValues(schema: "RunDetail", property: "status") {
            let decoded = try decoder.decode(RunStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("RunStatus missing '\(raw)'") }
        }
        #expect(try decoder.decode(RunStatus.self, from: Data("\"paused\"".utf8)) == .unknown("paused"))

        for raw in try enumValues(schema: "RunDetail", property: "trigger") {
            let decoded = try decoder.decode(RunTrigger.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("RunTrigger missing '\(raw)'") }
        }
        #expect(try decoder.decode(RunTrigger.self, from: Data("\"goal\"".utf8)) == .goal)
        #expect(try decoder.decode(RunTrigger.self, from: Data("\"bot_consult\"".utf8)) == .botConsult)
        #expect(try decoder.decode(RunTrigger.self, from: Data("\"future_trigger\"".utf8)) == .unknown("future_trigger"))

        for raw in try enumValues(schema: "Device", property: "environment") {
            let decoded = try decoder.decode(DeviceEnvironment.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("DeviceEnvironment missing '\(raw)'") }
        }
        #expect(try decoder.decode(DeviceEnvironment.self, from: Data("\"enterprise\"".utf8)) == .unknown("enterprise"))

        for raw in try enumValues(schema: "Notification", property: "kind") {
            let decoded = try decoder.decode(NotificationKind.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("NotificationKind missing '\(raw)'") }
        }
        #expect(try decoder.decode(NotificationKind.self, from: Data("\"goal_completed\"".utf8)) == .goalCompleted)
        #expect(try decoder.decode(NotificationKind.self, from: Data("\"goal_paused\"".utf8)) == .goalPaused)
        #expect(try decoder.decode(NotificationKind.self, from: Data("\"future_notification_kind\"".utf8)) == .unknown("future_notification_kind"))

        for raw in try enumValues(schema: "McpServerResponse", property: "authType") {
            let decoded = try decoder.decode(McpAuthType.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("McpAuthType missing '\(raw)'") }
        }
        #expect(try decoder.decode(McpAuthType.self, from: Data("\"mtls\"".utf8)) == .unknown("mtls"))

        for raw in try enumValues(schema: "McpServerResponse", property: "authState") {
            let decoded = try decoder.decode(McpAuthState.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("McpAuthState missing '\(raw)'") }
        }
        #expect(try decoder.decode(McpAuthState.self, from: Data("\"refreshing\"".utf8)) == .unknown("refreshing"))

        for raw in try enumValues(schema: "McpServerResponse", property: "status") {
            let decoded = try decoder.decode(McpServerStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("McpServerStatus missing '\(raw)'") }
        }
        #expect(try decoder.decode(McpServerStatus.self, from: Data("\"degraded\"".utf8)) == .unknown("degraded"))

        for raw in try enumValues(schema: "McpTestResponse", property: "status") {
            let decoded = try decoder.decode(McpTestStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded { Issue.record("McpTestStatus missing '\(raw)'") }
        }
        #expect(try decoder.decode(McpTestStatus.self, from: Data("\"timeout\"".utf8)) == .unknown("timeout"))
    }

    @Test("ISO-8601 date decoding handles whole seconds, milliseconds, microseconds, and offsets")
    func iso8601DateDecoding() throws {
        struct Holder: Decodable {
            let whole: Date
            let millis: Date
            let micros: Date
            let offset: Date
        }
        let json = """
        {
          "whole": "2026-11-16T18:22:25Z",
          "millis": "2026-11-16T18:22:25.696Z",
          "micros": "2026-11-16T18:22:25.696123Z",
          "offset": "2026-11-16T18:22:25.500000+00:00"
        }
        """
        let decoded = try KorgiCoding.makeDecoder().decode(Holder.self, from: Data(json.utf8))
        #expect(abs(decoded.whole.timeIntervalSince1970 - 1_794_853_345.0) < 0.001)
        #expect(abs(decoded.millis.timeIntervalSince1970 - 1_794_853_345.696) < 0.001)
        #expect(abs(decoded.micros.timeIntervalSince1970 - 1_794_853_345.696123) < 0.0001)
        #expect(abs(decoded.offset.timeIntervalSince1970 - 1_794_853_345.5) < 0.001)
    }

    @Test("ServerInfo and Auth DTO fixtures match OpenAPI schema")
    func serverAndAuthDTOFixtures() throws {
        let decoder = KorgiCoding.makeDecoder()

        let serverJSON = """
        {
          "name": "Home Korgi",
          "version": "0.1.0",
          "minAppVersion": "0.1.0",
          "features": { "push": true, "mcp": true },
          "push": { "relayUrl": "https://push.korgi.si", "serverId": "abcdef0123456789" }
        }
        """
        let server = try decoder.decode(ServerInfo.self, from: Data(serverJSON.utf8))
        #expect(server.name == "Home Korgi")
        #expect(server.push?.relayUrl == "https://push.korgi.si")
        try assertEncodedObjectContainsRequiredKeys(server, schemaName: "ServerInfo")

        let loginJSON = """
        {
          "token": "opaque-session-token",
          "expiresAt": "2027-01-15T12:00:00.123456Z",
          "user": { "id": "user-1", "username": "admin" }
        }
        """
        let login = try decoder.decode(LoginResponse.self, from: Data(loginJSON.utf8))
        #expect(login.user.username == "admin")
        try assertEncodedObjectContainsRequiredKeys(login, schemaName: "LoginResponse")
        try assertEncodedObjectContainsRequiredKeys(login.user, schemaName: "Me")
    }

    @Test("ChatDetail decodes open metadata, data-* parts, and unknown future parts safely")
    func chatDetailAndDefensiveParts() throws {
        let decoder = KorgiCoding.makeDecoder()
        let json = """
        {
          "id": "chat-1",
          "title": "Architecture Review",
          "modelId": "anthropic/claude-sonnet-4",
          "isIncognito": false,
          "pinnedAt": "2026-11-16T18:22:25.123456Z",
          "createdAt": "2026-11-16T18:00:00Z",
          "updatedAt": "2026-11-16T18:30:00.500Z",
          "messages": [
            {
              "id": "msg-user-1",
              "role": "user",
              "parts": [
                { "type": "text", "text": "Analyze this report." },
                { "type": "file", "key": "uploads/report.pdf", "mediaType": "application/pdf", "filename": "report.pdf" }
              ],
              "metadata": null,
              "runId": "msg-user-1",
              "isForked": false,
              "createdAt": "2026-11-16T18:01:00Z",
              "bookmarkedAt": null
            },
            {
              "id": "msg-assistant-1",
              "role": "assistant",
              "parts": [
                { "type": "reasoning", "text": "Checking key numbers" },
                { "type": "text", "text": "Here is the summary." },
                { "type": "data-bot-call", "id": "bc-1", "data": { "botName": "Analyst", "status": "done", "steps": 3 } },
                { "type": "future-canvas-v2", "canvasId": "c-9", "nested": { "zoom": 1.5, "layers": [1, 2] } }
              ],
              "metadata": {
                "finishReason": "stop",
                "runStatus": "completed",
                "totalTokens": 1240,
                "cost": 0.0042,
                "toolCalls": [
                  { "toolCallId": "tc-1", "toolName": "web_search", "input": { "q": "korgi" } }
                ]
              },
              "runId": "msg-user-1",
              "isForked": false,
              "createdAt": "2026-11-16T18:01:12.456Z",
              "bookmarkedAt": "2026-11-16T18:05:00Z"
            }
          ],
          "pendingRequests": [
            {
              "id": "req-1",
              "runId": "msg-user-1",
              "kind": "question",
              "status": "pending",
              "toolCallId": "tc-2",
              "toolName": "question",
              "payload": { "prompt": "Proceed?", "options": ["Yes", "No"] },
              "createdAt": "2026-11-16T18:01:15Z"
            }
          ],
          "queuedMessages": [
            {
              "id": "q-1",
              "chatId": "chat-1",
              "runId": "msg-user-1",
              "mode": "steer",
              "parts": [{ "type": "text", "text": "Focus on Q4" }],
              "createdAt": "2026-11-16T18:01:16Z"
            }
          ],
          "pendingFollowUps": [
            {
              "jobId": "fu-1",
              "chatId": "chat-1",
              "title": "Check deployment",
              "scheduledFor": "2026-11-16T20:00:00Z",
              "timezone": "UTC",
              "createdAt": "2026-11-16T18:01:17Z"
            }
          ],
          "todos": [
            {
              "id": "todo-1",
              "content": "Review budget",
              "status": "in_progress",
              "priority": "high",
              "position": 0,
              "createdAt": "2026-11-16T18:01:10Z",
              "updatedAt": "2026-11-16T18:01:11Z"
            }
          ]
        }
        """

        let detail = try decoder.decode(ChatDetail.self, from: Data(json.utf8))
        #expect(detail.messages.count == 2)
        #expect(detail.todos.first?.status == .inProgress)
        #expect(detail.queuedMessages.first?.mode == .steer)
        #expect(detail.pendingFollowUps.first?.jobId == "fu-1")
        #expect(detail.pendingFollowUps.first?.title == "Check deployment")
        #expect(detail.pendingRequests.first?.payload["prompt"]?.stringValue == "Proceed?")

        let assistant = detail.messages[1]
        #expect(assistant.metadata?["totalTokens"]?.intValue == 1240)
        #expect(assistant.metadata?["cost"]?.doubleValue == 0.0042)

        guard case .data(let botPart) = assistant.parts[2] else {
            Issue.record("Expected .data part for data-bot-call")
            return
        }
        #expect(botPart.type == "data-bot-call")
        #expect(botPart.id == "bc-1")
        #expect(botPart.data["botName"]?.stringValue == "Analyst")

        guard case .unknown(let futurePart) = assistant.parts[3] else {
            Issue.record("Expected .unknown part for future-canvas-v2")
            return
        }
        #expect(futurePart.type == "future-canvas-v2")
        #expect(futurePart.raw["canvasId"]?.stringValue == "c-9")
        #expect(futurePart.raw["nested"]?["zoom"]?.doubleValue == 1.5)

        let reencoded = try KorgiCoding.makeEncoder().encode(detail)
        let roundTripped = try decoder.decode(ChatDetail.self, from: reencoded)
        #expect(roundTripped.messages[1].parts[3] == detail.messages[1].parts[3])
        #expect(roundTripped.messages[1].metadata == detail.messages[1].metadata)

        try assertEncodedObjectContainsRequiredKeys(detail, schemaName: "ChatDetail")
        try assertEncodedObjectContainsRequiredKeys(detail.messages[0], schemaName: "ChatMessage")
        try assertEncodedObjectContainsRequiredKeys(detail.pendingRequests[0], schemaName: "PendingRunRequest")
        try assertEncodedObjectContainsRequiredKeys(detail.queuedMessages[0], schemaName: "QueuedMessage")
        try assertEncodedObjectContainsRequiredKeys(detail.pendingFollowUps[0], schemaName: "PendingFollowUp")
        try assertEncodedObjectContainsRequiredKeys(detail.todos[0], schemaName: "TodoItem")
    }

    @Test("Run, Model, Usage, MCP, Device, Notification, and ErrorResponse fixtures match OpenAPI")
    func remainingDTOFixtures() throws {
        let decoder = KorgiCoding.makeDecoder()

        let runJSON = """
        {
          "id": "run-1",
          "chatId": "chat-1",
          "status": "completed",
          "stopReason": "end_turn",
          "trigger": "user",
          "error": null,
          "model": "anthropic/claude-sonnet-4",
          "inputTokens": 500,
          "outputTokens": 250,
          "cacheReadTokens": 100,
          "cacheWriteTokens": 0,
          "totalTokens": 750,
          "requests": 2,
          "toolCalls": 1,
          "costUsd": 0.0025,
          "startedAt": "2026-11-16T18:00:00Z",
          "completedAt": "2026-11-16T18:00:05.250Z",
          "active": false,
          "childRuns": [
            {
              "id": "run-child-1",
              "parentRunId": "run-1",
              "status": "completed",
              "stopReason": "end_turn",
              "error": null,
              "model": "anthropic/claude-sonnet-4",
              "agentType": "research",
              "description": "Search docs",
              "inputTokens": 120,
              "outputTokens": 80,
              "cacheReadTokens": 0,
              "cacheWriteTokens": 0,
              "totalTokens": 200,
              "requests": 1,
              "toolCalls": 1,
              "costUsd": 0.0008,
              "startedAt": "2026-11-16T18:00:01Z",
              "completedAt": "2026-11-16T18:00:03Z",
              "active": false
            }
          ]
        }
        """
        let run = try decoder.decode(RunDetail.self, from: Data(runJSON.utf8))
        #expect(run.childRuns.count == 1)
        try assertEncodedObjectContainsRequiredKeys(run, schemaName: "RunDetail")
        try assertEncodedObjectContainsRequiredKeys(run.childRuns[0], schemaName: "ChildRunSummary")

        let modelsJSON = """
        {
          "defaultModel": "anthropic/claude-sonnet-4",
          "models": [
            {
              "id": "anthropic/claude-sonnet-4",
              "name": "Claude Sonnet 4",
              "contextLength": 200000,
              "pricing": { "prompt": 0.000003, "completion": 0.000015 },
              "capabilities": { "tools": true, "images": true, "reasoning": true }
            }
          ]
        }
        """
        let models = try decoder.decode(ModelList.self, from: Data(modelsJSON.utf8))
        try assertEncodedObjectContainsRequiredKeys(models, schemaName: "ModelList")
        try assertEncodedObjectContainsRequiredKeys(models.models[0], schemaName: "ModelOption")

        let usageJSON = """
        {
          "from": "2026-11-01",
          "to": "2026-11-16",
          "totals": { "runs": 4, "requests": 9, "inputTokens": 4000, "outputTokens": 1200, "totalTokens": 5200, "costUsd": 0.05 },
          "entries": [
            { "date": "2026-11-16", "model": "anthropic/claude-sonnet-4", "runs": 4, "requests": 9, "inputTokens": 4000, "outputTokens": 1200, "totalTokens": 5200, "costUsd": 0.05 }
          ]
        }
        """
        let usage = try decoder.decode(Usage.self, from: Data(usageJSON.utf8))
        try assertEncodedObjectContainsRequiredKeys(usage, schemaName: "Usage")
        try assertEncodedObjectContainsRequiredKeys(usage.totals, schemaName: "UsageTotals")
        try assertEncodedObjectContainsRequiredKeys(usage.entries[0], schemaName: "UsageEntry")

        let mcpJSON = """
        {
          "id": "mcp-1",
          "name": "Linear",
          "slug": "linear",
          "transport": "streamable_http",
          "url": "https://mcp.linear.app/sse",
          "enabled": true,
          "authType": "oauth",
          "authState": "authenticated",
          "status": "connected",
          "headers": { "X-Api-Key": "lin_…a91f" },
          "error": null,
          "toolCount": 12,
          "enabledToolCount": 10,
          "createdAt": "2026-11-16T18:00:00Z",
          "updatedAt": "2026-11-16T18:05:00Z"
        }
        """
        let mcp = try decoder.decode(McpServerResponse.self, from: Data(mcpJSON.utf8))
        try assertEncodedObjectContainsRequiredKeys(mcp, schemaName: "McpServerResponse")

        let deviceJSON = """
        {
          "id": "dev-1",
          "platform": "ios",
          "environment": "sandbox",
          "locale": "en-US",
          "hasEncryptionKey": true,
          "createdAt": "2026-11-16T18:00:00Z",
          "lastSeenAt": "2026-11-16T18:05:00Z"
        }
        """
        let device = try decoder.decode(Device.self, from: Data(deviceJSON.utf8))
        #expect(device.hasEncryptionKey)
        try assertEncodedObjectContainsRequiredKeys(device, schemaName: "Device")

        let notificationJSON = """
        {
          "id": "notif-1",
          "chatId": "chat-1",
          "kind": "scheduled_follow_up_completed",
          "title": "Follow-up ready",
          "body": "Summary prepared.",
          "readAt": null,
          "createdAt": "2026-11-16T18:05:00Z"
        }
        """
        let notification = try decoder.decode(NotificationDTO.self, from: Data(notificationJSON.utf8))
        try assertEncodedObjectContainsRequiredKeys(notification, schemaName: "Notification")

        let errorJSON = """
        {
          "error": {
            "code": "validation_error",
            "message": "Invalid request",
            "details": [{ "path": "body.title", "message": "Field required" }]
          }
        }
        """
        let errorEnvelope = try decoder.decode(ErrorResponse.self, from: Data(errorJSON.utf8))
        #expect(errorEnvelope.error.code == .validationError)
        #expect(errorEnvelope.error.details?[0]?["path"]?.stringValue == "body.title")
        try assertEncodedObjectContainsRequiredKeys(errorEnvelope, schemaName: "ErrorResponse")
        try assertEncodedObjectContainsRequiredKeys(errorEnvelope.error, schemaName: "ErrorBody")

        let botJSON = """
        {
          "id": "bot-1",
          "chatId": "chat-bot-1",
          "name": "Researcher",
          "description": "Deep web and document research",
          "avatar": "🔬",
          "persona": "# Role\\nBe thorough and cite sources.",
          "defaultModelId": "anthropic/claude-sonnet-4",
          "unreadNotificationCount": 2,
          "waitingRunId": "run-wait-1",
          "activeGoalStatus": "active",
          "lastActivityAt": "2026-12-03T12:20:00Z",
          "createdAt": "2026-12-03T12:00:00Z",
          "updatedAt": "2026-12-03T12:15:00Z"
        }
        """
        let bot = try decoder.decode(BotSummary.self, from: Data(botJSON.utf8))
        #expect(bot.id == "bot-1")
        #expect(bot.chatId == "chat-bot-1")
        #expect(bot.name == "Researcher")
        #expect(bot.description == "Deep web and document research")
        #expect(bot.avatar == "🔬")
        #expect(bot.defaultModelId == "anthropic/claude-sonnet-4")
        #expect(bot.unreadNotificationCount == 2)
        #expect(bot.waitingRunId == "run-wait-1")
        #expect(bot.activeGoalStatusEnum == .active)
        try assertEncodedObjectContainsRequiredKeys(bot, schemaName: "BotResponse")

        let legacyBot = try KorgiCoding.makeDecoder().decode(
            BotSummary.self,
            from: Data(#"{"id":"bot-legacy","name":"Legacy"}"#.utf8)
        )
        #expect(legacyBot.id == "bot-legacy")
        #expect(legacyBot.chatId == nil)

        let createBot = CreateBotRequest(
            name: "Researcher",
            description: "Deep web and document research",
            avatar: "🔬",
            persona: "Be thorough.",
            defaultModelId: nil
        )
        try assertEncodedObjectContainsRequiredKeys(createBot, schemaName: "CreateBotRequest")

        let updateBot = UpdateBotRequest(
            name: .set("Senior Researcher"),
            defaultModelId: .resetToDefault
        )
        try assertEncodedObjectContainsRequiredKeys(updateBot, schemaName: "UpdateBotRequest")
    }

    @Test("Quote-reply data part and SendMessageRequest.replyToMessageId round-trip")
    func quoteReplyRoundTrip() throws {
        let sendSchema = try #require(openAPISchemas["SendMessageRequest"])
        let sendProps = try #require(sendSchema["properties"] as? [String: Any])
        #expect(sendProps["replyToMessageId"] != nil)

        let quote = QuotedMessageReference(
            messageId: "msg-target-1",
            role: .assistant,
            botId: "bot-1",
            botName: "Coder",
            snippet: QuotedMessageReference.normalizedSnippet(from: "Step 1: build\nStep 2: test")
        )
        let sendRequest = SendMessageRequest(
            message: UiMessage(id: "u-1", parts: [.text(.init(text: "Explain step 2"))]),
            replyToMessageId: quote.messageId
        )
        try assertEncodedObjectContainsRequiredKeys(sendRequest, schemaName: "SendMessageRequest")
        let encoded = try KorgiCoding.makeEncoder().encode(sendRequest)
        let decodedRequest = try KorgiCoding.makeDecoder().decode(SendMessageRequest.self, from: encoded)
        #expect(decodedRequest.replyToMessageId == "msg-target-1")

        let msg = ChatMessage(
            id: "u-1",
            role: .user,
            parts: [.text(.init(text: "Explain step 2")), .data(quote.toDataPart())]
        )
        let msgData = try KorgiCoding.makeEncoder().encode(msg)
        let decodedMsg = try KorgiCoding.makeDecoder().decode(ChatMessage.self, from: msgData)
        #expect(decodedMsg.quotedMessage == quote)

        let queued = QueuedMessage(
            id: "u-2",
            chatId: "chat-1",
            runId: "run-1",
            mode: .steer,
            parts: [.text(.init(text: "Steer with quote")), .data(quote.toDataPart())],
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        #expect(queued.quotedMessage == quote)
    }
}
