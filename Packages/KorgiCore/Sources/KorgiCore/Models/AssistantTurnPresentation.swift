import Foundation

// MARK: - JSON Formatting Helpers

extension JSONValue {
    /// Renders a human-readable, pretty-printed JSON representation suitable for tool
    /// input/output inspection, handling objects, arrays, and scalar values safely.
    public var prettyPrintedString: String {
        switch self {
        case .null:
            return "null"
        case .bool(let value):
            return value ? "true" : "false"
        case .integer(let value):
            return String(value)
        case .number(let value):
            if value.isFinite && value.rounded() == value && abs(value) < Double(Int64.max) {
                return String(Int64(value))
            }
            return String(value)
        case .string(let value):
            return value
        case .array, .object:
            guard let data = try? KorgiCoding.makeEncoder().encode(self),
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let prettyData = try? JSONSerialization.data(
                      withJSONObject: object,
                      options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
                  ),
                  let text = String(data: prettyData, encoding: .utf8)
            else {
                return ""
            }
            return text
        }
    }

    /// True when this value is an empty object, empty array, empty string, or null.
    public var isEffectivelyEmpty: Bool {
        switch self {
        case .null:
            return true
        case .string(let s):
            return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .array(let a):
            return a.isEmpty
        case .object(let o):
            return o.isEmpty
        case .bool, .integer, .number:
            return false
        }
    }
}

// MARK: - Tool Classification & Status

public enum ToolCallStatus: Equatable, Hashable, Sendable {
    case pending
    case complete
    case error

    public static func resolve(output: JSONValue?) -> ToolCallStatus {
        guard let output else { return .pending }
        if isErrorOutput(output) {
            return .error
        }
        return .complete
    }

    public static func isErrorOutput(_ output: JSONValue) -> Bool {
        switch output {
        case .object(let dict):
            if dict["retry"]?.boolValue == true { return true }
            if dict["isError"]?.boolValue == true { return true }
            if dict["is_error"]?.boolValue == true { return true }
            if dict["success"]?.boolValue == false { return true }
            if dict["ok"]?.boolValue == false { return true }
            if let errorStr = dict["error"]?.stringValue,
               !errorStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                return true
            }
            if let status = dict["status"]?.stringValue?.lowercased(),
               status == "failed" || status == "error" || status == "aborted"
            {
                return true
            }
            return false
        default:
            return false
        }
    }

    /// Extracts a human-readable error description from a failed tool/event payload,
    /// covering common server shapes (`error`, `message`, `detail`, `content`, `reason`)
    /// and falling back to pretty-printed JSON so failed tool output is never hidden.
    public static func extractErrorMessage(from output: JSONValue?) -> String? {
        guard let output else { return nil }
        if case .object(let dict) = output {
            for key in ["error", "message", "detail", "content", "reason"] {
                if let text = dict[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !text.isEmpty
                {
                    return text
                }
            }
        }
        guard !output.isEffectivelyEmpty else { return nil }
        let formatted = output.prettyPrintedString.trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }
}

public struct ParsedMcpTool: Equatable, Hashable, Sendable {
    public let serverSlug: String
    public let toolName: String

    public init(serverSlug: String, toolName: String) {
        self.serverSlug = serverSlug
        self.toolName = toolName
    }

    /// Parses `mcp__<slug>__<tool>` into `(serverSlug, toolName)`.
    public static func parse(_ rawToolName: String) -> ParsedMcpTool? {
        guard rawToolName.hasPrefix("mcp__") else { return nil }
        let remainder = rawToolName.dropFirst("mcp__".count)
        guard let separatorRange = remainder.range(of: "__") else { return nil }
        let slug = String(remainder[..<separatorRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        let tool = String(remainder[separatorRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !slug.isEmpty, !tool.isEmpty else { return nil }
        return ParsedMcpTool(serverSlug: slug, toolName: tool)
    }

    public var formattedToolName: String {
        toolName
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum ToolCallKind: Equatable, Hashable, Sendable {
    case calculate
    case currentDatetime
    case httpFetch
    case retrieveAttachment
    case question
    case askParent
    case scheduleFollowUp
    case memory
    case searchChats
    case todoWrite
    case todoRead
    case task
    case listBots
    case askBot
    case handOffToBot
    case goalComplete
    case artifactCreate
    case artifactUpdate
    case artifactRead
    case mcp(ParsedMcpTool)
    case unknown(String)

    public init(rawToolName: String) {
        if let parsed = ParsedMcpTool.parse(rawToolName) {
            self = .mcp(parsed)
            return
        }
        switch rawToolName {
        case "calculate": self = .calculate
        case "get_current_datetime": self = .currentDatetime
        case "generic_http_fetch": self = .httpFetch
        case "retrieve_attachment": self = .retrieveAttachment
        case "question": self = .question
        case "ask_parent": self = .askParent
        case "schedule_follow_up": self = .scheduleFollowUp
        case "memory": self = .memory
        case "search_chats": self = .searchChats
        case "todo_write": self = .todoWrite
        case "todo_read": self = .todoRead
        case "task": self = .task
        case "list_bots": self = .listBots
        case "ask_bot": self = .askBot
        case "hand_off_to_bot": self = .handOffToBot
        case "goal_complete": self = .goalComplete
        case "artifact_create": self = .artifactCreate
        case "artifact_update": self = .artifactUpdate
        case "artifact_read": self = .artifactRead
        default: self = .unknown(rawToolName)
        }
    }

    /// SF Symbol icon for the tool. MCP tools and unknown tools always fall back to a generic wrench icon.
    public var symbolName: String {
        switch self {
        case .calculate: "function"
        case .currentDatetime: "clock"
        case .httpFetch: "globe"
        case .retrieveAttachment: "paperclip"
        case .question, .askParent: "questionmark.bubble"
        case .scheduleFollowUp: "calendar.badge.clock"
        case .memory: "brain.head.profile"
        case .searchChats: "magnifyingglass"
        case .todoWrite, .todoRead: "checklist"
        case .task: "cpu"
        case .listBots: "sparkles"
        case .askBot: "bubble.left.and.bubble.right"
        case .handOffToBot: "arrow.turn.up.right"
        case .goalComplete: "target"
        case .artifactCreate, .artifactUpdate: "square.stack.3d.up"
        case .artifactRead: "doc.text.magnifyingglass"
        case .mcp, .unknown: "wrench.and.screwdriver"
        }
    }
}

// MARK: - Workflow Step Markers (`data-step`)

public enum WorkflowStepStatus: Equatable, Hashable, Sendable {
    case running
    case complete
    case error
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue.lowercased() {
        case "start", "running", "in_progress": self = .running
        case "end", "complete", "completed", "done": self = .complete
        case "error", "failed": self = .error
        default: self = .unknown(rawValue)
        }
    }
}

public struct WorkflowStepItem: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let step: String
    public let status: WorkflowStepStatus

    public init(id: String, step: String, status: WorkflowStepStatus) {
        self.id = id
        self.step = step
        self.status = status
    }
}

// MARK: - Unified Tool Call Record

public struct ToolCallRecord: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { toolCallId }
    public let toolCallId: String
    public let toolName: String
    public let kind: ToolCallKind
    public let input: JSONValue
    public let output: JSONValue?
    public let status: ToolCallStatus

    public init(
        toolCallId: String,
        toolName: String,
        input: JSONValue = .object([:]),
        output: JSONValue? = nil
    ) {
        self.toolCallId = toolCallId
        self.toolName = toolName
        self.kind = ToolCallKind(rawToolName: toolName)
        self.input = input
        self.output = output
        self.status = ToolCallStatus.resolve(output: output)
    }

    public var prettyInputJSON: String? {
        guard !input.isEffectivelyEmpty else { return nil }
        let formatted = input.prettyPrintedString.trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }

    public var prettyOutputJSON: String? {
        guard let output else { return nil }
        let formatted = output.prettyPrintedString.trimmingCharacters(in: .whitespacesAndNewlines)
        return formatted.isEmpty ? nil : formatted
    }
}

// MARK: - Dedicated Card Models

public struct ScheduledFollowUpCardData: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let title: String
    public let scheduledForRaw: String?
    public let scheduledForDate: Date?
    public let timezone: String?
    public let status: ToolCallStatus
    public let errorMessage: String?

    public init(
        id: String,
        title: String,
        scheduledForRaw: String?,
        scheduledForDate: Date?,
        timezone: String?,
        status: ToolCallStatus,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.title = title
        self.scheduledForRaw = scheduledForRaw
        self.scheduledForDate = scheduledForDate
        self.timezone = timezone
        self.status = status
        self.errorMessage = errorMessage
    }

    public static func from(toolCall: ToolCallRecord) -> ScheduledFollowUpCardData {
        let title = toolCall.input["title"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let scheduledRaw = toolCall.output?["scheduled_for"]?.stringValue
            ?? toolCall.output?["scheduledFor"]?.stringValue
            ?? toolCall.input["scheduled_for"]?.stringValue
            ?? toolCall.input["scheduledFor"]?.stringValue
        let tz = toolCall.output?["timezone"]?.stringValue
            ?? toolCall.input["timezone"]?.stringValue
        let parsedDate = scheduledRaw.flatMap { parseScheduleDate($0, timezoneIdentifier: tz) }
        let errorMessage: String? = if toolCall.status == .error {
            ToolCallStatus.extractErrorMessage(from: toolCall.output)
        } else {
            nil
        }

        return ScheduledFollowUpCardData(
            id: toolCall.toolCallId,
            title: (title?.isEmpty == false ? title! : ""),
            scheduledForRaw: scheduledRaw,
            scheduledForDate: parsedDate,
            timezone: tz?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty,
            status: toolCall.status,
            errorMessage: errorMessage
        )
    }

    public static func parseScheduleDate(_ raw: String, timezoneIdentifier: String?) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if hasExplicitTimezoneOffset(trimmed), let iso = KorgiCoding.parseISO8601Date(trimmed) {
            return iso
        }
        // Handle local ISO-8601 timestamps without an explicit offset using the provided timezone (or local).
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timezoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current
        for format in [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
            "yyyy-MM-dd'T'HH:mm:ss.SSS",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd'T'HH:mm",
            "yyyy-MM-dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
        ] {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) {
                return date
            }
        }
        return KorgiCoding.parseISO8601Date(trimmed)
    }

    private static func hasExplicitTimezoneOffset(_ raw: String) -> Bool {
        if raw.hasSuffix("Z") || raw.hasSuffix("z") {
            return true
        }
        guard let timeStart = raw.firstIndex(where: { $0 == "T" || $0 == "t" || $0 == " " }) else {
            return false
        }
        let timePortion = raw[raw.index(after: timeStart)...]
        return timePortion.range(of: #"[+-]\d{2}(?::?\d{2})?$"#, options: .regularExpression) != nil
    }
}

public struct HttpFetchCardData: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let method: String
    public let urlString: String
    public let url: URL?
    public let host: String?
    public let pathSummary: String?
    public let statusCode: Int?
    public let statusText: String?
    public let ok: Bool?
    public let bodyPreview: String?
    public let status: ToolCallStatus

    public init(
        id: String,
        method: String,
        urlString: String,
        url: URL?,
        host: String?,
        pathSummary: String?,
        statusCode: Int?,
        statusText: String?,
        ok: Bool?,
        bodyPreview: String?,
        status: ToolCallStatus
    ) {
        self.id = id
        self.method = method
        self.urlString = urlString
        self.url = url
        self.host = host
        self.pathSummary = pathSummary
        self.statusCode = statusCode
        self.statusText = statusText
        self.ok = ok
        self.bodyPreview = bodyPreview
        self.status = status
    }

    public static func from(toolCall: ToolCallRecord) -> HttpFetchCardData {
        let method = (toolCall.input["method"]?.stringValue ?? "GET").uppercased()
        let urlString = toolCall.output?["url"]?.stringValue
            ?? toolCall.input["url"]?.stringValue
            ?? ""
        let parsedURL = SafeURLPolicy.validated(string: urlString)
        let host = parsedURL?.host
        let rawPath = parsedURL?.path
        let pathSummary: String? = if let rawPath, !rawPath.isEmpty, rawPath != "/" {
            rawPath
        } else {
            nil
        }
        let statusCode = toolCall.output?["status"]?.intValue
        let statusText = toolCall.output?["status_text"]?.stringValue
            ?? toolCall.output?["statusText"]?.stringValue
        let ok = toolCall.output?["ok"]?.boolValue
        let bodyPreview: String? = {
            guard let output = toolCall.output else { return nil }
            if let body = output["body"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !body.isEmpty
            {
                return body
            }
            if let content = output["content"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !content.isEmpty
            {
                return content
            }
            return toolCall.prettyOutputJSON
        }()

        return HttpFetchCardData(
            id: toolCall.toolCallId,
            method: method,
            urlString: urlString,
            url: parsedURL,
            host: host,
            pathSummary: pathSummary,
            statusCode: statusCode,
            statusText: statusText?.nilIfEmpty,
            ok: ok,
            bodyPreview: bodyPreview,
            status: toolCall.status
        )
    }
}

public struct SourceCitation: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { url.absoluteString }
    public let url: URL
    public let title: String
    public let snippet: String?
    public let host: String
    public let toolName: String

    public init(
        url: URL,
        title: String,
        snippet: String? = nil,
        host: String,
        toolName: String
    ) {
        self.url = url
        self.title = title
        self.snippet = snippet
        self.host = host
        self.toolName = toolName
    }
}

public enum SourceCitationExtractor {
    /// Extracts deduplicated, safe HTTP(S) source citations from tool calls (`generic_http_fetch`,
    /// user-configured web search MCPs such as Parallel, Tavily, Exa, and any structured tool output).
    public static func extract(from toolCalls: [ToolCallRecord]) -> [SourceCitation] {
        var result: [SourceCitation] = []
        var indexByURL: [String: Int] = [:]

        func record(urlString: String?, title: String?, snippet: String?, toolName: String) {
            guard let raw = urlString?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty,
                  let url = URL(string: raw),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https",
                  let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !host.isEmpty
            else {
                return
            }

            let normalizedKey = url.absoluteString
            let cleanHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
            let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
            let cleanSnippet = snippet?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty

            let fallbackTitle: String = {
                let path = url.path
                if !path.isEmpty && path != "/" {
                    return "\(cleanHost)\(path)"
                }
                return cleanHost
            }()

            let citation = SourceCitation(
                url: url,
                title: cleanTitle ?? fallbackTitle,
                snippet: cleanSnippet,
                host: cleanHost,
                toolName: toolName
            )

            if let existingIdx = indexByURL[normalizedKey] {
                let existing = result[existingIdx]
                let betterTitle = (existing.title == fallbackTitle && cleanTitle != nil) ? cleanTitle! : existing.title
                let betterSnippet = existing.snippet ?? cleanSnippet
                result[existingIdx] = SourceCitation(
                    url: existing.url,
                    title: betterTitle,
                    snippet: betterSnippet,
                    host: existing.host,
                    toolName: existing.toolName
                )
            } else {
                indexByURL[normalizedKey] = result.count
                result.append(citation)
            }
        }

        func firstString(in dict: [String: JSONValue], keys: [String]) -> String? {
            for key in keys {
                if let value = dict[key]?.stringValue {
                    return value
                }
            }
            return nil
        }

        func walk(_ value: JSONValue, toolName: String, depth: Int) {
            guard depth <= 5 else { return }
            switch value {
            case .object(let dict):
                let urlCandidate = firstString(in: dict, keys: ["url", "link", "href", "uri"])
                let titleCandidate = firstString(in: dict, keys: ["title", "name", "pageTitle"])
                let snippetCandidate = firstString(
                    in: dict,
                    keys: ["snippet", "description", "excerpt", "summary", "content", "text"]
                )

                if let urlCandidate {
                    record(
                        urlString: urlCandidate,
                        title: titleCandidate,
                        snippet: snippetCandidate.flatMap { truncateSnippet($0) },
                        toolName: toolName
                    )
                }

                // Recurse into well-known result collections and MCP content blocks
                let containerKeys = [
                    "results", "sources", "citations", "items", "links",
                    "documents", "web", "pages", "data", "content", "excerpts",
                ]
                for key in containerKeys {
                    if let nested = dict[key] {
                        walk(nested, toolName: toolName, depth: depth + 1)
                    }
                }

                // MCP content blocks frequently wrap JSON results inside `{ type: "text", text: "{...}" }`
                if dict["type"]?.stringValue == "text",
                   let embeddedText = dict["text"]?.stringValue
                {
                    parseEmbeddedJSONIfPresent(embeddedText, toolName: toolName, depth: depth + 1)
                }

            case .array(let items):
                for item in items.prefix(50) {
                    walk(item, toolName: toolName, depth: depth + 1)
                }

            case .string(let text):
                parseEmbeddedJSONIfPresent(text, toolName: toolName, depth: depth + 1)

            case .bool, .integer, .number, .null:
                break
            }
        }

        func parseEmbeddedJSONIfPresent(_ text: String, toolName: String, depth: Int) {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.first == "{" || trimmed.first == "[",
                  let data = trimmed.data(using: .utf8),
                  let parsed = try? KorgiCoding.makeDecoder().decode(JSONValue.self, from: data)
            else {
                return
            }
            walk(parsed, toolName: toolName, depth: depth)
        }

        for call in toolCalls {
            if call.kind == .httpFetch {
                let url = call.output?["url"]?.stringValue ?? call.input["url"]?.stringValue
                record(urlString: url, title: nil, snippet: nil, toolName: call.toolName)
            }
            if let output = call.output {
                walk(output, toolName: call.toolName, depth: 0)
            }
        }

        return result
    }

    private static func truncateSnippet(_ raw: String, maxLength: Int = 220) -> String? {
        let collapsed = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty else { return nil }
        // Avoid using raw JSON blobs as human-readable snippets
        if collapsed.first == "{" || collapsed.first == "[" {
            return nil
        }
        if collapsed.count <= maxLength {
            return collapsed
        }
        return String(collapsed.prefix(maxLength - 1)) + "…"
    }
}

public struct McpToolCardData: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let serverSlug: String
    public let toolName: String
    public let rawToolName: String
    public let input: JSONValue
    public let output: JSONValue?
    public let status: ToolCallStatus
    public let resultPreview: String?
    public let sourceCount: Int

    public init(
        id: String,
        serverSlug: String,
        toolName: String,
        rawToolName: String,
        input: JSONValue,
        output: JSONValue?,
        status: ToolCallStatus,
        resultPreview: String?,
        sourceCount: Int
    ) {
        self.id = id
        self.serverSlug = serverSlug
        self.toolName = toolName
        self.rawToolName = rawToolName
        self.input = input
        self.output = output
        self.status = status
        self.resultPreview = resultPreview
        self.sourceCount = sourceCount
    }

    public static func from(toolCall: ToolCallRecord, parsed: ParsedMcpTool) -> McpToolCardData {
        let sources = SourceCitationExtractor.extract(from: [toolCall])
        let preview = extractResultPreview(from: toolCall.output)
        return McpToolCardData(
            id: toolCall.toolCallId,
            serverSlug: parsed.serverSlug,
            toolName: parsed.toolName,
            rawToolName: toolCall.toolName,
            input: toolCall.input,
            output: toolCall.output,
            status: toolCall.status,
            resultPreview: preview,
            sourceCount: sources.count
        )
    }

    private static func extractResultPreview(from output: JSONValue?) -> String? {
        guard let output else { return nil }
        switch output {
        case .string(let text):
            return text.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        case .object(let dict):
            if let contentArray = dict["content"]?.arrayValue {
                let texts = contentArray.compactMap { block -> String? in
                    guard block["type"]?.stringValue == "text" else { return nil }
                    return block["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
                }
                if !texts.isEmpty {
                    return texts.joined(separator: "\n")
                }
            }
            if let text = dict["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty {
                return text
            }
            return output.prettyPrintedString.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        case .array, .bool, .integer, .number:
            return output.prettyPrintedString.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        case .null:
            return nil
        }
    }
}

public enum SubagentKind: Equatable, Hashable, Sendable {
    case general
    case research
    case analyst
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue.lowercased() {
        case "general": self = .general
        case "research": self = .research
        case "analyst": self = .analyst
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .general: "general"
        case .research: "research"
        case .analyst: "analyst"
        case .unknown(let raw): raw
        }
    }

    public var symbolName: String {
        switch self {
        case .general: "cpu"
        case .research: "doc.text.magnifyingglass"
        case .analyst: "chart.bar.xaxis"
        case .unknown: "cpu"
        }
    }
}

public enum ChildCardStatus: Equatable, Hashable, Sendable {
    case running
    case completed
    case needsInput
    case aborted
    case failed
    case interrupted
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue.lowercased() {
        case "running", "in_progress", "pending": self = .running
        case "completed", "complete", "done", "success": self = .completed
        case "needs_input", "waiting_input": self = .needsInput
        case "aborted", "cancelled": self = .aborted
        case "failed", "error": self = .failed
        case "interrupted": self = .interrupted
        default: self = .unknown(rawValue)
        }
    }

    public var isRunning: Bool {
        self == .running
    }
}

public struct SubagentCardData: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let runId: String?
    public let agentType: SubagentKind
    public let description: String
    public let status: ChildCardStatus
    public let stopReason: String?
    public let answer: String?
    public let error: String?

    public init(
        id: String,
        runId: String?,
        agentType: SubagentKind,
        description: String,
        status: ChildCardStatus,
        stopReason: String? = nil,
        answer: String? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.runId = runId
        self.agentType = agentType
        self.description = description
        self.status = status
        self.stopReason = stopReason
        self.answer = answer
        self.error = error
    }

    public static func from(dataEventId: String, data: JSONValue) -> SubagentCardData {
        from(dataEventId: dataEventId, fallbackRowId: dataEventId, data: data)
    }

    public static func from(
        dataEventId: String?,
        fallbackRowId: String,
        data: JSONValue
    ) -> SubagentCardData {
        let explicitRunId = data["runId"]?.stringValue?.nilIfEmpty
            ?? data["run_id"]?.stringValue?.nilIfEmpty
            ?? data["id"]?.stringValue?.nilIfEmpty
            ?? dataEventId?.nilIfEmpty
        let rawType = data["agentType"]?.stringValue ?? data["agent_type"]?.stringValue ?? "general"
        let description = data["description"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawStatus = data["status"]?.stringValue ?? "running"
        let resolvedStatus = ChildCardStatus(rawValue: rawStatus)
        let stopReason = data["stopReason"]?.stringValue ?? data["stop_reason"]?.stringValue
        let answer = data["answer"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let explicitError = data["error"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let error: String? = if let explicitError {
            explicitError
        } else if resolvedStatus == .failed || ToolCallStatus.isErrorOutput(data) {
            ToolCallStatus.extractErrorMessage(from: data)
        } else {
            nil
        }
        return SubagentCardData(
            id: explicitRunId ?? fallbackRowId,
            runId: explicitRunId,
            agentType: SubagentKind(rawValue: rawType),
            description: description,
            status: resolvedStatus,
            stopReason: stopReason?.nilIfEmpty,
            answer: answer,
            error: error
        )
    }

    public static func from(taskToolCall call: ToolCallRecord) -> SubagentCardData {
        let runId = call.output?["run_id"]?.stringValue ?? call.output?["runId"]?.stringValue
        let rawType = call.output?["agent_type"]?.stringValue
            ?? call.output?["agentType"]?.stringValue
            ?? call.input["agent_type"]?.stringValue
            ?? call.input["agentType"]?.stringValue
            ?? "general"
        let description = call.output?["description"]?.stringValue
            ?? call.input["description"]?.stringValue
            ?? ""
        let rawStatus: String = {
            if let status = call.output?["status"]?.stringValue {
                return status
            }
            switch call.status {
            case .pending: return "running"
            case .complete: return "completed"
            case .error: return "failed"
            }
        }()
        let resolvedStatus = ChildCardStatus(rawValue: rawStatus)
        let stopReason = call.output?["stop_reason"]?.stringValue ?? call.output?["stopReason"]?.stringValue
        let answer = call.output?["answer"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let explicitError = call.output?["error"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let error: String? = if let explicitError {
            explicitError
        } else if call.status == .error || resolvedStatus == .failed {
            ToolCallStatus.extractErrorMessage(from: call.output)
        } else {
            nil
        }

        return SubagentCardData(
            id: runId?.nilIfEmpty ?? call.toolCallId,
            runId: runId?.nilIfEmpty,
            agentType: SubagentKind(rawValue: rawType),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            status: resolvedStatus,
            stopReason: stopReason?.nilIfEmpty,
            answer: answer,
            error: error
        )
    }
}

public struct BotCallCardData: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let runId: String?
    public let botId: String?
    public let botName: String
    public let botAvatar: String?
    public let prompt: String
    public let status: ChildCardStatus
    public let stopReason: String?
    public let answer: String?
    public let error: String?

    public init(
        id: String,
        runId: String?,
        botId: String? = nil,
        botName: String,
        botAvatar: String? = nil,
        prompt: String,
        status: ChildCardStatus,
        stopReason: String? = nil,
        answer: String? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.runId = runId
        self.botId = botId
        self.botName = botName
        self.botAvatar = botAvatar
        self.prompt = prompt
        self.status = status
        self.stopReason = stopReason
        self.answer = answer
        self.error = error
    }

    public static func from(dataEventId: String, data: JSONValue, knownBots: [BotSummary] = []) -> BotCallCardData {
        from(dataEventId: dataEventId, fallbackRowId: dataEventId, data: data, knownBots: knownBots)
    }

    public static func from(
        dataEventId: String?,
        fallbackRowId: String,
        data: JSONValue,
        knownBots: [BotSummary] = []
    ) -> BotCallCardData {
        let explicitRunId = data["runId"]?.stringValue?.nilIfEmpty
            ?? data["run_id"]?.stringValue?.nilIfEmpty
            ?? data["id"]?.stringValue?.nilIfEmpty
            ?? dataEventId?.nilIfEmpty
        let botId = (data["botId"]?.stringValue ?? data["bot_id"]?.stringValue)?.nilIfEmpty
        let botName = data["botName"]?.stringValue ?? data["bot_name"]?.stringValue ?? ""
        let matchedBot: BotSummary? = if let botId {
            knownBots.first { $0.id == botId }
        } else if !botName.isEmpty {
            knownBots.first { $0.name.caseInsensitiveCompare(botName) == .orderedSame }
        } else {
            nil
        }
        let botAvatar = data["botAvatar"]?.stringValue
            ?? data["bot_avatar"]?.stringValue
            ?? data["avatarEmoji"]?.stringValue
            ?? matchedBot?.avatarEmoji
        let prompt = data["prompt"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawStatus = data["status"]?.stringValue ?? "running"
        let resolvedStatus = ChildCardStatus(rawValue: rawStatus)
        let stopReason = data["stopReason"]?.stringValue ?? data["stop_reason"]?.stringValue
        let answer = data["answer"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let explicitError = data["error"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let error: String? = if let explicitError {
            explicitError
        } else if resolvedStatus == .failed || ToolCallStatus.isErrorOutput(data) {
            ToolCallStatus.extractErrorMessage(from: data)
        } else {
            nil
        }

        return BotCallCardData(
            id: explicitRunId ?? fallbackRowId,
            runId: explicitRunId,
            botId: botId ?? matchedBot?.id,
            botName: botName.isEmpty ? (matchedBot?.name ?? "") : botName,
            botAvatar: botAvatar?.nilIfEmpty,
            prompt: prompt,
            status: resolvedStatus,
            stopReason: stopReason?.nilIfEmpty,
            answer: answer,
            error: error
        )
    }

    public static func from(askBotToolCall call: ToolCallRecord, knownBots: [BotSummary] = []) -> BotCallCardData {
        let runId = (call.output?["run_id"]?.stringValue ?? call.output?["runId"]?.stringValue)?.nilIfEmpty
        let botId = (call.output?["bot_id"]?.stringValue ?? call.output?["botId"]?.stringValue)?.nilIfEmpty
        let botName = call.output?["bot_name"]?.stringValue
            ?? call.output?["botName"]?.stringValue
            ?? call.input["bot_name"]?.stringValue
            ?? call.input["botName"]?.stringValue
            ?? ""
        let matchedBot: BotSummary? = if let botId {
            knownBots.first { $0.id == botId }
        } else if !botName.isEmpty {
            knownBots.first { $0.name.caseInsensitiveCompare(botName) == .orderedSame }
        } else {
            nil
        }
        let botAvatar = call.output?["bot_avatar"]?.stringValue
            ?? call.output?["botAvatar"]?.stringValue
            ?? matchedBot?.avatarEmoji
        let prompt = call.input["prompt"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawStatus: String = {
            if let status = call.output?["status"]?.stringValue {
                return status
            }
            switch call.status {
            case .pending: return "running"
            case .complete: return "completed"
            case .error: return "failed"
            }
        }()
        let resolvedStatus = ChildCardStatus(rawValue: rawStatus)
        let stopReason = call.output?["stop_reason"]?.stringValue ?? call.output?["stopReason"]?.stringValue
        let answer = call.output?["answer"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let explicitError = call.output?["error"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty
        let error: String? = if let explicitError {
            explicitError
        } else if call.status == .error || resolvedStatus == .failed {
            ToolCallStatus.extractErrorMessage(from: call.output)
        } else {
            nil
        }

        return BotCallCardData(
            id: runId?.nilIfEmpty ?? call.toolCallId,
            runId: runId?.nilIfEmpty,
            botId: botId?.nilIfEmpty ?? matchedBot?.id,
            botName: botName.isEmpty ? (matchedBot?.name ?? "") : botName,
            botAvatar: botAvatar?.nilIfEmpty,
            prompt: prompt,
            status: resolvedStatus,
            stopReason: stopReason?.nilIfEmpty,
            answer: answer,
            error: error
        )
    }
}

// MARK: - Unified Assistant Turn Presentation

public struct AssistantTurnPresentation: Equatable, Hashable, Sendable {
    public let steps: [WorkflowStepItem]
    public let reasoningBlocks: [String]
    public let toolCalls: [ToolCallRecord]
    public let scheduledFollowUps: [ScheduledFollowUpCardData]
    public let httpFetches: [HttpFetchCardData]
    public let mcpTools: [McpToolCardData]
    public let subagents: [SubagentCardData]
    public let botCalls: [BotCallCardData]
    public let artifacts: [InlineArtifactCardData]
    public let inlineTodos: [TodoItem]
    public let sources: [SourceCitation]
    public let metadataDurationSeconds: Int?

    public var hasChainOfThoughtContent: Bool {
        !steps.isEmpty || !reasoningBlocks.isEmpty || !toolCalls.isEmpty
    }

    public var hasDedicatedCards: Bool {
        !scheduledFollowUps.isEmpty
            || !httpFetches.isEmpty
            || !mcpTools.isEmpty
            || !subagents.isEmpty
            || !botCalls.isEmpty
            || !inlineTodos.isEmpty
    }

    public var hasActivityDetails: Bool {
        hasChainOfThoughtContent || hasDedicatedCards
    }

    /// Tool calls not already represented by a dedicated section
    /// (follow-up, HTTP fetch, MCP tool, sub-agent, or bot consultation).
    public var otherToolCalls: [ToolCallRecord] {
        toolCalls.filter { call in
            switch call.kind {
            case .scheduleFollowUp, .httpFetch, .mcp, .task, .askBot:
                return false
            default:
                return true
            }
        }
    }

    public init(
        steps: [WorkflowStepItem] = [],
        reasoningBlocks: [String] = [],
        toolCalls: [ToolCallRecord] = [],
        scheduledFollowUps: [ScheduledFollowUpCardData] = [],
        httpFetches: [HttpFetchCardData] = [],
        mcpTools: [McpToolCardData] = [],
        subagents: [SubagentCardData] = [],
        botCalls: [BotCallCardData] = [],
        artifacts: [InlineArtifactCardData] = [],
        inlineTodos: [TodoItem] = [],
        sources: [SourceCitation] = [],
        metadataDurationSeconds: Int? = nil
    ) {
        self.steps = steps
        self.reasoningBlocks = reasoningBlocks
        self.toolCalls = toolCalls
        self.scheduledFollowUps = scheduledFollowUps
        self.httpFetches = httpFetches
        self.mcpTools = mcpTools
        self.subagents = subagents
        self.botCalls = botCalls
        self.artifacts = artifacts
        self.inlineTodos = inlineTodos
        self.sources = sources
        self.metadataDurationSeconds = metadataDurationSeconds
    }

    /// Builds a unified presentation from a live `StreamingTurnState`.
    public static func from(
        streamingTurn turn: StreamingTurnState,
        knownBots: [BotSummary] = []
    ) -> AssistantTurnPresentation {
        var steps: [WorkflowStepItem] = []
        var reasoningBlocks: [String] = []
        var toolCalls: [ToolCallRecord] = []
        var subagentEvents: [SubagentCardData] = []
        var botCallEvents: [BotCallCardData] = []
        var artifactCards: [InlineArtifactCardData] = []

        for segment in turn.segments {
            switch segment {
            case .text:
                break
            case .reasoning(let block):
                let trimmed = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    reasoningBlocks.append(block.text)
                }
            case .toolCall(let call):
                toolCalls.append(
                    ToolCallRecord(
                        toolCallId: call.toolCallId,
                        toolName: call.toolName,
                        input: call.input,
                        output: call.output
                    )
                )
            case .dataEvent(let event):
                switch event.type {
                case "data-step":
                    let stepName = event.data["step"]?.stringValue ?? "step"
                    let rawStatus = event.data["status"]?.stringValue ?? "start"
                    steps.append(
                        WorkflowStepItem(
                            id: event.id,
                            step: stepName,
                            status: WorkflowStepStatus(rawValue: rawStatus)
                        )
                    )
                case "data-subagent":
                    let isSynthetic = event.id.hasPrefix("__synthetic_subagent_")
                    subagentEvents.append(
                        SubagentCardData.from(
                            dataEventId: isSynthetic ? nil : event.id,
                            fallbackRowId: event.id,
                            data: event.data
                        )
                    )
                case "data-bot-call":
                    let isSynthetic = event.id.hasPrefix("__synthetic_bot_call_")
                    botCallEvents.append(
                        BotCallCardData.from(
                            dataEventId: isSynthetic ? nil : event.id,
                            fallbackRowId: event.id,
                            data: event.data,
                            knownBots: knownBots
                        )
                    )
                case "data-artifact":
                    if let card = InlineArtifactCardData.from(
                        dataPartId: event.id,
                        data: event.data,
                        knownBots: knownBots
                    ) {
                        upsertArtifactCard(card, into: &artifactCards)
                    }
                default:
                    break
                }
            }
        }

        return assemble(
            steps: steps,
            reasoningBlocks: reasoningBlocks,
            toolCalls: toolCalls,
            subagentEvents: subagentEvents,
            botCallEvents: botCallEvents,
            artifacts: artifactCards,
            inlineTodos: turn.hasReceivedTodos ? turn.todos : [],
            knownBots: knownBots,
            metadataDurationSeconds: nil
        )
    }

    /// Builds a unified presentation from a persisted `ChatMessage`.
    public static func from(
        message: ChatMessage,
        knownBots: [BotSummary] = []
    ) -> AssistantTurnPresentation {
        var steps: [WorkflowStepItem] = []
        var reasoningBlocks: [String] = []
        var subagentEvents: [SubagentCardData] = []
        var botCallEvents: [BotCallCardData] = []
        var artifactCards: [InlineArtifactCardData] = []
        var inlineTodos: [TodoItem] = []
        var hasDecodedTodoSnapshot = false

        for (offset, part) in message.parts.enumerated() {
            switch part {
            case .reasoning(let reasoning):
                let trimmed = reasoning.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    reasoningBlocks.append(reasoning.text)
                }
            case .data(let dataPart):
                switch dataPart.type {
                case "data-step":
                    let stepName = dataPart.data["step"]?.stringValue ?? "step"
                    let rawStatus = dataPart.data["status"]?.stringValue ?? "end"
                    let itemId = dataPart.id ?? "\(stepName)-\(offset)"
                    steps.append(
                        WorkflowStepItem(
                            id: itemId,
                            step: stepName,
                            status: WorkflowStepStatus(rawValue: rawStatus)
                        )
                    )
                case "data-subagent":
                    subagentEvents.append(
                        SubagentCardData.from(
                            dataEventId: dataPart.id,
                            fallbackRowId: "subagent-\(offset)",
                            data: dataPart.data
                        )
                    )
                case "data-bot-call":
                    botCallEvents.append(
                        BotCallCardData.from(
                            dataEventId: dataPart.id,
                            fallbackRowId: "bot-call-\(offset)",
                            data: dataPart.data,
                            knownBots: knownBots
                        )
                    )
                case "data-artifact":
                    if let card = InlineArtifactCardData.from(
                        dataPartId: dataPart.id,
                        data: dataPart.data,
                        knownBots: knownBots
                    ) {
                        upsertArtifactCard(card, into: &artifactCards)
                    }
                case "data-todo":
                    if let itemsValue = dataPart.data["todos"] ?? dataPart.data["items"],
                       let encoded = try? KorgiCoding.makeEncoder().encode(itemsValue),
                       let decoded = try? KorgiCoding.makeDecoder().decode([TodoItem].self, from: encoded)
                    {
                        inlineTodos = decoded
                        hasDecodedTodoSnapshot = true
                    }
                default:
                    break
                }
            case .text, .file, .unknown:
                break
            }
        }

        let toolCalls: [ToolCallRecord] = {
            guard let array = message.metadata?["toolCalls"]?.arrayValue else { return [] }
            return array.enumerated().compactMap { offset, item in
                let name = item["toolName"]?.stringValue ?? ""
                guard !name.isEmpty else { return nil }
                let callId = item["toolCallId"]?.stringValue?.nilIfEmpty ?? "tool-\(offset)"
                return ToolCallRecord(
                    toolCallId: callId,
                    toolName: name,
                    input: item["input"] ?? .object([:]),
                    output: item["output"]
                )
            }
        }()

        // Fallback: if no `data-todo` snapshot decoded on the message, inspect latest `todo_write`
        // output so standalone message rendering (e.g. Bookmarks) can still display the checklist.
        if !hasDecodedTodoSnapshot {
            for call in toolCalls.reversed() where call.kind == .todoWrite {
                if let todosValue = call.output?["todos"],
                   let encoded = try? KorgiCoding.makeEncoder().encode(todosValue),
                   let decoded = try? KorgiCoding.makeDecoder().decode([TodoItem].self, from: encoded)
                {
                    inlineTodos = decoded
                    break
                }
            }
        }

        // Stored messages from terminated runs (completed/failed/aborted) must not display
        // tasks stuck in an active `in_progress` state inside the Activity sheet.
        let runStatusRaw = message.metadata?["runStatus"]?.stringValue?.lowercased()
        let isTerminalStoredRun = message.isFailedAssistantTurn
            || runStatusRaw == "failed"
            || runStatusRaw == "aborted"
            || runStatusRaw == "completed"
        if isTerminalStoredRun {
            inlineTodos = inlineTodos.map { item in
                guard item.status == .inProgress else { return item }
                return TodoItem(
                    id: item.id,
                    content: item.content,
                    status: .pending,
                    priority: item.priority,
                    position: item.position,
                    createdAt: item.createdAt,
                    updatedAt: item.updatedAt
                )
            }
        }

        let metadataDuration: Int? = {
            if let sec = message.metadata?["durationSeconds"]?.intValue { return sec }
            if let sec = message.metadata?["thinkingSeconds"]?.intValue { return sec }
            if let ms = message.metadata?["durationMs"]?.intValue { return max(1, Int((Double(ms) / 1000.0).rounded())) }
            return nil
        }()

        return assemble(
            steps: steps,
            reasoningBlocks: reasoningBlocks,
            toolCalls: toolCalls,
            subagentEvents: subagentEvents,
            botCallEvents: botCallEvents,
            artifacts: artifactCards,
            inlineTodos: inlineTodos,
            knownBots: knownBots,
            metadataDurationSeconds: metadataDuration
        )
    }

    private static func upsertArtifactCard(
        _ incoming: InlineArtifactCardData,
        into list: inout [InlineArtifactCardData]
    ) {
        if let idx = list.firstIndex(where: { $0.partId == incoming.partId || $0.artifactId == incoming.artifactId }) {
            list[idx] = incoming
        } else {
            list.append(incoming)
        }
    }

    private static func assemble(
        steps: [WorkflowStepItem],
        reasoningBlocks: [String],
        toolCalls: [ToolCallRecord],
        subagentEvents: [SubagentCardData],
        botCallEvents: [BotCallCardData],
        artifacts: [InlineArtifactCardData],
        inlineTodos: [TodoItem],
        knownBots: [BotSummary],
        metadataDurationSeconds: Int?
    ) -> AssistantTurnPresentation {
        var scheduledFollowUps: [ScheduledFollowUpCardData] = []
        var httpFetches: [HttpFetchCardData] = []
        var mcpTools: [McpToolCardData] = []
        var subagents: [TrackedChildCard<SubagentCardData>] = subagentEvents.map {
            TrackedChildCard(card: $0, isFromEvent: true)
        }
        var botCalls: [TrackedChildCard<BotCallCardData>] = botCallEvents.map {
            TrackedChildCard(card: $0, isFromEvent: true)
        }

        for call in toolCalls {
            switch call.kind {
            case .scheduleFollowUp:
                scheduledFollowUps.append(ScheduledFollowUpCardData.from(toolCall: call))
            case .httpFetch:
                httpFetches.append(HttpFetchCardData.from(toolCall: call))
            case .mcp(let parsed):
                mcpTools.append(McpToolCardData.from(toolCall: call, parsed: parsed))
            case .task:
                let card = SubagentCardData.from(taskToolCall: call)
                mergeSubagent(card, into: &subagents)
            case .askBot:
                let card = BotCallCardData.from(askBotToolCall: call, knownBots: knownBots)
                mergeBotCall(card, into: &botCalls)
            default:
                break
            }
        }

        let sources = SourceCitationExtractor.extract(from: toolCalls)

        return AssistantTurnPresentation(
            steps: steps,
            reasoningBlocks: reasoningBlocks,
            toolCalls: toolCalls,
            scheduledFollowUps: scheduledFollowUps,
            httpFetches: httpFetches,
            mcpTools: mcpTools,
            subagents: subagents.map(\.card),
            botCalls: botCalls.map(\.card),
            artifacts: artifacts,
            inlineTodos: inlineTodos.sorted { $0.position < $1.position },
            sources: sources,
            metadataDurationSeconds: metadataDurationSeconds
        )
    }

    private struct TrackedChildCard<Card> {
        var card: Card
        let isFromEvent: Bool
        var hasMergedToolCall: Bool = false
    }

    private static func mergeSubagent(
        _ incoming: SubagentCardData,
        into list: inout [TrackedChildCard<SubagentCardData>]
    ) {
        let exactIndex: Int? = if let incomingRun = incoming.runId {
            list.firstIndex { $0.card.runId == incomingRun }
        } else {
            nil
        }
        let fallbackIndex: Int? = if exactIndex == nil {
            list.firstIndex { entry in
                guard entry.isFromEvent, !entry.hasMergedToolCall else { return false }
                let existing = entry.card
                if let existingRun = existing.runId, let incomingRun = incoming.runId, existingRun != incomingRun {
                    return false
                }
                return existing.agentType == incoming.agentType
                    && !existing.description.isEmpty
                    && existing.description == incoming.description
            }
        } else {
            nil
        }
        if let idx = exactIndex ?? fallbackIndex {
            let existing = list[idx].card
            list[idx].card = SubagentCardData(
                id: existing.runId ?? incoming.runId ?? existing.id,
                runId: existing.runId ?? incoming.runId,
                agentType: existing.agentType,
                description: existing.description.isEmpty ? incoming.description : existing.description,
                status: incoming.status == .running ? existing.status : incoming.status,
                stopReason: incoming.stopReason ?? existing.stopReason,
                answer: incoming.answer ?? existing.answer,
                error: incoming.error ?? existing.error
            )
            list[idx].hasMergedToolCall = true
        } else {
            list.append(TrackedChildCard(card: incoming, isFromEvent: false))
        }
    }

    private static func mergeBotCall(
        _ incoming: BotCallCardData,
        into list: inout [TrackedChildCard<BotCallCardData>]
    ) {
        let exactIndex: Int? = if let incomingRun = incoming.runId {
            list.firstIndex { $0.card.runId == incomingRun }
        } else {
            nil
        }
        let fallbackIndex: Int? = if exactIndex == nil {
            list.firstIndex { entry in
                guard entry.isFromEvent, !entry.hasMergedToolCall else { return false }
                let existing = entry.card
                if let existingRun = existing.runId, let incomingRun = incoming.runId, existingRun != incomingRun {
                    return false
                }
                return !existing.botName.isEmpty
                    && existing.botName.caseInsensitiveCompare(incoming.botName) == .orderedSame
                    && !existing.prompt.isEmpty
                    && existing.prompt == incoming.prompt
            }
        } else {
            nil
        }
        if let idx = exactIndex ?? fallbackIndex {
            let existing = list[idx].card
            list[idx].card = BotCallCardData(
                id: existing.runId ?? incoming.runId ?? existing.id,
                runId: existing.runId ?? incoming.runId,
                botId: existing.botId ?? incoming.botId,
                botName: existing.botName.isEmpty ? incoming.botName : existing.botName,
                botAvatar: existing.botAvatar ?? incoming.botAvatar,
                prompt: existing.prompt.isEmpty ? incoming.prompt : existing.prompt,
                status: incoming.status == .running ? existing.status : incoming.status,
                stopReason: incoming.stopReason ?? existing.stopReason,
                answer: incoming.answer ?? existing.answer,
                error: incoming.error ?? existing.error
            )
            list[idx].hasMergedToolCall = true
        } else {
            list.append(TrackedChildCard(card: incoming, isFromEvent: false))
        }
    }
}

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
