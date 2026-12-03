import KorgiCore
import SwiftUI

/// Renders a stored `ChatMessage` (`user`, `assistant`, or `data`) with multi-bot attribution,
/// attachments, scheduled-trigger pills, compaction dividers, and stop-reason footers.
struct StoredMessageRow: View {
    let message: ChatMessage
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions
    var isIncognito: Bool = false
    var showAssistantActions: Bool = false
    var isOffline: Bool = false
    var onCopyMessage: ((ChatMessage) -> Void)? = nil
    var onToggleBookmark: ((ChatMessage) -> Void)? = nil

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
        if let triggerTitle = scheduledTriggerTitle {
            HStack {
                Spacer()
                Label(
                    String(format: AppLocalization.string("chat.scheduled_trigger"), triggerTitle),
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
        VStack(alignment: .leading, spacing: 8) {
            if let botName = speakingBotName {
                BotAttributionHeader(name: botName, avatar: speakingBotAvatar)
            }

            if !reasoningText.isEmpty {
                CollapsibleReasoningView(text: reasoningText, isStreaming: false)
            }

            let storedTools = metadataToolCalls
            if !storedTools.isEmpty {
                ToolCallSummaryStrip(tools: storedTools)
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

            if showAssistantActions && message.role == .assistant {
                assistantActionBar
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(
            AssistantMessageContextMenuModifier(
                enabled: showAssistantActions && message.role == .assistant,
                canCopy: !combinedText.isEmpty && onCopyMessage != nil,
                canBookmark: message.canBookmark(inIncognitoChat: isIncognito) && onToggleBookmark != nil && !isOffline,
                isBookmarked: message.isBookmarked,
                onCopy: { onCopyMessage?(message) },
                onToggleBookmark: { onToggleBookmark?(message) }
            )
        )
    }

    @ViewBuilder
    private var assistantActionBar: some View {
        let canCopy = !combinedText.isEmpty && onCopyMessage != nil
        let canBookmark = message.canBookmark(inIncognitoChat: isIncognito) && onToggleBookmark != nil

        if canCopy || canBookmark {
            HStack(spacing: 4) {
                if canCopy {
                    Button {
                        onCopyMessage?(message)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalization.string("chat.code.copy"))
                }

                if canBookmark {
                    Button {
                        onToggleBookmark?(message)
                    } label: {
                        Image(systemName: message.isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(message.isBookmarked ? KorgiTheme.primary : KorgiTheme.textMuted)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isOffline)
                    .opacity(isOffline ? 0.45 : 1)
                    .accessibilityLabel(
                        message.isBookmarked
                            ? AppLocalization.string("bookmarks.action.remove")
                            : AppLocalization.string("chat.bookmark.add")
                    )
                }

                Spacer()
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

    private var reasoningText: String {
        message.parts.compactMap { part in
            if case .reasoning(let reasoning) = part { return reasoning.text }
            return nil
        }.joined(separator: "\n")
    }

    private var fileAttachments: [ChatFileAttachment] {
        ChatFileAttachment.extract(from: message.parts)
    }

    private var scheduledTriggerTitle: String? {
        for part in message.parts {
            if case .data(let dataPart) = part, dataPart.type == "data-scheduled-trigger" {
                return dataPart.data["title"]?.stringValue ?? AppLocalization.string("chat.scheduled_trigger_default")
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

    private var speakingBotName: String? {
        message.metadata?["botName"]?.stringValue
    }

    private var speakingBotAvatar: String? {
        message.metadata?["botAvatar"]?.stringValue ?? message.metadata?["avatarEmoji"]?.stringValue
    }

    private var metadataToolCalls: [StreamingToolCall] {
        guard let array = message.metadata?["toolCalls"]?.arrayValue else { return [] }
        return array.compactMap { item in
            guard let callId = item["toolCallId"]?.stringValue,
                  let name = item["toolName"]?.stringValue
            else {
                return nil
            }
            return StreamingToolCall(
                toolCallId: callId,
                toolName: name,
                input: item["input"] ?? .object([:]),
                output: item["output"]
            )
        }
    }

    private var stopReasonFooterText: String? {
        guard let reason = message.metadata?["stopReason"]?.stringValue else { return nil }
        return ChatStopReasonFormatter.localizedFooter(for: reason)
    }
}

/// Renders the live streaming assistant turn — isolated from earlier stored messages so
/// ~30 fps token commits only re-layout this single row.
struct StreamingAssistantRow: View {
    let turn: StreamingTurnState
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let botName = turn.speakingBotName {
                BotAttributionHeader(name: botName, avatar: turn.speakingBotAvatar)
            }

            if turn.isCompacting {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(AppLocalization.string("chat.compacting"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if turn.compactionNoticeVisible {
                CompactionDividerView()
            }

            if !turn.combinedReasoning.isEmpty {
                CollapsibleReasoningView(
                    text: turn.combinedReasoning,
                    isStreaming: !turn.isFinished
                )
            }

            if !turn.toolCalls.isEmpty {
                ToolCallSummaryStrip(tools: turn.toolCalls)
            }

            if !turn.combinedText.isEmpty {
                MarkdownMessageView(markdown: turn.combinedText)
            } else if turn.fileAttachments.isEmpty && !turn.isFinished && turn.errorMessage == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(AppLocalization.string("chat.thinking"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }

            if !turn.fileAttachments.isEmpty {
                MessageAttachmentsView(
                    attachments: turn.fileAttachments,
                    alignment: .leading,
                    transferManager: transferManager,
                    actions: attachmentActions
                )
            }

            if let stopReason = turn.stopReason,
               let footer = ChatStopReasonFormatter.localizedFooter(for: stopReason)
            {
                StopReasonFooterView(reason: footer)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Supporting Subviews

struct BotAttributionHeader: View {
    let name: String
    let avatar: String?

    var body: some View {
        HStack(spacing: 6) {
            if let avatar, !avatar.isEmpty {
                Text(avatar)
                    .font(.caption)
            } else {
                Image(systemName: "sparkles")
                    .font(.caption2)
                    .foregroundStyle(.tint)
            }
            Text(name)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct CompactionDividerView: View {
    var body: some View {
        HStack(spacing: 10) {
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
            Text(AppLocalization.string("chat.compaction_divider"))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize()
            Rectangle().fill(Color(.separator)).frame(height: 0.5)
        }
        .padding(.vertical, 6)
    }
}

struct CollapsibleReasoningView: View {
    let text: String
    let isStreaming: Bool

    @State private var isExpanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            Text(text)
                .font(.caption)
                .foregroundStyle(KorgiTheme.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "brain")
                    .font(.caption)
                Text(
                    isStreaming
                        ? AppLocalization.string("chat.reasoning.active")
                        : AppLocalization.string("chat.reasoning.done")
                )
                .font(.caption.weight(.medium))
            }
            .foregroundStyle(KorgiTheme.textSecondary)
        }
        .tint(KorgiTheme.textSecondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.6)
        )
        .accessibilityValue(
            isExpanded
                ? AppLocalization.string("a11y.reasoning.expanded")
                : AppLocalization.string("a11y.reasoning.collapsed")
        )
    }
}

struct ToolCallSummaryStrip: View {
    let tools: [StreamingToolCall]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(tools) { call in
                    HStack(spacing: 5) {
                        if call.isCompleted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                                .font(.caption2)
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                        }
                        Text(call.toolName)
                            .font(.caption.monospaced().weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    .overlay(
                        Capsule().stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.6)
                    )
                }
            }
        }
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
            return AppLocalization.string("chat.stop_reason.max_steps")
        case "budget", "max_cost", "max_tokens":
            return AppLocalization.string("chat.stop_reason.budget")
        case "timeout":
            return AppLocalization.string("chat.stop_reason.timeout")
        case "doom_loop":
            return AppLocalization.string("chat.stop_reason.doom_loop")
        default:
            return nil
        }
    }
}

private struct AssistantMessageContextMenuModifier: ViewModifier {
    let enabled: Bool
    let canCopy: Bool
    let canBookmark: Bool
    let isBookmarked: Bool
    let onCopy: () -> Void
    let onToggleBookmark: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled && (canCopy || canBookmark) {
            content.contextMenu {
                if canCopy {
                    Button(action: onCopy) {
                        Label(
                            AppLocalization.string("chat.code.copy"),
                            systemImage: "doc.on.doc"
                        )
                    }
                }
                if canBookmark {
                    Button(action: onToggleBookmark) {
                        Label(
                            isBookmarked
                                ? AppLocalization.string("bookmarks.action.remove")
                                : AppLocalization.string("chat.bookmark.add"),
                            systemImage: isBookmarked ? "bookmark.slash" : "bookmark"
                        )
                    }
                }
            }
        } else {
            content
        }
    }
}
