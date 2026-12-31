import Foundation

public enum McpServerLimits {
    public static let maxNameLength = 100
    public static let maxHeaderCount = 50
    public static let remoteTransport = "streamable_http"
}

public enum McpServerPresetCategory: String, Equatable, Hashable, Sendable, CaseIterable {
    case webSearch
    case integrations
    case custom
}

public struct McpHeaderTemplate: Equatable, Hashable, Sendable {
    public let name: String
    public let valuePlaceholder: String

    public init(name: String, valuePlaceholder: String) {
        self.name = name
        self.valuePlaceholder = valuePlaceholder
    }
}

/// Built-in client preset for common remote `streamable_http` MCP servers.
public struct McpServerPreset: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let url: String
    public let authType: McpAuthType
    public let category: McpServerPresetCategory
    public let systemImage: String
    public let summaryLocalizationKey: String
    public let headerTemplates: [McpHeaderTemplate]

    public init(
        id: String,
        name: String,
        url: String,
        authType: McpAuthType,
        category: McpServerPresetCategory,
        systemImage: String,
        summaryLocalizationKey: String,
        headerTemplates: [McpHeaderTemplate] = []
    ) {
        self.id = id
        self.name = name
        self.url = url
        self.authType = authType
        self.category = category
        self.systemImage = systemImage
        self.summaryLocalizationKey = summaryLocalizationKey
        self.headerTemplates = headerTemplates
    }

    public static let parallel = McpServerPreset(
        id: "parallel",
        name: "Parallel",
        url: "https://mcp.parallel.ai/mcp?login",
        authType: .oauth,
        category: .webSearch,
        systemImage: "magnifyingglass.circle",
        summaryLocalizationKey: "settings.mcp.preset.parallel.summary"
    )

    public static let tavily = McpServerPreset(
        id: "tavily",
        name: "Tavily",
        url: "https://mcp.tavily.com/mcp/",
        authType: .headers,
        category: .webSearch,
        systemImage: "globe.americas",
        summaryLocalizationKey: "settings.mcp.preset.tavily.summary",
        headerTemplates: [
            McpHeaderTemplate(name: "Authorization", valuePlaceholder: "Bearer tvly-...")
        ]
    )

    public static let exa = McpServerPreset(
        id: "exa",
        name: "Exa",
        url: "https://mcp.exa.ai/mcp",
        authType: .headers,
        category: .webSearch,
        systemImage: "sparkle.magnifyingglass",
        summaryLocalizationKey: "settings.mcp.preset.exa.summary",
        headerTemplates: [
            McpHeaderTemplate(name: "x-api-key", valuePlaceholder: "Exa API key")
        ]
    )

    public static let github = McpServerPreset(
        id: "github",
        name: "GitHub",
        url: "https://api.githubcopilot.com/mcp/",
        authType: .headers,
        category: .integrations,
        systemImage: "chevron.left.forwardslash.chevron.right",
        summaryLocalizationKey: "settings.mcp.preset.github.summary",
        headerTemplates: [
            McpHeaderTemplate(name: "Authorization", valuePlaceholder: "Bearer ghp_...")
        ]
    )

    public static let linear = McpServerPreset(
        id: "linear",
        name: "Linear",
        url: "https://mcp.linear.app/mcp",
        authType: .oauth,
        category: .integrations,
        systemImage: "checklist",
        summaryLocalizationKey: "settings.mcp.preset.linear.summary"
    )

    public static let notion = McpServerPreset(
        id: "notion",
        name: "Notion",
        url: "https://mcp.notion.com/mcp",
        authType: .oauth,
        category: .integrations,
        systemImage: "doc.richtext",
        summaryLocalizationKey: "settings.mcp.preset.notion.summary"
    )

    public static let sentry = McpServerPreset(
        id: "sentry",
        name: "Sentry",
        url: "https://mcp.sentry.dev/mcp",
        authType: .oauth,
        category: .integrations,
        systemImage: "exclamationmark.shield",
        summaryLocalizationKey: "settings.mcp.preset.sentry.summary"
    )

    public static let custom = McpServerPreset(
        id: "custom",
        name: "",
        url: "",
        authType: .none,
        category: .custom,
        systemImage: "server.rack",
        summaryLocalizationKey: "settings.mcp.preset.custom.summary"
    )

    public static let builtIn: [McpServerPreset] = [
        parallel,
        tavily,
        exa,
        github,
        linear,
        notion,
        sentry,
        custom,
    ]

    public static func presets(in category: McpServerPresetCategory) -> [McpServerPreset] {
        builtIn.filter { $0.category == category }
    }
}

/// Editable row representing either an existing masked server header (write-only replacement or removal)
/// or a newly added header key/value pair.
public struct McpHeaderDraftRow: Equatable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var key: String
    /// Plaintext value entered by the user (write-only; never populated from server responses).
    public var value: String
    /// Display-safe masked preview returned by the server for an existing stored header.
    public let existingMaskedPreview: String?
    /// Placeholder hint when pre-filled from a preset template.
    public let valuePlaceholder: String?
    /// Optional human-readable hint describing what this header expects.
    public let fieldDescription: String?
    /// Whether the header value should use masked secure entry.
    public let isSecret: Bool
    /// Whether this header must be populated on creation (`false` allows omitting blank optional catalog headers).
    public let isRequired: Bool
    /// When editing an existing header, marks the key for deletion (`null` in `PATCH` body).
    public var isMarkedForRemoval: Bool

    public var isExisting: Bool {
        existingMaskedPreview != nil
    }

    public init(
        id: UUID = UUID(),
        key: String = "",
        value: String = "",
        existingMaskedPreview: String? = nil,
        valuePlaceholder: String? = nil,
        fieldDescription: String? = nil,
        isSecret: Bool = true,
        isRequired: Bool = true,
        isMarkedForRemoval: Bool = false
    ) {
        self.id = id
        self.key = key
        self.value = value
        self.existingMaskedPreview = existingMaskedPreview
        self.valuePlaceholder = valuePlaceholder
        self.fieldDescription = fieldDescription
        self.isSecret = isSecret
        self.isRequired = isRequired
        self.isMarkedForRemoval = isMarkedForRemoval
    }

    public static func existing(key: String, maskedPreview: String) -> McpHeaderDraftRow {
        McpHeaderDraftRow(
            key: key,
            value: "",
            existingMaskedPreview: maskedPreview,
            isMarkedForRemoval: false
        )
    }

    public static func fromTemplate(_ template: McpHeaderTemplate) -> McpHeaderDraftRow {
        McpHeaderDraftRow(
            key: template.name,
            value: "",
            existingMaskedPreview: nil,
            valuePlaceholder: template.valuePlaceholder,
            isSecret: true,
            isRequired: true
        )
    }

    public static func fromCatalogTemplate(_ template: McpCatalogHeaderTemplate) -> McpHeaderDraftRow {
        McpHeaderDraftRow(
            key: template.name,
            value: "",
            existingMaskedPreview: nil,
            valuePlaceholder: template.placeholder,
            fieldDescription: template.description,
            isSecret: template.secret,
            isRequired: template.required
        )
    }
}

public enum McpServerValidationError: Error, Equatable, Sendable {
    case emptyName
    case nameTooLong(max: Int)
    case invalidURL
    case urlContainsCredentials
    case urlContainsSecretQueryParam(String)
    case tooManyHeaders(max: Int)
    case emptyHeaderName
    case emptyHeaderValue(String)
    case invalidHeaderName(String)
    case invalidHeaderValue(String)
    case duplicateHeaderName(String)
}

/// Client-side validation and write-only header patch construction matching Korgi's server rules.
public enum McpServerValidator {
    private static let secretQueryWords: Set<String> = [
        "key",
        "apikey",
        "token",
        "secret",
        "password",
        "passwd",
        "pwd",
        "auth",
        "authorization",
        "bearer",
        "credential",
        "credentials",
        "sig",
        "signature",
        "pat",
        "jwt",
    ]

    public static func validateName(_ rawName: String) -> Result<String, McpServerValidationError> {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyName)
        }
        guard trimmed.count <= McpServerLimits.maxNameLength else {
            return .failure(.nameTooLong(max: McpServerLimits.maxNameLength))
        }
        return .success(trimmed)
    }

    public static func validateRemoteURL(_ rawURL: String) -> Result<String, McpServerValidationError> {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty
        else {
            return .failure(.invalidURL)
        }

        if components.user != nil || components.password != nil {
            return .failure(.urlContainsCredentials)
        }

        if let queryItems = components.queryItems {
            for item in queryItems {
                if isSecretQueryParamName(item.name) {
                    return .failure(.urlContainsSecretQueryParam(item.name))
                }
            }
        }

        return .success(trimmed)
    }

    /// Returns `true` when two HTTP/HTTPS URLs share the same normalized scheme, host, and effective port.
    public static func isSameOrigin(_ lhs: String, _ rhs: String) -> Bool {
        guard let left = normalizedOrigin(for: lhs),
              let right = normalizedOrigin(for: rhs)
        else {
            return false
        }
        return left == right
    }

    private static func normalizedOrigin(for rawURL: String) -> (scheme: String, host: String, port: Int)? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host?.lowercased(),
              !host.isEmpty
        else {
            return nil
        }
        let defaultPort = scheme == "https" ? 443 : 80
        return (scheme, host, components.port ?? defaultPort)
    }

    public static func buildCreateHeaders(
        from rows: [McpHeaderDraftRow]
    ) -> Result<[String: String], McpServerValidationError> {
        var result: [String: String] = [:]
        var seenLowercasedKeys: Set<String> = []

        for row in rows where !row.isMarkedForRemoval {
            let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = row.value.trimmingCharacters(in: .whitespacesAndNewlines)

            if key.isEmpty && value.isEmpty {
                continue
            }
            if !row.isRequired && value.isEmpty {
                continue
            }
            if key.isEmpty {
                return .failure(.emptyHeaderName)
            }
            if containsControlCharacters(key) {
                return .failure(.invalidHeaderName(key))
            }
            if value.isEmpty {
                return .failure(.emptyHeaderValue(key))
            }
            if containsHeaderValueDisallowedCharacters(row.value) {
                return .failure(.invalidHeaderValue(key))
            }

            let lowered = key.lowercased()
            if !seenLowercasedKeys.insert(lowered).inserted {
                return .failure(.duplicateHeaderName(key))
            }

            result[key] = value
        }

        if result.count > McpServerLimits.maxHeaderCount {
            return .failure(.tooManyHeaders(max: McpServerLimits.maxHeaderCount))
        }

        return .success(result)
    }

    /// Builds a write-only `PATCH` header merge map:
    /// - Existing unmarked rows with blank values are omitted so encrypted secrets stay intact on the server.
    /// - Existing rows marked for removal map to `nil` (encoded as JSON `null`).
    /// - Existing unmarked rows with new values replace the stored secret.
    /// - New rows add new encrypted headers.
    /// - Returns `nil` when no header changes are needed.
    public static func buildUpdateHeadersPatch(
        from rows: [McpHeaderDraftRow]
    ) -> Result<[String: String?]?, McpServerValidationError> {
        var patch: [String: String?] = [:]
        var activeLowercasedKeys: Set<String> = []
        var activeCount = 0

        for row in rows {
            if row.isExisting {
                let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !key.isEmpty else { continue }
                if row.isMarkedForRemoval {
                    patch.updateValue(nil, forKey: key)
                    continue
                }

                let lowered = key.lowercased()
                if !activeLowercasedKeys.insert(lowered).inserted {
                    return .failure(.duplicateHeaderName(key))
                }
                activeCount += 1

                let replacement = row.value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !replacement.isEmpty {
                    if containsHeaderValueDisallowedCharacters(row.value) {
                        return .failure(.invalidHeaderValue(key))
                    }
                    patch[key] = replacement
                }
                continue
            }

            if row.isMarkedForRemoval {
                continue
            }

            let key = row.key.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = row.value.trimmingCharacters(in: .whitespacesAndNewlines)

            if key.isEmpty && value.isEmpty {
                continue
            }
            if !row.isRequired && value.isEmpty {
                continue
            }
            if key.isEmpty {
                return .failure(.emptyHeaderName)
            }
            if containsControlCharacters(key) {
                return .failure(.invalidHeaderName(key))
            }
            if value.isEmpty {
                return .failure(.emptyHeaderValue(key))
            }
            if containsHeaderValueDisallowedCharacters(row.value) {
                return .failure(.invalidHeaderValue(key))
            }

            let lowered = key.lowercased()
            if !activeLowercasedKeys.insert(lowered).inserted {
                return .failure(.duplicateHeaderName(key))
            }
            activeCount += 1
            patch[key] = value
        }

        if activeCount > McpServerLimits.maxHeaderCount {
            return .failure(.tooManyHeaders(max: McpServerLimits.maxHeaderCount))
        }

        return .success(patch.isEmpty ? nil : patch)
    }

    private static func containsControlCharacters(_ string: String) -> Bool {
        string.unicodeScalars.contains { $0.value < 32 || $0.value == 127 }
    }

    private static func containsHeaderValueDisallowedCharacters(_ string: String) -> Bool {
        string.unicodeScalars.contains { $0 == "\r" || $0 == "\n" || $0.value == 0 }
    }

    private static func isSecretQueryParamName(_ name: String) -> Bool {
        let words = splitIdentifierWords(name)
        return words.contains { secretQueryWords.contains($0) }
    }

    private static func splitIdentifierWords(_ input: String) -> [String] {
        var words: [String] = []
        var current = ""
        let scalars = Array(input.unicodeScalars)

        func flush() {
            if !current.isEmpty {
                words.append(current.lowercased())
                current = ""
            }
        }

        for index in scalars.indices {
            let scalar = scalars[index]
            let isLetter = CharacterSet.letters.contains(scalar)
            let isDigit = CharacterSet.decimalDigits.contains(scalar)

            if !isLetter && !isDigit {
                flush()
                continue
            }

            if isDigit {
                if let last = current.unicodeScalars.last, !CharacterSet.decimalDigits.contains(last) {
                    flush()
                }
                current.unicodeScalars.append(scalar)
                continue
            }

            let isUpper = CharacterSet.uppercaseLetters.contains(scalar)
            if isUpper {
                if let last = current.unicodeScalars.last {
                    let lastIsLowerOrDigit = !CharacterSet.uppercaseLetters.contains(last)
                    let nextIsLower = index + 1 < scalars.count
                        && CharacterSet.lowercaseLetters.contains(scalars[index + 1])
                    if lastIsLowerOrDigit || nextIsLower {
                        flush()
                    }
                }
            } else if let last = current.unicodeScalars.last, CharacterSet.decimalDigits.contains(last) {
                flush()
            }

            current.unicodeScalars.append(scalar)
        }
        flush()
        return words
    }
}

extension McpServerResponse {
    /// Returns a copy with updated tool counts after toggling individual tools or running a test.
    public func updatingToolCounts(from tools: [McpToolInfo]) -> McpServerResponse {
        McpServerResponse(
            id: id,
            name: name,
            slug: slug,
            transport: transport,
            url: url,
            enabled: enabled,
            authType: authType,
            authState: authState,
            approvalPolicy: approvalPolicy,
            hasApprovalPolicy: hasApprovalPolicy,
            status: status,
            headers: headers,
            error: error,
            toolCount: tools.count,
            enabledToolCount: tools.filter(\.enabled).count,
            driftedToolCount: tools.filter(\.schemaDrifted).count,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
