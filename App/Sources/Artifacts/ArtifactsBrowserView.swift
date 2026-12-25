import KorgiCore
import SwiftUI
import UIKit

/// Full Artifacts browser (`GET /api/v1/artifacts`) replacing the sidebar placeholder.
/// Lists non-incognito artifacts across chats with kind & bot filters, search, canvas preview,
/// jump-to-chat navigation, and delete confirmation.
struct ArtifactsBrowserView: View {
    @Bindable var controller: AppSessionController
    @Bindable var viewModel: ArtifactsBrowserViewModel
    let showDrawerButton: Bool
    let onOpenDrawer: () -> Void
    let onOpenNotifications: () -> Void
    let onOpenChat: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var selectedArtifact: ArtifactSummary?
    @State private var artifactToDelete: ArtifactSummary?

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.artifacts.isEmpty || viewModel.hasActiveFilters {
                filterBar
            }

            Group {
                if viewModel.isLoading && viewModel.artifacts.isEmpty {
                    loadingSkeleton
                } else if let errorMessage = viewModel.errorMessage, viewModel.artifacts.isEmpty {
                    errorEmptyState(message: errorMessage)
                } else if viewModel.artifacts.isEmpty && viewModel.hasLoadedOnce {
                    emptyArtifactsState
                } else if viewModel.filteredArtifacts.isEmpty {
                    filteredEmptyState
                } else {
                    artifactsList
                }
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .top, spacing: 0) {
            if viewModel.isOffline || controller.isOffline {
                OfflineBannerView {
                    Task { await viewModel.refresh(showSkeletonIfEmpty: viewModel.artifacts.isEmpty) }
                }
                .zIndex(1)
            }
        }
        .overlay(alignment: .top) {
            if let toast = viewModel.toast {
                KorgiToastBanner(message: toast.message, systemImage: toast.systemImage)
                    .padding(.top, 10)
                    .padding(.horizontal, 16)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.25, bounce: 0.12), value: viewModel.toast)
        .navigationTitle(NSLocalizedString("sidebar.nav.artifacts", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $viewModel.searchQuery,
            placement: .navigationBarDrawer(displayMode: .automatic),
            prompt: Text(NSLocalizedString("artifacts.browser.search_placeholder", comment: ""))
        )
        .toolbar {
            if showDrawerButton {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onOpenDrawer) {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("chat.nav.drawer", comment: ""))
                }
            }

            ToolbarItemGroup(placement: .topBarTrailing) {
                botFilterMenu
                NotificationsBellToolbarButton(
                    unreadCount: controller.unreadNotificationCount,
                    action: onOpenNotifications
                )
            }
        }
        .task {
            await viewModel.loadIfNeeded()
        }
        .sheet(item: $selectedArtifact) { artifact in
            ArtifactCanvasSheetView(
                controller: controller,
                artifactId: artifact.id,
                initialVersion: artifact.latestVersion,
                initialTitle: artifact.title,
                initialKind: artifact.kind,
                initialLanguage: artifact.language,
                initialChatId: artifact.chatId,
                onOpenChat: { chatId in
                    onOpenChat(chatId)
                }
            )
        }
        .confirmationDialog(
            NSLocalizedString("artifacts.delete.title", comment: ""),
            isPresented: Binding(
                get: { artifactToDelete != nil },
                set: { if !$0 { artifactToDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(NSLocalizedString("artifacts.delete.confirm", comment: ""), role: .destructive) {
                if let target = artifactToDelete {
                    artifactToDelete = nil
                    triggerHaptic(.medium)
                    Task { await viewModel.deleteArtifact(target) }
                }
            }
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                artifactToDelete = nil
            }
        } message: {
            Text(NSLocalizedString("artifacts.delete.message", comment: ""))
        }
        .accessibilityIdentifier("artifacts.browser.view")
    }

    // MARK: - Kind Chips & Bot Filter Menu

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                kindChip(title: NSLocalizedString("artifacts.filter.all", comment: ""), kind: nil)
                ForEach(ArtifactKind.knownCases, id: \.self) { kind in
                    kindChip(title: kind.badgeLabel(), kind: kind, symbol: kind.symbolName)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    private func kindChip(title: String, kind: ArtifactKind?, symbol: String? = nil) -> some View {
        let isSelected = viewModel.selectedKind == kind
        return Button {
            triggerHaptic(.light)
            viewModel.selectedKind = kind
        } label: {
            HStack(spacing: 5) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.caption2.weight(.semibold))
                }
                Text(title)
                    .font(.caption.weight(.semibold))
            }
            .foregroundStyle(isSelected ? .white : KorgiTheme.textSecondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                isSelected ? KorgiTheme.primary : KorgiTheme.surface,
                in: Capsule()
            )
            .overlay(
                Capsule()
                    .stroke(isSelected ? Color.clear : KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
            )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var botFilterMenu: some View {
        Menu {
            Button {
                viewModel.selectedBotFilter = .all
            } label: {
                HStack {
                    Text(NSLocalizedString("artifacts.filter.all_bots", comment: ""))
                    if viewModel.selectedBotFilter == .all {
                        Image(systemName: "checkmark")
                    }
                }
            }

            Button {
                viewModel.selectedBotFilter = .regularChats
            } label: {
                HStack {
                    Text(NSLocalizedString("artifacts.filter.regular_chats", comment: ""))
                    if viewModel.selectedBotFilter == .regularChats {
                        Image(systemName: "checkmark")
                    }
                }
            }

            if !viewModel.availableBotFilters.isEmpty {
                Divider()
                ForEach(viewModel.availableBotFilters, id: \.id) { bot in
                    Button {
                        viewModel.selectedBotFilter = .bot(id: bot.id, name: bot.name)
                    } label: {
                        HStack {
                            Text(bot.name)
                            if case .bot(let selectedId, _) = viewModel.selectedBotFilter, selectedId == bot.id {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            }
        } label: {
            Image(
                systemName: viewModel.selectedBotFilter == .all
                    ? "line.3.horizontal.decrease.circle"
                    : "line.3.horizontal.decrease.circle.fill"
            )
            .foregroundStyle(viewModel.selectedBotFilter == .all ? KorgiTheme.textPrimary : KorgiTheme.primary)
        }
        .accessibilityLabel(NSLocalizedString("artifacts.filter.by_bot", comment: ""))
        .accessibilityIdentifier("artifacts.browser.bot_filter")
    }

    // MARK: - Artifacts List

    private var artifactsList: some View {
        List {
            ForEach(viewModel.filteredArtifacts) { artifact in
                ArtifactBrowserRow(
                    artifact: artifact,
                    sourceChatTitle: viewModel.sourceChatTitle(for: artifact),
                    botAvatar: artifact.botId.flatMap { id in
                        controller.cachedBots.first(where: { $0.id == id })?.avatar
                    },
                    onOpen: {
                        triggerHaptic(.light)
                        selectedArtifact = artifact
                    }
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button(role: .destructive) {
                        artifactToDelete = artifact
                    } label: {
                        Label(
                            NSLocalizedString("artifacts.delete.confirm", comment: ""),
                            systemImage: "trash"
                        )
                    }
                    .disabled(controller.isOffline)
                }
                .contextMenu {
                    Button {
                        selectedArtifact = artifact
                    } label: {
                        Label(
                            NSLocalizedString("artifacts.action.open_canvas", comment: ""),
                            systemImage: "rectangle.expand.vertical"
                        )
                    }

                    Button {
                        onOpenChat(artifact.chatId)
                    } label: {
                        Label(
                            NSLocalizedString("artifacts.action.open_chat", comment: ""),
                            systemImage: "arrow.up.right.square"
                        )
                    }

                    Divider()

                    Button(role: .destructive) {
                        artifactToDelete = artifact
                    } label: {
                        Label(
                            NSLocalizedString("artifacts.delete.confirm", comment: ""),
                            systemImage: "trash"
                        )
                    }
                    .disabled(controller.isOffline)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .contentMargins(.bottom, 20, for: .scrollContent)
        .refreshable {
            await viewModel.refresh(showSkeletonIfEmpty: false)
        }
    }

    // MARK: - Empty, Loading & Error States

    private var loadingSkeleton: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KorgiTheme.surface)
                        .frame(height: 82)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.75)
                        )
                }
            }
            .padding(16)
        }
        .redacted(reason: .placeholder)
    }

    private var emptyArtifactsState: some View {
        ScrollView {
            VStack(spacing: 14) {
                Spacer(minLength: 96)

                Image(systemName: "square.stack.3d.up")
                    .font(.title.weight(.medium))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 68, height: 68)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(NSLocalizedString("artifacts.empty.title", comment: ""))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                Text(NSLocalizedString("artifacts.empty.subtitle", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .refreshable {
            await viewModel.refresh(showSkeletonIfEmpty: false)
        }
    }

    private var filteredEmptyState: some View {
        ScrollView {
            VStack(spacing: 12) {
                Spacer(minLength: 84)

                Image(systemName: "line.3.horizontal.decrease.circle")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityHidden(true)

                Text(NSLocalizedString("artifacts.filter.empty", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)

                Button(NSLocalizedString("artifacts.filter.clear", comment: "")) {
                    viewModel.clearFilters()
                }
                .buttonStyle(.bordered)
                .tint(KorgiTheme.primary)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
    }

    private func errorEmptyState(message: String) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Spacer(minLength: 96)

                Image(systemName: "exclamationmark.triangle")
                    .font(.title.weight(.medium))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 64, height: 64)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Button(NSLocalizedString("chat.error.retry", comment: "")) {
                    Task { await viewModel.refresh(showSkeletonIfEmpty: true) }
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .refreshable {
            await viewModel.refresh(showSkeletonIfEmpty: true)
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Row Card

private struct ArtifactBrowserRow: View {
    let artifact: ArtifactSummary
    let sourceChatTitle: String?
    let botAvatar: String?
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: artifact.kind.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 40, height: 40)
                    .background(KorgiTheme.primarySoft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(artifact.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        Text("v\(artifact.latestVersion)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.primarySoft, in: Capsule())
                    }

                    HStack(spacing: 6) {
                        Text(artifact.kind.badgeLabel(language: artifact.language))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(KorgiTheme.surfaceSubtle, in: Capsule())

                        if let botName = artifact.botName, !botName.isEmpty {
                            HStack(spacing: 4) {
                                if let botAvatar {
                                    BotAvatarCircle(avatar: botAvatar, size: 15)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.caption2)
                                        .foregroundStyle(KorgiTheme.primary)
                                }
                                Text(botName)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        } else if let sourceChatTitle, !sourceChatTitle.isEmpty {
                            Text(sourceChatTitle)
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 4)

                        Text(artifact.updatedAt, style: .relative)
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.85), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("artifacts.browser.row.\(artifact.id)")
    }
}
