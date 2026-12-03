import KorgiCore
import SwiftUI

enum KorgiAppearanceMode: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var localizedTitle: String {
        switch self {
        case .system: AppLocalization.string("settings.appearance.system")
        case .light: AppLocalization.string("settings.appearance.light")
        case .dark: AppLocalization.string("settings.appearance.dark")
        }
    }
}

/// Grok-inspired Settings bottom sheet drawer in Korgi colors.
struct SettingsSheetView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.appearance") private var appearanceRaw: String = KorgiAppearanceMode.system.rawValue
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @AppStorage(AppLocalization.storageKey) private var languageRaw: String = KorgiLanguageOverride.system.rawValue
    @State private var searchQuery: String = ""
    @State private var showComingSoonTitle: String?

    private var appearance: KorgiAppearanceMode {
        KorgiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var displayUsername: String {
        controller.me?.username ?? session.username ?? "admin"
    }

    private func matchesSearch(_ text: String) -> Bool {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return true }
        return text.lowercased().contains(trimmed)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar: floating circular X on left, centered "Settings" title
            ZStack {
                Text(AppLocalization.string("settings.title"))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                HStack {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(.ultraThinMaterial, in: Circle())
                            .overlay(Circle().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(AppLocalization.string("common.close"))

                    Spacer()
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if matchesSearch("\(displayUsername) \(session.serverURL.absoluteString) \(session.serverName ?? "")") {
                        profileServerCard
                    }

                    // App section
                    let showAppearance = matchesSearch(AppLocalization.string("settings.row.appearance"))
                    let showHaptics = matchesSearch(AppLocalization.string("settings.row.haptics"))
                    let showNotifications = matchesSearch(AppLocalization.string("settings.row.notifications"))
                    let showLanguage = matchesSearch(AppLocalization.string("settings.row.language"))

                    if showAppearance || showHaptics || showNotifications || showLanguage {
                        sectionBlock(title: AppLocalization.string("settings.section.app")) {
                            if showAppearance {
                                HStack(spacing: 14) {
                                    rowIcon("circle.lefthalf.filled")
                                    Text(AppLocalization.string("settings.row.appearance"))
                                        .font(.body)
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                    Spacer()
                                    Picker("", selection: $appearanceRaw) {
                                        ForEach(KorgiAppearanceMode.allCases) { mode in
                                            Text(mode.localizedTitle).tag(mode.rawValue)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(KorgiTheme.textSecondary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                if showHaptics || showNotifications || showLanguage { cardDivider }
                            }

                            if showHaptics {
                                HStack(spacing: 14) {
                                    rowIcon("iphone.radiowaves.left.and.right")
                                    Toggle(isOn: $hapticsEnabled) {
                                        Text(AppLocalization.string("settings.row.haptics"))
                                            .font(.body)
                                            .foregroundStyle(KorgiTheme.textPrimary)
                                    }
                                    .tint(KorgiTheme.primary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                if showNotifications || showLanguage { cardDivider }
                            }

                            if showNotifications {
                                settingsNavRow(
                                    icon: "bell",
                                    title: AppLocalization.string("settings.row.notifications")
                                ) {
                                    showComingSoonTitle = AppLocalization.string("settings.row.notifications")
                                }
                                if showLanguage { cardDivider }
                            }

                            if showLanguage {
                                HStack(spacing: 14) {
                                    rowIcon("globe")
                                    Text(AppLocalization.string("settings.row.language"))
                                        .font(.body)
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                    Spacer()
                                    Picker("", selection: $languageRaw) {
                                        ForEach(KorgiLanguageOverride.allCases) { option in
                                            Text(option.localizedTitle).tag(option.rawValue)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(KorgiTheme.textSecondary)
                                    .accessibilityLabel(AppLocalization.string("settings.row.language"))
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                            }
                        }
                    }

                    // Korgi Workspace section
                    let showModels = matchesSearch(AppLocalization.string("settings.row.models"))
                    let showMCP = matchesSearch(AppLocalization.string("settings.row.mcp"))
                    let showUsage = matchesSearch(AppLocalization.string("settings.row.usage"))

                    if showModels || showMCP || showUsage {
                        sectionBlock(title: AppLocalization.string("app.name")) {
                            if showModels {
                                settingsNavRow(
                                    icon: "cpu",
                                    title: AppLocalization.string("settings.row.models"),
                                    trailingText: controller.models?.defaultModel.split(separator: "/").last.map(String.init)
                                ) {
                                    showComingSoonTitle = AppLocalization.string("settings.row.models")
                                }
                                if showMCP || showUsage { cardDivider }
                            }

                            if showMCP {
                                settingsNavRow(
                                    icon: "puzzlepiece.extension",
                                    title: AppLocalization.string("settings.row.mcp")
                                ) {
                                    showComingSoonTitle = AppLocalization.string("settings.row.mcp")
                                }
                                if showUsage { cardDivider }
                            }

                            if showUsage {
                                settingsNavRow(
                                    icon: "chart.bar",
                                    title: AppLocalization.string("settings.row.usage")
                                ) {
                                    showComingSoonTitle = AppLocalization.string("settings.row.usage")
                                }
                            }
                        }
                    }

                    // Account & Server section
                    let showSignOut = matchesSearch(AppLocalization.string("home.action.sign_out"))
                    let showChangeServer = matchesSearch(AppLocalization.string("home.action.change_server"))

                    if showSignOut || showChangeServer {
                        sectionBlock(title: AppLocalization.string("settings.section.server")) {
                            if showSignOut {
                                Button {
                                    dismiss()
                                    Task { await controller.signOut() }
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "rectangle.portrait.and.arrow.right")
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.red)
                                            .frame(width: 24)
                                            .accessibilityHidden(true)
                                        Text(AppLocalization.string("home.action.sign_out"))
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
                                    dismiss()
                                    Task { await controller.changeServer() }
                                } label: {
                                    HStack(spacing: 14) {
                                        Image(systemName: "server.rack")
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.red)
                                            .frame(width: 24)
                                            .accessibilityHidden(true)
                                        Text(AppLocalization.string("home.action.change_server"))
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
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 20)
            }
        }
        .background(KorgiSunbeamBackground())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            searchSettingsBar
        }
        .presentationCornerRadius(32)
        .presentationDragIndicator(.hidden)
        .alert(
            showComingSoonTitle ?? "",
            isPresented: Binding(
                get: { showComingSoonTitle != nil },
                set: { if !$0 { showComingSoonTitle = nil } }
            )
        ) {
            Button(AppLocalization.string("common.ok"), role: .cancel) {
                showComingSoonTitle = nil
            }
        } message: {
            Text(AppLocalization.string("settings.coming_soon"))
        }
    }

    private var profileServerCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.fill")
                .font(.title3)
                .foregroundStyle(KorgiTheme.primary)
                .frame(width: 48, height: 48)
                .background(KorgiTheme.primarySoft, in: Circle())

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(displayUsername)
                        .font(.headline)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    if let version = session.serverVersion {
                        Text("v\(version)")
                            .font(.caption.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                }
                Text(session.serverURL.absoluteString)
                    .font(.caption.monospaced())
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()
        }
        .padding(16)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
        .accessibilityElement(children: .combine)
    }

    private func sectionBlock<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textMuted)
                .padding(.leading, 8)

            VStack(spacing: 0) {
                content()
            }
            .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
            )
        }
    }

    private func settingsNavRow(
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
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                prompt: Text(AppLocalization.string("settings.search.placeholder"))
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
                .accessibilityLabel(AppLocalization.string("a11y.clear_search"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 46)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.08), radius: 12, y: 3)
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }
}
