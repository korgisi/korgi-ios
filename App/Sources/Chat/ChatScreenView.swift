import KorgiCore
import PhotosUI
import SwiftUI
import UIKit

private enum ActiveAttachmentSheet: Identifiable {
    case camera
    case files
    case quickLook(url: URL, title: String)
    case exportFile(url: URL)
    case share(url: URL)

    var id: String {
        switch self {
        case .camera: "camera"
        case .files: "files"
        case .quickLook(let url, _): "ql:\(url.path)"
        case .exportFile(let url): "export:\(url.path)"
        case .share(let url): "share:\(url.path)"
        }
    }
}

private enum ActiveChatDetailSheet: Identifiable {
    case runInspector(runId: String)
    case sources(id: UUID, items: [SourceCitation])
    case storedActivity(id: UUID, presentation: AssistantTurnPresentation, runId: String?, canInspectRun: Bool)
    case liveActivity
    case selectText(id: UUID, text: String)
    case artifact(InlineArtifactCardData)

    var id: String {
        switch self {
        case .runInspector(let runId): "run:\(runId)"
        case .sources(let id, _): "sources:\(id.uuidString)"
        case .storedActivity(let id, _, _, _): "activity:\(id.uuidString)"
        case .liveActivity: "activity:live"
        case .selectText(let id, _): "select-text:\(id.uuidString)"
        case .artifact(let card): "artifact:\(card.artifactId):v\(card.version)"
        }
    }
}

struct ChatScreenView: View {
    @Bindable var controller: AppSessionController
    @Bindable var viewModel: ChatViewModel
    let showDrawerButton: Bool
    let onOpenDrawer: () -> Void
    let onOpenNotifications: () -> Void
    let onCreateBotTapped: () -> Void
    let onEditBotTapped: (BotSummary) -> Void
    let onManageBotMemoryTapped: (BotSummary) -> Void
    let onResetBotConversationTapped: (BotSummary) -> Void
    let onTapModelPicker: () -> Void
    let onOpenGoalLimitsSettings: () -> Void
    let onOpenBranchedChat: (ChatDetail) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var botEmojiSize: CGFloat = 52
    @ScaledMetric(relativeTo: .largeTitle) private var incognitoHeroSize: CGFloat = 42
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var isNearBottom: Bool = true
    @State private var isOverscrolledPastBottom: Bool = false
    @State private var isContentOverflowing: Bool = false
    @State private var shouldAutoFollowStream: Bool = true
    @State private var isUserScrolling: Bool = false
    @State private var isJumpingToBottom: Bool = false
    @State private var jumpToBottomTrigger: Int = 0
    @State private var isBottomSnapScheduled: Bool = false
    @State private var isOverscrollClampScheduled: Bool = false
    @State private var isPendingScrollScheduled: Bool = false
    @State private var isRestoringOlderPageAnchor: Bool = false
    @State private var olderPageAnchorMessageId: String?
    @State private var hasConsumedCustomScrollTarget: Bool = false
    @State private var scrollStateChatId: String?
    @State private var initialScrolledChatId: String?
    @State private var fallbackViewportHeight: CGFloat = 0
    @State private var fallbackContentHeight: CGFloat = 0
    @State private var isPhotosPickerPresented = false
    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var activeAttachmentSheet: ActiveAttachmentSheet?
    @State private var activeDetailSheet: ActiveChatDetailSheet?
    @State private var isPreparingFileAction = false
    @State private var fileActionError: String?
    @State private var showResetBotConfirm = false
    @State private var isFollowUpsExpanded = false
    @State private var followUpsAnchorHeight: CGFloat = 0

    private let bottomAnchorID = "korgi-chat-bottom-anchor"
    private let goalBannerAnchorID = "korgi-chat-goal-banner"
    private let waitingInputAnchorID = "korgi-chat-waiting-input"

    private var hasTopStatusBanners: Bool {
        viewModel.isOffline
            || (viewModel.isIncognito && !viewModel.canToggleIncognito)
            || viewModel.hasVisibleGoalBanner
    }

    var body: some View {
        Group {
            if viewModel.hasMessages || !viewModel.displayPendingRequests.isEmpty || !viewModel.unattachedAnsweredOpenUIRequests.isEmpty {
                messagesScrollView
            } else if viewModel.isExistingChat && !viewModel.hasResolvedInitialMessages {
                loadingChatView
            } else {
                emptyStateView
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .top, spacing: 0) {
            if hasTopStatusBanners {
                VStack(spacing: 0) {
                    if viewModel.isOffline {
                        OfflineBannerView {
                            Task { await viewModel.handleForegroundResume() }
                        }
                    }

                    if viewModel.isIncognito && !viewModel.canToggleIncognito {
                        incognitoLockedBar
                    }

                    if viewModel.hasVisibleGoalBanner {
                        GoalProgressBannerView(
                            goal: viewModel.visibleGoalBannerGoal,
                            fallbackStatus: viewModel.activeGoalStatus,
                            todos: viewModel.todos,
                            todoProgress: viewModel.goalTodoProgress,
                            isHighlighted: viewModel.isGoalBannerHighlighted,
                            isActionInFlight: viewModel.isGoalActionInFlight,
                            isOffline: viewModel.isOffline,
                            actionError: viewModel.goalActionError,
                            onPause: {
                                Task { await viewModel.pauseActiveGoal() }
                            },
                            onResume: { extendBudget in
                                Task { await viewModel.resumeActiveGoal(extendBudget: extendBudget) }
                            },
                            onCancel: { goalId in
                                Task { await viewModel.cancelGoal(id: goalId) }
                            },
                            onDismissTerminal: {
                                viewModel.dismissTerminalGoalBanner()
                            },
                            onDismissError: {
                                viewModel.dismissGoalActionError()
                            },
                            onOpenGoalLimitsSettings: onOpenGoalLimitsSettings
                        )
                    }
                }
                .zIndex(1)
            }
        }
        .modifier(
            FollowUpsOverlayHostModifier(
                isExpanded: $isFollowUpsExpanded,
                followUps: viewModel.pendingFollowUps,
                bottomInsetOffset: followUpsAnchorHeight,
                chatId: viewModel.chatId,
                isOffline: viewModel.isOffline,
                reduceMotion: reduceMotion,
                onCancel: { followUp in
                    Task { await viewModel.cancelFollowUp(followUp) }
                }
            )
        )
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ChatComposerView(
                viewModel: viewModel,
                availableModels: controller.models,
                isFollowUpsExpanded: $isFollowUpsExpanded,
                followUpsAnchorHeight: $followUpsAnchorHeight,
                onPickPhotoLibrary: {
                    KeyboardDismiss.dismiss()
                    isPhotosPickerPresented = true
                },
                onPickCamera: {
                    KeyboardDismiss.dismiss()
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        activeAttachmentSheet = .camera
                    } else {
                        viewModel.attachmentError = NSLocalizedString("chat.attachments.error.camera_unavailable", comment: "")
                    }
                },
                onPickFiles: {
                    KeyboardDismiss.dismiss()
                    activeAttachmentSheet = .files
                },
                onTapModelPicker: onTapModelPicker
            )
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if isPreparingFileAction {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                            .tint(KorgiTheme.primary)
                        Text(NSLocalizedString("chat.attachments.preparing", comment: ""))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.1), radius: 8, y: 2)
                }

                if let toast = viewModel.toast {
                    KorgiToastBanner(message: toast.message, systemImage: toast.systemImage)
                }
            }
            .padding(.top, 10)
            .padding(.horizontal, 16)
            .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.12), value: viewModel.toast)
        }
        .navigationTitle(viewModel.activeBot?.name ?? viewModel.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .overlay(alignment: .top) {
            ChatHeaderBlurGradientOverlay()
        }
        .toolbar {
            if showDrawerButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        KeyboardDismiss.dismiss()
                        onOpenDrawer()
                    } label: {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("chat.nav.drawer", comment: ""))
                    .accessibilityIdentifier("chat.drawer_button")
                }
            }

            if let bot = viewModel.activeBot {
                ToolbarItem(placement: .principal) {
                    Button {
                        if hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        onEditBotTapped(bot)
                    } label: {
                        HStack(spacing: 7) {
                            BotAvatarCircle(avatar: bot.avatar, size: 24)
                            Text(bot.name)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(KorgiTheme.textMuted)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(bot.name), \(NSLocalizedString("bots.action.edit", comment: ""))")
                    .accessibilityIdentifier("chat.bot_header_button")
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                NotificationsBellToolbarButton(
                    unreadCount: controller.unreadNotificationCount,
                    action: onOpenNotifications
                )

                if let bot = viewModel.activeBot {
                    Menu {
                        Button {
                            onEditBotTapped(bot)
                        } label: {
                            Label(
                                NSLocalizedString("bots.action.edit", comment: ""),
                                systemImage: "slider.horizontal.3"
                            )
                        }

                        Button {
                            onManageBotMemoryTapped(bot)
                        } label: {
                            Label(
                                NSLocalizedString("bots.action.manage_memory", comment: ""),
                                systemImage: "brain.head.profile"
                            )
                        }

                        Divider()

                        Button(role: .destructive) {
                            showResetBotConfirm = true
                        } label: {
                            Label(
                                NSLocalizedString("bots.action.reset_conversation", comment: ""),
                                systemImage: "arrow.counterclockwise"
                            )
                        }
                        .disabled(viewModel.isStreaming || viewModel.isOffline)
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("bots.action.more", comment: ""))
                    .accessibilityIdentifier("chat.bot_menu_button")
                } else {
                    incognitoToolbarButton

                    Menu {
                        Button {
                            KeyboardDismiss.dismiss()
                            if hapticsEnabled {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            viewModel.resetForNewChat()
                        } label: {
                            Label(
                                NSLocalizedString("chat.nav.new_chat", comment: ""),
                                systemImage: "square.and.pencil"
                            )
                        }

                        Button {
                            KeyboardDismiss.dismiss()
                            if hapticsEnabled {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            }
                            onCreateBotTapped()
                        } label: {
                            Label(
                                NSLocalizedString("chat.nav.new_bot", comment: ""),
                                systemImage: "sparkles"
                            )
                        }
                        .disabled(viewModel.isOffline)
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("chat.nav.new_menu", comment: ""))
                    .accessibilityIdentifier("chat.new_menu_button")
                }
            }
        }
        .alert(
            NSLocalizedString("bots.reset.title", comment: ""),
            isPresented: $showResetBotConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("bots.reset.confirm", comment: ""), role: .destructive) {
                if let bot = viewModel.activeBot {
                    onResetBotConversationTapped(bot)
                }
            }
        } message: {
            Text(
                String(
                    format: NSLocalizedString("bots.reset.message", comment: ""),
                    viewModel.activeBot?.name ?? ""
                )
            )
        }
        .task(id: viewModel.chatId) {
            await viewModel.openChat()
        }
        .onChange(of: controller.lastChatUpdatedSignal) { _, signal in
            guard let signal, signal.chatId == viewModel.chatId else { return }
            Task { await viewModel.syncLiveMetadata() }
        }
        .onChange(of: controller.lastRunStatusSignal) { _, signal in
            guard let signal, signal.chatId == viewModel.chatId else { return }
            Task { await viewModel.applyRunStatus(signal) }
        }
        .onChange(of: controller.lastGoalUpdatedSignal) { _, signal in
            guard let signal, signal.chatId == viewModel.chatId else { return }
            viewModel.applyGoalUpdated(signal)
        }
        .onChange(of: controller.lastRealtimeReconnectSignal) { _, signal in
            guard signal != nil else { return }
            Task { await viewModel.handleForegroundResume() }
        }
        .onChange(of: controller.lastForegroundResumeSignal) { _, signal in
            guard signal != nil else { return }
            Task { await viewModel.handleForegroundResume() }
        }
        .onChange(of: controller.isRealtimeConnected) { _, connected in
            guard connected, viewModel.isOffline else { return }
            Task { await viewModel.handleForegroundResume() }
        }
        .onChange(of: controller.lastBookmarkChangedSignal) { _, signal in
            guard let signal else { return }
            viewModel.applyBookmarkChange(signal)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                viewModel.disconnectStream()
            }
        }
        .onDisappear {
            viewModel.disconnectStream()
        }
        .photosPicker(
            isPresented: $isPhotosPickerPresented,
            selection: $selectedPhotoItems,
            maxSelectionCount: max(1, viewModel.remainingAttachmentSlots),
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: selectedPhotoItems) { _, items in
            guard !items.isEmpty else { return }
            selectedPhotoItems = []
            Task {
                var prepared: [Result<PreparedAttachment, AttachmentValidationError>] = []
                for item in items {
                    prepared.append(await AttachmentPreprocessor.prepare(photoItem: item))
                }
                viewModel.enqueuePreparedAttachments(prepared)
            }
        }
        .sheet(item: $activeAttachmentSheet) { sheet in
            switch sheet {
            case .camera:
                CameraCapturePicker(
                    onCapture: { result in
                        activeAttachmentSheet = nil
                        Task {
                            let prepared: Result<PreparedAttachment, AttachmentValidationError>
                            switch result {
                            case .image(let image):
                                prepared = await AttachmentPreprocessor.prepare(cameraImage: image)
                            case .video(let url):
                                prepared = await AttachmentPreprocessor.prepare(fileURL: url)
                            }
                            viewModel.enqueuePreparedAttachments([prepared])
                        }
                    },
                    onCancel: {
                        activeAttachmentSheet = nil
                    }
                )
                .ignoresSafeArea()

            case .files:
                DocumentPickerView(
                    allowsMultipleSelection: true,
                    onPick: { urls in
                        activeAttachmentSheet = nil
                        Task {
                            var prepared: [Result<PreparedAttachment, AttachmentValidationError>] = []
                            for url in urls {
                                prepared.append(await AttachmentPreprocessor.prepare(fileURL: url))
                            }
                            viewModel.enqueuePreparedAttachments(prepared)
                        }
                    },
                    onCancel: {
                        activeAttachmentSheet = nil
                    }
                )
                .ignoresSafeArea()

            case .quickLook(let url, let title):
                QuickLookPreviewSheet(fileURL: url, title: title) {
                    activeAttachmentSheet = nil
                }
                .ignoresSafeArea()

            case .exportFile(let url):
                DocumentExportPicker(fileURL: url) {
                    activeAttachmentSheet = nil
                }
                .ignoresSafeArea()

            case .share(let url):
                ShareSheetView(items: [url])
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: $activeDetailSheet) { sheet in
            switch sheet {
            case .runInspector(let runId):
                RunInspectorSheetView(controller: controller, runId: runId)
            case .sources(_, let items):
                SourcesSheetView(sources: items)
            case .storedActivity(_, let presentation, let runId, let canInspectRun):
                TurnActivitySheetView(
                    presentation: presentation,
                    controller: controller,
                    runId: runId,
                    canInspectRun: canInspectRun && !viewModel.isOffline,
                    isStreaming: false
                )
            case .liveActivity:
                LiveTurnActivitySheetView(
                    viewModel: viewModel,
                    controller: controller
                )
            case .selectText(_, let text):
                SelectMessageTextSheetView(text: text) {
                    UIPasteboard.general.string = text
                    if hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    viewModel.showToast(
                        NSLocalizedString("chat.code.copied", comment: ""),
                        systemImage: "checkmark"
                    )
                }
            case .artifact(let card):
                ArtifactCanvasSheetView(
                    controller: controller,
                    artifactId: card.artifactId,
                    initialVersion: card.version,
                    initialTitle: card.title,
                    initialKind: card.kind,
                    initialLanguage: card.language,
                    initialChatId: viewModel.isExistingChat ? viewModel.chatId : nil,
                    liveArtifactVersion: viewModel.streamingTurn?.latestStreamedArtifactVersion(for: card.artifactId)
                )
            }
        }
        .alert(
            NSLocalizedString("chat.attachments.error.title", comment: ""),
            isPresented: Binding(
                get: { fileActionError != nil },
                set: { if !$0 { fileActionError = nil } }
            )
        ) {
            Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {
                fileActionError = nil
            }
        } message: {
            Text(fileActionError ?? "")
        }
    }

    private var attachmentActions: AttachmentActions {
        AttachmentActions(
            onPreview: { attachment in
                openFileAction(attachment, mode: .preview)
            },
            onDownload: { attachment in
                openFileAction(attachment, mode: .download)
            },
            onShare: { attachment in
                openFileAction(attachment, mode: .share)
            }
        )
    }

    private enum FileActionMode {
        case preview
        case download
        case share
    }

    private func openFileAction(_ attachment: ChatFileAttachment, mode: FileActionMode) {
        guard !isPreparingFileAction else { return }
        isPreparingFileAction = true
        Task {
            defer { isPreparingFileAction = false }
            do {
                let localURL = try await controller.attachmentTransferManager.downloadToTemporaryFile(
                    for: attachment,
                    forDownload: mode == .download
                )
                switch mode {
                case .preview:
                    activeAttachmentSheet = .quickLook(url: localURL, title: attachment.filename)
                case .download:
                    activeAttachmentSheet = .exportFile(url: localURL)
                case .share:
                    activeAttachmentSheet = .share(url: localURL)
                }
            } catch {
                fileActionError = error.localizedDescription
            }
        }
    }

    // MARK: - Navigation Incognito Toggle

    @ViewBuilder
    private var incognitoToolbarButton: some View {
        if viewModel.canToggleIncognito {
            Button {
                viewModel.isIncognito.toggle()
            } label: {
                Image(systemName: "eyeglasses")
                    .fontWeight(viewModel.isIncognito ? .bold : .regular)
                    .foregroundStyle(viewModel.isIncognito ? KorgiTheme.incognito : KorgiTheme.textPrimary)
            }
            .accessibilityLabel(NSLocalizedString("chat.incognito.toggle", comment: ""))
            .accessibilityValue(
                viewModel.isIncognito
                    ? NSLocalizedString("a11y.incognito.on", comment: "")
                    : NSLocalizedString("a11y.incognito.off", comment: "")
            )
            .accessibilityAddTraits(viewModel.isIncognito ? .isSelected : [])
        } else if viewModel.isIncognito {
            Image(systemName: "eyeglasses")
                .fontWeight(.bold)
                .foregroundStyle(KorgiTheme.incognito)
                .accessibilityLabel(NSLocalizedString("chat.incognito.active", comment: ""))
        }
    }

    private var incognitoLockedBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "eyeglasses")
                .font(.caption)
            Text(NSLocalizedString("chat.incognito.banner", comment: ""))
                .font(.caption.weight(.medium))
            Spacer()
        }
        .foregroundStyle(KorgiTheme.incognito)
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }

    // MARK: - Loading & Empty States

    private var loadingChatView: some View {
        VStack {
            Spacer()
            ProgressView()
                .tint(KorgiTheme.primary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyStateView: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 16) {
                    if let bot = viewModel.activeBot {
                        VStack(spacing: 10) {
                            InteractiveBotAvatarView(
                                recipe: BotAvatarRecipe.resolve(from: bot.avatar),
                                size: max(96, botEmojiSize + 44),
                                isAttentive: !viewModel.composerText.isEmpty || viewModel.isStreaming
                            )
                            Text(bot.name)
                                .font(.title2.bold())
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .accessibilityAddTraits(.isHeader)
                            BotModelBadgeView(
                                modelId: bot.defaultModelId,
                                availableModels: controller.models
                            )
                            let summaryText = (bot.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                                ? bot.description
                                : bot.persona
                            if let summaryText, !summaryText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                Text(summaryText)
                                    .font(.subheadline)
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                                    .lineLimit(3)
                            }
                        }
                        .padding(.horizontal, 24)
                    } else {
                        VStack(spacing: 12) {
                            if viewModel.isIncognito {
                                Image(systemName: "eyeglasses")
                                    .font(.system(size: incognitoHeroSize))
                                    .foregroundStyle(KorgiTheme.incognito)
                                    .accessibilityHidden(true)
                                Text(NSLocalizedString("chat.incognito.banner", comment: ""))
                                    .font(.subheadline)
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .multilineTextAlignment(.center)
                            } else {
                                Image("LaunchLogo")
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(height: 88)
                                    .opacity(colorScheme == .dark ? 0.22 : 0.18)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 24)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            .scrollDismissesKeyboard(.immediately)
            .modifier(SoftTopScrollEdgeModifier())
        }
    }

    // MARK: - Scrollable Message List

    private var messagesScrollView: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottomTrailing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        Color.clear
                            .frame(height: 1)
                            .id(goalBannerAnchorID)

                        if viewModel.hasMoreMessages {
                            olderMessagesHeader(proxy: proxy)
                        }

                        ForEach(viewModel.visibleStoredMessages) { message in
                            let answeredUI = viewModel.answeredOpenUIRequests(for: message)
                            if !answeredUI.isEmpty {
                                ForEach(answeredUI) { answeredRequest in
                                    pendingRequestCard(answeredRequest)
                                        .id(Self.pendingRequestAnchorID(for: answeredRequest.id))
                                }
                            }

                            StoredMessageRow(
                                message: message,
                                transferManager: controller.attachmentTransferManager,
                                attachmentActions: attachmentActions,
                                knownBots: controller.cachedBots,
                                isIncognito: viewModel.isIncognito,
                                showAssistantActions: viewModel.shouldShowAssistantActions(for: message),
                                isOffline: viewModel.isOffline,
                                canReply: viewModel.canReply(message: message),
                                canRetry: viewModel.canRetry(message: message),
                                canBranch: viewModel.canBranch(message: message),
                                canInspectRun: viewModel.canInspectRun(for: message),
                                isBranching: viewModel.isBranching,
                                thoughtDurationSeconds: viewModel.thoughtDurationSeconds(for: message),
                                failedTurnErrorText: viewModel.failedTurnErrorText(for: message),
                                onReplyMessage: { msg in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    viewModel.beginReply(to: msg)
                                },
                                onTapQuotedMessage: { messageId in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    viewModel.scrollToQuotedMessage(id: messageId)
                                },
                                onCopyMessage: { msg in
                                    let text = msg.plainTextContent
                                    guard !text.isEmpty else { return }
                                    UIPasteboard.general.string = text
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    viewModel.showToast(
                                        NSLocalizedString("chat.code.copied", comment: ""),
                                        systemImage: "checkmark"
                                    )
                                },
                                onSelectText: { msg in
                                    let text = msg.plainTextContent
                                    guard !text.isEmpty else { return }
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    activeDetailSheet = .selectText(id: UUID(), text: text)
                                },
                                onRetryMessage: { msg in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    }
                                    Task { await viewModel.retryAssistantTurn(for: msg) }
                                },
                                onBranchMessage: { msg in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    }
                                    Task {
                                        if let branched = await viewModel.branchChat(at: msg) {
                                            let seededDetail = viewModel.seededBranchedDetail(
                                                for: branched,
                                                upTo: msg.id
                                            )
                                            onOpenBranchedChat(seededDetail)
                                        }
                                    }
                                },
                                onToggleBookmark: { msg in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    Task { await viewModel.toggleBookmark(for: msg) }
                                },
                                onInspectRun: { runId in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    activeDetailSheet = .runInspector(runId: runId)
                                },
                                onOpenSources: { sources in
                                    activeDetailSheet = .sources(id: UUID(), items: sources)
                                },
                                onOpenActivity: { presentation in
                                    activeDetailSheet = .storedActivity(
                                        id: UUID(),
                                        presentation: presentation,
                                        runId: message.runId,
                                        canInspectRun: viewModel.canInspectRun(for: message)
                                    )
                                },
                                onOpenArtifact: { card in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    activeDetailSheet = .artifact(card)
                                }
                            )
                            .padding(viewModel.highlightedMessageId == message.id ? 8 : 0)
                            .background(
                                viewModel.highlightedMessageId == message.id
                                    ? KorgiTheme.primarySoft.opacity(0.65)
                                    : Color.clear,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .stroke(
                                        viewModel.highlightedMessageId == message.id
                                            ? KorgiTheme.primary.opacity(0.55)
                                            : Color.clear,
                                        lineWidth: 1.25
                                    )
                            )
                            .animation(
                                reduceMotion ? nil : .easeInOut(duration: 0.25),
                                value: viewModel.highlightedMessageId == message.id
                            )
                            .id(message.id)
                        }

                        let answeredRequests = viewModel.answeredDisplayRequests
                        if !answeredRequests.isEmpty {
                            ForEach(answeredRequests) { request in
                                pendingRequestCard(request)
                                    .id(Self.pendingRequestAnchorID(for: request.id))
                            }
                        }

                        let unattachedAnsweredUI = viewModel.unattachedAnsweredOpenUIRequests
                        if !unattachedAnsweredUI.isEmpty {
                            ForEach(unattachedAnsweredUI) { answeredRequest in
                                pendingRequestCard(answeredRequest)
                                    .id(Self.pendingRequestAnchorID(for: answeredRequest.id))
                            }
                        }

                        if let streamingTurn = viewModel.streamingTurn {
                            let streamingAnsweredUI = viewModel.streamingAnsweredOpenUIRequests
                            if !streamingAnsweredUI.isEmpty {
                                ForEach(streamingAnsweredUI) { answeredRequest in
                                    pendingRequestCard(answeredRequest)
                                        .id(Self.pendingRequestAnchorID(for: answeredRequest.id))
                                }
                            }

                            StreamingAssistantRow(
                                turn: streamingTurn,
                                transferManager: controller.attachmentTransferManager,
                                attachmentActions: attachmentActions,
                                knownBots: controller.cachedBots,
                                elapsedSeconds: viewModel.currentStreamingElapsedSeconds,
                                frozenThoughtDurationSeconds: viewModel.streamingThoughtDurationSeconds,
                                streamingStartedAt: viewModel.streamingTurnStartedAt,
                                onOpenSources: { sources in
                                    activeDetailSheet = .sources(id: UUID(), items: sources)
                                },
                                onOpenActivity: {
                                    activeDetailSheet = .liveActivity
                                },
                                onOpenArtifact: { card in
                                    if hapticsEnabled {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    }
                                    activeDetailSheet = .artifact(card)
                                }
                            )
                            .id("streaming-assistant-turn")
                        }

                        let activeInlineRequests = viewModel.activeInlinePendingRequests
                        if !activeInlineRequests.isEmpty {
                            ForEach(activeInlineRequests) { request in
                                pendingRequestCard(request)
                                    .id(Self.pendingRequestAnchorID(for: request.id))
                            }
                        } else if viewModel.waitingInputRunId != nil && !viewModel.showsDockedPermissionCard {
                            waitingInputBanner
                                .id(waitingInputAnchorID)
                        }

                        if viewModel.interruptedRunId != nil && !viewModel.isStreaming {
                            interruptedResumeBanner
                        }

                        if let errorText = viewModel.inlineError {
                            inlineStreamErrorCard(errorText)
                        }

                        Color.clear
                            .frame(height: 12)
                            .id(bottomAnchorID)
                            .modifier(
                                LegacyBottomAnchorModifier(
                                    onAppear: {
                                        isNearBottom = true
                                        if viewModel.pendingScrollTarget == nil && !hasConsumedCustomScrollTarget {
                                            shouldAutoFollowStream = true
                                        }
                                    },
                                    onDisappear: {
                                        guard isContentOverflowing else { return }
                                        isNearBottom = false
                                        if !viewModel.isStreaming {
                                            shouldAutoFollowStream = false
                                        }
                                    }
                                )
                            )
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .modifier(
                        LegacyHeightReaderModifier { height in
                            syncScrollStateForCurrentChatIfNeeded()
                            let grew = height > fallbackContentHeight + 1
                            let shrank = fallbackContentHeight > 0 && height < fallbackContentHeight - 1
                            fallbackContentHeight = height
                            updateFallbackOverflowState(
                                proxy: proxy,
                                shouldSnapToBottom: grew,
                                contentShrank: shrank
                            )
                        }
                    )
                }
                .id(viewModel.chatId)
                .modifier(
                    DefaultChatScrollAnchorModifier(
                        startsAtBottom: !viewModel.startedWithCustomScrollTarget
                    )
                )
                .modifier(
                    ChatScrollPositionBridgeModifier(
                        jumpToBottomTrigger: jumpToBottomTrigger,
                        reduceMotion: reduceMotion
                    )
                )
                .scrollDismissesKeyboard(.immediately)
                .modifier(SoftTopScrollEdgeModifier())
                .modifier(
                    ChatScrollObserverModifier(
                        onMetricsChange: { oldMetrics, newMetrics in
                            handleScrollMetricsChange(old: oldMetrics, new: newMetrics, proxy: proxy)
                        },
                        onScrollPhaseChange: { phase in
                            switch phase {
                            case .interacting:
                                isJumpingToBottom = false
                                isUserScrolling = true
                                hasConsumedCustomScrollTarget = false
                                if !isNearBottom {
                                    shouldAutoFollowStream = false
                                }
                            case .decelerating:
                                if isJumpingToBottom {
                                    isUserScrolling = false
                                } else {
                                    isUserScrolling = true
                                    hasConsumedCustomScrollTarget = false
                                    if !isNearBottom {
                                        shouldAutoFollowStream = false
                                    }
                                }
                            case .animating:
                                isUserScrolling = false
                            case .idle:
                                isUserScrolling = false
                                if isJumpingToBottom {
                                    if !isNearBottom && isContentOverflowing {
                                        scrollToBottom(proxy: proxy, animated: false)
                                    }
                                    isJumpingToBottom = false
                                }
                            }
                        },
                        onLegacyViewportHeightChange: { height in
                            let shrank = fallbackViewportHeight > 0 && height < fallbackViewportHeight - 1
                            fallbackViewportHeight = height
                            updateFallbackOverflowState(proxy: proxy, shouldSnapToBottom: shrank)
                        }
                    )
                )
                .onChange(of: viewModel.chatId) { _, _ in
                    syncScrollStateForCurrentChatIfNeeded()
                    if viewModel.pendingScrollTarget != nil {
                        schedulePendingScroll(proxy: proxy)
                    } else {
                        scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
                    }
                }
                .onChange(of: viewModel.isStreaming) { wasStreaming, isStreaming in
                    if !wasStreaming
                        && isStreaming
                        && viewModel.pendingScrollTarget == nil
                        && !hasConsumedCustomScrollTarget
                    {
                        if shouldAutoFollowStream || isNearBottom {
                            shouldAutoFollowStream = true
                            scheduleBottomSnap(proxy: proxy, animated: true, retriesRemaining: 1)
                        }
                    }
                }
                .onChange(of: viewModel.streamingTurn != nil) { hadStreamingTurn, hasStreamingTurn in
                    if !hadStreamingTurn
                        && hasStreamingTurn
                        && viewModel.pendingScrollTarget == nil
                        && !hasConsumedCustomScrollTarget
                    {
                        if shouldAutoFollowStream || isNearBottom {
                            shouldAutoFollowStream = true
                            scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
                        }
                    }
                }
                .onChange(of: viewModel.visibleStoredMessages.count) { _, _ in
                    if viewModel.pendingScrollTarget != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    } else if shouldAutoFollowStream {
                        let alreadyInitialized = initialScrolledChatId == viewModel.chatId
                        if isContentOverflowing {
                            initialScrolledChatId = viewModel.chatId
                            scrollToBottom(proxy: proxy, animated: alreadyInitialized)
                        }
                        scheduleBottomSnap(proxy: proxy, animated: alreadyInitialized, retriesRemaining: 1)
                    }
                }
                .onChange(of: viewModel.displayPendingRequests.map(\.id)) { _, _ in
                    if viewModel.pendingScrollTarget != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    } else if shouldAutoFollowStream {
                        scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
                    }
                }
                .onChange(of: viewModel.activeDisplayPendingRequests.map(\.id)) { oldIds, newIds in
                    guard newIds.count < oldIds.count, viewModel.pendingScrollTarget == nil else { return }
                    if newIds.isEmpty && !hasConsumedCustomScrollTarget && (isNearBottom || isOverscrolledPastBottom || viewModel.isStreaming) {
                        shouldAutoFollowStream = true
                    }
                    if (shouldAutoFollowStream && !hasConsumedCustomScrollTarget) || isOverscrolledPastBottom || !isContentOverflowing {
                        scheduleOverscrollClamp(proxy: proxy, animated: true)
                    }
                }
                .onChange(of: viewModel.hasLoadedChatFromServer) { _, loaded in
                    if loaded {
                        if viewModel.pendingScrollTarget != nil {
                            performPendingScrollIfReady(proxy: proxy)
                        } else if shouldAutoFollowStream && !isUserScrolling {
                            scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
                        }
                    }
                }
                .onChange(of: viewModel.isLoadingChat) { _, loading in
                    if !loading && viewModel.pendingScrollTarget != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    }
                }
                .onChange(of: viewModel.isLoadingOlderMessages) { _, loading in
                    if !loading && viewModel.pendingScrollTarget != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    }
                }
                .onChange(of: viewModel.pendingScrollTarget) { _, target in
                    if target != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    }
                }
                .onChange(of: viewModel.streamingTurn?.combinedText.count) { _, _ in
                    if #unavailable(iOS 18.0) {
                        if shouldAutoFollowStream && isContentOverflowing {
                            scrollToBottom(proxy: proxy, animated: false)
                        }
                    }
                }
                .onAppear {
                    syncScrollStateForCurrentChatIfNeeded()
                    if viewModel.pendingScrollTarget != nil {
                        performPendingScrollIfReady(proxy: proxy)
                    } else if shouldAutoFollowStream {
                        scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
                    }
                }

                if isContentOverflowing && !isNearBottom {
                    Button {
                        if hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                        jumpToBottom(proxy: proxy)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                            .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 14)
                    .padding(.bottom, 10)
                    .zIndex(10)
                    .accessibilityLabel(NSLocalizedString("chat.scroll_to_latest", comment: ""))
                }
            }
        }
    }

    private func syncScrollStateForCurrentChatIfNeeded() {
        guard scrollStateChatId != viewModel.chatId else { return }
        scrollStateChatId = viewModel.chatId
        initialScrolledChatId = nil
        isContentOverflowing = false
        isNearBottom = true
        isOverscrolledPastBottom = false
        shouldAutoFollowStream = (viewModel.pendingScrollTarget == nil)
        hasConsumedCustomScrollTarget = false
        isUserScrolling = false
        isJumpingToBottom = false
        isBottomSnapScheduled = false
        isOverscrollClampScheduled = false
        isPendingScrollScheduled = false
        isRestoringOlderPageAnchor = false
        olderPageAnchorMessageId = nil
        fallbackContentHeight = 0
    }

    private func handleScrollMetricsChange(
        old: ChatScrollMetrics,
        new: ChatScrollMetrics,
        proxy: ScrollViewProxy
    ) {
        syncScrollStateForCurrentChatIfNeeded()

        let contentHeightChanged = new.roundedContentHeight != old.roundedContentHeight
        let overflowChanged = new.isOverflowing != old.isOverflowing
        let bottomInsetIncreased = new.roundedBottomInset > old.roundedBottomInset
        let layoutDrivenChange = contentHeightChanged || overflowChanged || bottomInsetIncreased

        if isContentOverflowing != new.isOverflowing {
            isContentOverflowing = new.isOverflowing
        }
        if isNearBottom != new.isNearBottom {
            isNearBottom = new.isNearBottom
        }
        if isOverscrolledPastBottom != new.isOverscrolledPastBottom {
            isOverscrolledPastBottom = new.isOverscrolledPastBottom
        }

        if new.isNearBottom {
            isJumpingToBottom = false
            if !shouldAutoFollowStream && viewModel.pendingScrollTarget == nil && !hasConsumedCustomScrollTarget {
                shouldAutoFollowStream = true
            }
        } else if isUserScrolling && !isJumpingToBottom {
            if shouldAutoFollowStream {
                shouldAutoFollowStream = false
            }
        } else if #unavailable(iOS 18.0) {
            if !viewModel.isStreaming && old.isNearBottom && !layoutDrivenChange && shouldAutoFollowStream {
                shouldAutoFollowStream = false
            }
        }

        if viewModel.pendingScrollTarget != nil {
            schedulePendingScroll(proxy: proxy)
            return
        }

        if new.isNearTop,
           !isRestoringOlderPageAnchor,
           initialScrolledChatId == viewModel.chatId,
           viewModel.hasLoadedChatFromServer,
           viewModel.hasMoreMessages,
           !viewModel.isLoadingOlderMessages,
           viewModel.olderMessagesError == nil,
           !viewModel.isOffline
        {
            triggerLoadOlderMessages(proxy: proxy)
            return
        }

        if new.isOverscrolledPastBottom,
           !isUserScrolling,
           layoutDrivenChange || !old.isOverscrolledPastBottom
        {
            scheduleOverscrollClamp(proxy: proxy, animated: true)
            return
        }

        if initialScrolledChatId != viewModel.chatId,
           new.isOverflowing,
           viewModel.hasMessages || !viewModel.displayPendingRequests.isEmpty
        {
            initialScrolledChatId = viewModel.chatId
            shouldAutoFollowStream = true
            if new.needsBottomSnap {
                scheduleBottomSnap(proxy: proxy, retriesRemaining: 1)
            }
            return
        }

        if shouldAutoFollowStream,
           !isUserScrolling,
           new.needsBottomSnap,
           layoutDrivenChange
        {
            scheduleBottomSnap(proxy: proxy)
        }
    }

    private func schedulePendingScroll(proxy: ScrollViewProxy) {
        guard !isPendingScrollScheduled else { return }
        isPendingScrollScheduled = true
        let targetChatId = viewModel.chatId
        DispatchQueue.main.async {
            isPendingScrollScheduled = false
            guard viewModel.chatId == targetChatId else { return }
            performPendingScrollIfReady(proxy: proxy)
        }
    }

    private func scheduleBottomSnap(
        proxy: ScrollViewProxy,
        animated: Bool = false,
        retriesRemaining: Int = 0
    ) {
        guard !isBottomSnapScheduled else { return }
        isBottomSnapScheduled = true
        let targetChatId = viewModel.chatId
        DispatchQueue.main.async {
            isBottomSnapScheduled = false
            guard viewModel.chatId == targetChatId,
                  viewModel.pendingScrollTarget == nil,
                  shouldAutoFollowStream,
                  !isUserScrolling,
                  isContentOverflowing
            else {
                return
            }
            initialScrolledChatId = targetChatId
            scrollToBottom(proxy: proxy, animated: animated)

            if retriesRemaining > 0 {
                DispatchQueue.main.async {
                    guard viewModel.chatId == targetChatId,
                          viewModel.pendingScrollTarget == nil,
                          shouldAutoFollowStream,
                          !isUserScrolling,
                          isContentOverflowing,
                          !isNearBottom
                    else {
                        return
                    }
                    scrollToBottom(proxy: proxy, animated: false)
                }
            }
        }
    }

    private func scheduleOverscrollClamp(proxy: ScrollViewProxy, animated: Bool) {
        guard !isOverscrollClampScheduled else { return }
        isOverscrollClampScheduled = true
        let targetChatId = viewModel.chatId
        DispatchQueue.main.async {
            isOverscrollClampScheduled = false
            guard viewModel.chatId == targetChatId,
                  !isUserScrolling,
                  !isContentOverflowing || isOverscrolledPastBottom || shouldAutoFollowStream
            else {
                return
            }
            scrollToVisibleContentAfterShrink(proxy: proxy, animated: animated)
        }
    }

    private func scrollToVisibleContentAfterShrink(proxy: ScrollViewProxy, animated: Bool) {
        if isContentOverflowing {
            scrollToBottom(proxy: proxy, animated: animated)
        } else if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(goalBannerAnchorID, anchor: .top)
            }
        } else {
            proxy.scrollTo(goalBannerAnchorID, anchor: .top)
        }
    }

    private func updateFallbackOverflowState(
        proxy: ScrollViewProxy,
        shouldSnapToBottom: Bool,
        contentShrank: Bool = false
    ) {
        syncScrollStateForCurrentChatIfNeeded()
        let overflowing = fallbackViewportHeight > 0 && fallbackContentHeight > fallbackViewportHeight + 1
        let wasOverflowing = isContentOverflowing
        isContentOverflowing = overflowing

        if !overflowing {
            isNearBottom = true
            if viewModel.pendingScrollTarget == nil && !hasConsumedCustomScrollTarget {
                shouldAutoFollowStream = true
            }
            if wasOverflowing || contentShrank {
                scrollToVisibleContentAfterShrink(proxy: proxy, animated: true)
            }
            return
        }

        if viewModel.pendingScrollTarget != nil {
            performPendingScrollIfReady(proxy: proxy)
            return
        }

        if initialScrolledChatId != viewModel.chatId, !viewModel.visibleStoredMessages.isEmpty {
            initialScrolledChatId = viewModel.chatId
            if !hasConsumedCustomScrollTarget {
                shouldAutoFollowStream = true
                scrollToBottom(proxy: proxy, animated: false)
            }
        } else if shouldAutoFollowStream && (!wasOverflowing || shouldSnapToBottom || contentShrank) {
            scrollToBottom(proxy: proxy, animated: false)
        }
    }

    private func jumpToBottom(proxy: ScrollViewProxy) {
        isJumpingToBottom = true
        isUserScrolling = false
        hasConsumedCustomScrollTarget = false
        shouldAutoFollowStream = true
        if #available(iOS 18.0, *) {
            jumpToBottomTrigger += 1
        } else {
            scrollToBottom(proxy: proxy, animated: true)
            scheduleBottomSnap(proxy: proxy, animated: false, retriesRemaining: 1)
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy, animated: Bool) {
        guard isContentOverflowing else { return }
        if animated && !reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(bottomAnchorID, anchor: .bottom)
            }
        } else {
            proxy.scrollTo(bottomAnchorID, anchor: .bottom)
        }
    }

    private static func pendingRequestAnchorID(for requestId: String) -> String {
        "korgi-pending-request-\(requestId)"
    }

    private func performPendingScrollIfReady(proxy: ScrollViewProxy) {
        guard let target = viewModel.pendingScrollTarget else { return }
        switch target {
        case .goalBanner:
            _ = viewModel.consumePendingScrollTarget()
            initialScrolledChatId = viewModel.chatId
            hasConsumedCustomScrollTarget = true
            shouldAutoFollowStream = false
            withAnimation(.easeOut(duration: 0.25)) {
                proxy.scrollTo(goalBannerAnchorID, anchor: .top)
            }
        case .pendingRequest(let requestId):
            let dockedPermissions = viewModel.activeDockedPermissionRequests
            if let requestId, dockedPermissions.contains(where: { $0.id == requestId }) {
                _ = viewModel.consumePendingScrollTarget()
                viewModel.selectDockedPermissionRequest(requestId)
                viewModel.highlightPendingRequest(requestId)
                initialScrolledChatId = viewModel.chatId
                hasConsumedCustomScrollTarget = true
                shouldAutoFollowStream = false
                return
            }
            if requestId == nil, let firstDocked = dockedPermissions.first {
                _ = viewModel.consumePendingScrollTarget()
                viewModel.selectDockedPermissionRequest(firstDocked.id)
                viewModel.highlightPendingRequest(firstDocked.id)
                initialScrolledChatId = viewModel.chatId
                hasConsumedCustomScrollTarget = true
                shouldAutoFollowStream = false
                return
            }
            let visibleRequests = viewModel.activeInlinePendingRequests
            if let requestId, viewModel.renderedRequestCardIds.contains(requestId) {
                _ = viewModel.consumePendingScrollTarget()
                viewModel.highlightPendingRequest(requestId)
                initialScrolledChatId = viewModel.chatId
                hasConsumedCustomScrollTarget = true
                shouldAutoFollowStream = false
                if reduceMotion {
                    proxy.scrollTo(Self.pendingRequestAnchorID(for: requestId), anchor: .center)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(Self.pendingRequestAnchorID(for: requestId), anchor: .center)
                    }
                }
            } else if viewModel.hasLoadedChatFromServer && !viewModel.isLoadingChat {
                _ = viewModel.consumePendingScrollTarget()
                initialScrolledChatId = viewModel.chatId
                let anchor = visibleRequests.first.map { Self.pendingRequestAnchorID(for: $0.id) }
                    ?? (viewModel.waitingInputRunId != nil ? waitingInputAnchorID : bottomAnchorID)
                hasConsumedCustomScrollTarget = (anchor != bottomAnchorID)
                shouldAutoFollowStream = anchor == bottomAnchorID
                guard anchor != bottomAnchorID || isContentOverflowing else { return }
                if reduceMotion {
                    proxy.scrollTo(anchor, anchor: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(anchor, anchor: .bottom)
                    }
                }
            }
        case .message(let messageId):
            if viewModel.visibleStoredMessages.contains(where: { $0.id == messageId }) {
                _ = viewModel.consumePendingScrollTarget()
                viewModel.highlightMessage(messageId)
                initialScrolledChatId = viewModel.chatId
                hasConsumedCustomScrollTarget = true
                shouldAutoFollowStream = false
                if reduceMotion {
                    proxy.scrollTo(messageId, anchor: .top)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        proxy.scrollTo(messageId, anchor: .top)
                    }
                }
            } else if viewModel.hasLoadedChatFromServer && !viewModel.isLoadingChat {
                if viewModel.hasMoreMessages && !viewModel.isOffline && viewModel.olderMessagesError == nil {
                    if !viewModel.isLoadingOlderMessages {
                        Task {
                            await viewModel.loadOlderMessagesUntil(messageId: messageId)
                        }
                    }
                } else if !viewModel.isLoadingOlderMessages {
                    _ = viewModel.consumePendingScrollTarget()
                    initialScrolledChatId = viewModel.chatId
                    hasConsumedCustomScrollTarget = false
                    shouldAutoFollowStream = true
                    if isContentOverflowing {
                        scrollToBottom(proxy: proxy, animated: true)
                    }
                }
            }
        }
    }

    // MARK: - Older Messages Pagination

    @ViewBuilder
    private func olderMessagesHeader(proxy: ScrollViewProxy) -> some View {
        HStack {
            Spacer()
            if viewModel.isLoadingOlderMessages {
                ProgressView()
                    .controlSize(.small)
                    .tint(KorgiTheme.primary)
                    .padding(.vertical, 8)
            } else if let errorText = viewModel.olderMessagesError {
                HStack(spacing: 8) {
                    Text(errorText)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Button(NSLocalizedString("chat.error.retry", comment: "")) {
                        triggerLoadOlderMessages(proxy: proxy)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .disabled(viewModel.isOffline)
                }
                .padding(.vertical, 6)
            } else if !viewModel.isOffline && !isContentOverflowing {
                Button(NSLocalizedString("chat.pagination.load_earlier", comment: "")) {
                    triggerLoadOlderMessages(proxy: proxy)
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)
                .padding(.vertical, 6)
            } else {
                Color.clear
                    .frame(height: 1)
                    .onAppear {
                        if #unavailable(iOS 18.0) {
                            guard !isRestoringOlderPageAnchor,
                                  initialScrolledChatId == viewModel.chatId,
                                  viewModel.hasLoadedChatFromServer,
                                  isContentOverflowing,
                                  !shouldAutoFollowStream
                            else {
                                return
                            }
                            triggerLoadOlderMessages(proxy: proxy)
                        }
                    }
            }
            Spacer()
        }
    }

    private func triggerLoadOlderMessages(proxy: ScrollViewProxy) {
        guard viewModel.hasMoreMessages,
              !viewModel.isLoadingOlderMessages,
              !viewModel.isOffline
        else {
            return
        }
        let anchorId = viewModel.visibleStoredMessages.first?.id
        let targetChatId = viewModel.chatId
        olderPageAnchorMessageId = anchorId
        isRestoringOlderPageAnchor = true
        shouldAutoFollowStream = false

        Task {
            let loaded = await viewModel.loadOlderMessages()
            guard viewModel.chatId == targetChatId else {
                isRestoringOlderPageAnchor = false
                olderPageAnchorMessageId = nil
                return
            }
            if loaded,
               let anchorId,
               viewModel.visibleStoredMessages.first?.id != anchorId
            {
                proxy.scrollTo(anchorId, anchor: .top)
                DispatchQueue.main.async {
                    guard viewModel.chatId == targetChatId else {
                        isRestoringOlderPageAnchor = false
                        olderPageAnchorMessageId = nil
                        return
                    }
                    proxy.scrollTo(anchorId, anchor: .top)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        if olderPageAnchorMessageId == anchorId {
                            isRestoringOlderPageAnchor = false
                            olderPageAnchorMessageId = nil
                        }
                    }
                }
            } else {
                isRestoringOlderPageAnchor = false
                olderPageAnchorMessageId = nil
            }
        }
    }

    // MARK: - Run Status & Error Banners

    @ViewBuilder
    private func pendingRequestCard(_ request: PendingRunRequest) -> some View {
        let isHighlighted = viewModel.highlightedRequestId == request.id
        let state = viewModel.submissionState(for: request.id)

        switch request.kind {
        case .permission:
            PendingPermissionCardView(
                request: request,
                payload: PermissionRequestPayload.parse(from: request),
                submissionState: state,
                isHighlighted: isHighlighted,
                isOffline: viewModel.isOffline,
                onDecide: { decision in
                    if hapticsEnabled {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    }
                    Task {
                        await viewModel.submitPermissionDecision(decision, for: request)
                    }
                }
            )
        case .question:
            if let uiSource = request.openUISource,
               let document = try? OpenUIParser.parse(uiSource)
            {
                let uiDraftBinding = Binding<OpenUIFormDraft>(
                    get: { viewModel.openUIDraft(for: request, document: document) },
                    set: { viewModel.updateOpenUIDraft($0, for: request.id) }
                )
                PendingOpenUICardView(
                    request: request,
                    document: document,
                    draft: uiDraftBinding,
                    submissionState: state,
                    isHighlighted: isHighlighted,
                    isOffline: viewModel.isOffline,
                    onSubmit: { buttonLabel, buttonValue in
                        if hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        }
                        Task {
                            await viewModel.submitOpenUIAnswer(
                                for: request,
                                document: document,
                                buttonLabel: buttonLabel,
                                buttonValue: buttonValue
                            )
                        }
                    }
                )
            } else {
                let payload = QuestionRequestPayload.parse(from: request.payload)
                let draftBinding = Binding<QuestionAnswerDraft>(
                    get: { viewModel.questionDraft(for: request) },
                    set: { viewModel.updateQuestionDraft($0, for: request.id) }
                )
                PendingQuestionCardView(
                    request: request,
                    payload: payload,
                    draft: draftBinding,
                    submissionState: state,
                    isHighlighted: isHighlighted,
                    isOffline: viewModel.isOffline,
                    onSubmit: {
                        if hapticsEnabled {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        }
                        Task {
                            await viewModel.submitQuestionAnswer(for: request)
                        }
                    }
                )
            }
        case .unknown:
            readOnlyUnknownRequestCard(request, isHighlighted: isHighlighted)
        }
    }

    private func readOnlyUnknownRequestCard(_ request: PendingRunRequest, isHighlighted: Bool) -> some View {
        let promptText = request.payload["prompt"]?.stringValue
            ?? request.payload["title"]?.stringValue
            ?? request.payload["question"]?.stringValue
            ?? request.payload["reason"]?.stringValue
            ?? NSLocalizedString("chat.waiting_input", comment: "")

        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(NSLocalizedString("chat.waiting_input", comment: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(promptText)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(14)
        .background(
            isHighlighted ? Color.orange.opacity(0.18) : KorgiTheme.surface,
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    isHighlighted ? Color.orange.opacity(0.85) : KorgiTheme.border.opacity(0.85),
                    lineWidth: isHighlighted ? 1.75 : 0.9
                )
        )
        .animation(.easeInOut(duration: 0.25), value: isHighlighted)
    }

    private var waitingInputBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .foregroundStyle(.orange)
            Text(NSLocalizedString("chat.waiting_input", comment: ""))
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)
            Spacer()
        }
        .padding(12)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private var interruptedResumeBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.arrow.trianglehead.2.clockwise.rotate.90")
                .foregroundStyle(.orange)
            Text(NSLocalizedString("chat.interrupted.message", comment: ""))
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)
            Spacer()
            Button(NSLocalizedString("chat.interrupted.resume", comment: "")) {
                Task { await viewModel.resumeInterruptedRun() }
            }
            .buttonStyle(.borderedProminent)
            .tint(KorgiTheme.primary)
            .controlSize(.small)
            .disabled(viewModel.isOffline)
        }
        .padding(12)
        .background(Color.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 12))
    }

    private func inlineStreamErrorCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 8) {
                Text(text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                if viewModel.lastFailedPrompt != nil {
                    Button(NSLocalizedString("chat.error.retry", comment: "")) {
                        Task { await viewModel.retryLastPrompt() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .disabled(viewModel.isOffline)
                }
            }
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ChatScrollMetrics: Equatable {
    let roundedContentHeight: Int
    let roundedBottomInset: Int
    let isOverflowing: Bool
    let isNearTop: Bool
    let isNearBottom: Bool
    let needsBottomSnap: Bool
    let isOverscrolledPastBottom: Bool

    @available(iOS 18.0, *)
    static func make(from geometry: ScrollGeometry) -> ChatScrollMetrics {
        let viewportHeight = geometry.containerSize.height
        let isOverflowing = viewportHeight > 0 && geometry.contentSize.height > viewportHeight + 1
        let maxScrolledY = max(0, geometry.contentSize.height - viewportHeight)
        let scrolledY = geometry.contentOffset.y + geometry.contentInsets.top
        let distanceFromBottom = max(0, maxScrolledY - scrolledY)
        let overscrollPastBottom = max(0, scrolledY - maxScrolledY)

        return ChatScrollMetrics(
            roundedContentHeight: Int(geometry.contentSize.height.rounded()),
            roundedBottomInset: Int(geometry.contentInsets.bottom.rounded()),
            isOverflowing: isOverflowing,
            isNearTop: isOverflowing && scrolledY <= 180,
            isNearBottom: !isOverflowing || distanceFromBottom <= 48,
            needsBottomSnap: isOverflowing && distanceFromBottom > 4,
            isOverscrolledPastBottom: viewportHeight > 0 && overscrollPastBottom > 4
        )
    }
}

private enum ChatScrollPhase {
    case idle
    case interacting
    case decelerating
    case animating
}

private struct FollowUpsOverlayHostModifier: ViewModifier {
    @Binding var isExpanded: Bool
    let followUps: [PendingFollowUp]
    let bottomInsetOffset: CGFloat
    let chatId: String
    let isOffline: Bool
    let reduceMotion: Bool
    let onCancel: (PendingFollowUp) -> Void

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if isExpanded && followUps.count > 1 {
                    ExpandedFollowUpsOverlayView(
                        followUps: followUps,
                        bottomInsetOffset: bottomInsetOffset,
                        isOffline: isOffline,
                        onCancel: onCancel,
                        onDismiss: {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84)) {
                                isExpanded = false
                            }
                        }
                    )
                    .zIndex(2)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
                }
            }
            .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.84), value: isExpanded)
            .onChange(of: chatId) { _, _ in
                isExpanded = false
            }
            .onChange(of: followUps.count) { _, newCount in
                if newCount <= 1 {
                    isExpanded = false
                }
            }
    }
}

private struct ChatScrollPositionBridgeModifier: ViewModifier {
    let jumpToBottomTrigger: Int
    let reduceMotion: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.modifier(
                ChatScrollPositionBridgeIOS18Modifier(
                    jumpToBottomTrigger: jumpToBottomTrigger,
                    reduceMotion: reduceMotion
                )
            )
        } else {
            content
        }
    }
}

@available(iOS 18.0, *)
private struct ChatScrollPositionBridgeIOS18Modifier: ViewModifier {
    let jumpToBottomTrigger: Int
    let reduceMotion: Bool

    @State private var position = ScrollPosition(idType: String.self)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: jumpToBottomTrigger) { _, _ in
                if reduceMotion {
                    position.scrollTo(edge: .bottom)
                } else {
                    withAnimation(.easeOut(duration: 0.25)) {
                        position.scrollTo(edge: .bottom)
                    }
                }
            }
    }
}

private struct ChatScrollObserverModifier: ViewModifier {
    let onMetricsChange: (ChatScrollMetrics, ChatScrollMetrics) -> Void
    let onScrollPhaseChange: (ChatScrollPhase) -> Void
    let onLegacyViewportHeightChange: (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
                .onScrollGeometryChange(for: ChatScrollMetrics.self) { geometry in
                    ChatScrollMetrics.make(from: geometry)
                } action: { oldMetrics, newMetrics in
                    onMetricsChange(oldMetrics, newMetrics)
                }
                .onScrollPhaseChange { _, newPhase in
                    switch newPhase {
                    case .interacting:
                        onScrollPhaseChange(.interacting)
                    case .decelerating:
                        onScrollPhaseChange(.decelerating)
                    case .animating:
                        onScrollPhaseChange(.animating)
                    default:
                        onScrollPhaseChange(.idle)
                    }
                }
        } else {
            content.background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear {
                            onLegacyViewportHeightChange(geometry.size.height)
                        }
                        .onChange(of: geometry.size.height) { _, newHeight in
                            onLegacyViewportHeightChange(newHeight)
                        }
                }
            }
        }
    }
}

private struct LegacyBottomAnchorModifier: ViewModifier {
    let onAppear: () -> Void
    let onDisappear: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
        } else {
            content
                .onAppear(perform: onAppear)
                .onDisappear(perform: onDisappear)
        }
    }
}

private struct LegacyHeightReaderModifier: ViewModifier {
    let onHeightChange: (CGFloat) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content
        } else {
            content.background {
                GeometryReader { geometry in
                    Color.clear
                        .onAppear {
                            onHeightChange(geometry.size.height)
                        }
                        .onChange(of: geometry.size.height) { _, newHeight in
                            onHeightChange(newHeight)
                        }
                }
            }
        }
    }
}

private struct DefaultChatScrollAnchorModifier: ViewModifier {
    let startsAtBottom: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.defaultScrollAnchor(startsAtBottom ? .bottom : .top, for: .initialOffset)
        } else {
            content
        }
    }
}

private struct SoftTopScrollEdgeModifier: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectStyle(.soft, for: .top)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct ChatHeaderBlurGradientOverlay: View {
    var body: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            EmptyView()
        } else {
            fallbackOverlay
        }
        #else
        fallbackOverlay
        #endif
    }

    private var fallbackOverlay: some View {
        GeometryReader { geometry in
            let headerHeight = geometry.safeAreaInsets.top + 36
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                LinearGradient(
                    stops: [
                        .init(color: KorgiTheme.background.opacity(0.75), location: 0.0),
                        .init(color: KorgiTheme.background.opacity(0.35), location: 0.65),
                        .init(color: KorgiTheme.background.opacity(0.0), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.58),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(height: headerHeight)
            .ignoresSafeArea(edges: .top)
        }
        .frame(height: 1)
        .allowsHitTesting(false)
    }
}
