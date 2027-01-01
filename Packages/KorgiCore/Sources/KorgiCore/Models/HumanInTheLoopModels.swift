import Foundation

/// One selectable choice inside a `question` tool prompt.
public struct QuestionOption: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { label }
    public let label: String
    public let description: String?

    public init(label: String, description: String? = nil) {
        self.label = label
        self.description = description
    }
}

/// One individual question inside a `data-question` / `PendingRunRequest` payload.
public struct QuestionPrompt: Equatable, Hashable, Sendable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let question: String
    public let header: String?
    public let options: [QuestionOption]
    public let multiple: Bool

    public var hasOptionDescriptions: Bool {
        options.contains { option in
            if let description = option.description?.trimmingCharacters(in: .whitespacesAndNewlines) {
                return !description.isEmpty
            }
            return false
        }
    }

    public init(
        index: Int,
        question: String,
        header: String? = nil,
        options: [QuestionOption] = [],
        multiple: Bool = false
    ) {
        self.index = index
        self.question = question
        self.header = header
        self.options = options
        self.multiple = multiple
    }
}

/// Structured view of a `question` `PendingRunRequest.payload`.
public struct QuestionRequestPayload: Equatable, Hashable, Sendable {
    public let questions: [QuestionPrompt]

    public var isMultiQuestion: Bool {
        questions.count > 1
    }

    public init(questions: [QuestionPrompt]) {
        self.questions = questions
    }

    public static func parse(from payload: [String: JSONValue]) -> QuestionRequestPayload {
        if let rawQuestions = payload["questions"]?.arrayValue, !rawQuestions.isEmpty {
            var parsed: [QuestionPrompt] = []
            parsed.reserveCapacity(rawQuestions.count)
            for (index, item) in rawQuestions.enumerated() {
                if let object = item.objectValue {
                    parsed.append(parseSingleQuestion(from: object, index: index))
                } else if let text = item.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                    parsed.append(QuestionPrompt(index: index, question: text))
                }
            }
            if !parsed.isEmpty {
                return QuestionRequestPayload(questions: parsed)
            }
        }

        let singleText = nonEmptyString(payload["question"])
            ?? nonEmptyString(payload["prompt"])
            ?? nonEmptyString(payload["title"])
            ?? ""
        let header = nonEmptyString(payload["header"])
        let options = parseOptions(from: payload["options"])
        let multiple = payload["multiple"]?.boolValue ?? false

        return QuestionRequestPayload(
            questions: [
                QuestionPrompt(
                    index: 0,
                    question: singleText,
                    header: header,
                    options: options,
                    multiple: multiple
                )
            ]
        )
    }

    private static func parseSingleQuestion(from dict: [String: JSONValue], index: Int) -> QuestionPrompt {
        let text = nonEmptyString(dict["question"])
            ?? nonEmptyString(dict["prompt"])
            ?? nonEmptyString(dict["title"])
            ?? ""
        let header = nonEmptyString(dict["header"])
        let options = parseOptions(from: dict["options"])
        let multiple = dict["multiple"]?.boolValue ?? false

        return QuestionPrompt(
            index: index,
            question: text,
            header: header,
            options: options,
            multiple: multiple
        )
    }

    private static func parseOptions(from raw: JSONValue?) -> [QuestionOption] {
        guard let array = raw?.arrayValue else { return [] }
        var options: [QuestionOption] = []
        var seenLabels: Set<String> = []
        for item in array {
            if let dict = item.objectValue,
               let label = nonEmptyString(dict["label"]) ?? nonEmptyString(dict["value"])
            {
                guard seenLabels.insert(label).inserted else { continue }
                let description = nonEmptyString(dict["description"])
                options.append(QuestionOption(label: label, description: description))
            } else if let label = nonEmptyString(item) {
                guard seenLabels.insert(label).inserted else { continue }
                options.append(QuestionOption(label: label))
            }
        }
        return options
    }

    private static func nonEmptyString(_ value: JSONValue?) -> String? {
        guard let raw = value?.stringValue else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// User-entered selections and free-text answer for a single `QuestionPrompt`.
public struct QuestionPromptAnswer: Equatable, Hashable, Sendable {
    public var selectedOptions: [String]
    public var customText: String

    public init(selectedOptions: [String] = [], customText: String = "") {
        self.selectedOptions = selectedOptions
        self.customText = customText
    }

    /// Final non-empty values for this question, respecting single-select vs multi-select rules.
    public func resolvedValues(multiple: Bool) -> [String] {
        let trimmedCustom = customText.trimmingCharacters(in: .whitespacesAndNewlines)
        if multiple {
            var values = selectedOptions.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if !trimmedCustom.isEmpty, !values.contains(trimmedCustom) {
                values.append(trimmedCustom)
            }
            return values
        } else {
            if !trimmedCustom.isEmpty {
                return [trimmedCustom]
            }
            if let first = selectedOptions.first?.trimmingCharacters(in: .whitespacesAndNewlines),
               !first.isEmpty
            {
                return [first]
            }
            return []
        }
    }

    public func isAnswered(multiple: Bool) -> Bool {
        !resolvedValues(multiple: multiple).isEmpty
    }
}

/// Mutable draft collecting answers for every question in a `QuestionRequestPayload`.
public struct QuestionAnswerDraft: Equatable, Hashable, Sendable {
    public let payload: QuestionRequestPayload
    public var answers: [QuestionPromptAnswer]

    public init(payload: QuestionRequestPayload) {
        self.payload = payload
        self.answers = Array(repeating: QuestionPromptAnswer(), count: max(1, payload.questions.count))
    }

    public var answeredQuestionCount: Int {
        payload.questions.enumerated().filter { index, question in
            answers.indices.contains(index) && answers[index].isAnswered(multiple: question.multiple)
        }.count
    }

    public var isComplete: Bool {
        guard !payload.questions.isEmpty else { return false }
        return answeredQuestionCount == payload.questions.count
    }

    public mutating func toggleOption(_ label: String, forQuestionAt index: Int) {
        guard payload.questions.indices.contains(index), answers.indices.contains(index) else { return }
        let multiple = payload.questions[index].multiple
        if multiple {
            if let existing = answers[index].selectedOptions.firstIndex(of: label) {
                answers[index].selectedOptions.remove(at: existing)
            } else {
                answers[index].selectedOptions.append(label)
            }
        } else {
            if answers[index].selectedOptions == [label] {
                answers[index].selectedOptions = []
            } else {
                answers[index].selectedOptions = [label]
                // Single-select cannot carry both a chip and custom text simultaneously.
                answers[index].customText = ""
            }
        }
    }

    public mutating func setCustomText(_ text: String, forQuestionAt index: Int) {
        guard payload.questions.indices.contains(index), answers.indices.contains(index) else { return }
        answers[index].customText = text
        if !payload.questions[index].multiple,
           !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            answers[index].selectedOptions = []
        }
    }

    public func isOptionSelected(_ label: String, forQuestionAt index: Int) -> Bool {
        guard answers.indices.contains(index) else { return false }
        return answers[index].selectedOptions.contains(label)
    }

    /// Matrix of answers per question (`[[String]]`) accepted by `POST /api/v1/runs/{id}/answers`.
    public func resolvedAnswerMatrix() -> [[String]] {
        payload.questions.enumerated().map { index, question in
            guard answers.indices.contains(index) else { return [] }
            return answers[index].resolvedValues(multiple: question.multiple)
        }
    }

    /// Encodes the draft as `JSONValue` matching `RunAnswerRequest.answer`.
    public func buildAnswerJSON() -> JSONValue? {
        guard isComplete else { return nil }
        let matrix = resolvedAnswerMatrix()
        return .array(
            matrix.map { selections in
                .array(selections.map { .string($0) })
            }
        )
    }

    /// Human-readable summary lines for displaying the submitted answer on the card.
    public func summaryEntries() -> [(question: String, answer: String)] {
        let matrix = resolvedAnswerMatrix()
        return payload.questions.enumerated().compactMap { index, prompt in
            guard matrix.indices.contains(index) else { return nil }
            let joined = matrix[index].joined(separator: ", ")
            guard !joined.isEmpty else { return nil }
            let label = prompt.header ?? prompt.question
            return (question: label, answer: joined)
        }
    }
}

/// Trust persistence scope for an approved `permission` request.
public enum PermissionApprovalScope: String, Equatable, Hashable, Sendable, Codable {
    case once
    case chat
    case bot
    case server
}

/// Decision submitted for a `permission` `PendingRunRequest`.
public enum PermissionDecision: String, Equatable, Hashable, Sendable, Codable {
    case allow
    case deny

    public var answerJSON: JSONValue {
        answerJSON(scope: .once)
    }

    public func answerJSON(scope: PermissionApprovalScope) -> JSONValue {
        var obj: [String: JSONValue] = [
            "decision": .string(rawValue),
            "approved": .bool(self == .allow),
        ]
        if self == .allow, scope != .once {
            obj["scope"] = .string(scope.rawValue)
        }
        return .object(obj)
    }
}

/// Structured view of a `permission` `PendingRunRequest`.
public struct PermissionRequestPayload: Equatable, Hashable, Sendable {
    public let toolName: String
    public let rawToolName: String?
    public let serverSlug: String?
    public let serverId: String?
    public let serverName: String?
    public let toolCallId: String?
    public let reason: String?
    public let driftReason: String?
    public let destructiveHint: Bool
    public let delegatedBy: String?
    public let botId: String?
    public let botName: String?
    public let subagentType: String?
    public let subagentDescription: String?
    public let arguments: JSONValue?

    public var isInterruptedMCPToolCall: Bool {
        reason == "interrupted_mcp_tool_call"
    }

    public var isDelegatedByBotConsult: Bool {
        delegatedBy == "bot_consult"
    }

    public var isDelegatedBySubagent: Bool {
        delegatedBy == "subagent"
    }

    public var isMcpToolApproval: Bool {
        reason == "mcp_tool_approval"
    }

    public var isMcpToolSchemaDrift: Bool {
        reason == "mcp_tool_schema_drift"
    }

    public var displayServerLabel: String? {
        if let serverName, !serverName.isEmpty {
            return serverName
        }
        if let serverSlug, !serverSlug.isEmpty {
            return serverSlug
        }
        if toolName.hasPrefix("mcp__") {
            let remainder = toolName.dropFirst("mcp__".count)
            if let range = remainder.range(of: "__") {
                let slug = String(remainder[..<range.lowerBound])
                if !slug.isEmpty {
                    return slug
                }
            }
        }
        return nil
    }

    public var displayToolLabel: String {
        if let rawToolName, !rawToolName.isEmpty {
            return rawToolName
        }
        if let slug = serverSlug, !slug.isEmpty {
            let prefix = "mcp__\(slug)__"
            if toolName.hasPrefix(prefix) {
                return String(toolName.dropFirst(prefix.count))
            }
        }
        if toolName.hasPrefix("mcp__") {
            let remainder = toolName.dropFirst("mcp__".count)
            if let range = remainder.range(of: "__") {
                let tail = String(remainder[range.upperBound...])
                if !tail.isEmpty {
                    return tail
                }
            }
        }
        return toolName
    }

    public var hasArguments: Bool {
        guard let arguments else { return false }
        switch arguments {
        case .null:
            return false
        case .object(let dict):
            return !dict.isEmpty
        case .array(let array):
            return !array.isEmpty
        case .string(let text):
            return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .bool, .integer, .number:
            return true
        }
    }

    public var formattedArgumentsJSON: String? {
        guard let arguments, hasArguments else { return nil }
        if case .string(let raw) = arguments {
            return raw
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(arguments),
              let formatted = String(data: data, encoding: .utf8)
        else {
            return nil
        }
        return formatted
    }

    public init(
        toolName: String,
        rawToolName: String? = nil,
        serverSlug: String? = nil,
        serverId: String? = nil,
        serverName: String? = nil,
        toolCallId: String? = nil,
        reason: String? = nil,
        driftReason: String? = nil,
        destructiveHint: Bool = false,
        delegatedBy: String? = nil,
        botId: String? = nil,
        botName: String? = nil,
        subagentType: String? = nil,
        subagentDescription: String? = nil,
        arguments: JSONValue? = nil
    ) {
        self.toolName = toolName
        self.rawToolName = rawToolName
        self.serverSlug = serverSlug
        self.serverId = serverId
        self.serverName = serverName
        self.toolCallId = toolCallId
        self.reason = reason
        self.driftReason = driftReason
        self.destructiveHint = destructiveHint
        self.delegatedBy = delegatedBy
        self.botId = botId
        self.botName = botName
        self.subagentType = subagentType
        self.subagentDescription = subagentDescription
        self.arguments = arguments
    }

    private static let metadataKeys: Set<String> = [
        "id",
        "requestId",
        "runId",
        "toolCallId",
        "childToolCallId",
        "toolName",
        "rawToolName",
        "serverSlug",
        "serverId",
        "serverName",
        "reason",
        "driftReason",
        "observedHash",
        "observedReadOnlyHint",
        "newDescription",
        "previousDescription",
        "readOnlyHint",
        "destructiveHint",
        "openWorldHint",
        "delegatedBy",
        "botId",
        "botName",
        "subagentType",
        "subagentDescription",
    ]

    public static func parse(from request: PendingRunRequest) -> PermissionRequestPayload {
        let toolName = nonEmpty(request.toolName)
            ?? nonEmpty(request.payload["toolName"]?.stringValue)
            ?? "tool"
        let rawToolName = nonEmpty(request.payload["rawToolName"]?.stringValue)
        let serverSlug = nonEmpty(request.payload["serverSlug"]?.stringValue)
        let serverId = nonEmpty(request.payload["serverId"]?.stringValue)
        let serverName = nonEmpty(request.payload["serverName"]?.stringValue)
        let toolCallId = nonEmpty(request.toolCallId)
            ?? nonEmpty(request.payload["toolCallId"]?.stringValue)
        let reason = nonEmpty(request.payload["reason"]?.stringValue)
        let driftReason = nonEmpty(request.payload["driftReason"]?.stringValue)
        let destructiveHint = request.payload["destructiveHint"]?.boolValue ?? false
        let delegatedBy = nonEmpty(request.payload["delegatedBy"]?.stringValue)
        let botId = nonEmpty(request.payload["botId"]?.stringValue)
        let botName = nonEmpty(request.payload["botName"]?.stringValue)
        let subagentType = nonEmpty(request.payload["subagentType"]?.stringValue)
        let subagentDescription = nonEmpty(request.payload["subagentDescription"]?.stringValue)

        let explicitArgs = request.payload["args"]
            ?? request.payload["arguments"]
            ?? request.payload["input"]

        let arguments: JSONValue?
        if let explicitArgs, explicitArgs != .null {
            arguments = explicitArgs
        } else {
            let remaining = request.payload.filter { !metadataKeys.contains($0.key) }
            arguments = remaining.isEmpty ? nil : .object(remaining)
        }

        return PermissionRequestPayload(
            toolName: toolName,
            rawToolName: rawToolName,
            serverSlug: serverSlug,
            serverId: serverId,
            serverName: serverName,
            toolCallId: toolCallId,
            reason: reason,
            driftReason: driftReason,
            destructiveHint: destructiveHint,
            delegatedBy: delegatedBy,
            botId: botId,
            botName: botName,
            subagentType: subagentType,
            subagentDescription: subagentDescription,
            arguments: arguments
        )
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return nil
        }
        return trimmed
    }
}

/// Pure scope-availability and sibling auto-approval rules for MCP `permission` cards.
public enum PermissionScopePolicy {
    /// Ordered trust scopes offered in the contextual approval menu (beyond the separate `Once` button).
    public static func menuScopes(
        payload: PermissionRequestPayload,
        isBotChat: Bool,
        isIncognito: Bool
    ) -> [PermissionApprovalScope] {
        if isIncognito {
            return [.chat]
        }
        if isBotChat {
            return [.bot, .server]
        }
        if payload.botId != nil {
            return [.bot, .chat, .server]
        }
        return [.chat, .server]
    }

    /// Primary scope label shown on the contextual approval menu button.
    public static func defaultMenuScope(
        payload: PermissionRequestPayload,
        isBotChat: Bool,
        isIncognito: Bool
    ) -> PermissionApprovalScope {
        menuScopes(payload: payload, isBotChat: isBotChat, isIncognito: isIncognito).first ?? .chat
    }

    /// Whether approving `approvedRequest` with `scope` also satisfies `sibling` on the same run.
    public static func shouldAutoApproveSibling(
        _ sibling: PendingRunRequest,
        afterApproving approvedRequest: PendingRunRequest,
        runId: String,
        scope: PermissionApprovalScope,
        activeChatBotId: String?,
        isIncognito: Bool = false
    ) -> Bool {
        guard scope != .once,
              sibling.id != approvedRequest.id,
              sibling.runId == runId,
              sibling.status == .pending,
              sibling.kind == .permission,
              approvedRequest.kind == .permission
        else {
            return false
        }
        let approvedPayload = PermissionRequestPayload.parse(from: approvedRequest)
        guard approvedPayload.isMcpToolApproval,
              let approvedServerId = approvedPayload.serverId,
              !approvedServerId.isEmpty
        else {
            return false
        }
        let siblingPayload = PermissionRequestPayload.parse(from: sibling)
        guard siblingPayload.isMcpToolApproval,
              siblingPayload.serverId == approvedServerId
        else {
            return false
        }
        if scope == .bot, !isIncognito {
            let normalizedChatBotId = activeChatBotId?.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackBotId = (normalizedChatBotId?.isEmpty == false) ? normalizedChatBotId : nil
            if let targetBotId = approvedPayload.botId ?? fallbackBotId {
                let siblingBotId = siblingPayload.botId ?? fallbackBotId
                return siblingBotId == targetBotId
            }
        }
        return true
    }
}

public extension PendingRunRequest {
    /// Builds a live `PendingRunRequest` from a `data-question` or `data-permission` SSE event
    /// so inline cards appear immediately before the post-stream `GET /chats/{id}` refresh.
    static func fromStreamDataEvent(
        _ event: StreamingDataEvent,
        fallbackRunId: String? = nil,
        createdAt: Date = Date()
    ) -> PendingRunRequest? {
        let kind: RunRequestKind
        switch event.type {
        case "data-question":
            kind = .question
        case "data-permission":
            kind = .permission
        default:
            return nil
        }

        let payloadDict = event.data.objectValue ?? [:]
        let requestId = payloadDict["requestId"]?.stringValue
            ?? payloadDict["id"]?.stringValue
            ?? event.id
        guard !requestId.isEmpty else { return nil }

        let runId = payloadDict["runId"]?.stringValue ?? fallbackRunId ?? ""
        let toolCallId = payloadDict["toolCallId"]?.stringValue
        let toolName = payloadDict["toolName"]?.stringValue

        return PendingRunRequest(
            id: requestId,
            runId: runId,
            kind: kind,
            status: .pending,
            toolCallId: toolCallId,
            toolName: toolName,
            payload: payloadDict,
            createdAt: createdAt
        )
    }

    func withStatus(
        _ newStatus: RunRequestStatus,
        answer newAnswer: [String: JSONValue]? = nil,
        answeredAt newAnsweredAt: Date? = nil
    ) -> PendingRunRequest {
        PendingRunRequest(
            id: id,
            runId: runId,
            kind: kind,
            status: newStatus,
            toolCallId: toolCallId,
            toolName: toolName,
            payload: payload,
            answer: newAnswer ?? answer,
            createdAt: createdAt,
            answeredAt: newAnsweredAt ?? answeredAt
        )
    }

    /// Raw `openui-lang` source when this request is an interactive `ui_prompt` request.
    var openUISource: String? {
        guard let raw = payload["ui"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        return raw
    }

    /// Optional plain-text prompt/title attached to an interactive `ui_prompt` request.
    var openUIPromptTitle: String? {
        guard let raw = (payload["prompt"]?.stringValue ?? payload["title"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty
        else {
            return nil
        }
        return raw
    }
}

/// Pure representation reconstructed from a server-stored answered `question` or `permission` request.
public struct ReconstructedRequestAnswer: Equatable, Hashable, Sendable {
    public struct Entry: Equatable, Hashable, Sendable {
        public let question: String
        public let answer: String

        public init(question: String, answer: String) {
            self.question = question
            self.answer = answer
        }
    }

    public let entries: [Entry]
    public let permissionDecision: PermissionDecision?
    public let repliedInChatText: String?

    public init(
        entries: [Entry] = [],
        permissionDecision: PermissionDecision? = nil,
        repliedInChatText: String? = nil
    ) {
        self.entries = entries
        self.permissionDecision = permissionDecision
        self.repliedInChatText = repliedInChatText
    }

    public static func parse(from request: PendingRunRequest) -> ReconstructedRequestAnswer? {
        guard request.openUISource == nil, let answer = request.answer else { return nil }
        switch request.kind {
        case .permission:
            if let rawDecision = answer["decision"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               let decision = PermissionDecision(rawValue: rawDecision)
            {
                return ReconstructedRequestAnswer(permissionDecision: decision)
            }
            if let approved = answer["approved"]?.boolValue {
                return ReconstructedRequestAnswer(permissionDecision: approved ? .allow : .deny)
            }
            return nil

        case .question:
            if answer["via"]?.stringValue == "message" {
                let text = answer["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return ReconstructedRequestAnswer(repliedInChatText: text)
            }
            let parsedPayload = QuestionRequestPayload.parse(from: request.payload)
            if let rawMatrix = answer["answers"]?.arrayValue {
                var entries: [Entry] = []
                for (index, row) in rawMatrix.enumerated() {
                    let values: [String]
                    if let arr = row.arrayValue {
                        values = arr
                            .compactMap { $0.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    } else if let single = row.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !single.isEmpty
                    {
                        values = [single]
                    } else {
                        values = []
                    }
                    let joined = values.joined(separator: ", ")
                    guard !joined.isEmpty else { continue }
                    let label = parsedPayload.questions.indices.contains(index)
                        ? (parsedPayload.questions[index].header ?? parsedPayload.questions[index].question)
                        : ""
                    entries.append(Entry(question: label, answer: joined))
                }
                if !entries.isEmpty {
                    return ReconstructedRequestAnswer(entries: entries)
                }
            }
            if let text = answer["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty
            {
                let label = parsedPayload.questions.first.map { $0.header ?? $0.question } ?? ""
                return ReconstructedRequestAnswer(entries: [Entry(question: label, answer: text)])
            }
            return nil

        case .unknown:
            return nil
        }
    }
}
