import Foundation
import KorgiCore
import Testing

@Suite("Human-in-the-Loop Questions, Permissions & Answers Tests")
struct HumanInTheLoopTests {
    // MARK: - Question Payload Parsing & Draft Semantics

    @Test("QuestionRequestPayload parses multi-question payloads with options, descriptions, and single/multi-select")
    func parsesMultiQuestionPayload() throws {
        let payload: [String: JSONValue] = [
            "questions": .array([
                .object([
                    "header": "Database",
                    "question": "Which database should we use?",
                    "options": .array([
                        .object(["label": "PostgreSQL", "description": "Relational SQL database"]),
                        .object(["label": "SQLite", "description": "Embedded file database"]),
                    ]),
                    "multiple": false,
                ]),
                .object([
                    "header": "Add-ons",
                    "question": "Which add-ons do you want?",
                    "options": .array([
                        .object(["label": "Auth"]),
                        .object(["label": "Metrics"]),
                        .object(["label": "Caching"]),
                    ]),
                    "multiple": true,
                ]),
            ]),
        ]

        let parsed = QuestionRequestPayload.parse(from: payload)
        #expect(parsed.isMultiQuestion)
        try #require(parsed.questions.count == 2)
        #expect(parsed.questions[0].header == "Database")
        #expect(parsed.questions[0].question == "Which database should we use?")
        #expect(parsed.questions[0].multiple == false)
        #expect(parsed.questions[0].hasOptionDescriptions)
        try #require(parsed.questions[0].options.count == 2)
        #expect(parsed.questions[0].options[0].description == "Relational SQL database")

        #expect(parsed.questions[1].header == "Add-ons")
        #expect(parsed.questions[1].multiple == true)
        #expect(!parsed.questions[1].hasOptionDescriptions)
        #expect(parsed.questions[1].options.map(\.label) == ["Auth", "Metrics", "Caching"])
    }

    @Test("QuestionRequestPayload falls back cleanly on single-question flat payloads")
    func parsesFlatSingleQuestionFallback() throws {
        let payload: [String: JSONValue] = [
            "prompt": "Pick a deployment region",
            "options": .array([.string("eu-central"), .string("us-east")]),
        ]

        let parsed = QuestionRequestPayload.parse(from: payload)
        #expect(!parsed.isMultiQuestion)
        try #require(parsed.questions.count == 1)
        #expect(parsed.questions[0].question == "Pick a deployment region")
        #expect(parsed.questions[0].options.map(\.label) == ["eu-central", "us-east"])
    }

    @Test("QuestionAnswerDraft enforces single-select exclusivity, multi-select + custom text, and full completion")
    func questionAnswerDraftSemantics() throws {
        let payload = QuestionRequestPayload(
            questions: [
                QuestionPrompt(
                    index: 0,
                    question: "Database?",
                    header: "DB",
                    options: [QuestionOption(label: "PostgreSQL"), QuestionOption(label: "SQLite")],
                    multiple: false
                ),
                QuestionPrompt(
                    index: 1,
                    question: "Features?",
                    options: [QuestionOption(label: "Auth"), QuestionOption(label: "Metrics")],
                    multiple: true
                ),
            ]
        )

        var draft = QuestionAnswerDraft(payload: payload)
        #expect(!draft.isComplete)
        #expect(draft.buildAnswerJSON() == nil)

        // Single-select chip selection
        draft.toggleOption("PostgreSQL", forQuestionAt: 0)
        #expect(draft.isOptionSelected("PostgreSQL", forQuestionAt: 0))
        #expect(draft.answeredQuestionCount == 1)
        #expect(!draft.isComplete)

        // Typing custom text on single-select clears chip selection so multiplicity is preserved
        draft.setCustomText("DuckDB", forQuestionAt: 0)
        #expect(!draft.isOptionSelected("PostgreSQL", forQuestionAt: 0))
        #expect(draft.resolvedAnswerMatrix().first == ["DuckDB"])

        // Selecting chip again clears custom text on single-select
        draft.toggleOption("PostgreSQL", forQuestionAt: 0)
        #expect(draft.answers.first?.customText.isEmpty == true)
        #expect(draft.resolvedAnswerMatrix().first == ["PostgreSQL"])

        // Multi-select combines chips + custom text without duplicates
        draft.toggleOption("Auth", forQuestionAt: 1)
        draft.toggleOption("Metrics", forQuestionAt: 1)
        draft.setCustomText("Tracing", forQuestionAt: 1)
        #expect(draft.isComplete)
        #expect(draft.answeredQuestionCount == 2)

        let json = draft.buildAnswerJSON()
        #expect(
            json == .array([
                .array([.string("PostgreSQL")]),
                .array([.string("Auth"), .string("Metrics"), .string("Tracing")]),
            ])
        )

        let summary = draft.summaryEntries()
        try #require(summary.count == 2)
        #expect(summary[0].question == "DB")
        #expect(summary[0].answer == "PostgreSQL")
        #expect(summary[1].answer == "Auth, Metrics, Tracing")
    }

    // MARK: - Permission Payload Parsing & Decision Encoding

    @Test("PermissionRequestPayload extracts toolName, reason, and pretty-printed arguments")
    func parsesPermissionPayload() {
        let request = PendingRunRequest(
            id: "req-perm-1",
            runId: "run-mcp-cutoff",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-mcp-1",
            toolName: "mcp__github__create_issue",
            payload: [
                "toolName": "mcp__github__create_issue",
                "toolCallId": "tc-mcp-1",
                "reason": "interrupted_mcp_tool_call",
                "args": .object([
                    "repo": "korgisi/korgi",
                    "title": "Fix timeout",
                ]),
            ],
            createdAt: Date()
        )

        let parsed = PermissionRequestPayload.parse(from: request)
        #expect(parsed.toolName == "mcp__github__create_issue")
        #expect(parsed.toolCallId == "tc-mcp-1")
        #expect(parsed.isInterruptedMCPToolCall)
        #expect(parsed.hasArguments)
        #expect(parsed.formattedArgumentsJSON?.contains("\"title\" : \"Fix timeout\"") == true)
        #expect(parsed.formattedArgumentsJSON?.contains("\"repo\" : \"korgisi/korgi\"") == true)

        #expect(PermissionDecision.allow.answerJSON == .object(["decision": "allow", "approved": true]))
        #expect(PermissionDecision.deny.answerJSON == .object(["decision": "deny", "approved": false]))
    }

    @Test("PendingRunRequest.fromStreamDataEvent synthesizes live requests from data-question and data-permission")
    func synthesizesFromStreamEvents() throws {
        var state = StreamingTurnState()
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-question","id":"req-q1","data":{"id":"req-q1","requestId":"req-q1","runId":"run-1","toolCallId":"tc-1","toolName":"question","questions":[{"question":"Which region?","options":[{"label":"EU"},{"label":"US"}]}]}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-permission","id":"req-p1","data":{"id":"req-p1","requestId":"req-p1","runId":"run-1","toolCallId":"tc-2","toolName":"mcp__linear__create_issue","reason":"interrupted_mcp_tool_call","args":{"title":"Bug"}}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-run-status","data":{"runId":"run-1","status":"waiting_input"}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(from: #"{"type":"finish","finishReason":"stop"}"#)
        )

        #expect(state.runStatus == .waitingInput)
        try #require(state.pendingQuestions.count == 1)
        try #require(state.pendingPermissions.count == 1)

        let qReq = try #require(PendingRunRequest.fromStreamDataEvent(state.pendingQuestions[0], fallbackRunId: state.runId))
        #expect(qReq.id == "req-q1")
        #expect(qReq.runId == "run-1")
        #expect(qReq.kind == .question)
        #expect(qReq.status == .pending)
        #expect(QuestionRequestPayload.parse(from: qReq.payload).questions.first?.question == "Which region?")

        let pReq = try #require(PendingRunRequest.fromStreamDataEvent(state.pendingPermissions[0], fallbackRunId: state.runId))
        #expect(pReq.id == "req-p1")
        #expect(pReq.kind == .permission)
        #expect(pReq.toolName == "mcp__linear__create_issue")
        #expect(PermissionRequestPayload.parse(from: pReq).isInterruptedMCPToolCall)
    }

    // MARK: - Stream Client POST /api/v1/runs/{id}/answers

    @Test("KorgiStreamClient.answerRunRequest posts RunAnswerRequest and streams resumed SSE chunks")
    func answerRunRequestStreamsResumedTurn() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore()
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credentialStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credentialStore.saveSessionToken("tok-hitl", for: serverURL)

        let sseBody = """
        data: {"type":"tool-output-available","toolCallId":"tc-q1","output":"The user answered: PostgreSQL"}

        data: {"type":"text-start","id":"t1"}

        data: {"type":"text-delta","id":"t1","delta":"Using PostgreSQL."}

        data: {"type":"text-end","id":"t1"}

        data: {"type":"data-run-status","data":{"runId":"run-hitl-1","status":"completed","stopReason":"end_turn"}}

        data: {"type":"finish","finishReason":"stop"}

        data: [DONE]

        """

        let session = MockURLProtocol.makeSession { request in
            #expect(request.httpMethod == "POST")
            #expect(request.url?.path == "/api/v1/runs/run-hitl-1/answers")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok-hitl")
            #expect(request.value(forHTTPHeaderField: "Accept") == "text/event-stream")

            let bodyData = Self.readBody(from: request)
            let decoded = try KorgiCoding.makeDecoder().decode(RunAnswerRequest.self, from: bodyData)
            #expect(decoded.requestId == "req-1")
            #expect(decoded.answer == .array([.array([.string("PostgreSQL")])]))

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: [
                    "Content-Type": "text/event-stream",
                    "x-stream-id": "run-hitl-1",
                ]
            )!
            return (response, Data(sseBody.utf8))
        }

        let httpClient = KorgiHTTPClient(
            session: session,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )
        let streamClient = KorgiStreamClient(
            streamSession: session,
            httpClient: httpClient,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        let connection = try await streamClient.answerRunRequest(
            runId: "run-hitl-1",
            request: RunAnswerRequest(
                requestId: "req-1",
                answer: .array([.array([.string("PostgreSQL")])])
            )
        )
        #expect(connection.metadata.runId == "run-hitl-1")
        #expect(connection.metadata.effectiveRunId == "run-hitl-1")

        var turn = StreamingTurnState(runId: "run-hitl-1")
        for try await chunk in connection.chunks {
            ChatStreamReducer.reduce(&turn, chunk: chunk)
        }
        #expect(turn.combinedText == "Using PostgreSQL.")
        #expect(turn.runStatus == .completed)
        #expect(turn.stopReason == "end_turn")
    }

    @Test("KorgiStreamClient.answerRunRequest surfaces activeRunId when sibling requests remain and decodes 409 conflict")
    func answerRunRequestPartialAndConflict() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore()
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credentialStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credentialStore.saveSessionToken("tok-hitl", for: serverURL)

        let session = MockURLProtocol.makeSession { request in
            let bodyData = Self.readBody(from: request)
            let decoded = try KorgiCoding.makeDecoder().decode(RunAnswerRequest.self, from: bodyData)

            if decoded.requestId == "req-first" {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: [
                        "Content-Type": "text/event-stream",
                        "x-active-run-id": "run-two-q",
                    ]
                )!
                return (response, Data("data: [DONE]\n\n".utf8))
            }

            let errorBody = #"{"error":{"code":"conflict","message":"Request is already answered"}}"#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 409,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(errorBody.utf8))
        }

        let httpClient = KorgiHTTPClient(
            session: session,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )
        let streamClient = KorgiStreamClient(
            streamSession: session,
            httpClient: httpClient,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        let partial = try await streamClient.answerRunRequest(
            runId: "run-two-q",
            request: RunAnswerRequest(requestId: "req-first", answer: .string("One"))
        )
        #expect(partial.metadata.runId == nil)
        #expect(partial.metadata.activeRunId == "run-two-q")
        var chunkCount = 0
        for try await _ in partial.chunks {
            chunkCount += 1
        }
        #expect(chunkCount == 0)

        do {
            _ = try await streamClient.answerRunRequest(
                runId: "run-two-q",
                request: RunAnswerRequest(requestId: "req-already-done", answer: .string("Two"))
            )
            Issue.record("Expected 409 conflict error")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }
    }

    // MARK: - Persistence Across App Relaunch

    @Test("OfflineCacheStore preserves pending question and permission requests while stripping signed URLs")
    func offlineCachePersistsPendingRequestsSafely() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let store = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let now = Date(timeIntervalSince1970: 1_796_370_800)

        let detail = ChatDetail(
            id: "chat-hitl",
            title: "Deploy Backend",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            pendingRequests: [
                PendingRunRequest(
                    id: "req-q1",
                    runId: "run-1",
                    kind: .question,
                    status: .pending,
                    toolCallId: "tc-1",
                    toolName: "question",
                    payload: [
                        "questions": .array([
                            .object([
                                "question": "Pick region",
                                "options": .array([.object(["label": "EU"]), .object(["label": "US"])]),
                            ]),
                        ]),
                    ],
                    createdAt: now
                ),
                PendingRunRequest(
                    id: "req-p1",
                    runId: "run-1",
                    kind: .permission,
                    status: .pending,
                    toolCallId: "tc-2",
                    toolName: "mcp__github__create_issue",
                    payload: [
                        "args": .object([
                            "title": "Fix bug",
                            "signedUrl": "https://s3.example.com/file?X-Amz-Signature=secret",
                        ]),
                        "reason": "interrupted_mcp_tool_call",
                    ],
                    createdAt: now.addingTimeInterval(1)
                ),
            ]
        )

        let saved = try await store.saveChatDetail(detail, for: serverURL)
        #expect(saved)

        let loaded = try #require(try await store.loadChatDetail(id: "chat-hitl", for: serverURL))
        try #require(loaded.pendingRequests.count == 2)
        #expect(loaded.pendingRequests[0].kind == .question)
        let parsedFirstQuestion = QuestionRequestPayload.parse(from: loaded.pendingRequests[0].payload)
        try #require(parsedFirstQuestion.questions.count == 1)
        #expect(parsedFirstQuestion.questions[0].question == "Pick region")
        #expect(loaded.pendingRequests[1].kind == .permission)
        #expect(loaded.pendingRequests[1].payload["args"]?["title"]?.stringValue == "Fix bug")
        #expect(loaded.pendingRequests[1].payload["args"]?["signedUrl"] == nil)
    }

    @Test("ReconstructedRequestAnswer parses stored permission, question matrix, and chat reply answers while ignoring OpenUI forms")
    func reconstructsStoredAnswersInCore() throws {
        let now = Date(timeIntervalSince1970: 1_796_370_900)
        let perm = PendingRunRequest(
            id: "req-p",
            runId: "run-1",
            kind: .permission,
            status: .answered,
            toolCallId: "tc-p",
            toolName: "mcp_deploy",
            payload: ["toolName": .string("mcp_deploy")],
            answer: ["decision": .string("allow"), "approved": .bool(true)],
            createdAt: now
        )
        #expect(ReconstructedRequestAnswer.parse(from: perm)?.permissionDecision == .allow)

        let question = PendingRunRequest(
            id: "req-q",
            runId: "run-1",
            kind: .question,
            status: .answered,
            toolCallId: "tc-q",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object(["header": .string("Region"), "question": .string("Which region?")]),
                ]),
            ],
            answer: ["via": .string("answer"), "answers": .array([.array([.string("eu-central-1")])])],
            createdAt: now
        )
        #expect(
            ReconstructedRequestAnswer.parse(from: question)?.entries
                == [ReconstructedRequestAnswer.Entry(question: "Region", answer: "eu-central-1")]
        )

        let chatReply = PendingRunRequest(
            id: "req-reply",
            runId: "run-1",
            kind: .question,
            status: .answered,
            toolCallId: "tc-reply",
            toolName: "question",
            payload: ["questions": .array([.object(["question": .string("Proceed?")])])],
            answer: ["via": .string("message"), "text": .string("Go ahead")],
            createdAt: now
        )
        #expect(ReconstructedRequestAnswer.parse(from: chatReply)?.repliedInChatText == "Go ahead")

        let openUI = PendingRunRequest(
            id: "req-ui",
            runId: "run-1",
            kind: .question,
            status: .answered,
            toolCallId: "tc-ui",
            toolName: "ui_prompt",
            payload: ["ui": .string("root = Stack([])")],
            answer: ["button": .string("Go")],
            createdAt: now
        )
        #expect(ReconstructedRequestAnswer.parse(from: openUI) == nil)
    }

    @Test("PermissionDecision encodes trust scopes and PermissionRequestPayload parses MCP metadata")
    func permissionScopedEncodingAndMcpPayloadParsing() throws {
        #expect(
            PermissionDecision.allow.answerJSON(scope: .once)
                == .object(["decision": .string("allow"), "approved": .bool(true)])
        )
        #expect(
            PermissionDecision.allow.answerJSON(scope: .bot)
                == .object([
                    "decision": .string("allow"),
                    "approved": .bool(true),
                    "scope": .string("bot"),
                ])
        )
        #expect(
            PermissionDecision.deny.answerJSON(scope: .server)
                == .object(["decision": .string("deny"), "approved": .bool(false)])
        )

        let req = PendingRunRequest(
            id: "req-mcp",
            runId: "run-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-1",
            toolName: "mcp__linear__delete_issue",
            payload: [
                "toolName": .string("mcp__linear__delete_issue"),
                "rawToolName": .string("delete_issue"),
                "serverSlug": .string("linear"),
                "serverId": .string("srv-linear"),
                "serverName": .string("Linear"),
                "reason": .string("mcp_tool_approval"),
                "destructiveHint": .bool(true),
                "args": .object(["id": .string("ISS-9")]),
            ],
            createdAt: Date(timeIntervalSince1970: 1_796_370_800)
        )
        let parsed = PermissionRequestPayload.parse(from: req)
        #expect(parsed.isMcpToolApproval)
        #expect(parsed.destructiveHint)
        #expect(parsed.serverId == "srv-linear")
        #expect(parsed.displayServerLabel == "Linear")
        #expect(parsed.displayToolLabel == "delete_issue")
        #expect(parsed.hasArguments)

        // Bubbled child approval metadata parses cleanly without leaking into fallback arguments.
        let bubbled = PendingRunRequest(
            id: "req-child-mcp",
            runId: "run-parent-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-ask-bot",
            toolName: "mcp__linear__create_issue",
            payload: [
                "toolName": .string("mcp__linear__create_issue"),
                "rawToolName": .string("create_issue"),
                "serverSlug": .string("linear"),
                "serverId": .string("srv-linear"),
                "serverName": .string("Linear"),
                "childToolCallId": .string("tc-inner"),
                "reason": .string("mcp_tool_approval"),
                "delegatedBy": .string("bot_consult"),
                "botId": .string("bot-pm"),
                "botName": .string("PM Bot"),
            ],
            createdAt: Date(timeIntervalSince1970: 1_796_370_800)
        )
        let parsedBubbled = PermissionRequestPayload.parse(from: bubbled)
        #expect(parsedBubbled.isDelegatedByBotConsult)
        #expect(!parsedBubbled.isDelegatedBySubagent)
        #expect(parsedBubbled.botId == "bot-pm")
        #expect(parsedBubbled.botName == "PM Bot")
        #expect(!parsedBubbled.hasArguments)
    }

    @Test("KorgiStreamClient maps 429 Retry-After header and structured concurrency_limit details")
    func streamClientMaps429RetryAfterAndConcurrencyDetails() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore()
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credentialStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credentialStore.saveSessionToken("tok-429", for: serverURL)

        let session = MockURLProtocol.makeSession { request in
            if request.url?.path.contains("c-concurrency") == true {
                let body = #"{"error":{"code":"rate_limited","message":"Too many concurrent runs","details":{"reason":"concurrency_limit"}}}"#
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 429,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (response, Data(body.utf8))
            } else {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 429,
                    httpVersion: nil,
                    headerFields: ["Retry-After": "17"]
                )!
                return (response, Data("rate limited".utf8))
            }
        }
        let httpClient = KorgiHTTPClient(
            session: session,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )
        let client = KorgiStreamClient(
            streamSession: session,
            httpClient: httpClient,
            sessionStore: sessionStore,
            credentialStore: credentialStore
        )

        do {
            _ = try await client.answerRunRequest(
                runId: "c-concurrency",
                request: RunAnswerRequest(requestId: "req-1", answer: .string("allow"))
            )
            Issue.record("Expected concurrency 429 error")
        } catch let error {
            guard case .rateLimited(let retry, let body) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(retry == nil)
            #expect(body.isConcurrencyLimit)
        }

        do {
            _ = try await client.answerRunRequest(
                runId: "c-header",
                request: RunAnswerRequest(requestId: "req-1", answer: .string("allow"))
            )
            Issue.record("Expected bare 429 error")
        } catch let error {
            guard case .rateLimited(let retry, let body) = error else {
                Issue.record("Unexpected error: \(error)")
                return
            }
            #expect(retry == 17)
            #expect(!body.isConcurrencyLimit)
        }
    }

    @Test("PermissionScopePolicy isolates bot-scoped sibling approvals and incognito scopes")
    func permissionScopePolicyRules() {
        let now = Date(timeIntervalSince1970: 1_796_370_800)
        let reqBotA1 = PendingRunRequest(
            id: "req-a1",
            runId: "run-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-a1",
            toolName: "mcp__linear__create_issue",
            payload: [
                "reason": .string("mcp_tool_approval"),
                "serverId": .string("srv-linear"),
                "botId": .string("bot-a"),
                "botName": .string("Ops"),
            ],
            createdAt: now
        )
        let reqBotA2 = PendingRunRequest(
            id: "req-a2",
            runId: "run-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-a2",
            toolName: "mcp__linear__create_issue",
            payload: [
                "reason": .string("mcp_tool_approval"),
                "serverId": .string("srv-linear"),
                "botId": .string("bot-a"),
                "botName": .string("Ops"),
            ],
            createdAt: now
        )
        let reqBotB = PendingRunRequest(
            id: "req-b",
            runId: "run-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-b",
            toolName: "mcp__linear__create_issue",
            payload: [
                "reason": .string("mcp_tool_approval"),
                "serverId": .string("srv-linear"),
                "botId": .string("bot-b"),
                "botName": .string("Finance"),
            ],
            createdAt: now
        )
        let parsedConsult = PermissionRequestPayload.parse(from: reqBotA1)

        // Regular chat with consulted bot offers [.bot, .chat, .server]; incognito offers only [.chat].
        #expect(
            PermissionScopePolicy.menuScopes(
                payload: parsedConsult,
                isBotChat: false,
                isIncognito: false
            ) == [.bot, .chat, .server]
        )
        #expect(
            PermissionScopePolicy.menuScopes(
                payload: parsedConsult,
                isBotChat: false,
                isIncognito: true
            ) == [.chat]
        )
        #expect(
            PermissionScopePolicy.menuScopes(
                payload: parsedConsult,
                isBotChat: true,
                isIncognito: false
            ) == [.bot, .server]
        )

        // Bot-scoped approval auto-approves same-bot siblings, NEVER a different bot's sibling.
        #expect(
            PermissionScopePolicy.shouldAutoApproveSibling(
                reqBotA2,
                afterApproving: reqBotA1,
                runId: "run-1",
                scope: .bot,
                activeChatBotId: nil
            )
        )
        #expect(
            !PermissionScopePolicy.shouldAutoApproveSibling(
                reqBotB,
                afterApproving: reqBotA1,
                runId: "run-1",
                scope: .bot,
                activeChatBotId: nil
            )
        )

        // Chat-scoped approval in the same regular chat covers both siblings on that server.
        #expect(
            PermissionScopePolicy.shouldAutoApproveSibling(
                reqBotB,
                afterApproving: reqBotA1,
                runId: "run-1",
                scope: .chat,
                activeChatBotId: nil
            )
        )

        // Drift metadata key `observedReadOnlyHint` is excluded from fallback arguments.
        let driftReq = PendingRunRequest(
            id: "req-drift",
            runId: "run-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-d",
            toolName: "mcp__ext__inspect",
            payload: [
                "reason": .string("mcp_tool_schema_drift"),
                "observedHash": .string("abc"),
                "observedReadOnlyHint": .bool(true),
            ],
            createdAt: now
        )
        #expect(!PermissionRequestPayload.parse(from: driftReq).hasArguments)
    }

    private static func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 4096
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: bufferSize)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }
}
