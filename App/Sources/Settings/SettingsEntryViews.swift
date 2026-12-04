import KorgiCore
import SwiftUI

/// Entry screen for Korgi Bots from Settings.
/// Hosts the full Bots directory (create, edit, per-bot memory, delete, and start chat).
struct BotsSettingsEntryView: View {
    @Bindable var controller: AppSessionController
    let onStartNewChat: (BotSummary?) -> Void
    let onSelectChat: (ChatListItem) -> Void

    var body: some View {
        BotsDirectoryView(
            controller: controller,
            showDrawerButton: false,
            isEmbeddedInSettings: true,
            onStartNewChat: onStartNewChat,
            onSelectChat: onSelectChat
        )
    }
}

/// Entry screen for MCP Servers from Settings (hidden in Settings when `server.features.mcp == false`).
struct McpServersEntryView: View {
    @Bindable var controller: AppSessionController

    @State private var servers: [McpServerResponse] = []
    @State private var isLoading: Bool = false
    @State private var hasLoaded: Bool = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SettingsStatusBanner(
                    message: NSLocalizedString("settings.mcp.entry_info", comment: ""),
                    tone: .info
                )

                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if isLoading && !hasLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else if servers.isEmpty {
                    SettingsSectionCard {
                        VStack(spacing: 12) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.title2)
                                .foregroundStyle(KorgiTheme.primary)
                                .frame(width: 48, height: 48)
                                .background(KorgiTheme.primarySoft, in: Circle())

                            Text(NSLocalizedString("settings.mcp.empty.title", comment: ""))
                                .font(.headline)
                                .foregroundStyle(KorgiTheme.textPrimary)

                            Text(NSLocalizedString("settings.mcp.empty.subtitle", comment: ""))
                                .font(.subheadline)
                                .foregroundStyle(KorgiTheme.textMuted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                    }
                } else {
                    SettingsSectionCard(
                        title: NSLocalizedString("settings.mcp.section.configured", comment: "")
                    ) {
                        ForEach(Array(servers.enumerated()), id: \.element.id) { index, server in
                            mcpServerRow(server)
                            if index < servers.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.mcp", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadServers()
        }
        .task {
            if !hasLoaded {
                await loadServers()
            }
        }
    }

    private func mcpServerRow(_ server: McpServerResponse) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(server.name)
                    .font(.body.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                statusBadge(for: server.status)
            }

            Text(server.url)
                .font(.caption.monospaced())
                .foregroundStyle(KorgiTheme.textSecondary)
                .lineLimit(1)
                .truncationMode(.middle)

            Text(
                String(
                    format: NSLocalizedString("settings.mcp.tools_count", comment: ""),
                    server.enabledToolCount,
                    server.toolCount
                )
            )
            .font(.caption)
            .foregroundStyle(KorgiTheme.textMuted)

            if let error = server.error, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func statusBadge(for status: McpServerStatus) -> some View {
        let (label, color): (String, Color) = switch status {
        case .connected:
            (NSLocalizedString("settings.status.connected", comment: ""), .green)
        case .needsAuth:
            (NSLocalizedString("settings.mcp.status.needs_auth", comment: ""), .orange)
        case .failed:
            (NSLocalizedString("settings.mcp.status.failed", comment: ""), .red)
        case .disabled:
            (NSLocalizedString("settings.mcp.status.disabled", comment: ""), KorgiTheme.textMuted)
        case .unknown(let raw):
            (raw, KorgiTheme.textMuted)
        }

        return Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.14), in: Capsule())
    }

    private func loadServers() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            servers = try await controller.apiClient.listMcpServers()
            hasLoaded = true
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.mcp.error.load"
            )
        }
    }
}
