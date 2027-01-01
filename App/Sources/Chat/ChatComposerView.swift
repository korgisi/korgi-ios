import KorgiCore
import SwiftUI

struct ChatComposerView: View {
    @Bindable var viewModel: ChatViewModel
    let availableModels: ModelList?
    let onPickPhotoLibrary: () -> Void
    let onPickCamera: () -> Void
    let onPickFiles: () -> Void
    let onTapModelPicker: () -> Void

    @FocusState private var isComposerFocused: Bool
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var trimmedText: String {
        viewModel.composerText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentModelShortName: String {
        guard let modelId = viewModel.effectiveModelId else {
            return NSLocalizedString("chat.model.default", comment: "")
        }
        if let option = availableModels?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return modelId.split(separator: "/").last.map(String.init) ?? modelId
    }

    private var hasPendingContent: Bool {
        !trimmedText.isEmpty || !viewModel.pendingAttachments.isEmpty
    }

    private var composerPlaceholder: String {
        if viewModel.waitingInputRunId != nil {
            return NSLocalizedString("chat.composer.placeholder_waiting_input", comment: "")
        }
        if viewModel.hasActiveOrWaitingGoal {
            return NSLocalizedString("chat.composer.placeholder_goal_steer", comment: "")
        }
        if viewModel.isStreaming {
            return NSLocalizedString("chat.composer.placeholder_streaming", comment: "")
        }
        if viewModel.isGoalModeActiveForSend {
            return NSLocalizedString("chat.composer.placeholder_goal", comment: "")
        }
        return NSLocalizedString("chat.composer.placeholder", comment: "")
    }

    var body: some View {
        VStack(spacing: 8) {
            if let permissionRequest = viewModel.currentDockedPermissionRequest {
                DockedPermissionCardView(
                    request: permissionRequest,
                    payload: PermissionRequestPayload.parse(from: permissionRequest),
                    currentIndex: viewModel.currentDockedPermissionIndex,
                    totalPendingCount: viewModel.activeDockedPermissionRequests.count,
                    isBotChat: viewModel.activeBotId != nil || viewModel.activeBot != nil,
                    botName: viewModel.activeBot?.name,
                    isIncognito: viewModel.isIncognito,
                    isHighlighted: viewModel.highlightedRequestId == permissionRequest.id,
                    submissionState: viewModel.submissionState(for: permissionRequest.id),
                    isOffline: viewModel.isOffline,
                    onDecide: { decision, scope in
                        if hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        }
                        Task {
                            await viewModel.submitPermissionDecision(
                                decision,
                                scope: scope,
                                for: permissionRequest
                            )
                        }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if viewModel.showsDockedTodoStrip {
                DockedTodoStripView(
                    todos: viewModel.dockedLiveTodos,
                    runId: viewModel.activeRunId ?? viewModel.waitingInputRunId
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !viewModel.pendingFollowUps.isEmpty {
                DockedFollowUpsStripView(
                    followUps: viewModel.pendingFollowUps,
                    chatId: viewModel.chatId,
                    isOffline: viewModel.isOffline,
                    onCancel: { followUp in
                        Task { await viewModel.cancelFollowUp(followUp) }
                    }
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if !viewModel.queuedMessages.isEmpty {
                queuedMessagesStrip
            }

            if let attachmentError = viewModel.attachmentError {
                attachmentErrorBanner(attachmentError)
            }

            if !viewModel.pendingAttachments.isEmpty {
                pendingAttachmentsStrip
            }

            if let quote = viewModel.replyingToMessage {
                replyQuoteBanner(quote)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            VStack(spacing: 12) {
                TextField(
                    "",
                    text: $viewModel.composerText,
                    prompt: Text(composerPlaceholder)
                    .foregroundStyle(KorgiTheme.textMuted),
                    axis: .vertical
                )
                .lineLimit(1...7)
                .textFieldStyle(.plain)
                .foregroundStyle(KorgiTheme.textPrimary)
                .tint(KorgiTheme.primary)
                .disabled(viewModel.isOffline)
                .focused($isComposerFocused)
                .accessibilityIdentifier("chat.composer_field")
                .frame(minHeight: 38, alignment: .topLeading)
                .padding(.horizontal, 18)
                .padding(.top, 16)
                .padding(.bottom, 4)
                .contentShape(Rectangle())
                .keepKeyboardOpenOnTap()
                .onTapGesture {
                    if !viewModel.isOffline {
                        isComposerFocused = true
                    }
                }

                HStack(spacing: 8) {
                    Menu {
                        Button(action: onPickPhotoLibrary) {
                            Label(
                                NSLocalizedString("chat.attachments.source.photo_library", comment: ""),
                                systemImage: "photo.on.rectangle"
                            )
                        }
                        Button(action: onPickCamera) {
                            Label(
                                NSLocalizedString("chat.attachments.source.camera", comment: ""),
                                systemImage: "camera"
                            )
                        }
                        Button(action: onPickFiles) {
                            Label(
                                NSLocalizedString("chat.attachments.source.files", comment: ""),
                                systemImage: "folder"
                            )
                        }
                    } label: {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Circle())
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .disabled(viewModel.isOffline)
                    .accessibilityLabel(NSLocalizedString("chat.composer.attach", comment: ""))

                    Button(action: onTapModelPicker) {
                        HStack(spacing: 6) {
                            Image("OpenRouterGlyph")
                                .renderingMode(.template)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 15, height: 11)
                                .accessibilityHidden(true)
                            Text(currentModelShortName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .accessibilityHidden(true)
                        }
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isOffline)
                    .accessibilityLabel(NSLocalizedString("chat.model.picker_title", comment: ""))
                    .accessibilityValue(currentModelShortName)

                    if viewModel.showsGoalModeToggle {
                        goalModeToggleButton
                    }

                    Spacer(minLength: 4)

                    if viewModel.isStreaming {
                        Button {
                            Task { await viewModel.stopActiveRun() }
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(KorgiTheme.surfaceSubtle, in: Circle())
                                .overlay(
                                    Circle()
                                        .stroke(KorgiTheme.border, lineWidth: 0.75)
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("chat.composer.stop", comment: ""))
                    }

                    if !viewModel.isStreaming || hasPendingContent {
                        let sendDisabled = !viewModel.canSendCurrentMessage
                        if viewModel.isStreaming {
                            Menu {
                                Button {
                                    Task { await viewModel.sendCurrentMessage(mode: .steer) }
                                } label: {
                                    Label(
                                        NSLocalizedString("chat.queue_mode.steer", comment: ""),
                                        systemImage: "arrow.triangle.turn.up.right.diamond"
                                    )
                                }
                                Button {
                                    Task { await viewModel.sendCurrentMessage(mode: .queue) }
                                } label: {
                                    Label(
                                        NSLocalizedString("chat.queue_mode.queue", comment: ""),
                                        systemImage: "text.append"
                                    )
                                }
                            } label: {
                                sendButtonIcon(disabled: sendDisabled)
                            } primaryAction: {
                                Task { await viewModel.sendCurrentMessage(mode: .steer) }
                            }
                            .disabled(sendDisabled)
                            .accessibilityLabel(NSLocalizedString("chat.composer.send", comment: ""))
                            .accessibilityIdentifier("chat.send_button")
                        } else {
                            Button {
                                Task { await viewModel.sendCurrentMessage() }
                            } label: {
                                sendButtonIcon(disabled: sendDisabled)
                            }
                            .buttonStyle(.plain)
                            .disabled(sendDisabled)
                            .accessibilityLabel(NSLocalizedString("chat.composer.send", comment: ""))
                            .accessibilityIdentifier("chat.send_button")
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 26, style: .continuous)
                            .fill(KorgiTheme.surface.opacity(0.76))
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(
                        viewModel.isIncognito
                            ? KorgiTheme.incognito.opacity(0.55)
                            : (viewModel.isGoalModeActiveForSend
                                ? KorgiTheme.primary.opacity(0.6)
                                : KorgiTheme.border.opacity(0.5)),
                        lineWidth: (viewModel.isIncognito || viewModel.isGoalModeActiveForSend) ? 1.25 : 0.75
                    )
            )
            .shadow(color: .black.opacity(0.07), radius: 14, y: 4)
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: viewModel.showsDockedTodoStrip)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: viewModel.activeDockedPermissionRequests.first?.id)
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: viewModel.replyingToMessage)
        .onChange(of: viewModel.composerFocusRequestId) { _, _ in
            if !viewModel.isOffline {
                isComposerFocused = true
            }
        }
    }

    private func replyQuoteBanner(_ quote: QuotedMessageReference) -> some View {
        let authorLabel: String = {
            if quote.role == .user {
                return NSLocalizedString("chat.quote.author.you", comment: "")
            }
            if let name = quote.botName, !name.isEmpty {
                return name
            }
            return NSLocalizedString("chat.quote.author.assistant", comment: "")
        }()

        return HStack(spacing: 10) {
            Button {
                viewModel.scrollToQuotedMessage(id: quote.messageId)
            } label: {
                HStack(alignment: .top, spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(KorgiTheme.primary)
                        .frame(width: 3)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: "arrowshape.turn.up.left.fill")
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.primary)
                            Text(
                                String(
                                    format: NSLocalizedString("chat.quote.replying_to", comment: ""),
                                    authorLabel
                                )
                            )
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
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .buttonStyle(.plain)

            Button {
                if hapticsEnabled {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                viewModel.dismissReplyQuote()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("chat.quote.dismiss", comment: ""))
            .accessibilityIdentifier("chat.quote_dismiss_button")
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .padding(.vertical, 6)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.7)
        )
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        .accessibilityIdentifier("chat.quote_banner")
    }

    private var goalModeToggleButton: some View {
        let isOn = viewModel.goalModeEnabled
        return Button {
            if hapticsEnabled {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
            viewModel.goalModeEnabled.toggle()
        } label: {
            Image(systemName: "target")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isOn ? KorgiTheme.primary : KorgiTheme.textSecondary)
                .frame(width: 30, height: 30)
                .background(
                    isOn ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle.opacity(0.85),
                    in: Circle()
                )
                .overlay(
                    Circle()
                        .stroke(
                            isOn ? KorgiTheme.primary.opacity(0.45) : Color.clear,
                            lineWidth: 0.9
                        )
                )
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isOffline)
        .accessibilityLabel(NSLocalizedString("chat.composer.goal_mode", comment: ""))
        .accessibilityValue(
            isOn
                ? NSLocalizedString("a11y.goal_mode.on", comment: "")
                : NSLocalizedString("a11y.goal_mode.off", comment: "")
        )
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier("chat.goal_mode_toggle")
    }

    private func sendButtonIcon(disabled: Bool) -> some View {
        Image(systemName: "arrow.up")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(disabled ? KorgiTheme.textMuted : .white)
            .frame(width: 32, height: 32)
            .background(
                disabled
                    ? KorgiTheme.surfaceSubtle.opacity(0.9)
                    : KorgiTheme.primary,
                in: Circle()
            )
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    private var queuedMessagesStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(viewModel.queuedMessages) { queued in
                HStack(spacing: 8) {
                    Text(
                        queued.mode == .steer
                            ? NSLocalizedString("chat.queue_mode.steer_short", comment: "")
                            : NSLocalizedString("chat.queue_mode.queue_short", comment: "")
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(KorgiTheme.primarySoft, in: Capsule())

                    if queued.quotedMessage != nil {
                        Image(systemName: "arrowshape.turn.up.left.fill")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }

                    Text(queuedPreviewText(queued))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Button {
                        Task { await viewModel.cancelQueuedMessage(queued) }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("chat.queue.cancel", comment: ""))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.7), lineWidth: 0.6)
                )
                .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
            }
        }
    }

    private func attachmentErrorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.top, 2)

            Text(message)
                .font(.caption)
                .foregroundStyle(KorgiTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                viewModel.dismissAttachmentError()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.red.opacity(0.3), lineWidth: 0.75)
        )
    }

    private var pendingAttachmentsStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(viewModel.pendingAttachments) { item in
                    PendingAttachmentChip(
                        item: item,
                        onRemove: { viewModel.removePendingAttachment(id: item.id) },
                        onRetry: { viewModel.retryPendingAttachment(id: item.id) }
                    )
                }
            }
            .padding(.horizontal, 2)
            .padding(.top, 4)
        }
    }

    private func queuedPreviewText(_ message: QueuedMessage) -> String {
        let text = message.parts.compactMap { part -> String? in
            if case .text(let value) = part { return value.text }
            return nil
        }.joined(separator: " ")
        if !text.isEmpty {
            return text
        }
        let files = ChatFileAttachment.extract(from: message.parts)
        if let first = files.first {
            let suffix = files.count > 1 ? " +\(files.count - 1)" : ""
            return "📎 \(first.filename)\(suffix)"
        }
        return NSLocalizedString("chat.queue.queued_item", comment: "")
    }
}

private struct PendingAttachmentChip: View {
    let item: PendingAttachment
    let onRemove: () -> Void
    let onRetry: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let thumbnail = item.thumbnail {
                    mediaThumbnailCard(thumbnail)
                } else {
                    fileChipCard
                }
            }

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 20, height: 20)
                    .background(Color.black.opacity(0.72), in: Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.85), lineWidth: 1))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: 14, y: -14)
            .accessibilityLabel(NSLocalizedString("chat.attachments.remove", comment: ""))
        }
        .padding(.trailing, 6)
        .padding(.top, 2)
    }

    private func mediaThumbnailCard(_ thumbnail: UIImage) -> some View {
        ZStack {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
                .frame(width: 60, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if item.kind == .video && !item.isUploading && item.errorMessage == nil {
                Image(systemName: "play.fill")
                    .font(.caption2)
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(Color.black.opacity(0.55), in: Circle())
            }

            switch item.state {
            case .uploading(let progress):
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.45))
                VStack(spacing: 4) {
                    if progress > 0.02 && progress < 1.0 {
                        ProgressView(value: progress)
                            .progressViewStyle(.circular)
                            .tint(.white)
                            .scaleEffect(0.8)
                    } else {
                        ProgressView()
                            .tint(.white)
                            .scaleEffect(0.8)
                    }
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                }

            case .failed:
                Button(action: onRetry) {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.red.opacity(0.68))
                        .overlay {
                            VStack(spacing: 2) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.bold))
                                Text(NSLocalizedString("chat.error.retry", comment: ""))
                                    .font(.caption2.weight(.semibold))
                            }
                            .foregroundStyle(.white)
                        }
                }
                .buttonStyle(.plain)

            case .uploaded:
                EmptyView()
            }
        }
        .frame(width: 60, height: 60)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(item.errorMessage != nil ? Color.red : KorgiTheme.border.opacity(0.85), lineWidth: 0.75)
        )
    }

    private var fileChipCard: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(iconTint.opacity(0.15))
                    .frame(width: 34, height: 34)
                if case .uploading = item.state {
                    ProgressView()
                        .controlSize(.small)
                        .tint(KorgiTheme.primary)
                } else if item.errorMessage != nil {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                } else {
                    Image(systemName: iconName)
                        .font(.subheadline)
                        .foregroundStyle(iconTint)
                }
            }

            VStack(alignment: .leading, spacing: 3) {
                Text(item.filename)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)

                switch item.state {
                case .uploading(let progress):
                    ProgressView(value: progress > 0.02 ? progress : nil)
                        .tint(KorgiTheme.primary)
                        .frame(width: 88)
                case .failed:
                    Button(NSLocalizedString("chat.error.retry", comment: ""), action: onRetry)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.red)
                        .buttonStyle(.plain)
                case .uploaded:
                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.sizeBytes), countStyle: .file))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textSecondary)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: 190, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(item.errorMessage != nil ? Color.red.opacity(0.6) : KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }

    private var iconName: String {
        switch item.kind {
        case .pdf: "doc.richtext.fill"
        case .audio: "waveform"
        case .video: "film"
        case .image: "photo"
        case .document: "doc.plaintext.fill"
        }
    }

    private var iconTint: Color {
        switch item.kind {
        case .pdf: .red
        case .audio: .purple
        case .video: .blue
        case .image: KorgiTheme.primary
        case .document: KorgiTheme.primary
        }
    }
}

private struct FollowUpsContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct DockedFollowUpsStripView: View {
    let followUps: [PendingFollowUp]
    let chatId: String
    let isOffline: Bool
    let onCancel: (PendingFollowUp) -> Void

    @State private var isExpanded: Bool = false
    @State private var measuredListHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let maxExpandedHeight: CGFloat = 220

    private var expandedScrollHeight: CGFloat {
        if measuredListHeight > 0 {
            return min(maxExpandedHeight, measuredListHeight)
        }
        return min(maxExpandedHeight, CGFloat(followUps.count) * 56)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if followUps.count == 1, let single = followUps.first {
                followUpRow(single)
            } else if let nextFollowUp = followUps.first {
                if isExpanded {
                    VStack(alignment: .leading, spacing: 0) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(followUps.enumerated()), id: \.element.jobId) { index, followUp in
                                    followUpRow(followUp)
                                    if index < followUps.count - 1 {
                                        Divider()
                                            .overlay(KorgiTheme.border.opacity(0.45))
                                            .padding(.leading, 40)
                                    }
                                }
                            }
                            .background(
                                GeometryReader { proxy in
                                    Color.clear.preference(
                                        key: FollowUpsContentHeightKey.self,
                                        value: proxy.size.height
                                    )
                                }
                            )
                        }
                        .frame(height: expandedScrollHeight)
                        .scrollBounceBehavior(.basedOnSize)
                        .scrollIndicators(.automatic)
                        .onPreferenceChange(FollowUpsContentHeightKey.self) { newHeight in
                            if abs(newHeight - measuredListHeight) > 0.5 {
                                measuredListHeight = newHeight
                            }
                        }

                        Divider()
                            .overlay(KorgiTheme.border.opacity(0.55))
                    }
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .move(edge: .bottom))
                    )
                }

                Button {
                    withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "clock.badge.checkmark")
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.primary)
                            .accessibilityHidden(true)

                        Text("\(followUps.count)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.primarySoft, in: Capsule())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(nextFollowUp.title)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)

                            Text(formattedFollowUpDate(nextFollowUp.scheduledFor))
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)

                        Image(systemName: "chevron.up")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat.follow_ups.toggle")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
        .onChange(of: chatId) { _, _ in
            isExpanded = false
            measuredListHeight = 0
        }
        .onChange(of: followUps.count) { _, newCount in
            if newCount <= 1 {
                isExpanded = false
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86), value: isExpanded)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: followUps.map(\.jobId))
    }

    private func followUpRow(_ followUp: PendingFollowUp) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "clock.badge.checkmark")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.primary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(followUp.title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)

                Text(formattedFollowUpDate(followUp.scheduledFor))
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            Button {
                onCancel(followUp)
            } label: {
                Text(NSLocalizedString("chat.follow_ups.cancel_button", comment: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isOffline)
            .accessibilityLabel(NSLocalizedString("chat.follow_ups.cancel", comment: ""))
            .accessibilityIdentifier("chat.follow_up.cancel.\(followUp.jobId)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func formattedFollowUpDate(_ date: Date) -> String {
        date.formatted(date: .abbreviated, time: .shortened)
    }
}
