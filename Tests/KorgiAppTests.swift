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
        #expect(enBundle.localizedString(forKey: "settings.mcp.action.add", value: nil, table: nil) == "Add MCP Server")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.action.add", value: nil, table: nil) == "Добавить MCP-сервер")
        #expect(enBundle.localizedString(forKey: "settings.mcp.action.test", value: nil, table: nil) == "Test Connection")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.action.test", value: nil, table: nil) == "Проверить подключение")
        #expect(enBundle.localizedString(forKey: "settings.mcp.oauth.action.sign_in", value: nil, table: nil) == "Sign In")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.oauth.action.sign_in", value: nil, table: nil) == "Войти")
        #expect(enBundle.localizedString(forKey: "chat.composer.goal_toggle_short", value: nil, table: nil) == "Goal")
        #expect(ruBundle.localizedString(forKey: "chat.composer.goal_toggle_short", value: nil, table: nil) == "Цель")
        #expect(enBundle.localizedString(forKey: "chat.goal.action.continue_extend", value: nil, table: nil) == "+Continue")
        #expect(ruBundle.localizedString(forKey: "chat.goal.action.continue_extend", value: nil, table: nil) == "+Продолжить")
        #expect(enBundle.localizedString(forKey: "chat.goal.action.pause", value: nil, table: nil) == "Pause")
        #expect(ruBundle.localizedString(forKey: "chat.goal.action.pause", value: nil, table: nil) == "Пауза")
        #expect(enBundle.localizedString(forKey: "chat.goal.action.resume", value: nil, table: nil) == "Resume")
        #expect(ruBundle.localizedString(forKey: "chat.goal.action.resume", value: nil, table: nil) == "Продолжить")
        #expect(enBundle.localizedString(forKey: "goal.status.waiting_input", value: nil, table: nil) == "Waiting")
        #expect(ruBundle.localizedString(forKey: "goal.status.waiting_input", value: nil, table: nil) == "Ждёт ответа")
        #expect(enBundle.localizedString(forKey: "goal.status.cancelled", value: nil, table: nil) == "Cancelled")
        #expect(ruBundle.localizedString(forKey: "goal.status.cancelled", value: nil, table: nil) == "Отменена")
        #expect(enBundle.localizedString(forKey: "todo.status.completed", value: nil, table: nil) == "Completed")
        #expect(ruBundle.localizedString(forKey: "todo.status.completed", value: nil, table: nil) == "Выполнена")
        #expect(enBundle.localizedString(forKey: "chat.goal.error.cannot_start_retry", value: nil, table: nil).isEmpty == false)
        #expect(ruBundle.localizedString(forKey: "chat.goal.error.cannot_start_retry", value: nil, table: nil).isEmpty == false)
        #expect(enBundle.localizedString(forKey: "chat.cot.processing", value: nil, table: nil) == "Processing…")
        #expect(ruBundle.localizedString(forKey: "chat.cot.processing", value: nil, table: nil) == "Обработка…")
        #expect(enBundle.localizedString(forKey: "chat.action.branch", value: nil, table: nil) == "Branch")
        #expect(ruBundle.localizedString(forKey: "chat.action.branch", value: nil, table: nil) == "Ответвить")
        #expect(enBundle.localizedString(forKey: "chat.action.inspect_run", value: nil, table: nil) == "Inspect Run")
        #expect(ruBundle.localizedString(forKey: "chat.action.inspect_run", value: nil, table: nil) == "Инспектор запуска")
        #expect(enBundle.localizedString(forKey: "chat.run_inspector.title", value: nil, table: nil) == "Run Inspector")
        #expect(ruBundle.localizedString(forKey: "chat.run_inspector.title", value: nil, table: nil) == "Инспектор запуска")
        #expect(enBundle.localizedString(forKey: "chat.status.processing", value: nil, table: nil) == "Processing…")
        #expect(ruBundle.localizedString(forKey: "chat.status.processing", value: nil, table: nil) == "Обработка…")
        #expect(enBundle.localizedString(forKey: "chat.status.fetching_skills", value: nil, table: nil) == "Fetching skills…")
        #expect(ruBundle.localizedString(forKey: "chat.status.fetching_skills", value: nil, table: nil) == "Загрузка навыков…")
        #expect(enBundle.localizedString(forKey: "chat.activity.title", value: nil, table: nil) == "Activity")
        #expect(ruBundle.localizedString(forKey: "chat.activity.title", value: nil, table: nil) == "Ход работы")
        #expect(enBundle.localizedString(forKey: "chat.activity.section.bot_calls", value: nil, table: nil) == "Bot Consultations")
        #expect(ruBundle.localizedString(forKey: "chat.activity.section.bot_calls", value: nil, table: nil) == "Консультации ботов")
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
        await chatGetEntered.wait()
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
                _ = releasePost.wait(timeout: .now() + 2.0)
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
        await postEntered.wait()

        // User starts a new chat before the old POST returns an error
        vm.resetForNewChat()
        let newChatId = vm.chatId
        #expect(newChatId != "chat-old")

        releasePost.signal()
        try? await Task.sleep(for: .milliseconds(50))

        #expect(vm.chatId == newChatId)
        #expect(vm.pendingRequests.isEmpty)
        #expect(vm.displayPendingRequests.isEmpty)
        #expect(controller.liveRunStatusByChatId[newChatId] == nil)
    }

    // MARK: - MCP Servers ViewModel Tests

    @Test("McpServersViewModel adds Tavily preset with API key header, verifies masked reload, tests connection, toggles tools, and deletes")
    @MainActor
    func mcpHeaderPresetLifecycleAndToolToggles() async throws {
        let state = OSAllocatedUnfairLock(
            initialState: (
                serverExists: false,
                extractEnabled: true,
                failNextToggle: false
            )
        )

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            func respond(_ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
                (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: status,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(json.utf8)
                )
            }

            func serverJSON(extractEnabled: Bool) -> String {
                let enabledCount = extractEnabled ? 2 : 1
                return """
                {
                  "id": "srv-tavily",
                  "name": "Tavily",
                  "slug": "tavily",
                  "transport": "streamable_http",
                  "url": "https://mcp.tavily.com/mcp/",
                  "headers": { "Authorization": "Bearer tvly-…a91f" },
                  "enabled": true,
                  "authType": "headers",
                  "authState": "none",
                  "status": "connected",
                  "error": null,
                  "toolCount": 2,
                  "enabledToolCount": \(enabledCount),
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:00:00Z"
                }
                """
            }

            switch (method, path) {
            case ("POST", "/api/v1/mcp-servers"):
                let body = String(data: Self.readRequestBody(request), encoding: .utf8) ?? ""
                #expect(body.contains("https://mcp.tavily.com/mcp/"))
                #expect(body.contains("Bearer tvly-secret-1234a91f"))
                state.withLock { $0.serverExists = true }
                return respond(201, serverJSON(extractEnabled: true))

            case ("GET", "/api/v1/mcp-servers"):
                let snapshot = state.withLock { $0 }
                if !snapshot.serverExists {
                    return respond(200, "[]")
                }
                return respond(200, "[\(serverJSON(extractEnabled: snapshot.extractEnabled))]")

            case ("POST", "/api/v1/mcp-servers/srv-tavily/test"):
                let extractEnabled = state.withLock { $0.extractEnabled }
                return respond(200, """
                {
                  "status": "connected",
                  "error": null,
                  "toolCount": 2,
                  "tools": [
                    { "name": "search", "namespacedName": "mcp__tavily__search", "description": "Search web", "enabled": true },
                    { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract page", "enabled": \(extractEnabled ? "true" : "false") }
                  ]
                }
                """)

            case ("PUT", "/api/v1/mcp-servers/srv-tavily/tools/extract"):
                let shouldFail = state.withLock { s -> Bool in
                    if s.failNextToggle {
                        s.failNextToggle = false
                        return true
                    }
                    return false
                }
                if shouldFail {
                    return respond(500, #"{"error":{"code":"internal_error","message":"Temporary error"}}"#)
                }
                let decoded = try KorgiCoding.makeDecoder().decode(
                    SetMcpToolEnabledRequest.self,
                    from: Self.readRequestBody(request)
                )
                state.withLock { $0.extractEnabled = decoded.enabled }
                return respond(200, """
                { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract page", "enabled": \(decoded.enabled ? "true" : "false") }
                """)

            case ("DELETE", "/api/v1/mcp-servers/srv-tavily"):
                state.withLock { $0.serverExists = false }
                return respond(200, #"{"ok":true}"#)

            default:
                return Self.emptyOKResponse(for: request)
            }
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let viewModel = McpServersViewModel(
            apiClient: controller.apiClient,
            webAuthStarter: MockMcpWebAuthStarter()
        )

        let created = try await viewModel.createServer(
            CreateMcpServerRequest(
                name: McpServerPreset.tavily.name,
                url: McpServerPreset.tavily.url,
                authType: McpServerPreset.tavily.authType,
                headers: ["Authorization": "Bearer tvly-secret-1234a91f"]
            )
        )
        #expect(created.headers["Authorization"] == "Bearer tvly-…a91f")
        #expect(viewModel.servers.count == 1)

        // Reload and verify masked header stays masked
        await viewModel.loadServers()
        #expect(viewModel.server(id: "srv-tavily")?.headers["Authorization"] == "Bearer tvly-…a91f")

        // Test connection discovers tools
        await viewModel.testConnection(for: "srv-tavily")
        #expect(viewModel.tools(for: "srv-tavily").count == 2)
        #expect(viewModel.statusBannerByServerId["srv-tavily"]?.tone == .success)

        // Disable `extract` tool and verify server enabledToolCount updates immediately
        await viewModel.toggleTool(serverId: "srv-tavily", toolName: "extract", enabled: false)
        #expect(viewModel.tools(for: "srv-tavily").first(where: { $0.name == "extract" })?.enabled == false)
        #expect(viewModel.server(id: "srv-tavily")?.enabledToolCount == 1)

        // Failed tool toggle rolls back optimistic change cleanly
        state.withLock { $0.failNextToggle = true }
        await viewModel.toggleTool(serverId: "srv-tavily", toolName: "extract", enabled: true)
        #expect(viewModel.tools(for: "srv-tavily").first(where: { $0.name == "extract" })?.enabled == false)
        #expect(viewModel.statusBannerByServerId["srv-tavily"]?.tone == .error)

        // Delete removes server and clears local state
        let deleted = await viewModel.deleteServer(id: "srv-tavily")
        #expect(deleted == true)
        #expect(viewModel.servers.isEmpty)
        #expect(viewModel.tools(for: "srv-tavily").isEmpty)
    }

    @Test("McpServersViewModel handles OAuth DCR fallback, ASWebAuthenticationSession callback, cancellation, and sign out")
    @MainActor
    func mcpOAuthFlowDCRFallbackAndSignOut() async throws {
        let authState = OSAllocatedUnfairLock(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            func respond(_ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
                (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: status,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(json.utf8)
                )
            }

            func linearJSON(signedIn: Bool) -> String {
                """
                {
                  "id": "srv-linear",
                  "name": "Linear",
                  "slug": "linear",
                  "transport": "streamable_http",
                  "url": "https://mcp.linear.app/mcp",
                  "headers": {},
                  "enabled": true,
                  "authType": "oauth",
                  "authState": "\(signedIn ? "authenticated" : "needs_auth")",
                  "status": "\(signedIn ? "connected" : "needs_auth")",
                  "error": null,
                  "toolCount": \(signedIn ? 1 : 0),
                  "enabledToolCount": \(signedIn ? 1 : 0),
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:00:00Z"
                }
                """
            }

            switch (method, path) {
            case ("GET", "/api/v1/mcp-servers"):
                return respond(200, "[\(linearJSON(signedIn: authState.withLock { $0 }))]")

            case ("POST", "/api/v1/mcp-servers/srv-linear/auth"):
                let bodyText = String(data: Self.readRequestBody(request), encoding: .utf8) ?? ""
                if !bodyText.contains("custom-client-id") {
                    return respond(
                        400,
                        #"{"error":{"code":"bad_request","message":"Provider requires a pre-registered OAuth client ID"}}"#
                    )
                }
                return respond(200, """
                {
                  "authorizationUrl": "https://linear.app/oauth/authorize?client_id=custom-client-id&state=st-1",
                  "callbackUrl": "https://korgi.example.com/api/v1/mcp-oauth/callback",
                  "expiresAt": "2026-12-04T10:20:00Z"
                }
                """)

            case ("GET", "/api/v1/mcp-servers/srv-linear/tools"):
                if authState.withLock({ $0 }) {
                    return respond(200, """
                    [
                      { "name": "list_issues", "namespacedName": "mcp__linear__list_issues", "description": "List issues", "enabled": true }
                    ]
                    """)
                }
                return respond(200, "[]")

            case ("DELETE", "/api/v1/mcp-servers/srv-linear/auth"):
                authState.withLock { $0 = false }
                return respond(200, linearJSON(signedIn: false))

            default:
                return Self.emptyOKResponse(for: request)
            }
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let mockAuth = MockMcpWebAuthStarter()
        let viewModel = McpServersViewModel(
            apiClient: controller.apiClient,
            webAuthStarter: mockAuth
        )

        await viewModel.loadServers()
        #expect(viewModel.server(id: "srv-linear")?.status == .needsAuth)

        // 1. Without clientId, server returns 400 bad_request → ViewModel signals .needsClientCredentials
        let dcrOutcome = await viewModel.startOAuthSignIn(for: "srv-linear")
        #expect(dcrOutcome == .needsClientCredentials(serverMessage: "Provider requires a pre-registered OAuth client ID"))

        // 2. User cancels ASWebAuthenticationSession → .cancelled with no error banner
        mockAuth.nextResult = .cancelled
        let cancelOutcome = await viewModel.startOAuthSignIn(
            for: "srv-linear",
            credentials: StartMcpOAuthRequest(clientId: "custom-client-id")
        )
        #expect(cancelOutcome == .cancelled)
        #expect(mockAuth.lastCallbackScheme == AppConstants.urlScheme)
        #expect(viewModel.statusBannerByServerId["srv-linear"] == nil)

        // 3. Successful callback via korgi://mcp-auth refreshes server status + tools
        authState.withLock { $0 = true }
        mockAuth.nextResult = .callback(
            try #require(URL(string: "korgi://mcp-auth?status=success&serverId=srv-linear"))
        )
        let successOutcome = await viewModel.startOAuthSignIn(
            for: "srv-linear",
            credentials: StartMcpOAuthRequest(clientId: "custom-client-id", clientSecret: "secret-123")
        )
        #expect(successOutcome == .authenticated)
        #expect(viewModel.server(id: "srv-linear")?.authState == .authenticated)
        #expect(viewModel.tools(for: "srv-linear").map(\.name) == ["list_issues"])
        #expect(viewModel.statusBannerByServerId["srv-linear"]?.tone == .success)

        // 4. Sign out revokes tokens and clears discovered tools
        await viewModel.signOutOAuth(for: "srv-linear")
        #expect(viewModel.server(id: "srv-linear")?.authState == .needsAuth)
        #expect(viewModel.tools(for: "srv-linear").isEmpty)
        #expect(viewModel.statusBannerByServerId["srv-linear"]?.tone == .info)

        // 5. Unrecognized or mismatched OAuth callbacks are rejected instead of reporting success
        mockAuth.nextResult = .callback(try #require(URL(string: "korgi://unrelated")))
        let unrelatedOutcome = await viewModel.startOAuthSignIn(
            for: "srv-linear",
            credentials: StartMcpOAuthRequest(clientId: "custom-client-id")
        )
        if case .failed = unrelatedOutcome {
            #expect(viewModel.statusBannerByServerId["srv-linear"]?.tone == .error)
        } else {
            Issue.record("Expected .failed for unrecognized callback, got \(unrelatedOutcome)")
        }

        mockAuth.nextResult = .callback(
            try #require(URL(string: "korgi://mcp-auth?status=success&serverId=srv-other"))
        )
        let mismatchedOutcome = await viewModel.startOAuthSignIn(
            for: "srv-linear",
            credentials: StartMcpOAuthRequest(clientId: "custom-client-id")
        )
        if case .failed = mismatchedOutcome {
            #expect(viewModel.statusBannerByServerId["srv-linear"]?.tone == .error)
            #expect(viewModel.statusBannerByServerId["srv-other"] == nil)
        } else {
            Issue.record("Expected .failed for mismatched serverId callback, got \(mismatchedOutcome)")
        }

        // 6. Success callback must verify server authState == .authenticated after refresh
        authState.withLock { $0 = false }
        mockAuth.nextResult = .callback(
            try #require(URL(string: "korgi://mcp-auth?status=success&serverId=srv-linear"))
        )
        let unconfirmedOutcome = await viewModel.startOAuthSignIn(
            for: "srv-linear",
            credentials: StartMcpOAuthRequest(clientId: "custom-client-id")
        )
        if case .failed = unconfirmedOutcome {
            #expect(viewModel.statusBannerByServerId["srv-linear"]?.tone == .error)
        } else {
            Issue.record("Expected .failed when server still reports needs_auth, got \(unconfirmedOutcome)")
        }
    }

    @Test("McpServersViewModel isolates concurrent tool rollbacks and prevents testConnection refresh from restoring deleted servers")
    @MainActor
    func mcpConcurrentToolRollbackAndDeleteRaceSafety() async throws {
        let searchToggleEntered = AsyncTestSignal()
        let releaseSearchToggle = DispatchSemaphore(value: 0)
        let staleListEntered = AsyncTestSignal()
        let releaseStaleList = DispatchSemaphore(value: 0)
        let listCallCount = OSAllocatedUnfairLock(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            func respond(_ status: Int, _ json: String) -> (HTTPURLResponse, Data) {
                (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: status,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(json.utf8)
                )
            }

            let srvJSON = """
            {
              "id": "srv-1",
              "name": "Tavily",
              "slug": "tavily",
              "transport": "streamable_http",
              "url": "https://mcp.tavily.com/mcp/",
              "headers": {},
              "enabled": true,
              "authType": "none",
              "authState": "none",
              "status": "connected",
              "error": null,
              "toolCount": 2,
              "enabledToolCount": 2,
              "createdAt": "2026-12-04T10:00:00Z",
              "updatedAt": "2026-12-04T10:00:00Z"
            }
            """

            switch (method, path) {
            case ("GET", "/api/v1/mcp-servers"):
                let callNumber = listCallCount.withLock { count -> Int in
                    count += 1
                    return count
                }
                if callNumber == 2 {
                    // Simulate slow list refresh inside testConnection while deleteServer runs concurrently
                    staleListEntered.signal()
                    _ = releaseStaleList.wait(timeout: .now() + 2.0)
                }
                return respond(200, "[\(srvJSON)]")

            case ("GET", "/api/v1/mcp-servers/srv-1/tools"):
                return respond(200, """
                [
                  { "name": "search", "namespacedName": "mcp__tavily__search", "description": "Search", "enabled": true },
                  { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract", "enabled": true }
                ]
                """)

            case ("PUT", "/api/v1/mcp-servers/srv-1/tools/search"):
                searchToggleEntered.signal()
                _ = releaseSearchToggle.wait(timeout: .now() + 2.0)
                return respond(500, #"{"error":{"code":"internal_error","message":"Search toggle failed"}}"#)

            case ("PUT", "/api/v1/mcp-servers/srv-1/tools/extract"):
                return respond(200, """
                { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract", "enabled": false }
                """)

            case ("POST", "/api/v1/mcp-servers/srv-1/test"):
                return respond(200, """
                {
                  "status": "connected",
                  "error": null,
                  "toolCount": 2,
                  "tools": [
                    { "name": "search", "namespacedName": "mcp__tavily__search", "description": "Search", "enabled": true },
                    { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract", "enabled": false }
                  ]
                }
                """)

            case ("DELETE", "/api/v1/mcp-servers/srv-1"):
                return respond(200, #"{"ok":true}"#)

            default:
                return Self.emptyOKResponse(for: request)
            }
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseSearchToggle.signal()
            releaseStaleList.signal()
            cleanup()
        }

        let viewModel = McpServersViewModel(
            apiClient: controller.apiClient,
            webAuthStarter: MockMcpWebAuthStarter()
        )
        await viewModel.loadServers()
        await viewModel.loadTools(for: "srv-1")

        // Start toggling `search` (will hold and fail), then concurrently toggle `extract` (succeeds)
        let searchTask = Task {
            await viewModel.toggleTool(serverId: "srv-1", toolName: "search", enabled: false)
        }
        await searchToggleEntered.wait()

        await viewModel.toggleTool(serverId: "srv-1", toolName: "extract", enabled: false)
        #expect(viewModel.tools(for: "srv-1").first(where: { $0.name == "extract" })?.enabled == false)

        releaseSearchToggle.signal()
        await searchTask.value

        // `search` rolled back to true, while confirmed `extract == false` and count == 1 were preserved
        #expect(viewModel.tools(for: "srv-1").first(where: { $0.name == "search" })?.enabled == true)
        #expect(viewModel.tools(for: "srv-1").first(where: { $0.name == "extract" })?.enabled == false)
        #expect(viewModel.server(id: "srv-1")?.enabledToolCount == 1)

        // Start testConnection, pause its silent list refresh, delete the server, then let the stale list return
        let testTask = Task {
            await viewModel.testConnection(for: "srv-1")
        }
        await staleListEntered.wait()

        let deleted = await viewModel.deleteServer(id: "srv-1")
        #expect(deleted == true)
        #expect(viewModel.servers.isEmpty)

        releaseStaleList.signal()
        await testTask.value

        // Deleted server must stay deleted
        #expect(viewModel.servers.isEmpty)
    }

    // MARK: - Goal Mode ChatViewModel & Sidebar Tests

    @Test("Goal toggle sends goal=true without extra setup, streams live progress/todos, and supports steering")
    @MainActor
    func goalToggleStartStreamAndIncognitoGuard() async throws {
        let now = Date(timeIntervalSince1970: 1_796_376_000)
        let activeGoal = GoalDetail(
            id: "goal-live-1",
            chatId: "chat-goal-1",
            objective: "Benchmark parser and optimize hot path",
            status: .active,
            maxCostUsd: 5.0,
            maxSteps: 200,
            maxDurationSeconds: 3600,
            costUsd: 0.35,
            totalSteps: 12,
            totalTokens: 9800,
            runsCount: 1,
            stagnantRuns: 0,
            elapsedSeconds: 48,
            startedAt: now,
            createdAt: now,
            updatedAt: now.addingTimeInterval(48)
        )
        let capturedSend = OSAllocatedUnfairLock<SendMessageRequest?>(initialState: nil)

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/chats/chat-goal-1/messages" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    SendMessageRequest.self,
                    from: Self.readRequestBody(request)
                )
                capturedSend.withLock { $0 = decoded }

                let goalJSON = String(data: try KorgiCoding.makeEncoder().encode(activeGoal), encoding: .utf8)!
                let sse = """
                data: {"type":"data-goal","id":"goal:goal-live-1","data":\(goalJSON)}

                data: {"type":"data-todo","id":"todo:chat-goal-1","data":{"id":"todo:chat-goal-1","chatId":"chat-goal-1","todos":[{"id":"td-1","content":"Profile parser","status":"completed","priority":"high","position":0,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:00:10Z"},{"id":"td-2","content":"Optimize loop","status":"in_progress","priority":"high","position":1,"createdAt":"2026-12-03T10:00:00Z","updatedAt":"2026-12-03T10:00:10Z"}]}}

                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Working on segment 1."}

                data: {"type":"text-end","id":"t1"}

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
                            "x-stream-id": "run-goal-1",
                            "x-goal-id": "goal-live-1",
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-goal-1" {
                let detail = ChatDetail(
                    id: "chat-goal-1",
                    title: "Parser Benchmark",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(48),
                    messages: [
                        ChatMessage(id: "u1", role: .user, parts: [.text(.init(text: "Benchmark parser and optimize hot path"))], createdAt: now),
                        ChatMessage(id: "a1", role: .assistant, parts: [.text(.init(text: "Working on segment 1."))], runId: "run-goal-1", createdAt: now.addingTimeInterval(48)),
                    ],
                    todos: [
                        TodoItem(id: "td-1", content: "Profile parser", status: .completed, priority: .high, position: 0, createdAt: now, updatedAt: now),
                        TodoItem(id: "td-2", content: "Optimize loop", status: .inProgress, priority: .high, position: 1, createdAt: now, updatedAt: now),
                    ],
                    activeGoal: activeGoal
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-goal-1/stream" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let vm = ChatViewModel(controller: controller, chatId: "chat-goal-1")
        defer { vm.resetForNewChat() }

        // Incognito disables goal mode toggle and clears any enabled state.
        vm.goalModeEnabled = true
        vm.isIncognito = true
        #expect(vm.goalModeEnabled == false)
        #expect(vm.showsGoalModeToggle == false)
        vm.isIncognito = false
        #expect(vm.showsGoalModeToggle == true)

        vm.goalModeEnabled = true
        vm.composerText = "Benchmark parser and optimize hot path"
        #expect(vm.isGoalModeActiveForSend == true)
        #expect(vm.canSendCurrentMessage == true)

        await vm.sendCurrentMessage()
        await vm.waitForActiveStream()

        let sent = try #require(capturedSend.withLock { $0 })
        #expect(sent.goal == true)
        #expect(vm.goalModeEnabled == false)
        #expect(vm.activeGoal?.id == "goal-live-1")
        #expect(vm.activeGoal?.status == .active)
        #expect(vm.activeGoal?.displaySegmentCount == 2)
        #expect(vm.activeGoal?.costUsd == 0.35)
        #expect(vm.goalTodoProgress.completed == 1)
        #expect(vm.goalTodoProgress.totalActive == 2)
        // Goal toggle is hidden while an active goal owns the chat; composer stays open for steering.
        #expect(vm.showsGoalModeToggle == false)
        #expect(vm.hasVisibleGoalBanner == true)
    }

    @Test("Goal banner Pause, +Continue budget extension on budget_reached, Cancel, and sidebar realtime sync")
    @MainActor
    func goalPauseExtendResumeCancelAndSidebarSync() async throws {
        let now = Date(timeIntervalSince1970: 1_796_377_000)
        let activeGoal = GoalDetail(
            id: "goal-ctrl-1",
            chatId: "chat-ctrl-1",
            objective: "Generate release notes and verify links",
            status: .active,
            maxCostUsd: 5.0,
            maxSteps: 200,
            maxDurationSeconds: 3600,
            costUsd: 1.25,
            totalSteps: 40,
            totalTokens: 25000,
            runsCount: 1,
            stagnantRuns: 0,
            elapsedSeconds: 180,
            startedAt: now,
            createdAt: now,
            updatedAt: now.addingTimeInterval(180)
        )
        let pausedBudgetGoal = GoalDetail(
            id: "goal-ctrl-1",
            chatId: "chat-ctrl-1",
            objective: "Generate release notes and verify links",
            status: .paused,
            pauseReason: .budgetReached,
            maxCostUsd: 5.0,
            maxSteps: 200,
            maxDurationSeconds: 3600,
            costUsd: 5.02,
            totalSteps: 190,
            totalTokens: 110000,
            runsCount: 4,
            stagnantRuns: 0,
            elapsedSeconds: 900,
            startedAt: now,
            createdAt: now,
            updatedAt: now.addingTimeInterval(900)
        )
        let resumedExtendedGoal = GoalDetail(
            id: "goal-ctrl-1",
            chatId: "chat-ctrl-1",
            objective: "Generate release notes and verify links",
            status: .active,
            pauseReason: nil,
            maxCostUsd: 10.0,
            maxSteps: 400,
            maxDurationSeconds: 7200,
            costUsd: 5.02,
            totalSteps: 190,
            totalTokens: 110000,
            runsCount: 4,
            stagnantRuns: 0,
            elapsedSeconds: 900,
            startedAt: now,
            createdAt: now,
            updatedAt: now.addingTimeInterval(905)
        )
        let cancelledGoal = GoalDetail(
            id: "goal-ctrl-1",
            chatId: "chat-ctrl-1",
            objective: "Generate release notes and verify links",
            status: .cancelled,
            pauseReason: nil,
            maxCostUsd: 10.0,
            maxSteps: 400,
            maxDurationSeconds: 7200,
            costUsd: 5.02,
            totalSteps: 190,
            totalTokens: 110000,
            runsCount: 4,
            stagnantRuns: 0,
            elapsedSeconds: 905,
            startedAt: now,
            completedAt: now.addingTimeInterval(910),
            createdAt: now,
            updatedAt: now.addingTimeInterval(910)
        )

        let capturedResumeRequest = OSAllocatedUnfairLock<ResumeGoalRequest?>(initialState: nil)
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-ctrl-1/pause" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(pausedBudgetGoal)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-ctrl-1/resume" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    ResumeGoalRequest.self,
                    from: Self.readRequestBody(request)
                )
                capturedResumeRequest.withLock { $0 = decoded }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(resumedExtendedGoal)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/goals/goal-ctrl-1/cancel" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(cancelledGoal)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-ctrl-1/stream" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "text/event-stream"])!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let chatItem = ChatListItem(
            id: "chat-ctrl-1",
            title: "Release Notes",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            activeGoalStatus: "active"
        )
        controller.cachedChatList = ChatList(today: [chatItem])

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-ctrl-1",
                title: "Release Notes",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                activeGoal: activeGoal
            )
        )
        defer { vm.resetForNewChat() }

        // 1. Pause updates both banner and sidebar indicator
        await vm.pauseActiveGoal()
        #expect(vm.activeGoal?.status == .paused)
        #expect(vm.activeGoal?.pauseReason == .budgetReached)
        #expect(controller.effectiveGoalStatus(for: controller.cachedChatList.today[0]) == "paused")

        // 2. +Continue extends budget in one tap and transitions back to active
        await vm.resumeActiveGoal(extendBudget: true)
        await vm.waitForActiveStream()
        #expect(capturedResumeRequest.withLock { $0?.extendBudget } == true)
        #expect(vm.activeGoal?.status == .active)
        #expect(vm.activeGoal?.maxCostUsd == 10.0)
        #expect(controller.effectiveGoalStatus(for: controller.cachedChatList.today[0]) == "active")

        // 3. Cancel transitions to cancelled, clears sidebar badge, and allows dismissing terminal banner
        await vm.cancelActiveGoal()
        #expect(vm.activeGoal?.status == .cancelled)
        #expect(controller.effectiveGoalStatus(for: controller.cachedChatList.today[0]) == nil)
        #expect(vm.hasVisibleGoalBanner == true)

        vm.dismissTerminalGoalBanner()
        #expect(vm.hasVisibleGoalBanner == false)

        // 4. Realtime goal.updated signal with terminal completion updates open chat banner cleanly
        let completedGoal = GoalDetail(
            id: "goal-ctrl-2",
            chatId: "chat-ctrl-1",
            objective: "Follow-up verification",
            status: .completed,
            maxCostUsd: 5.0,
            maxSteps: 200,
            maxDurationSeconds: 3600,
            costUsd: 0.80,
            totalSteps: 15,
            totalTokens: 12000,
            runsCount: 1,
            stagnantRuns: 0,
            elapsedSeconds: 60,
            summary: "All links verified cleanly.",
            startedAt: now,
            completedAt: now.addingTimeInterval(60),
            createdAt: now,
            updatedAt: now.addingTimeInterval(60)
        )
        vm.applyGoalUpdated(
            RealtimeGoalUpdatedSignal(
                chatId: "chat-ctrl-1",
                goalId: completedGoal.id,
                status: "completed",
                goal: completedGoal,
                nonce: UUID()
            )
        )
        #expect(vm.hasVisibleGoalBanner == true)
        #expect(vm.visibleGoalBannerGoal?.summary == "All links verified cleanly.")
        #expect(controller.effectiveGoalStatus(for: controller.cachedChatList.today[0]) == nil)
    }

    @Test("Goal mode edge cases: waiting question omits goal flag, targeted cancel guards ID, retry blocks ineligible goal, and duration localizes")
    @MainActor
    func goalEdgeCaseGuardsAndLocalization() async throws {
        let now = Date(timeIntervalSince1970: 1_796_378_000)
        let pendingQuestion = PendingRunRequest(
            id: "req-wait-1",
            runId: "run-wait-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-1",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Proceed?"])])],
            createdAt: now
        )
        let sentRequests = OSAllocatedUnfairLock<[SendMessageRequest]>(initialState: [])
        let cancelledGoalIds = OSAllocatedUnfairLock<[String]>(initialState: [])

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/chats/chat-edge/messages" {
                let decoded = try KorgiCoding.makeDecoder().decode(
                    SendMessageRequest.self,
                    from: Self.readRequestBody(request)
                )
                sentRequests.withLock { $0.append(decoded) }
                let sse = """
                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-wait-1"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "POST", path.hasPrefix("/api/v1/goals/"), path.hasSuffix("/cancel") {
                let id = path.replacingOccurrences(of: "/api/v1/goals/", with: "").replacingOccurrences(of: "/cancel", with: "")
                cancelledGoalIds.withLock { $0.append(id) }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data("{}".utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-edge" {
                let detail = ChatDetail(
                    id: "chat-edge",
                    title: "Edge",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    messages: [],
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

        // 1. Whitespace-padded cached goal status stays normalized for sidebar badge
        let paddedItem = ChatListItem(
            id: "chat-pad",
            title: "Padded",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0,
            activeGoalStatus: " paused "
        )
        #expect(controller.effectiveGoalStatus(for: paddedItem) == "paused")

        // 2. While waiting for a question answer, Goal toggle is hidden and reply never sends goal=true
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-edge",
                title: "Edge",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [pendingQuestion]
            )
        )
        defer { vm.resetForNewChat() }
        vm.goalModeEnabled = true
        #expect(vm.showsGoalModeToggle == false)
        vm.composerText = "Yes, proceed"
        await vm.sendCurrentMessage()
        await vm.waitForActiveStream()
        #expect(sentRequests.withLock { $0.first?.goal } == nil)

        // 3. Targeted cancel ignores an outdated goal ID when another goal owns the chat
        let goalB = GoalDetail(
            id: "goal-b",
            chatId: "chat-edge",
            objective: "Goal B",
            status: .active,
            maxCostUsd: 5.0,
            maxSteps: 200,
            maxDurationSeconds: 3600,
            startedAt: now,
            createdAt: now,
            updatedAt: now
        )
        vm.applyGoalUpdated(
            RealtimeGoalUpdatedSignal(chatId: "chat-edge", goalId: "goal-b", status: "active", goal: goalB, nonce: UUID())
        )
        await vm.cancelGoal(id: "goal-a")
        #expect(cancelledGoalIds.withLock { $0 }.isEmpty)
        #expect(vm.activeGoal?.id == "goal-b")

        // 4. Explicit goal retry while another goal is active reports error and does not send an ordinary message
        let sentCountBefore = sentRequests.withLock { $0.count }
        await vm.sendPrompt("Retry objective", startAsGoal: true)
        #expect(sentRequests.withLock { $0.count } == sentCountBefore)
        #expect(vm.inlineError != nil)

        // 5. Duration formatter respects app locale (en vs ru)
        let enDuration = GoalProgressBannerView.formatDuration(5400, locale: Locale(identifier: "en"))
        let ruDuration = GoalProgressBannerView.formatDuration(5400, locale: Locale(identifier: "ru"))
        #expect(enDuration != ruDuration)
    }

    @Test("ChatViewModel Retry resends last assistant turn prompt with fresh message ID and rejects earlier turns")
    @MainActor
    func retryLastAssistantTurnAction() async throws {
        let sentMessageIds = OSAllocatedUnfairLock<[String]>(initialState: [])
        let sentTexts = OSAllocatedUnfairLock<[String]>(initialState: [])

        let urlSession = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" && path == "/api/v1/chats/chat-retry/messages" {
                let body = Self.readRequestBody(request)
                if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let message = json["message"] as? [String: Any],
                   let id = message["id"] as? String,
                   let parts = message["parts"] as? [[String: Any]]
                {
                    sentMessageIds.withLock { $0.append(id) }
                    let text = parts.compactMap { $0["text"] as? String }.joined()
                    sentTexts.withLock { $0.append(text) }
                }
                let sse = [
                    #"data: {"type":"start","messageId":"msg-retried"}"#,
                    #"data: {"type":"text-start","id":"t1"}"#,
                    #"data: {"type":"text-delta","id":"t1","delta":"Retried answer"}"#,
                    #"data: {"type":"text-end","id":"t1"}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                    "",
                ].joined(separator: "\n\n")
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-retried"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET" && path == "/api/v1/chats/chat-retry" {
                let json = """
                {
                  "id": "chat-retry",
                  "title": "Retry Chat",
                  "modelId": "anthropic/claude-sonnet-4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:02:00Z",
                  "messages": [
                    {"id":"u1","role":"user","parts":[{"type":"text","text":"First prompt"}],"runId":"r1","isForked":false},
                    {"id":"a1","role":"assistant","parts":[{"type":"text","text":"First answer"}],"runId":"r1","isForked":false},
                    {"id":"u2","role":"user","parts":[{"type":"text","text":"Second prompt"}],"runId":"r2","isForked":false},
                    {"id":"a2","role":"assistant","parts":[{"type":"text","text":"Retried answer"}],"runId":"run-retried","isForked":false}
                  ]
                }
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(json.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: urlSession)
        defer { cleanup() }

        let now = Date()
        let firstAssistant = ChatMessage(id: "a1", role: .assistant, parts: [.text(.init(text: "First answer"))], runId: "r1")
        let lastAssistant = ChatMessage(id: "a2", role: .assistant, parts: [.text(.init(text: "Second answer"))], runId: "r2")
        let detail = ChatDetail(
            id: "chat-retry",
            title: "Retry Chat",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(id: "u1", role: .user, parts: [.text(.init(text: "First prompt"))], runId: "r1"),
                firstAssistant,
                ChatMessage(id: "u2", role: .user, parts: [.text(.init(text: "Second prompt"))], runId: "r2"),
                lastAssistant,
            ]
        )

        let vm = ChatViewModel(controller: controller, initialDetail: detail)
        #expect(!vm.canRetry(message: firstAssistant))
        #expect(vm.canRetry(message: lastAssistant))

        await vm.retryAssistantTurn(for: firstAssistant)
        #expect(sentMessageIds.withLock { $0.isEmpty })

        await vm.retryAssistantTurn(for: lastAssistant)
        await vm.waitForActiveStream()

        let ids = sentMessageIds.withLock { $0 }
        let texts = sentTexts.withLock { $0 }
        try #require(ids.count == 1)
        #expect(ids[0] != "u2")
        #expect(texts == ["Second prompt"])
        #expect(vm.thoughtDurationByRunId["run-retried"] != nil)

        // Scheduled-run boundary: Retry must not cross a data-scheduled-trigger to resend an earlier user message
        let scheduledAssistant = ChatMessage(
            id: "a-scheduled",
            role: .assistant,
            parts: [.text(.init(text: "Scheduled digest ready."))],
            runId: "run-sched-1"
        )
        let scheduledDetail = ChatDetail(
            id: "chat-scheduled-retry",
            title: "Digest",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(id: "u1", role: .user, parts: [.text(.init(text: "Earlier unrelated prompt"))], runId: "r1"),
                firstAssistant,
                ChatMessage(
                    id: "d-sched",
                    role: .data,
                    parts: [.data(.init(type: "data-scheduled-trigger", id: "trig-1", data: .object(["title": .string("Morning check")])))],
                    runId: "run-sched-1"
                ),
                scheduledAssistant,
            ]
        )
        let scheduledVM = ChatViewModel(controller: controller, initialDetail: scheduledDetail)
        #expect(!scheduledVM.canRetry(message: scheduledAssistant))
    }

    @Test("ChatViewModel Branch posts messageId, returns new ChatSummary, and enforces incognito guards")
    @MainActor
    func branchChatAndIncognitoGuards() async throws {
        let recordedBranchPaths = OSAllocatedUnfairLock<[String]>(initialState: [])
        let branchedMessageIds = OSAllocatedUnfairLock<[String]>(initialState: [])

        let urlSession = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" && path.hasSuffix("/branch") {
                recordedBranchPaths.withLock { $0.append(path) }
                let body = Self.readRequestBody(request)
                if let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
                   let msgId = json["messageId"] as? String
                {
                    branchedMessageIds.withLock { $0.append(msgId) }
                }
                if path == "/api/v1/chats/chat-src/branch" {
                    let responseJSON = """
                    {
                      "id": "chat-branched-99",
                      "botId": null,
                      "title": "Branched Chat",
                      "modelId": "anthropic/claude-sonnet-4",
                      "isIncognito": false,
                      "pinnedAt": null,
                      "createdAt": "2026-12-04T11:00:00Z",
                      "updatedAt": "2026-12-04T11:00:00Z"
                    }
                    """
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 201, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        Data(responseJSON.utf8)
                    )
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"forbidden","message":"Unexpected branch POST"}}"#.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: urlSession)
        defer { cleanup() }

        let now = Date()
        let assistantMsg = ChatMessage(
            id: "msg-a-branch",
            role: .assistant,
            parts: [.text(.init(text: "Here is the plan."))],
            runId: "run-123"
        )

        // Regular chat allows Branch, Bookmark, and Run Inspector
        let regularDetail = ChatDetail(
            id: "chat-src",
            title: "Original Chat",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(id: "msg-u-1", role: .user, parts: [.text(.init(text: "Plan this"))], runId: "run-123"),
                assistantMsg,
            ]
        )
        let regularVM = ChatViewModel(controller: controller, initialDetail: regularDetail)
        #expect(regularVM.canBranch(message: assistantMsg))
        #expect(regularVM.canInspectRun(for: assistantMsg))
        #expect(assistantMsg.canBookmark(inIncognitoChat: regularVM.isIncognito))

        let summary = await regularVM.branchChat(at: assistantMsg)
        #expect(summary?.id == "chat-branched-99")
        #expect(summary?.title == "Branched Chat")
        #expect(branchedMessageIds.withLock { $0 } == ["msg-a-branch"])

        // Incognito chat hides Branch and Bookmark while keeping Copy/Retry
        let incognitoDetail = ChatDetail(
            id: "chat-incognito",
            title: "Incognito",
            modelId: "anthropic/claude-sonnet-4",
            isIncognito: true,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(id: "msg-u-inc", role: .user, parts: [.text(.init(text: "Secret"))], runId: "run-inc"),
                assistantMsg,
            ]
        )
        let incognitoVM = ChatViewModel(controller: controller, initialDetail: incognitoDetail)
        #expect(!incognitoVM.canBranch(message: assistantMsg))
        #expect(!assistantMsg.canBookmark(inIncognitoChat: incognitoVM.isIncognito))
        let blocked = await incognitoVM.branchChat(at: assistantMsg)
        #expect(blocked == nil)
        #expect(recordedBranchPaths.withLock { $0 } == ["/api/v1/chats/chat-src/branch"])
        #expect(branchedMessageIds.withLock { $0 } == ["msg-a-branch"])
    }

    @Test("ChatViewModel updates todos, sub-agents, bot calls, and steps live over SSE and preserves them after reload")
    @MainActor
    func liveSSEAndReloadedCardsConsistency() async throws {
        let reloadRequested = OSAllocatedUnfairLock<Bool>(initialState: false)
        let allowReload = DispatchSemaphore(value: 0)

        let urlSession = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" && path == "/api/v1/chats/chat-cards/messages" {
                let sse = [
                    #"data: {"type":"start","messageId":"msg-live-1"}"#,
                    #"data: {"type":"data-step","data":{"step":"chat","status":"start"}}"#,
                    #"data: {"type":"data-todo","id":"todo:chat-cards","data":{"id":"todo:chat-cards","chatId":"chat-cards","todos":[{"id":"td-1","content":"Fetch metrics","status":"in_progress","priority":"high","position":0}]}}"#,
                    #"data: {"type":"data-subagent","id":"sub-1","data":{"id":"sub-1","runId":"sub-1","agentType":"research","description":"Compare providers","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"data-bot-call","id":"bc-1","data":{"id":"bc-1","runId":"bc-1","botId":"bot-1","botName":"Ops","botAvatar":"🛠️","prompt":"Check alerts","status":"completed","answer":"All green"}}"#,
                    #"data: {"type":"text-start","id":"t1"}"#,
                    #"data: {"type":"text-delta","id":"t1","delta":"Completed analysis."}"#,
                    #"data: {"type":"text-end","id":"t1"}"#,
                    #"data: {"type":"data-step","data":{"step":"chat","status":"end"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                    "",
                ].joined(separator: "\n\n")
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-cards-1"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET" && path == "/api/v1/chats/chat-cards" {
                reloadRequested.withLock { $0 = true }
                _ = allowReload.wait(timeout: .now() + 5)
                let json = """
                {
                  "id": "chat-cards",
                  "title": "Analysis",
                  "modelId": "anthropic/claude-sonnet-4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:01:00Z",
                  "messages": [
                    {"id":"u-1","role":"user","parts":[{"type":"text","text":"Run analysis"}],"runId":"run-cards-1","isForked":false},
                    {
                      "id":"msg-live-1",
                      "role":"assistant",
                      "parts":[{"type":"text","text":"Completed analysis."}],
                      "metadata":{
                        "runStatus":"completed",
                        "toolCalls":[
                          {"toolCallId":"c1","toolName":"task","input":{"agent_type":"research","description":"Compare providers"},"output":{"success":true,"run_id":"sub-1","agent_type":"research","description":"Compare providers","status":"completed","stop_reason":"end_turn"}},
                          {"toolCallId":"c2","toolName":"ask_bot","input":{"bot_name":"Ops","prompt":"Check alerts"},"output":{"success":true,"run_id":"bc-1","bot_id":"bot-1","bot_name":"Ops","status":"completed","answer":"All green"}}
                        ]
                      },
                      "runId":"run-cards-1",
                      "isForked":false
                    }
                  ],
                  "todos": [
                    {"id":"td-1","content":"Fetch metrics","status":"completed","priority":"high","position":0,"createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:01:00Z"}
                  ]
                }
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(json.utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: urlSession)
        defer {
            allowReload.signal()
            cleanup()
        }

        let vm = ChatViewModel(controller: controller, chatId: "chat-cards")
        await vm.sendPrompt("Run analysis")

        // Wait until SSE has finished and GET /api/v1/chats/chat-cards is blocked before releasing reload
        var reachedReload = false
        for _ in 0..<200 {
            if reloadRequested.withLock({ $0 }) {
                reachedReload = true
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(reachedReload)

        // Assert LIVE presentation from SSE before stored reload overwrites state
        let liveTurn = try #require(vm.streamingTurn)
        let livePresentation = AssistantTurnPresentation.from(streamingTurn: liveTurn)
        try #require(livePresentation.steps.count == 1)
        #expect(livePresentation.steps[0].step == "chat")
        #expect(livePresentation.steps[0].status == .complete)
        try #require(livePresentation.inlineTodos.count == 1)
        #expect(livePresentation.inlineTodos[0].status == .inProgress)
        try #require(livePresentation.subagents.count == 1)
        #expect(livePresentation.subagents[0].agentType == .research)
        try #require(livePresentation.botCalls.count == 1)
        #expect(livePresentation.botCalls[0].botName == "Ops")
        #expect(livePresentation.botCalls[0].answer == "All green")

        // Release reload and assert stored presentation separately
        allowReload.signal()
        await vm.waitForActiveStream()

        try #require(vm.todos.count == 1)
        #expect(vm.todos[0].status == .completed)
        #expect(vm.todos[0].priority == .high)

        let storedAssistant = try #require(vm.storedMessages.last(where: { $0.role == .assistant }))
        let presentation = AssistantTurnPresentation.from(message: storedAssistant)
        try #require(presentation.subagents.count == 1)
        #expect(presentation.subagents[0].agentType == .research)
        try #require(presentation.botCalls.count == 1)
        #expect(presentation.botCalls[0].botName == "Ops")
        #expect(presentation.botCalls[0].answer == "All green")
    }

    @Test("ChatViewModel hides duplicate or empty waiting assistant rows and suppresses actions on mid-turn messages")
    @MainActor
    func visibleStoredMessagesPreventsDuplicateWaitingAssistantTurn() async throws {
        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let pendingQuestion = PendingRunRequest(
            id: "req-news-1",
            runId: "run-news-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q1",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object([
                        "header": "News topic",
                        "question": "Which news?",
                        "options": .array([.object(["label": "UK news"])]),
                        "multiple": false,
                    ]),
                ]),
            ],
            createdAt: now
        )

        let userMsg = ChatMessage(
            id: "u-news-1",
            role: .user,
            parts: [.text(.init(text: "Let's search for some news"))],
            runId: "run-news-1",
            createdAt: now
        )
        let partialWaitingAssistant = ChatMessage(
            id: "a-news-1",
            role: .assistant,
            parts: [],
            metadata: [
                "runStatus": .string("waiting_input"),
                "toolCalls": .array([
                    .object([
                        "toolCallId": .string("tc-q1"),
                        "toolName": .string("question"),
                        "input": .object(["header": .string("News topic")]),
                    ]),
                ]),
            ],
            runId: "run-news-1",
            createdAt: now.addingTimeInterval(2)
        )

        let session = AppMockURLProtocol.makeSession { request in
            Self.emptyOKResponse(for: request)
        }
        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let initialDetail = ChatDetail(
            id: "chat-news",
            title: "News",
            modelId: "qwen/qwen4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now.addingTimeInterval(2),
            messages: [userMsg, partialWaitingAssistant],
            pendingRequests: [pendingQuestion]
        )

        let viewModel = ChatViewModel(controller: controller, initialDetail: initialDetail)
        defer { viewModel.resetForNewChat() }

        // Empty tool-only waiting assistant message is hidden so only user + pending question card appear
        #expect(viewModel.visibleStoredMessages.map(\.id) == ["u-news-1"])
        #expect(viewModel.shouldShowAssistantActions(for: partialWaitingAssistant) == false)

        // Completed tool-only assistant message (e.g. schedule_follow_up without prose or stopReason) is RETAINED
        let completedFollowUpOnly = ChatMessage(
            id: "a-followup-only",
            role: .assistant,
            parts: [],
            metadata: [
                "runStatus": .string("completed"),
                "toolCalls": .array([
                    .object([
                        "toolCallId": .string("tc-fu-1"),
                        "toolName": .string("schedule_follow_up"),
                        "input": .object(["title": .string("Check back tomorrow")]),
                        "output": .object(["success": .bool(true), "scheduled_for": .string("2026-12-06T09:00:00Z")]),
                    ]),
                ]),
            ],
            runId: "run-fu-1",
            createdAt: now.addingTimeInterval(5)
        )
        let detailWithToolOnly = ChatDetail(
            id: "chat-news",
            title: "News",
            modelId: "qwen/qwen4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now.addingTimeInterval(5),
            messages: [userMsg, completedFollowUpOnly],
            pendingRequests: []
        )
        let vmWithToolOnly = ChatViewModel(controller: controller, initialDetail: detailWithToolOnly)
        defer { vmWithToolOnly.resetForNewChat() }
        #expect(vmWithToolOnly.visibleStoredMessages.map(\.id) == ["u-news-1", "a-followup-only"])

        // Completed assistant message with real text IS shown and allows actions
        let completedAssistant = ChatMessage(
            id: "a-news-final",
            role: .assistant,
            parts: [.text(.init(text: "Here are today's UK news headlines."))],
            metadata: ["runStatus": .string("completed"), "stopReason": .string("end_turn")],
            runId: "run-news-2",
            createdAt: now.addingTimeInterval(10)
        )
        #expect(viewModel.shouldShowAssistantActions(for: completedAssistant) == true)
    }

    @Test("ChatStatusUpdateFormatter produces concise plain-text live updates without JSON")
    @MainActor
    func liveStatusUpdateFormatterPlainTextOnly() throws {
        defer { KorgiLocalization.resetToSystem() }
        KorgiLocalization.setLanguage(.english)

        var state = StreamingTurnState(runId: "run-1", runStatus: .running)
        let initial = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(initial?.text == "Processing…")

        // Skills tool -> plain-text "Fetching skills…"
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"tool-input-available","toolCallId":"tc-s1","toolName":"fetch_skills","input":{"scope":"all"}}"#
            )
        )
        let skillsUpdate = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(skillsUpdate?.text == "Fetching skills…")
        #expect(skillsUpdate?.text.contains("{") == false)

        // Subagent with explicit description -> uses the human-readable description directly
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-subagent","id":"sub-1","data":{"id":"sub-1","runId":"sub-1","agentType":"research","description":"Fetch current UK news headlines","status":"running"}}"#
            )
        )
        let subagentUpdate = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(subagentUpdate?.text == "Fetch current UK news headlines")

        // Complete subagent, start HTTP fetch -> host name only
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-subagent","id":"sub-1","data":{"id":"sub-1","runId":"sub-1","agentType":"research","description":"Fetch current UK news headlines","status":"completed"}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"tool-output-available","toolCallId":"tc-s1","output":{"ok":true}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"tool-input-available","toolCallId":"tc-http","toolName":"generic_http_fetch","input":{"url":"https://feeds.bbci.co.uk/news/uk/rss.xml"}}"#
            )
        )
        let httpUpdate = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(httpUpdate?.text == "Fetching feeds.bbci.co.uk…")

        // Once tool finishes and final text streams -> ticker hides cleanly
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"tool-output-available","toolCallId":"tc-http","output":{"status":200,"ok":true}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"text-start","id":"t1"}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"text-delta","id":"t1","delta":"Top UK headlines today..."}"#
            )
        )
        let whileStreamingText = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(whileStreamingText == nil)

        // If reasoning begins AFTER earlier preamble text, the status ticker reappears with "Thinking…"
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"text-end","id":"t1"}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-start","id":"r-after"}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-delta","id":"r-after","delta":"Double checking dates."}"#))
        let reasoningAfterText = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(reasoningAfterText?.text == "Thinking…")

        // Activity summary link provides concise label for opening the details sheet
        let finishedPresentation = AssistantTurnPresentation.from(streamingTurn: state)
        #expect(finishedPresentation.hasActivityDetails)
        #expect(
            TurnActivitySummaryFormatter.label(for: finishedPresentation, thoughtDurationSeconds: 7)
                == "Thought for 7 s · 2 steps"
        )
        #expect(
            TurnActivitySummaryFormatter.label(for: AssistantTurnPresentation(reasoningBlocks: ["Plan"]))
                == "Thought"
        )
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
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func signal() {
        let waiters = state.withLock { state -> [CheckedContinuation<Void, Never>] in
            state.signaled = true
            let pending = state.waiters
            state.waiters.removeAll()
            return pending
        }
        for waiter in waiters {
            waiter.resume()
        }
    }

    func wait() async {
        await withCheckedContinuation { continuation in
            let alreadySignaled = state.withLock { state -> Bool in
                if state.signaled {
                    return true
                }
                state.waiters.append(continuation)
                return false
            }
            if alreadySignaled {
                continuation.resume()
            }
        }
    }
}

private final class AppMockURLProtocol: URLProtocol, @unchecked Sendable {
    typealias Handler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let sessionHeaderKey = "X-Korgi-AppMock-Session-ID"
    private static let handlersLock = OSAllocatedUnfairLock<[String: Handler]>(initialState: [:])
    private let cancellationLock = OSAllocatedUnfairLock<Bool>(initialState: false)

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
        let request = self.request
        let handler: Handler? = if let id = request.value(forHTTPHeaderField: Self.sessionHeaderKey) {
            Self.handlersLock.withLock { $0[id] }
        } else {
            nil
        }
        guard let handler else {
            cancellationLock.withLock { isCancelled in
                guard !isCancelled else { return }
                client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            }
            return
        }
        let client = self.client
        let protocolInstance = self
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome: Result<(HTTPURLResponse, Data), Error>
            do {
                outcome = .success(try handler(request))
            } catch {
                outcome = .failure(error)
            }
            protocolInstance.cancellationLock.withLock { isCancelled in
                guard !isCancelled else { return }
                switch outcome {
                case .success(let (response, data)):
                    client?.urlProtocol(protocolInstance, didReceive: response, cacheStoragePolicy: .notAllowed)
                    client?.urlProtocol(protocolInstance, didLoad: data)
                    client?.urlProtocolDidFinishLoading(protocolInstance)
                case .failure(let error):
                    client?.urlProtocol(protocolInstance, didFailWithError: error)
                }
            }
        }
    }

    override func stopLoading() {
        cancellationLock.withLock { $0 = true }
    }
}

@MainActor
private final class MockMcpWebAuthStarter: McpWebAuthSessionStarting {
    var nextResult: McpWebAuthSessionResult = .cancelled
    var lastURL: URL?
    var lastCallbackScheme: String?

    func authenticate(
        url: URL,
        callbackURLScheme: String
    ) async throws -> McpWebAuthSessionResult {
        lastURL = url
        lastCallbackScheme = callbackURLScheme
        return nextResult
    }
}
