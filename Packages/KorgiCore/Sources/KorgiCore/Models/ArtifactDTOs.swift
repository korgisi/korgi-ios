import Foundation

// MARK: - Artifact Kind

/// Supported artifact content kinds returned by `/api/v1/artifacts` and `data-artifact` parts.
public enum ArtifactKind: Equatable, Hashable, Sendable, Codable {
    case html
    case svg
    case markdown
    case mermaid
    case code
    case unknown(String)

    public static let knownCases: [ArtifactKind] = [.html, .svg, .markdown, .mermaid, .code]

    public init(rawValue: String) {
        switch rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "html": self = .html
        case "svg": self = .svg
        case "markdown": self = .markdown
        case "mermaid": self = .mermaid
        case "code": self = .code
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .html: "html"
        case .svg: "svg"
        case .markdown: "markdown"
        case .mermaid: "mermaid"
        case .code: "code"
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

    public var symbolName: String {
        switch self {
        case .html: "globe"
        case .svg: "scribble.variable"
        case .markdown: "doc.richtext"
        case .mermaid: "point.3.connected.trianglepath.dotted"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .unknown: "doc.text"
        }
    }

    /// Short display badge label for the artifact kind.
    public func badgeLabel(language: String? = nil) -> String {
        switch self {
        case .html:
            return "HTML"
        case .svg:
            return "SVG"
        case .markdown:
            return "Markdown"
        case .mermaid:
            return "Mermaid"
        case .code:
            if let trimmed = language?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
            return "Code"
        case .unknown(let raw):
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "File" : trimmed
        }
    }

    /// Syntax highlighter language hint for the Code tab.
    public func syntaxHighlightLanguage(explicitLanguage: String?) -> String? {
        if let trimmed = explicitLanguage?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        switch self {
        case .html: return "html"
        case .svg: return "svg"
        case .markdown: return "markdown"
        case .mermaid: return "mermaid"
        case .code, .unknown: return nil
        }
    }

    /// Preferred file extension for exporting or sharing this artifact.
    public func fileExtension(language: String?) -> String {
        switch self {
        case .html:
            return "html"
        case .svg:
            return "svg"
        case .markdown:
            return "md"
        case .mermaid:
            return "mmd"
        case .code, .unknown:
            return Self.codeExtension(for: language)
        }
    }

    /// Safe export filename derived from the artifact title, version, and kind/language.
    public func suggestedFilename(title: String, language: String?, version: Int? = nil) -> String {
        let ext = fileExtension(language: language)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let cleaned = title
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "-" }
        let collapsed = String(cleaned)
            .replacingOccurrences(of: #"\s+"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"-+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-_."))
        let baseStem = collapsed.isEmpty ? "artifact" : String(collapsed.prefix(64))
        let stemWithoutDupExt: String = if baseStem.lowercased().hasSuffix(".\(ext.lowercased())") {
            String(baseStem.dropLast(ext.count + 1))
        } else {
            baseStem
        }
        if let version, version > 0 {
            return "\(stemWithoutDupExt)-v\(version).\(ext)"
        }
        return "\(stemWithoutDupExt).\(ext)"
    }

    private static func codeExtension(for language: String?) -> String {
        guard let normalized = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty
        else {
            return "txt"
        }
        switch normalized {
        case "swift": return "swift"
        case "python", "py", "python3": return "py"
        case "typescript", "ts": return "ts"
        case "tsx": return "tsx"
        case "javascript", "js", "mjs", "cjs": return "js"
        case "jsx": return "jsx"
        case "html", "htm": return "html"
        case "css": return "css"
        case "scss": return "scss"
        case "less": return "less"
        case "json", "jsonc": return "json"
        case "yaml", "yml": return "yaml"
        case "toml": return "toml"
        case "xml": return "xml"
        case "svg": return "svg"
        case "sql", "postgres", "postgresql", "sqlite", "mysql": return "sql"
        case "bash", "sh", "zsh", "shell": return "sh"
        case "rust", "rs": return "rs"
        case "go", "golang": return "go"
        case "c": return "c"
        case "cpp", "c++", "cc", "cxx": return "cpp"
        case "java": return "java"
        case "kotlin", "kt": return "kt"
        case "ruby", "rb": return "rb"
        case "php": return "php"
        case "markdown", "md": return "md"
        case "dockerfile": return "Dockerfile"
        default: return "txt"
        }
    }
}

// MARK: - API DTOs

public struct ArtifactVersionSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: Int { version }
    public let version: Int
    public let summary: String?
    public let botId: String?
    public let botName: String?
    public let createdAt: Date

    public init(
        version: Int,
        summary: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        createdAt: Date
    ) {
        self.version = version
        self.summary = summary
        self.botId = botId
        self.botName = botName
        self.createdAt = createdAt
    }
}

public struct ArtifactVersionDetail: Equatable, Hashable, Sendable, Codable, Identifiable {
    public var id: String { "\(artifactId):v\(version)" }
    public let artifactId: String
    public let version: Int
    public let summary: String?
    public let botId: String?
    public let botName: String?
    public let content: String
    public let createdAt: Date

    public init(
        artifactId: String,
        version: Int,
        summary: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        content: String,
        createdAt: Date
    ) {
        self.artifactId = artifactId
        self.version = version
        self.summary = summary
        self.botId = botId
        self.botName = botName
        self.content = content
        self.createdAt = createdAt
    }
}

public struct ArtifactSummary: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String
    public let botId: String?
    public let botName: String?
    public let title: String
    public let kind: ArtifactKind
    public let language: String?
    public let latestVersion: Int
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        chatId: String,
        botId: String? = nil,
        botName: String? = nil,
        title: String,
        kind: ArtifactKind,
        language: String? = nil,
        latestVersion: Int,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.botId = botId
        self.botName = botName
        self.title = title
        self.kind = kind
        self.language = language
        self.latestVersion = latestVersion
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ArtifactDetail: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let chatId: String
    public let botId: String?
    public let botName: String?
    public let title: String
    public let kind: ArtifactKind
    public let language: String?
    public let latestVersion: Int
    public let content: String
    public let versions: [ArtifactVersionSummary]
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        chatId: String,
        botId: String? = nil,
        botName: String? = nil,
        title: String,
        kind: ArtifactKind,
        language: String? = nil,
        latestVersion: Int,
        content: String,
        versions: [ArtifactVersionSummary] = [],
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.chatId = chatId
        self.botId = botId
        self.botName = botName
        self.title = title
        self.kind = kind
        self.language = language
        self.latestVersion = latestVersion
        self.content = content
        self.versions = versions
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.chatId = try container.decode(String.self, forKey: .chatId)
        self.botId = try container.decodeIfPresent(String.self, forKey: .botId)
        self.botName = try container.decodeIfPresent(String.self, forKey: .botName)
        self.title = try container.decode(String.self, forKey: .title)
        self.kind = try container.decode(ArtifactKind.self, forKey: .kind)
        self.language = try container.decodeIfPresent(String.self, forKey: .language)
        self.latestVersion = try container.decode(Int.self, forKey: .latestVersion)
        self.content = try container.decode(String.self, forKey: .content)
        self.versions = try container.decodeIfPresent([ArtifactVersionSummary].self, forKey: .versions) ?? []
        self.createdAt = try container.decode(Date.self, forKey: .createdAt)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }
}

// MARK: - Inline Chat Card Model

/// Inline `data-artifact` card rendered in both live SSE streams and reloaded/bookmarked messages.
public struct InlineArtifactCardData: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { partId }
    public let partId: String
    public let artifactId: String
    public let title: String
    public let kind: ArtifactKind
    public let language: String?
    public let version: Int
    public let summary: String?
    public let botId: String?
    public let botName: String?
    public let botAvatar: String?

    public init(
        partId: String? = nil,
        artifactId: String,
        title: String,
        kind: ArtifactKind,
        language: String? = nil,
        version: Int,
        summary: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        botAvatar: String? = nil
    ) {
        self.partId = partId ?? "artifact:\(artifactId)"
        self.artifactId = artifactId
        self.title = title
        self.kind = kind
        self.language = language
        self.version = version
        self.summary = summary
        self.botId = botId
        self.botName = botName
        self.botAvatar = botAvatar
    }

    public static func from(
        dataPartId: String?,
        data: JSONValue,
        knownBots: [BotSummary] = []
    ) -> InlineArtifactCardData? {
        let rawArtifactId = (data["artifactId"]?.stringValue ?? data["artifact_id"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let derivedId: String? = {
            if let rawArtifactId, !rawArtifactId.isEmpty {
                return rawArtifactId
            }
            if let partId = dataPartId ?? data["id"]?.stringValue, partId.hasPrefix("artifact:") {
                let stripped = String(partId.dropFirst("artifact:".count))
                return stripped.isEmpty ? nil : stripped
            }
            return nil
        }()
        guard let artifactId = derivedId else { return nil }

        let partId = (dataPartId ?? data["id"]?.stringValue)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedPartId = (partId?.isEmpty == false) ? partId! : "artifact:\(artifactId)"
        let title = data["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawKind = data["kind"]?.stringValue ?? "code"
        let language = data["language"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let version = max(1, data["version"]?.intValue ?? 1)
        let summary = data["summary"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let botId = (data["botId"]?.stringValue ?? data["bot_id"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBotName = (data["botName"]?.stringValue ?? data["bot_name"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let matchedBot: BotSummary? = if let botId, !botId.isEmpty {
            knownBots.first { $0.id == botId }
        } else if let rawBotName, !rawBotName.isEmpty {
            knownBots.first { $0.name.caseInsensitiveCompare(rawBotName) == .orderedSame }
        } else {
            nil
        }

        let resolvedBotName = (rawBotName?.isEmpty == false ? rawBotName : nil) ?? matchedBot?.name
        return InlineArtifactCardData(
            partId: resolvedPartId,
            artifactId: artifactId,
            title: (title?.isEmpty == false ? title! : "Artifact"),
            kind: ArtifactKind(rawValue: rawKind),
            language: (language?.isEmpty == false ? language : nil),
            version: version,
            summary: (summary?.isEmpty == false ? summary : nil),
            botId: (botId?.isEmpty == false ? botId : nil) ?? matchedBot?.id,
            botName: resolvedBotName,
            botAvatar: matchedBot?.avatar
        )
    }
}

// MARK: - Sandboxed WebView HTML Builder

/// Builds strictly sandboxed HTML documents for `html` and `svg` artifact previews.
/// Enforces a locked-down Content-Security-Policy with zero network access (`connect-src 'none'`,
/// `default-src 'none'`), strips any `<base>` or conflicting CSP meta tags, and ensures safe
/// responsive rendering on iPhone and iPad with `loadHTMLString(_:baseURL: nil)`.
public enum ArtifactSandboxHTMLBuilder {
    /// Strict CSP for interactive single-file HTML/JS mini-apps: allows inline scripts/styles
    /// and `data:`/`blob:` media/images/fonts, while blocking all network requests, form posts,
    /// frames, plugins, and base-URI overrides.
    public static let htmlCSP =
        "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
        + "img-src data: blob:; font-src data:; media-src data: blob:; "
        + "connect-src 'none'; form-action 'none'; frame-src 'none'; base-uri 'none'; object-src 'none';"

    /// Strict CSP for SVG previews: zero JavaScript execution and zero network access.
    public static let svgCSP =
        "default-src 'none'; style-src 'unsafe-inline'; img-src data:; "
        + "connect-src 'none'; form-action 'none'; frame-src 'none'; base-uri 'none'; object-src 'none';"

    public static func buildHTMLDocument(rawHTML: String) -> String {
        let sanitized = stripConflictingDirectives(from: rawHTML)
        let cspMeta = "<meta http-equiv=\"Content-Security-Policy\" content=\"\(htmlCSP)\">"
        let viewportMeta = "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">"
        let excludedRanges = nonDocumentMarkupRanges(in: sanitized)

        if let headOpenRange = firstDocumentRange(
            matching: #"<head\b[^>]*>"#,
            in: sanitized,
            excluding: excludedRanges
        ) {
            var output = sanitized
            let hasViewport = firstDocumentRange(
                matching: #"<meta\b[^>]*name\s*=\s*["']viewport["']"#,
                in: sanitized,
                excluding: excludedRanges
            ) != nil
            let injection = hasViewport ? "\n\(cspMeta)\n" : "\n\(cspMeta)\n\(viewportMeta)\n"
            output.insert(contentsOf: injection, at: headOpenRange.upperBound)
            return output
        }

        if let htmlOpenRange = firstDocumentRange(
            matching: #"<html\b[^>]*>"#,
            in: sanitized,
            excluding: excludedRanges
        ) {
            var output = sanitized
            output.insert(
                contentsOf: "\n<head><meta charset=\"utf-8\">\(cspMeta)\(viewportMeta)</head>\n",
                at: htmlOpenRange.upperBound
            )
            return output
        }

        return """
        <!doctype html>
        <html>
        <head>
          <meta charset="utf-8">
          \(cspMeta)
          \(viewportMeta)
        </head>
        <body>
        \(sanitized)
        </body>
        </html>
        """
    }

    public static func buildSVGDocument(rawSVG: String, isDarkMode: Bool) -> String {
        let stripped = rawSVG
            .replacingOccurrences(
                of: #"<script\b[^>]*>[\s\S]*?</script>"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
            .replacingOccurrences(
                of: #"<script\b[^>]*/\s*>"#,
                with: "",
                options: [.regularExpression, .caseInsensitive]
            )
        let bg = isDarkMode ? "#1E1B1D" : "#FAF8F6"
        return """
        <!doctype html>
        <html>
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1.0, minimum-scale=0.5, maximum-scale=5.0, user-scalable=yes">
          <meta http-equiv="Content-Security-Policy" content="\(svgCSP)">
          <style>
            html, body {
              margin: 0;
              padding: 0;
              width: 100%;
              min-height: 100%;
              background: \(bg);
            }
            #wrap {
              min-height: 100vh;
              padding: 20px;
              box-sizing: border-box;
              display: flex;
              align-items: center;
              justify-content: center;
            }
            #wrap svg {
              max-width: 100%;
              height: auto;
              display: block;
            }
          </style>
        </head>
        <body>
          <div id="wrap">
            \(stripped)
          </div>
        </body>
        </html>
        """
    }

    private static func stripConflictingDirectives(from html: String) -> String {
        var result = html
        // Remove any <base ...> tags so relative URLs cannot be hijacked.
        result = result.replacingOccurrences(
            of: #"<base\b[^>]*>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        // Remove any author-provided Content-Security-Policy meta tags so ours is authoritative.
        result = result.replacingOccurrences(
            of: #"<meta\b[^>]*http-equiv\s*=\s*["']?Content-Security-Policy["']?[^>]*>"#,
            with: "",
            options: [.regularExpression, .caseInsensitive]
        )
        return result
    }

    /// Returns ranges of HTML comments, `<script>`, and `<style>` blocks so tag matching never
    /// inserts CSP metadata inside comments or raw-text elements.
    private static func nonDocumentMarkupRanges(in html: String) -> [Range<String.Index>] {
        let patterns = [
            #"<!--[\s\S]*?-->"#,
            #"<script\b[^>]*>[\s\S]*?</script>"#,
            #"<style\b[^>]*>[\s\S]*?</style>"#,
        ]
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        var ranges: [Range<String.Index>] = []
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            for match in regex.matches(in: html, options: [], range: nsRange) {
                if let range = Range(match.range, in: html) {
                    ranges.append(range)
                }
            }
        }
        return ranges
    }

    private static func firstDocumentRange(
        matching pattern: String,
        in html: String,
        excluding excludedRanges: [Range<String.Index>]
    ) -> Range<String.Index>? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsRange = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, options: [], range: nsRange) {
            guard let range = Range(match.range, in: html) else { continue }
            let overlapsExcluded = excludedRanges.contains { excluded in
                range.lowerBound < excluded.upperBound && excluded.lowerBound < range.upperBound
            }
            if !overlapsExcluded {
                return range
            }
        }
        return nil
    }
}
