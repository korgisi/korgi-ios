import KorgiCore
import SwiftUI

/// Renders a stored `ChatMessage` (`user`, `assistant`, or `data`) with
/// attachments, scheduled-trigger pills, compaction dividers, stop-reason footers, and a single
/// per-message action row (Copy, Retry, Branch, Bookmark, More/Inspect Run, Sources).
struct StoredMessageRow: View {
    let message: ChatMessage
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions
    var knownBots: [BotSummary] = []
    var isIncognito: Bool = false
    var showAssistantActions: Bool = false
    var showInlineTodos: Bool = false
    var isOffline: Bool = false
    var canRetry: Bool = false
    var canBranch: Bool = false
    var canInspectRun: Bool = false
    var isBranching: Bool = false
    var thoughtDurationSeconds: Int? = nil
    var failedTurnErrorText: String? = nil
    var onCopyMessage: ((ChatMessage) -> Void)? = nil
    var onRetryMessage: ((ChatMessage) -> Void)? = nil
    var onBranchMessage: ((ChatMessage) -> Void)? = nil
    var onToggleBookmark: ((ChatMessage) -> Void)? = nil
    var onInspectRun: ((String) -> Void)? = nil
    var onOpenSources: (([SourceCitation]) -> Void)? = nil
    var onOpenActivity: ((AssistantTurnPresentation) -> Void)? = nil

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
        HStack {
            Spacer(minLength: 48)
            VStack(alignment: .trailing, spacing: 6) {
                let attachments = fileAttachments
                if !attachments.isEmpty {
                    MessageAttachmentsView(
                        attachments: attachments,
                        alignment: .trailing,
                        transferManager: transferManager,
                        actions: attachmentActions
                    )
                }

                if !combinedText.isEmpty {
                    Text(combinedText)
                        .font(.body)
                        .foregroundStyle(.white)
                        .textSelection(.enabled)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(KorgiTheme.primary, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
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
        let copyAllowed = showAssistantActions && message.role == .assistant && !combinedText.isEmpty && onCopyMessage != nil
        let retryAllowed = showAssistantActions && message.role == .assistant && canRetry && onRetryMessage != nil
        let branchAllowed = showAssistantActions && message.role == .assistant && canBranch && !isIncognito && onBranchMessage != nil
        let bookmarkAllowed = showAssistantActions && message.role == .assistant && message.canBookmark(inIncognitoChat: isIncognito) && onToggleBookmark != nil
        let inspectAllowed = showAssistantActions && message.role == .assistant && canInspectRun && message.runId != nil && onInspectRun != nil
        let activityAllowed = presentation.hasActivityDetails && onOpenActivity != nil
        let sourcesAllowed = !presentation.sources.isEmpty && onOpenSources != nil

        return VStack(alignment: .leading, spacing: 8) {
            if activityAllowed, let onOpenActivity {
                TurnActivitySummaryLink(
                    presentation: presentation,
                    thoughtDurationSeconds: thoughtDurationSeconds
                ) {
                    onOpenActivity(presentation)
                }
            }

            if !combinedText.isEmpty {
                MarkdownMessageView(markdown: combinedText)
            }

            let attachments = fileAttachments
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
                    showRetry: canRetry && onRetryMessage != nil,
                    showInspect: !showAssistantActions && canInspectRun && message.runId != nil && onInspectRun != nil
                )
            }

            if copyAllowed || retryAllowed || branchAllowed || bookmarkAllowed || inspectAllowed || sourcesAllowed {
                assistantActionBar(
                    presentation: presentation,
                    canCopy: copyAllowed,
                    canRetry: retryAllowed,
                    canBranch: branchAllowed,
                    canBookmark: bookmarkAllowed,
                    canInspectRun: inspectAllowed,
                    canOpenActivity: showAssistantActions && message.role == .assistant && activityAllowed,
                    sources: sourcesAllowed ? presentation.sources : []
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(
            AssistantMessageContextMenuModifier(
                enabled: showAssistantActions && message.role == .assistant,
                canCopy: copyAllowed,
                canRetry: retryAllowed && !isOffline,
                canBranch: branchAllowed && !isOffline && !isBranching,
                canBookmark: bookmarkAllowed && !isOffline,
                canInspectRun: inspectAllowed && !isOffline,
                canOpenActivity: activityAllowed,
                isBookmarked: message.isBookmarked,
                onCopy: { onCopyMessage?(message) },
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
                }
            )
        )
    }

    @ViewBuilder
    private func assistantActionBar(
        presentation: AssistantTurnPresentation,
        canCopy: Bool,
        canRetry: Bool,
        canBranch: Bool,
        canBookmark: Bool,
        canInspectRun: Bool,
        canOpenActivity: Bool,
        sources: [SourceCitation]
    ) -> some View {
        let hasSources = !sources.isEmpty && onOpenSources != nil
        if canCopy || canRetry || canBranch || canBookmark || canInspectRun || canOpenActivity || hasSources {
            HStack(spacing: 2) {
                if canCopy {
                    Button {
                        onCopyMessage?(message)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("chat.code.copy", comment: ""))
                    .accessibilityIdentifier("chat.message.action.copy")
                }

                if canRetry {
                    Button {
                        onRetryMessage?(message)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isOffline)
                    .opacity(isOffline ? 0.45 : 1)
                    .accessibilityLabel(NSLocalizedString("chat.action.retry", comment: ""))
                    .accessibilityIdentifier("chat.message.action.retry")
                }

                if canBranch {
                    Button {
                        onBranchMessage?(message)
                    } label: {
                        Group {
                            if isBranching {
                                ProgressView()
                                    .controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.triangle.branch")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }
                        }
                        .frame(minWidth: 36, minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isOffline || isBranching)
                    .opacity(isOffline ? 0.45 : 1)
                    .accessibilityLabel(NSLocalizedString("chat.action.branch", comment: ""))
                    .accessibilityIdentifier("chat.message.action.branch")
                }

                if canBookmark {
                    Button {
                        onToggleBookmark?(message)
                    } label: {
                        Image(systemName: message.isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(message.isBookmarked ? KorgiTheme.primary : KorgiTheme.textMuted)
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isOffline)
                    .opacity(isOffline ? 0.45 : 1)
                    .accessibilityLabel(
                        message.isBookmarked
                            ? NSLocalizedString("bookmarks.action.remove", comment: "")
                            : NSLocalizedString("chat.bookmark.add", comment: "")
                    )
                    .accessibilityIdentifier("chat.message.action.bookmark")
                }

                if (canInspectRun && message.runId != nil) || canOpenActivity {
                    Menu {
                        if canOpenActivity {
                            Button {
                                onOpenActivity?(presentation)
                            } label: {
                                Label(
                                    NSLocalizedString("chat.activity.action.view_details", comment: ""),
                                    systemImage: "list.bullet.rectangle.portrait"
                                )
                            }
                        }

                        if canInspectRun, let runId = message.runId {
                            Button {
                                onInspectRun?(runId)
                            } label: {
                                Label(
                                    NSLocalizedString("chat.action.inspect_run", comment: ""),
                                    systemImage: "gauge.with.dots.needle.33percent"
                                )
                            }
                            .disabled(isOffline)
                        }

                        if canCopy {
                            Button {
                                onCopyMessage?(message)
                            } label: {
                                Label(
                                    NSLocalizedString("chat.code.copy", comment: ""),
                                    systemImage: "doc.on.doc"
                                )
                            }
                        }

                        if canRetry {
                            Button {
                                onRetryMessage?(message)
                            } label: {
                                Label(
                                    NSLocalizedString("chat.action.retry", comment: ""),
                                    systemImage: "arrow.clockwise"
                                )
                            }
                            .disabled(isOffline)
                        }

                        if canBranch {
                            Button {
                                onBranchMessage?(message)
                            } label: {
                                Label(
                                    NSLocalizedString("chat.action.branch", comment: ""),
                                    systemImage: "arrow.triangle.branch"
                                )
                            }
                            .disabled(isOffline || isBranching)
                        }

                        if canBookmark {
                            Button {
                                onToggleBookmark?(message)
                            } label: {
                                Label(
                                    message.isBookmarked
                                        ? NSLocalizedString("bookmarks.action.remove", comment: "")
                                        : NSLocalizedString("chat.bookmark.add", comment: ""),
                                    systemImage: message.isBookmarked ? "bookmark.slash" : "bookmark"
                                )
                            }
                            .disabled(isOffline)
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(minWidth: 36, minHeight: 40)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(NSLocalizedString("chat.action.more", comment: ""))
                    .accessibilityIdentifier("chat.message.action.more")
                }

                if hasSources, let onOpenSources {
                    if canCopy || canRetry || canBranch || canBookmark || canInspectRun {
                        Spacer(minLength: 6)
                    }
                    SourcesActionButton(sources: sources) {
                        onOpenSources(sources)
                    }
                }

                if !hasSources {
                    Spacer()
                }
            }
            .padding(.top, -6)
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
    var onOpenSources: (([SourceCitation]) -> Void)? = nil
    var onOpenActivity: (() -> Void)? = nil

    var body: some View {
        let presentation = AssistantTurnPresentation.from(streamingTurn: turn, knownBots: knownBots)
        let liveStatus = ChatStatusUpdateFormatter.resolve(from: presentation, turn: turn)
        let canOpenActivity = presentation.hasActivityDetails && onOpenActivity != nil

        VStack(alignment: .leading, spacing: 8) {
            if !turn.isCompacting && turn.compactionNoticeVisible {
                CompactionDividerView()
            }

            if liveStatus == nil, canOpenActivity, let onOpenActivity {
                TurnActivitySummaryLink(
                    presentation: presentation,
                    thoughtDurationSeconds: turn.isFinished ? elapsedSeconds : nil,
                    onTap: onOpenActivity
                )
            }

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

            if let liveStatus {
                LiveStatusTickerView(
                    status: liveStatus,
                    onTap: canOpenActivity ? onOpenActivity : nil
                )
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

private struct AssistantMessageContextMenuModifier: ViewModifier {
    let enabled: Bool
    let canCopy: Bool
    let canRetry: Bool
    let canBranch: Bool
    let canBookmark: Bool
    let canInspectRun: Bool
    let canOpenActivity: Bool
    let isBookmarked: Bool
    let onCopy: () -> Void
    let onRetry: () -> Void
    let onBranch: () -> Void
    let onToggleBookmark: () -> Void
    let onInspectRun: () -> Void
    let onOpenActivity: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled && (canCopy || canRetry || canBranch || canBookmark || canInspectRun || canOpenActivity) {
            content.contextMenu {
                if canCopy {
                    Button(action: onCopy) {
                        Label(
                            NSLocalizedString("chat.code.copy", comment: ""),
                            systemImage: "doc.on.doc"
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
            }
        } else {
            content
        }
    }
}
