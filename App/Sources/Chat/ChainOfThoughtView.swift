import Foundation
import KorgiCore
import SwiftUI
import UIKit

// MARK: - Live Single-Line Activity Status Ticker

struct LiveStatusUpdate: Equatable, Hashable, Sendable {
    let text: String
    let isThinking: Bool
    let transitionKey: String

    init(
        text: String,
        isThinking: Bool = false,
        transitionKey: String? = nil
    ) {
        self.text = text
        self.isThinking = isThinking
        self.transitionKey = transitionKey ?? text
    }

    /// Keyed by a stable status identity so elapsed-second ticks and streaming preview
    /// deltas update smoothly in place without replaying the slide-up header transition.
    var id: String { transitionKey }
}

/// Borderless single-line status slot that animates live assistant updates upward:
/// each new update enters from the bottom (`opacity 0 -> 1`) and pushes the previous
/// line upward out of view. When active reasoning is streaming, its headline or rolling
/// snippet replaces the "Thinking…" label inline next to the elapsed counter and chevron.
/// Tapping opens the live activity sheet.
struct LiveStatusTickerView: View {
    let status: LiveStatusUpdate
    var elapsedStartDate: Date? = nil
    var fallbackElapsedSeconds: Int? = nil
    var onTap: (() -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .subheadline) private var lineHeight: CGFloat = 22
    @State private var hasAppeared = false

    var body: some View {
        Group {
            if let onTap {
                Button(action: onTap) {
                    tickerContent(showChevron: true)
                }
                .buttonStyle(.plain)
            } else {
                tickerContent(showChevron: false)
            }
        }
        .opacity(hasAppeared || reduceMotion ? 1 : 0)
        .onAppear {
            guard !hasAppeared else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                hasAppeared = true
            }
        }
        .animation(
            reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.88),
            value: status.id
        )
        .animation(
            reduceMotion ? nil : .easeOut(duration: 0.16),
            value: status.text
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: status.isThinking
        )
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: onTap != nil
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(status.text)
        .accessibilityIdentifier("chat.live_status_ticker")
    }

    private func tickerContent(showChevron: Bool) -> some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
                .tint(KorgiTheme.textMuted)
                .accessibilityHidden(true)

            HStack(spacing: 6) {
                ZStack(alignment: .leading) {
                    Text(status.text)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(reduceMotion ? .identity : .opacity)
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
                .frame(minHeight: lineHeight, maxHeight: lineHeight, alignment: .leading)
                .clipped()
                .layoutPriority(0)

                if status.isThinking {
                    elapsedLabelView
                        .transition(.opacity)
                        .layoutPriority(1)
                }

                if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(KorgiTheme.textMuted.opacity(0.75))
                        .accessibilityHidden(true)
                        .transition(.opacity)
                        .layoutPriority(1)
                }
            }

            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var elapsedLabelView: some View {
        if let startDate = elapsedStartDate {
            TimelineView(.periodic(from: startDate, by: 1.0)) { context in
                let seconds = Int(context.date.timeIntervalSince(startDate))
                if seconds >= 1 {
                    elapsedText(seconds: seconds)
                }
            }
        } else if let seconds = fallbackElapsedSeconds, seconds >= 1 {
            elapsedText(seconds: seconds)
        }
    }

    private func elapsedText(seconds: Int) -> some View {
        Text("\(seconds)s")
            .font(.subheadline)
            .monospacedDigit()
            .foregroundStyle(KorgiTheme.textMuted)
            .fixedSize(horizontal: true, vertical: false)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: seconds)
    }
}

// MARK: - Minimal Borderless Activity Summary Link

enum TurnActivitySummaryFormatter {
    static func label(
        for presentation: AssistantTurnPresentation,
        thoughtDurationSeconds: Int? = nil
    ) -> String {
        let effectiveDuration = thoughtDurationSeconds ?? presentation.metadataDurationSeconds
        let actionCount = max(
            presentation.toolCalls.count,
            presentation.botCalls.count
                + presentation.subagents.count
                + presentation.scheduledFollowUps.count
                + presentation.httpFetches.count
                + presentation.mcpTools.count
        )

        if let seconds = effectiveDuration, seconds >= 1 {
            let thoughtText = String(format: NSLocalizedString("chat.cot.thought_for_seconds", comment: ""), seconds)
            if actionCount > 0 {
                return "\(thoughtText) · \(localizedStepCount(actionCount))"
            }
            return thoughtText
        }

        if actionCount > 0 {
            return localizedStepCount(actionCount)
        }

        if !presentation.reasoningBlocks.isEmpty {
            return NSLocalizedString("chat.activity.thought", comment: "")
        }

        return NSLocalizedString("chat.activity.title", comment: "")
    }

    private static func localizedStepCount(_ count: Int) -> String {
        if count == 1 {
            return NSLocalizedString("chat.activity.step_one", comment: "")
        }
        return String(format: NSLocalizedString("chat.activity.step_many", comment: ""), count)
    }
}

/// Whisper-quiet borderless single-line link rendered above an assistant message whenever the
/// turn has inspectable reasoning, bot consultations, follow-ups, or tool results.
struct TurnActivitySummaryLink: View {
    let presentation: AssistantTurnPresentation
    var thoughtDurationSeconds: Int? = nil
    let onTap: () -> Void

    private var labelText: String {
        TurnActivitySummaryFormatter.label(
            for: presentation,
            thoughtDurationSeconds: thoughtDurationSeconds
        )
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                Text(labelText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .lineLimit(1)

                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(KorgiTheme.textMuted.opacity(0.75))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(labelText)
        .accessibilityIdentifier("chat.activity.summary_link")
    }
}

// MARK: - Turn Activity Details Sheet (Stored & Live)

struct LiveTurnActivitySheetView: View {
    @Bindable var viewModel: ChatViewModel
    @Bindable var controller: AppSessionController
    @State private var fallbackPresentation: AssistantTurnPresentation = AssistantTurnPresentation()
    @State private var fallbackRunId: String?

    private var activePresentation: AssistantTurnPresentation {
        if let turn = viewModel.streamingTurn {
            return AssistantTurnPresentation.from(streamingTurn: turn, knownBots: controller.cachedBots)
        }
        if let fallbackRunId,
           let stored = viewModel.storedMessages.last(where: { $0.role == .assistant && $0.runId == fallbackRunId })
        {
            return AssistantTurnPresentation.from(message: stored, knownBots: controller.cachedBots)
        }
        return fallbackPresentation
    }

    private var resolvedRunId: String? {
        viewModel.streamingTurn?.runId ?? fallbackRunId
    }

    private var isLive: Bool {
        viewModel.streamingTurn?.isFinished == false
    }

    var body: some View {
        TurnActivitySheetView(
            presentation: activePresentation,
            controller: controller,
            runId: resolvedRunId,
            canInspectRun: !isLive && !viewModel.isIncognito && !viewModel.isOffline,
            isStreaming: isLive
        )
        .onAppear {
            snapshotLiveTurn()
        }
        .onChange(of: viewModel.streamingTurn) { _, _ in
            snapshotLiveTurn()
        }
    }

    private func snapshotLiveTurn() {
        guard let turn = viewModel.streamingTurn else { return }
        fallbackPresentation = AssistantTurnPresentation.from(
            streamingTurn: turn,
            knownBots: controller.cachedBots
        )
        if let runId = turn.runId, !runId.isEmpty {
            fallbackRunId = runId
        }
    }
}

/// Native sheet displaying full turn activity — reasoning blocks, workflow steps, bot
/// consultation answers, sub-agent results, scheduled follow-ups, HTTP responses, MCP tools,
/// todos, and expandable tool payloads — without cluttering the conversation itself.
struct TurnActivitySheetView: View {
    let presentation: AssistantTurnPresentation
    var controller: AppSessionController? = nil
    var runId: String? = nil
    var canInspectRun: Bool = false
    var isStreaming: Bool = false

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @State private var copiedBlockId: String?

    var body: some View {
        NavigationStack {
            Group {
                if presentation.hasActivityDetails {
                    List {
                        if !presentation.reasoningBlocks.isEmpty {
                            reasoningSection
                        }

                        if !presentation.botCalls.isEmpty {
                            botCallsSection
                        }

                        if !presentation.subagents.isEmpty {
                            subagentsSection
                        }

                        if !presentation.scheduledFollowUps.isEmpty {
                            scheduledFollowUpsSection
                        }

                        if !presentation.httpFetches.isEmpty {
                            httpFetchesSection
                        }

                        if !presentation.mcpTools.isEmpty {
                            mcpToolsSection
                        }

                        if !presentation.otherToolCalls.isEmpty {
                            otherToolCallsSection
                        }

                        if !presentation.steps.isEmpty {
                            stepsSection
                        }

                        if !presentation.inlineTodos.isEmpty {
                            todosSection
                        }
                    }
                    .listStyle(.insetGrouped)
                } else {
                    VStack(spacing: 10) {
                        if isStreaming {
                            ProgressView()
                                .tint(KorgiTheme.primary)
                        }
                        Text(NSLocalizedString("chat.activity.empty", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(NSLocalizedString("chat.activity.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canInspectRun, let runId, !runId.isEmpty, let controller {
                    ToolbarItem(placement: .topBarLeading) {
                        NavigationLink {
                            RunInspectorDetailView(controller: controller, runId: runId)
                        } label: {
                            Image(systemName: "gauge.with.dots.needle.33percent")
                                .foregroundStyle(KorgiTheme.primary)
                        }
                        .accessibilityLabel(NSLocalizedString("chat.action.inspect_run", comment: ""))
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("common.close", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    // MARK: - Reasoning Section

    private var reasoningSection: some View {
        Section(NSLocalizedString("chat.activity.section.reasoning", comment: "")) {
            ForEach(Array(presentation.reasoningBlocks.enumerated()), id: \.offset) { _, block in
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(KorgiTheme.primary.opacity(0.45))
                        .frame(width: 2.5)
                        .padding(.vertical, 2)

                    Text(block)
                        .font(.footnote)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Bot Consultations Section

    private var botCallsSection: some View {
        Section(NSLocalizedString("chat.activity.section.bot_calls", comment: "")) {
            ForEach(presentation.botCalls) { card in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        BotAvatarCircle(avatar: card.botAvatar, size: 26)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(
                                card.botName.isEmpty
                                    ? NSLocalizedString("chat.bot_call.default_bot_name", comment: "")
                                    : card.botName
                            )
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)

                            Text(NSLocalizedString("chat.bot_call.subtitle", comment: ""))
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.textMuted)
                        }

                        Spacer(minLength: 6)

                        childStatusPill(card.status)
                    }

                    if !card.prompt.isEmpty {
                        Text(card.prompt)
                            .font(.footnote)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let answer = card.answer, !answer.isEmpty {
                        Divider()
                        Text(answer)
                            .font(.footnote)
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let stopReason = card.stopReason, stopReason.lowercased() != "end_turn" {
                        Label(
                            ChatToolLocalizer.localizedStopReason(stopReason),
                            systemImage: "info.circle"
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                    }

                    if let error = card.error, !error.isEmpty {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if canInspectRun,
                       let childRunId = card.runId,
                       !childRunId.isEmpty,
                       !card.status.isRunning,
                       let controller
                    {
                        NavigationLink {
                            RunInspectorDetailView(controller: controller, runId: childRunId)
                        } label: {
                            Label(
                                NSLocalizedString("chat.action.inspect_run", comment: ""),
                                systemImage: "gauge.with.dots.needle.33percent"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.primary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Sub-Agents Section

    private var subagentsSection: some View {
        Section(NSLocalizedString("chat.activity.section.subagents", comment: "")) {
            ForEach(presentation.subagents) { card in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: card.agentType.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .accessibilityHidden(true)

                        Text(ChatToolLocalizer.localizedSubagentType(card.agentType))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)

                        Spacer(minLength: 6)

                        childStatusPill(card.status)
                    }

                    if !card.description.isEmpty {
                        Text(card.description)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let answer = card.answer, !answer.isEmpty {
                        Divider()
                        Text(answer)
                            .font(.footnote)
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if let stopReason = card.stopReason, stopReason.lowercased() != "end_turn" {
                        Label(
                            ChatToolLocalizer.localizedStopReason(stopReason),
                            systemImage: "info.circle"
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.orange)
                    }

                    if let error = card.error, !error.isEmpty {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    if canInspectRun,
                       let childRunId = card.runId,
                       !childRunId.isEmpty,
                       !card.status.isRunning,
                       let controller
                    {
                        NavigationLink {
                            RunInspectorDetailView(controller: controller, runId: childRunId)
                        } label: {
                            Label(
                                NSLocalizedString("chat.action.inspect_run", comment: ""),
                                systemImage: "gauge.with.dots.needle.33percent"
                            )
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.primary)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Scheduled Follow-Ups Section

    private var scheduledFollowUpsSection: some View {
        Section(NSLocalizedString("chat.activity.section.follow_ups", comment: "")) {
            ForEach(presentation.scheduledFollowUps) { card in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .accessibilityHidden(true)

                        Text(
                            card.title.isEmpty
                                ? NSLocalizedString("chat.follow_up.card.title", comment: "")
                                : card.title
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)

                        Spacer(minLength: 6)

                        followUpStatusPill(card.status)
                    }

                    if let scheduleText = formattedFollowUpTime(card) {
                        HStack(spacing: 6) {
                            Text(scheduleText)
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textSecondary)
                            if let tz = card.timezone, !tz.isEmpty {
                                Text("(\(tz))")
                                    .font(.caption2)
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }
                        }
                    }

                    if let error = card.errorMessage, !error.isEmpty {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - HTTP Requests Section

    private var httpFetchesSection: some View {
        Section(NSLocalizedString("chat.activity.section.http", comment: "")) {
            ForEach(presentation.httpFetches) { card in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Text(card.method)
                            .font(.caption2.monospaced().weight(.bold))
                            .foregroundStyle(KorgiTheme.primary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.primarySoft, in: Capsule())

                        Text(card.host ?? card.urlString)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 6)

                        if let code = card.statusCode {
                            Text("\(code)")
                                .font(.caption2.monospacedDigit().weight(.semibold))
                                .foregroundStyle((200..<300).contains(code) ? Color.green : Color.red)
                        } else {
                            toolStatusIcon(card.status)
                        }
                    }

                    if let path = card.pathSummary, !path.isEmpty {
                        Text(path)
                            .font(.caption2.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    if let url = SafeURLPolicy.validated(card.url) {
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

                    if let bodyPreview = card.bodyPreview, !bodyPreview.isEmpty {
                        DisclosureGroup(NSLocalizedString("chat.tool.output", comment: "")) {
                            copyablePayloadBlock(
                                blockId: "http:\(card.id)",
                                title: NSLocalizedString("chat.tool.output", comment: ""),
                                content: bodyPreview
                            )
                        }
                        .font(.caption.weight(.medium))
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - MCP Tools Section

    private var mcpToolsSection: some View {
        Section(NSLocalizedString("chat.activity.section.mcp", comment: "")) {
            ForEach(presentation.mcpTools) { card in
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(card.toolName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)
                            Text(card.serverSlug)
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.textMuted)
                        }

                        Spacer(minLength: 6)

                        toolStatusIcon(card.status)
                    }

                    if !card.input.isEffectivelyEmpty || card.resultPreview != nil {
                        DisclosureGroup(NSLocalizedString("chat.tool.output", comment: "")) {
                            VStack(alignment: .leading, spacing: 8) {
                                if !card.input.isEffectivelyEmpty {
                                    copyablePayloadBlock(
                                        blockId: "mcp-in:\(card.id)",
                                        title: NSLocalizedString("chat.tool.input", comment: ""),
                                        content: card.input.prettyPrintedString
                                    )
                                }
                                if let preview = card.resultPreview {
                                    copyablePayloadBlock(
                                        blockId: "mcp-out:\(card.id)",
                                        title: NSLocalizedString("chat.tool.output", comment: ""),
                                        content: preview
                                    )
                                }
                            }
                            .padding(.top, 4)
                        }
                        .font(.caption.weight(.medium))
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Other Tool Calls Section

    private var otherToolCallsSection: some View {
        Section(NSLocalizedString("chat.activity.section.tools", comment: "")) {
            ForEach(presentation.otherToolCalls) { call in
                let hasPayload = call.prettyInputJSON != nil || call.prettyOutputJSON != nil
                if hasPayload {
                    DisclosureGroup {
                        VStack(alignment: .leading, spacing: 8) {
                            if let inputJSON = call.prettyInputJSON {
                                copyablePayloadBlock(
                                    blockId: "tool-in:\(call.id)",
                                    title: NSLocalizedString("chat.tool.input", comment: ""),
                                    content: inputJSON
                                )
                            }
                            if let outputJSON = call.prettyOutputJSON {
                                copyablePayloadBlock(
                                    blockId: "tool-out:\(call.id)",
                                    title: NSLocalizedString("chat.tool.output", comment: ""),
                                    content: outputJSON
                                )
                            }
                        }
                        .padding(.top, 4)
                    } label: {
                        toolHeaderRow(call)
                    }
                } else {
                    toolHeaderRow(call)
                }
            }
        }
    }

    // MARK: - Workflow Steps Section

    private var stepsSection: some View {
        Section(NSLocalizedString("chat.activity.section.steps", comment: "")) {
            ForEach(presentation.steps) { step in
                HStack(spacing: 8) {
                    stepStatusIcon(step.status)
                    Text(ChatToolLocalizer.localizedStepName(step.step))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer(minLength: 6)
                    Text(ChatToolLocalizer.localizedStepStatus(step.status))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textSecondary)
                }
            }
        }
    }

    // MARK: - Inline Todos Section

    private var todosSection: some View {
        Section(NSLocalizedString("chat.todo.card.title", comment: "")) {
            let ordered = presentation.inlineTodos.sorted {
                if $0.position != $1.position { return $0.position < $1.position }
                return $0.id < $1.id
            }
            ForEach(ordered) { item in
                HStack(alignment: .top, spacing: 8) {
                    todoGlyph(item.status)
                        .padding(.top, 2)
                    Text(item.content)
                        .font(.footnote)
                        .foregroundStyle(
                            item.status == .completed || item.status == .cancelled
                                ? KorgiTheme.textMuted
                                : KorgiTheme.textPrimary
                        )
                        .strikethrough(item.status == .completed || item.status == .cancelled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    // MARK: - Sheet Helpers

    private func toolHeaderRow(_ call: ToolCallRecord) -> some View {
        HStack(spacing: 8) {
            Image(systemName: call.kind.symbolName)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.textSecondary)
                .frame(width: 16)
                .accessibilityHidden(true)

            Text(ChatToolLocalizer.localizedToolName(for: call.kind))
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)

            Spacer(minLength: 6)

            toolStatusIcon(call.status)
        }
    }

    private func childStatusPill(_ status: ChildCardStatus) -> some View {
        let tint: Color = switch status {
        case .running: KorgiTheme.primary
        case .completed: .green
        case .needsInput, .interrupted: .orange
        case .aborted: KorgiTheme.textMuted
        case .failed: .red
        case .unknown: KorgiTheme.textSecondary
        }
        return HStack(spacing: 4) {
            if status.isRunning {
                ProgressView().controlSize(.mini)
            }
            Text(ChatToolLocalizer.localizedChildStatus(status))
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(tint.opacity(0.14), in: Capsule())
    }

    private func followUpStatusPill(_ status: ToolCallStatus) -> some View {
        let label: String
        let tint: Color
        switch status {
        case .pending:
            label = NSLocalizedString("chat.follow_up.status.scheduling", comment: "")
            tint = KorgiTheme.primary
        case .complete:
            label = NSLocalizedString("chat.follow_up.status.scheduled", comment: "")
            tint = .green
        case .error:
            label = ChatToolLocalizer.localizedToolStatus(.error)
            tint = .red
        }
        return Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(tint.opacity(0.14), in: Capsule())
    }

    @ViewBuilder
    private func toolStatusIcon(_ status: ToolCallStatus) -> some View {
        switch status {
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
    }

    @ViewBuilder
    private func stepStatusIcon(_ status: WorkflowStepStatus) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.mini).tint(KorgiTheme.primary)
        case .complete:
            Image(systemName: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.red)
        case .unknown:
            Image(systemName: "circle.fill").font(.system(size: 6)).foregroundStyle(KorgiTheme.textMuted)
        }
    }

    @ViewBuilder
    private func todoGlyph(_ status: TodoStatus) -> some View {
        switch status {
        case .completed:
            Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .inProgress:
            Image(systemName: "circle.inset.filled").font(.caption).foregroundStyle(KorgiTheme.primary)
        case .cancelled:
            Image(systemName: "xmark.circle").font(.caption).foregroundStyle(KorgiTheme.textMuted)
        case .pending, .unknown:
            Image(systemName: "circle").font(.caption).foregroundStyle(KorgiTheme.textMuted)
        }
    }

    private func formattedFollowUpTime(_ card: ScheduledFollowUpCardData) -> String? {
        if let date = card.scheduledForDate {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
            if let tz = card.timezone, let timeZone = TimeZone(identifier: tz) {
                formatter.timeZone = timeZone
            }
            return formatter.string(from: date)
        }
        return card.scheduledForRaw
    }

    private func copyablePayloadBlock(blockId: String, title: String, content: String) -> some View {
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

            ScrollView([.horizontal, .vertical], showsIndicators: true) {
                Text(content)
                    .font(.caption2.monospaced())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .frame(maxHeight: 180)
            .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

// MARK: - Human-Readable Status Formatter (Plain Text Only, No JSON)

enum ChatStatusUpdateFormatter {
    static func resolve(
        from presentation: AssistantTurnPresentation,
        turn: StreamingTurnState,
        elapsedSeconds: Int? = nil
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

        // Ignore telemetry-only `.dataEvent` segments (e.g. `data-todo`, `data-step`) when
        // determining whether prose or reasoning is actively streaming, because later deltas
        // update the earlier text/reasoning block in place while the data event stays last.
        let lastContentSegment = turn.segments.last { segment in
            switch segment {
            case .text, .reasoning, .toolCall:
                return true
            case .dataEvent:
                return false
            }
        }

        // Keep the ticker visible when reasoning is actively streaming, even if earlier
        // preamble text already arrived before a tool call.
        if case .reasoning(let block) = lastContentSegment, !block.isClosed {
            return makeThinkingStatus(
                reasoningText: block.text,
                elapsedSeconds: elapsedSeconds
            )
        }

        // Once final prose is actively streaming and no tool/subagent/bot/reasoning is active,
        // hide the status line so the response flows cleanly without a stuck banner.
        if case .text(let block) = lastContentSegment,
           !block.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return nil
        }

        if let runningStep = presentation.steps.last(where: { $0.status == .running }) {
            return LiveStatusUpdate(text: formatStepStatus(runningStep.step))
        }

        if case .reasoning(let block) = lastContentSegment {
            return makeThinkingStatus(
                reasoningText: block.text,
                elapsedSeconds: elapsedSeconds
            )
        }

        if !presentation.reasoningBlocks.isEmpty && turn.combinedText.isEmpty {
            return makeThinkingStatus(
                reasoningText: presentation.reasoningBlocks.last,
                elapsedSeconds: elapsedSeconds
            )
        }

        return LiveStatusUpdate(text: NSLocalizedString("chat.status.processing", comment: ""))
    }

    private static func makeThinkingStatus(
        reasoningText: String?,
        elapsedSeconds: Int?
    ) -> LiveStatusUpdate {
        _ = elapsedSeconds
        let preview = reasoningText.flatMap { LiveReasoningPreview.extract(from: $0) }
        if let headline = preview?.headline, !headline.isEmpty {
            return LiveStatusUpdate(
                text: headline,
                isThinking: true,
                transitionKey: "thinking.headline:\(headline)"
            )
        }
        if let snippet = preview?.snippet, !snippet.isEmpty {
            return LiveStatusUpdate(
                text: snippet,
                isThinking: true,
                transitionKey: "thinking.snippet"
            )
        }
        return LiveStatusUpdate(
            text: NSLocalizedString("chat.status.thinking", comment: ""),
            isThinking: true,
            transitionKey: "thinking"
        )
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

        case .artifactCreate:
            return NSLocalizedString("chat.status.creating_artifact", comment: "")

        case .artifactUpdate:
            return NSLocalizedString("chat.status.updating_artifact", comment: "")

        case .artifactRead:
            return NSLocalizedString("chat.status.reading_artifact", comment: "")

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
        case .artifactCreate:
            return NSLocalizedString("chat.tool.name.artifact_create", comment: "")
        case .artifactUpdate:
            return NSLocalizedString("chat.tool.name.artifact_update", comment: "")
        case .artifactRead:
            return NSLocalizedString("chat.tool.name.artifact_read", comment: "")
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
