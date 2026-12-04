import Foundation
import KorgiCore
import SwiftUI

// MARK: - Live Single-Line Activity Status Ticker

struct LiveStatusUpdate: Equatable, Hashable, Sendable {
    let text: String

    /// Keyed by the visible text so identical consecutive states never re-trigger animation,
    /// while every distinct update pushes the previous line upward and fades in from below.
    var id: String { text }
}

/// Borderless, single-line status slot that animates live assistant updates upward:
/// each new update enters from the bottom (`opacity 0 -> 1`) and pushes the previous
/// line upward out of view.
struct LiveStatusTickerView: View {
    let status: LiveStatusUpdate

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 22

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
                .tint(KorgiTheme.textMuted)
                .accessibilityHidden(true)

            ZStack(alignment: .leading) {
                Text(status.text)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(status.id)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .asymmetric(
                                insertion: .move(edge: .bottom).combined(with: .opacity),
                                removal: .move(edge: .top).combined(with: .opacity)
                            )
                    )
            }
            .frame(maxWidth: .infinity, minHeight: lineHeight, maxHeight: lineHeight, alignment: .leading)
            .clipped()
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
            value: status.id
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.text)
        .accessibilityIdentifier("chat.live_status_ticker")
    }
}

// MARK: - Human-Readable Status Formatter (Plain Text Only, No JSON)

enum ChatStatusUpdateFormatter {
    static func resolve(
        from presentation: AssistantTurnPresentation,
        turn: StreamingTurnState
    ) -> LiveStatusUpdate? {
        guard !turn.isFinished, turn.errorMessage == nil else {
            return nil
        }

        if turn.isCompacting {
            return LiveStatusUpdate(text: NSLocalizedString("chat.compacting", comment: ""))
        }

        if let runningSubagent = presentation.subagents.last(where: { $0.status.isRunning }) {
            return LiveStatusUpdate(text: formatSubagentStatus(runningSubagent))
        }

        if let runningBotCall = presentation.botCalls.last(where: { $0.status.isRunning }) {
            return LiveStatusUpdate(text: formatBotCallStatus(runningBotCall))
        }

        if let pendingTool = presentation.toolCalls.last(where: { $0.status == .pending }) {
            return LiveStatusUpdate(text: formatToolCallStatus(pendingTool))
        }

        // Once final prose has started streaming and no tool/subagent/bot is actively running,
        // hide the status line so the response flows cleanly without a stuck banner.
        guard turn.combinedText.isEmpty else {
            return nil
        }

        if case .reasoning = turn.segments.last {
            return LiveStatusUpdate(text: NSLocalizedString("chat.status.thinking", comment: ""))
        }

        if let runningStep = presentation.steps.last(where: { $0.status == .running }) {
            return LiveStatusUpdate(text: formatStepStatus(runningStep.step))
        }

        if !presentation.reasoningBlocks.isEmpty {
            return LiveStatusUpdate(text: NSLocalizedString("chat.status.thinking", comment: ""))
        }

        return LiveStatusUpdate(text: NSLocalizedString("chat.status.processing", comment: ""))
    }

    static func formatSubagentStatus(_ card: SubagentCardData) -> String {
        if let desc = cleanSingleLine(card.description) {
            return desc
        }
        switch card.agentType {
        case .research:
            return NSLocalizedString("chat.status.researching", comment: "")
        case .analyst:
            return NSLocalizedString("chat.status.analyzing", comment: "")
        case .general, .unknown:
            return NSLocalizedString("chat.status.running_task", comment: "")
        }
    }

    static func formatBotCallStatus(_ card: BotCallCardData) -> String {
        if let name = cleanSingleLine(card.botName) {
            return String(format: NSLocalizedString("chat.status.asking_bot", comment: ""), name)
        }
        return NSLocalizedString("chat.status.consulting_bot", comment: "")
    }

    static func formatToolCallStatus(_ call: ToolCallRecord) -> String {
        switch call.kind {
        case .httpFetch:
            if let rawURL = call.input["url"]?.stringValue,
               let host = cleanHost(from: rawURL)
            {
                return String(format: NSLocalizedString("chat.status.fetching_host", comment: ""), host)
            }
            return NSLocalizedString("chat.status.fetching_web", comment: "")

        case .task:
            if let desc = cleanSingleLine(call.input["description"]?.stringValue) {
                return desc
            }
            let rawType = call.input["agent_type"]?.stringValue ?? call.input["agentType"]?.stringValue ?? "general"
            switch SubagentKind(rawValue: rawType) {
            case .research:
                return NSLocalizedString("chat.status.researching", comment: "")
            case .analyst:
                return NSLocalizedString("chat.status.analyzing", comment: "")
            case .general, .unknown:
                return NSLocalizedString("chat.status.running_task", comment: "")
            }

        case .askBot:
            if let name = cleanSingleLine(call.input["bot_name"]?.stringValue ?? call.input["botName"]?.stringValue) {
                return String(format: NSLocalizedString("chat.status.asking_bot", comment: ""), name)
            }
            return NSLocalizedString("chat.status.consulting_bot", comment: "")

        case .handOffToBot:
            if let name = cleanSingleLine(call.input["bot_name"]?.stringValue ?? call.input["botName"]?.stringValue) {
                return String(format: NSLocalizedString("chat.status.handing_off_bot", comment: ""), name)
            }
            return NSLocalizedString("chat.status.consulting_bot", comment: "")

        case .question, .askParent:
            return NSLocalizedString("chat.status.asking_question", comment: "")

        case .memory:
            return NSLocalizedString("chat.status.checking_memory", comment: "")

        case .searchChats:
            if let query = extractSearchQuery(from: call.input) {
                return String(format: NSLocalizedString("chat.status.searching_query", comment: ""), query)
            }
            return NSLocalizedString("chat.status.searching_chats", comment: "")

        case .todoWrite, .todoRead:
            return NSLocalizedString("chat.status.updating_plan", comment: "")

        case .scheduleFollowUp:
            return NSLocalizedString("chat.status.scheduling_follow_up", comment: "")

        case .retrieveAttachment:
            return NSLocalizedString("chat.status.reading_attachment", comment: "")

        case .calculate:
            return NSLocalizedString("chat.status.calculating", comment: "")

        case .currentDatetime:
            return NSLocalizedString("chat.status.checking_time", comment: "")

        case .listBots:
            return NSLocalizedString("chat.status.checking_bots", comment: "")

        case .goalComplete:
            return NSLocalizedString("chat.status.completing_goal", comment: "")

        case .mcp(let parsed):
            return formatMcpOrCustomToolStatus(
                toolName: parsed.toolName,
                input: call.input
            )

        case .unknown(let raw):
            return formatMcpOrCustomToolStatus(
                toolName: raw,
                input: call.input
            )
        }
    }

    private static func formatMcpOrCustomToolStatus(toolName: String, input: JSONValue) -> String {
        let lower = toolName.lowercased()

        if lower.contains("skill") {
            return NSLocalizedString("chat.status.fetching_skills", comment: "")
        }

        if let query = extractSearchQuery(from: input),
           lower.contains("search") || lower.contains("find") || lower.contains("query")
        {
            return String(format: NSLocalizedString("chat.status.searching_query", comment: ""), query)
        }

        if let rawURL = input["url"]?.stringValue,
           let host = cleanHost(from: rawURL),
           lower.contains("fetch") || lower.contains("extract") || lower.contains("scrape") || lower.contains("read") || lower.contains("get")
        {
            return String(format: NSLocalizedString("chat.status.fetching_host", comment: ""), host)
        }

        if lower.contains("search") {
            return NSLocalizedString("chat.status.searching", comment: "")
        }

        if lower.contains("fetch") || lower.contains("extract") || lower.contains("scrape") {
            return NSLocalizedString("chat.status.fetching_web", comment: "")
        }

        let readable = toolName
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let first = readable.first else {
            return NSLocalizedString("chat.status.processing", comment: "")
        }
        return "\(String(first).uppercased())\(readable.dropFirst())…"
    }

    private static func formatStepStatus(_ step: String) -> String {
        switch step.lowercased() {
        case "plan", "planning":
            return NSLocalizedString("chat.status.planning", comment: "")
        default:
            return NSLocalizedString("chat.status.processing", comment: "")
        }
    }

    private static func extractSearchQuery(from input: JSONValue) -> String? {
        let keys = ["query", "q", "search_query", "searchQuery", "topic", "keywords"]
        for key in keys {
            if let value = cleanSingleLine(input[key]?.stringValue, maxLength: 48) {
                return value
            }
        }
        return nil
    }

    private static func cleanHost(from rawURL: String) -> String? {
        guard let url = URL(string: rawURL.trimmingCharacters(in: .whitespacesAndNewlines)),
              let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines),
              !host.isEmpty
        else {
            return nil
        }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    private static func cleanSingleLine(_ raw: String?, maxLength: Int = 72) -> String? {
        guard let raw else { return nil }
        let collapsed = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !collapsed.isEmpty, collapsed.first != "{", collapsed.first != "[" else {
            return nil
        }
        if collapsed.count <= maxLength {
            return collapsed
        }
        return String(collapsed.prefix(maxLength - 1)) + "…"
    }
}

// MARK: - Localized Tool, Step & Status Formatting

enum ChatToolLocalizer {
    static func localizedToolName(for kind: ToolCallKind) -> String {
        switch kind {
        case .calculate:
            return NSLocalizedString("chat.tool.name.calculate", comment: "")
        case .currentDatetime:
            return NSLocalizedString("chat.tool.name.current_datetime", comment: "")
        case .httpFetch:
            return NSLocalizedString("chat.tool.name.http_fetch", comment: "")
        case .retrieveAttachment:
            return NSLocalizedString("chat.tool.name.retrieve_attachment", comment: "")
        case .question:
            return NSLocalizedString("chat.tool.name.question", comment: "")
        case .askParent:
            return NSLocalizedString("chat.tool.name.ask_parent", comment: "")
        case .scheduleFollowUp:
            return NSLocalizedString("chat.tool.name.schedule_follow_up", comment: "")
        case .memory:
            return NSLocalizedString("chat.tool.name.memory", comment: "")
        case .searchChats:
            return NSLocalizedString("chat.tool.name.search_chats", comment: "")
        case .todoWrite:
            return NSLocalizedString("chat.tool.name.todo_write", comment: "")
        case .todoRead:
            return NSLocalizedString("chat.tool.name.todo_read", comment: "")
        case .task:
            return NSLocalizedString("chat.tool.name.task", comment: "")
        case .listBots:
            return NSLocalizedString("chat.tool.name.list_bots", comment: "")
        case .askBot:
            return NSLocalizedString("chat.tool.name.ask_bot", comment: "")
        case .handOffToBot:
            return NSLocalizedString("chat.tool.name.hand_off_to_bot", comment: "")
        case .goalComplete:
            return NSLocalizedString("chat.tool.name.goal_complete", comment: "")
        case .mcp(let parsed):
            return "\(parsed.serverSlug) · \(parsed.toolName)"
        case .unknown(let raw):
            return raw.replacingOccurrences(of: "_", with: " ")
        }
    }

    static func localizedToolStatus(_ status: ToolCallStatus) -> String {
        switch status {
        case .pending:
            return NSLocalizedString("chat.tool.status.pending", comment: "")
        case .complete:
            return NSLocalizedString("chat.tool.status.complete", comment: "")
        case .error:
            return NSLocalizedString("chat.tool.status.error", comment: "")
        }
    }

    static func localizedStepName(_ step: String) -> String {
        switch step.lowercased() {
        case "chat":
            return NSLocalizedString("chat.step.chat", comment: "")
        case "plan", "planning":
            return NSLocalizedString("chat.step.planning", comment: "")
        case "tools", "tool":
            return NSLocalizedString("chat.step.tools", comment: "")
        default:
            return step.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedStepStatus(_ status: WorkflowStepStatus) -> String {
        switch status {
        case .running:
            return NSLocalizedString("chat.tool.status.pending", comment: "")
        case .complete:
            return NSLocalizedString("chat.tool.status.complete", comment: "")
        case .error:
            return NSLocalizedString("chat.tool.status.error", comment: "")
        case .unknown(let raw):
            return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedSubagentType(_ kind: SubagentKind) -> String {
        switch kind {
        case .general:
            return NSLocalizedString("chat.subagent.type.general", comment: "")
        case .research:
            return NSLocalizedString("chat.subagent.type.research", comment: "")
        case .analyst:
            return NSLocalizedString("chat.subagent.type.analyst", comment: "")
        case .unknown(let raw):
            return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedChildStatus(_ status: ChildCardStatus) -> String {
        switch status {
        case .running:
            return NSLocalizedString("chat.run.status.running", comment: "")
        case .completed:
            return NSLocalizedString("chat.run.status.completed", comment: "")
        case .needsInput:
            return NSLocalizedString("chat.run.status.waiting_input", comment: "")
        case .aborted:
            return NSLocalizedString("chat.run.status.aborted", comment: "")
        case .failed:
            return NSLocalizedString("chat.run.status.failed", comment: "")
        case .interrupted:
            return NSLocalizedString("chat.run.status.interrupted", comment: "")
        case .unknown(let raw):
            return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedStopReason(_ stopReason: String) -> String {
        switch stopReason.lowercased() {
        case "end_turn":
            return NSLocalizedString("chat.run.stop_reason.end_turn", comment: "")
        case "max_steps":
            return NSLocalizedString("chat.run.stop_reason.max_steps", comment: "")
        case "budget", "max_cost":
            return NSLocalizedString("chat.run.stop_reason.max_cost", comment: "")
        case "max_tokens":
            return NSLocalizedString("chat.run.stop_reason.max_tokens", comment: "")
        case "timeout":
            return NSLocalizedString("chat.run.stop_reason.timeout", comment: "")
        case "doom_loop":
            return NSLocalizedString("chat.run.stop_reason.doom_loop", comment: "")
        case "user_abort", "aborted":
            return NSLocalizedString("chat.run.stop_reason.user_abort", comment: "")
        case "tool_failures":
            return NSLocalizedString("chat.run.stop_reason.tool_failures", comment: "")
        case "error":
            return NSLocalizedString("chat.run.stop_reason.error", comment: "")
        default:
            return stopReason.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedTodoPriority(_ priority: TodoPriority) -> String {
        switch priority {
        case .high:
            return NSLocalizedString("todo.priority.high", comment: "")
        case .medium:
            return NSLocalizedString("todo.priority.medium", comment: "")
        case .low:
            return NSLocalizedString("todo.priority.low", comment: "")
        case .unknown(let raw):
            return raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}
