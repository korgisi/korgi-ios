import Foundation
import KorgiCore
import Testing
import os

@Suite("MCP Servers API, Validation, Presets & OAuth Routing Tests")
struct McpServersTests {
    private func makeClient(
        serverURL: ServerURL,
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) throws -> KorgiAPIClient {
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-mcp-test", for: serverURL)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let http = KorgiHTTPClient(
            session: MockURLProtocol.makeSession(handler: handler),
            sessionStore: sessionStore,
            credentialStore: credentials,
            environment: ClientEnvironment(
                appVersion: "0.1.0",
                acceptLanguageProvider: { "en" },
                timezoneProvider: { "UTC" }
            )
        )
        return KorgiAPIClient(http: http)
    }

    @Test("Built-in presets include Parallel, Tavily, Exa web search plus GitHub, Linear, Notion, Sentry, and Custom")
    func builtInPresetsCatalog() {
        let ids = Set(McpServerPreset.builtIn.map(\.id))
        #expect(ids.contains("parallel"))
        #expect(ids.contains("tavily"))
        #expect(ids.contains("exa"))
        #expect(ids.contains("github"))
        #expect(ids.contains("linear"))
        #expect(ids.contains("custom"))

        #expect(McpServerPreset.parallel.url == "https://mcp.parallel.ai/mcp?login")
        #expect(McpServerPreset.parallel.authType == .oauth)
        #expect(McpServerPreset.parallel.headerTemplates.isEmpty)
        #expect(McpServerPreset.tavily.url == "https://mcp.tavily.com/mcp/")
        #expect(McpServerPreset.tavily.authType == .headers)
        #expect(McpServerPreset.exa.url == "https://mcp.exa.ai/mcp")
        #expect(McpServerPreset.exa.authType == .headers)
        #expect(McpServerPreset.linear.authType == .oauth)
        #expect(McpServerPreset.custom.url.isEmpty)
        #expect(McpServerPreset.custom.authType == .none)

        // Every non-custom preset URL must pass client validation
        for preset in McpServerPreset.builtIn where preset.category != .custom {
            let result = McpServerValidator.validateRemoteURL(preset.url)
            #expect(result == .success(preset.url), "Preset \(preset.id) URL should validate")
        }
    }

    @Test("McpServerValidator validates remote URLs and blocks embedded credentials and secret query parameters")
    func remoteURLValidation() {
        #expect(
            McpServerValidator.validateRemoteURL("  https://mcp.tavily.com/mcp/  ")
                == .success("https://mcp.tavily.com/mcp/")
        )
        #expect(
            McpServerValidator.validateRemoteURL("http://localhost:8080/mcp")
                == .success("http://localhost:8080/mcp")
        )
        #expect(McpServerValidator.validateRemoteURL("ftp://mcp.example.com") == .failure(.invalidURL))
        #expect(McpServerValidator.validateRemoteURL("not a url") == .failure(.invalidURL))
        #expect(
            McpServerValidator.validateRemoteURL("https://user:pass@mcp.example.com/mcp")
                == .failure(.urlContainsCredentials)
        )
        #expect(
            McpServerValidator.validateRemoteURL("https://mcp.example.com/mcp?apiKey=secret")
                == .failure(.urlContainsSecretQueryParam("apiKey"))
        )
        #expect(
            McpServerValidator.validateRemoteURL("https://mcp.example.com/mcp?access_token=abc")
                == .failure(.urlContainsSecretQueryParam("access_token"))
        )
        #expect(
            McpServerValidator.validateRemoteURL("https://mcp.example.com/mcp?version=2")
                == .success("https://mcp.example.com/mcp?version=2")
        )

        #expect(McpServerValidator.isSameOrigin("https://mcp.example.com/v1", "HTTPS://MCP.EXAMPLE.COM:443/v2") == true)
        #expect(McpServerValidator.isSameOrigin("http://localhost:80/mcp", "http://localhost/other") == true)
        #expect(McpServerValidator.isSameOrigin("https://mcp.example.com/mcp", "https://evil.example.com/mcp") == false)
        #expect(McpServerValidator.isSameOrigin("https://mcp.example.com:8443/mcp", "https://mcp.example.com/mcp") == false)
    }

    @Test("Write-only header patch builder never re-sends masked previews and encodes removals as null")
    func writeOnlyHeaderPatchBuilderAndEncoding() throws {
        let rows: [McpHeaderDraftRow] = [
            .existing(key: "Authorization", maskedPreview: "Bearer tvly-…a91f"),
            McpHeaderDraftRow(
                key: "X-Rotate",
                value: "  new-secret-value  ",
                existingMaskedPreview: "old-…1234",
                isMarkedForRemoval: false
            ),
            McpHeaderDraftRow(
                key: "X-Remove",
                value: "",
                existingMaskedPreview: "rem-…5678",
                isMarkedForRemoval: true
            ),
            McpHeaderDraftRow(key: "X-Added", value: "added-value"),
            McpHeaderDraftRow(key: "   ", value: "   "),
        ]

        let patchResult = McpServerValidator.buildUpdateHeadersPatch(from: rows)
        guard case .success(let maybePatch) = patchResult else {
            Issue.record("Expected valid header patch, got \(patchResult)")
            return
        }
        let patch = try #require(maybePatch)
        #expect(patch.keys.contains("Authorization") == false)
        #expect(patch["X-Rotate"] == "new-secret-value")
        #expect(patch.keys.contains("X-Remove") == true)
        #expect(patch["X-Remove"] == Optional<String>.none)
        #expect(patch["X-Added"] == "added-value")

        // Verify JSON wire format encodes nil entries as JSON null for backend deletion
        let updateReq = UpdateMcpServerRequest(headers: patch)
        let data = try KorgiCoding.makeEncoder().encode(updateReq)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let headersJSON = try #require(json["headers"] as? [String: Any])
        #expect(headersJSON["Authorization"] == nil)
        #expect(headersJSON["X-Rotate"] as? String == "new-secret-value")
        #expect(headersJSON["X-Remove"] is NSNull)
        #expect(headersJSON["X-Added"] as? String == "added-value")

        // Unchanged existing headers produce nil patch so PATCH omits `headers`
        let unchangedRows: [McpHeaderDraftRow] = [
            .existing(key: "Authorization", maskedPreview: "Bearer tvly-…a91f")
        ]
        #expect(McpServerValidator.buildUpdateHeadersPatch(from: unchangedRows) == .success(nil))
    }

    @Test("MCP server CRUD, tool listing/toggling, connection test, and OAuth endpoints hit expected routes")
    func mcpEndpointsLifecycle() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let calls = OSAllocatedUnfairLock<[(String, String, String)]>(initialState: [])

        let client = try makeClient(serverURL: serverURL) { request in
            let method = request.httpMethod ?? ""
            let path = request.url?.path ?? ""
            let bodyText = Self.readBody(from: request).flatMap { String(data: $0, encoding: .utf8) } ?? ""
            calls.withLock { $0.append((method, path, bodyText)) }

            func jsonResponse(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                (
                    HTTPURLResponse(
                        url: request.url!,
                        statusCode: status,
                        httpVersion: "HTTP/1.1",
                        headerFields: ["Content-Type": "application/json"]
                    )!,
                    Data(body.utf8)
                )
            }

            switch (method, path) {
            case ("POST", "/api/v1/mcp-servers"):
                return jsonResponse(201, """
                {
                  "id": "srv-1",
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
                  "enabledToolCount": 2,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:00:00Z"
                }
                """)
            case ("PATCH", "/api/v1/mcp-servers/srv-1"):
                return jsonResponse(200, """
                {
                  "id": "srv-1",
                  "name": "Tavily Search",
                  "slug": "tavily",
                  "transport": "streamable_http",
                  "url": "https://mcp.tavily.com/mcp/",
                  "headers": { "Authorization": "Bearer tvly-…a91f" },
                  "enabled": false,
                  "authType": "headers",
                  "authState": "none",
                  "status": "disabled",
                  "error": null,
                  "toolCount": 2,
                  "enabledToolCount": 2,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:01:00Z"
                }
                """)
            case ("GET", "/api/v1/mcp-servers/srv-1/tools"):
                return jsonResponse(200, """
                [
                  { "name": "search", "namespacedName": "mcp__tavily__search", "description": "Web search", "enabled": true },
                  { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract page", "enabled": true }
                ]
                """)
            case ("PUT", "/api/v1/mcp-servers/srv-1/tools/extract"):
                return jsonResponse(200, """
                { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract page", "enabled": false }
                """)
            case ("POST", "/api/v1/mcp-servers/srv-1/test"):
                return jsonResponse(200, """
                {
                  "status": "connected",
                  "error": null,
                  "toolCount": 2,
                  "tools": [
                    { "name": "search", "namespacedName": "mcp__tavily__search", "description": "Web search", "enabled": true },
                    { "name": "extract", "namespacedName": "mcp__tavily__extract", "description": "Extract page", "enabled": false }
                  ]
                }
                """)
            case ("POST", "/api/v1/mcp-servers/srv-oauth/auth"):
                return jsonResponse(200, """
                {
                  "authorizationUrl": "https://linear.app/oauth/authorize?client_id=abc&state=xyz",
                  "callbackUrl": "https://korgi.example.com/api/v1/mcp-oauth/callback",
                  "expiresAt": "2026-12-04T10:15:00Z"
                }
                """)
            case ("DELETE", "/api/v1/mcp-servers/srv-oauth/auth"):
                return jsonResponse(200, """
                {
                  "id": "srv-oauth",
                  "name": "Linear",
                  "slug": "linear",
                  "transport": "streamable_http",
                  "url": "https://mcp.linear.app/mcp",
                  "headers": {},
                  "enabled": true,
                  "authType": "oauth",
                  "authState": "needs_auth",
                  "status": "needs_auth",
                  "error": null,
                  "toolCount": 0,
                  "enabledToolCount": 0,
                  "createdAt": "2026-12-04T10:00:00Z",
                  "updatedAt": "2026-12-04T10:05:00Z"
                }
                """)
            case ("DELETE", "/api/v1/mcp-servers/srv-1"):
                return jsonResponse(200, #"{"ok":true}"#)
            default:
                return jsonResponse(404, #"{"error":{"code":"not_found","message":"Not found"}}"#)
            }
        }

        let created = try await client.createMcpServer(
            CreateMcpServerRequest(
                name: "Tavily",
                url: "https://mcp.tavily.com/mcp/",
                authType: .headers,
                headers: ["Authorization": "Bearer tvly-secret-a91f"]
            )
        )
        #expect(created.id == "srv-1")
        #expect(created.headers["Authorization"] == "Bearer tvly-…a91f")

        let updated = try await client.updateMcpServer(
            id: "srv-1",
            UpdateMcpServerRequest(name: "Tavily Search", enabled: false)
        )
        #expect(updated.name == "Tavily Search")
        #expect(updated.status == .disabled)

        let tools = try await client.listMcpServerTools(id: "srv-1")
        #expect(tools.count == 2)
        #expect(tools.map(\.id) == ["search", "extract"])

        let toggled = try await client.setMcpServerToolEnabled(serverId: "srv-1", toolName: "extract", enabled: false)
        #expect(toggled.enabled == false)

        let tested = try await client.testMcpServer(id: "srv-1")
        #expect(tested.status == .connected)
        #expect(tested.toolCount == 2)

        let oauthStart = try await client.startMcpServerAuth(id: "srv-oauth")
        #expect(oauthStart.authorizationUrl.contains("linear.app/oauth/authorize"))

        let oauthWithClientId = try await client.startMcpServerAuth(
            id: "srv-oauth",
            StartMcpOAuthRequest(clientId: "cid-1", clientSecret: "csec-1", scope: "read")
        )
        #expect(oauthWithClientId.callbackUrl.hasSuffix("/api/v1/mcp-oauth/callback"))

        let revoked = try await client.revokeMcpServerAuth(id: "srv-oauth")
        #expect(revoked.authState == .needsAuth)
        #expect(revoked.status == .needsAuth)

        let deleted = try await client.deleteMcpServer(id: "srv-1")
        #expect(deleted.ok == true)

        let recorded = calls.withLock { $0 }
        #expect(recorded.count == 9)
        #expect(recorded[5].2.isEmpty) // startMcpServerAuth(id:) sends no body
        #expect(recorded[6].2.contains(#""clientId":"cid-1""#))
        #expect(recorded[6].2.contains(#""clientSecret":"csec-1""#))
    }

    @Test("KorgiURLRouter and McpOAuthCallbackOutcome parse success and error callbacks with errorDescription")
    func oauthCallbackParsing() throws {
        let okURL = try #require(URL(string: "korgi://mcp-auth?status=success&serverId=srv-linear"))
        let okLink = try #require(KorgiURLRouter.parse(okURL))
        #expect(McpOAuthCallbackOutcome(deepLink: okLink) == .success(serverId: "srv-linear"))

        let errURL = try #require(
            URL(string: "korgi://mcp-auth?status=error&serverId=srv-linear&error=access_denied&errorDescription=User%20cancelled")
        )
        let errLink = try #require(KorgiURLRouter.parse(errURL))
        #expect(
            McpOAuthCallbackOutcome(deepLink: errLink)
                == .failure(serverId: "srv-linear", error: "access_denied", errorDescription: "User cancelled")
        )
    }

    @Test("McpApprovalPolicy decodes known and unknown values and McpToolInfo decodes hints")
    func mcpApprovalPolicyAndToolHintsDecoding() throws {
        let decoder = KorgiCoding.makeDecoder()
        let json = """
        {
          "id": "srv-1",
          "name": "Linear",
          "slug": "linear",
          "transport": "streamable_http",
          "url": "https://mcp.linear.app/mcp",
          "headers": {},
          "enabled": true,
          "authType": "oauth",
          "authState": "authenticated",
          "approvalPolicy": "future_policy",
          "status": "connected",
          "createdAt": "2026-12-04T10:00:00Z",
          "updatedAt": "2026-12-04T10:00:00Z"
        }
        """
        let server = try decoder.decode(McpServerResponse.self, from: Data(json.utf8))
        #expect(server.approvalPolicy == .unknown("future_policy"))
        #expect(server.withApprovalPolicy(.allow).approvalPolicy == .allow)

        let toolJSON = """
        {
          "name": "delete_issue",
          "namespacedName": "mcp__linear__delete_issue",
          "enabled": true,
          "readOnly": false,
          "destructive": true
        }
        """
        let tool = try decoder.decode(McpToolInfo.self, from: Data(toolJSON.utf8))
        #expect(!tool.readOnly)
        #expect(tool.destructive)

        let allowServer = server.withApprovalPolicy(.allow)
        let updatedCounts = allowServer.updatingToolCounts(from: [tool])
        #expect(updatedCounts.approvalPolicy == .allow)
        #expect(updatedCounts.hasApprovalPolicy)
        #expect(updatedCounts.toolCount == 1)
        #expect(updatedCounts.enabledToolCount == 1)

        let legacyServerJSON = """
        {
          "id": "srv-legacy",
          "name": "Legacy",
          "slug": "legacy",
          "transport": "streamable_http",
          "url": "https://mcp.example.com/mcp",
          "headers": {},
          "enabled": true,
          "authType": "none",
          "authState": "none",
          "status": "connected",
          "createdAt": "2026-12-04T10:00:00Z",
          "updatedAt": "2026-12-04T10:00:00Z"
        }
        """
        let legacyServer = try decoder.decode(McpServerResponse.self, from: Data(legacyServerJSON.utf8))
        #expect(!legacyServer.hasApprovalPolicy)
        #expect(legacyServer.approvalPolicy == .auto)

        let legacyFeatures = try decoder.decode(
            ServerFeatures.self,
            from: Data(#"{"push":true,"mcp":true}"#.utf8)
        )
        #expect(!legacyFeatures.mcpApproval)
        let modernFeatures = try decoder.decode(
            ServerFeatures.self,
            from: Data(#"{"push":true,"mcp":true,"mcpApproval":true}"#.utf8)
        )
        #expect(modernFeatures.mcpApproval)
    }

    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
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
