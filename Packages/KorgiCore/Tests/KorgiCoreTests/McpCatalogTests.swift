import Foundation
import Testing
@testable import KorgiCore

@Suite("MCP Catalog DTOs & Helpers")
struct McpCatalogTests {
    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    @Test("Decodes catalog response including URL variables, headers, and unknown source")
    func decodesCatalogResponse() throws {
        let json = """
        {
          "schemaVersion": 1,
          "generatedAt": "2026-12-10T00:00:00Z",
          "enabled": true,
          "stale": false,
          "categories": [
            { "id": "web-search", "label": "Web Search" }
          ],
          "servers": [
            {
              "id": "com.acme/search",
              "name": "Acme Search",
              "description": "Search the web.",
              "publisher": "Acme",
              "verified": true,
              "featured": true,
              "category": "web-search",
              "iconUrl": "https://korgi.si/catalog/icons/acme.png",
              "websiteUrl": "https://acme.com",
              "repositoryUrl": "https://github.com/acme/mcp",
              "stars": 420,
              "transport": "streamable_http",
              "url": "https://mcp.acme.com/{region}/mcp",
              "urlVariables": {
                "region": {
                  "description": "API region",
                  "default": "us",
                  "choices": ["us", "eu"],
                  "required": true
                }
              },
              "authType": "headers",
              "headers": [
                {
                  "name": "Authorization",
                  "description": "API Key",
                  "placeholder": "Bearer acme_...",
                  "required": true,
                  "secret": true
                }
              ],
              "source": "partner_feed"
            }
          ]
        }
        """

        let response = try makeDecoder().decode(
            McpCatalogResponse.self,
            from: Data(json.utf8)
        )

        #expect(response.schemaVersion == 1)
        #expect(response.enabled == true)
        #expect(response.stale == false)
        #expect(response.categories.count == 1)
        #expect(response.servers.count == 1)
        let server = try #require(response.servers.first)
        #expect(server.id == "com.acme/search")
        #expect(server.authType == .headers)
        #expect(server.source == .unknown("partner_feed"))
        #expect(server.stars == 420)
        #expect(server.urlVariables["region"]?.defaultValue == "us")
        #expect(server.urlVariables["region"]?.choices == ["us", "eu"])
        #expect(server.headers.first?.secret == true)
    }

    @Test("Decodes probe response with unknown auth type defensively")
    func decodesProbeResponse() throws {
        let json = """
        {
          "reachable": true,
          "detectedAuthType": "mtls",
          "oauthSupported": false,
          "supportsDcr": null,
          "statusCode": 401,
          "error": null
        }
        """

        let response = try makeDecoder().decode(
            McpProbeResponse.self,
            from: Data(json.utf8)
        )

        #expect(response.reachable == true)
        #expect(response.detectedAuthType == .unknown("mtls"))
        #expect(response.oauthSupported == false)
        #expect(response.statusCode == 401)
    }

    @Test("URL template extracts and resolves variables")
    func resolvesUrlTemplateVariables() {
        let template = "https://mcp.example.com/{org}/{region}/mcp"
        let names = McpCatalogUrlTemplate.extractVariableNames(from: template)
        #expect(names == ["org", "region"])

        let resolved = McpCatalogUrlTemplate.resolve(
            template: template,
            values: ["org": "korgi", "region": "eu"]
        )
        #expect(resolved == "https://mcp.example.com/korgi/eu/mcp")

        let missing = McpCatalogUrlTemplate.missingRequiredVariables(
            template: template,
            specs: ["org": McpCatalogUrlVariable(required: true)],
            values: ["org": ""]
        )
        #expect(missing == ["org", "region"])
    }

    @Test("URL template matches both exact URLs and resolved template instances")
    func matchesResolvedTemplateUrls() {
        #expect(
            McpCatalogUrlTemplate.matches(
                url: "https://mcp.tavily.com/mcp",
                template: "https://mcp.tavily.com/mcp/"
            )
        )
        #expect(
            McpCatalogUrlTemplate.matches(
                url: "https://mcp.acme.com/us/mcp",
                template: "https://mcp.acme.com/{region}/mcp"
            )
        )
        #expect(
            !McpCatalogUrlTemplate.matches(
                url: "https://mcp.other.com/us/mcp",
                template: "https://mcp.acme.com/{region}/mcp"
            )
        )
    }

    @Test("Optional blank catalog headers are omitted while required blank headers fail")
    func optionalCatalogHeaderValidation() {
        let requiredTemplate = McpCatalogHeaderTemplate(
            name: "Authorization",
            required: true,
            secret: true
        )
        let optionalTemplate = McpCatalogHeaderTemplate(
            name: "X-Workspace",
            required: false,
            secret: false
        )

        var reqRow = McpHeaderDraftRow.fromCatalogTemplate(requiredTemplate)
        reqRow.value = "Bearer tok"
        let optRow = McpHeaderDraftRow.fromCatalogTemplate(optionalTemplate)

        let okResult = McpServerValidator.buildCreateHeaders(from: [reqRow, optRow])
        #expect(okResult == .success(["Authorization": "Bearer tok"]))

        let blankReqRow = McpHeaderDraftRow.fromCatalogTemplate(requiredTemplate)
        let failResult = McpServerValidator.buildCreateHeaders(from: [blankReqRow, optRow])
        #expect(failResult == .failure(.emptyHeaderValue("Authorization")))
    }

    @Test("Offline fallback converts built-in presets excluding custom")
    func offlineFallbackServers() {
        let fallback = McpCatalogFallback.servers()
        #expect(fallback.count == 7)
        #expect(fallback.allSatisfy { $0.verified && $0.featured })
    }
}
