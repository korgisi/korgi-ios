import KorgiCore
import SwiftUI
import UIKit

/// Grok-inspired sidebar & sliding drawer in Korgi's warm color system.
///
/// Features:
/// - Clean static profile header with avatar, username, and connected server subtitle.
/// - Compact top nav items (Bots / Create Korgi bot, Artifacts, Bookmarks, Notifications with unread badge).
/// - Bot filter strip when bots exist (`All`, `Regular`, per-bot).
/// - Server-grouped recency sections (`Pinned`, `Today`, `This Week`, `This Month`, `Older`) with
///   smooth icon-only swipe actions, long-press context menu, and haptics (Pin/Unpin, Rename, Delete).
/// - Floating bottom dock: Settings circular button, crisp Search pill, and solid New Chat button.
struct SidebarView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession
    let selectedChatId: String?
    let isBotsSelected: Bool
    let isBookmarksSelected: Bool
    var isDrawerOpen: Bool = true
    var onRowSwipeActiveChange: (Bool) -> Void = { _ in }
    let onSelectChat: (ChatListItem) -> Void
    let onStartNewChat: (BotSummary?) -> Void
    let onDeletedActiveChat: (String) -> Void
    let onOpenBots: () -> Void
    let onEditBot: (BotSummary) -> Void
    let onManageBotMemory: (BotSummary) -> Void
    let onOpenBookmarks: () -> Void
    let onOpenNotifications: () -> Void
    let onOpenSettings: () -> Void
    let onOpenComingSoon: (String, String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var searchQuery: String = ""
    @State private var openSwipedChatId: String?
    @State private var draggingSwipedChatId: String?
    @State private var chatToRename: ChatListItem?
    @State private var renameText: String = ""
    @State private var chatToDelete: ChatListItem?
    @State private var actionErrorMessage: String?

    private var botsById: [String: BotSummary] {
        Dictionary(uniqueKeysWithValues: controller.cachedBots.map { ($0.id, $0) })
    }

    private var displayedChats: ChatList {
        controller.cachedChatList.filtered(query: searchQuery)
    }

    private var displayUsername: String {
        controller.me?.username ?? session.username ?? "admin"
    }

    private var avatarInitials: String {
        let trimmed = displayUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "K" }
        return String(first).uppercased()
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    quickNavSection
                        .padding(.horizontal, 10)
                        .padding(.top, 2)
                        .padding(.bottom, 6)

                    if !controller.cachedBots.isEmpty {
                        botFilterSection
                            .padding(.horizontal, 14)
                            .padding(.bottom, 8)
                    }

                    if displayedChats.isEmpty {
                        emptyConversationsRow
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    } else {
                        chatSection(titleKey: "home.section.pinned", items: displayedChats.pinned)
                        chatSection(titleKey: "home.section.today", items: displayedChats.today)
                        chatSection(titleKey: "home.section.this_week", items: displayedChats.thisWeek)
                        chatSection(titleKey: "home.section.this_month", items: displayedChats.thisMonth)
                        chatSection(titleKey: "home.section.older", items: displayedChats.older)
                    }

                    Spacer(minLength: 14)
                }
                .animation(
                    reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.06),
                    value: displayedChats
                )
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await controller.refreshAuthenticatedSession(for: session.serverURL)
                await controller.refreshUnreadNotifications()
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomDock
        }
        .onChange(of: openSwipedChatId) { _, _ in
            syncRowSwipeActivity()
        }
        .onChange(of: draggingSwipedChatId) { _, _ in
            syncRowSwipeActivity()
        }
        .onChange(of: displayedChats) { _, nextList in
            if let openId = openSwipedChatId,
               !nextList.allItems.contains(where: { $0.id == openId })
            {
                openSwipedChatId = nil
            }
            if let draggingId = draggingSwipedChatId,
               !nextList.allItems.contains(where: { $0.id == draggingId })
            {
                draggingSwipedChatId = nil
            }
        }
        .onChange(of: isDrawerOpen) { _, open in
            if !open {
                openSwipedChatId = nil
                draggingSwipedChatId = nil
            }
        }
        .alert(
            NSLocalizedString("sidebar.rename.title", comment: ""),
            isPresented: Binding(
                get: { chatToRename != nil },
                set: { if !$0 { chatToRename = nil } }
            )
        ) {
            TextField(
                NSLocalizedString("sidebar.rename.placeholder", comment: ""),
                text: $renameText
            )
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                chatToRename = nil
            }
            Button(NSLocalizedString("sidebar.rename.save", comment: "")) {
                if let chat = chatToRename {
                    let newTitle = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
                    chatToRename = nil
                    guard !newTitle.isEmpty else { return }
                    Task {
                        do {
                            try await controller.renameChat(id: chat.id, title: newTitle)
                        } catch {
                            actionErrorMessage = NSLocalizedString("sidebar.error.rename", comment: "")
                        }
                    }
                }
            }
        }
        .alert(
            NSLocalizedString("sidebar.error.title", comment: ""),
            isPresented: Binding(
                get: { actionErrorMessage != nil },
                set: { if !$0 { actionErrorMessage = nil } }
            )
        ) {
            Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {
                actionErrorMessage = nil
            }
        } message: {
            Text(actionErrorMessage ?? "")
        }
    }

    // MARK: - Top Header (Static Profile Identity)

    private var headerBar: some View {
        HStack(spacing: 10) {
            Text(avatarInitials)
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 34, height: 34)
                .background(KorgiTheme.primary, in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                Text(displayUsername)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)
                Text(session.serverName ?? session.serverURL.host)
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }

    // MARK: - Quick Nav Rows

    private var quickNavSection: some View {
        VStack(alignment: .leading, spacing: 1) {
            if controller.cachedBots.isEmpty {
                quickNavRow(
                    icon: "sparkles",
                    title: NSLocalizedString("chat.empty.create_bot", comment: ""),
                    isSelected: isBotsSelected
                ) {
                    closeAnyOpenSwipe()
                    onOpenBots()
                }
            } else {
                quickNavRow(
                    icon: "sparkles",
                    title: NSLocalizedString("sidebar.nav.bots", comment: ""),
                    badgeCount: controller.cachedBots.count,
                    badgeStyle: .neutral,
                    isSelected: isBotsSelected
                ) {
                    closeAnyOpenSwipe()
                    onOpenBots()
                }
            }

            quickNavRow(
                icon: "square.stack.3d.up",
                title: NSLocalizedString("sidebar.nav.artifacts", comment: "")
            ) {
                closeAnyOpenSwipe()
                onOpenComingSoon(
                    NSLocalizedString("sidebar.nav.artifacts", comment: ""),
                    NSLocalizedString("sidebar.coming_soon.artifacts", comment: "")
                )
            }

            quickNavRow(
                icon: isBookmarksSelected ? "bookmark.fill" : "bookmark",
                title: NSLocalizedString("sidebar.nav.bookmarks", comment: ""),
                isSelected: isBookmarksSelected
            ) {
                closeAnyOpenSwipe()
                onOpenBookmarks()
            }

            quickNavRow(
                icon: controller.unreadNotificationCount > 0 ? "bell.badge" : "bell",
                title: NSLocalizedString("sidebar.nav.notifications", comment: ""),
                badgeCount: controller.unreadNotificationCount,
                badgeStyle: .accent
            ) {
                closeAnyOpenSwipe()
                onOpenNotifications()
            }
        }
    }

    private enum NavBadgeStyle {
        case accent
        case neutral
    }

    private func quickNavRow(
        icon: String,
        title: String,
        badgeCount: Int = 0,
        badgeStyle: NavBadgeStyle = .accent,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(KorgiTheme.textPrimary)

                Spacer()

                if badgeCount > 0 {
                    Text("\(badgeCount)")
                        .font(.caption2.bold())
                        .foregroundStyle(badgeStyle == .accent ? .white : KorgiTheme.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(
                            badgeStyle == .accent ? KorgiTheme.primary : KorgiTheme.surfaceSubtle,
                            in: Capsule()
                        )
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? KorgiTheme.selectionTint : Color.clear)
            )
            .overlay(alignment: .leading) {
                if isSelected {
                    TaperedLeftAccentBar()
                        .fill(KorgiTheme.primary)
                        .frame(width: 3.5)
                        .padding(.vertical, 6)
                        .padding(.leading, 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bot Filter Strip (visible when bots exist)

    private var botFilterSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterPill(
                    title: NSLocalizedString("sidebar.filter.all", comment: ""),
                    icon: nil,
                    isSelected: controller.activeBotFilter == .all
                ) {
                    Task { await controller.setBotFilter(.all) }
                }

                filterPill(
                    title: NSLocalizedString("sidebar.filter.regular", comment: ""),
                    icon: nil,
                    isSelected: controller.activeBotFilter == .regularOnly
                ) {
                    Task { await controller.setBotFilter(.regularOnly) }
                }

                ForEach(controller.cachedBots) { bot in
                    filterPill(
                        title: bot.name,
                        icon: bot.avatar ?? "🤖",
                        isSelected: controller.activeBotFilter == .bot(id: bot.id)
                    ) {
                        Task { await controller.setBotFilter(.bot(id: bot.id)) }
                    }
                    .contextMenu {
                        Button {
                            onStartNewChat(bot)
                        } label: {
                            Label(
                                String(format: NSLocalizedString("sidebar.bot.new_chat", comment: ""), bot.name),
                                systemImage: "square.and.pencil"
                            )
                        }

                        Button {
                            onEditBot(bot)
                        } label: {
                            Label(
                                NSLocalizedString("bots.action.edit", comment: ""),
                                systemImage: "slider.horizontal.3"
                            )
                        }

                        Button {
                            onManageBotMemory(bot)
                        } label: {
                            Label(
                                NSLocalizedString("bots.action.manage_memory", comment: ""),
                                systemImage: "brain.head.profile"
                            )
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func filterPill(
        title: String,
        icon: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Text(icon).font(.caption)
                }
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 5)
            .background(
                isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    isSelected ? KorgiTheme.primary.opacity(0.35) : KorgiTheme.border.opacity(0.6),
                    lineWidth: 0.7
                )
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Grouped Conversations

    private var emptyConversationsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(NSLocalizedString("sidebar.conversations.title", comment: ""))
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.textMuted)
            Text(
                searchQuery.isEmpty
                    ? NSLocalizedString("home.empty.title", comment: "")
                    : NSLocalizedString("sidebar.search.no_results", comment: "")
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textMuted)
            .padding(.top, 2)
        }
    }

    @ViewBuilder
    private func chatSection(titleKey: String, items: [ChatListItem]) -> some View {
        if !items.isEmpty {
            LazyVStack(alignment: .leading, spacing: 2) {
                Text(NSLocalizedString(titleKey, comment: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .padding(.horizontal, 18)
                    .padding(.top, 10)
                    .padding(.bottom, 3)

                ForEach(items) { chat in
                    SwipeableSidebarChatRow(
                        chat: chat,
                        isSelected: chat.id == selectedChatId,
                        isConfirmingDelete: chatToDelete?.id == chat.id,
                        openSwipedChatId: $openSwipedChatId,
                        reduceMotion: reduceMotion,
                        onDragActiveChange: { active in
                            if active {
                                draggingSwipedChatId = chat.id
                            } else if draggingSwipedChatId == chat.id {
                                draggingSwipedChatId = nil
                            }
                        },
                        onSelect: {
                            onSelectChat(chat)
                        },
                        onPinToggle: {
                            triggerHaptic(.light)
                            performPinToggle(chat)
                        },
                        onRename: {
                            triggerHaptic(.light)
                            beginRename(chat)
                        },
                        onRequestDelete: {
                            triggerHaptic(.medium)
                            chatToDelete = chat
                        }
                    ) {
                        chatRowContent(chat)
                    }
                    .padding(.horizontal, 10)
                    .contextMenu {
                        Button {
                            triggerHaptic(.light)
                            closeAnyOpenSwipe()
                            performPinToggle(chat)
                        } label: {
                            Label(
                                chat.isPinned
                                    ? NSLocalizedString("sidebar.action.unpin", comment: "")
                                    : NSLocalizedString("sidebar.action.pin", comment: ""),
                                systemImage: chat.isPinned ? "pin.slash" : "pin"
                            )
                        }

                        Button {
                            triggerHaptic(.light)
                            closeAnyOpenSwipe()
                            beginRename(chat)
                        } label: {
                            Label(
                                NSLocalizedString("sidebar.action.rename", comment: ""),
                                systemImage: "pencil"
                            )
                        }

                        Divider()

                        Button(role: .destructive) {
                            triggerHaptic(.medium)
                            closeAnyOpenSwipe()
                            chatToDelete = chat
                        } label: {
                            Label(
                                NSLocalizedString("sidebar.action.delete", comment: ""),
                                systemImage: "trash"
                            )
                        }
                    }
                    .confirmationDialog(
                        NSLocalizedString("sidebar.delete.title", comment: ""),
                        isPresented: Binding(
                            get: { chatToDelete?.id == chat.id },
                            set: { isPresented in
                                if !isPresented, chatToDelete?.id == chat.id {
                                    chatToDelete = nil
                                }
                            }
                        ),
                        titleVisibility: .visible
                    ) {
                        Button(NSLocalizedString("sidebar.delete.confirm", comment: ""), role: .destructive) {
                            chatToDelete = nil
                            performDelete(chat)
                        }
                        .accessibilityIdentifier("sidebar.delete_confirm_button")
                        Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                            chatToDelete = nil
                        }
                    } message: {
                        Text(NSLocalizedString("sidebar.delete.message", comment: ""))
                    }
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                }
            }
        }
    }

    private func chatRowContent(_ chat: ChatListItem) -> some View {
        let isSelected = chat.id == selectedChatId
        let isConfirmingDelete = chatToDelete?.id == chat.id
        let bot = chat.botId.flatMap { botsById[$0] }
        let resolvedBotName = chat.botName ?? bot?.name
        let resolvedBotAvatar = chat.botAvatar ?? bot?.avatar

        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    if chat.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.primary)
                    }
                    Text(chat.title)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(formattedTimestamp(chat.updatedAt))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)

                    if let resolvedBotName {
                        HStack(spacing: 3) {
                            if let resolvedBotAvatar {
                                Text(resolvedBotAvatar).font(.caption2)
                            }
                            Text(resolvedBotName)
                                .font(.caption2.weight(.medium))
                        }
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(KorgiTheme.surface.opacity(0.75), in: Capsule())
                    }

                    if let goalStatusRaw = controller.effectiveGoalStatus(for: chat), !goalStatusRaw.isEmpty {
                        sidebarGoalStatusBadge(rawStatus: goalStatusRaw, chatId: chat.id)
                    }
                }
            }

            Spacer(minLength: 4)

            if controller.isChatWaitingInput(chat) {
                HStack(spacing: 4) {
                    Image(systemName: "hand.raised.fill")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(.orange)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.orange.opacity(0.14), in: Capsule())
                .accessibilityLabel(NSLocalizedString("sidebar.badge.waiting_input", comment: ""))
                .accessibilityIdentifier("sidebar.chat.\(chat.id).waiting_badge")
            } else if controller.isChatRunning(chat.id) {
                ProgressView()
                    .controlSize(.mini)
                    .tint(KorgiTheme.primary)
                    .accessibilityLabel(NSLocalizedString("sidebar.badge.running", comment: ""))
            } else if chat.unreadNotificationCount > 0 {
                Circle()
                    .fill(KorgiTheme.primary)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(NSLocalizedString("notifications.unread_badge", comment: ""))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    isSelected
                        ? KorgiTheme.selectionTint
                        : (isConfirmingDelete ? Color.red.opacity(0.08) : Color.clear)
                )
        )
        .overlay(alignment: .leading) {
            if isSelected {
                TaperedLeftAccentBar()
                    .fill(KorgiTheme.primary)
                    .frame(width: 3.5)
                    .padding(.vertical, 6)
                    .padding(.leading, 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func sidebarGoalStatusBadge(rawStatus: String, chatId: String) -> some View {
        let status = GoalStatus(rawValue: rawStatus.lowercased())
        let icon: String = switch status {
        case .paused: "pause.circle.fill"
        case .waitingInput: "hand.raised.fill"
        default: "target"
        }
        let tint: Color = switch status {
        case .paused, .waitingInput: .orange
        default: KorgiTheme.primary
        }
        let bg: Color = switch status {
        case .paused, .waitingInput: Color.orange.opacity(0.14)
        default: KorgiTheme.primarySoft
        }
        let label = GoalProgressBannerView.localizedStatusLabel(status)

        return HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption2.weight(.semibold))
                .accessibilityHidden(true)
            Text(label)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 6)
        .padding(.vertical, 1.5)
        .background(bg, in: Capsule())
        .accessibilityLabel("\(NSLocalizedString("chat.goal.banner_prefix", comment: "")): \(label)")
        .accessibilityIdentifier("sidebar.chat.\(chatId).goal_badge")
    }

    // MARK: - Floating Bottom Dock (Settings + Crisp Search + New Chat)

    private var bottomDock: some View {
        HStack(spacing: 10) {
            Button {
                closeAnyOpenSwipe()
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.body.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(KorgiTheme.surface.opacity(0.94), in: Circle())
                    .overlay(Circle().stroke(KorgiTheme.border.opacity(0.45), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("settings.title", comment: ""))

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityHidden(true)
                TextField(
                    "",
                    text: $searchQuery,
                    prompt: Text(NSLocalizedString("sidebar.search.placeholder", comment: ""))
                        .foregroundStyle(KorgiTheme.textMuted)
                )
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textPrimary)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("a11y.clear_search", comment: ""))
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(KorgiTheme.surface.opacity(0.94), in: Capsule())
            .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.45), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)

            Button {
                closeAnyOpenSwipe()
                triggerHaptic(.light)
                let botForNewChat: BotSummary?
                if case .bot(let botId) = controller.activeBotFilter {
                    botForNewChat = botsById[botId]
                } else {
                    botForNewChat = nil
                }
                onStartNewChat(botForNewChat)
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(KorgiTheme.surface)
                    .frame(width: 44, height: 44)
                    .background(KorgiTheme.textPrimary, in: Circle())
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("chat.nav.new_chat", comment: ""))
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 12)
        .background(
            LinearGradient(
                stops: [
                    .init(color: KorgiTheme.background.opacity(0.0), location: 0.0),
                    .init(color: KorgiTheme.background.opacity(0.75), location: 0.35),
                    .init(color: KorgiTheme.background.opacity(0.96), location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
            .allowsHitTesting(false)
        )
    }

    // MARK: - Actions & Formatting

    private func syncRowSwipeActivity() {
        onRowSwipeActiveChange(openSwipedChatId != nil || draggingSwipedChatId != nil)
    }

    private func closeAnyOpenSwipe() {
        guard openSwipedChatId != nil else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
            openSwipedChatId = nil
        }
    }

    private func beginRename(_ chat: ChatListItem) {
        renameText = chat.title
        chatToRename = chat
    }

    private func performPinToggle(_ chat: ChatListItem) {
        Task {
            do {
                try await controller.pinOrUnpinChat(chat)
            } catch {
                actionErrorMessage = NSLocalizedString("sidebar.error.pin", comment: "")
            }
        }
    }

    private func performDelete(_ chat: ChatListItem) {
        Task {
            do {
                try await controller.deleteChat(id: chat.id)
                if chat.id == selectedChatId {
                    onDeletedActiveChat(chat.id)
                }
            } catch let error as KorgiAPIError {
                if error.errorCode == .conflict {
                    actionErrorMessage = NSLocalizedString("sidebar.error.delete_active_run", comment: "")
                } else {
                    actionErrorMessage = NSLocalizedString("sidebar.error.delete", comment: "")
                }
            } catch {
                actionErrorMessage = NSLocalizedString("sidebar.error.delete", comment: "")
            }
        }
    }

    private func formattedTimestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Custom Icon-Only Swipeable Row (Clean Shapes, No UIKit Cell Borders)

private struct SwipeableSidebarChatRow<Content: View>: View {
    let chat: ChatListItem
    let isSelected: Bool
    let isConfirmingDelete: Bool
    @Binding var openSwipedChatId: String?
    let reduceMotion: Bool
    let onDragActiveChange: (Bool) -> Void
    let onSelect: () -> Void
    let onPinToggle: () -> Void
    let onRename: () -> Void
    let onRequestDelete: () -> Void
    @ViewBuilder let content: () -> Content

    @State private var settledOffset: CGFloat = 0
    @GestureState private var liveDragDelta: CGFloat = 0
    @State private var isDraggingHorizontally: Bool = false
    @State private var lastHorizontalDragEnd: Date = .distantPast

    private let leadingRevealWidth: CGFloat = 48
    private let trailingRevealWidth: CGFloat = 86
    private let fullSwipePinThreshold: CGFloat = 148
    private let actionButtonSize: CGFloat = 32

    private var currentOffset: CGFloat {
        let raw = settledOffset + liveDragDelta
        if raw > leadingRevealWidth {
            let extra = raw - leadingRevealWidth
            return leadingRevealWidth + extra * 0.55
        }
        if raw < -trailingRevealWidth {
            let extra = -trailingRevealWidth - raw
            return -trailingRevealWidth - extra * 0.25
        }
        return raw
    }

    private var leadingProgress: CGFloat {
        max(0, min(1, currentOffset / leadingRevealWidth))
    }

    private var trailingProgress: CGFloat {
        max(0, min(1, -currentOffset / trailingRevealWidth))
    }

    var body: some View {
        ZStack {
            // Leading icon-only Pin/Unpin button
            if currentOffset > 1 {
                HStack {
                    Button {
                        closeAndRun(onPinToggle)
                    } label: {
                        Image(systemName: chat.isPinned ? "pin.slash" : "pin")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.white)
                            .frame(width: actionButtonSize, height: actionButtonSize)
                            .background(KorgiTheme.primary, in: Circle())
                            .frame(minWidth: 40, minHeight: 40)
                            .contentShape(Rectangle())
                            .scaleEffect(0.75 + 0.25 * leadingProgress)
                            .opacity(leadingProgress)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        chat.isPinned
                            ? NSLocalizedString("sidebar.action.unpin", comment: "")
                            : NSLocalizedString("sidebar.action.pin", comment: "")
                    )
                    .padding(.leading, 4)

                    Spacer()
                }
                .zIndex(0)
            }

            // Trailing icon-only Rename & Delete buttons
            if currentOffset < -1 {
                HStack {
                    Spacer()

                    HStack(spacing: 8) {
                        Button {
                            closeAndRun(onRename)
                        } label: {
                            Image(systemName: "pencil")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: actionButtonSize, height: actionButtonSize)
                                .background(KorgiTheme.textSecondary, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("sidebar.action.rename", comment: ""))

                        Button {
                            closeAndRun(onRequestDelete)
                        } label: {
                            Image(systemName: "trash")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: actionButtonSize, height: actionButtonSize)
                                .background(Color.red, in: Circle())
                                .contentShape(Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("sidebar.action.delete", comment: ""))
                    }
                    .scaleEffect(0.75 + 0.25 * trailingProgress)
                    .opacity(trailingProgress)
                    .padding(.trailing, 6)
                }
                .zIndex(0)
            }

            Button {
                handleRowTap()
            } label: {
                content()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sidebar.chat_row.\(chat.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .offset(x: currentOffset)
            .zIndex(1)
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .updating($liveDragDelta) { value, state, _ in
                        let horizontal = isDraggingHorizontally
                            || abs(value.translation.width) > abs(value.translation.height) * 1.15
                        guard horizontal else { return }
                        state = value.translation.width
                    }
                    .onChanged { value in
                        if !isDraggingHorizontally {
                            let horizontal = abs(value.translation.width) > abs(value.translation.height) * 1.15
                            guard horizontal else { return }
                            isDraggingHorizontally = true
                            onDragActiveChange(true)
                            if openSwipedChatId != nil && openSwipedChatId != chat.id {
                                openSwipedChatId = nil
                            }
                        }
                    }
                    .onEnded { value in
                        let wasHorizontal = isDraggingHorizontally
                            || (abs(value.translation.width) > 10 && abs(value.translation.width) > abs(value.translation.height) * 1.15)
                        guard wasHorizontal else { return }
                        isDraggingHorizontally = false
                        lastHorizontalDragEnd = Date()

                        let rawEnd = settledOffset + value.translation.width
                        let projected = rawEnd + value.predictedEndTranslation.width * 0.2

                        if rawEnd > fullSwipePinThreshold {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                                settledOffset = 0
                                if openSwipedChatId == chat.id {
                                    openSwipedChatId = nil
                                }
                            }
                            onDragActiveChange(false)
                            onPinToggle()
                            return
                        }

                        let target: CGFloat
                        if rawEnd > leadingRevealWidth * 0.45 || projected > leadingRevealWidth * 0.65 {
                            target = leadingRevealWidth
                        } else if rawEnd < -trailingRevealWidth * 0.32 || projected < -trailingRevealWidth * 0.45 {
                            target = -trailingRevealWidth
                        } else {
                            target = 0
                        }

                        withAnimation(reduceMotion ? nil : .spring(duration: 0.26, bounce: 0.08)) {
                            settledOffset = target
                            openSwipedChatId = target == 0 ? nil : chat.id
                        }
                        onDragActiveChange(false)
                    }
            )
        }
        .onChange(of: liveDragDelta) { _, newValue in
            if newValue == 0 && isDraggingHorizontally {
                isDraggingHorizontally = false
                onDragActiveChange(false)
            }
        }
        .onChange(of: openSwipedChatId) { _, activeId in
            if activeId != chat.id && settledOffset != 0 {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                    settledOffset = 0
                }
            }
        }
        .onChange(of: chat.isPinned) { _, _ in
            if settledOffset != 0 {
                settledOffset = 0
            }
        }
    }

    private func handleRowTap() {
        guard !isDraggingHorizontally,
              Date().timeIntervalSince(lastHorizontalDragEnd) > 0.25
        else {
            return
        }

        if settledOffset != 0 || openSwipedChatId != nil {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.06)) {
                settledOffset = 0
                openSwipedChatId = nil
            }
            onDragActiveChange(false)
        } else {
            onSelect()
        }
    }

    private func closeAndRun(_ action: @escaping () -> Void) {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.05)) {
            settledOffset = 0
            if openSwipedChatId == chat.id {
                openSwipedChatId = nil
            }
        }
        onDragActiveChange(false)
        action()
    }
}

/// Vertical coral accent bar that rounds cleanly through the middle and thins out at both ends.
private struct TaperedLeftAccentBar: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 0, rect.height > 0 else { return path }

        let midX = rect.midX
        let midY = rect.midY
        let halfW = rect.width * 0.5
        let h = rect.height

        path.move(to: CGPoint(x: midX, y: rect.minY))
        path.addCurve(
            to: CGPoint(x: rect.maxX, y: midY),
            control1: CGPoint(x: midX + halfW * 0.85, y: rect.minY + h * 0.14),
            control2: CGPoint(x: rect.maxX, y: rect.minY + h * 0.32)
        )
        path.addCurve(
            to: CGPoint(x: midX, y: rect.maxY),
            control1: CGPoint(x: rect.maxX, y: rect.maxY - h * 0.32),
            control2: CGPoint(x: midX + halfW * 0.85, y: rect.maxY - h * 0.14)
        )
        path.addCurve(
            to: CGPoint(x: rect.minX, y: midY),
            control1: CGPoint(x: midX - halfW * 0.85, y: rect.maxY - h * 0.14),
            control2: CGPoint(x: rect.minX, y: rect.maxY - h * 0.32)
        )
        path.addCurve(
            to: CGPoint(x: midX, y: rect.minY),
            control1: CGPoint(x: rect.minX, y: rect.minY + h * 0.32),
            control2: CGPoint(x: midX - halfW * 0.85, y: rect.minY + h * 0.14)
        )
        path.closeSubpath()
        return path
    }
}
