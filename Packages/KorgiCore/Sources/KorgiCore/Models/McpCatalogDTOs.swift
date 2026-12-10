import Foundation

public enum McpCatalogSource: Equatable, Hashable, Sendable, Codable {
    case curated
    case registry
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "curated": self = .curated
        case "registry": self = .registry
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .curated: "curated"
        case .registry: "registry"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct McpCatalogCategory: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let label: String

    public init(id: String, label: String) {
        self.id = id
        self.label = label
    }
}

public struct McpCatalogHeaderTemplate: Equatable, Hashable, Sendable, Codable {
    public let name: String
    public let description: String?
    public let placeholder: String?
    public let required: Bool
    public let secret: Bool

    public init(
        name: String,
        description: String? = nil,
        placeholder: String? = nil,
        required: Bool = false,
        secret: Bool = true
    ) {
        self.name = name
        self.description = description
        self.placeholder = placeholder
        self.required = required
        self.secret = secret
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.name = try container.decode(String.self, forKey: .name)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
        self.required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? false
        self.secret = try container.decodeIfPresent(Bool.self, forKey: .secret) ?? true
    }
}

public struct McpCatalogUrlVariable: Equatable, Hashable, Sendable, Codable {
    public let description: String?
    public let defaultValue: String?
    public let choices: [String]
    public let required: Bool

    private enum CodingKeys: String, CodingKey {
        case description
        case defaultValue = "default"
        case choices
        case required
    }

    public init(
        description: String? = nil,
        defaultValue: String? = nil,
        choices: [String] = [],
        required: Bool = true
    ) {
        self.description = description
        self.defaultValue = defaultValue
        self.choices = choices
        self.required = required
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.defaultValue = try container.decodeIfPresent(String.self, forKey: .defaultValue)
        self.choices = try container.decodeIfPresent([String].self, forKey: .choices) ?? []
        self.required = try container.decodeIfPresent(Bool.self, forKey: .required) ?? true
    }
}

public struct McpCatalogServer: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let name: String
    public let description: String
    public let publisher: String
    public let verified: Bool
    public let featured: Bool
    public let category: String
    public let iconUrl: String?
    public let websiteUrl: String?
    public let repositoryUrl: String?
    public let stars: Int?
    public let transport: String
    public let url: String
    public let urlVariables: [String: McpCatalogUrlVariable]
    public let authType: McpAuthType
    public let headers: [McpCatalogHeaderTemplate]
    public let source: McpCatalogSource

    public init(
        id: String,
        name: String,
        description: String = "",
        publisher: String = "Community",
        verified: Bool = false,
        featured: Bool = false,
        category: String = "other",
        iconUrl: String? = nil,
        websiteUrl: String? = nil,
        repositoryUrl: String? = nil,
        stars: Int? = nil,
        transport: String = "streamable_http",
        url: String,
        urlVariables: [String: McpCatalogUrlVariable] = [:],
        authType: McpAuthType = .none,
        headers: [McpCatalogHeaderTemplate] = [],
        source: McpCatalogSource = .registry
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.publisher = publisher
        self.verified = verified
        self.featured = featured
        self.category = category
        self.iconUrl = iconUrl
        self.websiteUrl = websiteUrl
        self.repositoryUrl = repositoryUrl
        self.stars = stars
        self.transport = transport
        self.url = url
        self.urlVariables = urlVariables
        self.authType = authType
        self.headers = headers
        self.source = source
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.description = try container.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.publisher = try container.decodeIfPresent(String.self, forKey: .publisher) ?? "Community"
        self.verified = try container.decodeIfPresent(Bool.self, forKey: .verified) ?? false
        self.featured = try container.decodeIfPresent(Bool.self, forKey: .featured) ?? false
        self.category = try container.decodeIfPresent(String.self, forKey: .category) ?? "other"
        self.iconUrl = try container.decodeIfPresent(String.self, forKey: .iconUrl)
        self.websiteUrl = try container.decodeIfPresent(String.self, forKey: .websiteUrl)
        self.repositoryUrl = try container.decodeIfPresent(String.self, forKey: .repositoryUrl)
        self.stars = try container.decodeIfPresent(Int.self, forKey: .stars)
        self.transport = try container.decodeIfPresent(String.self, forKey: .transport) ?? "streamable_http"
        self.url = try container.decode(String.self, forKey: .url)
        self.urlVariables = try container.decodeIfPresent([String: McpCatalogUrlVariable].self, forKey: .urlVariables) ?? [:]
        self.authType = try container.decodeIfPresent(McpAuthType.self, forKey: .authType) ?? .none
        self.headers = try container.decodeIfPresent([McpCatalogHeaderTemplate].self, forKey: .headers) ?? []
        self.source = try container.decodeIfPresent(McpCatalogSource.self, forKey: .source) ?? .registry
    }
}

public struct McpCatalogResponse: Equatable, Hashable, Sendable, Codable {
    public let schemaVersion: Int
    public let generatedAt: Date?
    public let enabled: Bool
    public let stale: Bool
    public let categories: [McpCatalogCategory]
    public let servers: [McpCatalogServer]

    public init(
        schemaVersion: Int = 1,
        generatedAt: Date? = nil,
        enabled: Bool = true,
        stale: Bool = false,
        categories: [McpCatalogCategory] = [],
        servers: [McpCatalogServer] = []
    ) {
        self.schemaVersion = schemaVersion
        self.generatedAt = generatedAt
        self.enabled = enabled
        self.stale = stale
        self.categories = categories
        self.servers = servers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        self.generatedAt = try container.decodeIfPresent(Date.self, forKey: .generatedAt)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.stale = try container.decodeIfPresent(Bool.self, forKey: .stale) ?? false
        self.categories = try container.decodeIfPresent([McpCatalogCategory].self, forKey: .categories) ?? []
        self.servers = try container.decodeIfPresent([McpCatalogServer].self, forKey: .servers) ?? []
    }
}

public struct ProbeMcpServerRequest: Equatable, Hashable, Sendable, Codable {
    public let url: String

    public init(url: String) {
        self.url = url
    }
}

public struct McpProbeResponse: Equatable, Hashable, Sendable, Codable {
    public let reachable: Bool
    public let detectedAuthType: McpAuthType?
    public let oauthSupported: Bool
    public let supportsDcr: Bool?
    public let statusCode: Int?
    public let error: String?

    public init(
        reachable: Bool,
        detectedAuthType: McpAuthType? = nil,
        oauthSupported: Bool = false,
        supportsDcr: Bool? = nil,
        statusCode: Int? = nil,
        error: String? = nil
    ) {
        self.reachable = reachable
        self.detectedAuthType = detectedAuthType
        self.oauthSupported = oauthSupported
        self.supportsDcr = supportsDcr
        self.statusCode = statusCode
        self.error = error
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.reachable = try container.decode(Bool.self, forKey: .reachable)
        self.detectedAuthType = try container.decodeIfPresent(McpAuthType.self, forKey: .detectedAuthType)
        self.oauthSupported = try container.decodeIfPresent(Bool.self, forKey: .oauthSupported) ?? false
        self.supportsDcr = try container.decodeIfPresent(Bool.self, forKey: .supportsDcr)
        self.statusCode = try container.decodeIfPresent(Int.self, forKey: .statusCode)
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
    }
}

/// Utilities for `{var}` URL template placeholders declared by catalog MCP servers.
public enum McpCatalogUrlTemplate {
    public static func extractVariableNames(from template: String) -> [String] {
        var names: [String] = []
        var seen: Set<String> = []
        let pattern = /\{([A-Za-z0-9_.-]+)\}/
        for match in template.matches(of: pattern) {
            let name = String(match.output.1)
            if seen.insert(name).inserted {
                names.append(name)
            }
        }
        return names
    }

    public static func resolve(
        template: String,
        values: [String: String]
    ) -> String {
        var resolved = template
        for name in extractVariableNames(from: template) {
            if let rawValue = values[name] {
                let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    resolved = resolved.replacingOccurrences(of: "{\(name)}", with: trimmed)
                }
            }
        }
        return resolved
    }

    public static func missingRequiredVariables(
        template: String,
        specs: [String: McpCatalogUrlVariable],
        values: [String: String]
    ) -> [String] {
        let names = extractVariableNames(from: template)
        return names.filter { name in
            let isRequired = specs[name]?.required ?? true
            guard isRequired else { return false }
            let trimmed = (values[name] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty
        }
    }

    /// Returns `true` when `url` matches `template` (either directly or as a resolved instance
    /// of its `{var}` placeholders), ignoring case and trailing slashes.
    public static func matches(url: String, template: String) -> Bool {
        let normURL = normalizeForComparison(url)
        let normTemplate = normalizeForComparison(template)
        if normURL == normTemplate {
            return true
        }
        let placeholders = /\{[A-Za-z0-9_.-]+\}/
        guard normTemplate.firstMatch(of: placeholders) != nil else {
            return false
        }

        var regexPattern = "^"
        var cursor = normTemplate.startIndex
        for match in normTemplate.matches(of: placeholders) {
            let literal = String(normTemplate[cursor..<match.range.lowerBound])
            regexPattern += NSRegularExpression.escapedPattern(for: literal)
            regexPattern += "[^/?#]+"
            cursor = match.range.upperBound
        }
        let tail = String(normTemplate[cursor..<normTemplate.endIndex])
        regexPattern += NSRegularExpression.escapedPattern(for: tail)
        regexPattern += "$"

        guard let regex = try? NSRegularExpression(pattern: regexPattern, options: []) else {
            return false
        }
        let range = NSRange(normURL.startIndex..<normURL.endIndex, in: normURL)
        return regex.firstMatch(in: normURL, options: [], range: range) != nil
    }

    private static func normalizeForComparison(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

/// Offline fallback catalog built from the 7 bundled remote presets when the
/// live catalog endpoint is unreachable or disabled.
public enum McpCatalogFallback {
    public static let categories: [McpCatalogCategory] = [
        McpCatalogCategory(id: "web-search", label: "Web Search"),
        McpCatalogCategory(id: "development", label: "Development"),
        McpCatalogCategory(id: "productivity", label: "Productivity"),
    ]

    public static func servers(
        summaryProvider: (McpServerPreset) -> String = { _ in "" }
    ) -> [McpCatalogServer] {
        McpServerPreset.builtIn
            .filter { $0.category != .custom }
            .map { preset in
                let categoryId: String
                switch preset.id {
                case "parallel", "tavily", "exa":
                    categoryId = "web-search"
                case "github", "sentry":
                    categoryId = "development"
                default:
                    categoryId = "productivity"
                }
                return McpCatalogServer(
                    id: "builtin/\(preset.id)",
                    name: preset.name,
                    description: summaryProvider(preset),
                    publisher: preset.name,
                    verified: true,
                    featured: true,
                    category: categoryId,
                    iconUrl: nil,
                    websiteUrl: nil,
                    repositoryUrl: nil,
                    stars: nil,
                    transport: McpServerLimits.remoteTransport,
                    url: preset.url,
                    urlVariables: [:],
                    authType: preset.authType,
                    headers: preset.headerTemplates.map {
                        McpCatalogHeaderTemplate(
                            name: $0.name,
                            description: nil,
                            placeholder: $0.valuePlaceholder,
                            required: true,
                            secret: true
                        )
                    },
                    source: .curated
                )
            }
    }
}
