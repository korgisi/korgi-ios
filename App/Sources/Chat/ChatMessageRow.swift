import KorgiCore
import SwiftUI

/// Renders a stored `ChatMessage` (`user`, `assistant`, or `data`) with
/// attachments, scheduled-trigger pills, compaction dividers, stop-reason footers,
/// inline Sources chips, and long-press context menu actions.
struct StoredMessageRow: View {
    let message: ChatMessage
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions
    var knownBots: [BotSummary] = []
    var isIncognito: Bool = false
    var showAssistantActions: Bool = false
    var showInlineTodos: Bool = false
    var isOffline: Bool = false
    var canReply: Bool = false
    var canRetry: Bool = false
    var canBranch: Bool = false
    var canInspectRun: Bool = false
    var isBranching: Bool = false
    var thoughtDurationSeconds: Int? = nil
    var failedTurnErrorText: String? = nil
    var onReplyMessage: ((ChatMessage) -> Void)? = nil
    var onTapQuotedMessage: ((String) -> Void)? = nil
    var onCopyMessage: ((ChatMessage) -> Void)? = nil
    var onSelectText: ((ChatMessage) -> Void)? = nil
    var onRetryMessage: ((ChatMessage) -> Void)? = nil
    var onBranchMessage: ((ChatMessage) -> Void)? = nil
    var onToggleBookmark: ((ChatMessage) -> Void)? = nil
    var onInspectRun: ((String) -> Void)? = nil
    var onOpenSources: (([SourceCitation]) -> Void)? = nil
    var onOpenActivity: ((AssistantTurnPresentation) -> Void)? = nil
    var onOpenArtifact: ((InlineArtifactCardData) -> Void)? = nil

    var body: some View {
        switch message.role {
        case .user:
            userBubble
        case .data:
            dataMessagePill
        case .assistant, .system, .unknown:
            assistantMessageView
        }
    }

    // MARK: - User Bubble (Right-Aligned)

    private var userBubble: some View {
        let replyAllowed = canReply && !isOffline && onReplyMessage != nil
        let canCopy = !combinedText.isEmpty && onCopyMessage != nil
        let canSelectText = !combinedText.isEmpty && onSelectText != nil

        return HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                if let quote = message.quotedMessage {
                    QuotedMessageBubbleCard(
                        quote: quote,
                        knownBots: knownBots,
                        onTap: { onTapQuotedMessage?(quote.messageId) }
                    )
                }

                let attachments = fileAttachments
                if !attachments.isEmpty {
                    MessageAttachmentsView(
                        attachments: attachments,
                        alignment: .trailing,
                        transferManager: transferManager,
                        actions: attachmentActions
                    )
                    .modifier(
                        UserMessageContextMenuModifier(
                            enabled: combinedText.isEmpty && replyAllowed,
                            canReply: replyAllowed,
                            canCopy: false,
                            canSelectText: false,
                            onReply: { onReplyMessage?(message) },
                            onCopy: {},
                            onSelectText: {},
                            preview: {
                                MessageAttachmentsView(
                                    attachments: attachments,
                                    alignment: .trailing,
                                    transferManager: transferManager,
                                    actions: attachmentActions
                                )
                                .padding(8)
                            }
                        )
                    )
                }

                if !combinedText.isEmpty {
                    Text(combinedText)
                        .font(.body)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(KorgiTheme.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .modifier(
                            UserMessageContextMenuModifier(
                                enabled: replyAllowed || canCopy || canSelectText,
                                canReply: replyAllowed,
                                canCopy: canCopy,
                                canSelectText: canSelectText,
                                onReply: { onReplyMessage?(message) },
                                onCopy: { onCopyMessage?(message) },
                                onSelectText: { onSelectText?(message) },
                                preview: { userContextMenuPreview }
                            )
                        )
                }
            }
        }
    }

    private var userContextMenuPreview: some View {
        MessageContextMenuPreviewCard(
            maxWidth: MessageContextMenuPreviewLayout.userMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight,
            backgroundColor: KorgiTheme.primary
        ) {
            Text(combinedText)
                .font(.body)
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
        }
    }

    // MARK: - Data Message (Scheduled Follow-Up Pill / Compaction Divider)

    @ViewBuilder
    private var dataMessagePill: some View {
        if let routineTitle = routineTriggerTitle {
            HStack {
                Spacer()
                Label(
                    String(format: NSLocalizedString("chat.routine_trigger", comment: ""), routineTitle),
                    systemImage: "clock.arrow.2.circlepath"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
                Spacer()
            }
            .padding(.vertical, 4)
        } else if let triggerTitle = scheduledTriggerTitle {
            HStack {
                Spacer()
                Label(
                    String(format: NSLocalizedString("chat.scheduled_trigger", comment: ""), triggerTitle),
                    systemImage: "clock.badge.checkmark"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color(.secondarySystemBackground), in: Capsule())
                Spacer()
            }
            .padding(.vertical, 4)
        } else if isCompactionSummary {
            CompactionDividerView()
        } else if !combinedText.isEmpty {
            Text(combinedText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
        }
    }

    // MARK: - Assistant Message (Left-Aligned Native Markdown)

    private var assistantMessageView: some View {
        let presentation = AssistantTurnPresentation.from(message: message, knownBots: knownBots)
        let replyAllowed = showAssistantActions && message.role == .assistant && canReply && !isOffline && onReplyMessage != nil
        let copyAllowed = showAssistantActions && message.role == .assistant && !combinedText.isEmpty && onCopyMessage != nil
        let selectTextAllowed = showAssistantActions && message.role == .assistant && !combinedText.isEmpty && onSelectText != nil
        let retryAllowed = showAssistantActions && message.role == .assistant && canRetry && onRetryMessage != nil
        let branchAllowed = showAssistantActions && message.role == .assistant && canBranch && !isIncognito && onBranchMessage != nil
        let bookmarkAllowed = showAssistantActions && message.role == .assistant && message.canBookmark(inIncognitoChat: isIncognito) && onToggleBookmark != nil
        let inspectAllowed = showAssistantActions && message.role == .assistant && canInspectRun && message.runId != nil && onInspectRun != nil
        let activityAllowed = presentation.hasActivityDetails && onOpenActivity != nil
        let attachments = fileAttachments
        let hasPrimaryContent = !combinedText.isEmpty
            || !attachments.isEmpty
            || !presentation.artifacts.isEmpty
            || stopReasonFooterText != nil
            || message.isFailedAssistantTurn
        let sourcesAllowed = !presentation.sources.isEmpty && onOpenSources != nil

        return VStack(alignment: .leading, spacing: 8) {
            if !hasPrimaryContent && activityAllowed, let onOpenActivity {
                TurnActivitySummaryLink(
                    presentation: presentation,
                    thoughtDurationSeconds: thoughtDurationSeconds
                ) {
                    onOpenActivity(presentation)
                }
            }

            if !combinedText.isEmpty {
                MarkdownMessageView(
                    markdown: combinedText,
                    enableInlineTextSelection: !showAssistantActions
                )
            }

            if !attachments.isEmpty {
                MessageAttachmentsView(
                    attachments: attachments,
                    alignment: .leading,
                    transferManager: transferManager,
                    actions: attachmentActions
                )
            }

            if !presentation.artifacts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(presentation.artifacts) { artifact in
                        InlineArtifactCardView(artifact: artifact) {
                            onOpenArtifact?(artifact)
                        }
                    }
                }
            }

            if let stopReason = stopReasonFooterText {
                StopReasonFooterView(reason: stopReason)
            }

            if message.isFailedAssistantTurn {
                failedTurnErrorCard(
                    text: failedTurnErrorText ?? NSLocalizedString("chat.error.generic", comment: ""),
                    showRetry: canRetry && onRetryMessage != nil,
                    showInspect: !showAssistantActions && canInspectRun && message.runId != nil && onInspectRun != nil
                )
            }

            if sourcesAllowed, let onOpenSources {
                HStack {
                    SourcesActionButton(sources: presentation.sources) {
                        onOpenSources(presentation.sources)
                    }
                    Spacer()
                }
                .padding(.top, -4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(
            AssistantMessageContextMenuModifier(
                enabled: showAssistantActions && message.role == .assistant,
                canReply: replyAllowed,
                canCopy: copyAllowed,
                canSelectText: selectTextAllowed,
                canRetry: retryAllowed && !isOffline,
                canBranch: branchAllowed && !isOffline && !isBranching,
                canBookmark: bookmarkAllowed && !isOffline,
                canInspectRun: inspectAllowed && !isOffline,
                canOpenActivity: activityAllowed,
                isBookmarked: message.isBookmarked,
                onReply: { onReplyMessage?(message) },
                onCopy: { onCopyMessage?(message) },
                onSelectText: { onSelectText?(message) },
                onRetry: { onRetryMessage?(message) },
                onBranch: { onBranchMessage?(message) },
                onToggleBookmark: { onToggleBookmark?(message) },
                onInspectRun: {
                    if let runId = message.runId {
                        onInspectRun?(runId)
                    }
                },
                onOpenActivity: {
                    onOpenActivity?(presentation)
                },
                preview: {
                    assistantContextMenuPreview(
                        presentation: presentation,
                        activityAllowed: activityAllowed
                    )
                }
            )
        )
    }

    private func assistantContextMenuPreview(
        presentation: AssistantTurnPresentation,
        activityAllowed: Bool
    ) -> some View {
        let attachments = fileAttachments
        let hasPrimaryContent = !combinedText.isEmpty
            || !attachments.isEmpty
            || stopReasonFooterText != nil
            || message.isFailedAssistantTurn

        return MessageContextMenuPreviewCard(
            maxWidth: MessageContextMenuPreviewLayout.assistantMaxWidth,
            maxHeight: MessageContextMenuPreviewLayout.maxHeight,
            backgroundColor: KorgiTheme.surface
        ) {
            VStack(alignment: .leading, spacing: 8) {
                if !combinedText.isEmpty {
                    MarkdownMessageView(
                        markdown: combinedText,
                        enableInlineTextSelection: false
                    )
                }

                if !attachments.isEmpty {
                    MessageAttachmentsView(
                        attachments: attachments,
                        alignment: .leading,
                        transferManager: transferManager,
                        actions: attachmentActions
                    )
                }

                if let stopReason = stopReasonFooterText {
                    StopReasonFooterView(reason: stopReason)
                }

                if message.isFailedAssistantTurn {
                    failedTurnErrorCard(
                        text: failedTurnErrorText ?? NSLocalizedString("chat.error.generic", comment: ""),
                        showRetry: false,
                        showInspect: false
                    )
                }

                if !hasPrimaryContent && activityAllowed {
                    TurnActivitySummaryLink(
                        presentation: presentation,
                        thoughtDurationSeconds: thoughtDurationSeconds
                    ) {}
                    .allowsHitTesting(false)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    // MARK: - Helpers

    private var combinedText: String {
        message.parts.compactMap { part in
            if case .text(let text) = part { return text.text }
            return nil
        }.joined(separator: "\n\n")
    }

    private var fileAttachments: [ChatFileAttachment] {
        ChatFileAttachment.extract(from: message.parts)
    }

    private var routineTriggerTitle: String? {
        for part in message.parts {
            if case .data(let dataPart) = part, dataPart.type == "data-routine-trigger" {
                return dataPart.data["title"]?.stringValue ?? NSLocalizedString("chat.routine_trigger_default", comment: "")
            }
        }
        return nil
    }

    private var scheduledTriggerTitle: String? {
        for part in message.parts {
            if case .data(let dataPart) = part, dataPart.type == "data-scheduled-trigger" {
                return dataPart.data["title"]?.stringValue ?? NSLocalizedString("chat.scheduled_trigger_default", comment: "")
            }
        }
        return nil
    }

    private var isCompactionSummary: Bool {
        if message.metadata?["isSummary"]?.boolValue == true { return true }
        return message.parts.contains {
            if case .data(let part) = $0 { return part.type == "data-compaction" }
            return false
        }
    }

    private var stopReasonFooterText: String? {
        guard let reason = message.metadata?["stopReason"]?.stringValue else { return nil }
        return ChatStopReasonFormatter.localizedFooter(for: reason)
    }

    @ViewBuilder
    private func failedTurnErrorCard(
        text: String,
        showRetry: Bool,
        showInspect: Bool
    ) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if showRetry || showInspect {
                    HStack(spacing: 8) {
                        if showRetry {
                            Button(NSLocalizedString("chat.error.retry", comment: "")) {
                                onRetryMessage?(message)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isOffline)
                            .accessibilityIdentifier("chat.failed_turn.retry")
                        }
                        if showInspect, let runId = message.runId {
                            Button(NSLocalizedString("chat.action.inspect_run", comment: "")) {
                                onInspectRun?(runId)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .disabled(isOffline)
                            .accessibilityIdentifier("chat.failed_turn.inspect")
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.failed_turn.card")
    }
}

/// Renders the live streaming assistant turn — isolated from earlier stored messages so
/// ~30 fps token commits only re-layout this single row.
struct StreamingAssistantRow: View {
    let turn: StreamingTurnState
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions
    var knownBots: [BotSummary] = []
    var elapsedSeconds: Int? = nil
    var frozenThoughtDurationSeconds: Int? = nil
    var streamingStartedAt: Date? = nil
    var onOpenSources: (([SourceCitation]) -> Void)? = nil
    var onOpenActivity: (() -> Void)? = nil
    var onOpenArtifact: ((InlineArtifactCardData) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let presentation = AssistantTurnPresentation.from(streamingTurn: turn, knownBots: knownBots)
        let baseStatus = ChatStatusUpdateFormatter.resolve(
            from: presentation,
            turn: turn,
            elapsedSeconds: elapsedSeconds
        )
        let canOpenActivity = presentation.hasActivityDetails && onOpenActivity != nil
        let hasPrimaryContent = !turn.combinedText.isEmpty
            || !turn.fileAttachments.isEmpty
            || !presentation.artifacts.isEmpty
            || (turn.stopReason.flatMap(ChatStopReasonFormatter.localizedFooter(for:)) != nil)
        let showSummaryLink = canOpenActivity && (!turn.isFinished || !hasPrimaryContent)
        let isCollapsedToSummary = baseStatus == nil && showSummaryLink

        VStack(alignment: .leading, spacing: 8) {
            if !turn.isCompacting && turn.compactionNoticeVisible {
                CompactionDividerView()
            }

            Group {
                if let baseStatus {
                    if baseStatus.isThinking, let startedAt = streamingStartedAt {
                        TimelineView(.periodic(from: startedAt, by: 1.0)) { context in
                            let liveElapsed = max(1, Int(context.date.timeIntervalSince(startedAt).rounded()))
                            let tickedStatus = ChatStatusUpdateFormatter.resolve(
                                from: presentation,
                                turn: turn,
                                elapsedSeconds: liveElapsed
                            ) ?? baseStatus
                            LiveStatusTickerView(
                                status: tickedStatus,
                                onTap: canOpenActivity ? onOpenActivity : nil
                            )
                        }
                    } else {
                        LiveStatusTickerView(
                            status: baseStatus,
                            onTap: canOpenActivity ? onOpenActivity : nil
                        )
                    }
                } else if showSummaryLink, let onOpenActivity {
                    TurnActivitySummaryLink(
                        presentation: presentation,
                        thoughtDurationSeconds: frozenThoughtDurationSeconds ?? elapsedSeconds,
                        onTap: onOpenActivity
                    )
                }
            }
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.2),
                value: isCollapsedToSummary
            )
            .animation(
                reduceMotion ? nil : .easeInOut(duration: 0.2),
                value: turn.isFinished
            )

            if !turn.combinedText.isEmpty {
                StreamingMarkdownMessageView(
                    markdown: turn.combinedText,
                    isFinished: turn.isFinished
                )
            }

            if !turn.fileAttachments.isEmpty {
                MessageAttachmentsView(
                    attachments: turn.fileAttachments,
                    alignment: .leading,
                    transferManager: transferManager,
                    actions: attachmentActions
                )
            }

            if !presentation.artifacts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(presentation.artifacts) { artifact in
                        InlineArtifactCardView(artifact: artifact) {
                            onOpenArtifact?(artifact)
                        }
                    }
                }
            }

            if let stopReason = turn.stopReason,
               let footer = ChatStopReasonFormatter.localizedFooter(for: stopReason)
            {
                StopReasonFooterView(reason: footer)
            }

            if turn.isFinished, !presentation.sources.isEmpty, let onOpenSources {
                HStack {
                    SourcesActionButton(sources: presentation.sources) {
                        onOpenSources(presentation.sources)
                    }
                    Spacer()
                }
                .padding(.top, -4)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Supporting Subviews

struct CompactionDividerView: View {
    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
            Text(NSLocalizedString("chat.compaction_divider", comment: ""))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize()
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
        }
        .padding(.vertical, 6)
    }
}

struct StopReasonFooterView: View {
    let reason: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle")
                .font(.caption2)
            Text(reason)
                .font(.caption)
        }
        .foregroundStyle(.orange)
        .padding(.top, 2)
        .accessibilityElement(children: .combine)
    }
}

enum ChatStopReasonFormatter {
    static func localizedFooter(for stopReason: String) -> String? {
        switch stopReason {
        case "max_steps":
            return NSLocalizedString("chat.stop_reason.max_steps", comment: "")
        case "budget", "max_cost", "max_tokens":
            return NSLocalizedString("chat.stop_reason.budget", comment: "")
        case "timeout":
            return NSLocalizedString("chat.stop_reason.timeout", comment: "")
        case "doom_loop":
            return NSLocalizedString("chat.stop_reason.doom_loop", comment: "")
        default:
            return nil
        }
    }
}

/// Caps a long-press context menu preview to a bounded max width and max height,
/// preserving natural sizing for short messages and clipping overflow for long ones.
struct MessageContextMenuPreviewLayout: Layout {
    static let assistantMaxWidth: CGFloat = 320
    static let userMaxWidth: CGFloat = 300
    static let maxHeight: CGFloat = 320
    static let overflowFadeHeight: CGFloat = 32

    let maxWidth: CGFloat
    let maxHeight: CGFloat

    static func clampedSize(
        measured: CGSize,
        proposed: ProposedViewSize,
        maxWidth: CGFloat,
        maxHeight: CGFloat
    ) -> CGSize {
        let widthLimit = min(proposed.width ?? maxWidth, maxWidth)
        let heightLimit = min(proposed.height ?? maxHeight, maxHeight)
        return CGSize(
            width: min(measured.width, widthLimit),
            height: min(measured.height, heightLimit)
        )
    }

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        guard let content = subviews.first else { return .zero }
        let widthLimit = min(proposal.width ?? maxWidth, maxWidth)
        let measured = content.sizeThatFits(
            ProposedViewSize(width: widthLimit, height: nil)
        )
        return Self.clampedSize(
            measured: measured,
            proposed: proposal,
            maxWidth: maxWidth,
            maxHeight: maxHeight
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        guard let content = subviews.first else { return }
        let childSize = content.sizeThatFits(
            ProposedViewSize(width: bounds.width, height: nil)
        )
        content.place(
            at: CGPoint(x: bounds.minX, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: childSize.height)
        )
        if subviews.count > 1 {
            let isOverflowing = childSize.height > bounds.height + 1
            let fadeHeight: CGFloat = isOverflowing ? min(Self.overflowFadeHeight, bounds.height * 0.25) : 0
            subviews[1].place(
                at: CGPoint(x: bounds.minX, y: bounds.maxY - fadeHeight),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: fadeHeight)
            )
        }
    }
}

struct MessageContextMenuPreviewCard<Content: View>: View {
    let maxWidth: CGFloat
    let maxHeight: CGFloat
    let backgroundColor: Color
    @ViewBuilder let content: () -> Content

    var body: some View {
        MessageContextMenuPreviewLayout(maxWidth: maxWidth, maxHeight: maxHeight) {
            content()
            LinearGradient(
                colors: [backgroundColor.opacity(0), backgroundColor],
                startPoint: .top,
                endPoint: .bottom
            )
            .allowsHitTesting(false)
        }
        .clipped()
        .background(backgroundColor)
    }
}

private struct QuotedMessageBubbleCard: View {
    let quote: QuotedMessageReference
    let knownBots: [BotSummary]
    let onTap: () -> Void

    private var authorLabel: String {
        if quote.role == .user {
            return NSLocalizedString("chat.quote.author.you", comment: "")
        }
        if let name = quote.botName, !name.isEmpty {
            return name
        }
        if let botId = quote.botId,
           let matched = knownBots.first(where: { $0.id == botId })
        {
            return matched.name
        }
        return NSLocalizedString("chat.quote.author.assistant", comment: "")
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(KorgiTheme.primary)
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.primary)
                        Text(authorLabel)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .lineLimit(1)
                    }

                    if !quote.snippet.isEmpty {
                        Text(quote.snippet)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(KorgiTheme.surfaceSubtle.opacity(0.9), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            String(
                format: NSLocalizedString("chat.quote.replying_to", comment: ""),
                authorLabel
            )
        )
    }
}

private struct UserMessageContextMenuModifier<Preview: View>: ViewModifier {
    let enabled: Bool
    let canReply: Bool
    let canCopy: Bool
    let canSelectText: Bool
    let onReply: () -> Void
    let onCopy: () -> Void
    let onSelectText: () -> Void
    @ViewBuilder let preview: () -> Preview

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled && (canReply || canCopy || canSelectText) {
            content.contextMenu {
                if canReply {
                    Button(action: onReply) {
                        Label(
                            NSLocalizedString("chat.action.reply", comment: ""),
                            systemImage: "arrowshape.turn.up.left"
                        )
                    }
                }
                if canCopy {
                    Button(action: onCopy) {
                        Label(
                            NSLocalizedString("chat.code.copy", comment: ""),
                            systemImage: "doc.on.doc"
                        )
                    }
                }
                if canSelectText {
                    Button(action: onSelectText) {
                        Label(
                            NSLocalizedString("chat.action.select_text", comment: ""),
                            systemImage: "selection.pin.in.out"
                        )
                    }
                }
            } preview: {
                preview()
            }
        } else {
            content
        }
    }
}

private struct AssistantMessageContextMenuModifier<Preview: View>: ViewModifier {
    let enabled: Bool
    let canReply: Bool
    let canCopy: Bool
    let canSelectText: Bool
    let canRetry: Bool
    let canBranch: Bool
    let canBookmark: Bool
    let canInspectRun: Bool
    let canOpenActivity: Bool
    let isBookmarked: Bool
    let onReply: () -> Void
    let onCopy: () -> Void
    let onSelectText: () -> Void
    let onRetry: () -> Void
    let onBranch: () -> Void
    let onToggleBookmark: () -> Void
    let onInspectRun: () -> Void
    let onOpenActivity: () -> Void
    @ViewBuilder let preview: () -> Preview

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled && (canReply || canCopy || canSelectText || canRetry || canBranch || canBookmark || canInspectRun || canOpenActivity) {
            content.contextMenu {
                if canReply {
                    Button(action: onReply) {
                        Label(
                            NSLocalizedString("chat.action.reply", comment: ""),
                            systemImage: "arrowshape.turn.up.left"
                        )
                    }
                }
                if canCopy {
                    Button(action: onCopy) {
                        Label(
                            NSLocalizedString("chat.code.copy", comment: ""),
                            systemImage: "doc.on.doc"
                        )
                    }
                }
                if canSelectText {
                    Button(action: onSelectText) {
                        Label(
                            NSLocalizedString("chat.action.select_text", comment: ""),
                            systemImage: "selection.pin.in.out"
                        )
                    }
                }
                if canRetry {
                    Button(action: onRetry) {
                        Label(
                            NSLocalizedString("chat.action.retry", comment: ""),
                            systemImage: "arrow.clockwise"
                        )
                    }
                }
                if canBranch {
                    Button(action: onBranch) {
                        Label(
                            NSLocalizedString("chat.action.branch", comment: ""),
                            systemImage: "arrow.triangle.branch"
                        )
                    }
                }
                if canBookmark {
                    Button(action: onToggleBookmark) {
                        Label(
                            isBookmarked
                                ? NSLocalizedString("bookmarks.action.remove", comment: "")
                                : NSLocalizedString("chat.bookmark.add", comment: ""),
                            systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                        )
                    }
                }
                if canOpenActivity || canInspectRun {
                    Divider()
                    if canOpenActivity {
                        Button(action: onOpenActivity) {
                            Label(
                                NSLocalizedString("chat.activity.action.view_details", comment: ""),
                                systemImage: "list.bullet.rectangle.portrait"
                            )
                        }
                    }
                    if canInspectRun {
                        Button(action: onInspectRun) {
                            Label(
                                NSLocalizedString("chat.action.inspect_run", comment: ""),
                                systemImage: "gauge.with.dots.needle.33percent"
                            )
                        }
                    }
                }
            } preview: {
                preview()
            }
        } else {
            content
        }
    }
}
