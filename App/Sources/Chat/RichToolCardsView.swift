import KorgiCore
import SwiftUI

// MARK: - Dedicated Cards Stack

struct AssistantDedicatedCardsView: View {
    let presentation: AssistantTurnPresentation
    var showInlineTodos: Bool = false
    var canInspectRuns: Bool = false
    var onInspectRun: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showInlineTodos && !presentation.inlineTodos.isEmpty {
                TodoListCardView(todos: presentation.inlineTodos)
            }

            ForEach(presentation.scheduledFollowUps) { followUp in
                ScheduledFollowUpCardView(card: followUp)
            }

            ForEach(presentation.subagents) { subagent in
                SubagentCardView(
                    card: subagent,
                    canInspectRun: canInspectRuns,
                    onInspectRun: onInspectRun
                )
            }

            ForEach(presentation.botCalls) { botCall in
                BotCallCardView(
                    card: botCall,
                    canInspectRun: canInspectRuns,
                    onInspectRun: onInspectRun
                )
            }

            ForEach(presentation.httpFetches) { fetch in
                HttpFetchCardView(card: fetch)
            }

            ForEach(presentation.mcpTools) { mcp in
                McpToolCardView(card: mcp)
            }
        }
    }
}

// MARK: - Todo List Card (`data-todo` + `ChatDetail.todos`)

struct TodoListCardView: View {
    let todos: [TodoItem]

    @State private var isExpanded: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orderedTodos: [TodoItem] {
        todos.sorted {
            if $0.position != $1.position { return $0.position < $1.position }
            return $0.id < $1.id
        }
    }

    private var completedCount: Int {
        orderedTodos.filter { $0.status == .completed }.count
    }

    private var activeTotalCount: Int {
        orderedTodos.filter { $0.status != .cancelled }.count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checklist")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .accessibilityHidden(true)

                    Text(NSLocalizedString("chat.todo.card.title", comment: ""))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)

                    Text("\(completedCount)/\(max(activeTotalCount, completedCount))")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(
                            activeTotalCount > 0 && completedCount == activeTotalCount
                                ? Color.green
                                : KorgiTheme.textSecondary
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(KorgiTheme.surfaceSubtle, in: Capsule())

                    Spacer(minLength: 8)

                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.55))

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(orderedTodos) { item in
                        todoRow(item)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.todo.card")
    }

    private func todoRow(_ item: TodoItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            todoStatusGlyph(item.status)
                .padding(.top, 2)

            Text(item.content)
                .font(.footnote)
                .foregroundStyle(
                    item.status == .completed || item.status == .cancelled
                        ? KorgiTheme.textMuted
                        : KorgiTheme.textPrimary
                )
                .strikethrough(item.status == .cancelled || item.status == .completed)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            priorityBadge(item.priority)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            "\(GoalProgressBannerView.localizedTodoStatus(item.status)), \(ChatToolLocalizer.localizedTodoPriority(item.priority))"
        )
    }

    @ViewBuilder
    private func todoStatusGlyph(_ status: TodoStatus) -> some View {
        switch status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .inProgress:
            Image(systemName: "circle.inset.filled")
                .font(.caption)
                .foregroundStyle(KorgiTheme.primary)
        case .cancelled:
            Image(systemName: "xmark.circle")
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
        case .pending, .unknown:
            Image(systemName: "circle")
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
        }
    }

    private func priorityBadge(_ priority: TodoPriority) -> some View {
        let tint: Color = switch priority {
        case .high: .red
        case .medium: .orange
        case .low, .unknown: KorgiTheme.textMuted
        }
        return Text(ChatToolLocalizer.localizedTodoPriority(priority))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

// MARK: - Scheduled Follow-Up Card (`schedule_follow_up`)

struct ScheduledFollowUpCardView: View {
    let card: ScheduledFollowUpCardData

    @Environment(\.locale) private var locale

    private var formattedTimestamp: String? {
        if let date = card.scheduledForDate {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            formatter.timeZone = card.timezone.flatMap(TimeZone.init(identifier:)) ?? .current
            return formatter.string(from: date)
        }
        return card.scheduledForRaw
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "calendar.badge.clock")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(card.status == .error ? .red : KorgiTheme.primary)
                    .accessibilityHidden(true)

                Text(NSLocalizedString("chat.follow_up.card.title", comment: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(card.status == .error ? .red : KorgiTheme.primary)

                Spacer(minLength: 6)

                followUpStatusBadge
            }

            if !card.title.isEmpty {
                Text(card.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let formattedTimestamp, !formattedTimestamp.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "clock")
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .accessibilityHidden(true)

                    Text(formattedTimestamp)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)

                    if let tz = card.timezone, !tz.isEmpty {
                        Text(tz)
                            .font(.caption2.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    }
                }
            }

            if let errorMessage = card.errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    card.status == .error ? Color.red.opacity(0.35) : KorgiTheme.border.opacity(0.75),
                    lineWidth: 0.75
                )
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat.follow_up.card.\(card.id)")
    }

    @ViewBuilder
    private var followUpStatusBadge: some View {
        switch card.status {
        case .pending:
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
                Text(NSLocalizedString("chat.follow_up.status.scheduling", comment: ""))
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(KorgiTheme.textSecondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(KorgiTheme.surfaceSubtle, in: Capsule())
        case .complete:
            Text(NSLocalizedString("chat.follow_up.status.scheduled", comment: ""))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.green.opacity(0.14), in: Capsule())
        case .error:
            Text(NSLocalizedString("chat.tool.status.error", comment: ""))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.red)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(Color.red.opacity(0.14), in: Capsule())
        }
    }
}

// MARK: - HTTP Fetch Card (`generic_http_fetch`)

struct HttpFetchCardView: View {
    let card: HttpFetchCardData

    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded: Bool = false

    private var statusBadgeColor: Color {
        switch card.status {
        case .pending: KorgiTheme.textSecondary
        case .complete: .green
        case .error: .red
        }
    }

    private var statusSummaryText: String? {
        guard let code = card.statusCode, code > 0 else { return nil }
        if let text = card.statusText, !text.isEmpty {
            return "\(code) \(text)"
        }
        return "\(code)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard card.bodyPreview != nil else { return }
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "globe")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .accessibilityHidden(true)

                    Text(card.method)
                        .font(.caption2.monospaced().weight(.bold))
                        .foregroundStyle(KorgiTheme.primary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(KorgiTheme.primarySoft, in: Capsule())

                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.host ?? card.urlString)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)
                        if let path = card.pathSummary {
                            Text(path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 6)

                    if card.status == .pending {
                        ProgressView()
                            .controlSize(.mini)
                    } else if let statusSummaryText {
                        Text(statusSummaryText)
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(statusBadgeColor)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(statusBadgeColor.opacity(0.14), in: Capsule())
                    } else {
                        Image(systemName: card.status == .error ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(statusBadgeColor)
                    }

                    if card.bodyPreview != nil {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded, let bodyPreview = card.bodyPreview {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.5))

                VStack(alignment: .leading, spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(bodyPreview)
                            .font(.caption2.monospaced())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 180)
                    .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.55), lineWidth: 0.6)
                    )

                    if let url = card.url,
                       let scheme = url.scheme?.lowercased(),
                       scheme == "http" || scheme == "https"
                    {
                        Button {
                            openURL(url)
                        } label: {
                            Label(
                                NSLocalizedString("chat.sources.open_link", comment: ""),
                                systemImage: "arrow.up.right"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    card.status == .error ? Color.red.opacity(0.35) : KorgiTheme.border.opacity(0.75),
                    lineWidth: 0.75
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.http_fetch.card.\(card.id)")
    }
}

// MARK: - Generic MCP Tool Card (`mcp__<slug>__<tool>`)

struct McpToolCardView: View {
    let card: McpToolCardData

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isExpanded: Bool = false

    private var hasExpandableResult: Bool {
        card.resultPreview != nil || !card.input.isEffectivelyEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                guard hasExpandableResult else { return }
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "wrench.and.screwdriver")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .accessibilityHidden(true)

                    Text(card.serverSlug)
                        .font(.caption2.monospaced().weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(KorgiTheme.primarySoft, in: Capsule())

                    Text(card.toolName)
                        .font(.caption.monospaced().weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 6)

                    switch card.status {
                    case .pending:
                        ProgressView().controlSize(.mini)
                    case .complete:
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    case .error:
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }

                    if hasExpandableResult {
                        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded && hasExpandableResult {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.5))

                VStack(alignment: .leading, spacing: 8) {
                    if !card.input.isEffectivelyEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(NSLocalizedString("chat.tool.input", comment: ""))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textMuted)
                            ScrollView(.horizontal, showsIndicators: false) {
                                Text(card.input.prettyPrintedString)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                            }
                            .frame(maxHeight: 140)
                            .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }

                    if let preview = card.resultPreview {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(NSLocalizedString("chat.tool.output", comment: ""))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textMuted)
                            ScrollView {
                                Text(preview)
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(KorgiTheme.textPrimary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                            }
                            .frame(maxHeight: 200)
                            .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                    }
                }
                .padding(10)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    card.status == .error ? Color.red.opacity(0.35) : KorgiTheme.border.opacity(0.75),
                    lineWidth: 0.75
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.mcp.card.\(card.id)")
    }
}

// MARK: - Sub-Agent Card (`data-subagent` + `task`)

struct SubagentCardView: View {
    let card: SubagentCardData
    var canInspectRun: Bool = false
    var onInspectRun: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnswerExpanded: Bool = false

    private var statusTint: Color {
        switch card.status {
        case .running: KorgiTheme.primary
        case .completed: .green
        case .needsInput, .interrupted: .orange
        case .aborted: KorgiTheme.textMuted
        case .failed: .red
        case .unknown: KorgiTheme.textSecondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: card.agentType.symbolName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 24, height: 24)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(ChatToolLocalizer.localizedSubagentType(card.agentType))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    if card.status.isRunning {
                        ProgressView().controlSize(.mini)
                    }
                    Text(ChatToolLocalizer.localizedChildStatus(card.status))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(statusTint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(statusTint.opacity(0.14), in: Capsule())
            }

            if !card.description.isEmpty {
                Text(card.description)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let stopReason = card.stopReason, stopReason.lowercased() != "end_turn" {
                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.caption2)
                    Text(ChatToolLocalizer.localizedStopReason(stopReason))
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.orange)
            }

            if let error = card.error, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if card.answer != nil || (canInspectRun && card.runId != nil && !card.status.isRunning) {
                HStack(spacing: 12) {
                    if card.answer != nil {
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                                isAnswerExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(
                                    isAnswerExpanded
                                        ? NSLocalizedString("chat.bot_call.hide_answer", comment: "")
                                        : NSLocalizedString("chat.bot_call.show_answer", comment: "")
                                )
                                .font(.caption.weight(.medium))
                                Image(systemName: isAnswerExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(KorgiTheme.primary)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    if canInspectRun, let runId = card.runId, !card.status.isRunning, let onInspectRun {
                        Button {
                            onInspectRun(runId)
                        } label: {
                            Label(
                                NSLocalizedString("chat.action.inspect_run", comment: ""),
                                systemImage: "gauge.with.dots.needle.33percent"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if isAnswerExpanded, let answer = card.answer {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.5))
                Text(answer)
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    card.status == .failed ? Color.red.opacity(0.35) : KorgiTheme.border.opacity(0.75),
                    lineWidth: 0.75
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.subagent.card.\(card.id)")
    }
}

// MARK: - Bot-to-Bot Consultation Card (`data-bot-call` + `ask_bot`)

struct BotCallCardView: View {
    let card: BotCallCardData
    var canInspectRun: Bool = false
    var onInspectRun: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnswerExpanded: Bool = false

    private var statusTint: Color {
        switch card.status {
        case .running: KorgiTheme.primary
        case .completed: .green
        case .needsInput, .interrupted: .orange
        case .aborted: KorgiTheme.textMuted
        case .failed: .red
        case .unknown: KorgiTheme.textSecondary
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Group {
                    if let avatar = card.botAvatar, !avatar.isEmpty {
                        Text(avatar)
                            .font(.subheadline)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                    }
                }
                .frame(width: 28, height: 28)
                .background(KorgiTheme.primarySoft, in: Circle())
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(
                        card.botName.isEmpty
                            ? NSLocalizedString("chat.bot_call.default_bot_name", comment: "")
                            : card.botName
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)

                    Text(NSLocalizedString("chat.bot_call.subtitle", comment: ""))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                }

                Spacer(minLength: 6)

                HStack(spacing: 4) {
                    if card.status.isRunning {
                        ProgressView().controlSize(.mini)
                    }
                    Text(ChatToolLocalizer.localizedChildStatus(card.status))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(statusTint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(statusTint.opacity(0.14), in: Capsule())
            }

            if !card.prompt.isEmpty {
                Text(card.prompt)
                    .font(.footnote)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(isAnswerExpanded ? nil : 3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }

            if let stopReason = card.stopReason, stopReason.lowercased() != "end_turn" {
                HStack(spacing: 5) {
                    Image(systemName: "info.circle")
                        .font(.caption2)
                    Text(ChatToolLocalizer.localizedStopReason(stopReason))
                        .font(.caption2.weight(.medium))
                }
                .foregroundStyle(.orange)
            }

            if let error = card.error, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if card.answer != nil || (canInspectRun && card.runId != nil && !card.status.isRunning) {
                HStack(spacing: 12) {
                    if card.answer != nil {
                        Button {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                                isAnswerExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Text(
                                    isAnswerExpanded
                                        ? NSLocalizedString("chat.bot_call.hide_answer", comment: "")
                                        : NSLocalizedString("chat.bot_call.show_answer", comment: "")
                                )
                                .font(.caption.weight(.medium))
                                Image(systemName: isAnswerExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2)
                            }
                            .foregroundStyle(KorgiTheme.primary)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer(minLength: 4)

                    if canInspectRun, let runId = card.runId, !card.status.isRunning, let onInspectRun {
                        Button {
                            onInspectRun(runId)
                        } label: {
                            Label(
                                NSLocalizedString("chat.action.inspect_run", comment: ""),
                                systemImage: "gauge.with.dots.needle.33percent"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if isAnswerExpanded, let answer = card.answer {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.5))
                Text(answer)
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(
                    card.status == .failed ? Color.red.opacity(0.35) : KorgiTheme.border.opacity(0.75),
                    lineWidth: 0.75
                )
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.bot_call.card.\(card.id)")
    }
}

// MARK: - Sources Citations Strip & Sheet

struct SourcesButtonStrip: View {
    let sources: [SourceCitation]
    let onTap: () -> Void

    private var labelText: String {
        if sources.count == 1 {
            return NSLocalizedString("chat.sources.count_one", comment: "")
        }
        return String(format: NSLocalizedString("chat.sources.count_many", comment: ""), sources.count)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 6) {
                Image(systemName: "link")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .accessibilityHidden(true)

                Text(labelText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)

                let previewHosts = Array(Set(sources.map(\.host))).sorted().prefix(2)
                if !previewHosts.isEmpty {
                    Text(previewHosts.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                }

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(KorgiTheme.surfaceSubtle, in: Capsule())
            .overlay(
                Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("chat.sources.button")
    }
}

struct SourcesSheetView: View {
    let sources: [SourceCitation]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                ForEach(sources) { source in
                    Button {
                        openURL(source.url)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(source.host)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.primary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(KorgiTheme.primarySoft, in: Capsule())

                                Spacer(minLength: 4)

                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }

                            Text(source.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .multilineTextAlignment(.leading)

                            if let snippet = source.snippet, !snippet.isEmpty {
                                Text(snippet)
                                    .font(.caption)
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }

                            Text(source.url.absoluteString)
                                .font(.caption2.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(NSLocalizedString("chat.sources.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("common.close", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
