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
        #expect(enBundle.localizedString(forKey: "bots.action.reset_conversation", value: nil, table: nil) == "Reset conversation")
        #expect(ruBundle.localizedString(forKey: "bots.action.reset_conversation", value: nil, table: nil) == "Очистить диалог")
        #expect(enBundle.localizedString(forKey: "bots.toast.reset", value: nil, table: nil) == "Conversation reset")
        #expect(ruBundle.localizedString(forKey: "bots.toast.reset", value: nil, table: nil) == "Диалог очищен")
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
        #expect(enBundle.localizedString(forKey: "settings.mcp.action.add", value: nil, table: nil) == "Add MCP Server")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.action.add", value: nil, table: nil) == "Добавить MCP-сервер")
        #expect(enBundle.localizedString(forKey: "settings.mcp.action.test", value: nil, table: nil) == "Test Connection")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.action.test", value: nil, table: nil) == "Проверить подключение")
        #expect(enBundle.localizedString(forKey: "settings.mcp.oauth.action.sign_in", value: nil, table: nil) == "Sign In")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.oauth.action.sign_in", value: nil, table: nil) == "Войти")
        #expect(enBundle.localizedString(forKey: "settings.mcp.tools.a11y.expanded", value: nil, table: nil) == "Expanded")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.tools.a11y.expanded", value: nil, table: nil) == "Развёрнуто")
        #expect(enBundle.localizedString(forKey: "settings.mcp.tools.a11y.collapsed", value: nil, table: nil) == "Collapsed")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.tools.a11y.collapsed", value: nil, table: nil) == "Свёрнуто")
        #expect(enBundle.localizedString(forKey: "settings.mcp.tools.a11y.expand_hint", value: nil, table: nil) == "Tap to show discovered tools")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.tools.a11y.expand_hint", value: nil, table: nil) == "Нажмите, чтобы показать обнаруженные инструменты")
        #expect(enBundle.localizedString(forKey: "settings.mcp.tools.a11y.collapse_hint", value: nil, table: nil) == "Tap to hide discovered tools")
        #expect(ruBundle.localizedString(forKey: "settings.mcp.tools.a11y.collapse_hint", value: nil, table: nil) == "Нажмите, чтобы скрыть обнаруженные инструменты")
        #expect(enBundle.localizedString(forKey: "chat.nav.new_bot", value: nil, table: nil) == "New Korgi bot")
        #expect(ruBundle.localizedString(forKey: "chat.nav.new_bot", value: nil, table: nil) == "Новый бот Korgi")
        #expect(enBundle.localizedString(forKey: "chat.nav.new_menu", value: nil, table: nil) == "Create new")
        #expect(ruBundle.localizedString(forKey: "chat.nav.new_menu", value: nil, table: nil) == "Создать")
        #expect(enBundle.localizedString(forKey: "bookmarks.action.show_more", value: nil, table: nil) == "Show more")
        #expect(ruBundle.localizedString(forKey: "bookmarks.action.show_more", value: nil, table: nil) == "Показать полностью")
        #expect(enBundle.localizedString(forKey: "bookmarks.action.show_less", value: nil, table: nil) == "Show less")
        #expect(ruBundle.localizedString(forKey: "bookmarks.action.show_less", value: nil, table: nil) == "Свернуть")
        #expect(enBundle.localizedString(forKey: "bots.avatar.surprise_me", value: nil, table: nil) == "Surprise Me")
        #expect(ruBundle.localizedString(forKey: "bots.avatar.surprise_me", value: nil, table: nil) == "Случайный")
        #expect(enBundle.localizedString(forKey: "bots.avatar.category.coat", value: nil, table: nil) == "Coat")
        #expect(ruBundle.localizedString(forKey: "bots.avatar.category.coat", value: nil, table: nil) == "Окрас")
        #expect(enBundle.localizedString(forKey: "bots.avatar.headwear.wizard", value: nil, table: nil) == "Wizard")
        #expect(ruBundle.localizedString(forKey: "bots.avatar.headwear.wizard", value: nil, table: nil) == "Волшебник")
        #expect(enBundle.localizedString(forKey: "bots.avatar.eyewear.monocle", value: nil, table: nil) == "Monocle")
        #expect(ruBundle.localizedString(forKey: "bots.avatar.eyewear.monocle", value: nil, table: nil) == "Монокль")
        #expect(enBundle.localizedString(forKey: "bots.avatar.expression.blep", value: nil, table: nil) == "Blep")
        #expect(ruBundle.localizedString(forKey: "bots.avatar.expression.blep", value: nil, table: nil) == "Язычок")
        #expect(enBundle.localizedString(forKey: "chat.mermaid.title", value: nil, table: nil) == "Diagram")
        #expect(ruBundle.localizedString(forKey: "chat.mermaid.title", value: nil, table: nil) == "Диаграмма")
        #expect(enBundle.localizedString(forKey: "chat.openui.streaming", value: nil, table: nil) == "Building visual block…")
        #expect(ruBundle.localizedString(forKey: "chat.openui.streaming", value: nil, table: nil) == "Сборка визуального блока…")
        #expect(enBundle.localizedString(forKey: "chat.openui.note_placeholder", value: nil, table: nil) == "Add an optional note…")
        #expect(ruBundle.localizedString(forKey: "chat.openui.note_placeholder", value: nil, table: nil) == "Добавить примечание (необязательно)…")
        #expect(enBundle.localizedString(forKey: "common.done", value: nil, table: nil) == "Done")
        #expect(ruBundle.localizedString(forKey: "common.done", value: nil, table: nil) == "Готово")
    }

    @Test("Bundled mermaid.min.js exists for offline diagram rendering and HighlightedCodeBlockView preserves source text")
    @MainActor
    func bundledMermaidAndHighlightedCodeAttributedString() throws {
        let mermaidURL = try #require(Bundle.main.url(forResource: "mermaid.min", withExtension: "js"))
        let mermaidData = try Data(contentsOf: mermaidURL)
        #expect(mermaidData.count > 100_000)

        let swiftSample = """
        struct Greeting {
            let title = "Hello"
            func count() -> Int { 42 }
        }
        """
        let highlighted = HighlightedCodeBlockView.buildHighlightedAttributedString(
            code: swiftSample,
            language: "swift"
        )
        #expect(String(highlighted.characters) == swiftSample)
        #expect(highlighted.runs.count > 4)
    }

    @Test("MarkdownInlineFormatter allowlists safe link schemes and strips remote markdown image URLs")
    @MainActor
    func markdownInlineFormatterLinkSchemesAndImages() {
        let markdown = """
        [HTTPS](https://korgi.si/docs) [HTTP](http://localhost:8080/api) [Mail](mailto:hi@korgi.si) \
        [JS](javascript:alert(1)) [File](file:///etc/passwd) [Tel](tel:+15551234567) [Custom](korgi://chat/1) \
        ![Tracking Pixel](https://evil.example/leak?token=secret)
        """
        let attributed = MarkdownInlineFormatter.parse(markdown)

        let links = attributed.runs.compactMap { $0.link?.absoluteString }
        #expect(links.contains("https://korgi.si/docs"))
        #expect(links.contains("http://localhost:8080/api"))
        #expect(links.contains("mailto:hi@korgi.si"))
        #expect(!links.contains(where: { $0.lowercased().hasPrefix("javascript:") }))
        #expect(!links.contains(where: { $0.lowercased().hasPrefix("file:") }))
        #expect(!links.contains(where: { $0.lowercased().hasPrefix("tel:") }))
        #expect(!links.contains(where: { $0.lowercased().hasPrefix("korgi:") }))

        let imageURLs = attributed.runs.compactMap(\.imageURL)
        #expect(imageURLs.isEmpty)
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
        #expect(shortMetrics.isOverscrolledPastBottom == false)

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
        #expect(topMetrics.isOverscrolledPastBottom == false)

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
        #expect(bottomMetrics.isOverscrolledPastBottom == false)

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
        #expect(scrolledUpMetrics.isOverscrolledPastBottom == false)

        // Short chat stranded past the bottom after tall cards collapse/disappear:
        // maxScrolledY = 0, scrolledY = 176 + 134 = 310 (> 4pt past bottom).
        let strandedShort = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 176),
            contentSize: CGSize(width: 390, height: 220),
            contentInsets: insets,
            containerSize: viewport
        )
        let strandedShortMetrics = ChatScrollMetrics.make(from: strandedShort)
        #expect(strandedShortMetrics.isOverflowing == false)
        #expect(strandedShortMetrics.isOverscrolledPastBottom == true)

        // Overflowing chat stranded past its new bottom after content shrinks:
        // maxScrolledY = 800 - 590 = 210, scrolledY = 688 + 134 = 822 (> 4pt past bottom).
        let strandedOverflowing = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 688),
            contentSize: CGSize(width: 390, height: 800),
            contentInsets: insets,
            containerSize: viewport
        )
        let strandedOverflowMetrics = ChatScrollMetrics.make(from: strandedOverflowing)
        #expect(strandedOverflowMetrics.isOverflowing == true)
        #expect(strandedOverflowMetrics.isOverscrolledPastBottom == true)
        #expect(strandedOverflowMetrics.needsBottomSnap == false)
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
                let nextIndex = botsStore.withLock { $0.count + 1 }
                let created = BotSummary(
                    id: "bot-\(nextIndex)",
                    chatId: "chat-bot-\(nextIndex)",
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
                    chatId: "chat-bot-1",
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

            if method == "POST", path == "/api/v1/bots/bot-1/reset" {
                let reset = BotSummary(
                    id: "bot-1",
                    chatId: "chat-bot-1",
                    name: "Swift Coder",
                    description: "iOS specialist",
                    avatar: "🦅",
                    persona: "Write Swift 6.",
                    defaultModelId: nil,
                    unreadNotificationCount: 0,
                    waitingRunId: nil,
                    activeGoalStatus: nil,
                    lastActivityAt: now.addingTimeInterval(45),
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(30)
                )
                botsStore.withLock { list in
                    if let idx = list.firstIndex(where: { $0.id == "bot-1" }) {
                        list[idx] = reset
                    }
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(reset)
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

        // Open the bot's single canonical chat & verify ChatViewModel syncs edits, resets conversation, and resets on bot deletion
        let coderChatId = try #require(coder.chatId)
        let chatVM = ChatViewModel(
            controller: controller,
            bot: coder,
            initialDetail: ChatDetail(
                id: coderChatId,
                botId: coder.id,
                title: coder.name,
                modelId: "openai/gpt-4o-mini",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(id: "m-1", role: .user, parts: [.text(.init(text: "Hello"))], createdAt: now),
                ],
                todos: [
                    TodoItem(id: "t-1", content: "Task", status: .pending, priority: .medium, position: 0, createdAt: now, updatedAt: now),
                ]
            )
        )
        defer { chatVM.resetForNewChat() }
        #expect(chatVM.chatId == "chat-bot-1")
        #expect(chatVM.canToggleIncognito == false)
        #expect(chatVM.activeBot?.defaultModelId == "anthropic/claude-sonnet-4")

        controller.updateLocalChatWaitingState(chatId: coderChatId, waitingRunId: "run-wait-1")
        #expect(controller.isBotWaitingInput(controller.cachedBots[0]) == true)

        let edited = try await controller.updateBot(
            id: coder.id,
            UpdateBotRequest(name: .set("Swift Coder"), defaultModelId: .resetToDefault)
        )
        #expect(edited.name == "Swift Coder")
        #expect(edited.defaultModelId == nil)

        chatVM.syncActiveBot(from: controller.cachedBots)
        #expect(chatVM.activeBot?.name == "Swift Coder")
        #expect(chatVM.title == "Swift Coder")
        #expect(chatVM.activeBot?.defaultModelId == nil)
        #expect(chatVM.selectedModelId == nil)

        // Resetting the bot's conversation emits lastBotConversationResetSignal and clears messages/todos/waiting state
        let resetBot = try await controller.resetBotConversation(id: coder.id)
        #expect(controller.lastBotConversationResetSignal?.bot.id == coder.id)
        chatVM.applyConversationReset(bot: resetBot)
        #expect(chatVM.chatId == "chat-bot-1")
        #expect(chatVM.activeBot?.id == coder.id)
        #expect(chatVM.storedMessages.isEmpty)
        #expect(chatVM.todos.isEmpty)
        #expect(controller.isBotWaitingInput(controller.cachedBots[0]) == false)

        // Deleting the bot removes it from cache and resets ChatViewModel to a fresh regular chat
        try await controller.deleteBot(id: coder.id)
        #expect(controller.cachedBots.isEmpty)
        #expect(try await controller.offlineCache.loadBots(for: serverURL).isEmpty)

        // A delayed reset response after deleteBot must NOT resurrect the confirmed-deleted bot
        _ = try await controller.resetBotConversation(id: coder.id)
        #expect(controller.cachedBots.isEmpty)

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

        // Even when cachedChatList only holds regularChat, deleteBot cleans up both in-memory
        // and offline cached summaries + details for bot-del.
        controller.cachedChatList = ChatList(today: [regularChat])
        try await controller.deleteBot(id: "bot-del")

        #expect(controller.cachedBots.isEmpty)
        #expect(controller.cachedChatList.allItems.map(\.id) == ["chat-regular"])
        let remainingOfflineList = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(remainingOfflineList.allItems.map(\.id) == ["chat-regular"])
        #expect(try await controller.offlineCache.loadChatDetail(id: "chat-bot-del", for: serverURL) == nil)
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
        let sentGoalFlags = OSAllocatedUnfairLock<[Bool]>(initialState: [])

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
                    let isGoal = (json["goal"] as? Bool) ?? false
                    sentTexts.withLock { $0.append(text) }
                    sentGoalFlags.withLock { $0.append(isGoal) }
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

        // Arm Goal Mode in the composer before retrying an ordinary turn: Retry must still send an ordinary turn
        vm.goalModeEnabled = true

        await vm.retryAssistantTurn(for: lastAssistant)
        await vm.waitForActiveStream()

        let ids = sentMessageIds.withLock { $0 }
        let texts = sentTexts.withLock { $0 }
        let goalFlags = sentGoalFlags.withLock { $0 }
        try #require(ids.count == 1)
        #expect(ids[0] != "u2")
        #expect(texts == ["Second prompt"])
        #expect(goalFlags == [false])
        #expect(vm.goalModeEnabled == true)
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
        // Branched chat is optimistically added to the sidebar and seeded detail carries messages immediately
        #expect(controller.cachedChatList.allItems.contains(where: { $0.id == "chat-branched-99" }))
        if let summary {
            let seeded = regularVM.seededBranchedDetail(for: summary, upTo: assistantMsg.id)
            #expect(seeded.messages.map(\.id) == ["msg-u-1", "msg-a-branch"])
            #expect(seeded.messages.allSatisfy { $0.isForked && $0.bookmarkedAt == nil && $0.runId == nil })
            let branchedVM = ChatViewModel(controller: controller, initialDetail: seeded)
            #expect(branchedVM.hasMessages)
            #expect(branchedVM.hasResolvedInitialMessages)
        }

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
        #expect(vm.showsDockedTodoStrip == false)

        let storedAssistant = try #require(vm.storedMessages.last(where: { $0.role == .assistant }))
        let presentation = AssistantTurnPresentation.from(message: storedAssistant)
        try #require(presentation.subagents.count == 1)
        #expect(presentation.subagents[0].agentType == .research)
        try #require(presentation.botCalls.count == 1)
        #expect(presentation.botCalls[0].botName == "Ops")
        #expect(presentation.botCalls[0].answer == "All green")
    }

    @Test("Docked todo strip is run-scoped: hides stale failed-routine todos on idle and new turns, and demotes in-progress while waiting")
    @MainActor
    func showsDockedTodoStripLifecycle() async throws {
        let now = Date(timeIntervalSince1970: 1_796_372_000)

        func makeTodo(id: String, status: TodoStatus, position: Int) -> TodoItem {
            TodoItem(
                id: id,
                content: "Task \(id)",
                status: status,
                priority: .high,
                position: position,
                createdAt: now,
                updatedAt: now
            )
        }

        // 1. Idle chat with all completed / cancelled todos hides the docked strip.
        let completedTodos = [
            makeTodo(id: "t1", status: .completed, position: 0),
            makeTodo(id: "t2", status: .cancelled, position: 1),
        ]
        let emptySession = AppMockURLProtocol.makeSession { Self.emptyOKResponse(for: $0) }
        let (controller1, cleanup1) = try Self.makeMockController(urlSession: emptySession)
        defer { cleanup1() }
        let idleCompletedVM = ChatViewModel(
            controller: controller1,
            initialDetail: ChatDetail(
                id: "chat-todo-done",
                title: "Routine",
                modelId: "anthropic/claude-sonnet-4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                todos: completedTodos
            )
        )
        #expect(idleCompletedVM.showsDockedTodoStrip == false)

        // 2. Idle chat with stale unfinished (.pending or .inProgress) todos from a failed routine
        //    must NOT show the docked strip or keep any task stuck in-progress.
        for unfinishedStatus in [TodoStatus.pending, TodoStatus.inProgress] {
            let staleVM = ChatViewModel(
                controller: controller1,
                initialDetail: ChatDetail(
                    id: "chat-todo-open-\(unfinishedStatus.rawValue)",
                    title: "Failed Routine",
                    modelId: "anthropic/claude-sonnet-4",
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    messages: [],
                    todos: [
                        makeTodo(id: "t1", status: .completed, position: 0),
                        makeTodo(id: "t2", status: unfinishedStatus, position: 1),
                    ]
                )
            )
            #expect(staleVM.showsDockedTodoStrip == false)
            #expect(staleVM.dockedLiveTodos.isEmpty)
        }

        // 3. Reopened chat actively waiting for user input shows unfinished todos with .inProgress demoted to .pending.
        let waitingRequest = PendingRunRequest(
            id: "req-todo-wait",
            runId: "run-todo-wait",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q",
            toolName: "question",
            payload: ["questions": .array([])],
            createdAt: now
        )
        let waitingVM = ChatViewModel(
            controller: controller1,
            initialDetail: ChatDetail(
                id: "chat-todo-waiting",
                title: "Waiting Run",
                modelId: "anthropic/claude-sonnet-4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [waitingRequest],
                todos: [
                    makeTodo(id: "t1", status: .inProgress, position: 0),
                    makeTodo(id: "t2", status: .pending, position: 1),
                ]
            )
        )
        #expect(waitingVM.showsDockedTodoStrip == true)
        #expect(waitingVM.dockedLiveTodos.map(\.status) == [.pending, .pending])

        // 4. Incognito chat or chat with a visible goal banner never shows the standalone strip.
        let incognitoVM = ChatViewModel(
            controller: controller1,
            initialDetail: ChatDetail(
                id: "chat-todo-incog",
                title: "Incognito",
                modelId: "anthropic/claude-sonnet-4",
                isIncognito: true,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                todos: [makeTodo(id: "t1", status: .inProgress, position: 0)]
            )
        )
        #expect(incognitoVM.showsDockedTodoStrip == false)

        let goalBannerVM = ChatViewModel(
            controller: controller1,
            initialDetail: ChatDetail(
                id: "chat-todo-goal",
                title: "Goal Chat",
                modelId: "anthropic/claude-sonnet-4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                todos: [makeTodo(id: "t1", status: .inProgress, position: 0)],
                activeGoal: GoalDetail(
                    id: "goal-1",
                    chatId: "chat-todo-goal",
                    objective: "Ship fix",
                    status: .active,
                    maxCostUsd: 5.0,
                    maxSteps: 100,
                    maxDurationSeconds: 1800,
                    costUsd: 0.1,
                    totalSteps: 2,
                    totalTokens: 500,
                    runsCount: 1,
                    stagnantRuns: 0,
                    elapsedSeconds: 10,
                    startedAt: now,
                    createdAt: now,
                    updatedAt: now
                )
            )
        )
        #expect(goalBannerVM.hasVisibleGoalBanner == true)
        #expect(goalBannerVM.showsDockedTodoStrip == false)

        // 4. Streaming turn that receives data-todo with all completed todos shows card live,
        //    then hides it once the turn finishes; a subsequent stream without data-todo keeps it hidden.
        let sendIndex = OSAllocatedUnfairLock<Int>(initialState: 0)
        let releaseStream = DispatchSemaphore(value: 0)
        let streamStarted = OSAllocatedUnfairLock<Bool>(initialState: false)

        let streamSession = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST" && path == "/api/v1/chats/chat-todo-stream/messages" {
                let turn = sendIndex.withLock { idx -> Int in
                    idx += 1
                    return idx
                }
                if turn == 1 {
                    let sse = [
                        #"data: {"type":"start","messageId":"msg-todo-1"}"#,
                        #"data: {"type":"data-todo","id":"todo:chat-todo-stream","data":{"id":"todo:chat-todo-stream","chatId":"chat-todo-stream","todos":[{"id":"td-1","content":"Run checks","status":"completed","priority":"high","position":0}]}}"#,
                        #"data: {"type":"text-start","id":"t1"}"#,
                        #"data: {"type":"text-delta","id":"t1","delta":"Done."}"#,
                        #"data: {"type":"text-end","id":"t1"}"#,
                        #"data: {"type":"finish","finishReason":"stop"}"#,
                        "data: [DONE]",
                        "",
                    ].joined(separator: "\n\n")
                    streamStarted.withLock { $0 = true }
                    _ = releaseStream.wait(timeout: .now() + 5)
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 200,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-td-1"]
                        )!,
                        Data(sse.utf8)
                    )
                } else {
                    let sse = [
                        #"data: {"type":"start","messageId":"msg-todo-2"}"#,
                        #"data: {"type":"text-start","id":"t2"}"#,
                        #"data: {"type":"text-delta","id":"t2","delta":"Follow up."}"#,
                        #"data: {"type":"text-end","id":"t2"}"#,
                        #"data: {"type":"finish","finishReason":"stop"}"#,
                        "data: [DONE]",
                        "",
                    ].joined(separator: "\n\n")
                    streamStarted.withLock { $0 = true }
                    _ = releaseStream.wait(timeout: .now() + 5)
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 200,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-td-2"]
                        )!,
                        Data(sse.utf8)
                    )
                }
            }
            if request.httpMethod == "GET" && path == "/api/v1/chats/chat-todo-stream" {
                let json = """
                {
                  "id": "chat-todo-stream",
                  "title": "Todo Stream",
                  "modelId": "anthropic/claude-sonnet-4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:01:00Z",
                  "messages": [
                    {"id":"u-1","role":"user","parts":[{"type":"text","text":"First"}],"runId":"run-td-1","isForked":false},
                    {"id":"msg-todo-1","role":"assistant","parts":[{"type":"text","text":"Done."}],"metadata":{"runStatus":"completed"},"runId":"run-td-1","isForked":false}
                  ],
                  "todos": [
                    {"id":"td-1","content":"Run checks","status":"completed","priority":"high","position":0,"createdAt":"2026-12-04T10:00:00Z","updatedAt":"2026-12-04T10:01:00Z"}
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

        let (streamController, cleanupStream) = try Self.makeMockController(urlSession: streamSession)
        defer {
            releaseStream.signal()
            releaseStream.signal()
            cleanupStream()
        }

        let streamVM = ChatViewModel(controller: streamController, chatId: "chat-todo-stream")
        let send1Task = Task { await streamVM.sendPrompt("First") }
        for _ in 0..<200 {
            if streamStarted.withLock({ $0 }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        releaseStream.signal()
        await send1Task.value
        await streamVM.waitForActiveStream()

        // After turn 1 completes with all completed todos, the docked strip auto-dismisses.
        try #require(streamVM.todos.count == 1)
        #expect(streamVM.todos[0].status == .completed)
        #expect(streamVM.showsDockedTodoStrip == false)

        // Check active stream with hasReceivedTodos == true shows the strip while streaming.
        let chunk = try StreamChunk.decode(
            from: #"{"type":"data-todo","id":"todo:chat-todo-stream","data":{"id":"todo:chat-todo-stream","chatId":"chat-todo-stream","todos":[{"id":"td-1","content":"Run checks","status":"completed","priority":"high","position":0}]}}"#
        )
        var liveCompletedTurn = StreamingTurnState(runId: "run-live", runStatus: .running)
        ChatStreamReducer.reduce(&liveCompletedTurn, chunk: chunk)
        #expect(liveCompletedTurn.hasReceivedTodos == true)

        // Start turn 2 (which does NOT emit data-todo) and ensure stale todos stay hidden while streaming.
        streamStarted.withLock { $0 = false }
        let send2Task = Task { await streamVM.sendPrompt("Second") }
        for _ in 0..<200 {
            if streamStarted.withLock({ $0 }) { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(streamVM.isStreaming == true)
        #expect(streamVM.streamingTurn?.hasReceivedTodos == false)
        #expect(streamVM.showsDockedTodoStrip == false)

        releaseStream.signal()
        await send2Task.value
        await streamVM.waitForActiveStream()
        #expect(streamVM.showsDockedTodoStrip == false)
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

    @Test("ChatViewModel preserves user message and shows failed turn with retry when run fails mid-stream")
    @MainActor
    func failedRunMidStreamPreservesUserMessageAndShowsTurnError() async throws {
        let recordedUserMessageId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let urlSession = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-fail-stream/messages" {
                let bodyData = Self.readRequestBody(request) ?? Data()
                if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                   let msg = json["message"] as? [String: Any],
                   let msgId = msg["id"] as? String
                {
                    recordedUserMessageId.withLock { $0 = msgId }
                }
                let runId = recordedUserMessageId.withLock { $0 } ?? "u-fail-1"
                let sse = [
                    #"data: {"type":"start","messageId":"a-fail-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(runId)","status":"running"}}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(runId)","status":"failed","stopReason":"error"}}"#,
                    #"data: {"type":"text-start","id":"t-err"}"#,
                    #"data: {"type":"text-delta","id":"t-err","delta":"Provider timed out. Please retry."}"#,
                    #"data: {"type":"text-end","id":"t-err"}"#,
                    #"data: {"type":"finish","finishReason":"error"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": runId,
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-fail-stream" {
                let userId = recordedUserMessageId.withLock { $0 } ?? "u-fail-1"
                let json = """
                {
                  "id": "chat-fail-stream",
                  "title": "New Chat",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-08T15:00:00Z",
                  "updatedAt": "2026-12-08T15:00:05Z",
                  "messages": [
                    {
                      "id": "\(userId)",
                      "role": "user",
                      "parts": [{"type": "text", "text": "Summarize this report"}],
                      "runId": "\(userId)",
                      "isForked": false
                    },
                    {
                      "id": "failed:\(userId)",
                      "role": "assistant",
                      "parts": [],
                      "metadata": {
                        "runStatus": "failed",
                        "finishReason": "error",
                        "stopReason": "error"
                      },
                      "runId": "\(userId)",
                      "isForked": false
                    }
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

        let vm = ChatViewModel(controller: controller, chatId: "chat-fail-stream")
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Summarize this report")
        // User message is visible immediately optimistically before stream finishes
        #expect(vm.visibleStoredMessages.map(\.role) == [.user])
        #expect(vm.visibleStoredMessages.first?.plainTextContent == "Summarize this report")

        await vm.waitForActiveStream()

        // After stream fails and GET /chats/{id} reconciles, BOTH the user message and failed assistant turn remain visible
        let visible = vm.visibleStoredMessages
        try #require(visible.count == 2)
        #expect(visible[0].role == .user)
        #expect(visible[0].plainTextContent == "Summarize this report")
        #expect(visible[1].role == .assistant)
        #expect(visible[1].isFailedAssistantTurn)
        #expect(visible[1].isSyntheticFailedTurn)
        #expect(vm.pendingUserMessages.isEmpty)
        #expect(vm.failedTurnErrorText(for: visible[1]) == "Provider timed out. Please retry.")
        #expect(vm.canRetry(message: visible[1]) == true)
        #expect(vm.canBranch(message: visible[1]) == false)
        #expect(visible[1].canBookmark(inIncognitoChat: false) == false)
        // Error is surfaced on the failed turn row, not duplicated in inlineError
        #expect(vm.inlineError == nil)
    }

    @Test("ChatViewModel keeps optimistic user message on pre-stream POST failure and replaces cleanly on retry")
    @MainActor
    func postFailurePreservesPendingUserMessageAndRetriesCleanly() async throws {
        let shouldFailPost = OSAllocatedUnfairLock<Bool>(initialState: true)
        let postedIds = OSAllocatedUnfairLock<[String]>(initialState: [])

        let urlSession = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-post-fail/messages" {
                let bodyData = Self.readRequestBody(request) ?? Data()
                let msgId: String = {
                    if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                       let msg = json["message"] as? [String: Any],
                       let id = msg["id"] as? String
                    {
                        return id
                    }
                    return "unknown"
                }()
                postedIds.withLock { $0.append(msgId) }

                if shouldFailPost.withLock({ $0 }) {
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 500,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "application/json"]
                        )!,
                        Data(#"{"error":{"code":"internal_error","message":"Server unavailable"}}"#.utf8)
                    )
                }

                let sse = [
                    #"data: {"type":"start","messageId":"a-ok-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-1"}"#,
                    #"data: {"type":"text-delta","id":"t-1","delta":"Recovered reply"}"#,
                    #"data: {"type":"text-end","id":"t-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": msgId,
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-post-fail" {
                let lastId = postedIds.withLock { $0.last } ?? "u-ok-1"
                let messagesJSON: String
                if shouldFailPost.withLock({ $0 }) {
                    messagesJSON = "[]"
                } else {
                    messagesJSON = """
                    [
                      {"id":"\(lastId)","role":"user","parts":[{"type":"text","text":"Check server status"}],"runId":"\(lastId)","isForked":false},
                      {"id":"a-ok-1","role":"assistant","parts":[{"type":"text","text":"Recovered reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(lastId)","isForked":false}
                    ]
                    """
                }
                let json = """
                {
                  "id": "chat-post-fail",
                  "title": "Existing Chat",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-08T15:00:00Z",
                  "updatedAt": "2026-12-08T15:00:05Z",
                  "messages": \(messagesJSON)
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

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-post-fail",
                title: "Existing Chat",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            )
        )
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Check server status")
        await vm.waitForActiveStream()

        // User message stays visible in pendingUserMessages even after POST 500
        #expect(vm.inlineError == "Server unavailable")
        #expect(vm.lastFailedPrompt == "Check server status")
        #expect(vm.pendingUserMessages.count == 1)
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Check server status"])

        // Even if a background refresh loads stored state from server before retry, pending user message stays visible
        await vm.handleForegroundResume()
        await vm.waitForActiveStream()
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Check server status"])

        // Retrying replaces the unpersisted pending message with the fresh send cleanly (no duplicate user bubbles)
        shouldFailPost.withLock { $0 = false }
        await vm.retryLastPrompt()
        await vm.waitForActiveStream()

        #expect(vm.pendingUserMessages.isEmpty)
        #expect(vm.inlineError == nil)
        #expect(vm.visibleStoredMessages.map(\.role) == [.user, .assistant])
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Check server status", "Recovered reply"])
    }

    @Test("ChatViewModel preserves failed pending user message before subsequent successful exchanges")
    @MainActor
    func retainedPendingUserMessagePreservesConversationOrder() async throws {
        let shouldFailFirst = OSAllocatedUnfairLock<Bool>(initialState: true)
        let firstFailedId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let secondSucceededId = OSAllocatedUnfairLock<String?>(initialState: nil)

        let urlSession = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-order/messages" {
                let bodyData = Self.readRequestBody(request) ?? Data()
                let msgId: String = {
                    if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                       let msg = json["message"] as? [String: Any],
                       let id = msg["id"] as? String
                    {
                        return id
                    }
                    return "unknown"
                }()

                if shouldFailFirst.withLock({ $0 }) {
                    firstFailedId.withLock { $0 = msgId }
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 500,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "application/json"]
                        )!,
                        Data(#"{"error":{"code":"internal_error","message":"Temporary failure"}}"#.utf8)
                    )
                }

                secondSucceededId.withLock { $0 = msgId }
                let sse = [
                    #"data: {"type":"start","messageId":"a-order-2"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-order-2"}"#,
                    #"data: {"type":"text-delta","id":"t-order-2","delta":"Second reply"}"#,
                    #"data: {"type":"text-end","id":"t-order-2"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": msgId,
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-order" {
                let secondId = secondSucceededId.withLock { $0 } ?? "u-order-2"
                let json = """
                {
                  "id": "chat-order",
                  "title": "Order Test",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-08T15:00:00Z",
                  "updatedAt": "2026-12-08T15:00:05Z",
                  "messages": [
                    {"id":"prior-u","role":"user","parts":[{"type":"text","text":"Earlier prompt"}],"runId":"prior-run","isForked":false},
                    {"id":"prior-a","role":"assistant","parts":[{"type":"text","text":"Earlier reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"prior-run","isForked":false},
                    {"id":"\(secondId)","role":"user","parts":[{"type":"text","text":"Message B"}],"runId":"\(secondId)","isForked":false},
                    {"id":"a-order-2","role":"assistant","parts":[{"type":"text","text":"Second reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(secondId)","isForked":false}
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

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let priorUser = ChatMessage(id: "prior-u", role: .user, parts: [.text(.init(text: "Earlier prompt"))], runId: "prior-run", createdAt: now)
        let priorAssistant = ChatMessage(
            id: "prior-a",
            role: .assistant,
            parts: [.text(.init(text: "Earlier reply"))],
            metadata: ["runStatus": .string("completed"), "stopReason": .string("end_turn")],
            runId: "prior-run",
            createdAt: now.addingTimeInterval(1)
        )
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-order",
                title: "Order Test",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [priorUser, priorAssistant]
            )
        )
        defer { vm.resetForNewChat() }

        // Message A fails with HTTP 500
        await vm.sendPrompt("Message A")
        await vm.waitForActiveStream()
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Earlier prompt", "Earlier reply", "Message A"])

        // User sends Message B without retrying A; B succeeds and reconciles from server
        shouldFailFirst.withLock { $0 = false }
        await vm.sendPrompt("Message B")
        await vm.waitForActiveStream()

        let failedAId = try #require(firstFailedId.withLock { $0 })
        #expect(vm.pendingUserMessages.map(\.id) == [failedAId])
        #expect(
            vm.visibleStoredMessages.map(\.plainTextContent)
                == ["Earlier prompt", "Earlier reply", "Message A", "Message B", "Second reply"]
        )
    }

    @Test("ChatViewModel failed enqueue onto active run does not mark completed active run as failed")
    @MainActor
    func failedEnqueueDoesNotMarkActiveRunAsFailed() async throws {
        let activeStreamEntered = AsyncTestSignal()
        let releaseActiveStream = DispatchSemaphore(value: 0)
        let activeRunId = OSAllocatedUnfairLock<String?>(initialState: nil)

        let urlSession = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-enqueue-fail/messages" {
                let bodyData = Self.readRequestBody(request) ?? Data()
                let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any]
                let msg = json?["message"] as? [String: Any]
                let msgId = msg?["id"] as? String ?? "u-main"
                let parts = msg?["parts"] as? [[String: Any]]
                let text = parts?.first?["text"] as? String ?? ""

                if text == "Follow up" {
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 500,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "application/json"]
                        )!,
                        Data(#"{"error":{"code":"internal_error","message":"Queue full"}}"#.utf8)
                    )
                }

                activeRunId.withLock { $0 = msgId }
                activeStreamEntered.signal()
                if releaseActiveStream.wait(timeout: .now() + 2.0) == .timedOut {
                    Issue.record("Timed out waiting to release active stream")
                    throw URLError(.timedOut)
                }
                let sse = [
                    #"data: {"type":"start","messageId":"a-main"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-main"}"#,
                    #"data: {"type":"text-delta","id":"t-main","delta":"Primary answer"}"#,
                    #"data: {"type":"text-end","id":"t-main"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": msgId,
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-enqueue-fail" {
                let runId = activeRunId.withLock { $0 } ?? "u-main"
                let json = """
                {
                  "id": "chat-enqueue-fail",
                  "title": "Active Chat",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-08T15:00:00Z",
                  "updatedAt": "2026-12-08T15:00:05Z",
                  "messages": [
                    {"id":"\(runId)","role":"user","parts":[{"type":"text","text":"Primary prompt"}],"runId":"\(runId)","isForked":false},
                    {"id":"a-main","role":"assistant","parts":[{"type":"text","text":"Primary answer"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(runId)","isForked":false}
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
            releaseActiveStream.signal()
            cleanup()
        }

        let vm = ChatViewModel(controller: controller, chatId: "chat-enqueue-fail")
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Primary prompt")
        try await activeStreamEntered.wait(timeout: .seconds(2))
        #expect(vm.isStreaming == true)

        // Enqueuing a follow-up fails and sets inlineError
        await vm.sendPrompt("Follow up")
        #expect(vm.inlineError == "Queue full")
        #expect(vm.composerText == "Follow up")

        // Active run completes successfully; must NOT record Primary prompt as failed
        releaseActiveStream.signal()
        await vm.waitForActiveStream()

        #expect(vm.lastFailedPrompt == nil)
        #expect(vm.inlineError == "Queue full")
        let runId = try #require(activeRunId.withLock { $0 })
        #expect(vm.failedTurnErrorByRunId[runId] == nil)
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Primary prompt", "Primary answer"])
    }

    @Test("ChatViewModel prioritizes stream transport error over partial response text and reconciles failed turn on later reload")
    @MainActor
    func transportErrorAfterPartialTextAndDeferredReconciliation() async throws {
        let shouldFailGet = OSAllocatedUnfairLock<Bool>(initialState: true)
        let recordedUserId = OSAllocatedUnfairLock<String?>(initialState: nil)

        let urlSession = AppMockURLProtocol.makeStreamSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-transport-fail/messages" {
                let bodyData = Self.readRequestBody(request) ?? Data()
                let msgId: String = {
                    if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                       let msg = json["message"] as? [String: Any],
                       let id = msg["id"] as? String
                    {
                        return id
                    }
                    return "u-tx-1"
                }()
                recordedUserId.withLock { $0 = msgId }
                let partialSse = [
                    #"data: {"type":"start","messageId":"a-tx-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-tx"}"#,
                    #"data: {"type":"text-delta","id":"t-tx","delta":"Partial assistant output before drop"}"#,
                ].joined(separator: "\n\n") + "\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": msgId,
                        ]
                    )!,
                    Data(partialSse.utf8),
                    URLError(.networkConnectionLost)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-transport-fail" {
                if shouldFailGet.withLock({ $0 }) {
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!,
                        Data(),
                        URLError(.notConnectedToInternet)
                    )
                }
                let userId = recordedUserId.withLock { $0 } ?? "u-tx-1"
                let json = """
                {
                  "id": "chat-transport-fail",
                  "title": "Transport Failure",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-08T15:00:00Z",
                  "updatedAt": "2026-12-08T15:00:05Z",
                  "messages": [
                    {"id":"\(userId)","role":"user","parts":[{"type":"text","text":"Check network drop"}],"runId":"\(userId)","isForked":false},
                    {"id":"failed:\(userId)","role":"assistant","parts":[],"metadata":{"runStatus":"failed","finishReason":"error","stopReason":"error"},"runId":"\(userId)","isForked":false}
                  ]
                }
                """
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(json.utf8),
                    nil
                )
            }
            let (resp, data) = Self.emptyOKResponse(for: request)
            return (resp, data, nil)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: urlSession)
        defer { cleanup() }

        let vm = ChatViewModel(controller: controller, chatId: "chat-transport-fail")
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Check network drop")
        await vm.waitForActiveStream()

        let expectedTransportError = URLError(.networkConnectionLost).localizedDescription
        let runId = try #require(recordedUserId.withLock { $0 })
        // Transport error must take precedence over partial assistant text, and pending user message stays visible
        #expect(vm.inlineError == expectedTransportError)
        #expect(vm.failedTurnErrorByRunId[runId] == expectedTransportError)
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Check network drop"])

        // When network recovers and foreground resume reloads the stored failed turn, inlineError clears so only the failed-turn card displays
        shouldFailGet.withLock { $0 = false }
        await vm.handleForegroundResume()
        await vm.waitForActiveStream()

        #expect(vm.inlineError == nil)
        #expect(vm.lastFailedPrompt == nil)
        #expect(vm.pendingUserMessages.isEmpty)
        let visible = vm.visibleStoredMessages
        try #require(visible.count == 2)
        #expect(visible[0].plainTextContent == "Check network drop")
        #expect(visible[1].isFailedAssistantTurn)
        #expect(vm.failedTurnErrorText(for: visible[1]) == expectedTransportError)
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

        // Telemetry-only events (such as data-todo) arriving mid-prose must not resurrect "Processing…"
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"data-todo","data":{"items":[{"id":"td-1","content":"Summarize headlines","status":"completed","position":0}]}}"#
            )
        )
        ChatStreamReducer.reduce(
            &state,
            chunk: try StreamChunk.decode(
                from: #"{"type":"text-delta","id":"t1","delta":" More details follow."}"#
            )
        )
        let whileStreamingAfterTelemetry = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(whileStreamingAfterTelemetry == nil)

        // If reasoning begins AFTER earlier preamble text, the status ticker reappears with "Thinking…"
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"text-end","id":"t1"}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-start","id":"r-after"}"#))
        let thinkingFallback = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(thinkingFallback?.text == "Thinking…")
        #expect(thinkingFallback?.isThinking == true)
        #expect(thinkingFallback?.id == "thinking")

        // Streaming reasoning snippet replaces "Thinking…" inline with a stable snippet id
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-delta","id":"r-after","delta":"Double checking dates."}"#))
        let reasoningAfterText = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(reasoningAfterText?.text == "Double checking dates.")
        #expect(reasoningAfterText?.isThinking == true)
        #expect(reasoningAfterText?.id == "thinking.snippet")

        // Elapsed seconds are rendered separately in the ticker, keeping text and id stable
        let reasoningWithElapsed = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state,
            elapsedSeconds: 4
        )
        let reasoningNextTick = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state,
            elapsedSeconds: 5
        )
        #expect(reasoningWithElapsed?.text == "Double checking dates.")
        #expect(reasoningNextTick?.text == "Double checking dates.")
        #expect(reasoningWithElapsed?.id == reasoningNextTick?.id)

        // Markdown heading promotes inline with its own transition id so new headings slide in
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-delta","id":"r-after","delta":"\n\n**Checking links**\nStripping params."}"#))
        let reasoningHeading = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state
        )
        #expect(reasoningHeading?.text == "Checking links")
        #expect(reasoningHeading?.isThinking == true)
        #expect(reasoningHeading?.id == "thinking.headline:Checking links")
        #expect(reasoningHeading?.id != reasoningAfterText?.id)

        // Once reasoning ends and answer text starts streaming, ticker collapses to nil so
        // TurnActivitySummaryLink takes over with "Thought for Xs"
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"reasoning-end","id":"r-after"}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"text-start","id":"t2"}"#))
        ChatStreamReducer.reduce(&state, chunk: try StreamChunk.decode(from: #"{"type":"text-delta","id":"t2","delta":"Confirmed."}"#))
        let collapsedToAnswer = ChatStatusUpdateFormatter.resolve(
            from: AssistantTurnPresentation.from(streamingTurn: state),
            turn: state,
            elapsedSeconds: 4
        )
        #expect(collapsedToAnswer == nil)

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
        try await searchToggleEntered.wait()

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
        try await staleListEntered.wait()

        let deleted = await viewModel.deleteServer(id: "srv-1")
        #expect(deleted == true)
        #expect(viewModel.servers.isEmpty)

        releaseStaleList.signal()
        await testTask.value

        // Deleted server must stay deleted
        #expect(viewModel.servers.isEmpty)
    }

    @Test("McpServerDetailView tools summary reflects loading, counts, and status empty states")
    @MainActor
    func mcpDetailToolsSummarySubtitle() {
        defer { KorgiLocalization.resetToSystem() }
        KorgiLocalization.setLanguage(.english)

        let now = Date()
        let connectedServer = McpServerResponse(
            id: "srv-1",
            name: "Linear",
            slug: "linear",
            url: "https://mcp.linear.app/mcp",
            enabled: true,
            authType: .oauth,
            authState: .authenticated,
            status: .connected,
            toolCount: 12,
            enabledToolCount: 10,
            createdAt: now,
            updatedAt: now
        )
        let loadedTools = [
            McpToolInfo(name: "list_issues", namespacedName: "mcp__linear__list_issues", description: nil, enabled: true),
            McpToolInfo(name: "create_issue", namespacedName: "mcp__linear__create_issue", description: nil, enabled: false),
            McpToolInfo(name: "get_issue", namespacedName: "mcp__linear__get_issue", description: nil, enabled: true)
        ]

        // Loading before tools arrive shows loading text
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: connectedServer,
                tools: [],
                isLoadingTools: true,
                hasLoadedTools: false
            ) == "Loading tools…"
        )

        // Loaded tools use live enabled/total counts even while refreshing
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: connectedServer,
                tools: loadedTools,
                isLoadingTools: true,
                hasLoadedTools: true
            ) == "2 of 3 tools enabled"
        )

        // Before tools are fetched, server metadata counts are shown for active connected servers
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: connectedServer,
                tools: [],
                isLoadingTools: false,
                hasLoadedTools: false
            ) == "10 of 12 tools enabled"
        )

        // Once loaded with zero tools, falls back to empty state instead of stale server metadata count
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: connectedServer,
                tools: [],
                isLoadingTools: false,
                hasLoadedTools: true
            ) == "No tools discovered yet"
        )

        // Disabled server shows disabled empty title even if server response reports historical toolCount
        let disabledServer = McpServerResponse(
            id: "srv-2",
            name: "Disabled",
            slug: "disabled",
            url: "https://example.com/mcp",
            enabled: false,
            authType: .none,
            authState: .none,
            status: .disabled,
            toolCount: 8,
            enabledToolCount: 8,
            createdAt: now,
            updatedAt: now
        )
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: disabledServer,
                tools: [],
                isLoadingTools: false,
                hasLoadedTools: false
            ) == "Server is disabled"
        )

        // Needs-auth server shows auth empty title
        let needsAuthServer = McpServerResponse(
            id: "srv-3",
            name: "OAuth",
            slug: "oauth",
            url: "https://example.com/mcp",
            enabled: true,
            authType: .oauth,
            authState: .needsAuth,
            status: .needsAuth,
            toolCount: 5,
            enabledToolCount: 5,
            createdAt: now,
            updatedAt: now
        )
        #expect(
            McpServerDetailView.toolsSummarySubtitle(
                for: needsAuthServer,
                tools: [],
                isLoadingTools: false,
                hasLoadedTools: false
            ) == "Sign in to discover tools"
        )
    }

    // MARK: - App Test Helpers

    @MainActor
    fileprivate static func makeMockController(urlSession: URLSession) throws -> (AppSessionController, () -> Void) {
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
            AppMockURLProtocol.removeHandler(for: urlSession)
            urlSession.getAllTasks { tasks in
                for task in tasks {
                    task.cancel()
                }
            }
            defaults.removePersistentDomain(forName: suiteName)
        })
    }

    @Test("Sidebar renameChat and deleteChat update cachedChatList optimistically before server responds and roll back on error")
    @MainActor
    func optimisticSidebarRenameAndDeleteWithRollback() async throws {
        let now = Date()
        let renameEntered = AsyncTestSignal()
        let releaseRename = DispatchSemaphore(value: 0)
        let deleteEntered = AsyncTestSignal()
        let releaseDelete = DispatchSemaphore(value: 0)
        let failDelete = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "PATCH", path == "/api/v1/chats/chat-1" {
                renameEntered.signal()
                _ = releaseRename.wait(timeout: .now() + 2.0)
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"internal_error","message":"boom"}}"#.utf8)
                )
            }

            if method == "DELETE", path == "/api/v1/chats/chat-1" {
                deleteEntered.signal()
                _ = releaseDelete.wait(timeout: .now() + 2.0)
                if failDelete.withLock({ $0 }) {
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        Data(#"{"error":{"code":"conflict","message":"active run"}}"#.utf8)
                    )
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer {
            releaseRename.signal()
            releaseDelete.signal()
            cleanup()
        }

        let item = ChatListItem(
            id: "chat-1",
            title: "Original Title",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0
        )
        controller.cachedChatList = ChatList(today: [item])

        // 1. Optimistic rename updates immediately while PATCH is still blocked, then rolls back on 500
        let renameTask = Task { try await controller.renameChat(id: "chat-1", title: "Renamed Instantly") }
        try await renameEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.today.first?.title == "Renamed Instantly")
        releaseRename.signal()
        do {
            try await renameTask.value
            Issue.record("Expected rename to fail")
        } catch {}
        #expect(controller.cachedChatList.today.first?.title == "Original Title")

        // 2. Optimistic delete removes row immediately while DELETE is blocked, then rolls back on 409 conflict
        failDelete.withLock { $0 = true }
        let failedDeleteTask = Task { try await controller.deleteChat(id: "chat-1") }
        try await deleteEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.allItems.isEmpty)
        releaseDelete.signal()
        do {
            try await failedDeleteTask.value
            Issue.record("Expected delete to fail with conflict")
        } catch {}
        #expect(controller.cachedChatList.allItems.map(\.id) == ["chat-1"])

        // 3. New chat vs existing chat without initialDetail initial-resolution flag
        let freshVM = ChatViewModel(controller: controller)
        #expect(freshVM.hasResolvedInitialMessages)
        let uncachedExistingVM = ChatViewModel(controller: controller, chatId: "chat-1")
        #expect(!uncachedExistingVM.hasResolvedInitialMessages)
    }

    @Test("Transactional optimistic updates: confirmed base + overlay isolates pending deletes, overlapping renames, first-send rows, and stale refreshes")
    @MainActor
    func transactionalOptimisticMutationInvariants() async throws {
        let now = Date()
        let botDeleteEntered = AsyncTestSignal()
        let releaseBotDelete = DispatchSemaphore(value: 0)
        let sessionRefreshEntered = AsyncTestSignal()
        let releaseSessionRefresh = DispatchSemaphore(value: 0)
        let renameEntered = AsyncTestSignal()
        let releaseRename = DispatchSemaphore(value: 0)
        let secondRenameEntered = AsyncTestSignal()
        let releaseSecondRename = DispatchSemaphore(value: 0)
        let deleteChatEntered = AsyncTestSignal()
        let releaseDeleteChat = DispatchSemaphore(value: 0)
        let firstSendEntered = AsyncTestSignal()
        let releaseFirstSend = DispatchSemaphore(value: 0)
        let chatsRequestCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let renameRequestCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let blockFirstChatsFetch = OSAllocatedUnfairLock<Bool>(initialState: true)
        let failDeleteChat = OSAllocatedUnfairLock<Bool>(initialState: false)
        let chatDeletedOnServer = OSAllocatedUnfairLock<Bool>(initialState: false)

        let botA = BotSummary(id: "bot-a", chatId: "chat-bot-a", name: "BotA", createdAt: now, updatedAt: now)
        let botB = BotSummary(id: "bot-b", chatId: "chat-bot-b", name: "BotB", createdAt: now, updatedAt: now)
        let regularChat = ChatListItem(
            id: "chat-tx-1",
            title: "Server Title",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0
        )

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "DELETE", path == "/api/v1/bots/bot-b" {
                botDeleteEntered.signal()
                if releaseBotDelete.wait(timeout: .now() + 2.0) == .timedOut {
                    Issue.record("Timed out waiting to release DELETE /api/v1/bots/bot-b")
                    throw URLError(.timedOut)
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"conflict","message":"active run"}}"#.utf8)
                )
            }

            if method == "POST", path == "/api/v1/bots/bot-a/reset" {
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(botA)
                )
            }

            if method == "GET", path == "/api/v1/chats" {
                let count = chatsRequestCount.withLock { c -> Int in
                    c += 1
                    return c
                }
                if count == 1 && blockFirstChatsFetch.withLock({ $0 }) {
                    sessionRefreshEntered.signal()
                    if releaseSessionRefresh.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release stale GET /api/v1/chats")
                        throw URLError(.timedOut)
                    }
                    // Stale pre-deletion snapshot still includes regularChat
                    let list = ChatList(today: [regularChat])
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        try KorgiCoding.makeEncoder().encode(list)
                    )
                }
                let deleted = chatDeletedOnServer.withLock { $0 }
                let list = ChatList(today: deleted ? [] : [regularChat])
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(list)
                )
            }

            if method == "DELETE", path == "/api/v1/chats/chat-tx-1" {
                if failDeleteChat.withLock({ $0 }) {
                    deleteChatEntered.signal()
                    if releaseDeleteChat.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release DELETE /api/v1/chats/chat-tx-1")
                        throw URLError(.timedOut)
                    }
                    return (
                        HTTPURLResponse(url: request.url!, statusCode: 409, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                        Data(#"{"error":{"code":"conflict","message":"active run"}}"#.utf8)
                    )
                }
                chatDeletedOnServer.withLock { $0 = true }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"ok":true}"#.utf8)
                )
            }

            if method == "PATCH", path == "/api/v1/chats/chat-tx-1" {
                let count = renameRequestCount.withLock { c -> Int in
                    c += 1
                    return c
                }
                if count == 1 {
                    renameEntered.signal()
                    if releaseRename.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release first PATCH /api/v1/chats/chat-tx-1")
                        throw URLError(.timedOut)
                    }
                } else {
                    secondRenameEntered.signal()
                    if releaseSecondRename.wait(timeout: .now() + 2.0) == .timedOut {
                        Issue.record("Timed out waiting to release second PATCH /api/v1/chats/chat-tx-1")
                        throw URLError(.timedOut)
                    }
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"internal_error","message":"failed"}}"#.utf8)
                )
            }

            if method == "POST", path.hasPrefix("/api/v1/chats/"), path.hasSuffix("/messages") {
                firstSendEntered.signal()
                if releaseFirstSend.wait(timeout: .now() + 2.0) == .timedOut {
                    Issue.record("Timed out waiting to release POST /messages")
                    throw URLError(.timedOut)
                }
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(#"{"error":{"code":"internal_error","message":"failed before create"}}"#.utf8)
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
            releaseBotDelete.signal()
            releaseSessionRefresh.signal()
            releaseRename.signal()
            releaseSecondRename.signal()
            releaseDeleteChat.signal()
            releaseFirstSend.signal()
            cleanup()
        }
        let serverURL = try #require(controller.activeSession?.serverURL)

        // 1. Optimistic deleteBot hides botB without marking confirmed, preserves active draft,
        //    and sibling resetBotConversation(botA) persists confirmed inventory still retaining botB.
        controller.cachedBots = [botA, botB]
        let botVM = ChatViewModel(controller: controller, chatId: "chat-bot-b", initialTitle: botB.name, botId: botB.id, bot: botB)
        botVM.composerText = "Important unsent draft"

        let botDeleteTask = Task { try await controller.deleteBot(id: botB.id) }
        try await botDeleteEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedBots.map(\.id) == [botA.id])
        #expect(!controller.confirmedDeletedBotIds.contains(botB.id))
        botVM.syncActiveBot(from: controller.cachedBots)
        #expect(botVM.activeBotId == botB.id)
        #expect(botVM.composerText == "Important unsent draft")

        _ = try await controller.resetBotConversation(id: botA.id)
        let persistedBotsDuringPendingDelete = try await controller.offlineCache.loadBots(for: serverURL)
        #expect(Set(persistedBotsDuringPendingDelete.map(\.id)) == Set([botA.id, botB.id]))

        releaseBotDelete.signal()
        do {
            try await botDeleteTask.value
            Issue.record("Expected deleteBot to fail with 409")
        } catch {}
        #expect(controller.cachedBots.map(\.id) == [botA.id, botB.id])
        #expect(!controller.confirmedDeletedBotIds.contains(botB.id))
        #expect(botVM.composerText == "Important unsent draft")

        // 2. Overlapping failed renames ("Server Title" -> "First" -> "Second") plus overlapping
        //    failed delete restore the confirmed "Server Title" (never a rejected speculative title),
        //    and concurrent reloadFilteredChats never writes speculative titles to disk.
        blockFirstChatsFetch.withLock { $0 = false }
        controller.cachedChatList = ChatList(today: [regularChat])
        let renameTask1 = Task { try await controller.renameChat(id: "chat-tx-1", title: "First") }
        try await renameEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.today.first?.title == "First")

        let renameTask2 = Task { try await controller.renameChat(id: "chat-tx-1", title: "Second") }
        try await secondRenameEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.today.first?.title == "Second")

        await controller.reloadFilteredChats()
        #expect(controller.cachedChatList.today.first?.title == "Second")
        let cachedOnDisk = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(cachedOnDisk.today.first?.title == "Server Title")

        failDeleteChat.withLock { $0 = true }
        let overlappingDeleteTask = Task { try await controller.deleteChat(id: "chat-tx-1") }
        try await deleteChatEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.allItems.isEmpty)

        releaseRename.signal()
        releaseSecondRename.signal()
        do { try await renameTask1.value; Issue.record("Expected rename 1 to fail") } catch {}
        do { try await renameTask2.value; Issue.record("Expected rename 2 to fail") } catch {}

        releaseDeleteChat.signal()
        do { try await overlappingDeleteTask.value; Issue.record("Expected delete to fail with 409") } catch {}
        #expect(controller.cachedChatList.today.first?.title == "Server Title")

        // 3. Stale refreshAuthenticatedSession started before deleteChat cannot resurrect the deleted chat.
        failDeleteChat.withLock { $0 = false }
        chatsRequestCount.withLock { $0 = 0 }
        blockFirstChatsFetch.withLock { $0 = true }
        let staleRefreshTask = Task { await controller.refreshAuthenticatedSession(for: serverURL) }
        try await sessionRefreshEntered.wait(timeout: .seconds(2))
        try await controller.deleteChat(id: "chat-tx-1")
        releaseSessionRefresh.signal()
        await staleRefreshTask.value
        #expect(!controller.cachedChatList.allItems.contains(where: { $0.id == "chat-tx-1" }))

        // 4. First-send inserts a pending row that survives reloadFilteredChats in memory without
        //    being persisted to disk, then rolls back cleanly when POST /messages fails with 500.
        blockFirstChatsFetch.withLock { $0 = false }
        let newChatVM = ChatViewModel(controller: controller)
        let newChatId = newChatVM.chatId
        await newChatVM.sendPrompt("Hello before failure")
        try await firstSendEntered.wait(timeout: .seconds(2))
        #expect(controller.cachedChatList.allItems.contains(where: { $0.id == newChatId }))

        await controller.reloadFilteredChats()
        #expect(controller.cachedChatList.allItems.contains(where: { $0.id == newChatId }))
        let persistedDuringPendingSend = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(!persistedDuringPendingSend.allItems.contains(where: { $0.id == newChatId }))

        releaseFirstSend.signal()
        await newChatVM.waitForActiveStream()
        #expect(!controller.cachedChatList.allItems.contains(where: { $0.id == newChatId }))
        #expect(!newChatVM.isExistingChat)
    }

    @Test("AnsweredRequestRecord formats compact one-line answer summaries and ChatViewModel splits answered from active pending requests")
    @MainActor
    func answeredQuestionSummaryAndRequestPartitioning() async throws {
        let multi = AnsweredRequestRecord.question(entries: [
            (question: "Subject", answer: "Infrastructure / DevOps"),
            (question: "Audience & depth", answer: "Engineering team — detailed"),
            (question: "Constraints", answer: "  None — recommend freely  "),
        ])
        #expect(
            multi.compactAnswerSummary
                == "Infrastructure / DevOps · Engineering team — detailed · None — recommend freely"
        )

        let replied = AnsweredRequestRecord.repliedInChat("  Use PostgreSQL  ")
        #expect(replied.compactAnswerSummary == "Use PostgreSQL")

        let empty = AnsweredRequestRecord.question(entries: [(question: "Q", answer: "   ")])
        #expect(empty.compactAnswerSummary == nil)

        let now = Date()
        let reqAnswered = PendingRunRequest(
            id: "req-answered",
            runId: "run-split",
            kind: .question,
            status: .pending,
            toolCallId: "tc-answered",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Subject?"])])],
            createdAt: now.addingTimeInterval(-10)
        )
        let reqPending = PendingRunRequest(
            id: "req-still-pending",
            runId: "run-split",
            kind: .question,
            status: .pending,
            toolCallId: "tc-pending",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Constraints?"])])],
            createdAt: now
        )

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-split/answers" {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: [
                        "Content-Type": "text/event-stream",
                        "x-active-run-id": "run-split",
                    ]
                )!
                return (response, Data("data: [DONE]\n\n".utf8))
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let detail = ChatDetail(
            id: "chat-split",
            title: "Plan",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            pendingRequests: [reqAnswered, reqPending]
        )
        let vm = ChatViewModel(controller: controller, initialDetail: detail)
        defer { vm.resetForNewChat() }

        #expect(vm.answeredDisplayRequests.isEmpty)
        #expect(vm.activeDisplayPendingRequests.map(\.id) == ["req-answered", "req-still-pending"])

        var draft = vm.questionDraft(for: reqAnswered)
        draft.setCustomText("Infrastructure / DevOps", forQuestionAt: 0)
        vm.updateQuestionDraft(draft, for: reqAnswered.id)
        await vm.submitQuestionAnswer(for: reqAnswered)

        #expect(vm.answeredDisplayRequests.map(\.id) == ["req-answered"])
        #expect(vm.activeDisplayPendingRequests.map(\.id) == ["req-still-pending"])
        #expect(vm.submissionState(for: "req-answered").answeredRecord?.compactAnswerSummary == "Infrastructure / DevOps")
    }

    @Test("Answered question cards disappear immediately once the run resumes processing")
    @MainActor
    func answeredQuestionDisappearsDuringResumedProcessing() async throws {
        let now = Date(timeIntervalSince1970: 1_796_375_000)
        let singleQuestion = PendingRunRequest(
            id: "req-single-q",
            runId: "run-single-q",
            kind: .question,
            status: .pending,
            toolCallId: "tc-single-q",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Which field?"])])],
            createdAt: now
        )
        let replyInChatQuestion = PendingRunRequest(
            id: "req-chat-q",
            runId: "run-chat-q",
            kind: .question,
            status: .pending,
            toolCallId: "tc-chat-q",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Preferred stack?"])])],
            createdAt: now
        )

        let chatGetEntered = AsyncTestSignal()
        let releaseChatGet = DispatchSemaphore(value: 0)
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-single-q/answers" {
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Got it."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-single-q"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-single-q" {
                chatGetEntered.signal()
                _ = releaseChatGet.wait(timeout: .now() + 2.0)
                let detail = ChatDetail(
                    id: "chat-single-q",
                    title: "Workki",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(2),
                    messages: [
                        ChatMessage(
                            id: "m-1",
                            role: .assistant,
                            parts: [.text(.init(text: "Got it."))],
                            runId: "run-single-q",
                            createdAt: now.addingTimeInterval(2)
                        ),
                    ],
                    pendingRequests: []
                )
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }
            if request.httpMethod == "POST", path == "/api/v1/chats/chat-reply-q/messages" {
                let sse = """
                data: {"type":"text-start","id":"t2"}

                data: {"type":"text-delta","id":"t2","delta":"Using Swift."}

                data: {"type":"text-end","id":"t2"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-chat-q"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-reply-q" {
                let detail = ChatDetail(
                    id: "chat-reply-q",
                    title: "Stack",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(2),
                    messages: [
                        ChatMessage(
                            id: "m-2",
                            role: .assistant,
                            parts: [.text(.init(text: "Using Swift."))],
                            runId: "run-chat-q",
                            createdAt: now.addingTimeInterval(2)
                        ),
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
        defer {
            releaseChatGet.signal()
            cleanup()
        }

        // 1. Submitting the final/only question hides the answered card while processing streams
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-single-q",
                title: "Workki",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [singleQuestion]
            )
        )
        defer { vm.resetForNewChat() }

        var draft = vm.questionDraft(for: singleQuestion)
        draft.setCustomText("Software engineering", forQuestionAt: 0)
        vm.updateQuestionDraft(draft, for: singleQuestion.id)

        await vm.submitQuestionAnswer(for: singleQuestion)
        #expect(vm.isStreaming)
        #expect(vm.streamingTurn != nil)
        #expect(vm.answeredDisplayRequests.isEmpty)
        #expect(vm.displayPendingRequests.isEmpty)

        try await chatGetEntered.wait()
        releaseChatGet.signal()
        await vm.waitForActiveStream()
        #expect(vm.answeredDisplayRequests.isEmpty)
        #expect(vm.displayPendingRequests.isEmpty)

        // 2. Replying in chat to a pending question also hides the answered card while processing
        let replyVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-reply-q",
                title: "Stack",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [replyInChatQuestion]
            )
        )
        defer { replyVM.resetForNewChat() }

        replyVM.composerText = "Swift"
        await replyVM.sendCurrentMessage()
        #expect(replyVM.isStreaming)
        #expect(replyVM.streamingTurn != nil)
        #expect(replyVM.answeredDisplayRequests.isEmpty)
        #expect(replyVM.displayPendingRequests.isEmpty)
        await replyVM.waitForActiveStream()
    }

    @Test("handleForegroundResume fetches latest finished message when /stream returns empty [DONE] and clears stale inlineError")
    @MainActor
    func foregroundResumeLoadsCompletedMessageAfterBackground() async throws {
        let now = Date()
        let failFirstSend = OSAllocatedUnfairLock<Bool>(initialState: true)
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/chats/chat-bg-done/messages" {
                let shouldFail = failFirstSend.withLock { value -> Bool in
                    let current = value
                    value = false
                    return current
                }
                if shouldFail {
                    throw URLError(.networkConnectionLost)
                }
            }

            if method == "GET", path == "/api/v1/chats/chat-bg-done/stream" {
                let sse = "data: [DONE]\n\n"
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream"]
                    )!,
                    Data(sse.utf8)
                )
            }

            if method == "GET", path == "/api/v1/chats/chat-bg-done" {
                let detail = ChatDetail(
                    id: "chat-bg-done",
                    title: "Background Completed",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(5),
                    messages: [
                        ChatMessage(
                            id: "u-1",
                            role: .user,
                            parts: [.text(.init(text: "Hello"))],
                            runId: "run-1",
                            createdAt: now
                        ),
                        ChatMessage(
                            id: "a-1",
                            role: .assistant,
                            parts: [.text(.init(text: "Finished while backgrounded."))],
                            runId: "run-1",
                            createdAt: now.addingTimeInterval(5)
                        ),
                    ]
                )
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-bg-done",
                title: "Background Completed",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(
                        id: "u-1",
                        role: .user,
                        parts: [.text(.init(text: "Hello"))],
                        runId: "run-1",
                        createdAt: now
                    ),
                ]
            )
        )
        defer { vm.resetForNewChat() }

        vm.composerText = "Trigger drop"
        await vm.sendCurrentMessage()
        await vm.waitForActiveStream()
        #expect(vm.inlineError != nil)

        await vm.handleForegroundResume()

        #expect(vm.inlineError == nil)
        #expect(!vm.isStreaming)
        #expect(!vm.isOffline)
        #expect(vm.storedMessages.count == 2)
        #expect(vm.storedMessages.last?.plainTextContent == "Finished while backgrounded.")
    }

    @Test("handleForegroundResume reattaches to active server stream and reconciles final message on [DONE]")
    @MainActor
    func foregroundResumeReattachesActiveRunAndReconciles() async throws {
        let now = Date()
        let streamFinishedOnServer = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats/chat-bg-live/stream" {
                let sse = """
                data: {"type":"start","messageId":"a-live"}

                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Live chunk after resume."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                streamFinishedOnServer.withLock { $0 = true }
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: [
                            "Content-Type": "text/event-stream",
                            "x-stream-id": "run-live-1",
                        ]
                    )!,
                    Data(sse.utf8)
                )
            }

            if method == "GET", path == "/api/v1/chats/chat-bg-live" {
                let finished = streamFinishedOnServer.withLock { $0 }
                var messages = [
                    ChatMessage(
                        id: "u-live",
                        role: .user,
                        parts: [.text(.init(text: "Keep going"))],
                        runId: "run-live-1",
                        createdAt: now
                    ),
                ]
                if finished {
                    messages.append(
                        ChatMessage(
                            id: "a-live",
                            role: .assistant,
                            parts: [.text(.init(text: "Live chunk after resume."))],
                            runId: "run-live-1",
                            createdAt: now.addingTimeInterval(3)
                        )
                    )
                }
                let detail = ChatDetail(
                    id: "chat-bg-live",
                    title: "Live Run",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(3),
                    messages: messages
                )
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-bg-live",
                title: "Live Run",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(
                        id: "u-live",
                        role: .user,
                        parts: [.text(.init(text: "Keep going"))],
                        runId: "run-live-1",
                        createdAt: now
                    ),
                ]
            )
        )
        defer { vm.resetForNewChat() }

        await vm.handleForegroundResume()
        await vm.waitForActiveStream()

        #expect(!vm.isStreaming)
        #expect(vm.storedMessages.count == 2)
        #expect(vm.storedMessages.last?.plainTextContent == "Live chunk after resume.")
    }

    @Test("handleForegroundResume retries transient wake-up networkConnectionLost error once")
    @MainActor
    func foregroundResumeRetriesTransientNetworkDrop() async throws {
        let now = Date()
        let streamAttempts = OSAllocatedUnfairLock<Int>(initialState: 0)
        let getChatAttempts = OSAllocatedUnfairLock<Int>(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats/chat-bg-retry/stream" {
                let attempt = streamAttempts.withLock { count -> Int in
                    count += 1
                    return count
                }
                if attempt == 1 {
                    throw URLError(.networkConnectionLost)
                }
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream"]
                    )!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }

            if method == "GET", path == "/api/v1/chats/chat-bg-retry" {
                let attempt = getChatAttempts.withLock { count -> Int in
                    count += 1
                    return count
                }
                if attempt == 1 {
                    throw URLError(.networkConnectionLost)
                }
                let detail = ChatDetail(
                    id: "chat-bg-retry",
                    title: "Retry Success",
                    modelId: nil,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(4),
                    messages: [
                        ChatMessage(
                            id: "u-r1",
                            role: .user,
                            parts: [.text(.init(text: "Ping"))],
                            runId: "run-r1",
                            createdAt: now
                        ),
                        ChatMessage(
                            id: "a-r1",
                            role: .assistant,
                            parts: [.text(.init(text: "Recovered after socket drop."))],
                            runId: "run-r1",
                            createdAt: now.addingTimeInterval(4)
                        ),
                    ]
                )
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-bg-retry",
                title: "Retry Success",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(
                        id: "u-r1",
                        role: .user,
                        parts: [.text(.init(text: "Ping"))],
                        runId: "run-r1",
                        createdAt: now
                    ),
                ]
            )
        )
        defer { vm.resetForNewChat() }

        await vm.handleForegroundResume()

        #expect(streamAttempts.withLock { $0 } == 2)
        #expect(getChatAttempts.withLock { $0 } == 2)
        #expect(!vm.isOffline)
        #expect(vm.storedMessages.last?.plainTextContent == "Recovered after socket drop.")
    }

    @Test("AppSessionController emits lastForegroundResumeSignal when returning from background to active")
    @MainActor
    func scenePhaseEmitsForegroundResumeSignal() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if path == "/api/v1/events" {
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream"]
                    )!,
                    Data(": keepalive\n\n".utf8)
                )
            }
            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }

        #expect(controller.lastForegroundResumeSignal == nil)

        controller.handleScenePhaseChange(.background)
        controller.handleScenePhaseChange(.active)

        let firstSignal = controller.lastForegroundResumeSignal
        #expect(firstSignal != nil)

        controller.handleScenePhaseChange(.background)
        controller.handleScenePhaseChange(.active)

        #expect(controller.lastForegroundResumeSignal != nil)
        #expect(controller.lastForegroundResumeSignal != firstSignal)
    }

    @Test("First message send in new chat invalidates chat list centrally and skips incognito")
    @MainActor
    func firstMessageSendInvalidatesDrawerChatListAndSkipsIncognito() async throws {
        let now = Date()
        let encoder = KorgiCoding.makeEncoder()
        let chatsFetchCompleted = AsyncTestSignal()
        let chatsRequestCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let activeNewChatId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let serverTitle = "Server Canonical Title"

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if method == "POST", path.hasPrefix("/api/v1/chats/"), path.hasSuffix("/messages") {
                let sse = """
                data: {"type":"start","messageId":"asst-1"}

                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Hello!"}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream"]
                    )!,
                    Data(sse.utf8)
                )
            }

            if method == "GET", path == "/api/v1/chats" {
                chatsRequestCount.withLock { $0 += 1 }
                let items: [ChatListItem] = if let createdId = activeNewChatId.withLock({ $0 }) {
                    [
                        ChatListItem(
                            id: createdId,
                            title: serverTitle,
                            modelId: "openai/gpt-4o",
                            isIncognito: false,
                            pinnedAt: nil,
                            createdAt: now,
                            updatedAt: now,
                            unreadNotificationCount: 0
                        )
                    ]
                } else {
                    []
                }
                let list = ChatList(today: items)
                chatsFetchCompleted.signal()
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try encoder.encode(list)
                )
            }

            if method == "GET", path.hasPrefix("/api/v1/chats/") {
                let requestedId = String(path.dropFirst("/api/v1/chats/".count))
                let isIncognito = activeNewChatId.withLock { $0 != requestedId }
                let detail = ChatDetail(
                    id: requestedId,
                    title: isIncognito ? "New Chat" : serverTitle,
                    modelId: "openai/gpt-4o",
                    isIncognito: isIncognito,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now,
                    messages: [
                        ChatMessage(
                            id: "u1",
                            role: .user,
                            parts: [.text(.init(text: "Hi"))],
                            runId: "u1",
                            createdAt: now
                        ),
                        ChatMessage(
                            id: "asst-1",
                            role: .assistant,
                            parts: [.text(.init(text: "Hello!"))],
                            runId: "u1",
                            createdAt: now
                        ),
                    ]
                )
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try encoder.encode(detail)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }
        let serverURL = try #require(controller.activeSession?.serverURL)

        // 1. Regular new chat first message appears immediately in cachedChatList and triggers
        //    centralized .chatList invalidation + offline cache persistence.
        let vm = ChatViewModel(controller: controller)
        let newChatId = vm.chatId
        activeNewChatId.withLock { $0 = newChatId }

        await vm.sendPrompt("Hi")
        #expect(controller.cachedChatList.allItems.contains(where: { $0.id == newChatId }))

        try await chatsFetchCompleted.wait(timeout: .seconds(2))
        await vm.waitForActiveStream()
        vm.resetForNewChat()

        #expect(chatsRequestCount.withLock { $0 } >= 1)
        #expect(controller.cachedChatList.today.first?.id == newChatId)
        #expect(controller.cachedChatList.today.first?.title == serverTitle)
        let cachedOnDisk = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(cachedOnDisk.today.first?.id == newChatId)

        // 2. Incognito first message does not enter cachedChatList and triggers zero .chatList reloads.
        let countBeforeIncognito = chatsRequestCount.withLock { $0 }
        let incognitoVM = ChatViewModel(controller: controller, isIncognito: true)
        let incognitoChatId = incognitoVM.chatId

        await incognitoVM.sendPrompt("Secret")
        await incognitoVM.waitForActiveStream()
        incognitoVM.resetForNewChat()

        #expect(!controller.cachedChatList.allItems.contains(where: { $0.id == incognitoChatId }))
        #expect(chatsRequestCount.withLock { $0 } == countBeforeIncognito)
    }

    @Test("selectModel updates confirmed cache from accepted response and preserves model when chat list refresh fails")
    @MainActor
    func selectModelPreservesAcceptedModelWhenChatListRefreshFails() async throws {
        let now = Date()
        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? "GET"

            if method == "PUT", path == "/api/v1/chats/chat-model-1/model" {
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(#"{"modelId":"model-b"}"#.utf8)
                )
            }

            if method == "GET", path == "/api/v1/chats" {
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 500,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(#"{"error":{"code":"internal_error","message":"list unavailable"}}"#.utf8)
                )
            }

            return Self.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try Self.makeMockController(urlSession: session)
        defer { cleanup() }
        let serverURL = try #require(controller.activeSession?.serverURL)

        let initialItem = ChatListItem(
            id: "chat-model-1",
            title: "Model Chat",
            modelId: "model-a",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            unreadNotificationCount: 0
        )
        controller.cachedChatList = ChatList(today: [initialItem])

        let vm = ChatViewModel(
            controller: controller,
            chatId: "chat-model-1",
            initialTitle: "Model Chat",
            initialModelId: "model-a",
            isIncognito: false
        )

        await vm.selectModel("model-b")

        #expect(vm.selectedModelId == "model-b")
        #expect(controller.cachedChatList.today.first?.modelId == "model-b")

        await vm.syncLiveMetadata()

        #expect(vm.selectedModelId == "model-b")
        let persisted = try await controller.offlineCache.loadChatList(for: serverURL)
        #expect(persisted.today.first?.modelId == "model-b")
    }

    // MARK: - Helpers

    fileprivate static func emptyOKResponse(for request: URLRequest) -> (HTTPURLResponse, Data) {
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

    fileprivate static func readRequestBody(_ request: URLRequest) -> Data {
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
    typealias StreamHandler = @Sendable (URLRequest) throws -> (HTTPURLResponse, Data, Error?)

    private static let sessionHeaderKey = "X-Korgi-AppMock-Session-ID"
    private static let handlersLock = OSAllocatedUnfairLock<[String: StreamHandler]>(initialState: [:])
    private let deliveryQueue = DispatchQueue(label: "si.korgi.tests.app-mock-delivery")
    private var isStopped = false

    static func makeSession(handler: @escaping Handler) -> URLSession {
        makeStreamSession { request in
            let (response, data) = try handler(request)
            return (response, data, nil)
        }
    }

    static func makeStreamSession(handler: @escaping StreamHandler) -> URLSession {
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
        let handler: StreamHandler? = if let id = request.value(forHTTPHeaderField: Self.sessionHeaderKey) {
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
                let (response, data, trailingError) = try handler(capturedRequest)
                self.deliveryQueue.sync {
                    guard !self.isStopped else { return }
                    if let trailingError, data.isEmpty {
                        self.client?.urlProtocol(self, didFailWithError: trailingError)
                        return
                    }
                    self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                    if !data.isEmpty {
                        self.client?.urlProtocol(self, didLoad: data)
                    }
                    if let trailingError {
                        self.client?.urlProtocol(self, didFailWithError: trailingError)
                    } else {
                        self.client?.urlProtocolDidFinishLoading(self)
                    }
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

@Suite("Pixel Puppet Avatar Catalog & Sprite Grid Tests")
struct PixelPuppetAvatarTests {
    @Test("All wardrobe items produce valid 24x24 sprite layers and localized titles")
    @MainActor
    func catalogIntegrity() {
        defer { KorgiLocalization.resetToSystem() }
        KorgiLocalization.setLanguage(.english)

        for coat in BotAvatarRecipe.CoatPalette.allCases {
            #expect(!coat.localizedTitle.isEmpty)
            #expect(!coat.localizedTitle.hasPrefix("bots.avatar."))
            _ = coat.colors
        }

        for headwear in BotAvatarRecipe.Headwear.allCases {
            #expect(!headwear.localizedTitle.isEmpty)
            #expect(!headwear.localizedTitle.hasPrefix("bots.avatar."))
            if headwear == .none {
                #expect(AvatarHeadwearSprites.layer(for: headwear) == nil)
            } else {
                let layer = AvatarHeadwearSprites.layer(for: headwear)
                #expect(layer != nil)
                #expect(layer?.sprite.cells.isEmpty == false)
                for cell in layer?.sprite.cells ?? [] {
                    #expect((0..<PixelSprite.gridDimension).contains(cell.x))
                    #expect((0..<PixelSprite.gridDimension).contains(cell.y))
                }
            }
        }

        for eyewear in BotAvatarRecipe.Eyewear.allCases {
            #expect(!eyewear.localizedTitle.isEmpty)
            #expect(!eyewear.localizedTitle.hasPrefix("bots.avatar."))
            if eyewear == .none {
                #expect(AvatarEyewearSprites.layer(for: eyewear) == nil)
            } else {
                let layer = AvatarEyewearSprites.layer(for: eyewear)
                #expect(layer != nil)
                #expect(layer?.sprite.cells.isEmpty == false)
                for cell in layer?.sprite.cells ?? [] {
                    #expect((0..<PixelSprite.gridDimension).contains(cell.x))
                    #expect((0..<PixelSprite.gridDimension).contains(cell.y))
                }
            }
        }

        for expression in BotAvatarRecipe.Expression.allCases {
            #expect(!expression.localizedTitle.isEmpty)
            #expect(!expression.localizedTitle.hasPrefix("bots.avatar."))
            let openLayers = AvatarExpressionSprites.layers(for: expression, isBlinking: false)
            let blinkLayers = AvatarExpressionSprites.layers(for: expression, isBlinking: true)
            #expect(openLayers.count == 2)
            #expect(blinkLayers.count == 2)
        }

        #expect(CorgiBaseSprites.baseLayers.count == 3)
        for layer in CorgiBaseSprites.baseLayers {
            #expect(!layer.sprite.cells.isEmpty)
        }
    }
}

@Suite("OpenUI Interactive Block & Reload Tests")
struct OpenUIInteractiveChatTests {
    @Test("ChatViewModel preserves OpenUI draft on failed submission, submits structured UI answer, and rehydrates answeredRequests on reload")
    @MainActor
    func openUIPromptAnswerRollbackAndReload() async throws {
        let now = Date(timeIntervalSince1970: 1_796_400_000)
        let dsl = """
        root = Stack([env, replicas, notes, actions])
        env = Choice("env", "Environment", ["Staging", "Production"], multiple=false, default="Staging")
        replicas = Slider("replicas", "Replicas", 1, 10, step=1, default=2)
        notes = Input("notes", "Region", placeholder="eu-central-1", default="eu-central-1")
        actions = Row([deployBtn])
        deployBtn = Button("Deploy", value="deploy_now", tone="primary")
        """
        let document = try OpenUIParser.parse(dsl)
        let pendingReq = PendingRunRequest(
            id: "req-ui-1",
            runId: "run-ui-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-ui-1",
            toolName: "ui_prompt",
            payload: [
                "prompt": .string("Configure release"),
                "ui": .string(dsl),
            ],
            createdAt: now
        )

        let shouldFailNextLock = OSAllocatedUnfairLock<Bool>(initialState: true)
        let capturedAnswerLock = OSAllocatedUnfairLock<RunAnswerRequest?>(initialState: nil)
        let capturedCapabilitiesLock = OSAllocatedUnfairLock<String?>(initialState: nil)

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-ui-1/answers" {
                capturedCapabilitiesLock.withLock {
                    $0 = request.value(forHTTPHeaderField: "X-Korgi-Capabilities")
                }
                let shouldFail = shouldFailNextLock.withLock { value in
                    let current = value
                    value = false
                    return current
                }
                if shouldFail {
                    let errBody = #"{"error":{"code":"internal_error","message":"Temporary outage"}}"#
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 500,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "application/json"]
                        )!,
                        Data(errBody.utf8)
                    )
                }

                let decoded = try KorgiCoding.makeDecoder().decode(
                    RunAnswerRequest.self,
                    from: KorgiAppTests.readRequestBody(request)
                )
                capturedAnswerLock.withLock { $0 = decoded }
                let sse = """
                data: {"type":"text-start","id":"t1"}

                data: {"type":"text-delta","id":"t1","delta":"Deploying 4 replicas to Production."}

                data: {"type":"text-end","id":"t1"}

                data: {"type":"data-run-status","data":{"runId":"run-ui-1","status":"completed","stopReason":"end_turn"}}

                data: {"type":"finish","finishReason":"stop"}

                data: [DONE]

                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream", "x-stream-id": "run-ui-1"]
                    )!,
                    Data(sse.utf8)
                )
            }
            if request.httpMethod == "GET", path == "/api/v1/chats/chat-ui-1" {
                let answeredReq = PendingRunRequest(
                    id: "req-ui-1",
                    runId: "run-ui-1",
                    kind: .question,
                    status: .answered,
                    toolCallId: "tc-ui-1",
                    toolName: "ui_prompt",
                    payload: [
                        "prompt": .string("Configure release"),
                        "ui": .string(dsl),
                    ],
                    answer: [
                        "button": .string("Deploy"),
                        "value": .string("deploy_now"),
                        "values": .object([
                            "env": .string("Production"),
                            "replicas": .number(4),
                            "notes": .string("us-east-1"),
                        ]),
                        "note": .string("Ship before freeze"),
                    ],
                    createdAt: now,
                    answeredAt: now.addingTimeInterval(3)
                )
                let detail = ChatDetail(
                    id: "chat-ui-1",
                    title: "Release Config",
                    modelId: "anthropic/claude-sonnet-4",
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now.addingTimeInterval(5),
                    messages: [
                        ChatMessage(
                            id: "m-ui-asst",
                            role: .assistant,
                            parts: [.text(.init(text: "Deploying 4 replicas to Production."))],
                            metadata: [
                                "toolCalls": .array([
                                    .object([
                                        "toolCallId": .string("tc-ui-1"),
                                        "toolName": .string("ui_prompt"),
                                    ]),
                                ]),
                            ],
                            runId: "run-ui-1",
                            createdAt: now.addingTimeInterval(5)
                        ),
                    ],
                    pendingRequests: [],
                    answeredRequests: [answeredReq]
                )
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    try KorgiCoding.makeEncoder().encode(detail)
                )
            }
            return KorgiAppTests.emptyOKResponse(for: request)
        }

        let (controller, cleanup) = try KorgiAppTests.makeMockController(urlSession: session)
        defer { cleanup() }

        let viewModel = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-ui-1",
                title: "Release Config",
                modelId: "anthropic/claude-sonnet-4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [pendingReq]
            )
        )
        defer { viewModel.resetForNewChat() }

        var draft = viewModel.openUIDraft(for: pendingReq, document: document)
        draft.toggleChoice(fieldId: "env", value: "Production", multiple: false)
        draft.sliderValues["replicas"] = 4
        draft.textValues["notes"] = "us-east-1"
        draft.note = "Ship before freeze"
        viewModel.updateOpenUIDraft(draft, for: pendingReq.id)

        // First submission fails (500): draft must remain intact for retry and card stays pending.
        await viewModel.submitOpenUIAnswer(
            for: pendingReq,
            document: document,
            buttonLabel: "Deploy",
            buttonValue: "deploy_now"
        )
        #expect(viewModel.submissionState(for: pendingReq.id).errorMessage != nil)
        #expect(viewModel.openUIDraft(for: pendingReq, document: document).textValues["notes"] == "us-east-1")
        #expect(viewModel.hasActivePendingRequests)

        // Retry succeeds: structured UI answer sent with X-Korgi-Capabilities header, run resumes,
        // and answeredRequests bind cleanly to the stored assistant turn.
        await viewModel.submitOpenUIAnswer(
            for: pendingReq,
            document: document,
            buttonLabel: "Deploy",
            buttonValue: "deploy_now"
        )
        await viewModel.waitForActiveStream()

        #expect(capturedCapabilitiesLock.withLock { $0 } == "openui-v1")
        let submitted = try #require(capturedAnswerLock.withLock { $0 })
        #expect(submitted.requestId == "req-ui-1")
        #expect(submitted.answer.objectValue?["button"] == .string("Deploy"))
        #expect(submitted.answer.objectValue?["value"] == .string("deploy_now"))
        #expect(submitted.answer.objectValue?["note"] == .string("Ship before freeze"))
        let values = try #require(submitted.answer.objectValue?["values"]?.objectValue)
        #expect(values["env"] == .string("Production"))
        #expect(values["replicas"]?.intValue == 4)
        #expect(values["notes"] == .string("us-east-1"))

        let storedAssistant = try #require(viewModel.storedMessages.first(where: { $0.role == .assistant }))
        let attachedAnswered = viewModel.answeredOpenUIRequests(for: storedAssistant)
        #expect(attachedAnswered.count == 1)
        #expect(attachedAnswered[0].id == "req-ui-1")
        #expect(attachedAnswered[0].answer?["button"] == .string("Deploy"))
        #expect(viewModel.renderedRequestCardIds.contains("req-ui-1"))
    }

    @Test("ChatViewModel keeps seeded DateInput draft stable across retries and restores answered sibling cards when waiting_input assistant row is hidden")
    @MainActor
    func stableSeededDateAndHiddenAssistantSiblingReload() async throws {
        let now = Date(timeIntervalSince1970: 1_796_410_000)
        let dslA = """
        when = DateInput("when", "Run Time", mode="datetime")
        go = Button("Schedule", value="schedule")
        root = Stack([when, go])
        """
        let docA = try OpenUIParser.parse(dslA)
        let answeredSibling = PendingRunRequest(
            id: "req-sib-a",
            runId: "run-sib",
            kind: .question,
            status: .answered,
            toolCallId: "tc-sib-a",
            toolName: "ui_prompt",
            payload: ["prompt": .string("First form"), "ui": .string(dslA)],
            answer: ["button": .string("Schedule"), "values": .object(["when": .string("2026-12-12T10:00")])],
            createdAt: now,
            answeredAt: now.addingTimeInterval(2)
        )
        let pendingSibling = PendingRunRequest(
            id: "req-sib-b",
            runId: "run-sib",
            kind: .question,
            status: .pending,
            toolCallId: "tc-sib-b",
            toolName: "ui_prompt",
            payload: ["prompt": .string("Second form"), "ui": .string(dslA)],
            createdAt: now.addingTimeInterval(1)
        )
        // Hidden empty waiting_input assistant stub
        let hiddenStub = ChatMessage(
            id: "m-hidden-stub",
            role: .assistant,
            parts: [],
            metadata: ["runStatus": .string("waiting_input")],
            runId: "run-sib",
            createdAt: now
        )

        let session = AppMockURLProtocol.makeSession { request in
            let path = request.url?.path ?? ""
            if request.httpMethod == "POST", path == "/api/v1/runs/run-sib/answers" {
                let errBody = #"{"error":{"code":"internal_error","message":"Retry me"}}"#
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(errBody.utf8)
                )
            }
            return KorgiAppTests.emptyOKResponse(for: request)
        }
        let (controller, cleanup) = try KorgiAppTests.makeMockController(urlSession: session)
        defer { cleanup() }

        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-sib",
                title: "Sibling Reload",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [hiddenStub],
                pendingRequests: [pendingSibling],
                answeredRequests: [answeredSibling]
            )
        )
        defer { vm.resetForNewChat() }

        // Hidden waiting_input assistant row is suppressed, yet answeredSibling remains visible in answeredDisplayRequests
        #expect(vm.visibleStoredMessages.isEmpty)
        #expect(vm.answeredDisplayRequests.map(\.id) == ["req-sib-a"])
        #expect(vm.activeDisplayPendingRequests.map(\.id) == ["req-sib-b"])

        // Unedited DateInput keeps identical seeded timestamp before and after failed submission
        let initialSeededDate = try #require(vm.openUIDraft(for: pendingSibling, document: docA).dateValues["when"])
        try await Task.sleep(for: .milliseconds(25))
        await vm.submitOpenUIAnswer(
            for: pendingSibling,
            document: docA,
            buttonLabel: "Schedule",
            buttonValue: "schedule"
        )
        #expect(vm.submissionState(for: pendingSibling.id).errorMessage != nil)
        try await Task.sleep(for: .milliseconds(25))
        let retrySeededDate = try #require(vm.openUIDraft(for: pendingSibling, document: docA).dateValues["when"])
        #expect(retrySeededDate == initialSeededDate)
    }

    @Test("Unattached server-stored OpenUI receipts render and mid-wait refresh preserves native question/permission answer records")
    @MainActor
    func unattachedStoredOpenUIAndMidWaitNativeAnswerRetention() async throws {
        let now = Date()
        let dsl = """
        root = Stack([btn])
        btn = Button("Confirm", "confirm")
        """
        let storedUnattachedOpenUI = PendingRunRequest(
            id: "req-unattached-openui",
            runId: "run-no-assistant",
            kind: .question,
            status: .answered,
            toolCallId: "tc-orphan",
            toolName: "ui_prompt",
            payload: ["prompt": .string("Confirm action"), "ui": .string(dsl)],
            answer: ["via": .string("ui"), "button": .string("Confirm"), "value": .string("confirm")],
            createdAt: now,
            answeredAt: now.addingTimeInterval(1)
        )
        let userOnlyMsg = ChatMessage(
            id: "m-user-only",
            role: .user,
            parts: [.text(.init(text: "Run it"))],
            runId: "run-no-assistant",
            createdAt: now
        )

        let answeredNativeQuestion = PendingRunRequest(
            id: "req-native-q",
            runId: "run-mixed-wait",
            kind: .question,
            status: .answered,
            toolCallId: "tc-native-q",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object([
                        "header": .string("Environment"),
                        "question": .string("Which environment?"),
                        "options": .array([.object(["label": .string("Staging")])]),
                    ]),
                ]),
            ],
            answer: [
                "via": .string("answer"),
                "answers": .array([.array([.string("Staging")])]),
            ],
            createdAt: now,
            answeredAt: now.addingTimeInterval(2)
        )
        let answeredNativePermission = PendingRunRequest(
            id: "req-native-perm",
            runId: "run-mixed-wait",
            kind: .permission,
            status: .answered,
            toolCallId: "tc-native-perm",
            toolName: "mcp_deploy",
            payload: ["toolName": .string("mcp_deploy")],
            answer: ["decision": .string("allow"), "approved": .bool(true)],
            createdAt: now.addingTimeInterval(1),
            answeredAt: now.addingTimeInterval(3)
        )
        let pendingSibling = PendingRunRequest(
            id: "req-still-pending",
            runId: "run-mixed-wait",
            kind: .question,
            status: .pending,
            toolCallId: "tc-still-pending",
            toolName: "ui_prompt",
            payload: ["prompt": .string("Final check"), "ui": .string(dsl)],
            createdAt: now.addingTimeInterval(2)
        )

        let session = AppMockURLProtocol.makeSession { request in
            KorgiAppTests.emptyOKResponse(for: request)
        }
        let (controller, cleanup) = try KorgiAppTests.makeMockController(urlSession: session)
        defer { cleanup() }

        // 1. Finished chat with a stored OpenUI answer that has no visible assistant host message
        let orphanVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-unattached",
                title: "Unattached OpenUI",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [userOnlyMsg],
                pendingRequests: [],
                answeredRequests: [storedUnattachedOpenUI]
            )
        )
        defer { orphanVM.resetForNewChat() }
        #expect(orphanVM.unattachedAnsweredOpenUIRequests.map(\.id) == ["req-unattached-openui"])
        #expect(orphanVM.renderedRequestCardIds.contains("req-unattached-openui"))

        // 2. Waiting chat where sibling native question & permission requests are already in storedAnsweredRequests
        let mixedVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-mixed-wait",
                title: "Mixed Wait",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [pendingSibling],
                answeredRequests: [answeredNativeQuestion, answeredNativePermission]
            )
        )
        defer { mixedVM.resetForNewChat() }
        #expect(mixedVM.answeredDisplayRequests.map(\.id) == ["req-native-q", "req-native-perm"])
        #expect(mixedVM.submissionState(for: "req-native-q").answeredRecord?.compactAnswerSummary == "Staging")
        #expect(mixedVM.submissionState(for: "req-native-perm").answeredRecord?.permissionDecision == .allow)

        // 3. Multi-message run: prose-only first assistant message must NOT steal an OpenUI receipt
        // whose toolCallId matches a later assistant message in the same run.
        let proseOnlyFirstMsg = ChatMessage(
            id: "m-prose-first",
            role: .assistant,
            parts: [.text(.init(text: "Let me check that for you."))],
            runId: "run-no-assistant",
            createdAt: now.addingTimeInterval(1)
        )
        let toolCallSecondMsg = ChatMessage(
            id: "m-tc-second",
            role: .assistant,
            parts: [.text(.init(text: "Confirmed action."))],
            metadata: [
                "toolCalls": .array([
                    .object([
                        "toolCallId": .string("tc-orphan"),
                        "toolName": .string("ui_prompt"),
                    ]),
                ]),
            ],
            runId: "run-no-assistant",
            createdAt: now.addingTimeInterval(2)
        )
        let splitRunVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-split-run",
                title: "Split Run",
                modelId: nil,
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [userOnlyMsg, proseOnlyFirstMsg, toolCallSecondMsg],
                pendingRequests: [],
                answeredRequests: [storedUnattachedOpenUI]
            )
        )
        defer { splitRunVM.resetForNewChat() }
        #expect(splitRunVM.answeredOpenUIRequests(for: proseOnlyFirstMsg).isEmpty)
        #expect(splitRunVM.answeredOpenUIRequests(for: toolCallSecondMsg).map(\.id) == ["req-unattached-openui"])
    }
}

@Suite("Chat Truth & Run Reconciliation Tests")
struct ChatTruthAndReconciliationTests {
    @MainActor
    private static func makeController(
        urlSession: URLSession,
        offlineCache: OfflineCacheStore? = nil
    ) throws -> (AppSessionController, ServerURL, () -> Void) {
        let suiteName = "si.korgi.apptests.truth.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let sessionStore = UserDefaultsServerSessionStore(userDefaults: defaults)
        try sessionStore.save(ActiveServerSession(serverURL: serverURL))
        let credentialStore = CredentialStore(keychain: InMemoryKeychainStore())
        try credentialStore.saveSessionToken("tok-truth-test", for: serverURL)
        let prefsStore = UserDefaultsAppPreferencesStore(
            userDefaults: defaults,
            fallbackLanguageProvider: { .english }
        )
        let controller = AppSessionController(
            sessionStore: sessionStore,
            preferencesStore: prefsStore,
            credentialStore: credentialStore,
            offlineCache: offlineCache ?? OfflineCacheStore(backend: InMemoryOfflineCacheBackend()),
            urlSession: urlSession,
            streamURLSession: urlSession
        )
        return (controller, serverURL, {
            controller.stopRealtimeEvents()
            AppMockURLProtocol.removeHandler(for: urlSession)
            urlSession.getAllTasks { tasks in
                for task in tasks {
                    task.cancel()
                }
            }
            defaults.removePersistentDomain(forName: suiteName)
        })
    }

    private static func jsonResponse(url: URL, statusCode: Int = 200, json: String) -> (HTTPURLResponse, Data) {
        (
            HTTPURLResponse(
                url: url,
                statusCode: statusCode,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!,
            Data(json.utf8)
        )
    }

    private static func sseResponse(url: URL, headers: [String: String] = [:], body: String) -> (HTTPURLResponse, Data) {
        var allHeaders = ["Content-Type": "text/event-stream"]
        for (key, value) in headers {
            allHeaders[key] = value
        }
        return (
            HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: allHeaders
            )!,
            Data(body.utf8)
        )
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
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }

    private static func emptyOK(for request: URLRequest) -> (HTTPURLResponse, Data) {
        let path = request.url?.path ?? ""
        if path == "/api/v1/chats" {
            return jsonResponse(url: request.url!, json: #"{"pinned":[],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#)
        }
        if path == "/api/v1/bots" || path == "/api/v1/notifications" {
            return jsonResponse(url: request.url!, json: "[]")
        }
        if path == "/api/v1/models" {
            return jsonResponse(url: request.url!, json: #"{"defaultModel":null,"models":[]}"#)
        }
        return jsonResponse(url: request.url!, json: #"{"ok":true}"#)
    }

    @Test("Reopening a regular chat after a completed background run shows both messages immediately with no duplicate on refresh")
    @MainActor
    func reopenAfterCompletedRunRegularChat() async throws {
        let sentMsgId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let emitCompletedEvent = OSAllocatedUnfairLock<Bool>(initialState: false)
        let postEntered = AsyncTestSignal()
        let releasePost = DispatchSemaphore(value: 0)
        let eventDelivered = AsyncTestSignal()
        let eventStreamAttempt = OSAllocatedUnfairLock<Int>(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/chats/chat-reopen-reg/messages" {
                let body = Self.readBody(request)
                let msgId = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])
                    .flatMap { ($0["message"] as? [String: Any])?["id"] as? String } ?? "u-reg-1"
                sentMsgId.withLock { $0 = msgId }
                postEntered.signal()
                _ = releasePost.wait(timeout: .now() + 2.0)
                let sse = [
                    #"data: {"type":"start","messageId":"a-reg-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": msgId], body: sse)
            }

            if method == "GET", path == "/api/v1/events" {
                let attempt = eventStreamAttempt.withLock { value -> Int in
                    value += 1
                    return value
                }
                if attempt == 1 && emitCompletedEvent.withLock({ $0 }) {
                    let msgId = sentMsgId.withLock { $0 } ?? "u-reg-1"
                    eventDelivered.signal()
                    let sse = "event: run.status\ndata: {\"runId\":\"\(msgId)\",\"chatId\":\"chat-reopen-reg\",\"status\":\"completed\",\"stopReason\":\"end_turn\"}\n\n"
                    return Self.sseResponse(url: request.url!, body: sse)
                }
                return Self.sseResponse(url: request.url!, body: ": keepalive\n\n")
            }

            if method == "GET", path == "/api/v1/chats/chat-reopen-reg/stream" {
                return Self.sseResponse(url: request.url!, body: "data: [DONE]\n\n")
            }

            if method == "GET", path == "/api/v1/chats/chat-reopen-reg" {
                let msgId = sentMsgId.withLock { $0 } ?? "u-reg-1"
                let completed = emitCompletedEvent.withLock { $0 }
                let assistantPart = completed
                    ? #",{"id":"a-reg-1","role":"assistant","parts":[{"type":"text","text":"Final reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\#(msgId)","isForked":false}"#
                    : ""
                let json = """
                {
                  "id": "chat-reopen-reg",
                  "title": "Reopen Regular",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"Hello"}],"runId":"\(msgId)","isForked":false}
                    \(assistantPart)
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, serverURL, cleanup) = try Self.makeController(urlSession: session)
        defer {
            releasePost.signal()
            cleanup()
        }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        // Seed stale offline cache without the latest turn to prove no stale-cache flash occurs.
        let staleDetail = ChatDetail(
            id: "chat-reopen-reg",
            title: "Reopen Regular",
            modelId: "qwen/qwen4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: []
        )
        _ = try await controller.offlineCache.saveChatDetail(staleDetail, for: serverURL)

        let vm1 = ChatViewModel(controller: controller, initialDetail: staleDetail)
        controller.activeChatId = "chat-reopen-reg"
        let sendTask = Task { await vm1.sendPrompt("Hello") }
        try await postEntered.wait(timeout: .seconds(2))
        await sendTask.value

        let msgId = try #require(sentMsgId.withLock { $0 })
        // User leaves the chat before the POST stream finishes
        vm1.disconnectStream()
        releasePost.signal()
        controller.activeChatId = nil
        controller.recordLocalRunStarted(chatId: "chat-reopen-reg", runId: msgId, source: .localSend)
        #expect((controller.cachedChatDetail(for: "chat-reopen-reg")?.messages.count ?? 0) < 2)

        emitCompletedEvent.withLock { $0 = true }
        controller.startRealtimeEvents(for: serverURL)
        try await eventDelivered.wait(timeout: .seconds(2))

        // Wait for background prefetch triggered by realtime run.status(completed)
        for _ in 0..<100 {
            if controller.cachedChatDetail(for: "chat-reopen-reg")?.messages.count == 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        controller.stopRealtimeEvents()

        #expect(controller.isChatRunning("chat-reopen-reg") == false)
        #expect(controller.cachedChatDetail(for: "chat-reopen-reg")?.messages.count == 2)

        // Reopen chat: first render already has both messages before openChat() runs
        let vm2 = ChatViewModel(
            controller: controller,
            chatId: "chat-reopen-reg",
            initialDetail: controller.seedableChatDetail(for: "chat-reopen-reg")
        )
        defer { vm2.resetForNewChat() }
        #expect(vm2.hasResolvedInitialMessages == true)
        #expect(vm2.visibleStoredMessages.map(\.plainTextContent) == ["Hello", "Final reply"])

        await vm2.openChat()
        #expect(vm2.visibleStoredMessages.map(\.plainTextContent) == ["Hello", "Final reply"])
    }

    @Test("Reopening a bot chat after a completed background run shows both messages immediately with no duplicate")
    @MainActor
    func reopenAfterCompletedRunBotChat() async throws {
        let sentMsgId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let eventDelivered = AsyncTestSignal()
        let eventStreamAttempt = OSAllocatedUnfairLock<Int>(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/bots" {
                let json = """
                [{"id":"bot-1","chatId":"bot-chat-1","name":"Helper Bot","unreadNotificationCount":0,"lastActivityAt":"2026-12-09T08:00:00Z","createdAt":"2026-12-09T08:00:00Z","updatedAt":"2026-12-09T08:00:00Z"}]
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            if method == "GET", path == "/api/v1/events" {
                let attempt = eventStreamAttempt.withLock { value -> Int in
                    value += 1
                    return value
                }
                if attempt == 1 {
                    let msgId = sentMsgId.withLock { $0 } ?? "u-bot-1"
                    eventDelivered.signal()
                    let sse = "event: run.status\ndata: {\"runId\":\"\(msgId)\",\"chatId\":\"bot-chat-1\",\"status\":\"completed\",\"stopReason\":\"end_turn\"}\n\n"
                    return Self.sseResponse(url: request.url!, body: sse)
                }
                return Self.sseResponse(url: request.url!, body: ": keepalive\n\n")
            }

            if method == "GET", path == "/api/v1/chats/bot-chat-1/stream" {
                return Self.sseResponse(url: request.url!, body: "data: [DONE]\n\n")
            }

            if method == "GET", path == "/api/v1/chats/bot-chat-1" {
                let msgId = sentMsgId.withLock { $0 } ?? "u-bot-1"
                let json = """
                {
                  "id": "bot-chat-1",
                  "botId": "bot-1",
                  "title": "New Chat",
                  "modelId": null,
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"Bot prompt"}],"runId":"\(msgId)","isForked":false},
                    {"id":"a-bot-1","role":"assistant","parts":[{"type":"text","text":"Bot answer"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(msgId)","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, serverURL, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        _ = await controller.refreshBots()
        sentMsgId.withLock { $0 = "u-bot-1" }
        controller.recordLocalRunStarted(chatId: "bot-chat-1", runId: "u-bot-1", source: .localSend)
        controller.activeChatId = nil
        controller.startRealtimeEvents(for: serverURL)
        try await eventDelivered.wait(timeout: .seconds(2))

        for _ in 0..<100 {
            if controller.cachedChatDetail(for: "bot-chat-1")?.messages.count == 2 {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        controller.stopRealtimeEvents()

        let bot = try #require(controller.cachedBots.first)
        let vm = ChatViewModel(
            controller: controller,
            chatId: "bot-chat-1",
            initialTitle: bot.name,
            botId: bot.id,
            bot: bot,
            initialDetail: controller.cachedChatDetail(for: "bot-chat-1")
        )
        defer { vm.resetForNewChat() }

        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Bot prompt", "Bot answer"])
        await vm.openChat()
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Bot prompt", "Bot answer"])
    }

    @Test("Reopening a chat mid-run in the same session renders user message and processing indicator immediately without duplicates")
    @MainActor
    func reopenMidRunSameSessionImmediateRender() async throws {
        let sentMsgId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let postStreamEntered = AsyncTestSignal()
        let releasePostStream = DispatchSemaphore(value: 0)
        let attachCompleted = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/chats/chat-mid-run/messages" {
                let body = Self.readBody(request)
                let msgId = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])
                    .flatMap { ($0["message"] as? [String: Any])?["id"] as? String } ?? "u-mid-1"
                sentMsgId.withLock { $0 = msgId }
                postStreamEntered.signal()
                _ = releasePostStream.wait(timeout: .now() + 2.0)
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": msgId], body: "")
            }

            if method == "GET", path == "/api/v1/chats/chat-mid-run/stream" {
                let msgId = sentMsgId.withLock { $0 } ?? "u-mid-1"
                attachCompleted.withLock { $0 = true }
                let sse = [
                    #"data: {"type":"start","messageId":"a-mid-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-mid-1"}"#,
                    #"data: {"type":"text-delta","id":"t-mid-1","delta":"Streamed reply"}"#,
                    #"data: {"type":"text-end","id":"t-mid-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"\#(msgId)","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": msgId], body: sse)
            }

            if method == "GET", path == "/api/v1/chats/chat-mid-run" {
                let msgId = sentMsgId.withLock { $0 } ?? "u-mid-1"
                let done = attachCompleted.withLock { $0 }
                let messagesJSON: String = if done {
                    """
                    [
                      {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"In flight prompt"}],"runId":"\(msgId)","isForked":false},
                      {"id":"a-mid-1","role":"assistant","parts":[{"type":"text","text":"Streamed reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(msgId)","isForked":false}
                    ]
                    """
                } else {
                    """
                    [
                      {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"In flight prompt"}],"runId":"\(msgId)","isForked":false}
                    ]
                    """
                }
                let json = """
                {
                  "id": "chat-mid-run",
                  "title": "Mid Run",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": \(messagesJSON)
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer {
            releasePostStream.signal()
            cleanup()
        }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let vm1 = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-mid-run",
                title: "Mid Run",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            )
        )
        let sendTask = Task { await vm1.sendPrompt("In flight prompt") }
        try await postStreamEntered.wait(timeout: .seconds(2))
        await sendTask.value

        // User leaves chat mid-run before the stream finishes
        let msgId = try #require(sentMsgId.withLock { $0 })
        vm1.disconnectStream()
        releasePostStream.signal()
        controller.recordLocalRunStarted(chatId: "chat-mid-run", runId: msgId, source: .localSend)

        let vm2 = ChatViewModel(controller: controller, chatId: "chat-mid-run")
        defer { vm2.resetForNewChat() }

        // First render before openChat(): user message + processing indicator are both present
        #expect(vm2.hasResolvedInitialMessages == true)
        #expect(vm2.visibleStoredMessages.map(\.plainTextContent) == ["In flight prompt"])
        #expect(vm2.isStreaming == true)
        #expect(vm2.streamingTurn != nil)

        await vm2.openChat()
        await vm2.waitForActiveStream()

        // No duplicate user message after attach + getChat reconciliation
        let userMessages = vm2.visibleStoredMessages.filter { $0.role == .user }
        #expect(userMessages.count == 1)
        #expect(userMessages.first?.id == msgId)
        #expect(vm2.visibleStoredMessages.map(\.plainTextContent) == ["In flight prompt", "Streamed reply"])
    }

    @Test("Reopening a chat mid-run after cold launch waits for user message fetch before displaying streaming indicator")
    @MainActor
    func reopenMidRunColdLaunchConcurrentFetchAndAttach() async throws {
        let getChatCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let getChatReturned = OSAllocatedUnfairLock<Bool>(initialState: false)
        let streamFinished = OSAllocatedUnfairLock<Bool>(initialState: false)
        let attachCompleted = AsyncTestSignal()
        let getChatEntered = AsyncTestSignal()
        let releaseGetChat = DispatchSemaphore(value: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats/chat-cold/stream" {
                let sse = [
                    #"data: {"type":"start","messageId":"a-cold-2"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"u-cold-2","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-cold-2"}"#,
                    #"data: {"type":"text-delta","id":"t-cold-2","delta":"Cold reply"}"#,
                    #"data: {"type":"text-end","id":"t-cold-2"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"u-cold-2","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                streamFinished.withLock { $0 = true }
                attachCompleted.signal()
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": "u-cold-2"], body: sse)
            }

            if method == "GET", path == "/api/v1/chats/chat-cold" {
                let callNumber = getChatCount.withLock { value -> Int in
                    value += 1
                    return value
                }
                if callNumber == 1 {
                    getChatEntered.signal()
                    _ = releaseGetChat.wait(timeout: .now() + 2.0)
                }
                getChatReturned.withLock { $0 = true }
                let finished = streamFinished.withLock { $0 }
                let assistantPart = finished
                    ? #",{"id":"a-cold-2","role":"assistant","parts":[{"type":"text","text":"Cold reply"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"u-cold-2","isForked":false}"#
                    : ""
                let json = """
                {
                  "id": "chat-cold",
                  "title": "Cold Launch",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"u-cold-1","role":"user","parts":[{"type":"text","text":"Old Q"}],"runId":"u-cold-1","isForked":false},
                    {"id":"a-cold-1","role":"assistant","parts":[{"type":"text","text":"Old A"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"u-cold-1","isForked":false},
                    {"id":"u-cold-2","role":"user","parts":[{"type":"text","text":"Cold launch prompt"}],"runId":"u-cold-2","isForked":false}
                    \(assistantPart)
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, serverURL, cleanup) = try Self.makeController(urlSession: session)
        defer {
            releaseGetChat.signal()
            cleanup()
        }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        // Stale offline cache only has turn 1
        let staleCached = ChatDetail(
            id: "chat-cold",
            title: "Cold Launch",
            modelId: "qwen/qwen4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [
                ChatMessage(id: "u-cold-1", role: .user, parts: [.text(.init(text: "Old Q"))], runId: "u-cold-1", createdAt: now),
                ChatMessage(id: "a-cold-1", role: .assistant, parts: [.text(.init(text: "Old A"))], runId: "u-cold-1", createdAt: now),
            ]
        )
        _ = try await controller.offlineCache.saveChatDetail(staleCached, for: serverURL)

        let vm = ChatViewModel(controller: controller, chatId: "chat-cold")
        defer { vm.resetForNewChat() }

        let openTask = Task { await vm.openChat() }
        try await attachCompleted.wait(timeout: .seconds(2))
        try await getChatEntered.wait(timeout: .seconds(2))

        // Even though /stream already attached, processing indicator stays hidden until GET completes
        #expect(vm.isStreaming == false)
        #expect(vm.streamingTurn == nil)

        releaseGetChat.signal()
        await openTask.value
        #expect(getChatReturned.withLock { $0 } == true)
        #expect(vm.storedMessages.contains(where: { $0.id == "u-cold-2" }))

        await vm.waitForActiveStream()
        let userMatches = vm.visibleStoredMessages.filter { $0.id == "u-cold-2" }
        #expect(userMatches.count == 1)
    }

    @Test("Watchdog clears stuck drawer spinner when server reports run completed and prefetches finished reply")
    @MainActor
    func watchdogClearsCompletedRunSpinner() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/runs/run-stuck" {
                let json = """
                {
                  "id":"run-stuck","chatId":"chat-stuck","status":"completed","stopReason":"end_turn",
                  "trigger":"user","error":null,"model":"qwen/qwen4",
                  "inputTokens":10,"outputTokens":20,"cacheReadTokens":0,"cacheWriteTokens":0,"totalTokens":30,
                  "requests":1,"toolCalls":0,"costUsd":0.001,
                  "startedAt":"2026-12-09T08:00:00Z","completedAt":"2026-12-09T08:00:05Z","active":false
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            if method == "GET", path == "/api/v1/chats/chat-stuck" {
                let json = """
                {
                  "id": "chat-stuck",
                  "title": "Stuck Run",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"run-stuck","role":"user","parts":[{"type":"text","text":"Hi"}],"runId":"run-stuck","isForked":false},
                    {"id":"a-stuck","role":"assistant","parts":[{"type":"text","text":"Done without SSE"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"run-stuck","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let baseDate = Date(timeIntervalSince1970: 1_796_372_000)
        let currentNow = OSAllocatedUnfairLock<Date>(initialState: baseDate)
        controller.nowProvider = { currentNow.withLock { $0 } }
        controller.runWatchdogConfig = RunWatchdogConfig(
            probeIntervalSeconds: 15,
            staleThresholdSeconds: 12,
            maxUnreachableSeconds: 45
        )

        controller.recordLocalRunStarted(chatId: "chat-stuck", runId: "run-stuck", source: .localSend)
        #expect(controller.isChatRunning("chat-stuck") == true)

        currentNow.withLock { $0 = baseDate.addingTimeInterval(20) }
        await controller.reconcileActiveRuns(onlyStale: true)

        #expect(controller.isChatRunning("chat-stuck") == false)
        #expect(controller.cachedChatDetail(for: "chat-stuck")?.messages.last?.plainTextContent == "Done without SSE")
    }

    @Test("Watchdog clears spinner after unreachable timeout and recovers finished state when server returns")
    @MainActor
    func watchdogClearsUnreachableSpinnerAndRecoversOnReconnect() async throws {
        let serverReachable = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if !serverReachable.withLock({ $0 }) {
                throw URLError(.cannotConnectToHost)
            }

            if method == "GET", path == "/api/v1/runs/run-down" {
                let json = """
                {
                  "id":"run-down","chatId":"chat-down","status":"interrupted","stopReason":"server_restart",
                  "trigger":"user","error":null,"model":"qwen/qwen4",
                  "inputTokens":10,"outputTokens":0,"cacheReadTokens":0,"cacheWriteTokens":0,"totalTokens":10,
                  "requests":1,"toolCalls":0,"costUsd":0.0,
                  "startedAt":"2026-12-09T08:00:00Z","completedAt":"2026-12-09T08:00:10Z","active":false
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            if method == "GET", path == "/api/v1/chats/chat-down" {
                let json = """
                {
                  "id": "chat-down",
                  "title": "Server Down",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:10Z",
                  "messages": [
                    {"id":"run-down","role":"user","parts":[{"type":"text","text":"Hello"}],"runId":"run-down","isForked":false},
                    {"id":"a-down","role":"assistant","parts":[],"metadata":{"runStatus":"interrupted"},"runId":"run-down","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let baseDate = Date(timeIntervalSince1970: 1_796_372_000)
        let currentNow = OSAllocatedUnfairLock<Date>(initialState: baseDate)
        controller.nowProvider = { currentNow.withLock { $0 } }
        controller.runWatchdogConfig = RunWatchdogConfig(
            probeIntervalSeconds: 15,
            staleThresholdSeconds: 12,
            maxUnreachableSeconds: 45
        )

        controller.recordLocalRunStarted(chatId: "chat-down", runId: "run-down", source: .localSend)
        #expect(controller.isChatRunning("chat-down") == true)

        // First probe fails at +15s: still within grace window
        currentNow.withLock { $0 = baseDate.addingTimeInterval(15) }
        await controller.reconcileActiveRuns(onlyStale: true)
        #expect(controller.isChatRunning("chat-down") == true)

        // Probe fails again at +65s (50s unreachable >= 45s): clears stuck spinner
        currentNow.withLock { $0 = baseDate.addingTimeInterval(65) }
        await controller.reconcileActiveRuns(onlyStale: true)
        #expect(controller.isChatRunning("chat-down") == false)
        #expect(controller.chatTruthStore.allRunsToReconcile().map(\.chatId) == ["chat-down"])

        // Server comes back and reconnect reconciliation runs
        serverReachable.withLock { $0 = true }
        await controller.reconcileActiveRuns(onlyStale: false)
        #expect(controller.isChatRunning("chat-down") == false)
        #expect(controller.chatTruthStore.allRunsToReconcile().isEmpty)
        #expect(controller.cachedChatDetail(for: "chat-down")?.messages.count == 2)
    }

    @Test("Watchdog keeps spinner active for a genuinely slow run with sparse events")
    @MainActor
    func watchdogPreservesSpinnerForSlowActiveRun() async throws {
        let probeCount = OSAllocatedUnfairLock<Int>(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "GET", request.url?.path == "/api/v1/runs/run-slow" {
                probeCount.withLock { $0 += 1 }
                let json = """
                {
                  "id":"run-slow","chatId":"chat-slow","status":"running","stopReason":null,
                  "trigger":"user","error":null,"model":"qwen/qwen4",
                  "inputTokens":50,"outputTokens":10,"cacheReadTokens":0,"cacheWriteTokens":0,"totalTokens":60,
                  "requests":1,"toolCalls":1,"costUsd":0.002,
                  "startedAt":"2026-12-09T08:00:00Z","completedAt":null,"active":true
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let baseDate = Date(timeIntervalSince1970: 1_796_372_000)
        let currentNow = OSAllocatedUnfairLock<Date>(initialState: baseDate)
        controller.nowProvider = { currentNow.withLock { $0 } }
        controller.runWatchdogConfig = RunWatchdogConfig(
            probeIntervalSeconds: 15,
            staleThresholdSeconds: 12,
            maxUnreachableSeconds: 45
        )

        controller.recordLocalRunStarted(chatId: "chat-slow", runId: "run-slow", source: .localSend)

        for offset in [15.0, 30.0, 60.0] {
            currentNow.withLock { $0 = baseDate.addingTimeInterval(offset) }
            await controller.reconcileActiveRuns(onlyStale: true)
            #expect(controller.isChatRunning("chat-slow") == true)
        }
        #expect(probeCount.withLock { $0 } == 3)
    }

    @Test("Failed send clears running indicator immediately while retaining inline error")
    @MainActor
    func failedSendClearsRunningIndicator() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path == "/api/v1/chats/chat-fail-spin/messages" {
                return Self.jsonResponse(
                    url: request.url!,
                    statusCode: 500,
                    json: #"{"error":{"code":"internal_error","message":"Boom"}}"#
                )
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-fail-spin",
                title: "Fail Test",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            )
        )
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Will fail")
        await vm.waitForActiveStream()

        #expect(vm.inlineError == "Boom")
        #expect(vm.isStreaming == false)
        #expect(controller.isChatRunning("chat-fail-spin") == false)
    }

    @Test("Answering the final HITL request resumes the same runId in ChatTruthStore")
    @MainActor
    func hitlAnswerResumesSameRunInTruthStore() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/runs/run-hitl-1/answers" {
                let sse = [
                    #"data: {"type":"start","messageId":"a-hitl-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"run-hitl-1","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-hitl-1"}"#,
                    #"data: {"type":"text-delta","id":"t-hitl-1","delta":"Resumed answer"}"#,
                    #"data: {"type":"text-end","id":"t-hitl-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"run-hitl-1","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": "run-hitl-1"], body: sse)
            }

            if method == "GET", path == "/api/v1/chats/chat-hitl" {
                let json = """
                {
                  "id": "chat-hitl",
                  "title": "HITL Chat",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"run-hitl-1","role":"user","parts":[{"type":"text","text":"Deploy?"}],"runId":"run-hitl-1","isForked":false},
                    {"id":"a-hitl-1","role":"assistant","parts":[{"type":"text","text":"Resumed answer"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"run-hitl-1","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let pendingReq = PendingRunRequest(
            id: "req-1",
            runId: "run-hitl-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-1",
            toolName: "shell",
            payload: ["toolName": .string("shell")],
            createdAt: now
        )
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-hitl",
                title: "HITL Chat",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(id: "run-hitl-1", role: .user, parts: [.text(.init(text: "Deploy?"))], runId: "run-hitl-1", createdAt: now),
                ],
                pendingRequests: [pendingReq]
            )
        )
        defer { vm.resetForNewChat() }

        controller.updateLocalChatWaitingState(chatId: "chat-hitl", waitingRunId: "run-hitl-1")
        await vm.submitPermissionDecision(.allow, for: pendingReq)

        // Immediately after POST /answers succeeds, the same runId must be tracked as running
        #expect(controller.isChatRunning("chat-hitl") == true)

        await vm.waitForActiveStream()
        #expect(controller.isChatRunning("chat-hitl") == false)
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Deploy?", "Resumed answer"])
    }

    @Test("Previously unreachable active run is restored to running on reconnect reconciliation")
    @MainActor
    func unreachableStillActiveRunRestoredOnReconnect() async throws {
        let serverReachable = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            if !serverReachable.withLock({ $0 }) {
                throw URLError(.cannotConnectToHost)
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/runs/run-long-outage" {
                let json = """
                {
                  "id":"run-long-outage","chatId":"chat-outage","status":"running","stopReason":null,
                  "trigger":"user","error":null,"model":"qwen/qwen4",
                  "inputTokens":10,"outputTokens":5,"cacheReadTokens":0,"cacheWriteTokens":0,"totalTokens":15,
                  "requests":1,"toolCalls":0,"costUsd":0.0,
                  "startedAt":"2026-12-09T08:00:00Z","completedAt":null,"active":true
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let baseDate = Date(timeIntervalSince1970: 1_796_372_000)
        let currentNow = OSAllocatedUnfairLock<Date>(initialState: baseDate)
        controller.nowProvider = { currentNow.withLock { $0 } }
        controller.runWatchdogConfig = RunWatchdogConfig(
            probeIntervalSeconds: 15,
            staleThresholdSeconds: 12,
            maxUnreachableSeconds: 45
        )

        controller.recordLocalRunStarted(chatId: "chat-outage", runId: "run-long-outage", source: .localSend)
        currentNow.withLock { $0 = baseDate.addingTimeInterval(15) }
        await controller.reconcileActiveRuns(onlyStale: true)
        currentNow.withLock { $0 = baseDate.addingTimeInterval(65) }
        await controller.reconcileActiveRuns(onlyStale: true)
        #expect(controller.isChatRunning("chat-outage") == false)

        // Server returns with the same run still active
        serverReachable.withLock { $0 = true }
        await controller.reconcileActiveRuns(onlyStale: false)
        #expect(controller.isChatRunning("chat-outage") == true)
    }

    @Test("Failed stream attach leaves an active run eligible for reconciliation")
    @MainActor
    func failedAttachDoesNotMarkActiveRunCompleted() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats/chat-attach-fail/stream" {
                return Self.jsonResponse(
                    url: request.url!,
                    statusCode: 500,
                    json: #"{"error":{"code":"internal_error","message":"Stream unavailable"}}"#
                )
            }
            if method == "GET", path == "/api/v1/chats/chat-attach-fail" {
                let json = """
                {
                  "id": "chat-attach-fail",
                  "title": "Attach Fail",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"run-af-1","role":"user","parts":[{"type":"text","text":"Working"}],"runId":"run-af-1","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        controller.recordLocalRunStarted(chatId: "chat-attach-fail", runId: "run-af-1", source: .localSend)
        let vm = ChatViewModel(controller: controller, chatId: "chat-attach-fail")
        defer { vm.resetForNewChat() }

        await vm.openChat()
        #expect(controller.isChatRunning("chat-attach-fail") == true)
        #expect(controller.chatTruthStore.terminalRunIdsByChatId["chat-attach-fail"] == nil)
    }

    @Test("Rejected reply POST preserves waiting run and restores tracking when retried")
    @MainActor
    func rejectedReplyPostPreservesWaitingRunAndClearsPendingMessage() async throws {
        let shouldRejectFirst = OSAllocatedUnfairLock<Bool>(initialState: true)
        let retriedUserId = OSAllocatedUnfairLock<String>(initialState: "u-wait-retry")

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/chats/chat-reply-429/messages" {
                if shouldRejectFirst.withLock({ $0 }) {
                    return Self.jsonResponse(
                        url: request.url!,
                        statusCode: 429,
                        json: #"{"error":{"code":"rate_limited","message":"Too many requests"}}"#
                    )
                }
                let bodyData = Self.readBody(request)
                if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
                   let msg = json["message"] as? [String: Any],
                   let id = msg["id"] as? String
                {
                    retriedUserId.withLock { $0 = id }
                }
                let sse = [
                    #"data: {"type":"start","messageId":"a-wait-resumed"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"run-wait-1","status":"running"}}"#,
                    #"data: {"type":"text-start","id":"t-wait-1"}"#,
                    #"data: {"type":"text-delta","id":"t-wait-1","delta":"Resumed after retry"}"#,
                    #"data: {"type":"text-end","id":"t-wait-1"}"#,
                    #"data: {"type":"data-run-status","data":{"runId":"run-wait-1","status":"completed","stopReason":"end_turn"}}"#,
                    #"data: {"type":"finish","finishReason":"stop"}"#,
                    "data: [DONE]",
                ].joined(separator: "\n\n") + "\n\n"
                return Self.sseResponse(url: request.url!, headers: ["x-stream-id": "run-wait-1"], body: sse)
            }

            if method == "GET", path == "/api/v1/chats/chat-reply-429" {
                let confirmedReplyId = retriedUserId.withLock { $0 }
                let json = """
                {
                  "id": "chat-reply-429",
                  "title": "Waiting Reply",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"run-wait-1","role":"user","parts":[{"type":"text","text":"Ask me"}],"runId":"run-wait-1","isForked":false},
                    {"id":"\(confirmedReplyId)","role":"user","parts":[{"type":"text","text":"Production"}],"runId":"run-wait-1","isForked":false},
                    {"id":"a-wait-resumed","role":"assistant","parts":[{"type":"text","text":"Resumed after retry"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"run-wait-1","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let pendingQuestion = PendingRunRequest(
            id: "q-wait-1",
            runId: "run-wait-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q-1",
            toolName: "ask_user",
            payload: ["questions": .array([.object(["id": .string("q1"), "prompt": .string("Which env?")])])],
            createdAt: now
        )
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-reply-429",
                title: "Waiting Reply",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(id: "run-wait-1", role: .user, parts: [.text(.init(text: "Ask me"))], runId: "run-wait-1", createdAt: now),
                ],
                pendingRequests: [pendingQuestion]
            )
        )
        defer { vm.resetForNewChat() }

        controller.updateLocalChatWaitingState(chatId: "chat-reply-429", waitingRunId: "run-wait-1")

        // Rejected reply POST must preserve waiting state and NOT blacklist run-wait-1
        await vm.sendPrompt("Production")
        await vm.waitForActiveStream()

        #expect(controller.chatTruthStore.runStatesByChatId["chat-reply-429"]?.status == .waitingInput)
        #expect(controller.chatTruthStore.runStatesByChatId["chat-reply-429"]?.runId == "run-wait-1")
        #expect(controller.chatTruthStore.terminalRunIdsByChatId["chat-reply-429"] == nil)
        #expect(controller.chatTruthStore.pendingUserMessages(for: "chat-reply-429").isEmpty)
        #expect(vm.pendingRequests.count == 1)

        // Retrying succeeds and resumes tracking the same runId cleanly through completion
        shouldRejectFirst.withLock { $0 = false }
        await vm.retryLastPrompt()
        await vm.waitForActiveStream()

        #expect(controller.isChatRunning("chat-reply-429") == false)
        #expect(controller.chatTruthStore.runStatesByChatId["chat-reply-429"] == nil)
        #expect(controller.liveRunStatusByChatId["chat-reply-429"] == nil)
        #expect(controller.chatTruthStore.terminalRunIdsByChatId["chat-reply-429"]?.contains("run-wait-1") == true)
        #expect(vm.visibleStoredMessages.map(\.plainTextContent) == ["Ask me", "Production", "Resumed after retry"])
    }

    @Test("In-flight chat-detail fetch from previous auth session is rejected before RAM or disk commit")
    @MainActor
    func staleAuthSessionChatDetailFetchIsRejected() async throws {
        let getEntered = AsyncTestSignal()
        let releaseGet = DispatchSemaphore(value: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "GET", path == "/api/v1/chats/chat-cross-session" {
                getEntered.signal()
                if releaseGet.wait(timeout: .now() + 2.0) == .timedOut {
                    Issue.record("Timed out waiting to release cross-session GET")
                    throw URLError(.timedOut)
                }
                let json = """
                {
                  "id": "chat-cross-session",
                  "title": "Previous User Secret",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"u-old","role":"user","parts":[{"type":"text","text":"Old session prompt"}],"runId":"u-old","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-cross-session/stream" {
                return Self.sseResponse(url: request.url!, body: "data: [DONE]\n\n")
            }
            return Self.emptyOK(for: request)
        }

        let cacheBackend = InMemoryOfflineCacheBackend()
        let offlineCache = OfflineCacheStore(backend: cacheBackend)
        let (controller, serverURL, cleanup) = try Self.makeController(
            urlSession: session,
            offlineCache: offlineCache
        )
        defer {
            releaseGet.signal()
            cleanup()
        }

        let oldGeneration = controller.currentAuthSessionGeneration
        let oldFetchVersion = controller.beginChatDetailFetch(for: "chat-cross-session")
        let vm = ChatViewModel(controller: controller, chatId: "chat-cross-session")
        defer { vm.resetForNewChat() }

        let openTask = Task { @MainActor in
            await vm.openChat()
        }
        try await getEntered.wait(timeout: .seconds(2))

        // Sign out before the GET returns
        await controller.signOut()
        releaseGet.signal()
        await openTask.value

        #expect(controller.seedableChatDetail(for: "chat-cross-session") == nil)
        #expect(controller.cachedChatDetail(for: "chat-cross-session") == nil)
        #expect(try await offlineCache.loadChatDetail(id: "chat-cross-session", for: serverURL) == nil)

        // Direct commit helper also rejects a stale session generation before touching RAM or disk
        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let staleDetail = ChatDetail(
            id: "chat-cross-session",
            title: "Stale Direct",
            modelId: "qwen/qwen4",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: []
        )
        await controller.commitConfirmedChatDetail(
            staleDetail,
            fetchedAtVersion: oldFetchVersion,
            expectedSessionGeneration: oldGeneration,
            persistToOfflineCache: true
        )
        #expect(controller.seedableChatDetail(for: "chat-cross-session") == nil)
        #expect(try await offlineCache.loadChatDetail(id: "chat-cross-session", for: serverURL) == nil)
    }

    @Test("Definitive send rejection clears shared pending message so reopening shows no ghost row")
    @MainActor
    func definitiveSendRejectionRemovesSharedPendingUserMessage() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/chats/chat-reject-400/messages" {
                return Self.jsonResponse(
                    url: request.url!,
                    statusCode: 400,
                    json: #"{"error":{"code":"validation_error","message":"Prompt rejected"}}"#
                )
            }
            if method == "GET", path == "/api/v1/chats/chat-reject-400" {
                let json = """
                {
                  "id": "chat-reject-400",
                  "title": "Rejected Existing Chat",
                  "modelId": "qwen/qwen4",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-09T08:00:00Z",
                  "updatedAt": "2026-12-09T08:00:05Z",
                  "messages": [
                    {"id":"u-1","role":"user","parts":[{"type":"text","text":"Confirmed prompt"}],"runId":"r-1","isForked":false},
                    {"id":"a-1","role":"assistant","parts":[{"type":"text","text":"Confirmed answer"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"r-1","isForked":false}
                  ]
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-reject-400/stream" {
                return Self.sseResponse(url: request.url!, body: "data: [DONE]\n\n")
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let now = Date(timeIntervalSince1970: 1_796_372_000)
        let vm = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-reject-400",
                title: "Rejected Existing Chat",
                modelId: "qwen/qwen4",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [
                    ChatMessage(id: "u-1", role: .user, parts: [.text(.init(text: "Confirmed prompt"))], runId: "r-1", createdAt: now),
                    ChatMessage(id: "a-1", role: .assistant, parts: [.text(.init(text: "Confirmed answer"))], runId: "r-1", createdAt: now.addingTimeInterval(1)),
                ]
            )
        )
        defer { vm.resetForNewChat() }

        await vm.sendPrompt("Will be rejected")
        await vm.waitForActiveStream()

        // Local error/retry stays in the active VM, while ChatTruthStore drops the rejected pending message
        #expect(vm.inlineError == "Prompt rejected")
        #expect(controller.chatTruthStore.pendingUserMessages(for: "chat-reject-400").isEmpty)

        // Reopening in a new VM must not seed the rejected message
        let reopenedVM = ChatViewModel(controller: controller, chatId: "chat-reject-400")
        defer { reopenedVM.resetForNewChat() }
        await reopenedVM.openChat()
        #expect(reopenedVM.visibleStoredMessages.map(\.plainTextContent) == ["Confirmed prompt", "Confirmed answer"])
    }

    @Test("Login route cleanup suspended on push quiescence does not unbind a newer same-server login")
    @MainActor
    func loginRouteCleanupDoesNotUnbindNewerSameServerLogin() async throws {
        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/auth/login" {
                let json = """
                {
                  "token": "tok-relogin-fresh",
                  "expiresAt": "2027-02-15T00:00:00Z",
                  "user": {"id": "u-relogin", "username": "alice"}
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/me" {
                return Self.jsonResponse(
                    url: request.url!,
                    json: #"{"id":"u-relogin","username":"alice"}"#
                )
            }
            if method == "GET", path == "/api/v1/chats" {
                let json = """
                {
                  "pinned": [],
                  "today": [
                    {
                      "id": "chat-after-relogin",
                      "title": "Fresh Session Chat",
                      "modelId": "qwen/qwen4",
                      "isIncognito": false,
                      "pinnedAt": null,
                      "createdAt": "2026-12-15T10:00:00Z",
                      "updatedAt": "2026-12-15T10:00:05Z",
                      "unreadNotificationCount": 0
                    }
                  ],
                  "thisWeek": [],
                  "thisMonth": [],
                  "older": []
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/bots" {
                return Self.jsonResponse(url: request.url!, json: "[]")
            }
            if method == "GET", path == "/api/v1/models" {
                return Self.jsonResponse(
                    url: request.url!,
                    json: #"{"defaultModelId":"qwen/qwen4","models":[]}"#
                )
            }
            return Self.emptyOK(for: request)
        }

        let offlineCache = OfflineCacheStore(backend: InMemoryOfflineCacheBackend())
        let (controller, serverURL, cleanup) = try Self.makeController(
            urlSession: session,
            offlineCache: offlineCache
        )
        let pushGateLock = OSAllocatedUnfairLock<CheckedContinuation<Void, Never>?>(initialState: nil)
        let releasePush: @Sendable () -> Void = {
            pushGateLock.withLock { cont in
                let pending = cont
                cont = nil
                return pending
            }?.resume()
        }
        let pushStarted = AsyncTestSignal()
        defer {
            releasePush()
            cleanup()
        }

        await offlineCache.bindAccount(
            userId: "u-old",
            previousUserId: "u-old",
            forcePurgeIfUnowned: false,
            for: serverURL
        )

        // Simulate an in-flight push task that takes a moment to unwind after cancellation.
        let slowPushTask = Task.detached {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                pushGateLock.withLock { $0 = cont }
                pushStarted.signal()
            }
        }
        controller.installPushRegistrationTaskForTesting(slowPushTask)
        try await pushStarted.wait(timeout: .seconds(2))

        // Trigger a 401 -> `.login` transition; cleanup unbinds the old session immediately and
        // suspends inside `quiescePushRegistration()`.
        try controller.credentialStore.deleteSessionToken(for: serverURL)
        if let current = controller.sessionStore.load() {
            try controller.sessionStore.save(current.clearingUserSession())
        }
        await controller.coordinator.handleUnauthorized(
            serverURL: serverURL,
            error: ErrorBody(code: .unauthorized, message: "Expired")
        )
        await Task.yield()
        await Task.yield()

        // While push cleanup is still suspended, complete a fresh login on the same server.
        try await controller.signIn(username: "alice", password: "secret", to: serverURL)
        #expect(controller.me?.id == "u-relogin")

        // Let the old push task finish so the `.login` handler resumes after `quiescePushRegistration()`.
        releasePush()
        await slowPushTask.value
        await Task.yield()
        await Task.yield()

        // Newer login state and offline-cache account binding must remain intact.
        #expect(controller.me?.id == "u-relogin")
        #expect(controller.cachedChatList.today.map(\.id) == ["chat-after-relogin"])
        let loadedCached = try await offlineCache.loadChatList(for: serverURL)
        #expect(loadedCached.today.map(\.id) == ["chat-after-relogin"])
    }

    @Test("Reopening a running chat leaves view-model initial scroll target unset while bookmark openSourceChat latches message target")
    @MainActor
    func reopenRunningChatLeavesDefaultScrollTargetWhileBookmarkLatchesMessageTarget() async throws {
        let detailJSON = """
        {
          "id": "chat-scroll-1",
          "title": "Meal Plan",
          "modelId": "moonshotai/kimi-k2",
          "isIncognito": false,
          "pinnedAt": null,
          "createdAt": "2026-12-16T10:00:00Z",
          "updatedAt": "2026-12-16T10:05:00Z",
          "messages": [
            {
              "id": "u-1",
              "role": "user",
              "parts": [{"type": "text", "text": "Plan dinners"}],
              "runId": "u-1",
              "isForked": false
            },
            {
              "id": "a-bookmarked",
              "role": "assistant",
              "parts": [{"type": "text", "text": "Here is Tuesday's dinner."}],
              "runId": "u-1",
              "isForked": false,
              "bookmarkedAt": "2026-12-16T10:06:00Z"
            }
          ]
        }
        """

        let session = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-scroll-1" {
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(detailJSON.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/runs/u-1" {
                let runJSON = """
                {
                  "id": "u-1",
                  "chatId": "chat-scroll-1",
                  "status": "completed",
                  "trigger": "user",
                  "model": "moonshotai/kimi-k2",
                  "inputTokens": 10,
                  "outputTokens": 20,
                  "cacheReadTokens": 0,
                  "cacheWriteTokens": 0,
                  "totalTokens": 30,
                  "createdAt": "2026-12-16T10:00:00Z"
                }
                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(runJSON.utf8)
                )
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        let seededDetail = try KorgiCoding.makeDecoder().decode(ChatDetail.self, from: Data(detailJSON.utf8))
        let fetchVersion = controller.beginChatDetailFetch(for: "chat-scroll-1")
        await controller.commitConfirmedChatDetail(
            seededDetail,
            fetchedAtVersion: fetchVersion,
            expectedSessionGeneration: controller.currentAuthSessionGeneration,
            persistToOfflineCache: false
        )

        // Simulate sending a new user message and switching away while it is processing.
        let pendingMsg = ChatMessage(
            id: "u-processing",
            role: .user,
            parts: [.text(.init(text: "Add a shopping list"))],
            runId: "u-processing"
        )
        controller.recordPendingUserMessage(
            chatId: "chat-scroll-1",
            entry: PendingUserMessageEntry(
                message: pendingMsg,
                afterStoredMessageId: "a-bookmarked",
                runId: "u-processing"
            )
        )
        controller.recordLocalRunStarted(
            chatId: "chat-scroll-1",
            runId: "u-processing",
            source: .localSend
        )

        let reopenedVM = ChatViewModel(
            controller: controller,
            chatId: "chat-scroll-1",
            initialTitle: "Meal Plan",
            initialDetail: controller.seedableChatDetail(for: "chat-scroll-1")
        )
        #expect(!reopenedVM.startedWithCustomScrollTarget)
        #expect(reopenedVM.pendingScrollTarget == nil)
        #expect(reopenedVM.isStreaming)
        #expect(reopenedVM.streamingTurn != nil)
        #expect(reopenedVM.visibleStoredMessages.last?.id == "u-processing")

        // Now verify opening the source chat from a bookmark targets that bookmarked message instead of bottom.
        let bookmarksVM = BookmarksViewModel(controller: controller)
        let bookmark = ChatMessage(
            id: "a-bookmarked",
            role: .assistant,
            parts: [.text(.init(text: "Here is Tuesday's dinner."))],
            metadata: ["chatId": .string("chat-scroll-1")],
            runId: "u-1",
            bookmarkedAt: Date()
        )
        var openedTargetMessageId: String?
        var openedDetail: ChatDetail?
        await bookmarksVM.openSourceChat(for: bookmark, hapticsEnabled: false) { detail, messageId in
            openedDetail = detail
            openedTargetMessageId = messageId
        }

        let resolvedDetail = try #require(openedDetail)
        #expect(openedTargetMessageId == "a-bookmarked")

        let bookmarkedVM = ChatViewModel(
            controller: controller,
            initialDetail: resolvedDetail,
            initialScrollTarget: .message(messageId: "a-bookmarked")
        )
        bookmarkedVM.applyScrollTarget(.message(messageId: "a-bookmarked"))
        #expect(bookmarkedVM.startedWithCustomScrollTarget)
        #expect(bookmarkedVM.pendingScrollTarget == .message(messageId: "a-bookmarked"))
        #expect(bookmarkedVM.highlightedMessageId == "a-bookmarked")
        #expect(bookmarkedVM.consumePendingScrollTarget() == .message(messageId: "a-bookmarked"))
        // Latched initial anchor stays true even after consuming pendingScrollTarget.
        #expect(bookmarkedVM.startedWithCustomScrollTarget)
    }

    @Test("Pre-dispatch send cancellation rolls back optimistic message and speculative chat while rapid metadata goal updates preserve lifecycle attach")
    @MainActor
    func preDispatchCancellationRollbackAndGoalTaskSeparation() async throws {
        let postAttempts = OSAllocatedUnfairLock<Int>(initialState: 0)
        let streamAttachAttempts = OSAllocatedUnfairLock<Int>(initialState: 0)
        let chatDetailFetches = OSAllocatedUnfairLock<Int>(initialState: 0)
        let goalDetailFetches = OSAllocatedUnfairLock<Int>(initialState: 0)
        let allowPostSuccess = OSAllocatedUnfairLock<Bool>(initialState: false)

        let session = AppMockURLProtocol.makeSession { request in
            if request.httpMethod == "POST", request.url?.path.hasSuffix("/messages") == true {
                postAttempts.withLock { $0 += 1 }
                if allowPostSuccess.withLock({ $0 }) {
                    return (
                        HTTPURLResponse(
                            url: request.url!,
                            statusCode: 200,
                            httpVersion: nil,
                            headerFields: ["Content-Type": "text/event-stream"]
                        )!,
                        Data("data: [DONE]\n\n".utf8)
                    )
                }
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-goal-sep/stream" {
                streamAttachAttempts.withLock { $0 += 1 }
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "text/event-stream"]
                    )!,
                    Data("data: [DONE]\n\n".utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/chats/chat-goal-sep" {
                chatDetailFetches.withLock { $0 += 1 }
                let json = """
                {
                  "id": "chat-goal-sep",
                  "title": "Goal Chat",
                  "modelId": "moonshotai/kimi-k2",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:01:00Z",
                  "messages": [],
                  "queuedMessages": [],
                  "todos": [],
                  "pendingRequests": [],
                  "answeredRequests": [],
                  "activeGoal": {
                    "id": "goal-sep-1",
                    "chatId": "chat-goal-sep",
                    "objective": "Verify separation",
                    "status": "active",
                    "maxCostUsd": 5.0,
                    "maxSteps": 100,
                    "maxDurationSeconds": 3600,
                    "costUsd": 0.1,
                    "totalSteps": 2,
                    "totalTokens": 500,
                    "runsCount": 1,
                    "stagnantRuns": 0,
                    "elapsedSeconds": 10,
                    "startedAt": "2026-12-16T10:00:00Z",
                    "createdAt": "2026-12-16T10:00:00Z",
                    "updatedAt": "2026-12-16T10:00:10Z"
                  }
                }
                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(json.utf8)
                )
            }
            if request.httpMethod == "GET", request.url?.path == "/api/v1/goals/goal-sep-1" {
                goalDetailFetches.withLock { $0 += 1 }
                let json = """
                {
                  "id": "goal-sep-1",
                  "chatId": "chat-goal-sep",
                  "objective": "Verify separation",
                  "status": "active",
                  "maxCostUsd": 5.0,
                  "maxSteps": 100,
                  "maxDurationSeconds": 3600,
                  "costUsd": 0.1,
                  "totalSteps": 2,
                  "totalTokens": 500,
                  "runsCount": 1,
                  "stagnantRuns": 0,
                  "elapsedSeconds": 10,
                  "startedAt": "2026-12-16T10:00:00Z",
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:00:10Z"
                }
                """
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 200,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(json.utf8)
                )
            }
            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer { cleanup() }

        // 1. Pre-dispatch cancellation on a brand-new chat rolls back speculative sidebar chat and pending user message
        let newChatVM = ChatViewModel(controller: controller)
        let speculativeChatId = newChatVM.chatId
        newChatVM.composerText = "Draft before backgrounding"
        let cancelledTaskRef: Task<Void, Never>?
        await newChatVM.sendCurrentMessage()
        cancelledTaskRef = newChatVM.activeStreamTaskForTesting
        // Disconnect immediately on the same actor turn before streamTask executes its body
        newChatVM.disconnectStream()
        await cancelledTaskRef?.value

        #expect(postAttempts.withLock { $0 } == 0)
        #expect(controller.pendingUserMessages(for: speculativeChatId).isEmpty)
        #expect(!controller.cachedChatList.allItems.contains(where: { $0.id == speculativeChatId }))
        #expect(!controller.isChatRunning(speculativeChatId))
        #expect(newChatVM.pendingUserMessages.isEmpty)
        #expect(!newChatVM.isExistingChat)
        #expect(newChatVM.streamingTurn == nil)
        #expect(newChatVM.composerText == "Draft before backgrounding")

        // 1b. If Send A is cancelled and Send B immediately starts before Send A settles,
        // Send A cleans up only its own pending message without refilling composerText over Send B.
        allowPostSuccess.withLock { $0 = true }
        newChatVM.composerText = "Obsolete Send A"
        await newChatVM.sendCurrentMessage()
        let sendATask = newChatVM.activeStreamTaskForTesting
        newChatVM.disconnectStream()
        newChatVM.composerText = "Active Send B"
        await newChatVM.sendCurrentMessage()
        await sendATask?.value
        await newChatVM.waitForActiveStream()
        #expect(newChatVM.composerText.isEmpty)
        newChatVM.resetForNewChat()

        // 2. Rapid goal.updated transitions (completed turn + active next segment + metadata-only)
        // execute transcript fetch, stream attach, and goal detail refresh independently.
        let now = Date(timeIntervalSince1970: 1_797_424_800)
        let activeGoal = GoalDetail(
            id: "goal-sep-1",
            chatId: "chat-goal-sep",
            objective: "Verify separation",
            status: .active,
            maxCostUsd: 5.0,
            maxSteps: 100,
            maxDurationSeconds: 3600,
            startedAt: now,
            createdAt: now,
            updatedAt: now
        )
        let completedGoal = GoalDetail(
            id: "goal-sep-1",
            chatId: "chat-goal-sep",
            objective: "Verify separation",
            status: .completed,
            maxCostUsd: 5.0,
            maxSteps: 100,
            maxDurationSeconds: 3600,
            startedAt: now,
            completedAt: now.addingTimeInterval(20),
            createdAt: now,
            updatedAt: now.addingTimeInterval(20)
        )
        let goalVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-goal-sep",
                title: "Goal Chat",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                activeGoal: activeGoal
            )
        )
        defer { goalVM.resetForNewChat() }

        // Transition active -> completed (schedules transcript fetch), then immediately active + metadata-only
        goalVM.applyGoalUpdated(
            RealtimeGoalUpdatedSignal(
                chatId: "chat-goal-sep",
                goalId: "goal-sep-1",
                status: "completed",
                goal: completedGoal,
                nonce: UUID()
            )
        )
        goalVM.applyGoalUpdated(
            RealtimeGoalUpdatedSignal(
                chatId: "chat-goal-sep",
                goalId: "goal-sep-1",
                status: "active",
                goal: activeGoal,
                nonce: UUID()
            )
        )
        goalVM.applyGoalUpdated(
            RealtimeGoalUpdatedSignal(
                chatId: "chat-goal-sep",
                goalId: "goal-sep-1",
                status: "active",
                goal: nil,
                nonce: UUID()
            )
        )

        for _ in 0..<50 {
            if chatDetailFetches.withLock({ $0 }) >= 1
                && streamAttachAttempts.withLock({ $0 }) >= 1
                && goalDetailFetches.withLock({ $0 }) >= 1
            {
                break
            }
            try await Task.sleep(for: .milliseconds(10))
        }
        await goalVM.waitForActiveStream()

        #expect(chatDetailFetches.withLock { $0 } >= 1)
        #expect(streamAttachAttempts.withLock { $0 } >= 1)
        #expect(goalDetailFetches.withLock { $0 } >= 1)
    }

    @Test("Cancelled or replaced sends preserve edited question drafts, sibling permission errors, waiting runs, and complete composer attachments and goal state")
    @MainActor
    func entryScopedSendRollbackPreservesWaitingRunsDraftsPermissionsAndComposerIntent() async throws {
        let now = Date(timeIntervalSince1970: 1_797_425_000)

        let blockDraftSendEntered = AsyncTestSignal()
        let releaseDraftSend = DispatchSemaphore(value: 0)
        let blockPermissionAnswerEntered = AsyncTestSignal()
        let releasePermissionAnswer = DispatchSemaphore(value: 0)
        let blockSiblingSendEntered = AsyncTestSignal()
        let releaseSiblingSend = DispatchSemaphore(value: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            // 1. Complete composer intent: upload endpoint returns an uploaded file
            if method == "POST", path == "/api/v1/files" {
                let json = """
                [{"key":"uploads/csv-1","url":"https://s3.local/uploads/csv-1","name":"report.csv","contentType":"text/csv"}]
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            // 2. Recovery fetch + unsent draft edit before cancelled send settles
            if method == "POST", path == "/api/v1/chats/chat-draft-guard/messages" {
                blockDraftSendEntered.signal()
                _ = releaseDraftSend.wait(timeout: .now() + 2.0)
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }
            if method == "GET", path == "/api/v1/chats/chat-draft-guard" {
                let json = """
                {
                  "id": "chat-draft-guard",
                  "title": "Draft Guard",
                  "modelId": "moonshotai/kimi-k2",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:01:00Z",
                  "messages": [],
                  "queuedMessages": [],
                  "todos": [],
                  "pendingRequests": [
                    {
                      "id": "req-q-draft",
                      "runId": "run-draft-1",
                      "kind": "question",
                      "status": "pending",
                      "toolCallId": "tc-q-draft",
                      "toolName": "question",
                      "payload": {
                        "questions": [
                          {
                            "header": "Region",
                            "question": "Which region?",
                            "options": [{"label": "eu-west"}, {"label": "us-east"}],
                            "multiple": false
                          }
                        ]
                      },
                      "createdAt": "2026-12-16T10:00:30Z"
                    }
                  ],
                  "answeredRequests": [],
                  "activeGoal": null
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-draft-guard/stream" {
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }

            // 3. Replacement reply rejected with 400 after first reply was cancelled before settling
            if method == "POST", path == "/api/v1/chats/chat-replace-wait/messages" {
                let errorJSON = #"{"error":{"code":"validation_error","message":"Invalid replacement reply"}}"#
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 400,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(errorJSON.utf8)
                )
            }

            // 4. Sibling permission submission fails while sibling question send is cancelled
            if method == "POST", path == "/api/v1/runs/run-sib-1/answers" {
                blockPermissionAnswerEntered.signal()
                _ = releasePermissionAnswer.wait(timeout: .now() + 2.0)
                let errorJSON = #"{"error":{"code":"internal_error","message":"Permission service unavailable"}}"#
                return (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: 500,
                        httpVersion: nil,
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(errorJSON.utf8)
                )
            }
            if method == "POST", path == "/api/v1/chats/chat-sib-perm/messages" {
                blockSiblingSendEntered.signal()
                _ = releaseSiblingSend.wait(timeout: .now() + 2.0)
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer {
            releaseDraftSend.signal()
            releasePermissionAnswer.signal()
            releaseSiblingSend.signal()
            cleanup()
        }

        // Case A: Pre-dispatch composer cancellation restores text, uploaded attachments, AND Goal toggle
        let composerVM = ChatViewModel(controller: controller)
        let csvData = Data("col1,col2\n1,2\n".utf8)
        let prepared = PreparedAttachment(
            payload: FileUploadPayload(filename: "report.csv", contentType: "text/csv", data: csvData),
            kind: .document,
            sizeBytes: csvData.count,
            thumbnailData: nil
        )
        composerVM.enqueuePreparedAttachments([.success(prepared)])
        for _ in 0..<50 {
            if composerVM.uploadedAttachments.count == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(composerVM.uploadedAttachments.count == 1)
        composerVM.goalModeEnabled = true
        composerVM.composerText = "Audit uploaded CSV"

        await composerVM.sendCurrentMessage()
        let cancelledComposerTask = composerVM.activeStreamTaskForTesting
        composerVM.disconnectStream()
        await cancelledComposerTask?.value

        #expect(composerVM.composerText == "Audit uploaded CSV")
        #expect(composerVM.uploadedAttachments.map(\.name) == ["report.csv"])
        #expect(composerVM.goalModeEnabled == true)
        composerVM.resetForNewChat()

        // Case B: Recovery fetch + draft edit before cancelled send settles keeps edited draft intact
        let draftQuestion = PendingRunRequest(
            id: "req-q-draft",
            runId: "run-draft-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q-draft",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object([
                        "header": "Region",
                        "question": "Which region?",
                        "options": .array([.object(["label": "eu-west"]), .object(["label": "us-east"])]),
                        "multiple": false,
                    ]),
                ]),
            ],
            createdAt: now
        )
        let draftVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-draft-guard",
                title: "Draft Guard",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [draftQuestion]
            )
        )
        defer { draftVM.resetForNewChat() }
        controller.updateLocalChatWaitingState(chatId: "chat-draft-guard", waitingRunId: "run-draft-1")

        await draftVM.sendPrompt("Old speculative reply")
        let inFlightDraftSendTask = draftVM.activeStreamTaskForTesting
        try await blockDraftSendEntered.wait(timeout: .seconds(2))

        // Cancel in-flight send, run foreground recovery fetch, and edit the question draft before send settles
        await draftVM.handleForegroundResume()
        var editedDraft = draftVM.questionDraft(for: draftQuestion)
        editedDraft.answers[0] = QuestionPromptAnswer(selectedOptions: ["eu-west"], customText: "")
        draftVM.updateQuestionDraft(editedDraft, for: draftQuestion.id)

        releaseDraftSend.signal()
        await inFlightDraftSendTask?.value

        #expect(draftVM.questionDrafts[draftQuestion.id]?.answers.first?.selectedOptions == ["eu-west"])
        #expect(draftVM.pendingRequests.first(where: { $0.id == draftQuestion.id })?.status == .pending)
        #expect(draftVM.submissionState(for: draftQuestion.id) == .idle)

        // Case C: Cancelled reply A superseded by reply B that fails with 400 still restores waiting run & question
        let waitQuestion = PendingRunRequest(
            id: "req-q-wait",
            runId: "run-wait-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q-wait",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Confirm environment?"])])],
            createdAt: now
        )
        let replaceVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-replace-wait",
                title: "Waiting Run",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [waitQuestion]
            )
        )
        defer { replaceVM.resetForNewChat() }
        controller.updateLocalChatWaitingState(chatId: "chat-replace-wait", waitingRunId: "run-wait-1")

        await replaceVM.sendPrompt("First cancelled reply")
        let replyATask = replaceVM.activeStreamTaskForTesting
        replaceVM.disconnectStream()
        // Immediately start replacement reply B before reply A settles; server rejects reply B with 400
        await replaceVM.sendPrompt("Second rejected reply")
        await replyATask?.value
        await replaceVM.waitForActiveStream()

        #expect(replaceVM.waitingInputRunId == "run-wait-1")
        #expect(replaceVM.pendingRequests.first(where: { $0.id == waitQuestion.id })?.status == .pending)
        #expect(replaceVM.submissionState(for: waitQuestion.id) == .idle)
        #expect(controller.chatTruthStore.runStatesByChatId["chat-replace-wait"]?.status == .waitingInput)
        #expect(controller.chatTruthStore.runStatesByChatId["chat-replace-wait"]?.runId == "run-wait-1")

        // Case D: Settled sibling permission error (.failed) is not reverted to .submitting on question rollback
        let siblingPermission = PendingRunRequest(
            id: "req-perm-sib",
            runId: "run-sib-1",
            kind: .permission,
            status: .pending,
            toolCallId: "tc-perm-sib",
            toolName: "mcp__github__merge_pr",
            payload: ["toolName": .string("mcp__github__merge_pr")],
            createdAt: now
        )
        let siblingQuestion = PendingRunRequest(
            id: "req-q-sib",
            runId: "run-sib-1",
            kind: .question,
            status: .pending,
            toolCallId: "tc-q-sib",
            toolName: "question",
            payload: ["questions": .array([.object(["question": "Squash commits?"])])],
            createdAt: now.addingTimeInterval(1)
        )
        let siblingVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-sib-perm",
                title: "Sibling Requests",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [siblingPermission, siblingQuestion]
            )
        )
        defer { siblingVM.resetForNewChat() }
        controller.updateLocalChatWaitingState(chatId: "chat-sib-perm", waitingRunId: "run-sib-1")

        let permTask = Task {
            await siblingVM.submitPermissionDecision(.allow, for: siblingPermission)
        }
        try await blockPermissionAnswerEntered.wait(timeout: .seconds(2))
        #expect(siblingVM.submissionState(for: siblingPermission.id).isSubmitting)

        // Start chat reply for sibling question while permission is .submitting
        await siblingVM.sendPrompt("Yes, squash")
        let siblingSendTask = siblingVM.activeStreamTaskForTesting

        // Permission fails with HTTP 500 (.failed) before the cancelled question send settles
        releasePermissionAnswer.signal()
        await permTask.value
        #expect(siblingVM.submissionState(for: siblingPermission.id).errorMessage != nil)

        try await blockSiblingSendEntered.wait(timeout: .seconds(2))
        siblingVM.disconnectStream()
        releaseSiblingSend.signal()
        await siblingSendTask?.value

        // Question rolled back to idle/pending, while permission remains .failed (not stuck in .submitting)
        #expect(siblingVM.submissionState(for: siblingQuestion.id) == .idle)
        #expect(siblingVM.pendingRequests.first(where: { $0.id == siblingQuestion.id })?.status == .pending)
        #expect(!siblingVM.submissionState(for: siblingPermission.id).isSubmitting)
        #expect(siblingVM.submissionState(for: siblingPermission.id).errorMessage != nil)
    }

    @Test("Same-question dual rejection stays retryable, confirmed cancelled sends clear retry or preserve adopted drafts, and terminal Goal hydration survives background cancel")
    @MainActor
    func sameQuestionDualRejectionDraftAdoptionConfirmedRetryAndTerminalGoalHydration() async throws {
        let now = Date(timeIntervalSince1970: 1_797_426_000)

        let blockFormEntered = AsyncTestSignal()
        let releaseForm = DispatchSemaphore(value: 0)
        let confirmedCancelId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let adoptedSendId = OSAllocatedUnfairLock<String?>(initialState: nil)
        let allowTerminalGoalHydration = OSAllocatedUnfairLock<Bool>(initialState: false)
        let terminalGoalHydrationCalls = OSAllocatedUnfairLock<Int>(initialState: 0)

        let session = AppMockURLProtocol.makeSession { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""

            if method == "POST", path == "/api/v1/files" {
                let json = """
                [{"key":"uploads/notes-1","url":"https://s3.local/uploads/notes-1","name":"notes.txt","contentType":"text/plain"}]
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            // 1. Same-question form 500 + chat reply 400
            if method == "POST", path == "/api/v1/runs/run-same-q/answers" {
                blockFormEntered.signal()
                _ = releaseForm.wait(timeout: .now() + 2.0)
                let err = #"{"error":{"code":"internal_error","message":"Form submit failed"}}"#
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 500, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(err.utf8)
                )
            }
            if method == "POST", path == "/api/v1/chats/chat-same-q/messages" {
                let err = #"{"error":{"code":"validation_error","message":"Chat reply rejected"}}"#
                return (
                    HTTPURLResponse(url: request.url!, statusCode: 400, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!,
                    Data(err.utf8)
                )
            }

            // 2. Confirmed cancelled send clears retry state without erasing newer composer draft
            if method == "GET", path == "/api/v1/chats/chat-cancel-confirm" {
                let msgId = confirmedCancelId.withLock { $0 } ?? "u-cancel-1"
                let json = """
                {
                  "id": "chat-cancel-confirm",
                  "title": "Cancel Confirm",
                  "modelId": "moonshotai/kimi-k2",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:01:00Z",
                  "messages": [
                    {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"Cancelled but accepted"}],"runId":"\(msgId)","isForked":false},
                    {"id":"a-ok-1","role":"assistant","parts":[{"type":"text","text":"Server completed it"}],"metadata":{"runStatus":"completed","stopReason":"end_turn"},"runId":"\(msgId)","isForked":false}
                  ],
                  "queuedMessages": [],
                  "todos": [],
                  "pendingRequests": [],
                  "answeredRequests": [],
                  "activeGoal": null
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-cancel-confirm/stream" {
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }

            // 3. Adopted restored draft keeps attachment + Goal toggle when original send is confirmed
            if method == "GET", path == "/api/v1/chats/chat-adopt-draft" {
                let msgId = adoptedSendId.withLock { $0 } ?? "u-adopt-1"
                let json = """
                {
                  "id": "chat-adopt-draft",
                  "title": "Adopted Draft",
                  "modelId": "moonshotai/kimi-k2",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:01:00Z",
                  "messages": [
                    {"id":"\(msgId)","role":"user","parts":[{"type":"text","text":"Initial draft"}],"runId":"\(msgId)","isForked":false}
                  ],
                  "queuedMessages": [],
                  "todos": [],
                  "pendingRequests": [],
                  "answeredRequests": [],
                  "activeGoal": null
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-adopt-draft/stream" {
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }

            // 4. Terminal Goal hydration retries on foreground reload after disconnectStream cancels first attempt
            if method == "GET", path == "/api/v1/chats/chat-term-goal" {
                let json = """
                {
                  "id": "chat-term-goal",
                  "title": "Goal Summary Recovery",
                  "modelId": "moonshotai/kimi-k2",
                  "isIncognito": false,
                  "pinnedAt": null,
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:02:00Z",
                  "messages": [],
                  "queuedMessages": [],
                  "todos": [],
                  "pendingRequests": [],
                  "answeredRequests": [],
                  "activeGoal": null
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }
            if method == "GET", path == "/api/v1/chats/chat-term-goal/stream" {
                return Self.sseResponse(url: request.url!, headers: [:], body: "data: [DONE]\n\n")
            }
            if method == "GET", path == "/api/v1/goals/goal-term-1" {
                terminalGoalHydrationCalls.withLock { $0 += 1 }
                if !allowTerminalGoalHydration.withLock({ $0 }) {
                    throw URLError(.networkConnectionLost)
                }
                let json = """
                {
                  "id": "goal-term-1",
                  "chatId": "chat-term-goal",
                  "objective": "Ship clean release",
                  "status": "completed",
                  "maxCostUsd": 5.0,
                  "maxSteps": 100,
                  "maxDurationSeconds": 3600,
                  "costUsd": 0.4,
                  "totalSteps": 8,
                  "totalTokens": 2400,
                  "runsCount": 2,
                  "stagnantRuns": 0,
                  "elapsedSeconds": 45,
                  "summary": "All checks verified.",
                  "startedAt": "2026-12-16T10:00:00Z",
                  "completedAt": "2026-12-16T10:00:45Z",
                  "createdAt": "2026-12-16T10:00:00Z",
                  "updatedAt": "2026-12-16T10:00:45Z"
                }
                """
                return Self.jsonResponse(url: request.url!, json: json)
            }

            return Self.emptyOK(for: request)
        }

        let (controller, _, cleanup) = try Self.makeController(urlSession: session)
        defer {
            releaseForm.signal()
            cleanup()
        }

        // Case 1: Form submit 500 + chat reply 400 on the same question keeps question pending with form error
        let sameQuestion = PendingRunRequest(
            id: "req-same-1",
            runId: "run-same-q",
            kind: .question,
            status: .pending,
            toolCallId: "tc-same-1",
            toolName: "question",
            payload: [
                "questions": .array([
                    .object([
                        "question": "Pick target?",
                        "options": .array([.object(["label": "prod"]), .object(["label": "staging"])]),
                        "multiple": false,
                    ]),
                ]),
            ],
            createdAt: now
        )
        let sameQVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-same-q",
                title: "Same Question",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                pendingRequests: [sameQuestion]
            )
        )
        defer { sameQVM.resetForNewChat() }
        controller.updateLocalChatWaitingState(chatId: "chat-same-q", waitingRunId: "run-same-q")

        var formDraft = sameQVM.questionDraft(for: sameQuestion)
        formDraft.answers[0] = QuestionPromptAnswer(selectedOptions: ["staging"], customText: "")
        sameQVM.updateQuestionDraft(formDraft, for: sameQuestion.id)

        let formTask = Task {
            await sameQVM.submitQuestionAnswer(for: sameQuestion)
        }
        try await blockFormEntered.wait(timeout: .seconds(2))
        #expect(sameQVM.submissionState(for: sameQuestion.id).isSubmitting)

        // Start chat reply on the same question before form POST settles
        await sameQVM.sendPrompt("Use staging instead")
        releaseForm.signal()
        await formTask.value
        await sameQVM.waitForActiveStream()

        // Question row rolled back to .pending (visible in active cards) AND keeps the form's .failed error
        #expect(sameQVM.pendingRequests.first(where: { $0.id == sameQuestion.id })?.status == .pending)
        #expect(sameQVM.activeDisplayPendingRequests.map(\.id) == [sameQuestion.id])
        #expect(sameQVM.submissionState(for: sameQuestion.id).errorMessage != nil)
        #expect(!sameQVM.submissionState(for: sameQuestion.id).isSubmitting)

        // Case 2: Cancelled send fallback retry clears once server confirms the message, preserving newer draft
        let cancelConfirmVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-cancel-confirm",
                title: "Cancel Confirm",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            )
        )
        defer { cancelConfirmVM.resetForNewChat() }
        cancelConfirmVM.composerText = "Cancelled but accepted"
        await cancelConfirmVM.sendCurrentMessage()
        let sentCancelId = try #require(cancelConfirmVM.pendingUserMessages.first?.id)
        confirmedCancelId.withLock { $0 = sentCancelId }
        let cancelTask = cancelConfirmVM.activeStreamTaskForTesting
        cancelConfirmVM.disconnectStream()
        // User types a newer draft before cancellation settles -> fallback records cancelledSendRetry
        cancelConfirmVM.composerText = "Newer follow-up draft"
        await cancelTask?.value
        #expect(cancelConfirmVM.lastFailedPrompt == "Cancelled but accepted")
        #expect(cancelConfirmVM.inlineError != nil)

        // Foreground reload confirms the server accepted sentCancelId -> clears retry & error, keeps newer draft
        await cancelConfirmVM.handleForegroundResume()
        #expect(cancelConfirmVM.lastFailedPrompt == nil)
        #expect(cancelConfirmVM.inlineError == nil)
        #expect(cancelConfirmVM.composerText == "Newer follow-up draft")

        // Case 3: Editing a restored draft adopts its attachment and Goal toggle when original send is confirmed
        let adoptVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-adopt-draft",
                title: "Adopted Draft",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: []
            )
        )
        defer { adoptVM.resetForNewChat() }
        let txtData = Data("notes".utf8)
        adoptVM.enqueuePreparedAttachments([
            .success(
                PreparedAttachment(
                    payload: FileUploadPayload(filename: "notes.txt", contentType: "text/plain", data: txtData),
                    kind: .document,
                    sizeBytes: txtData.count,
                    thumbnailData: nil
                )
            ),
        ])
        for _ in 0..<50 {
            if adoptVM.uploadedAttachments.count == 1 { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        adoptVM.goalModeEnabled = true
        adoptVM.composerText = "Initial draft"
        await adoptVM.sendCurrentMessage()
        let origAdoptId = try #require(adoptVM.pendingUserMessages.first?.id)
        adoptedSendId.withLock { $0 = origAdoptId }
        let adoptCancelTask = adoptVM.activeStreamTaskForTesting
        adoptVM.disconnectStream()
        await adoptCancelTask?.value
        #expect(adoptVM.composerText == "Initial draft")
        #expect(adoptVM.uploadedAttachments.map(\.name) == ["notes.txt"])
        #expect(adoptVM.goalModeEnabled == true)

        // User edits the restored text, adopting the attachment and Goal toggle for their next message
        adoptVM.composerText = "Edited follow-up using same file"
        await adoptVM.handleForegroundResume()
        #expect(adoptVM.composerText == "Edited follow-up using same file")
        #expect(adoptVM.uploadedAttachments.map(\.name) == ["notes.txt"])
        #expect(adoptVM.goalModeEnabled == true)

        // Case 4: Terminal Goal hydration survives disconnectStream and completes on foreground reload
        let initialActiveGoal = GoalDetail(
            id: "goal-term-1",
            chatId: "chat-term-goal",
            objective: "Ship clean release",
            status: .active,
            maxCostUsd: 5.0,
            maxSteps: 100,
            maxDurationSeconds: 3600,
            startedAt: now,
            createdAt: now,
            updatedAt: now
        )
        let termGoalVM = ChatViewModel(
            controller: controller,
            initialDetail: ChatDetail(
                id: "chat-term-goal",
                title: "Goal Summary Recovery",
                modelId: "moonshotai/kimi-k2",
                isIncognito: false,
                pinnedAt: nil,
                createdAt: now,
                updatedAt: now,
                messages: [],
                activeGoal: initialActiveGoal
            )
        )
        defer { termGoalVM.resetForNewChat() }

        // First reload clears live activeGoal (`activeGoal: null`) while initial hydration fails/cancels on background
        await termGoalVM.handleForegroundResume()
        termGoalVM.disconnectStream()
        #expect(termGoalVM.activeGoal == nil)
        #expect(termGoalVM.activeGoalStatus == nil)

        // Next foreground reload retries hydration using retained pendingTerminalGoalHydrationId
        allowTerminalGoalHydration.withLock { $0 = true }
        await termGoalVM.handleForegroundResume()
        for _ in 0..<50 {
            if termGoalVM.activeGoal?.status == .completed { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(termGoalVM.activeGoal?.id == "goal-term-1")
        #expect(termGoalVM.activeGoal?.status == .completed)
        #expect(termGoalVM.activeGoal?.summary == "All checks verified.")
        #expect(terminalGoalHydrationCalls.withLock { $0 } >= 1)
    }
}

@Suite("Message Context Menu Preview Layout Tests")
struct MessageContextMenuPreviewLayoutTests {
    @Test("Preserves natural size for short content within bounds")
    func shortContentKeepsNaturalSize() {
        let clamped = MessageContextMenuPreviewLayout.clampedSize(
            measured: CGSize(width: 140, height: 52),
            proposed: .unspecified,
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight
        )
        #expect(clamped == CGSize(width: 140, height: 52))
    }

    @Test("Clamps tall content to maxHeight and wide content to maxWidth")
    func longContentClampsToMaxDimensions() {
        let clamped = MessageContextMenuPreviewLayout.clampedSize(
            measured: CGSize(width: 480, height: 1400),
            proposed: .unspecified,
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight
        )
        #expect(clamped == CGSize(
            width: MessageContextMenuPreviewLayout.assistantMaxWidth,
            height: MessageContextMenuPreviewLayout.maxHeight
        ))
    }

    @Test("Respects smaller proposed bounds when context menu constrains space")
    func respectsSmallerProposal() {
        let clamped = MessageContextMenuPreviewLayout.clampedSize(
            measured: CGSize(width: 300, height: 800),
            proposed: ProposedViewSize(width: 260, height: 220),
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight
        )
        #expect(clamped == CGSize(width: 260, height: 220))
    }

    @Test("Hosted preview card caps height for long text while staying compact for short text")
    @MainActor
    func hostedPreviewCardCapsLongMessages() {
        let shortCard = MessageContextMenuPreviewCard(
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight,
            backgroundColor: KorgiTheme.surface
        ) {
            Text("Short reply")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        let shortSize = UIHostingController(rootView: shortCard)
            .sizeThatFits(in: CGSize(width: 393, height: 852))
        #expect(shortSize.width <= MessageContextMenuPreviewLayout.assistantMaxWidth)
        #expect(shortSize.height > 0 && shortSize.height < 120)

        let longText = Array(repeating: "This is a long message paragraph with enough lines to overflow the preview height.", count: 30)
            .joined(separator: "\n\n")
        let longCard = MessageContextMenuPreviewCard(
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight,
            backgroundColor: KorgiTheme.surface
        ) {
            Text(longText)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
        }
        let longSize = UIHostingController(rootView: longCard)
            .sizeThatFits(in: CGSize(width: 393, height: 852))
        #expect(longSize.width <= MessageContextMenuPreviewLayout.assistantMaxWidth + 0.5)
        #expect(longSize.height <= MessageContextMenuPreviewLayout.maxHeight + 0.5)
        #expect(longSize.height >= MessageContextMenuPreviewLayout.maxHeight - 1.0)
    }
}
