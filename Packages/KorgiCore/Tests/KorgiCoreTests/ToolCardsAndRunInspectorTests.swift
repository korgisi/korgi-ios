import Foundation
import KorgiCore
import Testing

@Suite("Tool Cards, Chain of Thought, Run Inspector & Branching Tests")
struct ToolCardsAndRunInspectorTests {
    @Test("ChatStreamReducer handles live data-todo without timestamps, data-step start/end, data-subagent, and data-bot-call in place")
    func streamReducerHandlesLiveDataEventsInPlace() throws {
        var state = StreamingTurnState()

        let chunks: [String] = [
            #"{"type":"data-step","data":{"step":"chat","status":"start"}}"#,
            #"{"type":"reasoning-start","id":"r1"}"#,
            #"{"type":"reasoning-delta","id":"r1","delta":"Checking plan and delegating research."}"#,
            #"{"type":"reasoning-end","id":"r1"}"#,
            #"{"type":"data-todo","id":"todo:chat-42","data":{"id":"todo:chat-42","chatId":"chat-42","todos":[{"id":"t1","content":"Gather sources","status":"in_progress","priority":"high","position":0},{"id":"t2","content":"Write brief","status":"pending","priority":"low","position":1}]}}"#,
            #"{"type":"data-subagent","id":"sub-run-1","data":{"id":"sub-run-1","runId":"sub-run-1","agentType":"research","description":"Audit pricing docs","status":"running"}}"#,
            #"{"type":"data-subagent","id":"sub-run-1","data":{"id":"sub-run-1","runId":"sub-run-1","agentType":"research","description":"Audit pricing docs","status":"completed","stopReason":"end_turn"}}"#,
            #"{"type":"data-bot-call","id":"bot-run-1","data":{"id":"bot-run-1","runId":"bot-run-1","botId":"bot-1","botName":"Finance","botAvatar":"📊","prompt":"Check Q4 margin","status":"running","answer":null}}"#,
            #"{"type":"data-bot-call","id":"bot-run-1","data":{"id":"bot-run-1","runId":"bot-run-1","botId":"bot-1","botName":"Finance","botAvatar":"📊","prompt":"Check Q4 margin","status":"completed","answer":"Gross margin is 74%.","stopReason":"end_turn"}}"#,
            #"{"type":"data-step","data":{"step":"chat","status":"end"}}"#,
            #"{"type":"finish","finishReason":"stop"}"#,
        ]

        for json in chunks {
            ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: json))
        }

        #expect(state.hasReceivedTodos)
        try #require(state.todos.count == 2)
        #expect(state.todos[0].status == .inProgress)
        #expect(state.todos[0].priority == .high)
        #expect(state.todos[1].priority == .low)

        let presentation = AssistantTurnPresentation.from(streamingTurn: state)
        try #require(presentation.steps.count == 1)
        #expect(presentation.steps[0].step == "chat")
        #expect(presentation.steps[0].status == .complete)
        #expect(presentation.reasoningBlocks == ["Checking plan and delegating research."])

        try #require(presentation.subagents.count == 1)
        #expect(presentation.subagents[0].agentType == .research)
        #expect(presentation.subagents[0].status == .completed)
        #expect(presentation.subagents[0].stopReason == "end_turn")

        try #require(presentation.botCalls.count == 1)
        #expect(presentation.botCalls[0].botName == "Finance")
        #expect(presentation.botCalls[0].botAvatar == "📊")
        #expect(presentation.botCalls[0].prompt == "Check Q4 margin")
        #expect(presentation.botCalls[0].status == .completed)
        #expect(presentation.botCalls[0].answer == "Gross margin is 74%.")

        #expect(presentation.inlineTodos.count == 2)
    }

    @Test("Tool classification parses mcp__<slug>__<tool>, assigns built-in icons, and falls back to generic wrench for unknown and MCP tools")
    func toolClassificationAndIconFallbacks() {
        let parallel = ToolCallKind(rawToolName: "mcp__parallel__web_search_preview")
        if case .mcp(let parsed) = parallel {
            #expect(parsed.serverSlug == "parallel")
            #expect(parsed.toolName == "web_search_preview")
        } else {
            Issue.record("Expected .mcp for parallel tool")
        }
        #expect(parallel.symbolName == "wrench.and.screwdriver")

        let nestedUnderscore = ParsedMcpTool.parse("mcp__linear__issues__create_comment")
        #expect(nestedUnderscore?.serverSlug == "linear")
        #expect(nestedUnderscore?.toolName == "issues__create_comment")

        let unknown = ToolCallKind(rawToolName: "brand_new_future_tool")
        #expect(unknown == .unknown("brand_new_future_tool"))
        #expect(unknown.symbolName == "wrench.and.screwdriver")

        #expect(ToolCallKind(rawToolName: "schedule_follow_up").symbolName == "calendar.badge.clock")
        #expect(ToolCallKind(rawToolName: "generic_http_fetch").symbolName == "globe")
        #expect(ToolCallKind(rawToolName: "task").symbolName == "cpu")
        #expect(ToolCallKind(rawToolName: "ask_bot").symbolName == "bubble.left.and.bubble.right")
    }

    @Test("ToolCallStatus distinguishes pending, complete, and error payloads")
    func toolCallStatusResolution() {
        #expect(ToolCallStatus.resolve(output: nil) == .pending)
        #expect(ToolCallStatus.resolve(output: .object(["success": .bool(true)])) == .complete)
        #expect(ToolCallStatus.resolve(output: .object(["success": .bool(false), "error": .string("bad_input")])) == .error)
        #expect(ToolCallStatus.resolve(output: .object(["ok": .bool(false), "status": .integer(500)])) == .error)
        #expect(ToolCallStatus.resolve(output: .object(["retry": .bool(true), "content": .string("Validation failed")])) == .error)
    }

    @Test("AssistantTurnPresentation builds stored dedicated cards and deduplicates sources from HTTP fetch and web search MCP tools")
    func storedPresentationAndSourceExtraction() throws {
        let bots = [
            BotSummary(id: "bot-legal", name: "Legal", persona: nil, modelId: nil, avatarEmoji: "⚖️")
        ]

        let message = ChatMessage(
            id: "msg-a1",
            role: .assistant,
            parts: [
                .reasoning(.init(text: "Need to verify endpoints, search docs, consult Legal, and schedule a reminder.")),
                .text(.init(text: "Everything is verified and scheduled.")),
            ],
            metadata: [
                "runStatus": .string("completed"),
                "toolCalls": .array([
                    .object([
                        "toolCallId": .string("tc-follow"),
                        "toolName": .string("schedule_follow_up"),
                        "input": .object([
                            "title": .string("Check deployment health"),
                            "scheduled_for": .string("2026-12-05T09:30:00+01:00"),
                            "timezone": .string("Europe/Ljubljana"),
                        ]),
                        "output": .object([
                            "success": .bool(true),
                            "scheduled_for": .string("2026-12-05T08:30:00+00:00"),
                            "timezone": .string("Europe/Ljubljana"),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-http"),
                        "toolName": .string("generic_http_fetch"),
                        "input": .object([
                            "method": .string("GET"),
                            "url": .string("https://api.example.com/v1/status"),
                        ]),
                        "output": .object([
                            "ok": .bool(true),
                            "status": .integer(200),
                            "status_text": .string("OK"),
                            "url": .string("https://api.example.com/v1/status"),
                            "body": .string("status: operational"),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-tavily"),
                        "toolName": .string("mcp__tavily__search"),
                        "input": .object(["query": .string("Swift 6 concurrency")]),
                        "output": .object([
                            "content": .array([
                                .object([
                                    "type": .string("text"),
                                    "text": .string(#"{"results":[{"title":"Swift.org Docs","url":"https://www.swift.org/documentation","snippet":"Official Swift guides."},{"title":"Duplicate API","url":"https://api.example.com/v1/status","snippet":"Status endpoint"},{"title":"Unsafe","url":"javascript:alert(1)"}]}"#),
                                ]),
                            ]),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-sub"),
                        "toolName": .string("task"),
                        "input": .object([
                            "agent_type": .string("analyst"),
                            "description": .string("Analyze error rates"),
                        ]),
                        "output": .object([
                            "success": .bool(true),
                            "run_id": .string("child-sub-1"),
                            "agent_type": .string("analyst"),
                            "description": .string("Analyze error rates"),
                            "status": .string("completed"),
                            "stop_reason": .string("end_turn"),
                            "answer": .string("Error rate dropped to 0.02%."),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-bot"),
                        "toolName": .string("ask_bot"),
                        "input": .object([
                            "bot_name": .string("Legal"),
                            "prompt": .string("Confirm retention policy"),
                        ]),
                        "output": .object([
                            "success": .bool(true),
                            "run_id": .string("child-bot-1"),
                            "bot_id": .string("bot-legal"),
                            "bot_name": .string("Legal"),
                            "status": .string("completed"),
                            "answer": .string("30-day retention is approved."),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-todo"),
                        "toolName": .string("todo_write"),
                        "input": .object([:]),
                        "output": .object([
                            "success": .bool(true),
                            "todos": .array([
                                .object([
                                    "id": .string("td-1"),
                                    "content": .string("Verify status"),
                                    "status": .string("completed"),
                                    "priority": .string("medium"),
                                    "position": .integer(0),
                                ]),
                            ]),
                        ]),
                    ]),
                ]),
            ],
            runId: "run-parent-1"
        )

        let presentation = AssistantTurnPresentation.from(message: message, knownBots: bots)
        #expect(presentation.hasChainOfThoughtContent)
        #expect(presentation.hasActivityDetails)
        #expect(presentation.toolCalls.count == 6)
        #expect(presentation.otherToolCalls.map(\.toolName) == ["todo_write"])

        try #require(presentation.scheduledFollowUps.count == 1)
        #expect(presentation.scheduledFollowUps[0].title == "Check deployment health")
        #expect(presentation.scheduledFollowUps[0].timezone == "Europe/Ljubljana")
        #expect(presentation.scheduledFollowUps[0].scheduledForDate != nil)

        try #require(presentation.httpFetches.count == 1)
        #expect(presentation.httpFetches[0].method == "GET")
        #expect(presentation.httpFetches[0].statusCode == 200)
        #expect(presentation.httpFetches[0].host == "api.example.com")

        try #require(presentation.mcpTools.count == 1)
        #expect(presentation.mcpTools[0].serverSlug == "tavily")
        #expect(presentation.mcpTools[0].toolName == "search")
        #expect(presentation.mcpTools[0].sourceCount == 2)

        try #require(presentation.subagents.count == 1)
        #expect(presentation.subagents[0].agentType == SubagentKind.analyst)
        #expect(presentation.subagents[0].runId == "child-sub-1")
        #expect(presentation.subagents[0].answer == "Error rate dropped to 0.02%.")

        try #require(presentation.botCalls.count == 1)
        #expect(presentation.botCalls[0].botName == "Legal")
        #expect(presentation.botCalls[0].botAvatar == "⚖️")
        #expect(presentation.botCalls[0].answer == "30-day retention is approved.")

        try #require(presentation.inlineTodos.count == 1)
        #expect(presentation.inlineTodos[0].content == "Verify status")

        // Deduplicated and unsafe javascript: URL stripped
        try #require(presentation.sources.count == 2)
        #expect(presentation.sources.map(\SourceCitation.host) == ["api.example.com", "swift.org"])
        #expect(presentation.sources[0].title == "Duplicate API")
        #expect(presentation.sources[1].title == "Swift.org Docs")
    }

    @Test("RunDetail and ChildRunSummary decode bot identity, goalId, child triggers, and compute duration")
    func runDetailAndChildRunTelemetry() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore()
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credStore.saveSessionToken("secret-token", for: serverURL)

        let session = MockURLProtocol.makeSession { request in
            if request.url?.path == "/api/v1/runs/run-parent" && request.httpMethod == "GET" {
                let json = """
                {
                  "id": "run-parent",
                  "chatId": "chat-1",
                  "botId": "bot-main",
                  "botName": "Researcher",
                  "botAvatar": "🧭",
                  "goalId": "goal-99",
                  "status": "completed",
                  "stopReason": "end_turn",
                  "trigger": "user",
                  "error": null,
                  "model": "anthropic/claude-sonnet-4",
                  "inputTokens": 1200,
                  "outputTokens": 450,
                  "cacheReadTokens": 800,
                  "cacheWriteTokens": 200,
                  "totalTokens": 1650,
                  "requests": 3,
                  "toolCalls": 2,
                  "costUsd": 0.0123,
                  "startedAt": "2026-12-04T10:00:00Z",
                  "completedAt": "2026-12-04T10:00:08.500Z",
                  "active": false,
                  "childRuns": [
                    {
                      "id": "child-bot-1",
                      "parentRunId": "run-parent",
                      "trigger": "bot_consult",
                      "botId": "bot-fin",
                      "botName": "Finance",
                      "botAvatar": "📊",
                      "status": "completed",
                      "stopReason": "end_turn",
                      "error": null,
                      "model": "openai/gpt-5",
                      "description": "Check Q4 margin",
                      "inputTokens": 300,
                      "outputTokens": 120,
                      "cacheReadTokens": 0,
                      "cacheWriteTokens": 0,
                      "totalTokens": 420,
                      "requests": 1,
                      "toolCalls": 1,
                      "costUsd": 0.0021,
                      "startedAt": "2026-12-04T10:00:01Z",
                      "completedAt": "2026-12-04T10:00:04Z",
                      "active": false
                    }
                  ]
                }
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(json.utf8)
                )
            }
            if request.url?.path == "/api/v1/chats/chat-1/branch" && request.httpMethod == "POST" {
                let bodyData: Data = {
                    if let body = request.httpBody { return body }
                    guard let stream = request.httpBodyStream else { return Data() }
                    stream.open()
                    defer { stream.close() }
                    var result = Data()
                    var buffer = [UInt8](repeating: 0, count: 1024)
                    while stream.hasBytesAvailable {
                        let read = stream.read(&buffer, maxLength: buffer.count)
                        if read > 0 { result.append(buffer, count: read) } else { break }
                    }
                    return result
                }()
                let parsed = try JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
                #expect(parsed?["messageId"] as? String == "msg-assistant-2")
                let json = """
                {
                  "id": "chat-branch-1",
                  "botId": "bot-main",
                  "title": "Branched Architecture Review",
                  "modelId": "anthropic/claude-sonnet-4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-04T10:05:00Z",
                  "updatedAt": "2026-12-04T10:05:00Z"
                }
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(json.utf8)
                )
            }
            Issue.record("Unexpected request: \(request.httpMethod ?? "") \(request.url?.path ?? "")")
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }
        defer { MockURLProtocol.setHandler(nil, for: session) }

        let http = KorgiHTTPClient(session: session, sessionStore: sessionStore, credentialStore: credStore)
        let api = KorgiAPIClient(http: http)

        let run = try await api.getRun(id: "run-parent")
        #expect(run.botId == "bot-main")
        #expect(run.botName == "Researcher")
        #expect(run.botAvatar == "🧭")
        #expect(run.goalId == "goal-99")
        #expect(run.requests == 3)
        #expect(run.toolCalls == 2)
        #expect(run.cacheReadTokens == 800)
        #expect(run.cacheWriteTokens == 200)
        #expect(run.totalTokens == 1650)
        #expect(run.costUsd == 0.0123)
        #expect(abs((run.duration() ?? 0) - 8.5) < 0.01)

        try #require(run.childRuns.count == 1)
        let child = run.childRuns[0]
        #expect(child.resolvedTrigger == RunTrigger.botConsult)
        #expect(child.botName == "Finance")
        #expect(child.botAvatar == "📊")
        #expect(abs((child.duration() ?? 0) - 3.0) < 0.01)

        let branched = try await api.branchChat(id: "chat-1", messageId: "msg-assistant-2")
        #expect(branched.id == "chat-branch-1")
        #expect(branched.title == "Branched Architecture Review")
        #expect(branched.botId == "bot-main")
    }

    @Test("parseScheduleDate honors supplied timezone for offset-less timestamps while keeping explicit offsets")
    func parseScheduleDateRespectsTimezone() throws {
        let localDate = try #require(
            ScheduledFollowUpCardData.parseScheduleDate(
                "2026-12-05T09:30:00",
                timezoneIdentifier: "Europe/Ljubljana"
            )
        )
        // Europe/Ljubljana is UTC+1 in December -> 09:30 local == 08:30 UTC
        let expectedUTC = try #require(KorgiCoding.parseISO8601Date("2026-12-05T08:30:00Z"))
        #expect(abs(localDate.timeIntervalSince(expectedUTC)) < 1)

        let explicitOffsetDate = try #require(
            ScheduledFollowUpCardData.parseScheduleDate(
                "2026-12-05T09:30:00+02:00",
                timezoneIdentifier: "Europe/Ljubljana"
            )
        )
        let expectedFromOffset = try #require(KorgiCoding.parseISO8601Date("2026-12-05T07:30:00Z"))
        #expect(abs(explicitOffsetDate.timeIntervalSince(expectedFromOffset)) < 1)
    }

    @Test("Stored presentation keeps synthetic IDs out of runId, prefers exact botId, preserves empty todo snapshots, and does not merge identical tool calls")
    func presentationEdgeCases() throws {
        let bots = [
            BotSummary(id: "bot-first", name: "Ops", persona: nil, modelId: nil, avatarEmoji: "🔧"),
            BotSummary(id: "bot-second", name: "Ops", persona: nil, modelId: nil, avatarEmoji: "🚀"),
        ]

        let message = ChatMessage(
            id: "msg-edge",
            role: .assistant,
            parts: [
                .data(.init(
                    type: "data-subagent",
                    id: nil,
                    data: .object([
                        "agentType": .string("research"),
                        "description": .string("No run ID event"),
                        "status": .string("completed"),
                    ])
                )),
                .data(.init(
                    type: "data-bot-call",
                    id: nil,
                    data: .object([
                        "botId": .string("bot-second"),
                        "botName": .string("Ops"),
                        "prompt": .string("Check prod"),
                        "status": .string("completed"),
                    ])
                )),
                .data(.init(
                    type: "data-todo",
                    id: "todo:cleared",
                    data: .object(["todos": .array([])])
                )),
            ],
            metadata: [
                "toolCalls": .array([
                    .object([
                        "toolCallId": .string("tc-todo"),
                        "toolName": .string("todo_write"),
                        "input": .object([:]),
                        "output": .object([
                            "todos": .array([
                                .object(["id": .string("old-1"), "content": .string("Stale item"), "status": .string("pending"), "priority": .string("low"), "position": .integer(0)]),
                            ]),
                        ]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-task-1"),
                        "toolName": .string("task"),
                        "input": .object(["agent_type": .string("research"), "description": .string("Same prompt")]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-task-2"),
                        "toolName": .string("task"),
                        "input": .object(["agent_type": .string("research"), "description": .string("Same prompt")]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-bot-1"),
                        "toolName": .string("ask_bot"),
                        "input": .object(["bot_name": .string("Ops"), "prompt": .string("")]),
                    ]),
                    .object([
                        "toolCallId": .string("tc-bot-2"),
                        "toolName": .string("ask_bot"),
                        "input": .object(["bot_name": .string("Ops"), "prompt": .string("")]),
                    ]),
                ]),
            ]
        )

        let presentation = AssistantTurnPresentation.from(message: message, knownBots: bots)

        // Explicitly empty data-todo snapshot must not fall back to stale todo_write output
        #expect(presentation.inlineTodos.isEmpty)

        // Failed / aborted stored turns demote stuck in_progress todos to pending
        let failedRoutineMessage = ChatMessage(
            id: "m-failed-routine",
            role: .assistant,
            parts: [
                .data(.init(
                    type: "data-todo",
                    id: "todo:c1",
                    data: .object([
                        "todos": .array([
                            .object([
                                "id": .string("td-1"),
                                "content": .string("Find UK roles"),
                                "status": .string("in_progress"),
                                "priority": .string("high"),
                                "position": .integer(0),
                            ]),
                            .object([
                                "id": .string("td-2"),
                                "content": .string("Send digest"),
                                "status": .string("pending"),
                                "priority": .string("high"),
                                "position": .integer(1),
                            ]),
                        ]),
                    ])
                )),
            ],
            metadata: ["runStatus": .string("failed")]
        )
        let failedPresentation = AssistantTurnPresentation.from(message: failedRoutineMessage)
        try #require(failedPresentation.inlineTodos.count == 2)
        #expect(failedPresentation.inlineTodos.map(\.status) == [.pending, .pending])

        // Synthetic fallback row IDs stay out of runId, and identical pending task calls stay separate
        try #require(presentation.subagents.count == 3)
        #expect(presentation.subagents[0].id == "subagent-0")
        #expect(presentation.subagents[0].runId == nil)
        #expect(presentation.subagents[1].id == "tc-task-1")
        #expect(presentation.subagents[2].id == "tc-task-2")

        // Exact botId match wins over earlier same-name bot; empty-prompt ask_bot calls do not merge
        try #require(presentation.botCalls.count == 3)
        #expect(presentation.botCalls[0].id == "bot-call-1")
        #expect(presentation.botCalls[0].runId == nil)
        #expect(presentation.botCalls[0].botId == "bot-second")
        #expect(presentation.botCalls[0].botAvatar == "🚀")
        #expect(presentation.botCalls[1].id == "tc-bot-1")
        #expect(presentation.botCalls[2].id == "tc-bot-2")
    }

    @Test("ChatStreamReducer closes in_progress/missing-status step markers and avoids internal ID collisions")
    func stepMarkerNormalizationAndCollisionAvoidance() throws {
        var state = StreamingTurnState()

        // in_progress + end closes in place
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"chat","status":"in_progress"}}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"chat","status":"end"}}"#))

        // missing status defaults to start and closes in place on end
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"plan"}}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"plan","status":"end"}}"#))

        // Three ID-less completed markers named "tools", "tools-1", and "tools" stay distinct (3 rows)
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"tools","status":"end"}}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"tools-1","status":"end"}}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"data-step","data":{"step":"tools","status":"end"}}"#))

        let presentation = AssistantTurnPresentation.from(streamingTurn: state)
        try #require(presentation.steps.count == 5)
        #expect(presentation.steps[0].step == "chat")
        #expect(presentation.steps[0].status == .complete)
        #expect(presentation.steps[1].step == "plan")
        #expect(presentation.steps[1].status == .complete)
        #expect(presentation.steps[2].step == "tools")
        #expect(presentation.steps[3].step == "tools-1")
        #expect(presentation.steps[4].step == "tools")
        #expect(Set(presentation.steps.map(\.id)).count == 5)
    }

    @Test("Failed child-tool outputs surface error text and exact runId matches take precedence over description fallback")
    func failedChildToolErrorExtractionAndExactRunIdPriority() throws {
        let message = ChatMessage(
            id: "a-child-edge",
            role: .assistant,
            parts: [
                // ID-less subagent event precedes an exact-ID subagent event with the same description
                .data(.init(
                    type: "data-subagent",
                    id: nil,
                    data: .object([
                        "agentType": .string("research"),
                        "description": .string("Check sources"),
                        "status": .string("completed"),
                        "answer": .string("Separate ID-less activity"),
                    ])
                )),
                .data(.init(
                    type: "data-subagent",
                    id: "run-B",
                    data: .object([
                        "runId": .string("run-B"),
                        "agentType": .string("research"),
                        "description": .string("Check sources"),
                        "status": .string("running"),
                    ])
                )),
                // ID-less bot-call event precedes an exact-ID bot-call event with the same bot/prompt
                .data(.init(
                    type: "data-bot-call",
                    id: nil,
                    data: .object([
                        "botName": .string("Helper"),
                        "prompt": .string("Review query"),
                        "status": .string("completed"),
                        "answer": .string("Separate ID-less consultation"),
                    ])
                )),
                .data(.init(
                    type: "data-bot-call",
                    id: "bot-run-B",
                    data: .object([
                        "runId": .string("bot-run-B"),
                        "botName": .string("Helper"),
                        "prompt": .string("Review query"),
                        "status": .string("running"),
                    ])
                )),
            ],
            metadata: [
                "toolCalls": .array([
                    // Tool result for run-B must match the exact-ID event, not the earlier ID-less event
                    .object([
                        "toolCallId": .string("tc-run-B"),
                        "toolName": .string("task"),
                        "input": .object(["agent_type": .string("research"), "description": .string("Check sources")]),
                        "output": .object(["run_id": .string("run-B"), "status": .string("completed"), "answer": .string("Result for B")]),
                    ]),
                    // Failed task with {retry: true, content: "Validation failed"} exposes error text on the card
                    .object([
                        "toolCallId": .string("tc-task-fail"),
                        "toolName": .string("task"),
                        "input": .object(["agent_type": .string("analyst"), "description": .string("Run query")]),
                        "output": .object(["retry": .bool(true), "content": .string("Validation failed")]),
                    ]),
                    // Tool result for bot-run-B must match exact-ID bot event
                    .object([
                        "toolCallId": .string("tc-bot-run-B"),
                        "toolName": .string("ask_bot"),
                        "input": .object(["bot_name": .string("Helper"), "prompt": .string("Review query")]),
                        "output": .object(["run_id": .string("bot-run-B"), "status": .string("completed"), "answer": .string("Bot answer B")]),
                    ]),
                    // Failed ask_bot with {retry: true, content: "Bot unavailable"} exposes error text on the card
                    .object([
                        "toolCallId": .string("tc-bot-fail"),
                        "toolName": .string("ask_bot"),
                        "input": .object(["bot_name": .string("Helper"), "prompt": .string("Second check")]),
                        "output": .object(["retry": .bool(true), "content": .string("Bot unavailable")]),
                    ]),
                ]),
            ]
        )

        let presentation = AssistantTurnPresentation.from(message: message)

        // Subagents: ID-less event stays separate, run-B merged with exact-ID event, failed task carries error text
        try #require(presentation.subagents.count == 3)
        #expect(presentation.subagents[0].runId == nil)
        #expect(presentation.subagents[0].answer == "Separate ID-less activity")
        #expect(presentation.subagents[1].runId == "run-B")
        #expect(presentation.subagents[1].answer == "Result for B")
        #expect(presentation.subagents[2].status == .failed)
        #expect(presentation.subagents[2].error == "Validation failed")

        // Bot calls: ID-less event stays separate, bot-run-B merged with exact-ID event, failed ask_bot carries error text
        try #require(presentation.botCalls.count == 3)
        #expect(presentation.botCalls[0].runId == nil)
        #expect(presentation.botCalls[0].answer == "Separate ID-less consultation")
        #expect(presentation.botCalls[1].runId == "bot-run-B")
        #expect(presentation.botCalls[1].answer == "Bot answer B")
        #expect(presentation.botCalls[2].status == .failed)
        #expect(presentation.botCalls[2].error == "Bot unavailable")
    }
}
