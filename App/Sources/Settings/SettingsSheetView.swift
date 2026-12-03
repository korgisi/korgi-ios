import KorgiCore
import SwiftUI
import UIKit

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
        case .system: NSLocalizedString("settings.appearance.system", comment: "")
        case .light: NSLocalizedString("settings.appearance.light", comment: "")
        case .dark: NSLocalizedString("settings.appearance.dark", comment: "")
        }
    }
}

/// Grok-inspired Settings bottom sheet drawer in Korgi colors.
struct SettingsSheetView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession
    let onOpenNotifications: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("korgi.appearance") private var appearanceRaw: String = KorgiAppearanceMode.system.rawValue
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var searchQuery: String = ""
    @State private var isNotificationSettingsPresented: Bool = false
    @State private var showComingSoonTitle: String?

    private var appearance: KorgiAppearanceMode {
        KorgiAppearanceMode(rawValue: appearanceRaw) ?? .system
    }

    private var displayUsername: String {
        controller.me?.username ?? session.username ?? "admin"
    }

    private var currentLanguageLabel: String {
        let code = Locale.current.language.languageCode?.identifier.lowercased() ?? "en"
        return code == "ru" ? "Русский" : "English"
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
                Text(NSLocalizedString("settings.title", comment: ""))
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
                    .accessibilityLabel(NSLocalizedString("common.close", comment: ""))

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
                    let showAppearance = matchesSearch(NSLocalizedString("settings.row.appearance", comment: ""))
                    let showHaptics = matchesSearch(NSLocalizedString("settings.row.haptics", comment: ""))
                    let showNotifications = matchesSearch(NSLocalizedString("settings.row.notifications", comment: ""))
                    let showLanguage = matchesSearch(NSLocalizedString("settings.row.language", comment: ""))

                    if showAppearance || showHaptics || showNotifications || showLanguage {
                        sectionBlock(title: NSLocalizedString("settings.section.app", comment: "")) {
                            if showAppearance {
                                HStack(spacing: 14) {
                                    rowIcon("circle.lefthalf.filled")
                                    Text(NSLocalizedString("settings.row.appearance", comment: ""))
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
                                        Text(NSLocalizedString("settings.row.haptics", comment: ""))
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
                                    title: NSLocalizedString("settings.row.notifications", comment: ""),
                                    trailingText: controller.unreadNotificationCount > 0 ? "\(controller.unreadNotificationCount)" : nil
                                ) {
                                    isNotificationSettingsPresented = true
                                }
                                if showLanguage { cardDivider }
                            }

                            if showLanguage {
                                settingsNavRow(
                                    icon: "globe",
                                    title: NSLocalizedString("settings.row.language", comment: ""),
                                    trailingText: currentLanguageLabel
                                ) {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        openURL(url)
                                    }
                                }
                            }
                        }
                    }

                    // Korgi Workspace section
                    let showModels = matchesSearch(NSLocalizedString("settings.row.models", comment: ""))
                    let showMCP = matchesSearch(NSLocalizedString("settings.row.mcp", comment: ""))
                    let showUsage = matchesSearch(NSLocalizedString("settings.row.usage", comment: ""))

                    if showModels || showMCP || showUsage {
                        sectionBlock(title: NSLocalizedString("app.name", comment: "")) {
                            if showModels {
                                settingsNavRow(
                                    icon: "cpu",
                                    title: NSLocalizedString("settings.row.models", comment: ""),
                                    trailingText: controller.models?.defaultModel.split(separator: "/").last.map(String.init)
                                ) {
                                    showComingSoonTitle = NSLocalizedString("settings.row.models", comment: "")
                                }
                                if showMCP || showUsage { cardDivider }
                            }

                            if showMCP {
                                settingsNavRow(
                                    icon: "puzzlepiece.extension",
                                    title: NSLocalizedString("settings.row.mcp", comment: "")
                                ) {
                                    showComingSoonTitle = NSLocalizedString("settings.row.mcp", comment: "")
                                }
                                if showUsage { cardDivider }
                            }

                            if showUsage {
                                settingsNavRow(
                                    icon: "chart.bar",
                                    title: NSLocalizedString("settings.row.usage", comment: "")
                                ) {
                                    showComingSoonTitle = NSLocalizedString("settings.row.usage", comment: "")
                                }
                            }
                        }
                    }

                    // Account & Server section
                    let showSignOut = matchesSearch(NSLocalizedString("home.action.sign_out", comment: ""))
                    let showChangeServer = matchesSearch(NSLocalizedString("home.action.change_server", comment: ""))

                    if showSignOut || showChangeServer {
                        sectionBlock(title: NSLocalizedString("settings.section.server", comment: "")) {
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
                                    dismiss()
                                    Task { await controller.changeServer() }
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
        .sheet(isPresented: $isNotificationSettingsPresented) {
            NotificationSettingsSheetView(controller: controller) {
                dismiss()
                onOpenNotifications()
            }
        }
        .alert(
            showComingSoonTitle ?? "",
            isPresented: Binding(
                get: { showComingSoonTitle != nil },
                set: { if !$0 { showComingSoonTitle = nil } }
            )
        ) {
            Button(NSLocalizedString("common.ok", comment: ""), role: .cancel) {
                showComingSoonTitle = nil
            }
        } message: {
            Text(NSLocalizedString("settings.coming_soon", comment: ""))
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
        .padding(.horizontal, 18)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }
}
