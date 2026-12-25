import Foundation
import KorgiCore
import Testing

@Suite("Artifacts DTOs, API, Stream Reconciliation & Sandbox HTML Builder Tests")
struct ArtifactsTests {
    @Test("ArtifactKind decodes known values, falls back on unknown, and maps extensions & filenames")
    func artifactKindDecodingAndFilenames() throws {
        let decoder = KorgiCoding.makeDecoder()
        for raw in ["html", "svg", "markdown", "mermaid", "code"] {
            let decoded = try decoder.decode(ArtifactKind.self, from: Data("\"\(raw)\"".utf8))
            #expect(decoded.rawValue == raw)
            if case .unknown = decoded {
                Issue.record("Unexpected unknown kind for \(raw)")
            }
        }
        let future = try decoder.decode(ArtifactKind.self, from: Data("\"canvas3d\"".utf8))
        #expect(future == .unknown("canvas3d"))
        #expect(future.rawValue == "canvas3d")

        #expect(ArtifactKind.html.suggestedFilename(title: "Budget Calculator", language: nil, version: 2) == "Budget-Calculator-v2.html")
        #expect(ArtifactKind.svg.suggestedFilename(title: "Korgi Logo!", language: nil) == "Korgi-Logo.svg")
        #expect(ArtifactKind.markdown.suggestedFilename(title: "Architecture Notes", language: nil) == "Architecture-Notes.md")
        #expect(ArtifactKind.mermaid.suggestedFilename(title: "Auth Flow", language: nil) == "Auth-Flow.mmd")
        #expect(ArtifactKind.code.suggestedFilename(title: "Parser", language: "swift", version: 3) == "Parser-v3.swift")
        #expect(ArtifactKind.code.suggestedFilename(title: "   ", language: "python") == "artifact.py")
        #expect(ArtifactKind.code.suggestedFilename(title: "../secret/path", language: "typescript") == "secret-path.ts")
    }

    @Test("ArtifactDetail, ArtifactVersionDetail, and ChatDetail.artifacts decode cleanly")
    func decodeArtifactDTOsAndChatDetailArtifacts() throws {
        let detailJSON = """
        {
          "id": "art-1",
          "chatId": "chat-1",
          "botId": "bot-1",
          "botName": "Builder Bot",
          "title": "Tip Calculator",
          "kind": "html",
          "language": null,
          "latestVersion": 2,
          "content": "<!doctype html><html><body><h1>v2</h1></body></html>",
          "versions": [
            {
              "version": 1,
              "summary": "Initial build",
              "botId": "bot-1",
              "botName": "Builder Bot",
              "createdAt": "2026-12-25T09:00:00Z"
            },
            {
              "version": 2,
              "summary": "Added dark mode toggle",
              "botId": "bot-2",
              "botName": "Design Bot",
              "createdAt": "2026-12-25T09:10:00Z"
            }
          ],
          "createdAt": "2026-12-25T09:00:00Z",
          "updatedAt": "2026-12-25T09:10:00Z"
        }
        """
        let detail = try KorgiCoding.makeDecoder().decode(ArtifactDetail.self, from: Data(detailJSON.utf8))
        #expect(detail.id == "art-1")
        #expect(detail.kind == .html)
        #expect(detail.latestVersion == 2)
        #expect(detail.versions.count == 2)
        #expect(detail.versions[1].botName == "Design Bot")
        #expect(detail.versions[1].summary == "Added dark mode toggle")

        let versionJSON = """
        {
          "artifactId": "art-1",
          "version": 1,
          "summary": "Initial build",
          "botId": "bot-1",
          "botName": "Builder Bot",
          "content": "<h1>v1</h1>",
          "createdAt": "2026-12-25T09:00:00Z"
        }
        """
        let version = try KorgiCoding.makeDecoder().decode(ArtifactVersionDetail.self, from: Data(versionJSON.utf8))
        #expect(version.artifactId == "art-1")
        #expect(version.version == 1)
        #expect(version.content == "<h1>v1</h1>")

        let chatJSON = """
        {
          "id": "chat-1",
          "title": "Mini App",
          "modelId": "anthropic/claude-sonnet-4",
          "isIncognito": false,
          "pinnedAt": null,
          "createdAt": "2026-12-25T09:00:00Z",
          "updatedAt": "2026-12-25T09:10:00Z",
          "messages": [],
          "artifacts": [
            {
              "id": "art-1",
              "chatId": "chat-1",
              "botId": "bot-1",
              "botName": "Builder Bot",
              "title": "Tip Calculator",
              "kind": "html",
              "language": null,
              "latestVersion": 2,
              "createdAt": "2026-12-25T09:00:00Z",
              "updatedAt": "2026-12-25T09:10:00Z"
            }
          ]
        }
        """
        let chat = try KorgiCoding.makeDecoder().decode(ChatDetail.self, from: Data(chatJSON.utf8))
        #expect(chat.artifacts.count == 1)
        #expect(chat.artifacts[0].id == "art-1")
        #expect(chat.artifacts[0].latestVersion == 2)
    }

    @Test("ChatStreamReducer reconciles data-artifact updates in place and AssistantTurnPresentation extracts them")
    func streamReconciliationAndPresentation() throws {
        var state = StreamingTurnState()

        let v1Chunk = try StreamChunk.decode(from: """
        {
          "type": "data-artifact",
          "id": "artifact:art-42",
          "data": {
            "id": "artifact:art-42",
            "artifactId": "art-42",
            "title": "Pomodoro Timer",
            "kind": "html",
            "language": null,
            "version": 1,
            "summary": "Initial timer",
            "botId": "bot-1",
            "botName": "Studio Bot"
          }
        }
        """)
        let v2Chunk = try StreamChunk.decode(from: """
        {
          "type": "data-artifact",
          "id": "artifact:art-42",
          "data": {
            "id": "artifact:art-42",
            "artifactId": "art-42",
            "title": "Pomodoro Timer",
            "kind": "html",
            "language": null,
            "version": 2,
            "summary": "Added break interval controls",
            "botId": "bot-1",
            "botName": "Studio Bot"
          }
        }
        """)

        ChatStreamReducer.reduce(&state, chunk: v1Chunk)
        #expect(state.latestStreamedArtifactVersion(for: "art-42") == 1)

        ChatStreamReducer.reduce(&state, chunk: v2Chunk)
        #expect(state.latestStreamedArtifactVersion(for: "art-42") == 2)

        let presentation = AssistantTurnPresentation.from(streamingTurn: state)
        #expect(presentation.artifacts.count == 1)
        #expect(presentation.artifacts[0].artifactId == "art-42")
        #expect(presentation.artifacts[0].version == 2)
        #expect(presentation.artifacts[0].summary == "Added break interval controls")
        #expect(presentation.artifacts[0].botName == "Studio Bot")

        // Stored message / bookmark extraction produces the identical inline card model.
        let storedMessageJSON = """
        {
          "id": "msg-1",
          "role": "assistant",
          "isForked": false,
          "parts": [
            { "type": "text", "text": "Here is your updated timer." },
            {
              "type": "data-artifact",
              "id": "artifact:art-42",
              "data": {
                "id": "artifact:art-42",
                "artifactId": "art-42",
                "title": "Pomodoro Timer",
                "kind": "html",
                "language": null,
                "version": 2,
                "summary": "Added break interval controls",
                "botId": "bot-1",
                "botName": "Studio Bot"
              }
            }
          ]
        }
        """
        let storedMessage = try KorgiCoding.makeDecoder().decode(ChatMessage.self, from: Data(storedMessageJSON.utf8))
        let storedPresentation = AssistantTurnPresentation.from(message: storedMessage)
        #expect(storedPresentation.artifacts == presentation.artifacts)
    }

    @Test("KorgiAPIClient hits all Artifacts REST endpoints with filters")
    func apiClientArtifactsEndpoints() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-art", for: serverURL)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))

        let session = MockURLProtocol.makeSession { request in
            let url = try #require(request.url)
            let method = request.httpMethod ?? ""
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer tok-art")

            if method == "GET" && url.path == "/api/v1/artifacts" {
                let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
                let query = Dictionary(
                    uniqueKeysWithValues: (components?.queryItems ?? []).compactMap { item in
                        item.value.map { (item.name, $0) }
                    }
                )
                #expect(query["botId"] == "bot-1")
                #expect(query["kind"] == "html")
                let body = """
                [{
                  "id": "art-1",
                  "chatId": "chat-1",
                  "botId": "bot-1",
                  "botName": "Builder",
                  "title": "App",
                  "kind": "html",
                  "language": null,
                  "latestVersion": 2,
                  "createdAt": "2026-12-25T09:00:00Z",
                  "updatedAt": "2026-12-25T09:10:00Z"
                }]
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }

            if method == "GET" && url.path == "/api/v1/artifacts/art-1" {
                let body = """
                {
                  "id": "art-1",
                  "chatId": "chat-1",
                  "botId": "bot-1",
                  "botName": "Builder",
                  "title": "App",
                  "kind": "html",
                  "language": null,
                  "latestVersion": 2,
                  "content": "<h1>v2</h1>",
                  "versions": [],
                  "createdAt": "2026-12-25T09:00:00Z",
                  "updatedAt": "2026-12-25T09:10:00Z"
                }
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }

            if method == "GET" && url.path == "/api/v1/artifacts/art-1/versions/1" {
                let body = """
                {
                  "artifactId": "art-1",
                  "version": 1,
                  "summary": "v1",
                  "botId": "bot-1",
                  "botName": "Builder",
                  "content": "<h1>v1</h1>",
                  "createdAt": "2026-12-25T09:00:00Z"
                }
                """
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(body.utf8))
            }

            if method == "DELETE" && url.path == "/api/v1/artifacts/art-1" {
                return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(#"{"ok":true}"#.utf8))
            }

            Issue.record("Unexpected request \(method) \(url)")
            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let api = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: session,
                sessionStore: sessionStore,
                credentialStore: credentials
            )
        )

        let listed = try await api.listArtifacts(botId: "bot-1", kind: .html)
        #expect(listed.count == 1)
        #expect(listed[0].id == "art-1")

        let detail = try await api.getArtifact(id: "art-1")
        #expect(detail.content == "<h1>v2</h1>")

        let v1 = try await api.getArtifactVersion(id: "art-1", version: 1)
        #expect(v1.version == 1)
        #expect(v1.content == "<h1>v1</h1>")

        let deleted = try await api.deleteArtifact(id: "art-1")
        #expect(deleted.ok == true)
    }

    @Test("ArtifactSandboxHTMLBuilder injects locked-down CSP and strips base/author CSP tags")
    func sandboxHTMLBuilderHardening() throws {
        let hostileHTML = """
        <!doctype html>
        <html>
        <head>
          <base href="https://evil.example.com/">
          <meta http-equiv="Content-Security-Policy" content="default-src *">
          <title>App</title>
        </head>
        <body><button onclick="fetch('/api/v1/me')">Go</button></body>
        </html>
        """
        let built = ArtifactSandboxHTMLBuilder.buildHTMLDocument(rawHTML: hostileHTML)
        #expect(!built.lowercased().contains("<base"))
        #expect(!built.contains("default-src *"))
        #expect(built.contains("connect-src 'none'"))
        #expect(built.contains("default-src 'none'"))
        #expect(built.contains("base-uri 'none'"))

        let svgWithScript = "<svg xmlns=\"http://www.w3.org/2000/svg\"><script>alert(1)</script><circle r=\"10\"/></svg>"
        let builtSVG = ArtifactSandboxHTMLBuilder.buildSVGDocument(rawSVG: svgWithScript, isDarkMode: true)
        #expect(!builtSVG.lowercased().contains("<script"))
        #expect(builtSVG.contains("<circle r=\"10\"/>"))
        #expect(builtSVG.contains(ArtifactSandboxHTMLBuilder.svgCSP))

        // Commented <head> / <html> tags must not trap CSP inside a comment.
        let commentedHeadHTML = "<!-- <head> --><html><body><img src=\"https://example.invalid/pixel\"></body></html>"
        let builtCommentedHead = ArtifactSandboxHTMLBuilder.buildHTMLDocument(rawHTML: commentedHeadHTML)
        let commentEnd = try #require(builtCommentedHead.range(of: "-->")).upperBound
        let cspStart = try #require(builtCommentedHead.range(of: "Content-Security-Policy")).lowerBound
        #expect(cspStart >= commentEnd)
        #expect(builtCommentedHead[commentEnd...].contains("<head><meta charset=\"utf-8\"><meta http-equiv=\"Content-Security-Policy\""))

        let commentedHtmlFragment = "<!-- <html> --><div>Hello</div>"
        let builtCommentedFragment = ArtifactSandboxHTMLBuilder.buildHTMLDocument(rawHTML: commentedHtmlFragment)
        let fragmentCspRange = try #require(builtCommentedFragment.range(of: "Content-Security-Policy"))
        let fragmentCommentRange = try #require(builtCommentedFragment.range(of: "<!-- <html> -->"))
        #expect(fragmentCspRange.upperBound < fragmentCommentRange.lowerBound)
    }

    @Test("OfflineCacheStore sanitizes signed URLs in ChatDetail.artifacts before persistence")
    func offlineCacheSanitizesArtifactSummaries() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let backend = InMemoryOfflineCacheBackend()
        let store = OfflineCacheStore(backend: backend)
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        let signedURL = "https://s3.example.com/bucket/file.png?X-Amz-Signature=supersecret123&X-Amz-Credential=AKIAEXAMPLE"
        let safeURL = "https://korgi.si/docs"
        let detail = ChatDetail(
            id: "chat-art-sanitize",
            title: "Artifacts Chat",
            modelId: nil,
            isIncognito: false,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: [],
            artifacts: [
                ArtifactSummary(
                    id: "art-signed",
                    chatId: "chat-art-sanitize",
                    botId: "bot-1",
                    botName: "Bot \(signedURL)",
                    title: "Preview \(signedURL) and \(safeURL)",
                    kind: .html,
                    language: nil,
                    latestVersion: 1,
                    createdAt: now,
                    updatedAt: now
                ),
            ]
        )

        let saved = try await store.saveChatDetail(detail, for: serverURL)
        #expect(saved == true)

        let rawData = try #require(
            try await store.rawChatDetailPayload(id: "chat-art-sanitize", for: serverURL)
        )
        let rawText = String(decoding: rawData, as: UTF8.self)
        #expect(!rawText.contains("X-Amz-Signature"))
        #expect(!rawText.contains("supersecret123"))
        #expect(!rawText.contains("AKIAEXAMPLE"))
        #expect(rawText.contains(safeURL))
    }
}
