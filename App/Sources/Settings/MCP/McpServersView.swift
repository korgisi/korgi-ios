import KorgiCore
import SwiftUI

/// Full MCP Servers management screen (`GET / POST / PATCH / DELETE /api/v1/mcp-servers`),
/// hidden in Settings when `server.features.mcp == false`.
struct McpServersView: View {
    @Bindable var controller: AppSessionController
    @State private var viewModel: McpServersViewModel
    @State private var isShowingDiscover: Bool = false
    @State private var isShowingCustomAddSheet: Bool = false
    @State private var editingServer: McpServerResponse?
    @State private var serverToDelete: McpServerResponse?
    @State private var pendingNavigationServerId: String?
    @State private var pendingNavigationTask: Task<Void, Never>?
    @State private var selectedServerIdForNavigation: String?

    init(controller: AppSessionController) {
        self.controller = controller
        self._viewModel = State(
            initialValue: McpServersViewModel(
                apiClient: controller.apiClient,
                initialSupportsApprovalPolicy: controller.activeSession?.mcpApprovalFeatureEnabled ?? false
            )
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SettingsStatusBanner(
                    message: NSLocalizedString("settings.mcp.entry_info", comment: ""),
                    tone: .info
                )

                if let errorMessage = viewModel.listErrorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if viewModel.isLoading && !viewModel.hasLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else if viewModel.servers.isEmpty {
                    emptyStateCard
                } else {
                    SettingsSectionCard(
                        title: NSLocalizedString("settings.mcp.section.configured", comment: ""),
                        footer: NSLocalizedString("settings.mcp.list.footer", comment: "")
                    ) {
                        ForEach(Array(viewModel.servers.enumerated()), id: \.element.id) { index, server in
                            NavigationLink {
                                McpServerDetailView(viewModel: viewModel, serverId: server.id)
                            } label: {
                                mcpServerRow(server)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button {
                                    Task { await viewModel.testConnection(for: server.id) }
                                } label: {
                                    Label(
                                        NSLocalizedString("settings.mcp.action.test", comment: ""),
                                        systemImage: "bolt.horizontal.circle"
                                    )
                                }

                                Button {
                                    Task {
                                        await viewModel.toggleServerEnabled(server, enabled: !server.enabled)
                                    }
                                } label: {
                                    Label(
                                        server.enabled
                                            ? NSLocalizedString("settings.mcp.action.disable", comment: "")
                                            : NSLocalizedString("settings.mcp.action.enable", comment: ""),
                                        systemImage: server.enabled ? "pause.circle" : "play.circle"
                                    )
                                }

                                Button {
                                    editingServer = server
                                } label: {
                                    Label(
                                        NSLocalizedString("settings.memories.edit", comment: ""),
                                        systemImage: "pencil"
                                    )
                                }

                                Button(role: .destructive) {
                                    serverToDelete = server
                                } label: {
                                    Label(
                                        NSLocalizedString("sidebar.action.delete", comment: ""),
                                        systemImage: "trash"
                                    )
                                }
                            }

                            if index < viewModel.servers.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }

                    discoverMarketplaceCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.mcp", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isShowingDiscover) {
            McpDiscoverView(viewModel: viewModel) { createdId in
                pendingNavigationServerId = createdId
                isShowingDiscover = false
            }
        }
        .navigationDestination(item: $selectedServerIdForNavigation) { serverId in
            McpServerDetailView(viewModel: viewModel, serverId: serverId)
        }
        .onChange(of: isShowingDiscover) { _, isShowing in
            if isShowing {
                pendingNavigationTask?.cancel()
                pendingNavigationTask = nil
                return
            }
            guard let createdId = pendingNavigationServerId else { return }
            pendingNavigationTask?.cancel()
            pendingNavigationTask = Task { @MainActor in
                // Wait for the NavigationStack pop animation to settle before pushing
                // the sibling detail destination so UIKit does not corrupt the stack.
                try? await Task.sleep(for: .milliseconds(400))
                guard !Task.isCancelled,
                      !isShowingDiscover,
                      selectedServerIdForNavigation == nil,
                      pendingNavigationServerId == createdId
                else { return }
                pendingNavigationServerId = nil
                pendingNavigationTask = nil
                selectedServerIdForNavigation = createdId
            }
        }
        .onChange(of: selectedServerIdForNavigation) { _, newValue in
            if newValue != nil {
                pendingNavigationTask?.cancel()
                pendingNavigationTask = nil
            }
        }
        .onDisappear {
            pendingNavigationTask?.cancel()
            pendingNavigationTask = nil
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        isShowingDiscover = true
                    } label: {
                        Label(
                            NSLocalizedString("settings.mcp.discover.title", comment: ""),
                            systemImage: "sparkles"
                        )
                    }

                    Button {
                        isShowingCustomAddSheet = true
                    } label: {
                        Label(
                            NSLocalizedString("settings.mcp.discover.add_custom", comment: ""),
                            systemImage: "server.rack"
                        )
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                }
                .accessibilityLabel(NSLocalizedString("settings.mcp.action.add", comment: ""))
            }
        }
        .refreshable {
            await viewModel.loadServers()
        }
        .task {
            if !viewModel.hasLoaded {
                await viewModel.loadServers()
            }
            if let deepLink = controller.pendingDeepLink,
               case .mcpOAuthCallback = deepLink
            {
                controller.pendingDeepLink = nil
                await viewModel.handleExternalDeepLink(deepLink)
            }
        }
        .onChange(of: controller.pendingDeepLink) { _, newValue in
            guard let deepLink = newValue, case .mcpOAuthCallback = deepLink else { return }
            controller.pendingDeepLink = nil
            Task {
                await viewModel.handleExternalDeepLink(deepLink)
            }
        }
        .sheet(
            isPresented: $isShowingCustomAddSheet,
            onDismiss: {
                if let createdId = pendingNavigationServerId {
                    pendingNavigationServerId = nil
                    selectedServerIdForNavigation = createdId
                }
            }
        ) {
            McpServerEditorSheet(
                mode: .create(initialPreset: nil),
                supportsApprovalPolicy: viewModel.supportsApprovalPolicy,
                onCreate: { request in
                    let created = try await viewModel.createServer(request)
                    pendingNavigationServerId = created.id
                },
                onUpdate: { _, _ in },
                onProbe: { url in
                    try await viewModel.probeServer(url: url)
                }
            )
        }
        .sheet(item: $editingServer) { server in
            McpServerEditorSheet(
                mode: .edit(server),
                supportsApprovalPolicy: server.hasApprovalPolicy,
                onCreate: { _ in },
                onUpdate: { id, request in
                    _ = try await viewModel.updateServer(id: id, request)
                },
                onProbe: { url in
                    try await viewModel.probeServer(url: url)
                }
            )
        }
        .alert(
            NSLocalizedString("settings.mcp.delete.title", comment: ""),
            isPresented: Binding(
                get: { serverToDelete != nil },
                set: { if !$0 { serverToDelete = nil } }
            )
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                serverToDelete = nil
            }
            Button(NSLocalizedString("sidebar.action.delete", comment: ""), role: .destructive) {
                if let server = serverToDelete {
                    serverToDelete = nil
                    Task { _ = await viewModel.deleteServer(id: server.id) }
                }
            }
        } message: {
            if let server = serverToDelete {
                Text(
                    String(
                        format: NSLocalizedString("settings.mcp.delete.message", comment: ""),
                        server.name
                    )
                )
            }
        }
    }

    // MARK: - Empty State

    private var emptyStateCard: some View {
        SettingsSectionCard {
            VStack(spacing: 14) {
                Image(systemName: "puzzlepiece.extension")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 48, height: 48)
                    .background(KorgiTheme.primarySoft, in: Circle())
                    .accessibilityHidden(true)

                Text(NSLocalizedString("settings.mcp.empty.title", comment: ""))
                    .font(.headline)
                    .foregroundStyle(KorgiTheme.textPrimary)

                Text(NSLocalizedString("settings.mcp.empty.subtitle", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .multilineTextAlignment(.center)

                Button {
                    isShowingDiscover = true
                } label: {
                    Label(
                        NSLocalizedString("settings.mcp.discover.title", comment: ""),
                        systemImage: "sparkles"
                    )
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                .padding(.top, 2)

                Button {
                    isShowingCustomAddSheet = true
                } label: {
                    Text(NSLocalizedString("settings.mcp.discover.add_custom", comment: ""))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(KorgiTheme.primary)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
        }
    }

    private var discoverMarketplaceCard: some View {
        SettingsSectionCard {
            Button {
                isShowingDiscover = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .frame(width: 38, height: 38)
                        .background(KorgiTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(NSLocalizedString("settings.mcp.discover.title", comment: ""))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Text(NSLocalizedString("settings.mcp.discover.card_subtitle", comment: ""))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(2)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: - Server Row

    private func mcpServerRow(_ server: McpServerResponse) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(server.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    Text(server.slug)
                        .font(.caption2.monospaced())
                        .foregroundStyle(KorgiTheme.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(KorgiTheme.surfaceSubtle, in: Capsule())
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    McpStatusBadge(status: server.status)
                }

                Text(server.url)
                    .font(.caption.monospaced())
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    McpAuthStateBadge(authType: server.authType, authState: server.authState)

                    Text(
                        String(
                            format: NSLocalizedString("settings.mcp.tools_count", comment: ""),
                            server.enabledToolCount,
                            server.toolCount
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .lineLimit(1)
                }

                if let error = server.error, !error.isEmpty {
                    HStack(alignment: .top, spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2)
                            .foregroundStyle(.red)
                            .padding(.top, 2)
                            .accessibilityHidden(true)
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(2)
                    }
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.textMuted)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

// MARK: - Shared MCP Badges

struct McpStatusBadge: View {
    let status: McpServerStatus

    private var presentation: (label: String, color: Color) {
        switch status {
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
    }

    var body: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(presentation.color)
                .frame(width: 6, height: 6)
            Text(presentation.label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(presentation.color)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(presentation.color.opacity(0.14), in: Capsule())
    }
}

struct McpAuthStateBadge: View {
    let authType: McpAuthType
    let authState: McpAuthState

    private var presentation: (label: String, icon: String, color: Color) {
        switch (authType, authState) {
        case (_, .authenticated):
            (
                NSLocalizedString("settings.mcp.auth_state.authenticated", comment: ""),
                "checkmark.shield.fill",
                .green
            )
        case (_, .needsAuth):
            (
                NSLocalizedString("settings.mcp.auth_state.needs_auth", comment: ""),
                "lock.badge.clock",
                .orange
            )
        case (.oauth, _):
            (
                NSLocalizedString("settings.mcp.auth_type.oauth", comment: ""),
                "person.badge.key",
                KorgiTheme.primary
            )
        case (.headers, _):
            (
                NSLocalizedString("settings.mcp.auth_type.headers", comment: ""),
                "key.fill",
                KorgiTheme.textSecondary
            )
        case (.none, _):
            (
                NSLocalizedString("settings.mcp.auth_type.none", comment: ""),
                "globe",
                KorgiTheme.textMuted
            )
        case (.unknown(let raw), _):
            (raw, "questionmark.circle", KorgiTheme.textMuted)
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: presentation.icon)
                .font(.caption2)
                .accessibilityHidden(true)
            Text(presentation.label)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(presentation.color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(presentation.color.opacity(0.12), in: Capsule())
    }
}
