import Foundation
import KorgiCore
import os
import Testing

@Suite("Goal Mode DTOs, API Endpoints, Stream Reducer & Realtime Tests")
struct GoalModeTests {
    private static let sampleGoalJSON = """
    {
      "id": "goal-123",
      "chatId": "chat-1",
      "botId": "bot-alpha",
      "objective": "Audit dependencies and write a summary report",
      "status": "active",
      "pauseReason": null,
      "maxCostUsd": 5.0,
      "maxSteps": 200,
      "maxDurationSeconds": 3600,
      "costUsd": 0.42,
      "totalSteps": 18,
      "totalTokens": 12450,
      "runsCount": 1,
      "stagnantRuns": 0,
      "elapsedSeconds": 95,
      "summary": null,
      "lastError": null,
      "startedAt": "2026-12-03T10:00:00Z",
      "completedAt": null,
      "createdAt": "2026-12-03T10:00:00Z",
      "updatedAt": "2026-12-03T10:01:35Z"
    }
    """

    @Test("GoalStatus and GoalPauseReason decode all known values and preserve unknown fallbacks")
    func goalEnumDefensiveDecoding() throws {
        let decoder = KorgiCoding.makeDecoder()

        let knownStatuses: [(String, GoalStatus, Bool, Bool, Bool)] = [
            ("active", .active, true, true, false),
            ("waiting_input", .waitingInput, true, true, false),
            ("paused", .paused, true, false, false),
            ("completed", .completed, false, false, true),
            ("cancelled", .cancelled, false, false, true),
            ("failed", .failed, false, false, true),
        ]
        for (raw, expected, nonTerminal, activeOrWaiting, terminal) in knownStatuses {
            let decoded = try decoder.decode(GoalStatus.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded == expected)
            #expect(decoded.rawValue == raw)
            #expect(decoded.isNonTerminal == nonTerminal)
            #expect(decoded.isActiveOrWaiting == activeOrWaiting)
            #expect(decoded.isTerminal == terminal)
        }
        let unknownStatus = try decoder.decode(GoalStatus.self, from: Data("\"queued\"".utf8))
        #expect(unknownStatus == .unknown("queued"))
        #expect(unknownStatus.isNonTerminal == false)

        let budget = try decoder.decode(GoalPauseReason.self, from: Data("\"budget_reached\"".utf8))
        #expect(budget == .budgetReached)
        #expect(budget.supportsBudgetExtensionContinue == true)

        let stagnant = try decoder.decode(GoalPauseReason.self, from: Data("\"stagnant\"".utf8))
        #expect(stagnant == .stagnant)
        #expect(stagnant.supportsBudgetExtensionContinue == true)

        let userPaused = try decoder.decode(GoalPauseReason.self, from: Data("\"user_paused\"".utf8))
        #expect(userPaused == .userPaused)
        #expect(userPaused.supportsBudgetExtensionContinue == false)

        let errorReason = try decoder.decode(GoalPauseReason.self, from: Data("\"error\"".utf8))
        #expect(errorReason == .error)
        #expect(errorReason.supportsBudgetExtensionContinue == false)

        let unknownReason = try decoder.decode(GoalPauseReason.self, from: Data("\"rate_limited\"".utf8))
        #expect(unknownReason == .unknown("rate_limited"))
        #expect(unknownReason.supportsBudgetExtensionContinue == false)
    }

    @Test("GoalDetail decodes from REST JSON and normalizes data-goal prefixed id to canonical UUID")
    func goalDetailDecodingAndStreamNormalization() throws {
        let goal = try KorgiCoding.makeDecoder().decode(GoalDetail.self, from: Data(Self.sampleGoalJSON.utf8))
        #expect(goal.id == "goal-123")
        #expect(goal.chatId == "chat-1")
        #expect(goal.botId == "bot-alpha")
        #expect(goal.status == .active)
        #expect(goal.displaySegmentCount == 2) // 1 settled segment + current active segment
        #expect(abs(goal.costProgress - 0.084) < 0.001)
        #expect(abs(goal.stepProgress - 0.09) < 0.001)

        // Streamed data-goal rewrites `id` to `"goal:<uuid>"` and puts the UUID in `goalId`.
        let streamPayload = """
        {
          "id": "goal:goal-123",
          "goalId": "goal-123",
          "runId": "run-seg-2",
          "chatId": "chat-1",
          "botId": "bot-alpha",
          "objective": "Audit dependencies and write a summary report",
          "status": "paused",
          "pauseReason": "budget_reached",
          "maxCostUsd": 5.0,
          "maxSteps": 200,
          "maxDurationSeconds": 3600,
          "costUsd": 5.01,
          "totalSteps": 95,
          "totalTokens": 84000,
          "runsCount": 3,
          "stagnantRuns": 0,
          "elapsedSeconds": 420,
          "summary": null,
          "lastError": null,
          "startedAt": "2026-12-03T10:00:00Z",
          "completedAt": null,
          "createdAt": "2026-12-03T10:00:00Z",
          "updatedAt": "2026-12-03T10:07:00Z"
        }
        """
        let jsonValue = try KorgiCoding.makeDecoder().decode(JSONValue.self, from: Data(streamPayload.utf8))
        let parsed = try #require(GoalDetail.fromStreamData(jsonValue))
        #expect(parsed.id == "goal-123")
        #expect(parsed.status == .paused)
        #expect(parsed.pauseReason == .budgetReached)
        #expect(parsed.displaySegmentCount == 3)
        #expect(parsed.costProgress == 1.0)
    }

    @Test("SendMessageRequest encodes goal flag matching server schema")
    func sendMessageGoalWireKey() throws {
        let reqWithGoal = SendMessageRequest(
            message: UiMessage(id: "m-1", parts: [.text(.init(text: "Ship release"))]),
            goal: true
        )
        let data = try KorgiCoding.makeEncoder().encode(reqWithGoal)
        let raw = try KorgiCoding.makeDecoder().decode([String: JSONValue].self, from: data)
        #expect(raw["goal"]?.boolValue == true)
        #expect(raw["goalMode"] == nil)

        let reqWithoutGoal = SendMessageRequest(
            message: UiMessage(id: "m-2", parts: [.text(.init(text: "Regular msg"))])
        )
        let dataWithout = try KorgiCoding.makeEncoder().encode(reqWithoutGoal)
        let rawWithout = try KorgiCoding.makeDecoder().decode([String: JSONValue].self, from: dataWithout)
        #expect(rawWithout["goal"] == nil)
    }

    @Test("ChatStreamReducer updates StreamingTurnState.activeGoal and todos live on data-goal and data-todo")
    func streamReducerGoalAndTodos() throws {
        var state = StreamingTurnState()

        let goalChunkJSON = """
        {
          "type": "data-goal",
          "id": "goal:g-99",
          "data": {
            "id": "goal:g-99",
            "goalId": "g-99",
            "chatId": "c-1",
            "botId": null,
            "objective": "Migrate tests",
            "status": "active",
            "pauseReason": null,
            "maxCostUsd": 5.0,
            "maxSteps": 200,
            "maxDurationSeconds": 3600,
            "costUsd": 0.12,
            "totalSteps": 4,
            "totalTokens": 3000,
            "runsCount": 0,
            "stagnantRuns": 0,
            "elapsedSeconds": 12,
            "summary": null,
            "lastError": null,
            "startedAt": "2026-12-03T10:00:00Z",
            "completedAt": null,
            "createdAt": "2026-12-03T10:00:00Z",
            "updatedAt": "2026-12-03T10:00:12Z"
          }
        }
        """
        let chunk = try StreamChunk.decode(from: goalChunkJSON)
        ChatStreamReducer.reduce(&state, chunk: chunk)

        #expect(state.activeGoal?.id == "g-99")
        #expect(state.activeGoal?.status == .active)
        #expect(state.activeGoal?.totalSteps == 4)
        #expect(state.activeGoal?.displaySegmentCount == 1)

        let todoChunkJSON = """
        {
          "type": "data-todo",
          "id": "todo:c-1",
          "data": {
            "id": "todo:c-1",
            "chatId": "c-1",
            "todos": [
              {"id":"t1","content":"Scan files","status":"completed","priority":"high","position":0,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:00:05Z"},
              {"id":"t2","content":"Update suite","status":"in_progress","priority":"medium","position":1,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:00:05Z"},
              {"id":"t3","content":"Skipped step","status":"cancelled","priority":"low","position":2,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:00:05Z"}
            ]
          }
        }
        """
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: todoChunkJSON))
        #expect(state.hasReceivedTodos == true)
        let progress = GoalTodoProgress.from(todos: state.todos)
        #expect(progress.completed == 1)
        #expect(progress.inProgress == 1)
        #expect(progress.pending == 0)
        #expect(progress.totalActive == 2) // cancelled excluded
        #expect(progress.fraction == 0.5)
    }

    @Test("RealtimeEvent decodes nested server goal.updated payload into GoalDetail")
    func realtimeGoalUpdatedNestedDecoding() {
        let frame = SSEFrame(
            event: "goal.updated",
            data: "{\"goal\":\(Self.sampleGoalJSON)}"
        )
        let event = RealtimeEvent.decode(from: frame)
        if case .goalUpdated(let chatId, let goalId, let status, let goal) = event {
            #expect(chatId == "chat-1")
            #expect(goalId == "goal-123")
            #expect(status == "active")
            #expect(goal?.id == "goal-123")
            #expect(goal?.costUsd == 0.42)
            #expect(goal?.totalSteps == 18)
        } else {
            Issue.record("Expected goalUpdated event with decoded GoalDetail")
        }

        // Partial/undecodable nested goal payload still prefers canonical goalId and strips goal: prefix
        let partialNested = SSEFrame(
            event: "goal.updated",
            data: #"{"goal":{"id":"goal:g-fallback","goalId":"g-fallback","chatId":"c-2","status":"paused"}}"#
        )
        if case .goalUpdated(let chatId, let goalId, let status, let goal) = RealtimeEvent.decode(from: partialNested) {
            #expect(chatId == "c-2")
            #expect(goalId == "g-fallback")
            #expect(status == "paused")
            #expect(goal == nil)
        } else {
            Issue.record("Expected goalUpdated fallback event")
        }

        let prefixedOnly = SSEFrame(
            event: "goal.updated",
            data: #"{"goal":{"id":"goal:g-only","chatId":"c-3","status":"active"}}"#
        )
        if case .goalUpdated(let chatId, let goalId, let status, _) = RealtimeEvent.decode(from: prefixedOnly) {
            #expect(chatId == "c-3")
            #expect(goalId == "g-only")
            #expect(status == "active")
        } else {
            Issue.record("Expected goalUpdated prefixed-id strip fallback")
        }
    }

    @Test("ChatDetail and OfflineCacheStore preserve activeGoal and activeGoalStatus")
    func offlineCachePreservesGoalState() async throws {
        let now = Date(timeIntervalSince1970: 1_796_371_200)
        let goal = try KorgiCoding.makeDecoder().decode(GoalDetail.self, from: Data(Self.sampleGoalJSON.utf8))
        let detail = ChatDetail(
            id: "chat-1",
            title: "Goal Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            activeGoal: goal
        )

        let cache = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let server = try ServerURL(rawValue: "https://korgi.example.com")
        try await cache.saveChatDetail(detail, for: server)
        let loadedDetail = try await cache.loadChatDetail(id: "chat-1", for: server)
        #expect(loadedDetail?.activeGoal == goal)

        let list = ChatList(today: [
            ChatListItem(
                id: "chat-1",
                title: "Goal Chat",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                unreadNotificationCount: 0,
                activeGoalStatus: "paused"
            ),
        ])
        try await cache.saveChatList(list, for: server)
        let loadedList = try await cache.loadChatList(for: server)
        #expect(loadedList.today.first?.activeGoalStatus == "paused")
        #expect(loadedList.today.first?.activeGoalStatusEnum == .paused)
    }

    @Test("KorgiAPIClient hits all Goal REST endpoints and encodes pause, resume, cancel, and create payloads")
    func goalAPIClientEndpoints() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-goal", for: serverURL)

        let seenRequests = OSAllocatedUnfairLock<[(String, String, String?)]>(initialState: [])
        let resumeBodyLock = OSAllocatedUnfairLock<ResumeGoalRequest?>(initialState: nil)

        let session = MockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let query = request.url?.query
            seenRequests.withLock { $0.append((request.httpMethod ?? "", path, query)) }

            if request.httpMethod == "POST", path == "/api/v1/chats/chat-1/goals" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(Self.sampleGoalJSON.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/goals" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data("[\(Self.sampleGoalJSON)]".utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/goals/goal-123" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(Self.sampleGoalJSON.utf8)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-123/pause" {
                let paused = Self.sampleGoalJSON
                    .replacingOccurrences(of: "\"status\": \"active\"", with: "\"status\": \"paused\"")
                    .replacingOccurrences(of: "\"pauseReason\": null", with: "\"pauseReason\": \"user_paused\"")
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(paused.utf8)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-123/resume" {
                let bodyData = Self.readBody(request)
                let decoded = try KorgiCoding.makeDecoder().decode(ResumeGoalRequest.self, from: bodyData)
                resumeBodyLock.withLock { $0 = decoded }
                let resumed = Self.sampleGoalJSON
                    .replacingOccurrences(of: "\"maxCostUsd\": 5.0", with: "\"maxCostUsd\": 10.0")
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(resumed.utf8)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-123/cancel" {
                let cancelled = Self.sampleGoalJSON
                    .replacingOccurrences(of: "\"status\": \"active\"", with: "\"status\": \"cancelled\"")
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(cancelled.utf8)
                )
            }
            Issue.record("Unexpected request: \(request.httpMethod ?? "") \(path)")
            return (HTTPURLResponse(url: request.url!, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let http = KorgiHTTPClient(session: session, sessionStore: sessionStore, credentialStore: credentials)
        let api = KorgiAPIClient(http: http)

        let created = try await api.createGoal(chatId: "chat-1", request: CreateGoalRequest(objective: "Audit dependencies"))
        #expect(created.id == "goal-123")

        let listed = try await api.listGoals(status: .active, botId: "bot-alpha", chatId: "chat-1")
        #expect(listed.count == 1)

        let fetched = try await api.getGoal(id: "goal-123")
        #expect(fetched.id == "goal-123")

        let paused = try await api.pauseGoal(id: "goal-123")
        #expect(paused.status == .paused)
        #expect(paused.pauseReason == .userPaused)

        let resumed = try await api.resumeGoal(id: "goal-123", request: ResumeGoalRequest(extendBudget: true))
        #expect(resumed.status == .active)
        #expect(resumed.maxCostUsd == 10.0)
        #expect(resumeBodyLock.withLock { $0?.extendBudget } == true)

        let cancelled = try await api.cancelGoal(id: "goal-123")
        #expect(cancelled.status == .cancelled)

        let paths = seenRequests.withLock { $0 }
        #expect(paths.contains { $0.0 == "GET" && $0.1 == "/api/v1/goals" && ($0.2?.contains("status=active") ?? false) })
    }

    @Test("KorgiStreamClient.sendMessage reads x-goal-id header and streams data-goal chunks")
    func streamClientCapturesGoalIdHeader() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-stream", for: serverURL)

        let session = MockURLProtocol.makeSession { request in
            let sse = """
            data: {"type":"data-goal","id":"goal:goal-123","data":\(Self.sampleGoalJSON.replacingOccurrences(of: "\n", with: ""))}

            data: {"type":"finish","finishReason":"stop"}

            data: [DONE]

            """
            return (
                HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: [
                        "Content-Type": "text/event-stream",
                        "x-stream-id": "run-1",
                        "x-goal-id": "goal-123",
                    ]
                )!,
                Data(sse.utf8)
            )
        }

        let http = KorgiHTTPClient(session: session, sessionStore: sessionStore, credentialStore: credentials)
        let streamClient = KorgiStreamClient(
            streamSession: session,
            httpClient: http,
            sessionStore: sessionStore,
            credentialStore: credentials
        )

        let connection = try await streamClient.sendMessage(
            chatId: "chat-1",
            request: SendMessageRequest(
                message: UiMessage(id: "m-1", parts: [.text(.init(text: "Complete audit"))]),
                goal: true
            )
        )
        #expect(connection.metadata.goalId == "goal-123")
        #expect(connection.metadata.runId == "run-1")

        var reducerState = StreamingTurnState()
        for try await chunk in connection.chunks {
            ChatStreamReducer.reduce(&reducerState, chunk: chunk)
        }
        #expect(reducerState.activeGoal?.id == "goal-123")
        #expect(reducerState.activeGoal?.costUsd == 0.42)
    }

    private static func readBody(_ request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return Data() }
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
