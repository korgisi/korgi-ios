import KorgiCore
import SwiftUI

/// Detailed management screen for a single remote MCP server:
/// connection status, `lastError`, enable/disable switch, remote OAuth 2.1 PKCE sign-in/sign-out,
/// masked header previews, connection testing, per-tool toggles, edit, and delete.
struct McpServerDetailView: View {
    @Bindable var viewModel: McpServersViewModel
    let serverId: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var isEditSheetPresented: Bool = false
    @State private var isDeleteConfirmPresented: Bool = false
    @State private var isSignOutConfirmPresented: Bool = false
    @State private var isOAuthCredentialsSheetPresented: Bool = false
    @State private var oauthCredentialsHint: String?
    @State private var isToolsExpanded: Bool = false

    private var server: McpServerResponse? {
        viewModel.server(id: serverId)
    }

    private var tools: [McpToolInfo] {
        guard let server, server.authState != .needsAuth, server.status != .needsAuth else {
            return []
        }
        return viewModel.tools(for: serverId)
    }

    private var isLoadingTools: Bool {
        viewModel.loadingToolsServerIds.contains(serverId)
    }

    private var isTesting: Bool {
        viewModel.testingServerIds.contains(serverId)
    }

    private var isTogglingServer: Bool {
        viewModel.togglingServerIds.contains(serverId)
    }

    private var isUpdatingPolicy: Bool {
        viewModel.updatingPolicyServerIds.contains(serverId)
    }

    private var isAuthenticating: Bool {
        viewModel.authenticatingServerIds.contains(serverId)
    }

    private var isDeleting: Bool {
        viewModel.deletingServerIds.contains(serverId)
    }

    private func showsOAuthSection(for server: McpServerResponse) -> Bool {
        server.authType == .oauth || server.authState == .needsAuth || server.status == .needsAuth
    }

    var body: some View {
        Group {
            if let server {
                detailContent(for: server)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(KorgiSunbeamBackground())
            }
        }
        .navigationTitle(server?.name ?? NSLocalizedString("settings.row.mcp", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if server != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("settings.memories.edit", comment: "")) {
                        isEditSheetPresented = true
                    }
                    .disabled(isDeleting)
                }
            }
        }
        .task(id: serverId) {
            if let current = viewModel.server(id: serverId),
               current.enabled,
               current.status != .needsAuth,
               !viewModel.loadedToolsServerIds.contains(serverId)
            {
                await viewModel.loadTools(for: serverId)
            }
        }
        .onChange(of: serverId) { _, _ in
            isToolsExpanded = false
        }
        .sheet(isPresented: $isEditSheetPresented) {
            if let server {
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
        }
        .sheet(isPresented: $isOAuthCredentialsSheetPresented) {
            McpOAuthCredentialsSheet(
                serverName: server?.name ?? "",
                hintMessage: oauthCredentialsHint
            ) { credentials in
                let outcome = await viewModel.startOAuthSignIn(for: serverId, credentials: credentials)
                switch outcome {
                case .authenticated, .cancelled:
                    return nil
                case .needsClientCredentials(let msg):
                    return msg ?? NSLocalizedString("settings.mcp.oauth.dcr_required", comment: "")
                case .failed(let msg):
                    return msg
                }
            }
        }
        .alert(
            NSLocalizedString("settings.mcp.delete.title", comment: ""),
            isPresented: $isDeleteConfirmPresented
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("sidebar.action.delete", comment: ""), role: .destructive) {
                Task {
                    let deleted = await viewModel.deleteServer(id: serverId)
                    if deleted {
                        dismiss()
                    }
                }
            }
        } message: {
            Text(
                String(
                    format: NSLocalizedString("settings.mcp.delete.message", comment: ""),
                    server?.name ?? ""
                )
            )
        }
        .alert(
            NSLocalizedString("settings.mcp.oauth.sign_out.confirm_title", comment: ""),
            isPresented: $isSignOutConfirmPresented
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("home.action.sign_out", comment: ""), role: .destructive) {
                Task { await viewModel.signOutOAuth(for: serverId) }
            }
        } message: {
            Text(
                String(
                    format: NSLocalizedString("settings.mcp.oauth.sign_out.confirm_message", comment: ""),
                    server?.name ?? ""
                )
            )
        }
    }

    // MARK: - Main Content

    private func detailContent(for server: McpServerResponse) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let banner = viewModel.statusBannerByServerId[serverId] {
                    SettingsStatusBanner(
                        message: banner.text,
                        tone: {
                            switch banner.tone {
                            case .success: .success
                            case .info: .info
                            case .error: .error
                            }
                        }()
                    )
                }

                overviewCard(for: server)

                if showsOAuthSection(for: server) {
                    oauthCard(for: server)
                }

                if server.authType == .headers || !server.headers.isEmpty {
                    headersPreviewCard(for: server)
                }

                actionsCard(for: server)

                toolsSection(for: server)

                dangerZoneCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(KorgiSunbeamBackground())
        .refreshable {
            await viewModel.loadServers()
            if let refreshed = viewModel.server(id: serverId),
               refreshed.enabled,
               refreshed.status != .needsAuth
            {
                await viewModel.loadTools(for: serverId)
            }
        }
    }

    // MARK: - Overview Card

    private func overviewCard(for server: McpServerResponse) -> some View {
        SettingsSectionCard(title: NSLocalizedString("settings.mcp.detail.section.connection", comment: "")) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(server.name)
                            .font(.headline)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        HStack(spacing: 6) {
                            Text(server.slug)
                                .font(.caption.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textMuted)
                            Text(NSLocalizedString("settings.mcp.transport.streamable_http", comment: ""))
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textMuted)
                        }
                    }
                    Spacer()
                    McpStatusBadge(status: server.status)
                }

                Text(server.url)
                    .font(.caption.monospaced())
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 8) {
                    McpAuthStateBadge(authType: server.authType, authState: server.authState)
                    Spacer()
                }

                if let error = server.error, !error.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.red)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(NSLocalizedString("settings.mcp.detail.last_error", comment: ""))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(Color.red.opacity(0.24), lineWidth: 0.7)
                    )
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            HStack(spacing: 12) {
                Toggle(
                    isOn: Binding(
                        get: { server.enabled },
                        set: { newValue in
                            Task { await viewModel.toggleServerEnabled(server, enabled: newValue) }
                        }
                    )
                ) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NSLocalizedString("settings.mcp.detail.enabled", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Text(NSLocalizedString("settings.mcp.detail.enabled_subtitle", comment: ""))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                }
                .tint(KorgiTheme.primary)
                .disabled(isTogglingServer || isUpdatingPolicy || isDeleting)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            if server.hasApprovalPolicy {
                Divider().padding(.leading, 16)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(NSLocalizedString("settings.mcp.approval_policy.title", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Text(Self.approvalPolicySubtitle(for: server.approvalPolicy))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                    }

                    Spacer(minLength: 8)

                    if isUpdatingPolicy {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        McpApprovalPolicyPicker(selection: server.approvalPolicy) { policy in
                            Task { await viewModel.updateServerApprovalPolicy(server, policy: policy) }
                        }
                        .disabled(isTogglingServer || isAuthenticating || isDeleting)
                        .accessibilityIdentifier("mcp.detail.approval_policy")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
        }
    }

    static func approvalPolicyLabel(for policy: McpApprovalPolicy) -> String {
        switch policy {
        case .auto: NSLocalizedString("settings.mcp.approval_policy.auto", comment: "")
        case .allow: NSLocalizedString("settings.mcp.approval_policy.allow", comment: "")
        case .ask: NSLocalizedString("settings.mcp.approval_policy.ask", comment: "")
        case .unknown(let raw): raw
        }
    }

    static func approvalPolicySubtitle(for policy: McpApprovalPolicy) -> String {
        switch policy {
        case .auto: NSLocalizedString("settings.mcp.approval_policy.auto_subtitle", comment: "")
        case .allow: NSLocalizedString("settings.mcp.approval_policy.allow_subtitle", comment: "")
        case .ask: NSLocalizedString("settings.mcp.approval_policy.ask_subtitle", comment: "")
        case .unknown: NSLocalizedString("settings.mcp.approval_policy.unknown_subtitle", comment: "")
        }
    }

    // MARK: - OAuth Card

    private func oauthCard(for server: McpServerResponse) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.detail.section.oauth", comment: ""),
            footer: NSLocalizedString("settings.mcp.oauth.footer", comment: "")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: server.authState == .authenticated ? "checkmark.shield.fill" : "person.badge.key.fill")
                        .font(.title3)
                        .foregroundStyle(server.authState == .authenticated ? .green : .orange)
                        .frame(width: 34, height: 34)
                        .background(
                            (server.authState == .authenticated ? Color.green : Color.orange).opacity(0.14),
                            in: Circle()
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            server.authState == .authenticated
                                ? NSLocalizedString("settings.mcp.oauth.status.signed_in", comment: "")
                                : NSLocalizedString("settings.mcp.oauth.status.sign_in_required", comment: "")
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)

                        Text(
                            server.authState == .authenticated
                                ? NSLocalizedString("settings.mcp.oauth.status.signed_in_subtitle", comment: "")
                                : NSLocalizedString("settings.mcp.oauth.status.sign_in_subtitle", comment: "")
                        )
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                    }

                    Spacer()
                }

                if server.authState == .authenticated {
                    HStack(spacing: 10) {
                        Button {
                            Task { await performOAuthSignIn() }
                        } label: {
                            HStack(spacing: 6) {
                                if isAuthenticating {
                                    ProgressView()
                                        .controlSize(.small)
                                        .frame(width: 18, height: 18)
                                } else {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .frame(width: 18, height: 18)
                                }
                                Text(NSLocalizedString("settings.mcp.oauth.action.reauthenticate", comment: ""))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 22)
                            .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(KorgiTheme.primary)
                        .disabled(isAuthenticating || isDeleting)

                        Button(role: .destructive) {
                            isSignOutConfirmPresented = true
                        } label: {
                            Text(NSLocalizedString("home.action.sign_out", comment: ""))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity, minHeight: 22)
                                .padding(.vertical, 8)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .disabled(isAuthenticating || isDeleting)
                    }
                } else {
                    Button {
                        Task { await performOAuthSignIn() }
                    } label: {
                        HStack(spacing: 8) {
                            if isAuthenticating {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                                    .frame(width: 18, height: 18)
                            } else {
                                Image(systemName: "person.badge.key")
                                    .frame(width: 18, height: 18)
                            }
                            Text(NSLocalizedString("settings.mcp.oauth.action.sign_in", comment: ""))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .padding(.vertical, 9)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KorgiTheme.primary)
                    .disabled(isAuthenticating || isDeleting)

                    Button {
                        oauthCredentialsHint = nil
                        isOAuthCredentialsSheetPresented = true
                    } label: {
                        Text(NSLocalizedString("settings.mcp.oauth.action.custom_client", comment: ""))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .disabled(isAuthenticating || isDeleting)
                }
            }
            .padding(16)
        }
    }

    // MARK: - Masked Headers Card

    private func headersPreviewCard(for server: McpServerResponse) -> some View {
        let sortedHeaders = server.headers.keys.sorted().map { ($0, server.headers[$0] ?? "") }

        return SettingsSectionCard(
            title: NSLocalizedString("settings.mcp.detail.section.headers", comment: ""),
            footer: NSLocalizedString("settings.mcp.headers.masked_footer", comment: "")
        ) {
            if sortedHeaders.isEmpty {
                HStack {
                    Text(NSLocalizedString("settings.mcp.headers.empty", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                    Spacer()
                    Button(NSLocalizedString("settings.mcp.headers.configure", comment: "")) {
                        isEditSheetPresented = true
                    }
                    .font(.subheadline.weight(.medium))
                    .tint(KorgiTheme.primary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            } else {
                ForEach(Array(sortedHeaders.enumerated()), id: \.element.0) { index, pair in
                    HStack(spacing: 10) {
                        Text(pair.0)
                            .font(.subheadline.monospaced().weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(pair.1)
                            .font(.caption.monospaced())
                            .foregroundStyle(KorgiTheme.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)

                    if index < sortedHeaders.count - 1 {
                        Divider().padding(.leading, 16)
                    }
                }

                Divider().padding(.leading, 16)

                Button {
                    isEditSheetPresented = true
                } label: {
                    HStack {
                        Image(systemName: "pencil")
                            .font(.subheadline)
                        Text(NSLocalizedString("settings.mcp.headers.edit", comment: ""))
                            .font(.subheadline.weight(.medium))
                        Spacer()
                    }
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Actions Card

    private func actionsCard(for server: McpServerResponse) -> some View {
        SettingsSectionCard {
            Button {
                Task { await viewModel.testConnection(for: server.id) }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.horizontal.circle")
                        .font(.body.weight(.medium))
                        .foregroundStyle(KorgiTheme.primary)
                        .frame(width: 24)
                        .accessibilityHidden(true)

                    Text(NSLocalizedString("settings.mcp.action.test", comment: ""))
                        .font(.body.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)

                    Spacer()

                    if isTesting {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isTesting || isAuthenticating || isDeleting)
        }
    }

    // MARK: - Discovered Tools Section

    private func toolsSection(for server: McpServerResponse) -> some View {
        SettingsSectionCard(
            footer: isToolsExpanded ? NSLocalizedString("settings.mcp.tools.footer", comment: "") : nil
        ) {
            HStack(spacing: 4) {
                Button {
                    toggleToolsExpanded(for: server)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.body.weight(.medium))
                            .foregroundStyle(KorgiTheme.primary)
                            .frame(width: 24)
                            .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(NSLocalizedString("settings.mcp.detail.section.tools", comment: ""))
                                .font(.body.weight(.medium))
                                .foregroundStyle(KorgiTheme.textPrimary)

                            Text(toolsSummarySubtitle(for: server))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(KorgiTheme.textMuted)
                        }

                        Spacer(minLength: 8)
                    }
                    .padding(.leading, 16)
                    .padding(.vertical, 14)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("mcp.detail.tools.toggle")
                .accessibilityLabel(toolsToggleAccessibilityLabel(for: server))
                .accessibilityValue(
                    isToolsExpanded
                        ? NSLocalizedString("settings.mcp.tools.a11y.expanded", comment: "")
                        : NSLocalizedString("settings.mcp.tools.a11y.collapsed", comment: "")
                )
                .accessibilityHint(
                    isToolsExpanded
                        ? NSLocalizedString("settings.mcp.tools.a11y.collapse_hint", comment: "")
                        : NSLocalizedString("settings.mcp.tools.a11y.expand_hint", comment: "")
                )

                if isToolsExpanded {
                    Button {
                        Task { await viewModel.loadTools(for: server.id) }
                    } label: {
                        Group {
                            if isLoadingTools {
                                ProgressView().controlSize(.mini)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textSecondary)
                            }
                        }
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingTools || isTesting)
                    .accessibilityLabel(NSLocalizedString("settings.mcp.tools.refresh", comment: ""))
                    .accessibilityIdentifier("mcp.detail.tools.refresh")
                } else if isLoadingTools {
                    ProgressView()
                        .controlSize(.mini)
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }

                Button {
                    toggleToolsExpanded(for: server)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .rotationEffect(.degrees(isToolsExpanded ? 180 : 0))
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 8)
                .accessibilityHidden(true)
            }

            if isToolsExpanded {
                Divider().padding(.leading, 16)

                if isLoadingTools && tools.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text(NSLocalizedString("settings.mcp.tools.loading", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                } else if tools.isEmpty {
                    VStack(spacing: 8) {
                        Text(emptyToolsTitle(for: server))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Text(emptyToolsSubtitle(for: server))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                } else {
                    ForEach(Array(tools.enumerated()), id: \.element.id) { index, tool in
                        toolRow(tool, serverId: server.id)
                        if index < tools.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
            }
        }
    }

    private func toggleToolsExpanded(for server: McpServerResponse) {
        let willExpand = !isToolsExpanded
        withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
            isToolsExpanded = willExpand
        }
        if willExpand,
           tools.isEmpty,
           !isLoadingTools,
           server.enabled,
           server.status != .needsAuth,
           !viewModel.loadedToolsServerIds.contains(server.id)
        {
            Task { await viewModel.loadTools(for: server.id) }
        }
    }

    private func toolsSummarySubtitle(for server: McpServerResponse) -> String {
        Self.toolsSummarySubtitle(
            for: server,
            tools: tools,
            isLoadingTools: isLoadingTools,
            hasLoadedTools: viewModel.loadedToolsServerIds.contains(server.id)
        )
    }

    static func toolsSummarySubtitle(
        for server: McpServerResponse,
        tools: [McpToolInfo],
        isLoadingTools: Bool,
        hasLoadedTools: Bool
    ) -> String {
        if isLoadingTools && tools.isEmpty {
            return NSLocalizedString("settings.mcp.tools.loading", comment: "")
        }
        if !tools.isEmpty {
            return String(
                format: NSLocalizedString("settings.mcp.tools_count", comment: ""),
                tools.filter(\.enabled).count,
                tools.count
            )
        }
        if !hasLoadedTools,
           server.toolCount > 0,
           server.enabled,
           server.authState != .needsAuth,
           server.status != .needsAuth,
           server.status != .disabled
        {
            return String(
                format: NSLocalizedString("settings.mcp.tools_count", comment: ""),
                server.enabledToolCount,
                server.toolCount
            )
        }
        return emptyToolsTitle(for: server)
    }

    private func toolsToggleAccessibilityLabel(for server: McpServerResponse) -> String {
        "\(NSLocalizedString("settings.mcp.detail.section.tools", comment: "")), \(toolsSummarySubtitle(for: server))"
    }

    private func toolRow(_ tool: McpToolInfo, serverId: String) -> some View {
        let inFlight = viewModel.isToolToggleInFlight(serverId: serverId, toolName: tool.name)
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(tool.name)
                        .font(.subheadline.monospaced().weight(.semibold))
                        .foregroundStyle(tool.enabled ? KorgiTheme.textPrimary : KorgiTheme.textMuted)

                    if tool.destructive {
                        Text(NSLocalizedString("settings.mcp.tool.badge.destructive", comment: ""))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    } else if tool.readOnly {
                        Text(NSLocalizedString("settings.mcp.tool.badge.read_only", comment: ""))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.12), in: Capsule())
                    }
                }

                if let description = tool.description, !description.isEmpty {
                    Text(description)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text(tool.namespacedName)
                    .font(.caption2.monospaced())
                    .foregroundStyle(KorgiTheme.textMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Toggle(
                "",
                isOn: Binding(
                    get: { tool.enabled },
                    set: { newValue in
                        Task {
                            await viewModel.toggleTool(
                                serverId: serverId,
                                toolName: tool.name,
                                enabled: newValue
                            )
                        }
                    }
                )
            )
            .labelsHidden()
            .tint(KorgiTheme.primary)
            .disabled(inFlight || isDeleting)
            .accessibilityLabel(tool.name)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func emptyToolsTitle(for server: McpServerResponse) -> String {
        Self.emptyToolsTitle(for: server)
    }

    static func emptyToolsTitle(for server: McpServerResponse) -> String {
        switch server.status {
        case .needsAuth:
            NSLocalizedString("settings.mcp.tools.empty.needs_auth_title", comment: "")
        case .disabled:
            NSLocalizedString("settings.mcp.tools.empty.disabled_title", comment: "")
        case .failed:
            NSLocalizedString("settings.mcp.tools.empty.failed_title", comment: "")
        default:
            NSLocalizedString("settings.mcp.tools.empty.none_title", comment: "")
        }
    }

    private func emptyToolsSubtitle(for server: McpServerResponse) -> String {
        switch server.status {
        case .needsAuth:
            NSLocalizedString("settings.mcp.tools.empty.needs_auth_subtitle", comment: "")
        case .disabled:
            NSLocalizedString("settings.mcp.tools.empty.disabled_subtitle", comment: "")
        case .failed:
            NSLocalizedString("settings.mcp.tools.empty.failed_subtitle", comment: "")
        default:
            NSLocalizedString("settings.mcp.tools.empty.none_subtitle", comment: "")
        }
    }

    // MARK: - Danger Zone

    private var dangerZoneCard: some View {
        Button(role: .destructive) {
            isDeleteConfirmPresented = true
        } label: {
            HStack(spacing: 8) {
                if isDeleting {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "trash")
                }
                Text(NSLocalizedString("settings.mcp.action.delete", comment: ""))
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .disabled(isDeleting || isAuthenticating)
    }

    // MARK: - OAuth Action

    private func performOAuthSignIn() async {
        let outcome = await viewModel.startOAuthSignIn(for: serverId)
        if case .needsClientCredentials(let serverMessage) = outcome {
            oauthCredentialsHint = serverMessage
                ?? NSLocalizedString("settings.mcp.oauth.dcr_required", comment: "")
            isOAuthCredentialsSheetPresented = true
        }
    }
}

struct McpApprovalPolicyPicker: View {
    let selection: McpApprovalPolicy
    let onSelect: (McpApprovalPolicy) -> Void

    @State private var isPresented = false

    private static let policies: [McpApprovalPolicy] = [.auto, .allow, .ask]

    var body: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: 5) {
                Text(McpServerDetailView.approvalPolicyLabel(for: selection))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
            }
            .foregroundStyle(KorgiTheme.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(KorgiTheme.primarySoft, in: Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(Self.policies.enumerated()), id: \.element.rawValue) { index, policy in
                    let isSelected = selection == policy
                    Button {
                        isPresented = false
                        onSelect(policy)
                    } label: {
                        HStack(spacing: 12) {
                            Text(McpServerDetailView.approvalPolicyLabel(for: policy))
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .fixedSize(horizontal: true, vertical: false)
                            Spacer(minLength: 16)
                            Image(systemName: "checkmark")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(KorgiTheme.primary)
                                .opacity(isSelected ? 1 : 0)
                                .accessibilityHidden(!isSelected)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])

                    if index < Self.policies.count - 1 {
                        Divider().padding(.horizontal, 12)
                    }
                }
            }
            .padding(.vertical, 4)
            .frame(minWidth: 210)
            .presentationCompactAdaptation(.popover)
        }
    }
}
