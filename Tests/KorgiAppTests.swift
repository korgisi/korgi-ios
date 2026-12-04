import Foundation
import KorgiCore
import KorgiPersistence
import os
import SwiftUI
import Testing
@testable import Korgi

@Suite("Korgi iOS App Target Configuration Tests")
struct KorgiAppTests {
    @Test("App Info.plist configures ATS local networking, korgi URL scheme, and en/ru localizations")
    func infoPlistSecurityAndSchemes() throws {
        let bundle = Bundle.main
        if let ats = bundle.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any] {
            #expect(ats["NSAllowsArbitraryLoads"] as? Bool == false)
            #expect(ats["NSAllowsLocalNetworking"] as? Bool == true)
        }
        if let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
            let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            #expect(schemes.contains(AppConstants.urlScheme))
        }
        #expect((bundle.object(forInfoDictionaryKey: "KorgiAPSEnvironment") as? String) != nil)
        #expect(AppConstants.resolvedAPSEnvironment(bundle: bundle) == .sandbox)
        if let localizations = bundle.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String] {
            #expect(localizations.contains("en"))
            #expect(localizations.contains("ru"))
        }
    }

    @Test("Localizable.xcstrings compiles en and ru bundles with matching translations")
    func compiledLocalizationBundles() throws {
        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let ruPath = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let enBundle = try #require(Bundle(path: enPath))
        let ruBundle = try #require(Bundle(path: ruPath))

        #expect(enBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Settings")
        #expect(ruBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Настройки")
        #expect(enBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Start chat")
        #expect(ruBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Начать чат")
        #expect(enBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Notifications")
        #expect(ruBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Уведомления")
        #expect(enBundle.localizedString(forKey: "settings.row.goal_limits", value: nil, table: nil) == "Goal & Run Limits")
        #expect(ruBundle.localizedString(forKey: "settings.row.goal_limits", value: nil, table: nil) == "Лимиты целей и запусков")
        #expect(enBundle.localizedString(forKey: "settings.row.change_password", value: nil, table: nil) == "Change Password")
        #expect(ruBundle.localizedString(forKey: "settings.row.change_password", value: nil, table: nil) == "Сменить пароль")
        #expect(enBundle.localizedString(forKey: "chat.hitl.submit_answer", value: nil, table: nil) == "Submit Answer")
        #expect(ruBundle.localizedString(forKey: "chat.hitl.submit_answer", value: nil, table: nil) == "Отправить ответ")
        #expect(enBundle.localizedString(forKey: "chat.hitl.permission.allow", value: nil, table: nil) == "Allow")
        #expect(ruBundle.localizedString(forKey: "chat.hitl.permission.allow", value: nil, table: nil) == "Разрешить")
        #expect(enBundle.localizedString(forKey: "chat.hitl.permission.deny", value: nil, table: nil) == "Deny")
        #expect(ruBundle.localizedString(forKey: "chat.hitl.permission.deny", value: nil, table: nil) == "Отклонить")
        #expect(enBundle.localizedString(forKey: "chat.composer.placeholder_waiting_input", value: nil, table: nil) == "Reply in chat instead…")
        #expect(ruBundle.localizedString(forKey: "chat.composer.placeholder_waiting_input", value: nil, table: nil) == "Ответить сообщением в чат…")
        #expect(enBundle.localizedString(forKey: "bots.title", value: nil, table: nil) == "Korgi Bots")
        #expect(ruBundle.localizedString(forKey: "bots.title", value: nil, table: nil) == "Боты Korgi")
        #expect(enBundle.localizedString(forKey: "bots.model.server_default", value: nil, table: nil) == "Server default")
        #expect(ruBundle.localizedString(forKey: "bots.model.server_default", value: nil, table: nil) == "По умолчанию сервера")
        #expect(enBundle.localizedString(forKey: "bots.editor.create_title", value: nil, table: nil) == "Create Korgi Bot")
        #expect(ruBundle.localizedString(forKey: "bots.editor.create_title", value: nil, table: nil) == "Создать бота Korgi")
        #expect(enBundle.localizedString(forKey: "bots.action.manage_memory", value: nil, table: nil) == "Manage memory")
        #expect(ruBundle.localizedString(forKey: "bots.action.manage_memory", value: nil, table: nil) == "Память бота")
    }

    @Test("KorgiLocalization switches NSLocalizedString live between English and Russian")
    @MainActor
    func liveLocalizationSwitching() {
        defer { KorgiLocalization.resetToSystem() }

        KorgiLocalization.setLanguage(.english)
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Settings")
        #expect(Korgi.NSLocalizedString("settings.row.usage", comment: "") == "Usage")

        KorgiLocalization.setLanguage(.russian)
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Настройки")
        #expect(Korgi.NSLocalizedString("settings.row.usage", comment: "") == "Использование")
    }

    @Test("AppSessionController persists appearance, language, and preferred default model")
    @MainActor
    func controllerPreferencesPersistence() throws {
        defer { KorgiLocalization.resetToSystem() }
        let suiteName = "si.korgi.apptests.prefs.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = UserDefaultsServerSessionStore(userDefaults: defaults)
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let prefsStore = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )

        let controller = AppSessionController(
            sessionStore: sessionStore,
            preferencesStore: prefsStore,
            credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
            offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        )

        controller.setAppearance(.dark)
        controller.setLanguage(.russian)
        controller.setPreferredDefaultModel("anthropic/claude-sonnet-4")

        #expect(controller.appAppearance == .dark)
        #expect(controller.appLanguage == .russian)
        #expect(controller.preferredDefaultModelId == "anthropic/claude-sonnet-4")
        #expect(controller.effectiveDefaultModelId == "anthropic/claude-sonnet-4")
        #expect(Korgi.NSLocalizedString("settings.title", comment: "") == "Настройки")

        let reloaded = AppSessionController(
            sessionStore: UserDefaultsServerSessionStore(userDefaults: defaults),
            preferencesStore: UserDefaultsAppPreferencesStore(
                userDefaults: defaults,
                fallbackLanguageProvider: { .english }
            ),
            credentialStore: CredentialStore(keychain: InMemoryKeychainStore()),
            offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        )
        #expect(reloaded.appAppearance == .dark)
        #expect(reloaded.appLanguage == .russian)
        #expect(reloaded.preferredDefaultModelId == "anthropic/claude-sonnet-4")
    }

    @Test("SwiftData offline cache initializes on iOS")
    func swiftDataStoreInitializes() async throws {
        let store = try SwiftDataOfflineCacheBackend.makeStore(inMemory: true)
        let server = try ServerURL(rawValue: "https://korgi.example.com")
        let empty = try await store.loadChatList(for: server)
        #expect(empty.pinned.isEmpty)
        #expect(empty.today.isEmpty)
    }

    @Test("ChatScrollMetrics detects overflow and bottom proximity accurately with safeAreaInsets")
    @MainActor
    func chatScrollMetricsSafeAreaInsets() throws {
        guard #available(iOS 18.0, *) else { return }

        // Real iOS ScrollGeometry shape when safeAreaInset(top/bottom) are active:
        // containerSize is the unobscured viewport height (already excluding contentInsets),
        // and contentOffset.y starts at -contentInsets.top.
        let insets = EdgeInsets(top: 134, leading: 0, bottom: 120, trailing: 0)
        let viewport = CGSize(width: 390, height: 590)

        // Short chat: content shorter than unobscured viewport.
        let shortChat = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 220),
            contentInsets: insets,
            containerSize: viewport
        )
        let shortMetrics = ChatScrollMetrics.make(from: shortChat)
        #expect(shortMetrics.isOverflowing == false)
        #expect(shortMetrics.isNearBottom == true)
        #expect(shortMetrics.needsBottomSnap == false)

        // Long chat at the very top.
        let longAtTop = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let topMetrics = ChatScrollMetrics.make(from: longAtTop)
        #expect(topMetrics.isOverflowing == true)
        #expect(topMetrics.isNearBottom == false)
        #expect(topMetrics.needsBottomSnap == true)

        // Long chat scrolled all the way to the bottom:
        // maxScrolledY = 1412 - 590 = 822 => contentOffset.y = 822 - 134 = 688.
        let longAtBottom = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 688),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let bottomMetrics = ChatScrollMetrics.make(from: longAtBottom)
        #expect(bottomMetrics.isOverflowing == true)
        #expect(bottomMetrics.isNearBottom == true)
        #expect(bottomMetrics.needsBottomSnap == false)

        // Long chat scrolled up by 100pt from bottom.
        let longScrolledUp = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 588),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let scrolledUpMetrics = ChatScrollMetrics.make(from: longScrolledUp)
        #expect(scrolledUpMetrics.isOverflowing == true)
        #expect(scrolledUpMetrics.isNearBottom == false)
        #expect(scrolledUpMetrics.needsBottomSnap == true)
    }

    // MARK: - Human-in-the-Loop ChatViewModel Tests

    @Test("Multi-question card submits structured matrix answer, renders answered state, resumes streaming, and clears waiting badge")
    @MainActor
    func multiQuestionAnswerAndResume() async throws {
        let now = Date(timeIntervalSince1970: 1_796_371_000)
        let pendingRequest = PendingRunRequest(
            id: "req-multi-1",
            runId: "run-hitl-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q1",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object([
                        "header": "Database",
                        "question": "Which database?",
                        "options": .array([.object(["label": "PostgreSQL"]), .object(["label": "SQLite"])]),
                        "multiple": false,
                    ]),
                    .object([
                        "header": "Add-ons",
                        "question": "Which add-ons?",
                        "options": .array([.object(["label": "Auth"]), .object(["label": "Metrics"])]),
                        "multiple": true,
                    ]),
                ]),
            ],
            createdAt: now
        )

        let submittedBodyLock = OSAllocatedUnfairLock<RunAnswerRequest?>(initialState: nil)
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-hitl-1/answers" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    RunAnswerRequest.self,
                    from: Self.readRequestBody(request)
                )
                submittedBodyLock.withLock { $0 = decoded }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Configured PostgreSQL with Auth and Metrics."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"data-run-status","data":{"runId":"run-hitl-1","status":"completed","stopReason":"end_turn"}}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-hitl-1"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-1" {
                let completedDetail = ChatDetail(
                    id: "chat-1",
                    title: "Backend Setup",
                    modelId: "anthropic/claude-sonnet-4",
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(5),
                    messages: [
                        ChatMessage(
                            id: "m-asst-1",
                            role: .assistant,
                            parts: [.text(.init(text: "Configured PostgreSQL with Auth and Metrics."))],
                            runId: "run-hitl-1",
                            createdAt: now.addingTimeInterval(5)
                        ),
                    ],
                    pendingRequests: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(completedDetail)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        controller.cachedChatList = ChatList(
            today: [
                ChatListItem(
                    id: "chat-1",
                    title: "Backend Setup",
                    modelId: "anthropic/claude-sonnet-4",
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    unreadNotificationCount: 0,
                    waitingRunId: "run-hitl-1"
                ),
            ]
        )

        let initialDetail = ChatDetail(
            id: "chat-1",
            title: "Backend Setup",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            pendingRequests: [pendingRequest]
        )
        let viewModel = ChatViewModel(controller: controller, initialDetail: initialDetail)
        defer { viewModel.resetForNewChat() }

        #expect(viewModel.waitingInputRunId == "run-hitl-1")
        #expect(controller.isChatWaitingInput(controller.cachedChatList.today[0]))

        var draft = viewModel.questionDraft(for: pendingRequest)
        draft.toggleOption("PostgreSQL", forQuestionAt: 0)
        draft.toggleOption("Auth", forQuestionAt: 1)
        draft.toggleOption("Metrics", forQuestionAt: 1)
        viewModel.updateQuestionDraft(draft, for: pendingRequest.id)

        await viewModel.submitQuestionAnswer(for: pendingRequest)
        #expect(viewModel.submissionState(for: pendingRequest.id).answeredRecord?.entries.count == 2)
        #expect(!controller.isChatWaitingInput(controller.cachedChatList.today[0]))

        await viewModel.waitForActiveStream()

        let submitted = try #require(submittedBodyLock.withLock { $0 })
        #expect(submitted.requestId == "req-multi-1")
        #expect(
            submitted.answer == .array([
                .array([.string("PostgreSQL")]),
                .array([.string("Auth"), .string("Metrics")]),
            ])
        )
        #expect(viewModel.pendingRequests.isEmpty)
        #expect(viewModel.displayPendingRequests.isEmpty)
        #expect(viewModel.storedMessages.last?.parts.first == .text(.init(text: "Configured PostgreSQL with Auth and Metrics.")))
    }

    @Test("Two pending requests keep first card in answered state until second is answered, then attach to /stream if POST returns empty [DONE]")
    @MainActor
    func twoPendingRequestsAndStreamAttachFallback() async throws {
        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let reqA = PendingRunRequest(
            id: "req-a",
            runId: "run-two",
            kind: .question,
            status: .pending,
            toolCallId: "tc-a",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "First?"])])],
            createdAt: now
        )
        let reqB = PendingRunRequest(
            id: "req-b",
            runId: "run-two",
            kind: .question,
            status: .pending,
            toolCallId: "tc-b",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Second?"])])],
            createdAt: now.addingTimeInterval(1)
        )

        let attachRunIdQuery = OSAllocatedUnfairLock<String?>(initialState: nil)
        let chatGetEntered = AsyncTestSignal()
        let releaseChatGet = DispatchSemaphore(value: 0)
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-two/answers" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    RunAnswerRequest.self,
                    from: Self.readRequestBody(request)
                )
                if decoded.requestId == "req-a" {
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 200,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "text/event-stream", "x-active-run-id": "run-two"]
                        )!,
                        Data("data: [DONE]\n\n".utf8)
                    )
                }
                // Simulate server accepting final answer with empty [DONE] so client attaches via GET /chats/{id}/stream
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-two"]
                    )!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-two/stream" {
                let queryRunId = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?
                    .queryItems?
                    .first(where: { $0.name == "runId" })?
                    .value
                attachRunIdQuery.withLock { $0 = queryRunId }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Streamed exclusively from attached fallback."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"data-run-status","data":{"runId":"run-two","status":"completed"}}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-two"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-two" {
                chatGetEntered.signal()
                _ = releaseChatGet.wait(timeout: .now() + 2.0)
                let completedDetail = ChatDetail(
                    id: "chat-two",
                    title: "Two Questions",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(5),
                    messages: [
                        ChatMessage(
                            id: "m-2",
                            role: .assistant,
                            parts: [.text(.init(text: "Both answers received."))],
                            runId: "run-two",
                            createdAt: now.addingTimeInterval(5)
                        ),
                    ],
                    pendingRequests: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(completedDetail)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseChatGet.signal()
            cleanup()
        }

        let initialDetail = ChatDetail(
            id: "chat-two",
            title: "Two Questions",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            pendingRequests: [reqA, reqB]
        )
        let viewModel = ChatViewModel(controller: controller, initialDetail: initialDetail)
        defer { viewModel.resetForNewChat() }

        var draftA = viewModel.questionDraft(for: reqA)
        draftA.setCustomText("One", forQuestionAt: 0)
        viewModel.updateQuestionDraft(draftA, for: reqA.id)

        await viewModel.submitQuestionAnswer(for: reqA)
        #expect(!viewModel.isStreaming)
        #expect(viewModel.submissionState(for: "req-a").answeredRecord?.entries.first?.answer == "One")
        #expect(viewModel.displayPendingRequests.map(\.id) == ["req-a", "req-b"])
        #expect(viewModel.waitingInputRunId == "run-two")

        var draftB = viewModel.questionDraft(for: reqB)
        draftB.setCustomText("Two", forQuestionAt: 0)
        viewModel.updateQuestionDraft(draftB, for: reqB.id)

        await viewModel.submitQuestionAnswer(for: reqB)
        // Wait until the attached SSE stream has finished and GET /chats/chat-two is paused before settling
        try await chatGetEntered.wait()
        #expect(attachRunIdQuery.withLock { $0 } == "run-two")
        #expect(viewModel.streamingTurn?.combinedText == "Streamed exclusively from attached fallback.")
        releaseChatGet.signal()

        await viewModel.waitForActiveStream()

        #expect(viewModel.pendingRequests.isEmpty)
        #expect(viewModel.storedMessages.last?.parts.first == .text(.init(text: "Both answers received.")))
    }

    @Test("Permission card submits Allow/Deny decision and normal chat message answers waiting questions")
    @MainActor
    func permissionDecisionAndReplyInChat() async throws {
        let now = Date(timeIntervalSince1970: 1_796_373_000)
        let permReq = PendingRunRequest(
            id: "req-perm",
            runId: "run-perm",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-mcp-1",
            toolName: "mcp__github__create_issue",
            payload: [
                "toolName": "mcp__github__create_issue",
                "reason": "interrupted_mcp_tool_call",
                "args": .object(["title": "Bug"]),
            ],
            createdAt: now
        )
        let qReq = PendingRunRequest(
            id: "req-q-chat",
            runId: "run-q-chat",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Which language?"])])],
            createdAt: now
        )

        let capturedPermissionAnswer = OSAllocatedUnfairLock<RunAnswerRequest?>(initialState: nil)
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-perm/answers" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    RunAnswerRequest.self,
                    from: Self.readRequestBody(request)
                )
                capturedPermissionAnswer.withLock { $0 = decoded }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Issue created."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"data-run-status","data":{"runId":"run-perm","status":"completed"}}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-perm"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/chats/chat-q/messages" {
                let sse = """
                data: {"type":"text-start","id":"t2"}

                data: {"type":"text-delta","id":"t2","delta":"Switching to Rust instead."}

                data: {"type":"text-end","id":"t2"}

                data: {"type":"data-run-status","data":{"runId":"run-q-chat","status":"completed"}}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-q-chat"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-perm" {
                let detail = ChatDetail(
                    id: "chat-perm",
                    title: "MCP Resume",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(2),
                    messages: [
                        ChatMessage(id: "m-p", role: .assistant, parts: [.text(.init(text: "Issue created."))], runId: "run-perm", createdAt: now.addingTimeInterval(2)),
                    ],
                    pendingRequests: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-q" {
                let detail = ChatDetail(
                    id: "chat-q",
                    title: "CLI",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(2),
                    messages: [
                        ChatMessage(id: "m-q", role: .assistant, parts: [.text(.init(text: "Switching to Rust instead."))], runId: "run-q-chat", createdAt: now.addingTimeInterval(2)),
                    ],
                    pendingRequests: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        // 1. Permission Allow decision
        let permVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-perm",
                title: "MCP Resume",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [permReq]
            )
        )
        defer { permVM.resetForNewChat() }
        await permVM.submitPermissionDecision(.allow, for: permReq)
        #expect(permVM.submissionState(for: "req-perm").answeredRecord?.permissionDecision == .allow)
        await permVM.waitForActiveStream()

        let captured = try #require(capturedPermissionAnswer.withLock { $0 })
        #expect(captured.requestId == "req-perm")
        #expect(captured.answer == .object(["decision": "allow", "approved": true]))
        #expect(permVM.storedMessages.last?.parts.first == .text(.init(text: "Issue created.")))

        // 2. Normal chat reply while waiting_input answers pending question and resumes
        let qVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-q",
                title: "CLI",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [qReq]
            )
        )
        defer { qVM.resetForNewChat() }
        qVM.composerText = "Actually use Rust"
        #expect(qVM.canSendCurrentMessage)
        await qVM.sendCurrentMessage()
        #expect(qVM.submissionState(for: "req-q-chat").answeredRecord?.repliedInChatText == "Actually use Rust")
        await qVM.waitForActiveStream()
        #expect(qVM.pendingRequests.isEmpty)
        #expect(qVM.storedMessages.last?.parts.first == .text(.init(text: "Switching to Rust instead.")))
    }

    @Test("Rehydrates unanswered pending cards after relaunch and highlights deep-linked requestId")
    @MainActor
    func rehydrationAndDeepLinkScrollTarget() async throws {
        let now = Date(timeIntervalSince1970: 1_796_374_000)
        let pending = PendingRunRequest(
            id: "req-push-42",
            runId: "run-push-42",
            kind: .question,
            status: .pending,
            toolCallId: "tc-42",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Approve deployment?"])])],
            createdAt: now
        )
        let serverDetail = ChatDetail(
            id: "chat-push",
            title: "Deploy",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            pendingRequests: [pending]
        )

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-push" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(serverDetail)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-push/stream" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let payload = try #require(
            PushNotificationPayload.parse(userInfo: [
                "kind": "input_needed",
                "chatId": "chat-push",
                "runId": "run-push-42",
                "requestId": "req-push-42",
            ])
        )
        #expect(payload.routeTarget == .chatPendingRequest(chatId: "chat-push", runId: "run-push-42", requestId: "req-push-42"))

        let vm = ChatViewModel(
            controller: controller,
            chatId: "chat-push",
            initialScrollTarget: .pendingRequest(requestId: "req-push-42")
        )
        defer { vm.resetForNewChat() }
        vm.applyScrollTarget(.pendingRequest(requestId: "req-push-42"))
        await vm.openChat()
        await vm.waitForActiveStream()

        #expect(vm.displayPendingRequests.map(\.id) == ["req-push-42"])
        #expect(vm.highlightedRequestId == "req-push-42")
        #expect(vm.pendingScrollTarget == .pendingRequest(requestId: "req-push-42"))

        // Changing a pending request's question layout invalidates any stale cached draft for that ID
        var savedDraft = vm.questionDraft(for: pending)
        savedDraft.setCustomText("Yes", forQuestionAt: 0)
        vm.updateQuestionDraft(savedDraft, for: pending.id)
        #expect(vm.questionDraft(for: pending).answers.first?.customText == "Yes")

        let revisedPending = PendingRunRequest(
            id: pending.id,
            runId: pending.runId,
            kind: .question,
            status: .pending,
            toolCallId: pending.toolCallId,
            toolName: pending.toolName,
            payload: ["questions": .array([.object(["question": "Pick target environment?"])])],
            createdAt: now
        )
        #expect(vm.questionDraft(for: revisedPending).answers.first?.customText.isEmpty == true)
    }

    @Test("Resetting to a new chat while a waiting-chat reply POST fails does not restore old requests or waiting badge")
    @MainActor
    func resetPreventsStaleReplyRollback() async throws {
        let now = Date(timeIntervalSince1970: 1_796_375_000)
        let pending = PendingRunRequest(
            id: "req-old",
            runId: "run-old",
            kind: .question,
            status: .pending,
            toolCallId: "tc-old",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Continue?"])])],
            createdAt: now
        )
        let postEntered = AsyncTestSignal()
        let releasePost = DispatchSemaphore(value: 0)

        let session = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-old/messages" {
                postEntered.signal()
                if releasePost.wait(timeout: .now() + 2.0) == .timedOut {
                    Issue.record("Timed out waiting to release old reply POST")
                    throw URLError(.timedOut)
                }
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 500,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(#"{"error":{"code":"internal_error","message":"Boom"}}"#.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releasePost.signal()
            cleanup()
        }

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-old",
                title: "Old Chat",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [pending]
            )
        )
        defer { vm.resetForNewChat() }

        vm.composerText = "Reply instead"
        await vm.sendCurrentMessage()
        try await postEntered.wait(timeout: .seconds(2))
        let oldReplyTask = try #require(vm.activeStreamTaskForTesting)

        // User starts a new chat before the old POST returns an error
        vm.resetForNewChat()
        let newChatId = vm.chatId
        #expect(newChatId != "chat-old")

        releasePost.signal()
        await oldReplyTask.value

        #expect(vm.chatId == newChatId)
        #expect(vm.pendingRequests.isEmpty)
        #expect(vm.displayPendingRequests.isEmpty)
        #expect(controller.liveRunStatusByChatId[newChatId] == nil)
    }

    // MARK: - Bots Lifecycle & Model Resolution Tests

    @Test("AppSessionController creates, updates, deletes bots, persists cache, resets filter, and syncs ChatViewModel")
    @MainActor
    func controllerBotCrudAndChatSync() async throws {
        let now = Date(timeIntervalSince1970: 1_796_376_000)
        let botsStore = OSAllocatedUnfairLock<[BotSummary]>(initialState: [])

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/bots" {
                let req = try KorgiCoding.makeDecoder().decode(
                    CreateBotRequest.self,
                    from: Self.readRequestBody(request)
                )
                let duplicate = botsStore.withLock { list in
                    list.contains { $0.name.lowercased() == req.name.lowercased() }
                }
                if duplicate {
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        Data(#"{"error":{"code":"conflict","message":"Duplicate bot name"}}"#.utf8)
                    )
                }
                let created = BotSummary(
                    id: "bot-\(botsStore.withLock { $0.count + 1 })",
                    name: req.name,
                    description: req.description,
                    avatar: req.avatar,
                    persona: req.persona,
                    defaultModelId: req.defaultModelId,
                    createdAt: now,
                    updatedAt: now
                )
                botsStore.withLock { $0.append(created) }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(created)
                )
            }

            if method == "PATCH", path == "/api/v1/bots/bot-1" {
                let updated = BotSummary(
                    id: "bot-1",
                    name: "Swift Coder",
                    description: "iOS specialist",
                    avatar: "🦅",
                    persona: "Write Swift 6.",
                    defaultModelId: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(30)
                )
                botsStore.withLock { list in
                    if let idx = list.firstIndex(where: { $0.id == "bot-1" }) {
                        list[idx] = updated
                    }
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(updated)
                )
            }

            if method == "DELETE", path == "/api/v1/bots/bot-1" {
                botsStore.withLock { $0.removeAll { $0.id == "bot-1" } }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }

            if method == "GET", path == "/api/v1/bots" {
                let snapshot = botsStore.withLock { $0 }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(snapshot)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let serverURL = try #require(controller.activeSession?.serverURL)
        #expect(controller.cachedBots.isEmpty)

        // Create bot 1
        let coder = try await controller.createBot(
            CreateBotRequest(
                name: "Coder",
                description: "Swift expert",
                avatar: "💻",
                persona: "Be concise.",
                defaultModelId: "anthropic/claude-sonnet-4"
            )
        )
        #expect(controller.cachedBots.map(\.id) == ["bot-1"])
        #expect(try await controller.offlineCache.loadBots(for: serverURL).map(\.name) == ["Coder"])

        // Duplicate name rejected with 409 conflict
        do {
            _ = try await controller.createBot(CreateBotRequest(name: "coder"))
            Issue.record("Expected 409 conflict on duplicate bot name")
        } catch let error {
            #expect(error.errorCode == .conflict)
        }

        // Start a bot chat & verify ChatViewModel syncs bot edits and resets on bot deletion
        let chatVM = ChatViewModel(controller: controller, bot: coder)
        defer { chatVM.resetForNewChat() }
        #expect(chatVM.activeBot?.defaultModelId == "anthropic/claude-sonnet-4")

        await controller.setBotFilter(.bot(id: coder.id))
        #expect(controller.activeBotFilter == .bot(id: "bot-1"))

        let edited = try await controller.updateBot(
            id: coder.id,
            UpdateBotRequest(name: .set("Swift Coder"), defaultModelId: .resetToDefault)
        )
        #expect(edited.name == "Swift Coder")
        #expect(edited.defaultModelId == nil)

        chatVM.syncActiveBot(from: controller.cachedBots)
        #expect(chatVM.activeBot?.name == "Swift Coder")
        #expect(chatVM.activeBot?.defaultModelId == nil)

        // Deleting the bot removes it from cache, resets activeBotFilter to .all, and resets ChatViewModel
        try await controller.deleteBot(id: coder.id)
        #expect(controller.cachedBots.isEmpty)
        #expect(controller.activeBotFilter == .all)
        #expect(try await controller.offlineCache.loadBots(for: serverURL).isEmpty)

        chatVM.syncActiveBot(from: controller.cachedBots)
        #expect(chatVM.activeBot == nil)
    }

    @Test("Bot chats omit modelId unless explicitly overridden so server resolves bot defaultModelId dynamically")
    @MainActor
    func botChatOmitsModelIdUnlessOverridden() async throws {
        let capturedRequests = OSAllocatedUnfairLock<[SendMessageRequest]>(initialState: [])

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path.hasSuffix("/messages") {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    SendMessageRequest.self,
                    from: Self.readRequestBody(request)
                )
                capturedRequests.withLock { $0.append(decoded) }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Hi"}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-1"]
                    )!,
                    Data(sse.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        controller.models = ModelList(defaultModel: "openai/gpt-4o", models: [])
        controller.setPreferredDefaultModel("google/gemini-2.5-pro")

        let bot = BotSummary(
            id: "bot-42",
            name: "Analyst",
            defaultModelId: "anthropic/claude-sonnet-4"
        )
        let botVM = ChatViewModel(controller: controller, bot: bot)
        defer { botVM.resetForNewChat() }

        // Effective display model uses bot's defaultModelId, NOT regular-chat local override
        #expect(botVM.effectiveModelId == "anthropic/claude-sonnet-4")

        await botVM.sendPrompt("Analyze Q4")
        await botVM.waitForActiveStream()

        // Non-overridden bot chat sends modelId = nil and botId = "bot-42"
        let firstSent = try #require(capturedRequests.withLock { $0.first })
        #expect(firstSent.botId == "bot-42")
        #expect(firstSent.modelId == nil)

        // Regular chat sends preferredDefaultModelId and botId = nil
        let regularVM = ChatViewModel(controller: controller, bot: nil)
        defer { regularVM.resetForNewChat() }
        #expect(regularVM.effectiveModelId == "google/gemini-2.5-pro")
        await regularVM.sendPrompt("Hello")
        await regularVM.waitForActiveStream()

        let secondSent = try #require(capturedRequests.withLock { $0.last })
        #expect(secondSent.botId == nil)
        #expect(secondSent.modelId == "google/gemini-2.5-pro")
    }

    @Test("Stale bot refresh & bootstrap snapshots do not overwrite concurrent bot mutations, and ChatViewModel retains botId when cachedBots lags")
    @MainActor
    func staleBotRefreshAndLaggedBotResolution() async throws {
        let now = Date(timeIntervalSince1970: 1_796_377_000)
        let firstFetchEntered = AsyncTestSignal()
        let secondFetchEntered = AsyncTestSignal()
        let releaseFirstFetch = DispatchSemaphore(value: 0)
        let releaseSecondFetch = DispatchSemaphore(value: 0)
        let serverBots = OSAllocatedUnfairLock<[BotSummary]>(initialState: [])
        let fetchCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let sendMessagesCapture = OSAllocatedUnfairLock<[SendMessageRequest]>(initialState: [])

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/bots" {
                let attempt = fetchCount.withLock { count -> Int in
                    count += 1
                    return count
                }
                let snapshot = serverBots.withLock { $0 }
                if attempt == 1 {
                    firstFetchEntered.signal()
                    if releaseFirstFetch.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release first GET /api/v1/bots")
                        throw URLError(.timedOut)
                    }
                } else if attempt == 2 {
                    secondFetchEntered.signal()
                    if releaseSecondFetch.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release retry GET /api/v1/bots")
                        throw URLError(.timedOut)
                    }
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(snapshot)
                )
            }

            if method == "POST", path == "/api/v1/bots" {
                let req = try KorgiCoding.makeDecoder().decode(
                    CreateBotRequest.self,
                    from: Self.readRequestBody(request)
                )
                let created = BotSummary(
                    id: req.name == "Planner" ? "bot-new" : "bot-second",
                    name: req.name,
                    avatar: req.avatar,
                    createdAt: now,
                    updatedAt: now
                )
                serverBots.withLock { $0.append(created) }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(created)
                )
            }

            if method == "GET", path == "/api/v1/chats/chat-lag" {
                let detail = ChatDetail(
                    id: "chat-lag",
                    botId: "bot-lag",
                    title: "Lagged Bot Chat",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    messages: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }

            if method == "GET", path == "/api/v1/chats/chat-lag/stream" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }

            if method == "POST", path == "/api/v1/chats/chat-lag/messages" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    SendMessageRequest.self,
                    from: Self.readRequestBody(request)
                )
                sendMessagesCapture.withLock { $0.append(decoded) }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"OK"}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-lag"])!,
                    Data(sse.utf8)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseFirstFetch.signal()
            releaseSecondFetch.signal()
            cleanup()
        }
        let serverURL = try #require(controller.activeSession?.serverURL)

        // 1. Overlapping refreshBots() where BOTH attempt 0 and attempt 1 overlap mutations:
        //    - Attempt 0 snapshots [] -> Planner created -> Attempt 0 returns [] and is discarded
        //    - Attempt 1 (retry) snapshots [Planner] -> Coder created -> Attempt 1 returns [Planner] and is discarded
        let refreshTask = Task { await controller.refreshBots() }
        try await firstFetchEntered.wait(timeout: .seconds(2))
        _ = try await controller.createBot(CreateBotRequest(name: "Planner", avatar: "🧭"))
        releaseFirstFetch.signal()

        try await secondFetchEntered.wait(timeout: .seconds(2))
        _ = try await controller.createBot(CreateBotRequest(name: "Coder", avatar: "💻"))
        releaseSecondFetch.signal()
        _ = await refreshTask.value

        #expect(controller.cachedBots.map(\.id) == ["bot-new", "bot-second"])
        #expect(try await controller.offlineCache.loadBots(for: serverURL).map(\.id) == ["bot-new", "bot-second"])

        // Subsequent clean refresh returns authoritative list
        _ = await controller.refreshBots()
        #expect(controller.cachedBots.map(\.id) == ["bot-new", "bot-second"])

        // 2. ChatViewModel retains botId even when cachedBots does not have bot-lag yet
        let lagVM = ChatViewModel(controller: controller, chatId: "chat-lag")
        defer { lagVM.resetForNewChat() }
        await lagVM.openChat()
        await lagVM.waitForActiveStream()

        #expect(lagVM.activeBotId == "bot-lag")
        #expect(lagVM.activeBot == nil)

        // Sending while cachedBots still lags still sends botId = "bot-lag"
        await lagVM.sendPrompt("Ping")
        await lagVM.waitForActiveStream()
        let sent = try #require(sendMessagesCapture.withLock { $0.first })
        #expect(sent.botId == "bot-lag")
        #expect(sent.modelId == nil)

        // Once cachedBots receives bot-lag, syncActiveBot resolves activeBot without resetting
        let laggedBot = BotSummary(id: "bot-lag", name: "Lagged Bot", defaultModelId: "openai/gpt-4o")
        controller.cachedBots = [laggedBot]
        lagVM.syncActiveBot(from: controller.cachedBots)
        #expect(lagVM.activeBot?.id == "bot-lag")

        // Unconfirmed absence from cachedBots (e.g. 404 fallback) does NOT discard the chat
        controller.cachedBots = []
        lagVM.syncActiveBot(from: controller.cachedBots)
        #expect(lagVM.activeBotId == "bot-lag")
    }

    @Test("In-flight session refresh does not restore deleted bot or its chats after deleteBot completes")
    @MainActor
    func inFlightSessionRefreshDoesNotRestoreDeletedBotOrChats() async throws {
        let now = Date(timeIntervalSince1970: 1_796_379_000)
        let refreshEntered = AsyncTestSignal()
        let releaseRefresh = DispatchSemaphore(value: 0)
        let hasDeleted = OSAllocatedUnfairLock<Bool>(initialState: false)

        let deletedBot = BotSummary(id: "bot-del", name: "OldBot", createdAt: now, updatedAt: now)
        let botChat = ChatListItem(
            id: "chat-bot-del",
            title: "Deleted Bot Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            botId: "bot-del"
        )
        let regularChat = ChatListItem(
            id: "chat-reg",
            title: "Regular Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            botId: nil
        )

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats" {
                let alreadyDeleted = hasDeleted.withLock { $0 }
                if !alreadyDeleted {
                    refreshEntered.signal()
                    if releaseRefresh.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release stale GET /api/v1/chats")
                        throw URLError(.timedOut)
                    }
                    // Pre-deletion snapshot still includes botChat
                    let list = ChatList(today: [botChat, regularChat])
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        try KorgiCoding.makeEncoder().encode(list)
                    )
                }
                let list = ChatList(today: [regularChat])
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(list)
                )
            }

            if method == "GET", path == "/api/v1/bots" {
                let alreadyDeleted = hasDeleted.withLock { $0 }
                let list: [BotSummary] = alreadyDeleted ? [] : [deletedBot]
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(list)
                )
            }

            if method == "DELETE", path == "/api/v1/bots/bot-del" {
                hasDeleted.withLock { $0 = true }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }

            if method == "GET", path == "/api/v1/server" {
                let info = ServerInfo(name: "Korgi", version: "0.2.0", minAppVersion: nil, features: ServerFeatures(push: false, mcp: true))
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(info)
                )
            }

            if method == "GET", path == "/api/v1/me" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"id":"u1","username":"admin"}"#.utf8)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseRefresh.signal()
            cleanup()
        }
        let serverURL = try #require(controller.activeSession?.serverURL)
        controller.cachedBots = [deletedBot]
        controller.cachedChatList = ChatList(today: [botChat, regularChat])

        let refreshTask = Task { await controller.refreshAuthenticatedSession(for: serverURL) }
        try await refreshEntered.wait(timeout: .seconds(2))

        try await controller.deleteBot(id: "bot-del")
        releaseRefresh.signal()
        await refreshTask.value

        #expect(controller.cachedBots.isEmpty)
        #expect(controller.cachedChatList.allItems.map(\.id) == ["chat-reg"])
        #expect(try await controller.offlineCache.loadBots(for: serverURL).isEmpty)
        #expect(try await controller.offlineCache.loadChatList(for: serverURL).allItems.map(\.id) == ["chat-reg"])
    }

    @Test("Overlapping refreshBots discards stale older refresh and same-snapshot deletion preserves new regular chats")
    @MainActor
    func overlappingBotRefreshAndSameSnapshotDeletion() async throws {
        let now = Date(timeIntervalSince1970: 1_796_380_000)
        let firstEntered = AsyncTestSignal()
        let releaseFirst = DispatchSemaphore(value: 0)
        let fetchCount = OSAllocatedUnfairLock<Int>(initialState: 0)

        let botA = BotSummary(id: "bot-a", name: "BotA", createdAt: now, updatedAt: now)
        let botB = BotSummary(id: "bot-b", name: "BotB", createdAt: now, updatedAt: now)
        let newRegularChat = ChatListItem(
            id: "chat-new-reg",
            title: "New Regular Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            botId: nil
        )

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "GET", path == "/api/v1/bots" {
                let count = fetchCount.withLock { c -> Int in
                    c += 1
                    return c
                }
                if count == 1 {
                    firstEntered.signal()
                    if releaseFirst.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting for older refreshBots release")
                        throw URLError(.timedOut)
                    }
                    // Older refresh returns stale [botA]
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        try KorgiCoding.makeEncoder().encode([botA])
                    )
                }
                // Newer refresh (and session refresh) returns [botB] (botA deleted elsewhere)
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode([botB])
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats" {
                let list = ChatList(today: [newRegularChat])
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(list)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/server" {
                let info = ServerInfo(name: "Korgi", version: "0.2.0", minAppVersion: nil, features: ServerFeatures(push: false, mcp: true))
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(info)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/me" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"id":"u1","username":"admin"}"#.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseFirst.signal()
            cleanup()
        }
        let serverURL = try #require(controller.activeSession?.serverURL)
        controller.cachedBots = [botA, botB]

        // Older refresh starts and pauses, newer refresh runs and succeeds with [botB],
        // then older refresh resumes with stale [botA] and must NOT overwrite [botB].
        let olderTask = Task { await controller.refreshBots() }
        try await firstEntered.wait(timeout: .seconds(2))
        _ = await controller.refreshBots()
        #expect(controller.cachedBots.map(\.id) == ["bot-b"])
        #expect(controller.confirmedDeletedBotIds.contains("bot-a"))

        releaseFirst.signal()
        _ = await olderTask.value
        #expect(controller.cachedBots.map(\.id) == ["bot-b"])

        // Same-snapshot deletion during refreshAuthenticatedSession still applies the snapshot's new regular chat
        controller.cachedBots = [botA, botB]
        controller.cachedChatList = ChatList()
        await controller.refreshAuthenticatedSession(for: serverURL)
        #expect(controller.cachedBots.map(\.id) == ["bot-b"])
        #expect(controller.cachedChatList.allItems.map(\.id) == ["chat-new-reg"])
    }

    @Test("deleteBot immediately removes bot chats from cachedChatList and offline cache regardless of active filter")
    @MainActor
    func deleteBotCleansInMemoryAndOfflineChatsAcrossFilters() async throws {
        let now = Date(timeIntervalSince1970: 1_796_378_000)
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            if method == "DELETE", path == "/api/v1/bots/bot-del" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }
            if method == "GET", path == "/api/v1/chats" {
                // Simulate reload failing after delete so in-memory cleanup is tested directly
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"internal_error","message":"Down"}}"#.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }
        let serverURL = try #require(controller.activeSession?.serverURL)

        let botDel = BotSummary(id: "bot-del", name: "ToDelete")
        controller.cachedBots = [botDel]

        let botChat = ChatListItem(
            id: "chat-bot-del",
            title: "Bot Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            botId: "bot-del"
        )
        let regularChat = ChatListItem(
            id: "chat-regular",
            title: "Regular Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            botId: nil
        )
        let fullList = ChatList(today: [botChat, regularChat])
        try await controller.offlineCache.saveChatList(fullList, for: serverURL)
        _ = try await controller.offlineCache.saveChatDetail(
            ChatDetail(
                id: "chat-bot-del",
                botId: "bot-del",
                title: "Bot Chat",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            ),
            for: serverURL
        )

        // Even while active filter is regularOnly (so cachedChatList only held regularChat),
        // deleteBot cleans up both in-memory chats and offline summary + detail for bot-del.
        controller.activeBotFilter = .regularOnly
        controller.cachedChatList = ChatList(today: [regularChat])
        try await controller.deleteBot(id: "bot-del")

        #expect(controller.cachedBots.isEmpty)
        #expect(controller.cachedChatList.allItems.map(\.id) == ["chat-regular"])
        let remainingOfflineList = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(remainingOfflineList.allItems.map(\.id) == ["chat-regular"])
        #expect(try await controller.offlineCache.loadChatDetail(id: "chat-bot-del", for: serverURL) == nil)
    }

    // MARK: - App Test Helpers

    @MainActor
    private static func makeMockController(urlSession: URLSession) throws -> (AppSessionController, () -> Void) {
        let suiteName = "si.korgi.apptests.hitl.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = UserDefaultsServerSessionStore(userDefaults: defaults)
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credentialStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credentialStore.saveSessionToken("tok-app-test", for: serverURL)
        let prefsStore = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )

        let controller = AppSessionController(
            sessionStore: sessionStore,
            preferencesStore: prefsStore,
            credentialStore: credentialStore,
            offlineCache: OfflineCacheStore(backend: InMemoryOfflineCacheBackend()),
            urlSession: urlSession,
            streamURLSession: urlSession
        )
        return (controller, {
            controller.stopRealtimeEvents()
            urlSession.finishTasksAndInvalidate()
            AppMockURLProtocol.removeHandler(for: urlSession)
            defaults.removePersistentDomain(forName: suiteName)
        })
    }

    private static func emptyOKResponse(for request: URLRequest) -> (HTTPURLResponse, Data) {
        let path = request.url?.path ?? ""
        if path == "/api/v1/chats" {
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                Data(#"{"pinned":[],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#.utf8)
            )
        }
        if path == "/api/v1/bots" || path == "/api/v1/notifications" {
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                Data("[]".utf8)
            )
        }
        if path == "/api/v1/models" {
            return (
                HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                Data(#"{"defaultModel":null,"models":[]}"#.utf8)
            )
        }
        return (
            HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
            Data(#"{"ok":true}"#.utf8)
        )
    }

    private static func readRequestBody(_ request: URLRequest) -> Data {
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
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }
}

private final class AsyncTestSignal: Sendable {
    private struct State {
        var signaled = false
        var waiters: [UUID: CheckedContinuation<Void, any Error>] = [:]
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func signal() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, any Error>] in
            state.signaled = true
            let pending = Array(state.waiters.values)
            state.waiters.removeAll()
            return pending
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    func wait(timeout: Duration? = nil) async throws {
        if let timeout {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    try await self.waitIndefinitely()
                }
                group.addTask {
                    try await Task.sleep(for: timeout)
                    throw CancellationError()
                }
                do {
                    _ = try await group.next()
                    group.cancelAll()
                } catch {
                    group.cancelAll()
                    throw error
                }
            }
        } else {
            try await waitIndefinitely()
        }
    }

    private func waitIndefinitely() async throws {
        let waiterId = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                enum Action {
                    case resumeImmediately
                    case cancelImmediately
                    case wait
                }
                let action = state.withLock { state -> Action in
                    if state.signaled {
                        return .resumeImmediately
                    }
                    if Task.isCancelled {
                        return .cancelImmediately
                    }
                    state.waiters[waiterId] = continuation
                    return .wait
                }
                switch action {
                case .resumeImmediately:
                    continuation.resume()
                case .cancelImmediately:
                    continuation.resume(throwing: CancellationError())
                case .wait:
                    break
                }
            }
        } onCancel: {
            let continuation = state.withLock { state in
                state.waiters.removeValue(forKey: waiterId)
            }
            continuation?.resume(throwing: CancellationError())
        }
    }
}

private final class AppMockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let sessionHeaderKey = "X-Korgi-AppMock-Session-ID"
    private static let handlersLock = OSAllocatedUnfairLock<[String: Handler]>(initialState: [:])
    private let deliveryQueue = DispatchQueue(label: "si.korgi.tests.app-mock-delivery")
    private var isStopped = false

    static func makeSession(handler: @escaping Handler) -> URLSession {
        let id = UUID().uuidString
        handlersLock.withLock { $0[id] = handler }
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AppMockURLProtocol.self]
        config.httpAdditionalHeaders = [sessionHeaderKey: id]
        return URLSession(configuration: config)
    }

    static func removeHandler(for session: URLSession) {
        guard let id = session.configuration.httpAdditionalHeaders?[sessionHeaderKey] as? String else {
            return
        }
        handlersLock.withLock { _ = $0.removeValue(forKey: id) }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let handler: Handler? = if let id = request.value(forHTTPHeaderField: Self.sessionHeaderKey) {
            Self.handlersLock.withLock { $0[id] }
        } else {
            nil
        }
        guard let handler else {
            deliveryQueue.async { [weak self] in
                guard let self, !self.isStopped else { return }
                self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            }
            return
        }
        let capturedRequest = request
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self else { return }
            let alreadyStopped = self.deliveryQueue.sync { self.isStopped }
            guard !alreadyStopped else { return }
            do {
                let (response, data) = try handler(capturedRequest)
                self.deliveryQueue.sync {
                    guard !self.isStopped else { return }
                    self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                    self.client?.urlProtocol(self, didLoad: data)
                    self.client?.urlProtocolDidFinishLoading(self)
                }
            } catch {
                self.deliveryQueue.sync {
                    guard !self.isStopped else { return }
                    self.client?.urlProtocol(self, didFailWithError: error)
                }
            }
        }
    }

    override func stopLoading() {
        deliveryQueue.sync {
            isStopped = true
        }
    }
}
