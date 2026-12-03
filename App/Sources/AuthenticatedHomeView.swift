import KorgiCore
import SwiftUI

/// Adaptive authenticated shell:
/// - iPad (`regular`): persistent `NavigationSplitView` sidebar + chat detail.
/// - iPhone (`compact`): Grok-style full-height sliding drawer opened via navigation bar button
///   or left-edge swipe, dimming the active chat and closing on tap-outside or swipe-back.
/// Also hosts the floating frosted-glass `ModelPickerOverlay` and bottom `SettingsSheetView` drawer.
private enum HomeDestination: Equatable {
    case chat
    case bookmarks
}

struct AuthenticatedHomeView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activeDestination: HomeDestination = .chat
    @State private var activeChatViewModel: ChatViewModel
    @State private var bookmarksViewModel: BookmarksViewModel
    @State private var isDrawerOpen: Bool = false
    @State private var drawerDragOffset: CGFloat = 0
    @State private var isModelPickerPresented: Bool = false
    @State private var isSettingsPresented: Bool = false
    @State private var comingSoonAlert: (title: String, message: String)?

    init(controller: AppSessionController, session: ActiveServerSession) {
        self.controller = controller
        self.session = session
        self._activeChatViewModel = State(initialValue: ChatViewModel(controller: controller))
        self._bookmarksViewModel = State(initialValue: BookmarksViewModel(controller: controller))
    }

    var body: some View {
        ZStack {
            Group {
                if horizontalSizeClass == .regular {
                    NavigationSplitView {
                        sidebarView(showCollapse: false)
                    } detail: {
                        NavigationStack {
                            detailView(showDrawerButton: false)
                        }
                    }
                } else {
                    iphoneDrawerShell
                }
            }

            if isModelPickerPresented {
                ModelPickerOverlay(
                    models: controller.models,
                    selectedModelId: activeChatViewModel.selectedModelId,
                    defaultModelId: activeChatViewModel.activeBot?.defaultModelId ?? controller.models?.defaultModel,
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
        .sheet(isPresented: $isSettingsPresented) {
            SettingsSheetView(controller: controller, session: session)
        }
        .task(id: session.serverURL) {
            bookmarksViewModel.reset()
            await controller.bootstrapAuthenticatedSession(for: session.serverURL)
        }
        .onChange(of: controller.lastBookmarkChangedSignal) { _, signal in
            guard let signal else { return }
            Task { await bookmarksViewModel.applyBookmarkChange(signal) }
        }
        .onDisappear {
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

                sidebarView(showCollapse: true)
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
                                drawerDragOffset = min(drawerWidth, value.translation.width)
                            }
                        } else if value.translation.width < 0 {
                            // Close via left swipe
                            drawerDragOffset = max(-drawerWidth, value.translation.width)
                        }
                    }
                    .onEnded { value in
                        guard drawerDragOffset != 0 else { return }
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

    private func sidebarView(showCollapse: Bool) -> some View {
        SidebarView(
            controller: controller,
            session: session,
            selectedChatId: activeDestination == .chat && activeChatViewModel.isExistingChat ? activeChatViewModel.chatId : nil,
            isBookmarksSelected: activeDestination == .bookmarks,
            showCollapseButton: showCollapse,
            onCollapse: { setDrawer(open: false) },
            onSelectChat: { chat in
                selectChat(chat)
            },
            onStartNewChat: { bot in
                bookmarksViewModel.cancelPendingNavigation()
                activeChatViewModel.resetForNewChat(bot: bot)
                activeDestination = .chat
                setDrawer(open: false)
            },
            onDeletedActiveChat: { _ in
                activeChatViewModel.resetForNewChat()
            },
            onOpenBookmarks: {
                activeChatViewModel.disconnectStream()
                activeDestination = .bookmarks
                setDrawer(open: false)
            },
            onOpenSettings: {
                setDrawer(open: false)
                isSettingsPresented = true
            },
            onOpenComingSoon: { title, message in
                comingSoonAlert = (title, message)
            }
        )
    }

    @ViewBuilder
    private func detailView(showDrawerButton: Bool) -> some View {
        switch activeDestination {
        case .chat:
            chatView(showDrawerButton: showDrawerButton)
        case .bookmarks:
            bookmarksView(showDrawerButton: showDrawerButton)
        }
    }

    private func bookmarksView(showDrawerButton: Bool) -> some View {
        BookmarksView(
            controller: controller,
            viewModel: bookmarksViewModel,
            showDrawerButton: showDrawerButton,
            onOpenDrawer: { setDrawer(open: true) },
            onOpenSourceChat: { detail in
                openSourceChat(detail)
            }
        )
    }

    private func chatView(showDrawerButton: Bool) -> some View {
        ChatScreenView(
            controller: controller,
            viewModel: activeChatViewModel,
            showDrawerButton: showDrawerButton,
            onOpenDrawer: { setDrawer(open: true) },
            onCreateBotTapped: {
                comingSoonAlert = (
                    NSLocalizedString("chat.bots.coming_soon_title", comment: ""),
                    NSLocalizedString("chat.bots.coming_soon_message", comment: "")
                )
            },
            onTapModelPicker: {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.12)) {
                    isModelPickerPresented = true
                }
            }
        )
    }

    private func selectChat(_ chat: ChatListItem) {
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.disconnectStream()
        let bot = chat.botId.flatMap { botId in
            controller.cachedBots.first { $0.id == botId }
        }
        activeChatViewModel = ChatViewModel(
            controller: controller,
            chatId: chat.id,
            initialTitle: chat.title,
            initialModelId: chat.modelId,
            isIncognito: chat.isIncognito,
            bot: bot
        )
        activeDestination = .chat
        setDrawer(open: false)
    }

    private func openSourceChat(_ detail: ChatDetail) {
        bookmarksViewModel.cancelPendingNavigation()
        activeChatViewModel.disconnectStream()
        let bot = detail.botId.flatMap { botId in
            controller.cachedBots.first { $0.id == botId }
        }
        activeChatViewModel = ChatViewModel(
            controller: controller,
            bot: bot,
            initialDetail: detail
        )
        activeDestination = .chat
        setDrawer(open: false)
    }

    private func setDrawer(open: Bool) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.08)) {
            isDrawerOpen = open
            drawerDragOffset = 0
        }
    }
}
