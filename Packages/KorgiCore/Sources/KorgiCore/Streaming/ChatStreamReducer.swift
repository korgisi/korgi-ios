import Foundation

public struct StreamingTextBlock: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public var text: String
    public var isClosed: Bool

    public init(id: String, text: String = "", isClosed: Bool = false) {
        self.id = id
        self.text = text
        self.isClosed = isClosed
    }
}

public struct StreamingToolCall: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { toolCallId }
    public let toolCallId: String
    public var toolName: String
    public var input: JSONValue
    public var output: JSONValue?

    public var isCompleted: Bool { output != nil }

    public init(
        toolCallId: String,
        toolName: String,
        input: JSONValue = .object([:]),
        output: JSONValue? = nil
    ) {
        self.toolCallId = toolCallId
        self.toolName = toolName
        self.input = input
        self.output = output
    }
}

public struct StreamingDataEvent: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    public let type: String
    public var data: JSONValue

    public init(id: String, type: String, data: JSONValue) {
        self.id = id
        self.type = type
        self.data = data
    }
}

public enum StreamingSegment: Equatable, Hashable, Sendable, Identifiable {
    case text(StreamingTextBlock)
    case reasoning(StreamingTextBlock)
    case toolCall(StreamingToolCall)
    case dataEvent(StreamingDataEvent)

    public var id: String {
        switch self {
        case .text(let block): "text:\(block.id)"
        case .reasoning(let block): "reasoning:\(block.id)"
        case .toolCall(let call): "tool:\(call.toolCallId)"
        case .dataEvent(let event): "data:\(event.type):\(event.id)"
        }
    }
}

public struct StreamingTurnState: Equatable, Hashable, Sendable {
    public var messageId: String
    public var runId: String?
    public var segments: [StreamingSegment]
    public var runStatus: RunStatus?
    public var stopReason: String?
    public var isCompacting: Bool
    public var compactionNoticeVisible: Bool
    public var queuedMessages: [QueuedMessage]
    public var pendingFollowUps: [PendingFollowUp]
    public var cancelledFollowUpIds: Set<String>
    public var hasReceivedFollowUpEvent: Bool
    public var todos: [TodoItem]
    public var hasReceivedTodos: Bool
    public var activeGoal: GoalDetail?
    public var pendingQuestions: [StreamingDataEvent]
    public var pendingPermissions: [StreamingDataEvent]
    public var speakingBotName: String?
    public var speakingBotAvatar: String?
    public var finishReason: String?
    public var isFinished: Bool
    public var errorMessage: String?

    public init(
        messageId: String = "streaming-assistant",
        runId: String? = nil,
        segments: [StreamingSegment] = [],
        runStatus: RunStatus? = .running,
        stopReason: String? = nil,
        isCompacting: Bool = false,
        compactionNoticeVisible: Bool = false,
        queuedMessages: [QueuedMessage] = [],
        pendingFollowUps: [PendingFollowUp] = [],
        cancelledFollowUpIds: Set<String> = [],
        hasReceivedFollowUpEvent: Bool = false,
        todos: [TodoItem] = [],
        hasReceivedTodos: Bool = false,
        activeGoal: GoalDetail? = nil,
        pendingQuestions: [StreamingDataEvent] = [],
        pendingPermissions: [StreamingDataEvent] = [],
        speakingBotName: String? = nil,
        speakingBotAvatar: String? = nil,
        finishReason: String? = nil,
        isFinished: Bool = false,
        errorMessage: String? = nil
    ) {
        self.messageId = messageId
        self.runId = runId
        self.segments = segments
        self.runStatus = runStatus
        self.stopReason = stopReason
        self.isCompacting = isCompacting
        self.compactionNoticeVisible = compactionNoticeVisible
        self.queuedMessages = queuedMessages
        self.pendingFollowUps = pendingFollowUps
        self.cancelledFollowUpIds = cancelledFollowUpIds
        self.hasReceivedFollowUpEvent = hasReceivedFollowUpEvent
        self.todos = todos
        self.hasReceivedTodos = hasReceivedTodos
        self.activeGoal = activeGoal
        self.pendingQuestions = pendingQuestions
        self.pendingPermissions = pendingPermissions
        self.speakingBotName = speakingBotName
        self.speakingBotAvatar = speakingBotAvatar
        self.finishReason = finishReason
        self.isFinished = isFinished
        self.errorMessage = errorMessage
    }

    public var combinedText: String {
        segments.compactMap { segment -> String? in
            if case .text(let block) = segment, !block.text.isEmpty { return block.text }
            return nil
        }.joined(separator: "\n\n")
    }

    public var combinedReasoning: String {
        segments.compactMap { segment in
            if case .reasoning(let block) = segment { return block.text }
            return nil
        }.joined()
    }

    public var toolCalls: [StreamingToolCall] {
        segments.compactMap { segment in
            if case .toolCall(let call) = segment { return call }
            return nil
        }
    }

    public var fileAttachments: [ChatFileAttachment] {
        var result: [ChatFileAttachment] = []
        var indexByStorageKey: [String: Int] = [:]

        for (offset, segment) in segments.enumerated() {
            guard case .dataEvent(let event) = segment, event.type == "data-file" else { continue }
            let attachment = ChatFileAttachment.fromDataFile(
                id: event.id,
                data: event.data,
                fallbackId: "stream-file-\(offset)"
            )
            if let key = attachment.storageKey, let existingIndex = indexByStorageKey[key] {
                if attachment.status == .done || result[existingIndex].status != .done {
                    result[existingIndex] = attachment
                }
            } else {
                if let key = attachment.storageKey {
                    indexByStorageKey[key] = result.count
                }
                result.append(attachment)
            }
        }

        return result
    }

    /// Returns the latest version number streamed for a given `artifactId`, if present.
    public func latestStreamedArtifactVersion(for artifactId: String) -> Int? {
        var latest: Int?
        for segment in segments {
            guard case .dataEvent(let event) = segment, event.type == "data-artifact" else { continue }
            guard let card = InlineArtifactCardData.from(dataPartId: event.id, data: event.data),
                  card.artifactId == artifactId
            else {
                continue
            }
            if let current = latest {
                latest = max(current, card.version)
            } else {
                latest = card.version
            }
        }
        return latest
    }
}

/// Pure, deterministic reducer folding AI SDK UI stream chunks into `StreamingTurnState`.
public enum ChatStreamReducer {
    public static func reduce(_ state: inout StreamingTurnState, chunk: StreamChunk) {
        switch chunk {
        case .start(let messageId):
            if let messageId, !messageId.isEmpty {
                state.messageId = messageId
            }

        case .textStart(let id):
            ensureTextSegment(&state, id: id)

        case .textDelta(let id, let delta):
            guard !delta.isEmpty else { return }
            let index = ensureTextSegment(&state, id: id)
            if case .text(var block) = state.segments[index] {
                block.text += delta
                state.segments[index] = .text(block)
            }

        case .textEnd(let id):
            if let index = findTextSegment(state, id: id),
               case .text(var block) = state.segments[index]
            {
                block.isClosed = true
                state.segments[index] = .text(block)
            }

        case .reasoningStart(let id):
            ensureReasoningSegment(&state, id: id)

        case .reasoningDelta(let id, let delta):
            guard !delta.isEmpty else { return }
            let index = ensureReasoningSegment(&state, id: id)
            if case .reasoning(var block) = state.segments[index] {
                block.text += delta
                state.segments[index] = .reasoning(block)
            }

        case .reasoningEnd(let id):
            if let index = findReasoningSegment(state, id: id),
               case .reasoning(var block) = state.segments[index]
            {
                block.isClosed = true
                state.segments[index] = .reasoning(block)
            }

        case .toolInputAvailable(let callId, let toolName, let input):
            if let index = findToolSegment(state, callId: callId),
               case .toolCall(var call) = state.segments[index]
            {
                call.toolName = toolName
                call.input = input
                state.segments[index] = .toolCall(call)
            } else {
                state.segments.append(
                    .toolCall(StreamingToolCall(toolCallId: callId, toolName: toolName, input: input))
                )
            }

        case .toolOutputAvailable(let callId, let output):
            if let index = findToolSegment(state, callId: callId),
               case .toolCall(var call) = state.segments[index]
            {
                call.output = output
                state.segments[index] = .toolCall(call)
            } else {
                state.segments.append(
                    .toolCall(StreamingToolCall(toolCallId: callId, toolName: "tool", output: output))
                )
            }

        case .data(let type, let id, let data):
            reduceDataChunk(&state, type: type, id: id, data: data)

        case .finish(let reason):
            state.finishReason = reason
            state.isFinished = true
            if state.runStatus == .running || state.runStatus == nil {
                switch reason {
                case "aborted": state.runStatus = .aborted
                case "interrupted": state.runStatus = .interrupted
                case "error": state.runStatus = .failed
                case "waiting_input": state.runStatus = .waitingInput
                default: state.runStatus = .completed
                }
            }

        case .error(let message):
            state.errorMessage = message
            state.runStatus = .failed

        case .unknown:
            break
        }
    }

    private static func reduceDataChunk(
        _ state: inout StreamingTurnState,
        type: String,
        id: String?,
        data: JSONValue
    ) {
        switch type {
        case "data-run-status":
            if let runId = data["runId"]?.stringValue {
                state.runId = runId
            }
            if let rawStatus = data["status"]?.stringValue {
                state.runStatus = RunStatus(rawValue: rawStatus)
            }
            if let stopReason = data["stopReason"]?.stringValue {
                state.stopReason = stopReason
            }

        case "data-compaction":
            let status = data["status"]?.stringValue ?? ""
            if status == "start" {
                state.isCompacting = true
            } else if status == "end" {
                state.isCompacting = false
                state.compactionNoticeVisible = true
            } else if status == "error" {
                state.isCompacting = false
            }

        case "data-queued-message":
            reduceQueuedMessage(&state, id: id, data: data)

        case "data-follow-up":
            reduceFollowUp(&state, id: id, data: data)

        case "data-todo":
            if let itemsValue = data["todos"] ?? data["items"],
               let encoded = try? KorgiCoding.makeEncoder().encode(itemsValue),
               let decoded = try? KorgiCoding.makeDecoder().decode([TodoItem].self, from: encoded)
            {
                state.todos = decoded
                state.hasReceivedTodos = true
            }
            let todoCandidates: [String?] = [
                id,
                data["id"]?.stringValue,
                data["chatId"]?.stringValue.map { "todo:\($0)" },
            ]
            let todoId = todoCandidates.compactMap { $0 }.first ?? "todo"
            upsertDataSegment(&state, type: type, id: todoId, data: data)

        case "data-step":
            reduceStepMarker(&state, id: id, data: data)

        case "data-subagent":
            let subagentCandidates: [String?] = [
                id,
                data["runId"]?.stringValue,
                data["run_id"]?.stringValue,
                data["id"]?.stringValue,
            ]
            let eventId = subagentCandidates.compactMap { $0 }.first(where: { !$0.isEmpty })
                ?? "__synthetic_subagent_\(state.segments.count)"
            upsertDataSegment(&state, type: type, id: eventId, data: data)

        case "data-goal":
            if let parsedGoal = GoalDetail.fromStreamData(data) {
                state.activeGoal = parsedGoal
            }
            let eventId = id ?? data["id"]?.stringValue ?? data["goalId"]?.stringValue ?? "goal"
            upsertDataSegment(&state, type: type, id: eventId, data: data)

        case "data-question":
            let event = StreamingDataEvent(id: id ?? data["requestId"]?.stringValue ?? UUID().uuidString, type: type, data: data)
            upsertPending(&state.pendingQuestions, event: event)
            upsertDataSegment(&state, type: type, id: event.id, data: data)

        case "data-permission":
            let event = StreamingDataEvent(id: id ?? data["requestId"]?.stringValue ?? UUID().uuidString, type: type, data: data)
            upsertPending(&state.pendingPermissions, event: event)
            upsertDataSegment(&state, type: type, id: event.id, data: data)

        case "data-bot-call":
            if let botName = data["botName"]?.stringValue, data["handoff"]?.boolValue == true {
                state.speakingBotName = botName
                state.speakingBotAvatar = data["botAvatar"]?.stringValue ?? data["avatarEmoji"]?.stringValue
            }
            let botCandidates: [String?] = [
                id,
                data["runId"]?.stringValue,
                data["run_id"]?.stringValue,
                data["id"]?.stringValue,
                data["callId"]?.stringValue,
            ]
            let eventId = botCandidates.compactMap { $0 }.first(where: { !$0.isEmpty })
                ?? "__synthetic_bot_call_\(state.segments.count)"
            upsertDataSegment(&state, type: type, id: eventId, data: data)

        case "data-artifact":
            let artifactId = data["artifactId"]?.stringValue ?? data["artifact_id"]?.stringValue
            let candidates: [String?] = [
                id,
                data["id"]?.stringValue,
                artifactId.map { "artifact:\($0)" },
            ]
            let eventId = candidates.compactMap { $0 }.first(where: { !$0.isEmpty })
                ?? "artifact-\(state.segments.count)"
            upsertDataSegment(&state, type: type, id: eventId, data: data)

        case "data-file":
            let candidates: [String?] = [
                id,
                data["id"]?.stringValue,
                data["fileId"]?.stringValue,
                data["key"]?.stringValue,
                data["s3Key"]?.stringValue,
                data["s3_path"]?.stringValue,
                data["filename"]?.stringValue,
            ]
            let eventId = candidates.compactMap { $0 }.first ?? "data-file-\(state.segments.count)"
            upsertDataSegment(&state, type: type, id: eventId, data: data)

        default:
            // Preserve `data-step`, `data-scheduled-trigger`, `data-subagent`,
            // `data-artifact`, `data-goal`, and any future `data-*` parts in-order.
            let eventId = id ?? data["id"]?.stringValue ?? "\(type)-\(state.segments.count)"
            upsertDataSegment(&state, type: type, id: eventId, data: data)
        }
    }

    private static func reduceQueuedMessage(
        _ state: inout StreamingTurnState,
        id: String?,
        data: JSONValue
    ) {
        guard let messageId = data["messageId"]?.stringValue ?? id else { return }
        let status = data["status"]?.stringValue ?? "queued"

        if status == "delivered" || status == "cancelled" {
            state.queuedMessages.removeAll { $0.id == messageId }
            return
        }

        let mode = QueueMode(rawValue: data["mode"]?.stringValue ?? "steer")
        let runId = data["runId"]?.stringValue ?? state.runId
        let chatId = data["chatId"]?.stringValue ?? ""
        var parts: [MessagePart] = []
        if let partsJSON = data["parts"],
           let encoded = try? KorgiCoding.makeEncoder().encode(partsJSON),
           let decoded = try? KorgiCoding.makeDecoder().decode([MessagePart].self, from: encoded)
        {
            parts = decoded
        }

        let item = QueuedMessage(
            id: messageId,
            chatId: chatId,
            runId: runId,
            mode: mode,
            parts: parts,
            createdAt: Date()
        )
        if let existing = state.queuedMessages.firstIndex(where: { $0.id == messageId }) {
            let preservedParts = parts.isEmpty ? state.queuedMessages[existing].parts : parts
            state.queuedMessages[existing] = QueuedMessage(
                id: item.id,
                chatId: item.chatId,
                runId: item.runId,
                mode: item.mode,
                parts: preservedParts,
                createdAt: state.queuedMessages[existing].createdAt
            )
        } else {
            state.queuedMessages.append(item)
        }
    }

    private static func reduceFollowUp(
        _ state: inout StreamingTurnState,
        id: String?,
        data: JSONValue
    ) {
        let action = data["action"]?.stringValue ?? ""
        let followUpJSON = data["followUp"] ?? data
        let jobId = followUpJSON["jobId"]?.stringValue
            ?? data["jobId"]?.stringValue
            ?? id?.replacingOccurrences(of: "follow-up:", with: "")
        guard let jobId, !jobId.isEmpty else { return }

        if action == "cancelled" {
            state.pendingFollowUps.removeAll { $0.jobId == jobId }
            state.cancelledFollowUpIds.insert(jobId)
            state.hasReceivedFollowUpEvent = true
            return
        }

        guard action == "created" else { return }
        guard let encoded = try? KorgiCoding.makeEncoder().encode(followUpJSON),
              let decoded = try? KorgiCoding.makeDecoder().decode(PendingFollowUp.self, from: encoded)
        else { return }

        state.cancelledFollowUpIds.remove(decoded.jobId)

        if let existing = state.pendingFollowUps.firstIndex(where: { $0.jobId == decoded.jobId }) {
            state.pendingFollowUps[existing] = decoded
        } else {
            state.pendingFollowUps.append(decoded)
        }
        state.pendingFollowUps.sort { lhs, rhs in
            if lhs.scheduledFor != rhs.scheduledFor {
                return lhs.scheduledFor < rhs.scheduledFor
            }
            return lhs.createdAt < rhs.createdAt
        }
        state.hasReceivedFollowUpEvent = true
    }

    private static func reduceStepMarker(
        _ state: inout StreamingTurnState,
        id: String?,
        data: JSONValue
    ) {
        if let explicitId = id ?? data["id"]?.stringValue, !explicitId.isEmpty {
            upsertDataSegment(&state, type: "data-step", id: explicitId, data: data)
            return
        }

        let stepName = data["step"]?.stringValue ?? "step"
        let rawIncoming = data["status"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let incomingStatus = (rawIncoming?.isEmpty == false ? rawIncoming! : "start").lowercased()

        // Match an open running step marker (normalized via WorkflowStepStatus so "start",
        // "running", "in_progress", and missing status all match presentation) and update it in place.
        if incomingStatus != "start",
           let openIndex = state.segments.lastIndex(where: { segment in
               guard case .dataEvent(let existing) = segment, existing.type == "data-step" else {
                   return false
               }
               let existingName = existing.data["step"]?.stringValue ?? "step"
               let rawExisting = existing.data["status"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
               let normalizedExisting = WorkflowStepStatus(
                   rawValue: (rawExisting?.isEmpty == false ? rawExisting! : "start")
               )
               return existingName == stepName && normalizedExisting == .running
           }),
           case .dataEvent(let existing) = state.segments[openIndex]
        {
            state.segments[openIndex] = .dataEvent(
                StreamingDataEvent(id: existing.id, type: "data-step", data: data)
            )
            return
        }

        let existingStepIds = Set(state.segments.compactMap { segment -> String? in
            guard case .dataEvent(let existing) = segment, existing.type == "data-step" else {
                return nil
            }
            return existing.id
        })
        var suffix = 0
        var generatedId = stepName
        while existingStepIds.contains(generatedId) {
            suffix += 1
            generatedId = "\(stepName)-\(suffix)"
        }
        upsertDataSegment(&state, type: "data-step", id: generatedId, data: data)
    }

    private static func upsertPending(_ list: inout [StreamingDataEvent], event: StreamingDataEvent) {
        if let idx = list.firstIndex(where: { $0.id == event.id }) {
            list[idx] = event
        } else {
            list.append(event)
        }
    }

    private static func upsertDataSegment(
        _ state: inout StreamingTurnState,
        type: String,
        id: String,
        data: JSONValue
    ) {
        let targetID = "data:\(type):\(id)"
        if let idx = state.segments.firstIndex(where: { $0.id == targetID }) {
            state.segments[idx] = .dataEvent(StreamingDataEvent(id: id, type: type, data: data))
        } else {
            state.segments.append(.dataEvent(StreamingDataEvent(id: id, type: type, data: data)))
        }
    }

    @discardableResult
    private static func ensureTextSegment(_ state: inout StreamingTurnState, id: String) -> Int {
        if let existing = findTextSegment(state, id: id) {
            return existing
        }
        state.segments.append(.text(StreamingTextBlock(id: id)))
        return state.segments.count - 1
    }

    private static func findTextSegment(_ state: StreamingTurnState, id: String) -> Int? {
        state.segments.firstIndex {
            if case .text(let block) = $0 { return block.id == id }
            return false
        }
    }

    @discardableResult
    private static func ensureReasoningSegment(_ state: inout StreamingTurnState, id: String) -> Int {
        if let existing = findReasoningSegment(state, id: id) {
            return existing
        }
        state.segments.append(.reasoning(StreamingTextBlock(id: id)))
        return state.segments.count - 1
    }

    private static func findReasoningSegment(_ state: StreamingTurnState, id: String) -> Int? {
        state.segments.firstIndex {
            if case .reasoning(let block) = $0 { return block.id == id }
            return false
        }
    }

    private static func findToolSegment(_ state: StreamingTurnState, callId: String) -> Int? {
        state.segments.firstIndex {
            if case .toolCall(let call) = $0 { return call.toolCallId == callId }
            return false
        }
    }
}
