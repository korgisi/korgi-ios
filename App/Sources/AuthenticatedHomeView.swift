import KorgiCore
import SwiftUI

/// Adaptive authenticated shell:
/// - iPad (`regular`): persistent `NavigationSplitView` sidebar + chat detail.
/// - iPhone (`compact`): Grok-style full-height sliding drawer opened via navigation bar button
///   or left-edge swipe, dimming the active chat and closing on tap-outside or swipe-back.
/// Also hosts the floating frosted-glass `ModelPickerOverlay`, `NotificationsSheetView`,
/// `InAppNotificationBannerView`, and bottom `SettingsSheetView` drawer.
private enum HomeDestination: Equatable {
    case chat
    case artifacts
    case bookmarks
}

struct AuthenticatedHomeView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeDestination: HomeDestination = .chat
    @State private var activeChatViewModel: ChatViewModel
    @State private var artifactsViewModel: ArtifactsBrowserViewModel
    @State private var bookmarksViewModel: BookmarksViewModel
    @State private var isDrawerOpen: Bool = false
    @State private var drawerDragOffset: CGFloat = 0
    @State private var isSidebarRowSwiping: Bool = false
    @State private var isModelPickerPresented: Bool = false
    @State private var isNotificationsPresented: Bool = false
    @State private var isSettingsPresented: Bool = false
    @State private var botEditorMode: BotEditorSheet.Mode?
    @State private var botMemorySheetBot: BotSummary?
    @State private var settingsInitialDestination: SettingsDestination?
    @State private var comingSoonAlert: (title: String, message: String)?

    init(controller: AppSessionController, session: ActiveServerSession) {
        self.controller = controller
        self.session = session
        self._activeChatViewModel = State(initialValue: ChatViewModel(controller: controller))
        self._artifactsViewModel = State(initialValue: ArtifactsBrowserViewModel(controller: controller))
        self._bookmarksViewModel = State(initialValue: BookmarksViewModel(controller: controller))
    }

    private var selectedRegularChatId: String? {
        guard activeDestination == .chat,
              activeChatViewModel.isExistingChat,
              activeChatViewModel.activeBotId == nil
        else {
            return nil
        }
        return activeChatViewModel.chatId
    }

    private var selectedBotId: String? {
        guard activeDestination == .chat else { return nil }
        return activeChatViewModel.activeBotId ?? activeChatViewModel.activeBot?.id
    }

    var body: some View {
        applyLifecycleModifiers(to: applySheetModifiers(to: rootShellView))
    }

    private var rootShellView: some View {
        ZStack(alignment: .top) {
            Group {
                if horizontalSizeClass == .regular {
                    NavigationSplitView {
                        sidebarView()
                    } detail: {
                        NavigationStack {
                            detailView(showDrawerButton: false)
                        }
                    }
                } else {
                    iphoneDrawerShell
                }
            }

            if let bannerNotification = controller.inAppNotificationBanner {
                InAppNotificationBannerView(
                    notification: bannerNotification,
                    onTap: {
                        controller.dismissInAppNotificationBanner()
                        openNotification(bannerNotification)
                    },
                    onDismiss: {
                        controller.dismissInAppNotificationBanner()
                    }
                )
                .padding(.horizontal, 14)
                .padding(.top, 8)
                .zIndex(40)
            }

            if isModelPickerPresented {
                let hasBotIdentity = (activeChatViewModel.activeBotId ?? activeChatViewModel.activeBot?.id) != nil
                let pickerDefaultModelId = hasBotIdentity
                    ? (activeChatViewModel.activeBot?.defaultModelId ?? controller.models?.defaultModel)
                    : controller.effectiveDefaultModelId
                ModelPickerOverlay(
                    models: controller.models,
                    selectedModelId: activeChatViewModel.selectedModelId,
                    defaultModelId: pickerDefaultModelId,
                    isBotDefault: activeChatViewModel.activeBot?.defaultModelId != nil,
                    onSelect: { modelId in
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12)) {
                            isModelPickerPresented = false
                        }
                        Task { await activeChatViewModel.selectModel(modelId) }
                    },
                    onDismiss: {
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12)) {
                            isModelPickerPresented = false
                        }
                    }
                )
                .zIndex(50)
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12), value: isModelPickerPresented)
        .animation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.12), value: controller.inAppNotificationBanner?.id)
    }

    @ViewBuilder
    private func applySheetModifiers<Content: View>(to content: Content) -> some View {
        content
            .sheet(isPresented: $isNotificationsPresented) {
                NotificationsSheetView(controller: controller) { notification in
                    openNotification(notification)
                }
            }
            .sheet(isPresented: $isSettingsPresented, onDismiss: {
                settingsInitialDestination = nil
            }) {
                SettingsSheetView(
                    controller: controller,
                    session: session,
                    initialDestination: settingsInitialDestination,
                    onOpenNotifications: {
                        isNotificationsPresented = true
                    },
                    onStartNewChat: {
                        isSettingsPresented = false
                        startNewChat()
                    },
                    onSelectBot: { bot in
                        isSettingsPresented = false
                        selectBot(bot)
                    }
                )
            }
            .sheet(item: $botEditorMode) { mode in
                BotEditorSheet(
                    controller: controller,
                    mode: mode,
                    onSaved: { saved in
                        if mode.existingBot == nil {
                            selectBot(saved)
                        } else if activeChatViewModel.activeBotId == saved.id {
                            activeChatViewModel.syncActiveBot(from: controller.cachedBots)
                            activeChatViewModel.showToast(
                                String(
                                    format: NSLocalizedString("bots.toast.updated", comment: ""),
                                    saved.name
                                ),
                                systemImage: "sparkles"
                            )
                        }
                    }
                )
            }
            .sheet(item: $botMemorySheetBot) { bot in
                NavigationStack {
                    MemoriesSettingsView(controller: controller, scope: .bot(bot))
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button {
                                    botMemorySheetBot = nil
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                }
                                .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
                            }
                        }
                }
                .presentationCornerRadius(32)
            }
    }

    @ViewBuilder
    private func applyLifecycleModifiers<Content: View>(to content: Content) -> some View {
        content
            .task(id: session.serverURL) {
                artifactsViewModel.reset()
                bookmarksViewModel.reset()
                syncActiveChatId()
                await controller.bootstrapAuthenticatedSession(for: session.serverURL, scenePhase: scenePhase)
                consumePendingPushIfPresent()
            }
            .onChange(of: controller.pendingPushRoute) { _, _ in
                consumePendingPushIfPresent()
            }
            .onChange(of: controller.cachedBots) { _, bots in
                activeChatViewModel.syncActiveBot(from: bots)
            }
            .onChange(of: controller.lastBotUpdatedSignal) { _, _ in
                activeChatViewModel.syncActiveBot(from: controller.cachedBots)
            }
            .onChange(of: controller.lastBotConversationResetSignal) { _, signal in
                guard let signal else { return }
                activeChatViewModel.applyConversationReset(bot: signal.bot)
            }
            .onChange(of: controller.lastBookmarkChangedSignal) { _, signal in
                guard let signal else { return }
                Task { await bookmarksViewModel.applyBookmarkChange(signal) }
            }
            .onChange(of: controller.lastBookmarksInvalidatedSignal) { _, signal in
                guard signal != nil, bookmarksViewModel.hasLoadedOnce else { return }
                Task { await bookmarksViewModel.refresh() }
            }
            .onChange(of: activeDestination) { _, _ in
                syncActiveChatId()
            }
            .onChange(of: activeChatViewModel.chatId) { _, _ in
                syncActiveChatId()
            }
            .onChange(of: activeChatViewModel.isExistingChat) { _, _ in
                syncActiveChatId()
            }
            .onDisappear {
                controller.activeChatId = nil
                controller.stopRealtimeEvents()
            }
            .alert(
                comingSoonAlert?.title ?? "",
                isPresented: Binding(
                    get: { comingSoonAlert != nil },
                    set: { if !$0 { comingSoonAlert = nil } }
                )
            ) {
                Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {
                    comingSoonAlert = nil
                }
            } message: {
                Text(comingSoonAlert?.message ?? "")
            }
    }

    // MARK: - iPhone Sliding Drawer Shell

    private var iphoneDrawerShell: some View {
        GeometryReader { geometry in
            let drawerWidth = min(geometry.size.width * 0.86, 340)
            let progress: CGFloat = {
                if isDrawerOpen {
                    return max(0, min(1, 1 + drawerDragOffset / drawerWidth))
                }
                return max(0, min(1, drawerDragOffset / drawerWidth))
            }()

            ZStack(alignment: .leading) {
                NavigationStack {
                    detailView(showDrawerButton: true)
                }
                .allowsHitTesting(!isDrawerOpen)

                if progress > 0.001 {
                    Color.black
                        .opacity(0.32 * progress)
                        .ignoresSafeArea()
                        .onTapGesture {
                            setDrawer(open: false)
                        }
                        .zIndex(1)
                }

                sidebarView()
                    .frame(width: drawerWidth)
                    .offset(x: -drawerWidth * (1 - progress))
                    .shadow(color: .black.opacity(0.16 * progress), radius: 18, x: 4)
                    .zIndex(2)
            }
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        guard !isModelPickerPresented else { return }
                        let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.3
                        guard horizontal else { return }

                        if !isDrawerOpen {
                            // Open via left-edge swipe
                            if value.startLocation.x <= 32, value.translation.width > 0 {
                                if drawerDragOffset == 0 {
                                    KeyboardDismiss.dismiss()
                                }
                                drawerDragOffset = min(drawerWidth, value.translation.width)
                            }
                        } else if !isSidebarRowSwiping, value.translation.width < 0 {
                            // Close via left swipe (unless a chat row swipe is active)
                            drawerDragOffset = max(-drawerWidth, value.translation.width)
                        }
                    }
                    .onEnded { value in
                        guard !isSidebarRowSwiping, drawerDragOffset != 0 else { return }
                        let threshold = drawerWidth * 0.32
                        if isDrawerOpen {
                            let shouldClose = value.translation.width < -threshold
                                || value.predictedEndTranslation.width < -drawerWidth * 0.5
                            setDrawer(open: !shouldClose)
                        } else {
                            let shouldOpen = value.translation.width > threshold
                                || value.predictedEndTranslation.width > drawerWidth * 0.5
                            setDrawer(open: shouldOpen)
                        }
                    }
            )
        }
    }

    // MARK: - Child Builders

    private func sidebarView() -> some View {
        SidebarView(
            controller: controller,
            session: session,
            selectedChatId: selectedRegularChatId,
            selectedBotId: selectedBotId,
            isArtifactsSelected: activeDestination == .artifacts,
            isBookmarksSelected: activeDestination == .bookmarks,
            isDrawerOpen: horizontalSizeClass == .regular || isDrawerOpen,
            onRowSwipeActiveChange: { active in
                isSidebarRowSwiping = active
                if active {
                    drawerDragOffset = 0
                }
            },
            onSelectChat: { chat in
                selectChat(chat)
            },
            onSelectBot: { bot in
                selectBot(bot)
            },
            onStartNewChat: {
                startNewChat()
            },
            onDeletedActiveChat: { deletedChatId in
                if activeChatViewModel.isExistingChat && activeChatViewModel.chatId == deletedChatId {
                    activeChatViewModel.resetForNewChat()
                    syncActiveChatId()
                }
            },
            onCreateBot: {
                setDrawer(open: false)
                botEditorMode = .create
            },
            onEditBot: { bot in
                setDrawer(open: false)
                botEditorMode = .edit(bot)
            },
            onManageBotMemory: { bot in
                setDrawer(open: false)
                botMemorySheetBot = bot
            },
            onResetBotConversation: { bot in
                performResetBotConversation(bot)
            },
            onOpenArtifacts: {
                bookmarksViewModel.cancelPendingNavigation()
                activeChatViewModel.disconnectStream()
                activeDestination = .artifacts
                syncActiveChatId()
                setDrawer(open: false)
            },
            onOpenBookmarks: {
                activeChatViewModel.disconnectStream()
                activeDestination = .bookmarks
                syncActiveChatId()
                setDrawer(open: false)
            },
            onOpenNotifications: {
                setDrawer(open: false)
                isNotificationsPresented = true
            },
            onOpenSettings: {
                setDrawer(open: false)
                settingsInitialDestination = nil
                isSettingsPresented = true
            }
        )
    }

    @ViewBuilder
    private func detailView(showDrawerButton: Bool) -> some View {
        switch activeDestination {
        case .chat:
            chatView(showDrawerButton: showDrawerButton)
        case .artifacts:
            artifactsView(showDrawerButton: showDrawerButton)
        case .bookmarks:
            bookmarksView(showDrawerButton: showDrawerButton)
        }
    }

    private func artifactsView(showDrawerButton: Bool) -> some View {
        ArtifactsBrowserView(
            controller: controller,
            viewModel: artifactsViewModel,
            showDrawerButton: showDrawerButton,
            onOpenDrawer: { setDrawer(open: true) },
            onOpenNotifications: { isNotificationsPresented = true },
            onOpenChat: { chatId in
                openChatById(chatId)
            }
        )
    }

    private func bookmarksView(showDrawerButton: Bool) -> some View {
        BookmarksView(
            controller: controller,
            viewModel: bookmarksViewModel,
            showDrawerButton: showDrawerButton,
            onOpenDrawer: { setDrawer(open: true) },
            onOpenNotifications: { isNotificationsPresented = true },
            onOpenSourceChat: { detail, targetMessageId in
                openSourceChat(detail, targetMessageId: targetMessageId)
            }
        )
    }

    private func chatView(showDrawerButton: Bool) -> some View {
        let sourceViewModel = activeChatViewModel
        return ChatScreenView(
            controller: controller,
            viewModel: sourceViewModel,
            showDrawerButton: showDrawerButton,
            onOpenDrawer: { setDrawer(open: true) },
            onOpenNotifications: {
                KeyboardDismiss.dismiss()
                isNotificationsPresented = true
            },
            onCreateBotTapped: {
                KeyboardDismiss.dismiss()
                botEditorMode = .create
            },
            onEditBotTapped: { bot in
                KeyboardDismiss.dismiss()
                botEditorMode = .edit(bot)
            },
            onManageBotMemoryTapped: { bot in
                KeyboardDismiss.dismiss()
                botMemorySheetBot = bot
            },
            onResetBotConversationTapped: { bot in
                KeyboardDismiss.dismiss()
                performResetBotConversation(bot)
            },
            onTapModelPicker: {
                KeyboardDismiss.dismiss()
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12)) {
                    isModelPickerPresented = true
                }
            },
            onOpenGoalLimitsSettings: {
                KeyboardDismiss.dismiss()
                settingsInitialDestination = .goalLimits
                isSettingsPresented = true
            },
            onOpenBranchedChat: { seededDetail in
                openBranchedChat(seededDetail, from: sourceViewModel)
            }
        )
    }

    // MARK: - Navigation & Deep-Link Routing

    private func startNewChat() {
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.resetForNewChat()
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func selectBot(_ bot: BotSummary, scrollTarget: ChatScrollTarget? = nil) {
        let latest = controller.cachedBots.first(where: { $0.id == bot.id }) ?? bot
        guard let botChatId = latest.chatId else {
            // Legacy offline cache record predating canonical `chatId`: resolve from server
            // before opening so we never route to a bogus `bot.id` conversation.
            guard !controller.isOffline else { return }
            Task {
                _ = await controller.refreshBots()
                if let resolved = controller.cachedBots.first(where: { $0.id == bot.id }),
                   resolved.chatId != nil
                {
                    selectBot(resolved, scrollTarget: scrollTarget)
                }
            }
            return
        }

        bookmarksViewModel.cancelPendingNavigation()
        if activeDestination == .chat,
           activeChatViewModel.isExistingChat,
           activeChatViewModel.chatId == botChatId
        {
            if let scrollTarget {
                activeChatViewModel.applyScrollTarget(scrollTarget)
            }
            Task {
                await controller.markNotificationsRead(forChatId: botChatId)
                await activeChatViewModel.handleForegroundResume()
            }
            setDrawer(open: false)
            return
        }

        activeChatViewModel.disconnectStream()
        let seededDetail = controller.seedableChatDetail(for: botChatId)
        activeChatViewModel = ChatViewModel(
            controller: controller,
            chatId: botChatId,
            initialTitle: latest.name,
            initialModelId: nil,
            isIncognito: false,
            botId: latest.id,
            bot: latest,
            initialDetail: seededDetail,
            initialGoalDetail: controller.liveGoalStatusByChatId[botChatId]?.goal,
            initialGoalStatus: controller.effectiveGoalStatus(for: latest),
            initialScrollTarget: scrollTarget
        )
        if let scrollTarget {
            activeChatViewModel.applyScrollTarget(scrollTarget)
        }
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func performResetBotConversation(_ bot: BotSummary) {
        Task {
            do {
                _ = try await controller.resetBotConversation(id: bot.id)
            } catch let error as KorgiAPIError {
                comingSoonAlert = (
                    NSLocalizedString("sidebar.error.title", comment: ""),
                    BotAPIErrorFormatter.resetErrorMessage(for: error)
                )
            } catch {
                comingSoonAlert = (
                    NSLocalizedString("sidebar.error.title", comment: ""),
                    NSLocalizedString("bots.error.reset", comment: "")
                )
            }
        }
    }

    private func selectChat(_ chat: ChatListItem, scrollTarget: ChatScrollTarget? = nil) {
        if let botId = chat.botId,
           let bot = controller.cachedBots.first(where: { $0.id == botId })
        {
            selectBot(bot, scrollTarget: scrollTarget)
            return
        }
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.disconnectStream()
        let seededDetail = chat.isIncognito ? nil : controller.seedableChatDetail(for: chat.id)
        activeChatViewModel = ChatViewModel(
            controller: controller,
            chatId: chat.id,
            initialTitle: chat.title,
            initialModelId: chat.modelId,
            isIncognito: chat.isIncognito,
            botId: nil,
            bot: nil,
            initialDetail: seededDetail,
            initialGoalDetail: controller.liveGoalStatusByChatId[chat.id]?.goal,
            initialGoalStatus: controller.effectiveGoalStatus(for: chat),
            initialScrollTarget: scrollTarget
        )
        if let scrollTarget {
            activeChatViewModel.applyScrollTarget(scrollTarget)
        }
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func openChatById(
        _ chatId: String,
        scrollTarget: ChatScrollTarget? = nil
    ) {
        bookmarksViewModel.cancelPendingNavigation()
        isNotificationsPresented = false
        isSettingsPresented = false
        isModelPickerPresented = false

        if activeDestination == .chat,
           activeChatViewModel.isExistingChat,
           activeChatViewModel.chatId == chatId
        {
            if let scrollTarget {
                activeChatViewModel.applyScrollTarget(scrollTarget)
            }
            Task {
                await controller.markNotificationsRead(forChatId: chatId)
                await activeChatViewModel.handleForegroundResume()
            }
            setDrawer(open: false)
            return
        }

        if let matchingBot = controller.cachedBots.first(where: { $0.chatId == chatId }) {
            selectBot(matchingBot, scrollTarget: scrollTarget)
            return
        }

        if let existing = controller.cachedChatList.allItems.first(where: { $0.id == chatId }) {
            selectChat(existing, scrollTarget: scrollTarget)
            return
        }

        activeChatViewModel.disconnectStream()
        let goalStatus: String? = if case .goalBanner(_, let status) = scrollTarget { status } else { nil }
        let goalId: String? = if case .goalBanner(let id, _) = scrollTarget { id } else { nil }
        let seededDetail = controller.seedableChatDetail(for: chatId)
        activeChatViewModel = ChatViewModel(
            controller: controller,
            chatId: chatId,
            initialTitle: nil,
            initialModelId: nil,
            isIncognito: false,
            bot: nil,
            initialDetail: seededDetail,
            initialGoalDetail: controller.liveGoalStatusByChatId[chatId]?.goal,
            initialGoalStatus: goalStatus,
            initialGoalId: goalId,
            initialScrollTarget: scrollTarget
        )
        if let scrollTarget {
            activeChatViewModel.applyScrollTarget(scrollTarget)
        }
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func openNotification(_ notification: NotificationDTO) {
        Task { await controller.markNotificationRead(notification) }
        openChatById(notification.chatId)
    }

    private func consumePendingPushIfPresent() {
        guard let payload = controller.consumePendingPushRoute() else { return }

        switch payload.routeTarget {
        case .chat(let chatId, let notificationId):
            if let notificationId,
               let match = controller.notifications.first(where: { $0.id == notificationId })
            {
                Task { await controller.markNotificationRead(match) }
            }
            openChatById(chatId)

        case .chatGoalBanner(let chatId, let goalId, let goalStatus):
            openChatById(
                chatId,
                scrollTarget: .goalBanner(goalId: goalId, status: goalStatus)
            )

        case .chatPendingRequest(let chatId, _, let requestId):
            openChatById(
                chatId,
                scrollTarget: .pendingRequest(requestId: requestId)
            )
        }
    }

    private func openBranchedChat(_ seededDetail: ChatDetail, from sourceViewModel: ChatViewModel) {
        guard activeDestination == .chat, activeChatViewModel === sourceViewModel else {
            return
        }
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.disconnectStream()
        let bot = seededDetail.botId.flatMap { botId in
            controller.cachedBots.first { $0.id == botId }
        }
        let nextViewModel = ChatViewModel(
            controller: controller,
            bot: bot,
            initialDetail: seededDetail
        )
        nextViewModel.showToast(
            NSLocalizedString("chat.action.branched", comment: ""),
            systemImage: "arrow.triangle.branch"
        )
        activeChatViewModel = nextViewModel
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func openSourceChat(_ detail: ChatDetail, targetMessageId: String? = nil) {
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.disconnectStream()
        let bot = detail.botId.flatMap { botId in
            controller.cachedBots.first { $0.id == botId }
        }
        let goalStatus: String? = if let bot {
            controller.effectiveGoalStatus(for: bot)
        } else {
            controller.cachedChatList.allItems
                .first(where: { $0.id == detail.id })
                .flatMap { controller.effectiveGoalStatus(for: $0) }
        }
        let scrollTarget: ChatScrollTarget? = targetMessageId.flatMap { id in
            id.isEmpty ? nil : .message(messageId: id)
        }
        activeChatViewModel = ChatViewModel(
            controller: controller,
            bot: bot,
            initialDetail: detail,
            initialGoalDetail: controller.liveGoalStatusByChatId[detail.id]?.goal,
            initialGoalStatus: goalStatus,
            initialScrollTarget: scrollTarget
        )
        if let scrollTarget {
            activeChatViewModel.applyScrollTarget(scrollTarget)
        }
        activeDestination = .chat
        syncActiveChatId()
        setDrawer(open: false)
    }

    private func syncActiveChatId() {
        if activeDestination == .chat && activeChatViewModel.isExistingChat {
            controller.activeChatId = activeChatViewModel.chatId
        } else {
            controller.activeChatId = nil
        }
    }

    private func setDrawer(open: Bool) {
        KeyboardDismiss.dismiss()
        if !open {
            isSidebarRowSwiping = false
        }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            isDrawerOpen = open
            drawerDragOffset = 0
        }
    }
}
