import KorgiCore
import SwiftUI

/// Adaptive authenticated shell: persistent sidebar (`NavigationSplitView`) on iPad
/// and slide-over drawer with dim backdrop on iPhone, hosting `ChatScreenView`.
struct AuthenticatedHomeView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var activeChatViewModel: ChatViewModel
    @State private var isDrawerOpen: Bool = false
    @State private var showCreateBotNotice: Bool = false

    init(controller: AppSessionController, session: ActiveServerSession) {
        self.controller = controller
        self.session = session
        self._activeChatViewModel = State(initialValue: ChatViewModel(controller: controller))
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                NavigationSplitView {
                    sidebarContent
                } detail: {
                    NavigationStack {
                        ChatScreenView(
                            controller: controller,
                            viewModel: activeChatViewModel,
                            showDrawerButton: false,
                            onOpenDrawer: {},
                            onCreateBotTapped: { showCreateBotNotice = true }
                        )
                    }
                }
            } else {
                ZStack(alignment: .leading) {
                    NavigationStack {
                        ChatScreenView(
                            controller: controller,
                            viewModel: activeChatViewModel,
                            showDrawerButton: true,
                            onOpenDrawer: {
                                withAnimation(.spring(duration: 0.25)) {
                                    isDrawerOpen = true
                                }
                            },
                            onCreateBotTapped: { showCreateBotNotice = true }
                        )
                    }

                    if isDrawerOpen {
                        Color.black.opacity(0.35)
                            .ignoresSafeArea()
                            .onTapGesture {
                                withAnimation(.spring(duration: 0.25)) {
                                    isDrawerOpen = false
                                }
                            }
                            .transition(.opacity)

                        NavigationStack {
                            sidebarContent
                        }
                        .frame(width: 300)
                        .background(Color(.systemBackground))
                        .transition(.move(edge: .leading))
                        .zIndex(1)
                    }
                }
            }
        }
        .task(id: session.serverURL) {
            await controller.bootstrapAuthenticatedSession(for: session.serverURL)
        }
        .alert(
            NSLocalizedString("chat.bots.coming_soon_title", comment: ""),
            isPresented: $showCreateBotNotice
        ) {
            Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {}
        } message: {
            Text(NSLocalizedString("chat.bots.coming_soon_message", comment: ""))
        }
    }

    private var sidebarContent: some View {
        List {
            Section {
                Button {
                    activeChatViewModel.resetForNewChat()
                    closeDrawer()
                } label: {
                    Label(
                        NSLocalizedString("chat.empty.start_chat", comment: ""),
                        systemImage: "square.and.pencil"
                    )
                }

                Button {
                    closeDrawer()
                    showCreateBotNotice = true
                } label: {
                    Label(
                        NSLocalizedString("chat.empty.create_bot", comment: ""),
                        systemImage: "sparkles"
                    )
                }
            }

            if !controller.cachedBots.isEmpty {
                Section(NSLocalizedString("home.section.bots", comment: "")) {
                    ForEach(controller.cachedBots) { bot in
                        Button {
                            activeChatViewModel.resetForNewChat(bot: bot)
                            closeDrawer()
                        } label: {
                            HStack(spacing: 10) {
                                Text(bot.avatarEmoji ?? "🤖")
                                Text(bot.name)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }

            chatSection(titleKey: "home.section.pinned", items: controller.cachedChatList.pinned)
            chatSection(titleKey: "home.section.today", items: controller.cachedChatList.today)
            chatSection(titleKey: "home.section.this_week", items: controller.cachedChatList.thisWeek)
            chatSection(titleKey: "home.section.this_month", items: controller.cachedChatList.thisMonth)
            chatSection(titleKey: "home.section.older", items: controller.cachedChatList.older)
        }
        .refreshable {
            await controller.refreshAuthenticatedSession(for: session.serverURL)
        }
        .navigationTitle(session.serverName ?? NSLocalizedString("app.name", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if let username = controller.me?.username ?? session.username {
                        Text("@\(username)")
                    }
                    Text(session.serverURL.host)

                    Divider()

                    Button {
                        Task {
                            await controller.refreshAuthenticatedSession(for: session.serverURL)
                        }
                    } label: {
                        Label(
                            NSLocalizedString("home.action.refresh", comment: ""),
                            systemImage: "arrow.clockwise"
                        )
                    }

                    Button(role: .destructive) {
                        closeDrawer()
                        Task { await controller.signOut() }
                    } label: {
                        Label(
                            NSLocalizedString("home.action.sign_out", comment: ""),
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                    }

                    Button(role: .destructive) {
                        closeDrawer()
                        Task { await controller.changeServer() }
                    } label: {
                        Label(
                            NSLocalizedString("home.action.change_server", comment: ""),
                            systemImage: "server.rack"
                        )
                    }
                } label: {
                    Image(systemName: "person.circle")
                }
            }
        }
    }

    @ViewBuilder
    private func chatSection(titleKey: String, items: [ChatListItem]) -> some View {
        if !items.isEmpty {
            Section(NSLocalizedString(titleKey, comment: "")) {
                ForEach(items) { chat in
                    Button {
                        selectChat(chat)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(chat.title)
                                    .font(.body)
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                if let modelId = chat.modelId {
                                    Text(modelId.split(separator: "/").last.map(String.init) ?? modelId)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if chat.waitingRunId != nil {
                                Image(systemName: "hand.raised.fill")
                                    .font(.caption)
                                    .foregroundStyle(.orange)
                            } else if chat.unreadNotificationCount > 0 {
                                Text("\(chat.unreadNotificationCount)")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor, in: Capsule())
                                    .foregroundStyle(.white)
                            }
                        }
                    }
                }
            }
        }
    }

    private func selectChat(_ chat: ChatListItem) {
        activeChatViewModel.disconnectStream()
        activeChatViewModel = ChatViewModel(
            controller: controller,
            chatId: chat.id,
            initialTitle: chat.title,
            initialModelId: chat.modelId,
            isIncognito: chat.isIncognito
        )
        closeDrawer()
    }

    private func closeDrawer() {
        withAnimation(.spring(duration: 0.25)) {
            isDrawerOpen = false
        }
    }
}
