import KorgiCore
import SwiftUI

/// Marketplace screen for discovering remote `streamable_http` MCP servers backed by
/// `GET /api/v1/mcp-catalog`, with Featured, Categories, Search, brand icons,
/// one-tap pre-filled setup, and an always-accessible Custom Server entry point.
struct McpDiscoverView: View {
    @Bindable var viewModel: McpServersViewModel
    let onServerCreated: (String) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
    @State private var selectedCategoryId: String?
    @State private var selectedCatalogServer: McpCatalogServer?
    @State private var isShowingCustomSheet: Bool = false

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isFiltering: Bool {
        !trimmedSearch.isEmpty || selectedCategoryId != nil
    }

    private var filteredServers: [McpCatalogServer] {
        let query = trimmedSearch.lowercased()
        return viewModel.catalogServers.filter { server in
            if let selectedCategoryId, server.category != selectedCategoryId {
                return false
            }
            guard !query.isEmpty else { return true }
            return server.name.lowercased().contains(query)
                || server.description.lowercased().contains(query)
                || server.publisher.lowercased().contains(query)
                || server.category.lowercased().contains(query)
                || server.url.lowercased().contains(query)
        }
    }

    private var featuredServers: [McpCatalogServer] {
        viewModel.catalogServers.filter(\.featured)
    }

    private var nonFeaturedServers: [McpCatalogServer] {
        viewModel.catalogServers.filter { !$0.featured }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if viewModel.isCatalogDisabled {
                    SettingsStatusBanner(
                        message: NSLocalizedString("settings.mcp.discover.catalog_disabled", comment: ""),
                        tone: .info
                    )
                } else if viewModel.isCatalogUsingFallback {
                    SettingsStatusBanner(
                        message: NSLocalizedString("settings.mcp.discover.offline_fallback", comment: ""),
                        tone: .info
                    )
                }

                if viewModel.isLoadingCatalog && !viewModel.hasLoadedCatalog {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else {
                    if !viewModel.catalogCategories.isEmpty {
                        categoryFilterBar
                    }

                    if isFiltering {
                        if filteredServers.isEmpty {
                            emptySearchCard
                        } else {
                            catalogSection(
                                title: selectedCategoryLabel ?? NSLocalizedString("settings.mcp.discover.results", comment: ""),
                                servers: filteredServers
                            )
                        }
                    } else {
                        if !featuredServers.isEmpty {
                            catalogSection(
                                title: NSLocalizedString("settings.mcp.discover.featured", comment: ""),
                                servers: featuredServers
                            )
                        }
                        if !nonFeaturedServers.isEmpty {
                            catalogSection(
                                title: NSLocalizedString("settings.mcp.discover.all_servers", comment: ""),
                                servers: nonFeaturedServers
                            )
                        }
                    }

                    customServerCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.mcp.discover.title", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(
            text: $searchText,
            placement: .navigationBarDrawer(displayMode: .always),
            prompt: Text(NSLocalizedString("settings.mcp.discover.search_placeholder", comment: ""))
        )
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isShowingCustomSheet = true
                } label: {
                    Label(
                        NSLocalizedString("settings.mcp.discover.custom_short", comment: ""),
                        systemImage: "plus"
                    )
                    .font(.subheadline.weight(.semibold))
                }
            }
        }
        .refreshable {
            await viewModel.loadCatalog(force: true)
        }
        .task {
            await viewModel.loadCatalog()
        }
        .onChange(of: viewModel.catalogCategories) { _, categories in
            if let selectedCategoryId, !categories.contains(where: { $0.id == selectedCategoryId }) {
                self.selectedCategoryId = nil
            }
        }
        .sheet(item: $selectedCatalogServer) { server in
            McpServerEditorSheet(
                mode: .createFromCatalog(server),
                onCreate: { request in
                    let created = try await viewModel.createServer(request)
                    dismiss()
                    onServerCreated(created.id)
                },
                onUpdate: { _, _ in },
                onProbe: { url in
                    try await viewModel.probeServer(url: url)
                }
            )
        }
        .sheet(isPresented: $isShowingCustomSheet) {
            McpServerEditorSheet(
                mode: .create(initialPreset: nil),
                onCreate: { request in
                    let created = try await viewModel.createServer(request)
                    dismiss()
                    onServerCreated(created.id)
                },
                onUpdate: { _, _ in },
                onProbe: { url in
                    try await viewModel.probeServer(url: url)
                }
            )
        }
    }

    private var selectedCategoryLabel: String? {
        guard let selectedCategoryId else { return nil }
        return viewModel.catalogCategories.first { $0.id == selectedCategoryId }?.label
    }

    // MARK: - Category Chips

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                categoryChip(
                    id: nil,
                    label: NSLocalizedString("settings.mcp.discover.category.all", comment: "")
                )

                ForEach(viewModel.catalogCategories) { category in
                    categoryChip(id: category.id, label: category.label)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func categoryChip(id: String?, label: String) -> some View {
        let isSelected = selectedCategoryId == id
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                selectedCategoryId = id
            }
        } label: {
            Text(label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isSelected ? Color.white : KorgiTheme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    isSelected ? KorgiTheme.primary : KorgiTheme.surfaceSubtle,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(
                        isSelected ? Color.clear : KorgiTheme.border.opacity(0.65),
                        lineWidth: 0.7
                    )
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Server Sections

    private func catalogSection(title: String, servers: [McpCatalogServer]) -> some View {
        SettingsSectionCard(title: title) {
            ForEach(Array(servers.enumerated()), id: \.element.id) { index, server in
                Button {
                    selectedCatalogServer = server
                } label: {
                    catalogServerRow(server)
                }
                .buttonStyle(.plain)

                if index < servers.count - 1 {
                    Divider().padding(.leading, 64)
                }
            }
        }
    }

    private func catalogServerRow(_ server: McpCatalogServer) -> some View {
        let isConfigured = viewModel.isCatalogServerConfigured(server)
        return HStack(alignment: .top, spacing: 12) {
            McpCatalogIconView(
                name: server.name,
                category: server.category,
                iconUrl: server.iconUrl
            )

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 5) {
                    Text(server.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    if server.verified {
                        Image(systemName: "checkmark.seal.fill")
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.primary)
                            .accessibilityLabel(NSLocalizedString("settings.mcp.discover.verified", comment: ""))
                    }

                    Spacer(minLength: 4)

                    if isConfigured {
                        Text(NSLocalizedString("settings.mcp.discover.added", comment: ""))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.green.opacity(0.14), in: Capsule())
                    }
                }

                if !server.description.isEmpty {
                    Text(server.description)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                HStack(spacing: 8) {
                    McpCatalogAuthBadge(authType: server.authType)

                    Text(server.publisher)
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)

                    if let stars = server.stars, stars > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9))
                            Text(Self.formattedStarCount(stars))
                                .font(.caption2)
                        }
                        .foregroundStyle(KorgiTheme.textMuted)
                    }
                }
            }

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.textMuted)
                .padding(.top, 4)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: - Empty Search & Custom Server Card

    private var emptySearchCard: some View {
        SettingsSectionCard {
            VStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .font(.title3)
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(NSLocalizedString("settings.mcp.discover.no_results", comment: ""))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                Text(NSLocalizedString("settings.mcp.discover.no_results_hint", comment: ""))
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(20)
        }
    }

    private var customServerCard: some View {
        SettingsSectionCard {
            Button {
                isShowingCustomSheet = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "server.rack")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                        .frame(width: 38, height: 38)
                        .background(KorgiTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(NSLocalizedString("settings.mcp.discover.add_custom", comment: ""))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                        Text(NSLocalizedString("settings.mcp.discover.add_custom_subtitle", comment: ""))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(2)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private static func formattedStarCount(_ stars: Int) -> String {
        if stars >= 1000 {
            let value = Double(stars) / 1000.0
            return String(format: "%.1fk", value)
        }
        return "\(stars)"
    }
}

// MARK: - Catalog Icon & Auth Badge

private struct McpCatalogIconView: View {
    let name: String
    let category: String
    let iconUrl: String?

    var body: some View {
        Group {
            if let iconUrl, let url = URL(string: iconUrl) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                            .padding(5)
                    default:
                        fallbackBadge
                    }
                }
            } else {
                fallbackBadge
            }
        }
        .frame(width: 38, height: 38)
        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
    }

    private var fallbackBadge: some View {
        let initial = name.trimmingCharacters(in: .whitespacesAndNewlines).first.map { String($0).uppercased() }
        return ZStack {
            if let initial {
                Text(initial)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(KorgiTheme.primary)
            } else {
                Image(systemName: Self.symbolName(for: category))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
            }
        }
    }

    private static func symbolName(for category: String) -> String {
        switch category {
        case "web-search": "magnifyingglass"
        case "development": "chevron.left.forwardslash.chevron.right"
        case "productivity": "checklist"
        case "data": "cylinder.split.1x2"
        case "communication": "bubble.left.and.bubble.right"
        case "finance": "creditcard"
        case "design": "paintbrush"
        default: "puzzlepiece.extension"
        }
    }
}

private struct McpCatalogAuthBadge: View {
    let authType: McpAuthType

    private var presentation: (label: String, icon: String, color: Color) {
        switch authType {
        case .oauth:
            (NSLocalizedString("settings.mcp.discover.auth.oauth", comment: ""), "person.badge.key", KorgiTheme.primary)
        case .headers:
            (NSLocalizedString("settings.mcp.discover.auth.api_key", comment: ""), "key.fill", KorgiTheme.textSecondary)
        case .none:
            (NSLocalizedString("settings.mcp.discover.auth.open", comment: ""), "globe", .green)
        case .unknown(let raw):
            (raw, "questionmark.circle", KorgiTheme.textMuted)
        }
    }

    var body: some View {
        HStack(spacing: 3.5) {
            Image(systemName: presentation.icon)
                .font(.system(size: 9))
                .accessibilityHidden(true)
            Text(presentation.label)
                .font(.caption2.weight(.medium))
        }
        .foregroundStyle(presentation.color)
        .padding(.horizontal, 6.5)
        .padding(.vertical, 2)
        .background(presentation.color.opacity(0.12), in: Capsule())
    }
}
