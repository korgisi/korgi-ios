import KorgiCore
import SwiftUI
import UIKit

enum SettingsDestination: Hashable {
    case changePassword
    case models
    case retrievalModel
    case goalLimits
    case bots
    case persona
    case memories
    case mcpServers
    case usage
}

/// Full Korgi Settings sheet drawer with NavigationStack sub-screens:
/// Server connection & password, Default model, Goal & Run limits, Bots & Memory,
/// MCP servers (feature-gated), BYOK Usage, General preferences (Appearance, Language, Haptics, Notifications),
/// and About links.
struct SettingsSheetView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession
    let initialDestination: SettingsDestination?
    let onOpenNotifications: () -> Void
    var onStartNewChat: () -> Void = {}
    var onSelectBot: (BotSummary) -> Void = { _ in }

    private typealias Destination = SettingsDestination

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var navigationPath: [SettingsDestination]
    @State private var searchQuery: String = ""
    @State private var isNotificationSettingsPresented: Bool = false
    @State private var isRefreshingServer: Bool = false
    @State private var showSignOutConfirm: Bool = false
    @State private var showChangeServerConfirm: Bool = false

    init(
        controller: AppSessionController,
        session: ActiveServerSession,
        initialDestination: SettingsDestination? = nil,
        onOpenNotifications: @escaping () -> Void,
        onStartNewChat: @escaping () -> Void = {},
        onSelectBot: @escaping (BotSummary) -> Void = { _ in }
    ) {
        self.controller = controller
        self.session = session
        self.initialDestination = initialDestination
        self.onOpenNotifications = onOpenNotifications
        self.onStartNewChat = onStartNewChat
        self.onSelectBot = onSelectBot
        self._navigationPath = State(initialValue: initialDestination.map { [$0] } ?? [])
    }

    private var currentSession: ActiveServerSession {
        controller.activeSession ?? session
    }

    private var displayUsername: String {
        controller.me?.username ?? currentSession.username ?? "admin"
    }

    private var isMcpEnabled: Bool {
        currentSession.mcpFeatureEnabled != false
    }

    private var appVersionDisplay: String {
        let version = ClientEnvironment.defaultAppVersion()
        let build = AppConstants.appBuildNumber()
        return "\(version) (\(build))"
    }

    private var connectionStatus: (label: String, color: Color) {
        if controller.isOffline {
            return (NSLocalizedString("settings.status.offline", comment: ""), .red)
        }
        if controller.isRealtimeConnected {
            return (NSLocalizedString("settings.status.connected", comment: ""), .green)
        }
        return (NSLocalizedString("settings.status.online", comment: ""), .orange)
    }

    private var activeModelDisplayName: String? {
        guard let modelId = controller.effectiveDefaultModelId else { return nil }
        if let option = controller.models?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return ModelProviderInfo.shortModelName(for: modelId)
    }

    private var activeRetrievalModelDisplayName: String? {
        guard let modelId = controller.effectiveRetrievalModelId else { return nil }
        if let option = controller.models?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return ModelProviderInfo.shortModelName(for: modelId)
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { controller.appAppearance },
            set: { controller.setAppearance($0) }
        )
    }

    private var languageBinding: Binding<AppLanguage> {
        Binding(
            get: { controller.appLanguage },
            set: { controller.setLanguage($0) }
        )
    }

    private func matchesSearch(_ candidates: String...) -> Bool {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        let combined = candidates.joined(separator: " ").lowercased()
        return combined.contains(trimmed)
    }

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if matchesSearch(
                        displayUsername,
                        currentSession.serverURL.absoluteString,
                        currentSession.serverName ?? "",
                        currentSession.serverVersion ?? "",
                        connectionStatus.label
                    ) {
                        profileServerCard
                    }

                    workspaceSection
                    botsAndMemorySection
                    usageSection
                    generalSection
                    serverAccountSection
                    aboutSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 20)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await refreshServerMetadata()
            }
            .background(KorgiSunbeamBackground())
            .safeAreaInset(edge: .bottom, spacing: 0) {
                searchSettingsBar
            }
            .navigationTitle(NSLocalizedString("settings.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
                }
            }
            .navigationDestination(for: Destination.self) { destination in
                switch destination {
                case .changePassword:
                    ChangePasswordView(controller: controller)
                case .models:
                    DefaultModelSettingsView(controller: controller)
                case .retrievalModel:
                    RetrievalModelSettingsView(controller: controller)
                case .goalLimits:
                    GoalLimitsSettingsView(controller: controller)
                case .bots:
                    BotsSettingsEntryView(
                        controller: controller,
                        onStartNewChat: {
                            dismiss()
                            onStartNewChat()
                        },
                        onSelectBot: { bot in
                            dismiss()
                            onSelectBot(bot)
                        }
                    )
                case .persona:
                    PersonaSettingsView(controller: controller)
                case .memories:
                    MemoriesSettingsView(controller: controller)
                case .mcpServers:
                    McpServersView(controller: controller)
                case .usage:
                    UsageSettingsView(controller: controller)
                }
            }
        }
        .presentationCornerRadius(32)
        .presentationDragIndicator(.hidden)
        .sheet(isPresented: $isNotificationSettingsPresented) {
            NotificationSettingsSheetView(controller: controller) {
                dismiss()
                onOpenNotifications()
            }
        }
        .alert(
            NSLocalizedString("settings.sign_out.confirm_title", comment: ""),
            isPresented: $showSignOutConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("home.action.sign_out", comment: ""), role: .destructive) {
                dismiss()
                Task { await controller.signOut() }
            }
        } message: {
            Text(NSLocalizedString("settings.sign_out.confirm_message", comment: ""))
        }
        .alert(
            NSLocalizedString("settings.change_server.confirm_title", comment: ""),
            isPresented: $showChangeServerConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("home.action.change_server", comment: ""), role: .destructive) {
                dismiss()
                Task { await controller.changeServer() }
            }
        } message: {
            Text(NSLocalizedString("settings.change_server.confirm_message", comment: ""))
        }
        .task {
            await refreshServerMetadata()
        }
    }

    // MARK: - Server Card

    private var profileServerCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                Image(systemName: "person.fill")
                    .font(.title3)
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 48, height: 48)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(displayUsername)
                            .font(.headline)
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        statusPill
                    }

                    HStack(spacing: 6) {
                        if let serverName = currentSession.serverName, !serverName.isEmpty {
                            Text(serverName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(KorgiTheme.textSecondary)
                                .lineLimit(1)
                        }
                        if let version = currentSession.serverVersion, !version.isEmpty {
                            Text("v\(version)")
                                .font(.caption.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                        }
                    }

                    Text(currentSession.serverURL.absoluteString)
                        .font(.caption.monospaced())
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 4)

                Button {
                    Task { await refreshServerMetadata() }
                } label: {
                    Group {
                        if isRefreshingServer {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textSecondary)
                        }
                    }
                    .frame(width: 34, height: 34)
                    .background(KorgiTheme.surfaceSubtle, in: Circle())
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isRefreshingServer)
                .accessibilityLabel(NSLocalizedString("settings.server.refresh", comment: ""))
            }
        }
        .padding(16)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
    }

    private var statusPill: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(connectionStatus.color)
                .frame(width: 7, height: 7)
            Text(connectionStatus.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(connectionStatus.color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(connectionStatus.color.opacity(0.14), in: Capsule())
    }

    // MARK: - Models, Goal Caps & MCP

    @ViewBuilder
    private var workspaceSection: some View {
        let showModels = matchesSearch(
            NSLocalizedString("settings.row.models", comment: ""),
            activeModelDisplayName ?? "",
            "openrouter"
        )
        let showRetrievalModel = matchesSearch(
            NSLocalizedString("settings.row.retrieval_model", comment: ""),
            activeRetrievalModelDisplayName ?? "",
            "attachment",
            "retrieval",
            "multimodal",
            "pdf",
            "vision",
            "audio",
            "video"
        )
        let showGoalLimits = matchesSearch(
            NSLocalizedString("settings.row.goal_limits", comment: ""),
            "goal",
            "caps",
            "limits"
        )
        let showMCP = isMcpEnabled && matchesSearch(
            NSLocalizedString("settings.row.mcp", comment: ""),
            "mcp",
            "tools",
            "web search",
            "parallel",
            "tavily",
            "exa",
            "oauth"
        )

        if showModels || showRetrievalModel || showGoalLimits || showMCP {
            SettingsSectionCard(title: NSLocalizedString("app.name", comment: "")) {
                if showModels {
                    NavigationLink(value: Destination.models) {
                        HStack(spacing: 14) {
                            if let activeModelId = controller.effectiveDefaultModelId {
                                ModelProviderGlyphView(modelId: activeModelId, isHighlighted: true, size: 24)
                            } else {
                                rowIcon("cpu")
                            }
                            Text(NSLocalizedString("settings.row.models", comment: ""))
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                            Spacer()
                            if let name = activeModelDisplayName {
                                Text(name)
                                    .font(.subheadline)
                                    .foregroundStyle(KorgiTheme.textMuted)
                                    .lineLimit(1)
                            }
                            chevron
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showRetrievalModel || showGoalLimits || showMCP { cardDivider }
                }

                if showRetrievalModel {
                    NavigationLink(value: Destination.retrievalModel) {
                        HStack(spacing: 14) {
                            if let activeRetrievalId = controller.effectiveRetrievalModelId {
                                ModelProviderGlyphView(modelId: activeRetrievalId, isHighlighted: true, size: 24)
                            } else {
                                rowIcon("doc.text.magnifyingglass")
                            }
                            Text(NSLocalizedString("settings.row.retrieval_model", comment: ""))
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                            Spacer()
                            if let name = activeRetrievalModelDisplayName {
                                Text(name)
                                    .font(.subheadline)
                                    .foregroundStyle(KorgiTheme.textMuted)
                                    .lineLimit(1)
                            }
                            chevron
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showGoalLimits || showMCP { cardDivider }
                }

                if showGoalLimits {
                    navLinkRow(
                        destination: .goalLimits,
                        icon: "slider.horizontal.3",
                        title: NSLocalizedString("settings.row.goal_limits", comment: "")
                    )
                    if showMCP { cardDivider }
                }

                if showMCP {
                    navLinkRow(
                        destination: .mcpServers,
                        icon: "puzzlepiece.extension",
                        title: NSLocalizedString("settings.row.mcp", comment: "")
                    )
                }
            }
        }
    }

    // MARK: - Bots & Memory

    @ViewBuilder
    private var botsAndMemorySection: some View {
        let showBots = matchesSearch(NSLocalizedString("settings.row.bots", comment: ""), "bots")
        let showPersona = matchesSearch(NSLocalizedString("settings.row.persona", comment: ""), "persona")
        let showMemories = matchesSearch(NSLocalizedString("settings.row.memories", comment: ""), "memory")

        if showBots || showPersona || showMemories {
            SettingsSectionCard(title: NSLocalizedString("settings.section.bots_memory", comment: "")) {
                if showBots {
                    navLinkRow(
                        destination: .bots,
                        icon: "sparkles",
                        title: NSLocalizedString("settings.row.bots", comment: ""),
                        trailingText: controller.cachedBots.isEmpty ? nil : "\(controller.cachedBots.count)"
                    )
                    if showPersona || showMemories { cardDivider }
                }

                if showPersona {
                    navLinkRow(
                        destination: .persona,
                        icon: "person.text.rectangle",
                        title: NSLocalizedString("settings.row.persona", comment: "")
                    )
                    if showMemories { cardDivider }
                }

                if showMemories {
                    navLinkRow(
                        destination: .memories,
                        icon: "brain.head.profile",
                        title: NSLocalizedString("settings.row.memories", comment: "")
                    )
                }
            }
        }
    }

    // MARK: - Usage

    @ViewBuilder
    private var usageSection: some View {
        let showUsage = matchesSearch(
            NSLocalizedString("settings.row.usage", comment: ""),
            "cost",
            "tokens",
            "usd",
            "openrouter",
            "byok"
        )

        if showUsage {
            SettingsSectionCard(title: NSLocalizedString("settings.section.usage", comment: "")) {
                navLinkRow(
                    destination: .usage,
                    icon: "chart.bar",
                    title: NSLocalizedString("settings.row.usage", comment: ""),
                    trailingText: NSLocalizedString("settings.usage.badge_byok", comment: "")
                )
            }
        }
    }

    // MARK: - General

    @ViewBuilder
    private var generalSection: some View {
        let showAppearance = matchesSearch(NSLocalizedString("settings.row.appearance", comment: ""), "theme", "dark", "light")
        let showLanguage = matchesSearch(NSLocalizedString("settings.row.language", comment: ""), "english", "русский")
        let showHaptics = matchesSearch(NSLocalizedString("settings.row.haptics", comment: ""))
        let showNotifications = matchesSearch(NSLocalizedString("settings.row.notifications", comment: ""), "push")

        if showAppearance || showLanguage || showHaptics || showNotifications {
            SettingsSectionCard(title: NSLocalizedString("settings.section.general", comment: "")) {
                if showAppearance {
                    HStack(spacing: 14) {
                        rowIcon("circle.lefthalf.filled")
                        Text(NSLocalizedString("settings.row.appearance", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Spacer()
                        Picker("", selection: appearanceBinding) {
                            ForEach(AppAppearance.allCases) { mode in
                                Text(mode.localizedTitle).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(KorgiTheme.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    if showLanguage || showHaptics || showNotifications { cardDivider }
                }

                if showLanguage {
                    HStack(spacing: 14) {
                        rowIcon("globe")
                        Text(NSLocalizedString("settings.row.language", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Spacer()
                        Picker("", selection: languageBinding) {
                            ForEach(AppLanguage.allCases) { lang in
                                Text(lang.nativeDisplayName).tag(lang)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(KorgiTheme.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    if showHaptics || showNotifications { cardDivider }
                }

                if showHaptics {
                    HStack(spacing: 14) {
                        rowIcon("iphone.radiowaves.left.and.right")
                        Toggle(isOn: $hapticsEnabled) {
                            Text(NSLocalizedString("settings.row.haptics", comment: ""))
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                        }
                        .tint(KorgiTheme.primary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    if showNotifications { cardDivider }
                }

                if showNotifications {
                    buttonRow(
                        icon: "bell",
                        title: NSLocalizedString("settings.row.notifications", comment: ""),
                        trailingText: controller.unreadNotificationCount > 0 ? "\(controller.unreadNotificationCount)" : nil
                    ) {
                        isNotificationSettingsPresented = true
                    }
                }
            }
        }
    }

    // MARK: - Server & Account

    @ViewBuilder
    private var serverAccountSection: some View {
        let showChangePassword = matchesSearch(NSLocalizedString("settings.row.change_password", comment: ""), "password")
        let showSignOut = matchesSearch(NSLocalizedString("home.action.sign_out", comment: ""))
        let showChangeServer = matchesSearch(NSLocalizedString("home.action.change_server", comment: ""))

        if showChangePassword || showSignOut || showChangeServer {
            SettingsSectionCard(title: NSLocalizedString("settings.section.server", comment: "")) {
                if showChangePassword {
                    navLinkRow(
                        destination: .changePassword,
                        icon: "key",
                        title: NSLocalizedString("settings.row.change_password", comment: "")
                    )
                    if showSignOut || showChangeServer { cardDivider }
                }

                if showSignOut {
                    Button {
                        showSignOutConfirm = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.red)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(NSLocalizedString("home.action.sign_out", comment: ""))
                                .font(.body)
                                .foregroundStyle(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if showChangeServer { cardDivider }
                }

                if showChangeServer {
                    Button {
                        showChangeServerConfirm = true
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: "server.rack")
                                .font(.body.weight(.medium))
                                .foregroundStyle(.red)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            Text(NSLocalizedString("home.action.change_server", comment: ""))
                                .font(.body)
                                .foregroundStyle(.red)
                            Spacer()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - About

    @ViewBuilder
    private var aboutSection: some View {
        let showVersion = matchesSearch(NSLocalizedString("settings.about.version", comment: ""), appVersionDisplay)
        let showGitHub = matchesSearch(NSLocalizedString("settings.about.github", comment: ""), "github")
        let showDocs = matchesSearch(NSLocalizedString("settings.about.docs", comment: ""), "docs")
        let showPrivacy = matchesSearch(NSLocalizedString("settings.about.privacy", comment: ""), "privacy")
        let showTerms = matchesSearch(NSLocalizedString("settings.about.terms", comment: ""), "terms")
        let showSupport = matchesSearch(NSLocalizedString("settings.about.support", comment: ""), "support")
        let showEmail = matchesSearch(NSLocalizedString("settings.about.email", comment: ""), AppConstants.supportEmail)

        let anyShown = showVersion || showGitHub || showDocs || showPrivacy || showTerms || showSupport || showEmail
        if anyShown {
            SettingsSectionCard(title: NSLocalizedString("settings.section.about", comment: "")) {
                if showVersion {
                    HStack(spacing: 14) {
                        rowIcon("info.circle")
                        Text(NSLocalizedString("settings.about.version", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Spacer()
                        Text(appVersionDisplay)
                            .font(.subheadline.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    if showGitHub || showDocs || showPrivacy || showTerms || showSupport || showEmail { cardDivider }
                }

                if showGitHub {
                    externalLinkRow(
                        icon: "chevron.left.forwardslash.chevron.right",
                        title: NSLocalizedString("settings.about.github", comment: ""),
                        url: AppConstants.githubURL
                    )
                    if showDocs || showPrivacy || showTerms || showSupport || showEmail { cardDivider }
                }

                if showDocs {
                    externalLinkRow(
                        icon: "book",
                        title: NSLocalizedString("settings.about.docs", comment: ""),
                        url: AppConstants.selfHostingDocsURL
                    )
                    if showPrivacy || showTerms || showSupport || showEmail { cardDivider }
                }

                if showPrivacy {
                    externalLinkRow(
                        icon: "hand.raised",
                        title: NSLocalizedString("settings.about.privacy", comment: ""),
                        url: AppConstants.privacyPolicyURL
                    )
                    if showTerms || showSupport || showEmail { cardDivider }
                }

                if showTerms {
                    externalLinkRow(
                        icon: "doc.text",
                        title: NSLocalizedString("settings.about.terms", comment: ""),
                        url: AppConstants.termsURL
                    )
                    if showSupport || showEmail { cardDivider }
                }

                if showSupport {
                    externalLinkRow(
                        icon: "lifepreserver",
                        title: NSLocalizedString("settings.about.support", comment: ""),
                        url: AppConstants.supportURL
                    )
                    if showEmail { cardDivider }
                }

                if showEmail {
                    externalLinkRow(
                        icon: "envelope",
                        title: NSLocalizedString("settings.about.email", comment: ""),
                        trailingText: AppConstants.supportEmail,
                        url: AppConstants.supportMailtoURL
                    )
                }
            }
        }
    }

    // MARK: - Row Builders

    private func navLinkRow(
        destination: Destination,
        icon: String,
        title: String,
        trailingText: String? = nil
    ) -> some View {
        NavigationLink(value: destination) {
            HStack(spacing: 14) {
                rowIcon(icon)
                Text(title)
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                }
                chevron
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func buttonRow(
        icon: String,
        title: String,
        trailingText: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                rowIcon(icon)
                Text(title)
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                }
                chevron
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func externalLinkRow(
        icon: String,
        title: String,
        trailingText: String? = nil,
        url: URL
    ) -> some View {
        Button {
            openURL(url)
        } label: {
            HStack(spacing: 14) {
                rowIcon(icon)
                Text(title)
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Spacer()
                if let trailingText {
                    Text(trailingText)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var chevron: some View {
        Image(systemName: "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(KorgiTheme.textMuted)
            .accessibilityHidden(true)
    }

    private func rowIcon(_ systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.body.weight(.medium))
            .foregroundStyle(KorgiTheme.textSecondary)
            .frame(width: 24)
            .accessibilityHidden(true)
    }

    private var cardDivider: some View {
        Divider()
            .padding(.leading, 54)
    }

    private var searchSettingsBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
            TextField(
                "",
                text: $searchQuery,
                prompt: Text(NSLocalizedString("settings.search.placeholder", comment: ""))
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
        .padding(.horizontal, 16)
        .frame(height: 46)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
        .keepKeyboardOpenOnTap()
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private func refreshServerMetadata() async {
        guard !isRefreshingServer else { return }
        isRefreshingServer = true
        defer { isRefreshingServer = false }
        let sessionGeneration = controller.currentAuthSessionGeneration
        _ = await controller.refreshServerInfo()
        guard controller.currentAuthSessionGeneration == sessionGeneration else { return }
        let startRetrievalVersion = controller.retrievalModelMutationVersion
        if let settings = try? await controller.apiClient.getSettings(),
           controller.currentAuthSessionGeneration == sessionGeneration,
           controller.retrievalModelMutationVersion == startRetrievalVersion,
           controller.inFlightRetrievalModelMutations == 0
        {
            controller.effectiveRetrievalModelId = settings.retrievalModel
        }
    }
}
