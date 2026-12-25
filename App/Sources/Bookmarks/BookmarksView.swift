import KorgiCore
import SwiftUI
import UIKit

private enum BookmarkAttachmentSheet: Identifiable {
    case quickLook(url: URL, title: String)
    case exportFile(url: URL)
    case share(url: URL)
    case sources(id: UUID, items: [SourceCitation])
    case activity(id: UUID, presentation: AssistantTurnPresentation, runId: String?)
    case artifact(InlineArtifactCardData)

    var id: String {
        switch self {
        case .quickLook(let url, _): "ql:\(url.path)"
        case .exportFile(let url): "export:\(url.path)"
        case .share(let url): "share:\(url.path)"
        case .sources(let id, _): "sources:\(id.uuidString)"
        case .activity(let id, _, _): "activity:\(id.uuidString)"
        case .artifact(let card): "artifact:\(card.artifactId):v\(card.version)"
        }
    }
}

/// Displays and manages bookmarked assistant turns across all chats.
/// Reuses `StoredMessageRow` so Markdown, code copy, tool cards, and attachments match chat rendering.
struct BookmarksView: View {
    @Bindable var controller: AppSessionController
    @Bindable var viewModel: BookmarksViewModel
    let showDrawerButton: Bool
    let onOpenDrawer: () -> Void
    let onOpenNotifications: () -> Void
    let onOpenSourceChat: (ChatDetail, String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var activeAttachmentSheet: BookmarkAttachmentSheet?
    @State private var expandedBookmarkIds: Set<String> = []
    @State private var isPreparingFileAction = false
    @State private var fileActionError: String?

    var body: some View {
        Group {
            if viewModel.isLoading && viewModel.bookmarks.isEmpty {
                BookmarksSkeletonList()
            } else if let errorMessage = viewModel.errorMessage, viewModel.bookmarks.isEmpty {
                errorEmptyState(message: errorMessage)
            } else if viewModel.bookmarks.isEmpty && viewModel.hasLoadedOnce {
                emptyBookmarksState
            } else {
                bookmarksListView
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .top, spacing: 0) {
            if viewModel.isOffline || controller.isOffline {
                OfflineBannerView {
                    Task { await viewModel.refresh(showSkeletonIfEmpty: viewModel.bookmarks.isEmpty) }
                }
                .zIndex(1)
            }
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
        .navigationTitle(NSLocalizedString("bookmarks.title", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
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

            ToolbarItem(placement: .topBarTrailing) {
                NotificationsBellToolbarButton(
                    unreadCount: controller.unreadNotificationCount,
                    action: onOpenNotifications
                )
            }
        }
        .task {
            await viewModel.loadIfNeeded()
        }
        .sheet(item: $activeAttachmentSheet) { sheet in
            switch sheet {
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

            case .sources(_, let items):
                SourcesSheetView(sources: items)

            case .activity(_, let presentation, let runId):
                TurnActivitySheetView(
                    presentation: presentation,
                    controller: controller,
                    runId: runId,
                    canInspectRun: runId != nil,
                    isStreaming: false
                )

            case .artifact(let card):
                ArtifactCanvasSheetView(
                    controller: controller,
                    artifactId: card.artifactId,
                    initialVersion: card.version,
                    initialTitle: card.title,
                    initialKind: card.kind,
                    initialLanguage: card.language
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

    // MARK: - Bookmarks List

    private var bookmarksListView: some View {
        List {
            ForEach(viewModel.bookmarks) { bookmark in
                BookmarkCardView(
                    bookmark: bookmark,
                    sourceChatTitle: viewModel.displaySourceChatTitle(for: bookmark),
                    isSourceChatDeleted: viewModel.isKnownDeletedSourceChat(bookmark),
                    isOpeningSourceChat: viewModel.openingSourceChatForMessageId == bookmark.id,
                    isExpanded: expandedBookmarkIds.contains(bookmark.id),
                    knownBots: controller.cachedBots,
                    transferManager: controller.attachmentTransferManager,
                    attachmentActions: attachmentActions,
                    onToggleExpanded: {
                        triggerHaptic(.light)
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                            if expandedBookmarkIds.contains(bookmark.id) {
                                expandedBookmarkIds.remove(bookmark.id)
                            } else {
                                expandedBookmarkIds.insert(bookmark.id)
                            }
                        }
                    },
                    onTapSourceHeader: {
                        Task {
                            await viewModel.openSourceChat(
                                for: bookmark,
                                hapticsEnabled: hapticsEnabled,
                                onOpen: onOpenSourceChat
                            )
                        }
                    },
                    onOpenSources: { sources in
                        activeAttachmentSheet = .sources(id: UUID(), items: sources)
                    },
                    onOpenActivity: { presentation in
                        activeAttachmentSheet = .activity(
                            id: UUID(),
                            presentation: presentation,
                            runId: bookmark.runId
                        )
                    },
                    onOpenArtifact: { card in
                        triggerHaptic(.light)
                        activeAttachmentSheet = .artifact(card)
                    }
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 7, leading: 16, bottom: 7, trailing: 16))
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        triggerHaptic(.medium)
                        Task { await viewModel.removeBookmark(bookmark) }
                    } label: {
                        Label(
                            NSLocalizedString("bookmarks.action.remove", comment: ""),
                            systemImage: "bookmark.slash"
                        )
                    }
                }
                .contextMenu {
                    Button {
                        Task {
                            await viewModel.openSourceChat(
                                for: bookmark,
                                hapticsEnabled: hapticsEnabled,
                                onOpen: onOpenSourceChat
                            )
                        }
                    } label: {
                        Label(
                            NSLocalizedString("bookmarks.action.open_chat", comment: ""),
                            systemImage: "arrow.up.right.square"
                        )
                    }

                    let copyText = bookmark.plainTextContent
                    if !copyText.isEmpty {
                        Button {
                            UIPasteboard.general.string = copyText
                            triggerHaptic(.light)
                            viewModel.showToast(
                                NSLocalizedString("chat.code.copied", comment: ""),
                                systemImage: "checkmark"
                            )
                        } label: {
                            Label(
                                NSLocalizedString("chat.code.copy", comment: ""),
                                systemImage: "doc.on.doc"
                            )
                        }
                    }

                    Divider()

                    Button(role: .destructive) {
                        triggerHaptic(.medium)
                        Task { await viewModel.removeBookmark(bookmark) }
                    } label: {
                        Label(
                            NSLocalizedString("bookmarks.action.remove", comment: ""),
                            systemImage: "bookmark.slash"
                        )
                    }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 6, for: .scrollContent)
        .contentMargins(.bottom, 20, for: .scrollContent)
        .refreshable {
            await viewModel.refresh(showSkeletonIfEmpty: false)
        }
    }

    // MARK: - Empty & Error States

    private var emptyBookmarksState: some View {
        ScrollView {
            VStack(spacing: 14) {
                Spacer(minLength: 96)

                Image(systemName: "bookmark")
                    .font(.title.weight(.medium))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 68, height: 68)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(NSLocalizedString("bookmarks.empty.title", comment: ""))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)

                Text(NSLocalizedString("bookmarks.empty.subtitle", comment: ""))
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
                .controlSize(.regular)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .refreshable {
            await viewModel.refresh(showSkeletonIfEmpty: true)
        }
    }

    // MARK: - Attachment Actions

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

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Bookmark Card

private struct BookmarkCardView: View {
    private static let collapsedMaxHeight: CGFloat = 180

    let bookmark: ChatMessage
    let sourceChatTitle: String?
    let isSourceChatDeleted: Bool
    let isOpeningSourceChat: Bool
    let isExpanded: Bool
    let knownBots: [BotSummary]
    let transferManager: AttachmentTransferManager
    let attachmentActions: AttachmentActions
    let onToggleExpanded: () -> Void
    let onTapSourceHeader: () -> Void
    let onOpenSources: ([SourceCitation]) -> Void
    let onOpenActivity: (AssistantTurnPresentation) -> Void
    let onOpenArtifact: (InlineArtifactCardData) -> Void

    @State private var isOverflowing: Bool = false

    private var headerTitle: String {
        if let sourceChatTitle, !sourceChatTitle.isEmpty {
            return sourceChatTitle
        }
        if isSourceChatDeleted {
            return NSLocalizedString("bookmarks.source_deleted", comment: "")
        }
        return NSLocalizedString("bookmarks.open_source_chat", comment: "")
    }

    private var shortModelName: String? {
        guard let raw = bookmark.metadata?["model"]?.stringValue, !raw.isEmpty else {
            return nil
        }
        return raw.split(separator: "/").last.map(String.init) ?? raw
    }

    private var isCollapsedPreview: Bool {
        !isExpanded && isOverflowing
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onTapSourceHeader) {
                HStack(spacing: 8) {
                    Image(systemName: isSourceChatDeleted ? "archivebox" : "bubble.left.and.text.bubble.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isSourceChatDeleted ? KorgiTheme.textMuted : KorgiTheme.primary)

                    Text(headerTitle)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(isSourceChatDeleted ? KorgiTheme.textMuted : KorgiTheme.textPrimary)
                        .lineLimit(1)

                    if isOpeningSourceChat {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(KorgiTheme.primary)
                    } else if !isSourceChatDeleted {
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                    }

                    Spacer(minLength: 6)

                    if let bookmarkedAt = bookmark.bookmarkedAt {
                        Text(formattedDate(bookmarkedAt))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headerTitle)

            Divider()
                .overlay(KorgiTheme.border.opacity(0.6))

            ZStack(alignment: .bottom) {
                StoredMessageRow(
                    message: bookmark,
                    transferManager: transferManager,
                    attachmentActions: attachmentActions,
                    knownBots: knownBots,
                    showInlineTodos: true,
                    onOpenSources: onOpenSources,
                    onOpenActivity: onOpenActivity,
                    onOpenArtifact: onOpenArtifact
                )
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                updateOverflow(height: geo.size.height)
                            }
                            .onChange(of: geo.size.height) { _, newHeight in
                                updateOverflow(height: newHeight)
                            }
                    }
                )
                .allowsHitTesting(!isCollapsedPreview)
                .frame(
                    maxHeight: isExpanded ? nil : Self.collapsedMaxHeight,
                    alignment: .top
                )
                .clipped()

                if isCollapsedPreview {
                    LinearGradient(
                        colors: [
                            KorgiTheme.surface.opacity(0.0),
                            KorgiTheme.surface.opacity(0.88),
                            KorgiTheme.surface,
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 52)
                    .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if isCollapsedPreview {
                    onToggleExpanded()
                }
            }

            if shortModelName != nil || isOverflowing {
                HStack(spacing: 8) {
                    if let modelName = shortModelName {
                        HStack(spacing: 6) {
                            Image(systemName: "bookmark.fill")
                                .font(.caption2)
                                .foregroundStyle(KorgiTheme.primary)
                            Text(modelName)
                                .font(.caption2.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 8)

                    if isOverflowing {
                        Button(action: onToggleExpanded) {
                            HStack(spacing: 4) {
                                Text(
                                    isExpanded
                                        ? NSLocalizedString("bookmarks.action.show_less", comment: "")
                                        : NSLocalizedString("bookmarks.action.show_more", comment: "")
                                )
                                .font(.caption.weight(.semibold))
                                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                            .foregroundStyle(KorgiTheme.primary)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bookmarks.card.\(bookmark.id).expand_toggle")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }

    private func updateOverflow(height: CGFloat) {
        let overflowing = height > Self.collapsedMaxHeight + 8
        if isOverflowing != overflowing {
            isOverflowing = overflowing
        }
    }

    private func formattedDate(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }
}

// MARK: - Skeleton Loading List

private struct BookmarksSkeletonList: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                ForEach(0..<3, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            skeletonPill(width: index == 1 ? 150 : 124, height: 13)
                            Spacer()
                            skeletonPill(width: 48, height: 11)
                        }

                        Divider()
                            .overlay(KorgiTheme.border.opacity(0.45))

                        VStack(alignment: .leading, spacing: 8) {
                            skeletonPill(width: .infinity, height: 14)
                            skeletonPill(width: .infinity, height: 14)
                            skeletonPill(width: index == 0 ? 190 : 230, height: 14)
                        }

                        skeletonPill(width: 96, height: 11)
                            .padding(.top, 2)
                    }
                    .padding(14)
                    .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.75)
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 20)
            .opacity(reduceMotion ? 0.75 : (pulse ? 0.55 : 0.95))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: pulse)
            .onAppear {
                if !reduceMotion {
                    pulse = true
                }
            }
        }
        .accessibilityLabel(NSLocalizedString("bookmarks.loading", comment: ""))
    }

    private func skeletonPill(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .fill(KorgiTheme.surfaceSubtle)
            .frame(maxWidth: width == .infinity ? .infinity : width, minHeight: height, maxHeight: height)
    }
}
