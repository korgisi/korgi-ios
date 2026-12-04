import KorgiCore
import SwiftUI
import UIKit

/// Collapsible Chain of Thought displayed above assistant text.
///
/// Auto-expands while streaming ("Processing…"), auto-collapses when the turn finishes
/// ("Thought for N s" / "Done"), and renders workflow step markers (`data-step`),
/// streamed `reasoning` blocks, and expandable tool call rows with input/output JSON.
struct ChainOfThoughtView: View {
    let presentation: AssistantTurnPresentation
    let isStreaming: Bool
    var thoughtDurationSeconds: Int? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded: Bool
    @State private var expandedToolIds: Set<String> = []
    @State private var copiedBlockId: String?

    init(
        presentation: AssistantTurnPresentation,
        isStreaming: Bool,
        thoughtDurationSeconds: Int? = nil
    ) {
        self.presentation = presentation
        self.isStreaming = isStreaming
        self.thoughtDurationSeconds = thoughtDurationSeconds
        self._isExpanded = State(initialValue: isStreaming)
    }

    private var effectiveDurationSeconds: Int? {
        thoughtDurationSeconds ?? presentation.metadataDurationSeconds
    }

    private var headerTitle: String {
        if isStreaming {
            return NSLocalizedString("chat.cot.processing", comment: "")
        }
        if let seconds = effectiveDurationSeconds, seconds >= 1 {
            return String(format: NSLocalizedString("chat.cot.thought_for_seconds", comment: ""), seconds)
        }
        return NSLocalizedString("chat.cot.done", comment: "")
    }

    private var headerSummaryBadge: String? {
        let count = presentation.toolCalls.count
        guard count > 0 else { return nil }
        if count == 1 {
            return NSLocalizedString("chat.cot.tool_count_one", comment: "")
        }
        return String(format: NSLocalizedString("chat.cot.tool_count_many", comment: ""), count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    if isStreaming {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(KorgiTheme.primary)
                    } else {
                        Image(systemName: hasAnyError ? "exclamationmark.circle" : "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(hasAnyError ? .orange : KorgiTheme.primary)
                            .accessibilityHidden(true)
                    }

                    Text(headerTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)

                    if let badge = headerSummaryBadge {
                        Text(badge)
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.surface, in: Capsule())
                            .overlay(
                                Capsule().stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.5)
                            )
                    }

                    Spacer(minLength: 8)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headerTitle)
            .accessibilityValue(
                isExpanded
                    ? NSLocalizedString("a11y.reasoning.expanded", comment: "")
                    : NSLocalizedString("a11y.reasoning.collapsed", comment: "")
            )
            .accessibilityIdentifier("chat.cot.header")

            if isExpanded {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.55))

                VStack(alignment: .leading, spacing: 10) {
                    if !presentation.steps.isEmpty {
                        workflowStepsSection
                    }

                    if !presentation.reasoningBlocks.isEmpty {
                        reasoningSection
                    }

                    if !presentation.toolCalls.isEmpty {
                        toolCallsSection
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.7), lineWidth: 0.7)
        )
        .onChange(of: isStreaming) { wasStreaming, nowStreaming in
            if wasStreaming && !nowStreaming {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
                    isExpanded = false
                }
            } else if !wasStreaming && nowStreaming {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
                    isExpanded = true
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.cot.container")
    }

    private var hasAnyError: Bool {
        presentation.toolCalls.contains { $0.status == .error }
            || presentation.steps.contains { $0.status == .error }
    }

    // MARK: - Workflow Step Markers (`data-step`)

    private var workflowStepsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(presentation.steps) { step in
                HStack(spacing: 7) {
                    stepStatusIcon(step.status)
                    Text(ChatToolLocalizer.localizedStepName(step.step))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Spacer(minLength: 4)
                    Text(ChatToolLocalizer.localizedStepStatus(step.status))
                        .font(.caption2)
                        .foregroundStyle(stepStatusTint(step.status))
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder
    private func stepStatusIcon(_ status: WorkflowStepStatus) -> some View {
        switch status {
        case .running:
            ProgressView()
                .controlSize(.mini)
                .tint(KorgiTheme.primary)
        case .complete:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption2)
                .foregroundStyle(.green)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
        case .unknown:
            Image(systemName: "circle.fill")
                .font(.system(size: 6))
                .foregroundStyle(KorgiTheme.textMuted)
        }
    }

    private func stepStatusTint(_ status: WorkflowStepStatus) -> Color {
        switch status {
        case .running: KorgiTheme.primary
        case .complete: .green
        case .error: .red
        case .unknown: KorgiTheme.textMuted
        }
    }

    // MARK: - Streamed Reasoning Blocks

    private var reasoningSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(presentation.reasoningBlocks.enumerated()), id: \.offset) { _, block in
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(KorgiTheme.border)
                        .frame(width: 2.5)
                        .padding(.vertical, 2)

                    Text(block)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Tool Call Rows

    private var toolCallsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(presentation.toolCalls) { call in
                toolCallRow(call)
            }
        }
    }

    private func toolCallRow(_ call: ToolCallRecord) -> some View {
        let isOpen = expandedToolIds.contains(call.id)
        let hasPayload = call.prettyInputJSON != nil || call.prettyOutputJSON != nil

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                guard hasPayload else { return }
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                    if isOpen {
                        expandedToolIds.remove(call.id)
                    } else {
                        expandedToolIds.insert(call.id)
                    }
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: call.kind.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 16, alignment: .center)
                        .accessibilityHidden(true)

                    Text(ChatToolLocalizer.localizedToolName(for: call.kind))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    toolStatusBadge(call.status)

                    if hasPayload {
                        Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!hasPayload)
            .accessibilityElement(children: .combine)
            .accessibilityValue(ChatToolLocalizer.localizedToolStatus(call.status))

            if isOpen && hasPayload {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.5))

                VStack(alignment: .leading, spacing: 8) {
                    if let inputJSON = call.prettyInputJSON {
                        jsonInspectorBlock(
                            blockId: "\(call.id):in",
                            title: NSLocalizedString("chat.tool.input", comment: ""),
                            content: inputJSON
                        )
                    }

                    if let outputJSON = call.prettyOutputJSON {
                        jsonInspectorBlock(
                            blockId: "\(call.id):out",
                            title: NSLocalizedString("chat.tool.output", comment: ""),
                            content: outputJSON
                        )
                    }
                }
                .padding(10)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(
                    call.status == .error
                        ? Color.red.opacity(0.35)
                        : KorgiTheme.border.opacity(0.6),
                    lineWidth: 0.65
                )
        )
    }

    @ViewBuilder
    private func toolStatusBadge(_ status: ToolCallStatus) -> some View {
        switch status {
        case .pending:
            HStack(spacing: 4) {
                ProgressView()
                    .controlSize(.mini)
                Text(ChatToolLocalizer.localizedToolStatus(.pending))
                    .font(.caption2.weight(.medium))
            }
            .foregroundStyle(KorgiTheme.textSecondary)
        case .complete:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
                .accessibilityLabel(ChatToolLocalizer.localizedToolStatus(.complete))
        case .error:
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                Text(ChatToolLocalizer.localizedToolStatus(.error))
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(.red)
        }
    }

    private func jsonInspectorBlock(blockId: String, title: String, content: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                Spacer()
                Button {
                    UIPasteboard.general.string = content
                    copiedBlockId = blockId
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.5))
                        if copiedBlockId == blockId {
                            copiedBlockId = nil
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: copiedBlockId == blockId ? "checkmark" : "doc.on.doc")
                            .font(.caption2)
                        Text(
                            copiedBlockId == blockId
                                ? NSLocalizedString("chat.code.copied", comment: "")
                                : NSLocalizedString("chat.code.copy", comment: "")
                        )
                        .font(.caption2.weight(.medium))
                    }
                    .foregroundStyle(copiedBlockId == blockId ? .green : KorgiTheme.textMuted)
                }
                .buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                Text(content)
                    .font(.caption2.monospaced())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: 200)
            .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.55), lineWidth: 0.6)
            )
        }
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
