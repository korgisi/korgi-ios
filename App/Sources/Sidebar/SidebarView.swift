import KorgiCore
import SwiftUI
import UIKit

/// Grok-inspired sidebar & sliding drawer in Korgi's warm color system.
///
/// Features:
/// - Profile header with avatar, username, connected server subtitle, and circular collapse button.
/// - Clean top nav items (Bots / Create Korgi bot, Artifacts, Bookmarks, Notifications with unread badge).
/// - Bot filter strip when bots exist (`All`, `Regular`, per-bot).
/// - Server-grouped recency sections (`Pinned`, `Today`, `This Week`, `This Month`, `Older`) with
///   leading/trailing swipe actions, long-press context menu, and haptics (Pin/Unpin, Rename, Delete).
/// - Floating bottom frosted dock: Settings circular button, live Search pill, and solid New Chat button.
struct SidebarView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession
    let selectedChatId: String?
    let isBookmarksSelected: Bool
    let showCollapseButton: Bool
    let onCollapse: () -> Void
    let onSelectChat: (ChatListItem) -> Void
    let onStartNewChat: (BotSummary?) -> Void
    let onDeletedActiveChat: (String) -> Void
    let onOpenBookmarks: () -> Void
    let onOpenNotifications: () -> Void
    let onOpenSettings: () -> Void
    let onOpenComingSoon: (String, String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var searchQuery: String = ""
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

            List {
                quickNavSection
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 8, trailing: 12))

                if !controller.cachedBots.isEmpty {
                    botFilterSection
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 10, trailing: 16))
                }

                if displayedChats.isEmpty {
                    emptyConversationsRow
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16))
                } else {
                    chatSection(titleKey: "home.section.pinned", items: displayedChats.pinned)
                    chatSection(titleKey: "home.section.today", items: displayedChats.today)
                    chatSection(titleKey: "home.section.this_week", items: displayedChats.thisWeek)
                    chatSection(titleKey: "home.section.this_month", items: displayedChats.thisMonth)
                    chatSection(titleKey: "home.section.older", items: displayedChats.older)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await controller.refreshAuthenticatedSession(for: session.serverURL)
                await controller.refreshUnreadNotifications()
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            bottomDock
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

    // MARK: - Top Header (Grok-style profile + collapse button)

    private var headerBar: some View {
        HStack(spacing: 12) {
            Button(action: onOpenSettings) {
                HStack(spacing: 10) {
                    Text(avatarInitials)
                        .font(.subheadline.bold())
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(KorgiTheme.primary, in: Circle())

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(displayUsername)
                                .font(.headline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textMuted)
                        }
                        Text(session.serverName ?? session.serverURL.host)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(NSLocalizedString("a11y.open_settings", comment: "")), \(displayUsername)")

            Spacer()

            if showCollapseButton {
                Button(action: onCollapse) {
                    Image(systemName: "chevron.right.2")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("sidebar.collapse", comment: ""))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    // MARK: - Quick Nav Rows (Grok-style clean icon + label list)

    private var quickNavSection: some View {
        VStack(alignment: .leading, spacing: 2) {
            if controller.cachedBots.isEmpty {
                quickNavRow(
                    icon: "square.and.pencil",
                    title: NSLocalizedString("chat.empty.start_chat", comment: "")
                ) {
                    onStartNewChat(nil)
                }

                quickNavRow(
                    icon: "sparkles",
                    title: NSLocalizedString("chat.empty.create_bot", comment: "")
                ) {
                    onOpenComingSoon(
                        NSLocalizedString("chat.bots.coming_soon_title", comment: ""),
                        NSLocalizedString("chat.bots.coming_soon_message", comment: "")
                    )
                }
            } else {
                quickNavRow(
                    icon: "sparkles",
                    title: NSLocalizedString("sidebar.nav.bots", comment: ""),
                    badgeCount: controller.cachedBots.count,
                    badgeStyle: .neutral
                ) {
                    onOpenComingSoon(
                        NSLocalizedString("chat.bots.coming_soon_title", comment: ""),
                        NSLocalizedString("chat.bots.coming_soon_message", comment: "")
                    )
                }
            }

            quickNavRow(
                icon: "square.stack.3d.up",
                title: NSLocalizedString("sidebar.nav.artifacts", comment: "")
            ) {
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
                onOpenBookmarks()
            }

            quickNavRow(
                icon: controller.unreadNotificationCount > 0 ? "bell.badge" : "bell",
                title: NSLocalizedString("sidebar.nav.notifications", comment: ""),
                badgeCount: controller.unreadNotificationCount,
                badgeStyle: .accent
            ) {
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
            HStack(spacing: 14) {
                Image(systemName: icon)
                    .font(.body.weight(.medium))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)

                Text(title)
                    .font(.body.weight(isSelected ? .semibold : .medium))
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
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isSelected ? KorgiTheme.surfaceSubtle : Color.clear)
            )
            .contentShape(Rectangle())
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
            .padding(.vertical, 6)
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
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textMuted)
            Text(
                searchQuery.isEmpty
                    ? NSLocalizedString("home.empty.title", comment: "")
                    : NSLocalizedString("sidebar.search.no_results", comment: "")
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textMuted)
            .padding(.top, 4)
        }
    }

    @ViewBuilder
    private func chatSection(titleKey: String, items: [ChatListItem]) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { chat in
                    chatRow(chat)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button {
                                triggerHaptic(.light)
                                performPinToggle(chat)
                            } label: {
                                Label(
                                    chat.isPinned
                                        ? NSLocalizedString("sidebar.action.unpin", comment: "")
                                        : NSLocalizedString("sidebar.action.pin", comment: ""),
                                    systemImage: chat.isPinned ? "pin.slash" : "pin"
                                )
                            }
                            .tint(KorgiTheme.primary)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button {
                                triggerHaptic(.medium)
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                                    chatToDelete = chat
                                }
                            } label: {
                                Label(
                                    NSLocalizedString("sidebar.action.delete", comment: ""),
                                    systemImage: "trash"
                                )
                            }
                            .tint(.red)

                            Button {
                                triggerHaptic(.light)
                                beginRename(chat)
                            } label: {
                                Label(
                                    NSLocalizedString("sidebar.action.rename", comment: ""),
                                    systemImage: "pencil"
                                )
                            }
                            .tint(KorgiTheme.textSecondary)
                        }
                        .contextMenu {
                            Button {
                                triggerHaptic(.light)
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
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                                    chatToDelete = chat
                                }
                            } label: {
                                Label(
                                    NSLocalizedString("sidebar.action.delete", comment: ""),
                                    systemImage: "trash"
                                )
                            }
                        }
                }
            } header: {
                Text(NSLocalizedString(titleKey, comment: ""))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .textCase(nil)
                    .padding(.leading, 4)
            }
        }
    }

    private func chatRow(_ chat: ChatListItem) -> some View {
        let isSelected = chat.id == selectedChatId
        let isConfirmingDelete = chatToDelete?.id == chat.id
        let bot = chat.botId.flatMap { botsById[$0] }
        let resolvedBotName = chat.botName ?? bot?.name
        let resolvedBotAvatar = chat.botAvatar ?? bot?.avatar

        return HStack(spacing: 8) {
            Button {
                onSelectChat(chat)
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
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

                        HStack(spacing: 8) {
                            Text(formattedTimestamp(chat.updatedAt))
                                .font(.caption)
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
                                .padding(.vertical, 2)
                                .background(KorgiTheme.surface.opacity(0.75), in: Capsule())
                            }

                            if let goalStatus = controller.effectiveGoalStatus(for: chat), !goalStatus.isEmpty {
                                Label(goalStatus, systemImage: "target")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(KorgiTheme.primary)
                            }
                        }
                    }

                    Spacer(minLength: 4)

                    if !isConfirmingDelete {
                        if controller.isChatWaitingInput(chat) {
                            Image(systemName: "hand.raised.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .accessibilityLabel(NSLocalizedString("sidebar.badge.waiting_input", comment: ""))
                        } else if controller.isChatRunning(chat.id) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(KorgiTheme.primary)
                                .accessibilityLabel(NSLocalizedString("sidebar.badge.running", comment: ""))
                        } else if chat.unreadNotificationCount > 0 {
                            Circle()
                                .fill(KorgiTheme.primary)
                                .frame(width: 8, height: 8)
                                .accessibilityLabel(NSLocalizedString("notifications.unread_badge", comment: ""))
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .background(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(isSelected || isConfirmingDelete ? KorgiTheme.surfaceSubtle : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("sidebar.chat_row.\(chat.id)")
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if isConfirmingDelete {
                HStack(spacing: 6) {
                    Image(systemName: "pencil")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(KorgiTheme.textSecondary, in: Circle())

                    Image(systemName: "trash")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.red, in: Circle())
                }
                .accessibilityHidden(true)
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .overlay(alignment: .trailing) {
            Color.clear
                .frame(width: 40, height: 40)
                .allowsHitTesting(false)
                .confirmationDialog(
                    NSLocalizedString("sidebar.delete.title", comment: ""),
                    isPresented: Binding(
                        get: { chatToDelete?.id == chat.id },
                        set: { isPresented in
                            if !isPresented, chatToDelete?.id == chat.id {
                                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                                    chatToDelete = nil
                                }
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
                        withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                            chatToDelete = nil
                        }
                    }
                } message: {
                    Text(NSLocalizedString("sidebar.delete.message", comment: ""))
                }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08), value: isConfirmingDelete)
    }

    // MARK: - Grok-Style Floating Bottom Dock (Settings + Search + New Chat)

    private var bottomDock: some View {
        HStack(spacing: 10) {
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.body.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 2)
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
            .background(.ultraThinMaterial, in: Capsule())
            .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 2)

            Button {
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
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    // MARK: - Actions & Formatting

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
