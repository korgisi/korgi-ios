import Foundation
import KorgiCore
import Testing

@Suite("Client Output Security Tests (URL Schemes, Mermaid Sandbox & Malformed OpenUI)")
struct OutputSecurityTests {
    @Test("SafeURLPolicy allows only https, http, and mailto URLs")
    func safeURLPolicyAllowsExpectedSchemes() throws {
        let allowed = [
            "https://korgi.si/docs",
            "HTTPS://EXAMPLE.COM/path?q=1#frag",
            "http://localhost:8080/healthz",
            "mailto:support@korgi.si",
            "MAILTO:team@example.com?subject=Hello",
        ]
        for raw in allowed {
            let url = try #require(URL(string: raw))
            #expect(SafeURLPolicy.isAllowed(url), "Expected allowed URL: \(raw)")
            #expect(SafeURLPolicy.validated(url) == url)
            #expect(SafeURLPolicy.validated(string: "  \(raw)  ") == url)
        }
    }

    @Test("SafeURLPolicy blocks javascript, file, data, custom schemes, and malformed URLs")
    func safeURLPolicyBlocksUnsafeSchemes() throws {
        let blocked = [
            "javascript:alert(1)",
            "JAVASCRIPT:void(0)",
            "file:///etc/passwd",
            "FILE:///Users/test/secret.txt",
            "data:text/html,<script>alert(1)</script>",
            "blob:https://example.com/123",
            "tel:+15551234567",
            "sms:+15551234567",
            "korgi://chat/abc",
            "shortcuts://run-shortcut?name=Exfil",
            "about:blank",
            "/relative/path",
            "https://",
            "http:",
            "mailto:",
            "mailto:   ",
        ]
        for raw in blocked {
            if let url = URL(string: raw) {
                #expect(!SafeURLPolicy.isAllowed(url), "Expected blocked URL: \(raw)")
                #expect(SafeURLPolicy.validated(url) == nil)
            }
            #expect(SafeURLPolicy.validated(string: raw) == nil, "Expected nil for blocked URL string: \(raw)")
        }
    }

    @Test("HttpFetchCardData strips disallowed URL schemes while preserving safe HTTP(S) URLs")
    func httpFetchCardDataFiltersUnsafeSchemes() {
        let unsafeCall = ToolCallRecord(
            toolCallId: "tc-unsafe",
            toolName: "generic_http_fetch",
            input: .object(["method": .string("GET"), "url": .string("javascript:alert(1)")]),
            output: .object(["url": .string("file:///etc/passwd"), "status": 200])
        )
        let unsafeCard = HttpFetchCardData.from(toolCall: unsafeCall)
        #expect(unsafeCard.url == nil)
        #expect(unsafeCard.urlString == "file:///etc/passwd")

        let customSchemeCall = ToolCallRecord(
            toolCallId: "tc-custom",
            toolName: "generic_http_fetch",
            input: .object(["url": .string("korgi://settings")]),
            output: nil
        )
        #expect(HttpFetchCardData.from(toolCall: customSchemeCall).url == nil)

        let safeCall = ToolCallRecord(
            toolCallId: "tc-safe",
            toolName: "generic_http_fetch",
            input: .object(["method": .string("GET"), "url": .string("https://api.example.com/v1/items")]),
            output: .object(["status": 200])
        )
        let safeCard = HttpFetchCardData.from(toolCall: safeCall)
        #expect(safeCard.url?.absoluteString == "https://api.example.com/v1/items")
        #expect(safeCard.host == "api.example.com")
    }

    @Test("SourceCitationExtractor ignores disallowed schemes and extracts only safe HTTP(S) citations")
    func sourceCitationExtractorBlocksUnsafeSchemes() {
        let call = ToolCallRecord(
            toolCallId: "tc-search",
            toolName: "mcp__search__query",
            input: .object([:]),
            output: .object([
                "results": .array([
                    .object(["url": .string("javascript:alert(1)"), "title": .string("XSS")]),
                    .object(["url": .string("file:///etc/passwd"), "title": .string("Local File")]),
                    .object(["url": .string("korgi://chat/123"), "title": .string("Deep Link")]),
                    .object(["url": .string("mailto:a@example.com"), "title": .string("Mail")]),
                    .object(["url": .string("https://docs.example.com/guide"), "title": .string("Guide")]),
                ]),
            ])
        )
        let citations = SourceCitationExtractor.extract(from: [call])
        #expect(citations.map(\.url.absoluteString) == ["https://docs.example.com/guide"])
    }

    @Test("MermaidSandboxHTMLBuilder enforces strict mode, zero-network CSP, script-breakout escaping, and main-frame about-only navigation")
    func mermaidSandboxSecurityInvariants() throws {
        let hostileDiagram = """
        graph TD
          A["</script><img src=https://evil.example/leak onerror=alert(1)>"] --> B["<!-- comment -->"]
          click A "javascript:alert(1)" "Click"
        """
        let html = MermaidSandboxHTMLBuilder.buildHTML(source: hostileDiagram, isDarkMode: true, zoomable: false)

        // Strict Mermaid mode and locked-down zero-network CSP
        #expect(html.contains("securityLevel: \"strict\""))
        #expect(html.contains("startOnLoad: false"))
        #expect(html.contains(MermaidSandboxHTMLBuilder.csp))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("default-src 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("connect-src 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("frame-src 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("base-uri 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("form-action 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("object-src 'none'"))
        #expect(MermaidSandboxHTMLBuilder.csp.contains("img-src data:"))

        // Diagram payload cannot break out of its <script> element
        let scriptOpenRange = try #require(html.range(of: "<script>"))
        let scriptCloseRange = try #require(html.range(of: "</script>", options: .backwards))
        let scriptBody = String(html[scriptOpenRange.upperBound..<scriptCloseRange.lowerBound])
        #expect(!scriptBody.contains("</script>"))
        #expect(!scriptBody.contains("<!--"))

        // Navigation policy allows only initial main-frame about: load
        #expect(
            MermaidSandboxHTMLBuilder.isAllowedNavigation(
                isOtherNavigation: true,
                isMainFrame: true,
                url: URL(string: "about:blank")
            )
        )
        #expect(
            !MermaidSandboxHTMLBuilder.isAllowedNavigation(
                isOtherNavigation: true,
                isMainFrame: false,
                url: URL(string: "about:blank")
            )
        )
        #expect(
            !MermaidSandboxHTMLBuilder.isAllowedNavigation(
                isOtherNavigation: false,
                isMainFrame: true,
                url: URL(string: "about:blank")
            )
        )
        for blocked in ["https://example.com", "http://127.0.0.1:8080", "file:///etc/passwd", "javascript:alert(1)", "korgi://chat/1"] {
            #expect(
                !MermaidSandboxHTMLBuilder.isAllowedNavigation(
                    isOtherNavigation: true,
                    isMainFrame: true,
                    url: URL(string: blocked)
                ),
                "Expected Mermaid webview navigation blocked for \(blocked)"
            )
        }
    }

    @Test("Malformed passive openui-lang blocks fail closed in strict parser")
    func malformedPassiveOpenUIFailsClosed() {
        let malformedBlocks = [
            "",
            "   \n  ",
            "root = Script(\"alert(1)\")",
            "root = WebView(\"https://evil.example\")",
            "root = Stack([unclosed",
            "root = Text(\"unterminated string",
            "root = Stack([missingChild])",
            "a = Stack([b])\nb = Stack([a])\nroot = Stack([a])",
            "<script>alert(1)</script>",
            "root = Text(\"" + String(repeating: "a", count: OpenUIParser.maxSourceUTF8Bytes + 32) + "\")",
        ]

        for source in malformedBlocks {
            #expect(throws: OpenUIParseError.self) {
                _ = try OpenUIParser.parse(source)
            }
        }
    }
}
