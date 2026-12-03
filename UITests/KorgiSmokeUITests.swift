import Foundation
import Network
import XCTest

final class KorgiSmokeUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    @MainActor
    func testServerOnboardingLoginSendStreamPinAndDelete() throws {
        let server = try LoopbackKorgiStubServer()
        defer { server.stop() }

        let app = XCUIApplication()
        app.launchArguments = ["-uiTestCleanState", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        // 1. Server URL onboarding
        let urlField = app.textFields["onboarding.url_field"]
        XCTAssertTrue(urlField.waitForExistence(timeout: 10))
        urlField.tap()
        urlField.typeText("http://127.0.0.1:\(server.port)")

        let continueButton = app.buttons["onboarding.continue_button"]
        XCTAssertTrue(continueButton.isEnabled)
        continueButton.tap()

        // 2. Login
        let usernameField = app.textFields["login.username_field"]
        XCTAssertTrue(usernameField.waitForExistence(timeout: 10))
        usernameField.tap()
        usernameField.typeText("admin")

        let passwordField = app.secureTextFields["login.password_field"]
        XCTAssertTrue(passwordField.exists)
        passwordField.tap()
        passwordField.typeText("secret-password")

        let submitButton = app.buttons["login.submit_button"]
        XCTAssertTrue(submitButton.isEnabled)
        submitButton.tap()

        // 3. Send & stream
        let composerField = app.textFields["chat.composer_field"].firstMatch
        XCTAssertTrue(composerField.waitForExistence(timeout: 8))
        composerField.tap()
        composerField.typeText("Hello Korgi")

        let sendButton = app.buttons["chat.send_button"]
        XCTAssertTrue(sendButton.waitForExistence(timeout: 5))
        sendButton.tap()

        let streamedReply = app.staticTexts["Smoke test reply ok"]
        XCTAssertTrue(streamedReply.waitForExistence(timeout: 10))

        // 4. Open sidebar, pin the chat, verify it moves to Pinned
        let drawerButton = app.buttons["chat.drawer_button"]
        if drawerButton.waitForExistence(timeout: 3) {
            drawerButton.tap()
        }

        let chatRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar.chat_row.'")).firstMatch
        XCTAssertTrue(chatRow.waitForExistence(timeout: 8))
        chatRow.press(forDuration: 0.9)

        let pinMenuItem = app.buttons["Pin"]
        XCTAssertTrue(pinMenuItem.waitForExistence(timeout: 5))
        pinMenuItem.tap()

        let pinnedHeader = app.staticTexts["Pinned"]
        XCTAssertTrue(pinnedHeader.waitForExistence(timeout: 8))
        XCTAssertTrue(server.didPinChat)

        // 5. Delete the chat via context menu & confirmation dialog
        let pinnedChatRow = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sidebar.chat_row.'")).firstMatch
        XCTAssertTrue(pinnedChatRow.waitForExistence(timeout: 5))
        pinnedChatRow.press(forDuration: 0.9)

        let deleteMenuItem = app.buttons["Delete"]
        XCTAssertTrue(deleteMenuItem.waitForExistence(timeout: 5))
        deleteMenuItem.tap()

        let confirmDeleteButton = app.buttons["sidebar.delete_confirm_button"].firstMatch
        XCTAssertTrue(confirmDeleteButton.waitForExistence(timeout: 5))
        confirmDeleteButton.tap()

        let emptyState = app.staticTexts["No chats yet"]
        XCTAssertTrue(emptyState.waitForExistence(timeout: 8))
        XCTAssertTrue(server.didDeleteChat)
    }
}

private final class LoopbackKorgiStubServer: @unchecked Sendable {
    private(set) var port: UInt16 = 0
    private let listener: NWListener
    private let queue = DispatchQueue(label: "si.korgi.uitests.stub-server")
    private let lock = NSLock()
    private var connections: [NWConnection] = []

    private var chatTitle: String?
    private var chatId: String?
    private var isPinned = false
    private var lastUserPrompt = "Hello Korgi"
    private(set) var didPinChat = false
    private(set) var didDeleteChat = false

    init() throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: .any)
        self.listener = listener

        let ready = DispatchSemaphore(value: 0)
        listener.stateUpdateHandler = { state in
            if case .ready = state {
                ready.signal()
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            self?.accept(conn)
        }
        listener.start(queue: queue)
        if ready.wait(timeout: .now() + 5) == .timedOut {
            throw NSError(domain: "LoopbackKorgiStubServer", code: 1)
        }
        guard let boundPort = listener.port?.rawValue else {
            throw NSError(domain: "LoopbackKorgiStubServer", code: 2)
        }
        self.port = boundPort
    }

    func stop() {
        listener.cancel()
        lock.lock()
        let active = connections
        connections.removeAll()
        lock.unlock()
        active.forEach { $0.cancel() }
    }

    private func accept(_ conn: NWConnection) {
        lock.lock()
        connections.append(conn)
        lock.unlock()
        conn.start(queue: queue)
        readRequest(from: conn, buffer: Data())
    }

    private func readRequest(from conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var current = buffer
            if let data { current.append(data) }

            if let headerEnd = current.range(of: Data("\r\n\r\n".utf8)) {
                let headerData = current[..<headerEnd.lowerBound]
                let headerText = String(data: headerData, encoding: .utf8) ?? ""
                let contentLength = self.parseContentLength(headerText)
                let bodyStart = headerEnd.upperBound
                let availableBody = current.count - bodyStart
                if availableBody >= contentLength {
                    let bodyData = current[bodyStart..<(bodyStart + contentLength)]
                    self.handleHTTPRequest(headerText: headerText, bodyData: Data(bodyData), on: conn)
                    return
                }
            }

            if isComplete || error != nil {
                conn.cancel()
                return
            }
            self.readRequest(from: conn, buffer: current)
        }
    }

    private func parseContentLength(_ header: String) -> Int {
        for line in header.split(separator: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                return Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        return 0
    }

    private func handleHTTPRequest(headerText: String, bodyData: Data, on conn: NWConnection) {
        let firstLine = headerText.split(separator: "\r\n").first ?? ""
        let tokens = firstLine.split(separator: " ")
        let method = tokens.count > 0 ? String(tokens[0]) : "GET"
        let rawPath = tokens.count > 1 ? String(tokens[1]) : "/"
        let path = rawPath.split(separator: "?").first.map(String.init) ?? rawPath

        if method == "GET" && path == "/api/v1/server" {
            sendJSON(#"{"name":"Smoke Korgi","version":"0.1.0","minAppVersion":null,"features":{"push":false,"mcp":false}}"#, on: conn)
            return
        }

        if method == "POST" && path == "/api/v1/auth/login" {
            sendJSON(#"{"token":"smoke-tok-123","expiresAt":"2027-01-01T00:00:00Z","user":{"id":"u1","username":"admin"}}"#, on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/me" {
            sendJSON(#"{"id":"u1","username":"admin"}"#, on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/bots" {
            sendJSON("[]", on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/models" {
            sendJSON(#"{"defaultModel":"openai/gpt-4o","models":[{"id":"openai/gpt-4o","name":"GPT-4o","contextLength":128000,"pricing":{"prompt":2.5,"completion":10},"capabilities":{"tools":true,"images":true,"reasoning":false}}]}"#, on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/notifications" {
            sendJSON("[]", on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/chats" {
            sendJSON(buildChatListJSON(), on: conn)
            return
        }

        if method == "GET" && path == "/api/v1/events" {
            let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\n\r\n: keepalive\n\n"
            conn.send(content: Data(headers.utf8), completion: .contentProcessed { _ in })
            return
        }

        if method == "POST", path.hasPrefix("/api/v1/chats/"), path.hasSuffix("/messages") {
            let trimmed = path.dropFirst("/api/v1/chats/".count).dropLast("/messages".count)
            let id = String(trimmed)
            if let json = try? JSONSerialization.jsonObject(with: bodyData) as? [String: Any],
               let userMsg = json["userMessage"] as? [String: Any],
               let parts = userMsg["parts"] as? [[String: Any]],
               let firstText = parts.first?["text"] as? String
            {
                lock.lock()
                lastUserPrompt = firstText
                lock.unlock()
            }
            lock.lock()
            chatId = id
            chatTitle = "Smoke Test Chat"
            isPinned = false
            lock.unlock()

            let sse = [
                #"data: {"type":"start","messageId":"msg-asst-1"}"#,
                #"data: {"type":"text-start","id":"t1"}"#,
                #"data: {"type":"text-delta","id":"t1","delta":"Smoke test reply ok"}"#,
                #"data: {"type":"text-end","id":"t1"}"#,
                #"data: {"type":"finish","finishReason":"stop"}"#,
                "data: [DONE]",
            ].joined(separator: "\n\n") + "\n\n"
            let response = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nContent-Length: \(sse.utf8.count)\r\nConnection: keep-alive\r\n\r\n" + sse
            conn.send(content: Data(response.utf8), completion: .contentProcessed { [weak self] _ in
                self?.readRequest(from: conn, buffer: Data())
            })
            return
        }

        if method == "POST", path.hasPrefix("/api/v1/chats/"), path.hasSuffix("/pin") {
            lock.lock()
            isPinned = true
            didPinChat = true
            lock.unlock()
            sendJSON(#"{"pinnedAt":"2026-12-03T12:00:00Z"}"#, on: conn)
            return
        }

        if method == "DELETE", path.hasPrefix("/api/v1/chats/"), path.hasSuffix("/pin") {
            lock.lock()
            isPinned = false
            lock.unlock()
            sendJSON(#"{"pinnedAt":null}"#, on: conn)
            return
        }

        if method == "GET", path.hasPrefix("/api/v1/chats/") {
            let id = String(path.dropFirst("/api/v1/chats/".count))
            sendJSON(buildChatDetailJSON(id: id), on: conn)
            return
        }

        if method == "DELETE", path.hasPrefix("/api/v1/chats/") {
            lock.lock()
            chatId = nil
            chatTitle = nil
            isPinned = false
            didDeleteChat = true
            lock.unlock()
            sendJSON(#"{"ok":true}"#, on: conn)
            return
        }

        sendJSON(#"{"error":{"code":"not_found","message":"Not found"}}"#, status: "404 Not Found", on: conn)
    }

    private func buildChatListJSON() -> String {
        lock.lock()
        let id = chatId
        let title = chatTitle
        let pinned = isPinned
        lock.unlock()

        guard let id, let title else {
            return #"{"pinned":[],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#
        }
        let pinnedValue = pinned ? #""2026-12-03T12:00:00Z""# : "null"
        let item = """
        {"id":"\(id)","title":"\(title)","modelId":"openai/gpt-4o","isIncognito":false,"pinnedAt":\(pinnedValue),"createdAt":"2026-12-03T12:00:00Z","updatedAt":"2026-12-03T12:00:00Z","unreadNotificationCount":0}
        """
        if pinned {
            return #"{"pinned":[\#(item)],"today":[],"thisWeek":[],"thisMonth":[],"older":[]}"#
        }
        return #"{"pinned":[],"today":[\#(item)],"thisWeek":[],"thisMonth":[],"older":[]}"#
    }

    private func buildChatDetailJSON(id: String) -> String {
        lock.lock()
        let title = chatTitle ?? "Smoke Test Chat"
        let pinned = isPinned
        let prompt = lastUserPrompt
        lock.unlock()
        let pinnedValue = pinned ? #""2026-12-03T12:00:00Z""# : "null"
        return """
        {
          "id":"\(id)",
          "title":"\(title)",
          "modelId":"openai/gpt-4o",
          "isIncognito":false,
          "pinnedAt":\(pinnedValue),
          "createdAt":"2026-12-03T12:00:00Z",
          "updatedAt":"2026-12-03T12:00:00Z",
          "messages":[
            {"id":"msg-user-1","role":"user","isForked":false,"createdAt":"2026-12-03T12:00:00Z","parts":[{"type":"text","text":"\(prompt)"}]},
            {"id":"msg-asst-1","role":"assistant","isForked":false,"createdAt":"2026-12-03T12:00:01Z","parts":[{"type":"text","text":"Smoke test reply ok"}]}
          ],
          "pendingRequests":[],
          "queuedMessages":[],
          "todos":[]
        }
        """
    }

    private func sendJSON(_ body: String, status: String = "200 OK", on conn: NWConnection) {
        let data = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(data.count)\r\nConnection: keep-alive\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(data)
        conn.send(content: payload, completion: .contentProcessed { [weak self] _ in
            self?.readRequest(from: conn, buffer: Data())
        })
    }
}
