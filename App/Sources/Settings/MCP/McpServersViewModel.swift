import Foundation
import KorgiCore
import Observation

struct McpBannerMessage: Equatable, Sendable {
    enum Tone: Equatable, Sendable {
        case success
        case info
        case error
    }

    let text: String
    let tone: Tone
}

enum McpOAuthSignInOutcome: Equatable, Sendable {
    case authenticated
    case cancelled
    case needsClientCredentials(serverMessage: String?)
    case failed(String)
}

enum McpEditorSubmissionError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}

/// Manages configured remote MCP servers, discovered tools, connection tests, and OAuth 2.1 PKCE flows.
@Observable
@MainActor
final class McpServersViewModel {
    private let apiClient: KorgiAPIClient
    private let webAuthStarter: any McpWebAuthSessionStarting

    var servers: [McpServerResponse] = []
    var isLoading: Bool = false
    var hasLoaded: Bool = false
    var listErrorMessage: String?

    var catalogCategories: [McpCatalogCategory] = []
    var catalogServers: [McpCatalogServer] = []
    var isLoadingCatalog: Bool = false
    var hasLoadedCatalog: Bool = false
    var isCatalogUsingFallback: Bool = false
    var isCatalogDisabled: Bool = false
    var isCatalogStale: Bool = false

    var toolsByServerId: [String: [McpToolInfo]] = [:]
    var loadedToolsServerIds: Set<String> = []
    var loadingToolsServerIds: Set<String> = []
    var testingServerIds: Set<String> = []
    var togglingServerIds: Set<String> = []
    var updatingPolicyServerIds: Set<String> = []
    var togglingToolKeys: Set<String> = []
    var authenticatingServerIds: Set<String> = []
    var deletingServerIds: Set<String> = []

    var lastTestResultByServerId: [String: McpTestResponse] = [:]
    var statusBannerByServerId: [String: McpBannerMessage] = [:]

    private var mutationVersion: Int = 0
    private let initialSupportsApprovalPolicy: Bool

    var supportsApprovalPolicy: Bool {
        if hasLoaded, !servers.isEmpty {
            return servers.contains(where: \.hasApprovalPolicy)
        }
        return initialSupportsApprovalPolicy
    }
    private var toolResetEpochByServerId: [String: Int] = [:]
    private var toolWriteVersionByServerId: [String: Int] = [:]
    private var serverMutationEpochById: [String: Int] = [:]
    private var inFlightToolLoadsByServerId: [String: (id: UUID, epoch: Int)] = [:]

    private enum SilentRefreshResult {
        case updated([McpServerResponse])
        case skippedDueToConcurrentMutation
        case failed
    }

    init(
        apiClient: KorgiAPIClient,
        initialSupportsApprovalPolicy: Bool = false,
        webAuthStarter: any McpWebAuthSessionStarting = SystemMcpWebAuthSessionStarter()
    ) {
        self.apiClient = apiClient
        self.initialSupportsApprovalPolicy = initialSupportsApprovalPolicy
        self.webAuthStarter = webAuthStarter
    }

    func server(id: String) -> McpServerResponse? {
        servers.first { $0.id == id }
    }

    func tools(for serverId: String) -> [McpToolInfo] {
        toolsByServerId[serverId] ?? []
    }

    func isToolToggleInFlight(serverId: String, toolName: String) -> Bool {
        togglingToolKeys.contains(Self.toolKey(serverId: serverId, toolName: toolName))
    }

    func isCatalogServerConfigured(_ catalogServer: McpCatalogServer) -> Bool {
        servers.contains {
            McpCatalogUrlTemplate.matches(url: $0.url, template: catalogServer.url)
        }
    }

    // MARK: - Catalog & Auth Probe

    func loadCatalog(force: Bool = false) async {
        if hasLoadedCatalog && !force {
            return
        }
        guard !isLoadingCatalog else { return }
        isLoadingCatalog = true
        defer { isLoadingCatalog = false }

        do {
            let response = try await apiClient.getMcpCatalog()
            isCatalogDisabled = !response.enabled
            isCatalogStale = response.stale
            if !response.enabled || response.servers.isEmpty {
                applyFallbackCatalog()
            } else {
                catalogCategories = response.categories
                catalogServers = response.servers
                isCatalogUsingFallback = false
            }
            hasLoadedCatalog = true
        } catch {
            isCatalogDisabled = false
            isCatalogStale = true
            if catalogServers.isEmpty {
                applyFallbackCatalog()
            }
            hasLoadedCatalog = true
        }
    }

    func probeServer(url: String) async throws -> McpProbeResponse {
        do {
            return try await apiClient.probeMcpServer(url: url)
        } catch let error {
            throw McpEditorSubmissionError.message(
                Self.formatError(error, fallbackKey: "settings.mcp.probe.error")
            )
        }
    }

    private func applyFallbackCatalog() {
        catalogCategories = McpCatalogFallback.categories
        catalogServers = McpCatalogFallback.servers { preset in
            NSLocalizedString(preset.summaryLocalizationKey, comment: "")
        }
        isCatalogUsingFallback = true
    }

    // MARK: - List & Refresh

    func loadServers() async {
        isLoading = true
        listErrorMessage = nil
        defer { isLoading = false }

        for attempt in 0..<2 {
            let startVersion = mutationVersion
            do {
                let fetched = try await apiClient.listMcpServers()
                if mutationVersion == startVersion {
                    servers = fetched
                    hasLoaded = true
                    pruneRemovedServerState(keeping: Set(fetched.map(\.id)))
                    return
                }
                if attempt == 0 {
                    continue
                }
                return
            } catch let error {
                guard mutationVersion == startVersion else { return }
                listErrorMessage = SettingsAPIErrorFormatter.message(
                    for: error,
                    fallbackKey: "settings.mcp.error.load"
                )
                return
            }
        }
    }

    // MARK: - Create / Update / Delete

    func createServer(_ request: CreateMcpServerRequest) async throws -> McpServerResponse {
        do {
            let created = try await apiClient.createMcpServer(request)
            mutationVersion += 1
            upsertServer(created, insertAtTop: true)
            listErrorMessage = nil
            statusBannerByServerId[created.id] = bannerAfterSave(for: created, isCreate: true)
            return created
        } catch let error {
            throw McpEditorSubmissionError.message(
                Self.formatError(error, fallbackKey: "settings.mcp.error.save")
            )
        }
    }

    func updateServer(id: String, _ request: UpdateMcpServerRequest) async throws -> McpServerResponse {
        do {
            let updated = try await apiClient.updateMcpServer(id: id, request)
            mutationVersion += 1
            serverMutationEpochById[id, default: 0] += 1
            upsertServer(updated, insertAtTop: false)
            listErrorMessage = nil
            statusBannerByServerId[id] = bannerAfterSave(for: updated, isCreate: false)
            if updated.status == .connected {
                await loadTools(for: id)
            } else if updated.status == .needsAuth || updated.status == .disabled {
                resetToolsCache(for: id, keepEmptyArray: true)
            }
            return updated
        } catch let error {
            throw McpEditorSubmissionError.message(
                Self.formatError(error, fallbackKey: "settings.mcp.error.save")
            )
        }
    }

    func toggleServerEnabled(_ server: McpServerResponse, enabled: Bool) async {
        guard !togglingServerIds.contains(server.id), !updatingPolicyServerIds.contains(server.id) else { return }
        togglingServerIds.insert(server.id)
        let startServerEpoch = serverMutationEpochById[server.id, default: 0]
        defer { togglingServerIds.remove(server.id) }

        do {
            let updated = try await apiClient.updateMcpServer(
                id: server.id,
                UpdateMcpServerRequest(enabled: enabled)
            )
            guard serverMutationEpochById[server.id, default: 0] == startServerEpoch,
                  self.server(id: server.id) != nil
            else {
                return
            }
            mutationVersion += 1
            serverMutationEpochById[server.id, default: 0] += 1
            upsertServer(updated, insertAtTop: false)
            statusBannerByServerId[server.id] = nil
            if enabled && updated.status == .connected {
                await loadTools(for: server.id)
            } else if !enabled || updated.status == .needsAuth || updated.status == .disabled {
                resetToolsCache(for: server.id, keepEmptyArray: true)
            }
        } catch let error {
            guard serverMutationEpochById[server.id, default: 0] == startServerEpoch,
                  self.server(id: server.id) != nil
            else {
                return
            }
            statusBannerByServerId[server.id] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.error.save"),
                tone: .error
            )
        }
    }

    func updateServerApprovalPolicy(_ server: McpServerResponse, policy: McpApprovalPolicy) async {
        guard server.hasApprovalPolicy,
              server.approvalPolicy != policy,
              !updatingPolicyServerIds.contains(server.id),
              !togglingServerIds.contains(server.id),
              !authenticatingServerIds.contains(server.id)
        else { return }
        updatingPolicyServerIds.insert(server.id)
        let previousPolicy = server.approvalPolicy
        mutationVersion += 1
        serverMutationEpochById[server.id, default: 0] += 1
        let expectedEpoch = serverMutationEpochById[server.id, default: 0]
        upsertServer(server.withApprovalPolicy(policy), insertAtTop: false)
        defer { updatingPolicyServerIds.remove(server.id) }

        do {
            let updated = try await apiClient.updateMcpServer(
                id: server.id,
                UpdateMcpServerRequest(approvalPolicy: policy)
            )
            guard serverMutationEpochById[server.id, default: 0] == expectedEpoch,
                  self.server(id: server.id) != nil
            else {
                return
            }
            mutationVersion += 1
            upsertServer(updated, insertAtTop: false)
            statusBannerByServerId[server.id] = nil
        } catch let error {
            guard serverMutationEpochById[server.id, default: 0] == expectedEpoch,
                  let current = self.server(id: server.id)
            else {
                return
            }
            mutationVersion += 1
            upsertServer(current.withApprovalPolicy(previousPolicy), insertAtTop: false)
            statusBannerByServerId[server.id] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.error.save"),
                tone: .error
            )
        }
    }

    func deleteServer(id: String) async -> Bool {
        guard !deletingServerIds.contains(id) else { return false }
        deletingServerIds.insert(id)
        defer { deletingServerIds.remove(id) }

        do {
            _ = try await apiClient.deleteMcpServer(id: id)
            mutationVersion += 1
            serverMutationEpochById[id, default: 0] += 1
            servers.removeAll { $0.id == id }
            clearState(for: id)
            listErrorMessage = nil
            return true
        } catch let error {
            let message = Self.formatError(error, fallbackKey: "settings.mcp.error.delete")
            statusBannerByServerId[id] = McpBannerMessage(text: message, tone: .error)
            listErrorMessage = message
            return false
        }
    }

    // MARK: - Tools & Test Connection

    func loadTools(for serverId: String) async {
        let currentEpoch = toolResetEpochByServerId[serverId, default: 0]
        if let existingLoad = inFlightToolLoadsByServerId[serverId],
           existingLoad.epoch == currentEpoch
        {
            return
        }

        let loadId = UUID()
        inFlightToolLoadsByServerId[serverId] = (loadId, currentEpoch)
        loadingToolsServerIds.insert(serverId)
        let startWriteVersion = toolWriteVersionByServerId[serverId, default: 0]
        defer {
            if inFlightToolLoadsByServerId[serverId]?.id == loadId {
                inFlightToolLoadsByServerId.removeValue(forKey: serverId)
                loadingToolsServerIds.remove(serverId)
            }
        }

        do {
            let fetchedTools = try await apiClient.listMcpServerTools(id: serverId)
            guard inFlightToolLoadsByServerId[serverId]?.id == loadId,
                  toolResetEpochByServerId[serverId, default: 0] == currentEpoch,
                  toolWriteVersionByServerId[serverId, default: 0] == startWriteVersion,
                  server(id: serverId) != nil
            else {
                return
            }
            toolsByServerId[serverId] = fetchedTools
            loadedToolsServerIds.insert(serverId)
            syncServerToolCounts(serverId: serverId, tools: fetchedTools)
        } catch let error {
            guard inFlightToolLoadsByServerId[serverId]?.id == loadId,
                  toolResetEpochByServerId[serverId, default: 0] == currentEpoch,
                  let existing = server(id: serverId)
            else {
                return
            }
            // Avoid clobbering an explicit OAuth or test banner with a secondary tool load error
            // if the server is disabled or awaiting authentication.
            if existing.status == .needsAuth || existing.status == .disabled {
                resetToolsCache(for: serverId, keepEmptyArray: true)
                loadedToolsServerIds.insert(serverId)
                return
            }
            statusBannerByServerId[serverId] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.error.load_tools"),
                tone: .error
            )
        }
    }

    func toggleTool(serverId: String, toolName: String, enabled: Bool) async {
        let key = Self.toolKey(serverId: serverId, toolName: toolName)
        guard !togglingToolKeys.contains(key) else { return }
        togglingToolKeys.insert(key)
        defer { togglingToolKeys.remove(key) }

        let startEpoch = toolResetEpochByServerId[serverId, default: 0]
        toolWriteVersionByServerId[serverId, default: 0] += 1
        let previousTools = toolsByServerId[serverId] ?? []
        let previousEnabled = previousTools.first(where: { $0.name == toolName })?.enabled

        if let index = previousTools.firstIndex(where: { $0.name == toolName }) {
            var optimistic = previousTools
            let current = optimistic[index]
            optimistic[index] = McpToolInfo(
                name: current.name,
                namespacedName: current.namespacedName,
                description: current.description,
                enabled: enabled,
                readOnly: current.readOnly,
                destructive: current.destructive,
                schemaDrifted: current.schemaDrifted,
                driftReason: current.driftReason,
                pendingDescription: current.pendingDescription
            )
            toolsByServerId[serverId] = optimistic
            syncServerToolCounts(serverId: serverId, tools: optimistic)
        }

        do {
            let updatedTool = try await apiClient.setMcpServerToolEnabled(
                serverId: serverId,
                toolName: toolName,
                enabled: enabled
            )
            mutationVersion += 1
            guard toolResetEpochByServerId[serverId, default: 0] == startEpoch,
                  server(id: serverId) != nil
            else {
                return
            }
            toolWriteVersionByServerId[serverId, default: 0] += 1
            var latest = toolsByServerId[serverId] ?? previousTools
            if let index = latest.firstIndex(where: { $0.name == updatedTool.name }) {
                latest[index] = updatedTool
            } else {
                latest.append(updatedTool)
            }
            toolsByServerId[serverId] = latest
            syncServerToolCounts(serverId: serverId, tools: latest)
        } catch let error {
            guard toolResetEpochByServerId[serverId, default: 0] == startEpoch,
                  server(id: serverId) != nil
            else {
                return
            }
            toolWriteVersionByServerId[serverId, default: 0] += 1
            // Roll back only the failed tool in the current tool array so concurrent toggles
            // on other tools are preserved.
            var currentTools = toolsByServerId[serverId] ?? previousTools
            if let previousEnabled,
               let index = currentTools.firstIndex(where: { $0.name == toolName })
            {
                let current = currentTools[index]
                currentTools[index] = McpToolInfo(
                    name: current.name,
                    namespacedName: current.namespacedName,
                    description: current.description,
                    enabled: previousEnabled,
                    readOnly: current.readOnly,
                    destructive: current.destructive,
                    schemaDrifted: current.schemaDrifted,
                    driftReason: current.driftReason,
                    pendingDescription: current.pendingDescription
                )
            }
            toolsByServerId[serverId] = currentTools
            syncServerToolCounts(serverId: serverId, tools: currentTools)
            statusBannerByServerId[serverId] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.error.toggle_tool"),
                tone: .error
            )
        }
    }

    func testConnection(for serverId: String) async {
        guard !testingServerIds.contains(serverId) else { return }
        testingServerIds.insert(serverId)
        let startResetEpoch = toolResetEpochByServerId[serverId, default: 0]
        let startServerEpoch = serverMutationEpochById[serverId, default: 0]
        statusBannerByServerId[serverId] = nil
        defer { testingServerIds.remove(serverId) }

        do {
            let result = try await apiClient.testMcpServer(id: serverId)
            guard toolResetEpochByServerId[serverId, default: 0] == startResetEpoch,
                  serverMutationEpochById[serverId, default: 0] == startServerEpoch,
                  server(id: serverId) != nil
            else {
                return
            }
            mutationVersion += 1
            lastTestResultByServerId[serverId] = result
            if result.status == .connected {
                toolWriteVersionByServerId[serverId, default: 0] += 1
                toolsByServerId[serverId] = result.tools
                loadedToolsServerIds.insert(serverId)
                statusBannerByServerId[serverId] = McpBannerMessage(
                    text: String(
                        format: NSLocalizedString("settings.mcp.test.success", comment: ""),
                        result.toolCount
                    ),
                    tone: .success
                )
            } else if result.status == .needsAuth {
                statusBannerByServerId[serverId] = McpBannerMessage(
                    text: result.error ?? NSLocalizedString("settings.mcp.test.needs_auth", comment: ""),
                    tone: .info
                )
            } else {
                statusBannerByServerId[serverId] = McpBannerMessage(
                    text: result.error ?? NSLocalizedString("settings.mcp.test.failed", comment: ""),
                    tone: .error
                )
            }
            await refreshSingleServerListSilently()
        } catch let error {
            guard toolResetEpochByServerId[serverId, default: 0] == startResetEpoch,
                  serverMutationEpochById[serverId, default: 0] == startServerEpoch,
                  server(id: serverId) != nil
            else {
                return
            }
            statusBannerByServerId[serverId] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.test.failed"),
                tone: .error
            )
        }
    }

    // MARK: - Remote OAuth 2.1 PKCE

    @discardableResult
    func startOAuthSignIn(
        for serverId: String,
        credentials: StartMcpOAuthRequest? = nil
    ) async -> McpOAuthSignInOutcome {
        guard !authenticatingServerIds.contains(serverId) else { return .cancelled }
        authenticatingServerIds.insert(serverId)
        statusBannerByServerId[serverId] = nil
        defer { authenticatingServerIds.remove(serverId) }

        let startResponse: McpOAuthStartResponse
        do {
            startResponse = try await apiClient.startMcpServerAuth(id: serverId, credentials)
        } catch let error {
            if credentials == nil,
               case .serverError(let statusCode, let body) = error,
               statusCode == 400,
               body.code == .badRequest
            {
                let message = body.message.trimmingCharacters(in: .whitespacesAndNewlines)
                return .needsClientCredentials(serverMessage: message.isEmpty ? nil : message)
            }
            let message = Self.formatError(error, fallbackKey: "settings.mcp.oauth.error.start")
            statusBannerByServerId[serverId] = McpBannerMessage(text: message, tone: .error)
            return .failed(message)
        }

        guard let authURL = URL(string: startResponse.authorizationUrl) else {
            let message = NSLocalizedString("settings.mcp.oauth.error.invalid_url", comment: "")
            statusBannerByServerId[serverId] = McpBannerMessage(text: message, tone: .error)
            return .failed(message)
        }

        let sessionResult: McpWebAuthSessionResult
        do {
            sessionResult = try await webAuthStarter.authenticate(
                url: authURL,
                callbackURLScheme: AppConstants.urlScheme
            )
        } catch {
            let message = NSLocalizedString("settings.mcp.oauth.error.session", comment: "")
            statusBannerByServerId[serverId] = McpBannerMessage(text: message, tone: .error)
            return .failed(message)
        }

        switch sessionResult {
        case .cancelled:
            return .cancelled
        case .callback(let callbackURL):
            return await handleOAuthCallbackURL(callbackURL, fallbackServerId: serverId)
        }
    }

    func signOutOAuth(for serverId: String) async {
        guard !authenticatingServerIds.contains(serverId),
              !updatingPolicyServerIds.contains(serverId)
        else { return }
        authenticatingServerIds.insert(serverId)
        defer { authenticatingServerIds.remove(serverId) }

        do {
            let updated = try await apiClient.revokeMcpServerAuth(id: serverId)
            mutationVersion += 1
            serverMutationEpochById[serverId, default: 0] += 1
            upsertServer(updated, insertAtTop: false)
            resetToolsCache(for: serverId, keepEmptyArray: true)
            lastTestResultByServerId[serverId] = nil
            statusBannerByServerId[serverId] = McpBannerMessage(
                text: NSLocalizedString("settings.mcp.oauth.signed_out", comment: ""),
                tone: .info
            )
        } catch let error {
            statusBannerByServerId[serverId] = McpBannerMessage(
                text: Self.formatError(error, fallbackKey: "settings.mcp.oauth.error.sign_out"),
                tone: .error
            )
        }
    }

    func handleExternalDeepLink(_ deepLink: KorgiDeepLink) async {
        guard let outcome = McpOAuthCallbackOutcome(deepLink: deepLink) else { return }
        await applyOAuthCallbackOutcome(outcome, fallbackServerId: nil)
    }

    // MARK: - Private Helpers

    private func handleOAuthCallbackURL(
        _ callbackURL: URL,
        fallbackServerId: String
    ) async -> McpOAuthSignInOutcome {
        guard let deepLink = KorgiURLRouter.parse(callbackURL),
              let outcome = McpOAuthCallbackOutcome(deepLink: deepLink)
        else {
            let message = NSLocalizedString("settings.mcp.oauth.error.callback", comment: "")
            statusBannerByServerId[fallbackServerId] = McpBannerMessage(text: message, tone: .error)
            return .failed(message)
        }

        switch outcome {
        case .success(let callbackServerId), .failure(let callbackServerId, _, _):
            if let callbackServerId, callbackServerId != fallbackServerId {
                let message = NSLocalizedString("settings.mcp.oauth.error.callback", comment: "")
                statusBannerByServerId[fallbackServerId] = McpBannerMessage(text: message, tone: .error)
                return .failed(message)
            }
        }

        return await applyOAuthCallbackOutcome(outcome, fallbackServerId: fallbackServerId)
    }

    @discardableResult
    private func applyOAuthCallbackOutcome(
        _ outcome: McpOAuthCallbackOutcome,
        fallbackServerId: String?
    ) async -> McpOAuthSignInOutcome {
        switch outcome {
        case .success(let serverId):
            let targetId = fallbackServerId ?? serverId
            guard let targetId else {
                _ = await refreshSingleServerListSilently()
                let message = NSLocalizedString("settings.mcp.oauth.error.verify", comment: "")
                listErrorMessage = message
                return .failed(message)
            }

            var refreshedServer: McpServerResponse?
            var didVerifyFromNetwork = false
            for _ in 0..<3 {
                switch await refreshSingleServerListSilently() {
                case .updated(let fetched):
                    refreshedServer = fetched.first { $0.id == targetId }
                    didVerifyFromNetwork = true
                case .skippedDueToConcurrentMutation:
                    continue
                case .failed:
                    let message = NSLocalizedString("settings.mcp.oauth.error.verify", comment: "")
                    statusBannerByServerId[targetId] = McpBannerMessage(text: message, tone: .error)
                    return .failed(message)
                }
                if didVerifyFromNetwork {
                    break
                }
            }

            if !didVerifyFromNetwork {
                refreshedServer = server(id: targetId)
            }

            guard let refreshedServer, refreshedServer.authState == .authenticated else {
                let detail = refreshedServer?.error?.trimmingCharacters(in: .whitespacesAndNewlines)
                let message = (detail?.isEmpty == false ? detail : nil)
                    ?? NSLocalizedString("settings.mcp.oauth.error.verify", comment: "")
                statusBannerByServerId[targetId] = McpBannerMessage(text: message, tone: .error)
                return .failed(message)
            }

            let postAuthEpoch = toolResetEpochByServerId[targetId, default: 0]
            await loadTools(for: targetId)

            guard toolResetEpochByServerId[targetId, default: 0] == postAuthEpoch,
                  server(id: targetId)?.authState == .authenticated
            else {
                let message = NSLocalizedString("settings.mcp.oauth.error.verify", comment: "")
                if server(id: targetId) != nil && statusBannerByServerId[targetId] == nil {
                    statusBannerByServerId[targetId] = McpBannerMessage(text: message, tone: .error)
                }
                return .failed(message)
            }

            statusBannerByServerId[targetId] = McpBannerMessage(
                text: NSLocalizedString("settings.mcp.oauth.signed_in", comment: ""),
                tone: .success
            )
            return .authenticated

        case .failure(let serverId, let error, let errorDescription):
            let targetId = fallbackServerId ?? serverId
            let detail = [errorDescription, error]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty }
            let message = detail ?? NSLocalizedString("settings.mcp.oauth.error.callback", comment: "")
            _ = await refreshSingleServerListSilently()
            if let targetId {
                statusBannerByServerId[targetId] = McpBannerMessage(text: message, tone: .error)
            } else {
                listErrorMessage = message
            }
            return .failed(message)
        }
    }

    @discardableResult
    private func refreshSingleServerListSilently() async -> SilentRefreshResult {
        let startVersion = mutationVersion
        do {
            let fetched = try await apiClient.listMcpServers()
            guard mutationVersion == startVersion else {
                return .skippedDueToConcurrentMutation
            }
            mutationVersion += 1
            servers = fetched
            hasLoaded = true
            pruneRemovedServerState(keeping: Set(fetched.map(\.id)))
            return .updated(fetched)
        } catch {
            // Keep existing local state if refresh fails after a completed action.
            return .failed
        }
    }

    private func upsertServer(_ server: McpServerResponse, insertAtTop: Bool) {
        if let index = servers.firstIndex(where: { $0.id == server.id }) {
            servers[index] = server
        } else if insertAtTop {
            servers.insert(server, at: 0)
        } else {
            servers.append(server)
        }
    }

    private func syncServerToolCounts(serverId: String, tools: [McpToolInfo]) {
        guard let index = servers.firstIndex(where: { $0.id == serverId }) else { return }
        servers[index] = servers[index].updatingToolCounts(from: tools)
    }

    private func resetToolsCache(for serverId: String, keepEmptyArray: Bool) {
        toolResetEpochByServerId[serverId, default: 0] += 1
        if keepEmptyArray {
            toolsByServerId[serverId] = []
        } else {
            toolsByServerId.removeValue(forKey: serverId)
        }
        loadedToolsServerIds.remove(serverId)
    }

    private func clearState(for serverId: String) {
        resetToolsCache(for: serverId, keepEmptyArray: false)
        lastTestResultByServerId.removeValue(forKey: serverId)
        statusBannerByServerId.removeValue(forKey: serverId)
    }

    private func pruneRemovedServerState(keeping validIds: Set<String>) {
        for key in Array(toolsByServerId.keys) where !validIds.contains(key) {
            clearState(for: key)
        }
    }

    private func bannerAfterSave(for server: McpServerResponse, isCreate: Bool) -> McpBannerMessage? {
        if server.status == .needsAuth || (server.authType == .oauth && server.authState != .authenticated) {
            return McpBannerMessage(
                text: NSLocalizedString("settings.mcp.detail.oauth_next_step", comment: ""),
                tone: .info
            )
        }
        if isCreate, server.status == .connected {
            return McpBannerMessage(
                text: String(
                    format: NSLocalizedString("settings.mcp.created_connected", comment: ""),
                    server.toolCount
                ),
                tone: .success
            )
        }
        return nil
    }

    private static func toolKey(serverId: String, toolName: String) -> String {
        "\(serverId)::\(toolName)"
    }

    static func formatError(_ error: KorgiAPIError, fallbackKey: String) -> String {
        if case .serverError(_, let body) = error {
            switch body.code {
            case .badRequest, .validationError, .upstreamError:
                let detail = body.message.trimmingCharacters(in: .whitespacesAndNewlines)
                if !detail.isEmpty {
                    return detail
                }
            default:
                break
            }
        }
        return SettingsAPIErrorFormatter.message(for: error, fallbackKey: fallbackKey)
    }
}
