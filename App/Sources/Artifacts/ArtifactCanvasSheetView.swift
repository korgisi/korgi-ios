import KorgiCore
import SwiftUI
import UIKit

/// Interactive Studio Canvas sheet for viewing versioned artifacts (`html`, `svg`, `markdown`, `mermaid`, `code`).
/// Provides Preview and Code tabs, a `v1..vN` version picker with authoring bot & summary metadata,
/// copy & file export/share actions, and automatic switching to newer versions while a bot updates it live.
struct ArtifactCanvasSheetView: View {
    enum CanvasTab: String, CaseIterable, Identifiable {
        case preview
        case code

        var id: String { rawValue }
    }

    @Bindable var controller: AppSessionController
    @State private var viewModel: ArtifactCanvasViewModel
    let liveArtifactVersion: Int?
    var onOpenChat: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var selectedTab: CanvasTab = .preview
    @State private var shareFileURL: URL?
    @State private var copied = false

    init(
        controller: AppSessionController,
        artifactId: String,
        initialVersion: Int? = nil,
        initialTitle: String? = nil,
        initialKind: ArtifactKind = .code,
        initialLanguage: String? = nil,
        initialChatId: String? = nil,
        liveArtifactVersion: Int? = nil,
        onOpenChat: ((String) -> Void)? = nil
    ) {
        self.controller = controller
        self._viewModel = State(
            initialValue: ArtifactCanvasViewModel(
                controller: controller,
                artifactId: artifactId,
                initialVersion: initialVersion,
                initialTitle: initialTitle,
                initialKind: initialKind,
                initialLanguage: initialLanguage,
                initialChatId: initialChatId
            )
        )
        self.liveArtifactVersion = liveArtifactVersion
        self.onOpenChat = onOpenChat
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                topControlBar
                versionMetadataStrip

                Divider()
                    .overlay(KorgiTheme.border.opacity(0.6))

                canvasBody
            }
            .background(KorgiTheme.background.ignoresSafeArea())
            .navigationTitle(viewModel.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(NSLocalizedString("common.done", comment: "")) {
                        dismiss()
                    }
                    .foregroundStyle(KorgiTheme.primary)
                    .accessibilityIdentifier("artifacts.canvas.done_button")
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if let chatId = viewModel.chatId, let onOpenChat {
                        Button {
                            dismiss()
                            onOpenChat(chatId)
                        } label: {
                            Image(systemName: "bubble.left.and.text.bubble.right")
                                .foregroundStyle(KorgiTheme.textPrimary)
                        }
                        .accessibilityLabel(NSLocalizedString("artifacts.action.open_chat", comment: ""))
                        .accessibilityIdentifier("artifacts.canvas.open_chat_button")
                    }

                    Button {
                        copySource()
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? KorgiTheme.primary : KorgiTheme.textPrimary)
                    }
                    .disabled(viewModel.selectedContent.isEmpty)
                    .accessibilityLabel(
                        copied
                            ? NSLocalizedString("chat.code.copied", comment: "")
                            : NSLocalizedString("chat.code.copy", comment: "")
                    )
                    .accessibilityIdentifier("artifacts.canvas.copy_button")

                    Button {
                        if let url = viewModel.prepareExportFileURL() {
                            triggerHaptic(.light)
                            shareFileURL = url
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .disabled(viewModel.selectedContent.isEmpty)
                    .accessibilityLabel(NSLocalizedString("artifacts.canvas.share", comment: ""))
                    .accessibilityIdentifier("artifacts.canvas.share_button")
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
        }
        .task {
            await viewModel.loadInitial()
        }
        .onChange(of: liveArtifactVersion) { _, newVersion in
            guard let newVersion else { return }
            Task {
                await viewModel.handleLiveVersionUpdate(newVersion)
            }
        }
        .sheet(
            isPresented: Binding(
                get: { shareFileURL != nil },
                set: { if !$0 { shareFileURL = nil } }
            )
        ) {
            if let shareFileURL {
                ShareSheetView(items: [shareFileURL])
                    .presentationDetents([.medium, .large])
            }
        }
        .accessibilityIdentifier("artifacts.canvas.sheet")
    }

    // MARK: - Top Controls (Preview/Code Segmented Picker + Version Menu)

    private var topControlBar: some View {
        HStack(spacing: 10) {
            Picker("", selection: $selectedTab) {
                Text(NSLocalizedString("artifacts.canvas.tab.preview", comment: ""))
                    .tag(CanvasTab.preview)
                Text(NSLocalizedString("artifacts.canvas.tab.code", comment: ""))
                    .tag(CanvasTab.code)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("artifacts.canvas.tab_picker")

            versionPickerMenu
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(KorgiTheme.surface)
    }

    @ViewBuilder
    private var versionPickerMenu: some View {
        let versions = viewModel.orderedVersionsDescending
        if versions.count > 1 {
            Menu {
                ForEach(versions) { version in
                    Button {
                        triggerHaptic(.light)
                        Task { await viewModel.selectVersion(version.version) }
                    } label: {
                        HStack {
                            Text(versionMenuTitle(version))
                            if version.version == viewModel.selectedVersion {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    if viewModel.isSwitchingVersion {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(KorgiTheme.primary)
                    } else {
                        Text("v\(viewModel.selectedVersion)")
                            .font(.caption.monospacedDigit().weight(.semibold))
                    }
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(KorgiTheme.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(KorgiTheme.primarySoft, in: Capsule())
            }
            .accessibilityLabel(
                String(
                    format: NSLocalizedString("artifacts.canvas.version_picker_a11y", comment: ""),
                    viewModel.selectedVersion,
                    viewModel.latestVersion
                )
            )
            .accessibilityIdentifier("artifacts.canvas.version_picker")
        } else {
            Text("v\(viewModel.selectedVersion)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(KorgiTheme.primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(KorgiTheme.primarySoft, in: Capsule())
                .accessibilityIdentifier("artifacts.canvas.version_pill")
        }
    }

    private func versionMenuTitle(_ version: ArtifactVersionSummary) -> String {
        var parts = ["v\(version.version)"]
        if let botName = version.botName, !botName.isEmpty {
            parts.append(botName)
        }
        if let summary = version.summary?.trimmingCharacters(in: .whitespacesAndNewlines), !summary.isEmpty {
            parts.append("— \(summary)")
        }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private var versionMetadataStrip: some View {
        let meta = viewModel.selectedVersionSummary
        let botName = meta?.botName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let summary = meta?.summary?.trimmingCharacters(in: .whitespacesAndNewlines)

        HStack(spacing: 8) {
            Label(
                viewModel.kind.badgeLabel(language: viewModel.language),
                systemImage: viewModel.kind.symbolName
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(KorgiTheme.textSecondary)

            if let botName, !botName.isEmpty {
                Text("·")
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                HStack(spacing: 4) {
                    if let bot = controller.cachedBots.first(where: { $0.id == meta?.botId || $0.name == botName }) {
                        BotAvatarCircle(avatar: bot.avatar, size: 15)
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
            }

            if let summary, !summary.isEmpty {
                Text("·")
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            if let pendingVersion = viewModel.pendingLiveUpdateVersion, pendingVersion > viewModel.latestVersion {
                Button {
                    triggerHaptic(.light)
                    Task { await viewModel.retryPendingLiveUpdate() }
                } label: {
                    HStack(spacing: 4) {
                        if viewModel.isRefreshingLiveUpdate {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(KorgiTheme.primary)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.caption2.weight(.semibold))
                        }
                        Text("v\(pendingVersion)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                    }
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(KorgiTheme.primarySoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(viewModel.isRefreshingLiveUpdate)
                .accessibilityLabel(
                    String(
                        format: NSLocalizedString("artifacts.canvas.updated_to_version", comment: ""),
                        pendingVersion
                    )
                )
                .accessibilityIdentifier("artifacts.canvas.retry_live_update")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
        .background(KorgiTheme.surfaceSubtle.opacity(0.65))
    }

    // MARK: - Canvas Body

    @ViewBuilder
    private var canvasBody: some View {
        if viewModel.isLoading && viewModel.selectedContent.isEmpty {
            VStack(spacing: 12) {
                Spacer()
                ProgressView()
                    .tint(KorgiTheme.primary)
                Text(NSLocalizedString("artifacts.canvas.loading", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let errorMessage = viewModel.errorMessage, viewModel.selectedContent.isEmpty {
            VStack(spacing: 14) {
                Spacer()
                Image(systemName: "exclamationmark.triangle")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.primary)
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 28)
                Button(NSLocalizedString("chat.error.retry", comment: "")) {
                    Task { await viewModel.loadInitial() }
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            switch selectedTab {
            case .preview:
                previewTabContent
            case .code:
                codeTabContent
            }
        }
    }

    @ViewBuilder
    private var previewTabContent: some View {
        switch viewModel.kind {
        case .html, .svg:
            SandboxedArtifactWebView(
                kind: viewModel.kind,
                source: viewModel.selectedContent,
                isDarkMode: colorScheme == .dark
            )
            .ignoresSafeArea(edges: .bottom)
            .accessibilityIdentifier("artifacts.canvas.webview_preview")

        case .mermaid:
            ScrollView {
                MermaidDiagramView(
                    source: viewModel.selectedContent,
                    title: viewModel.title,
                    showChrome: false
                )
                .padding(16)
            }
            .accessibilityIdentifier("artifacts.canvas.mermaid_preview")

        case .markdown:
            ScrollView {
                MarkdownMessageView(
                    markdown: viewModel.selectedContent,
                    enableInlineTextSelection: true
                )
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("artifacts.canvas.markdown_preview")

        case .code, .unknown:
            codeTabContent
        }
    }

    private var codeTabContent: some View {
        ScrollView {
            HighlightedCodeBlockView(
                language: viewModel.highlightLanguage,
                code: viewModel.selectedContent,
                showLineNumbers: true,
                showHeader: false
            )
            .padding(16)
        }
        .accessibilityIdentifier("artifacts.canvas.code_view")
    }

    private func copySource() {
        guard !viewModel.selectedContent.isEmpty else { return }
        UIPasteboard.general.string = viewModel.selectedContent
        triggerHaptic(.light)
        copied = true
        viewModel.showToast(NSLocalizedString("chat.code.copied", comment: ""), systemImage: "checkmark")
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copied = false
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
