import KorgiCore
import SwiftUI
import UIKit

/// Korgi Bots directory (`GET /api/v1/bots`):
/// - Zero-bot empty state offering both "Create Korgi bot" and "Start chat".
/// - List of bots with avatar/emoji, unique name, specialty description, and preferred model badge (or "Server default").
/// - Tap a bot for its conversations & management, or start a chat directly; context/overflow actions for Edit, Memory, Delete.
/// - Stays live on `bot.updated` SSE events via `controller.cachedBots`.
struct BotsDirectoryView: View {
    @Bindable var controller: AppSessionController
    var showDrawerButton: Bool = false
    var isEmbeddedInSettings: Bool = false
    var onOpenDrawer: () -> Void = {}
    var onOpenNotifications: () -> Void = {}
    let onStartNewChat: () -> Void
    let onSelectBot: (BotSummary) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var searchQuery: String = ""
    @State private var editorMode: BotEditorSheet.Mode?
    @State private var botToReset: BotSummary?
    @State private var botToDelete: BotSummary?
    @State private var memoryRouteBot: BotSummary?
    @State private var isLoadingBots: Bool = false
    @State private var botsLoadGeneration: Int = 0
    @State private var hasConfirmedDirectory: Bool = false
    @State private var loadErrorMessage: String?
    @State private var deleteErrorMessage: String?
    @State private var toast: KorgiToast?
    @State private var toastTask: Task<Void, Never>?

    private var filteredBots: [BotSummary] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return controller.cachedBots }
        return controller.cachedBots.filter { bot in
            let nameMatch = bot.name.lowercased().contains(trimmed)
            let descMatch = bot.description?.lowercased().contains(trimmed) ?? false
            let modelMatch = bot.defaultModelId?.lowercased().contains(trimmed) ?? false
            return nameMatch || descMatch || modelMatch
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if controller.cachedBots.count > 4 || !searchQuery.isEmpty {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let deleteErrorMessage {
                        SettingsStatusBanner(message: deleteErrorMessage, tone: .error)
                    }

                    if let loadErrorMessage, !controller.cachedBots.isEmpty {
                        SettingsStatusBanner(message: loadErrorMessage, tone: .error)
                    }

                    if controller.cachedBots.isEmpty {
                        if isLoadingBots && !hasConfirmedDirectory && loadErrorMessage == nil {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 64)
                        } else if let loadErrorMessage {
                            loadErrorCard(message: loadErrorMessage)
                        } else if hasConfirmedDirectory {
                            zeroBotsEmptyState
                        } else {
                            ProgressView()
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 64)
                        }
                    } else if filteredBots.isEmpty {
                        noSearchResultsState
                    } else {
                        botsListSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await reloadBots()
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .top, spacing: 0) {
            if controller.isOffline {
                OfflineBannerView {
                    Task { await reloadBots() }
                }
                .zIndex(1)
            }
        }
        .overlay(alignment: .top) {
            if let toast {
                KorgiToastBanner(message: toast.message, systemImage: toast.systemImage)
                    .padding(.top, 10)
                    .padding(.horizontal, 16)
                    .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.12), value: toast)
            }
        }
        .navigationTitle(NSLocalizedString("bots.title", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if showDrawerButton && !isEmbeddedInSettings {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenDrawer) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("chat.nav.drawer", comment: ""))
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                if !isEmbeddedInSettings {
                    NotificationsBellToolbarButton(
                        unreadCount: controller.unreadNotificationCount,
                        action: onOpenNotifications
                    )
                }

                Button {
                    editorMode = .create
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                }
                .disabled(controller.isOffline)
                .accessibilityLabel(NSLocalizedString("chat.empty.create_bot", comment: ""))
                .accessibilityIdentifier("bots.directory.add_button")
            }
        }
        .navigationDestination(item: $memoryRouteBot) { bot in
            MemoriesSettingsView(controller: controller, scope: .bot(bot))
        }
        .sheet(item: $editorMode) { mode in
            BotEditorSheet(
                controller: controller,
                mode: mode,
                onSaved: { saved in
                    let isCreate = mode.existingBot == nil
                    if isCreate {
                        onSelectBot(saved)
                    } else {
                        showToast(
                            String(
                                format: NSLocalizedString("bots.toast.updated", comment: ""),
                                saved.name
                            ),
                            systemImage: "sparkles"
                        )
                    }
                },
                onResetConversation: { _ in
                    showToast(
                        NSLocalizedString("bots.toast.reset", comment: ""),
                        systemImage: "arrow.counterclockwise"
                    )
                },
                onDeleted: { _ in
                    showToast(
                        NSLocalizedString("bots.toast.deleted", comment: ""),
                        systemImage: "trash"
                    )
                }
            )
        }
        .alert(
            NSLocalizedString("bots.reset.title", comment: ""),
            isPresented: Binding(
                get: { botToReset != nil },
                set: { if !$0 { botToReset = nil } }
            )
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                botToReset = nil
            }
            Button(NSLocalizedString("bots.reset.confirm", comment: ""), role: .destructive) {
                if let bot = botToReset {
                    botToReset = nil
                    Task { await performReset(bot) }
                }
            }
        } message: {
            Text(String(format: NSLocalizedString("bots.reset.message", comment: ""), botToReset?.name ?? ""))
        }
        .alert(
            NSLocalizedString("bots.delete.title", comment: ""),
            isPresented: Binding(
                get: { botToDelete != nil },
                set: { if !$0 { botToDelete = nil } }
            )
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                botToDelete = nil
            }
            Button(NSLocalizedString("bots.delete.confirm", comment: ""), role: .destructive) {
                if let bot = botToDelete {
                    botToDelete = nil
                    Task { await performDelete(bot) }
                }
            }
        } message: {
            Text(String(format: NSLocalizedString("bots.delete.message", comment: ""), botToDelete?.name ?? ""))
        }
        .task {
            await reloadBots()
        }
    }

    private func loadErrorCard(message: String) -> some View {
        SettingsSectionCard {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 52, height: 52)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)

                Button(NSLocalizedString("chat.error.retry", comment: "")) {
                    Task { await reloadBots() }
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                .disabled(isLoadingBots)
                .accessibilityIdentifier("bots.directory.retry_button")
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    // MARK: - Zero-Bot Empty State

    private var zeroBotsEmptyState: some View {
        VStack(spacing: 18) {
            Spacer(minLength: isEmbeddedInSettings ? 16 : 36)

            SettingsSectionCard {
                VStack(spacing: 16) {
                    Image(systemName: "sparkles")
                        .font(.title.weight(.medium))
                        .foregroundStyle(KorgiTheme.primary)
                        .frame(width: 64, height: 64)
                        .background(KorgiTheme.primarySoft, in: Circle())
                        .accessibilityHidden(true)

                    VStack(spacing: 8) {
                        Text(NSLocalizedString("bots.empty.title", comment: ""))
                            .font(.title3.bold())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)

                        Text(NSLocalizedString("bots.empty.description", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        featureBullet(
                            icon: "person.text.rectangle",
                            text: NSLocalizedString("bots.empty.bullet.persona", comment: "")
                        )
                        featureBullet(
                            icon: "brain.head.profile",
                            text: NSLocalizedString("bots.empty.bullet.memory", comment: "")
                        )
                        featureBullet(
                            icon: "bubble.left.and.bubble.right",
                            text: NSLocalizedString("bots.empty.bullet.collaborate", comment: "")
                        )
                    }
                    .padding(.vertical, 4)

                    VStack(spacing: 10) {
                        Button {
                            editorMode = .create
                        } label: {
                            Label(
                                NSLocalizedString("chat.empty.create_bot", comment: ""),
                                systemImage: "sparkles"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(KorgiTheme.primary)
                        .disabled(controller.isOffline)
                        .accessibilityIdentifier("bots.empty.create_button")

                        Button {
                            onStartNewChat()
                        } label: {
                            Label(
                                NSLocalizedString("chat.empty.start_chat", comment: ""),
                                systemImage: "square.and.pencil"
                            )
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                        }
                        .buttonStyle(.bordered)
                        .tint(KorgiTheme.textSecondary)
                        .accessibilityIdentifier("bots.empty.start_chat_button")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(22)
            }
        }
    }

    private func featureBullet(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.primary)
                .frame(width: 22, height: 22)
                .background(KorgiTheme.primarySoft, in: Circle())
                .accessibilityHidden(true)

            Text(text)
                .font(.caption)
                .foregroundStyle(KorgiTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var noSearchResultsState: some View {
        SettingsSectionCard {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(NSLocalizedString("bots.search.no_results", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(28)
        }
    }

    // MARK: - Bots List

    private var botsListSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(NSLocalizedString("bots.section.your_bots", comment: ""))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                Spacer()
                Text("\(controller.cachedBots.count)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
            }
            .padding(.horizontal, 8)

            ForEach(filteredBots) { bot in
                botCard(bot)
            }

            Text(NSLocalizedString("bots.directory.footer", comment: ""))
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
                .padding(.horizontal, 8)
                .padding(.top, 2)
        }
    }

    private func botCard(_ bot: BotSummary) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button {
                triggerHaptic(.light)
                onSelectBot(bot)
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    BotAvatarCircle(avatar: bot.avatar, size: 46)

                    VStack(alignment: .leading, spacing: 5) {
                        Text(bot.name)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        if let description = bot.description,
                           !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        {
                            Text(description)
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textSecondary)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }

                        BotModelBadgeView(
                            modelId: bot.defaultModelId,
                            availableModels: controller.models
                        )
                        .padding(.top, 1)
                    }

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(bot.chatId == nil && controller.isOffline)
            .accessibilityIdentifier("bots.directory.row.\(bot.id)")

            Menu {
                botMenuActions(for: bot)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .frame(width: 34, height: 34)
                    .background(KorgiTheme.surfaceSubtle, in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(NSLocalizedString("bots.action.more", comment: ""))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.7)
        )
        .contextMenu {
            botMenuActions(for: bot)
        }
    }

    @ViewBuilder
    private func botMenuActions(for bot: BotSummary) -> some View {
        Button {
            triggerHaptic(.light)
            onSelectBot(bot)
        } label: {
            Label(
                String(format: NSLocalizedString("bots.action.open_chat", comment: ""), bot.name),
                systemImage: "bubble.left.and.bubble.right"
            )
        }

        Button {
            editorMode = .edit(bot)
        } label: {
            Label(
                NSLocalizedString("bots.action.edit", comment: ""),
                systemImage: "slider.horizontal.3"
            )
        }

        Button {
            memoryRouteBot = bot
        } label: {
            Label(
                NSLocalizedString("bots.action.manage_memory", comment: ""),
                systemImage: "brain.head.profile"
            )
        }

        Button {
            botToReset = bot
        } label: {
            Label(
                NSLocalizedString("bots.action.reset_conversation", comment: ""),
                systemImage: "arrow.counterclockwise"
            )
        }
        .disabled(controller.isOffline)

        Divider()

        Button(role: .destructive) {
            botToDelete = bot
        } label: {
            Label(
                NSLocalizedString("bots.action.delete", comment: ""),
                systemImage: "trash"
            )
        }
        .disabled(controller.isOffline)
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
            TextField(
                "",
                text: $searchQuery,
                prompt: Text(NSLocalizedString("bots.search.placeholder", comment: ""))
                    .foregroundStyle(KorgiTheme.textMuted)
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textPrimary)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("a11y.clear_search", comment: ""))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(KorgiTheme.surface, in: Capsule())
        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.7))
        .keepKeyboardOpenOnTap()
    }

    // MARK: - Refresh, Delete & Toasts

    private func reloadBots() async {
        botsLoadGeneration += 1
        let expectedGeneration = botsLoadGeneration
        isLoadingBots = true
        loadErrorMessage = nil
        defer {
            if botsLoadGeneration == expectedGeneration {
                isLoadingBots = false
            }
        }

        let result = await controller.refreshBots()
        guard botsLoadGeneration == expectedGeneration else { return }
        switch result {
        case .success:
            loadErrorMessage = nil
            hasConfirmedDirectory = true
        case .failure(let error):
            loadErrorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "bots.error.load"
            )
        }
    }

    private func performReset(_ bot: BotSummary) async {
        deleteErrorMessage = nil
        do {
            _ = try await controller.resetBotConversation(id: bot.id)
            triggerHaptic(.medium)
            showToast(
                NSLocalizedString("bots.toast.reset", comment: ""),
                systemImage: "arrow.counterclockwise"
            )
        } catch let error {
            deleteErrorMessage = BotAPIErrorFormatter.resetErrorMessage(for: error)
        }
    }

    private func performDelete(_ bot: BotSummary) async {
        deleteErrorMessage = nil
        do {
            try await controller.deleteBot(id: bot.id)
            hasConfirmedDirectory = true
            triggerHaptic(.medium)
            showToast(
                NSLocalizedString("bots.toast.deleted", comment: ""),
                systemImage: "trash"
            )
        } catch let error {
            deleteErrorMessage = BotAPIErrorFormatter.deleteErrorMessage(for: error)
        }
    }

    private func showToast(_ message: String, systemImage: String? = nil) {
        toastTask?.cancel()
        let next = KorgiToast(message: message, systemImage: systemImage)
        toast = next
        toastTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            if toast?.id == next.id {
                toast = nil
            }
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
