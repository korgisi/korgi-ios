import Foundation

/// High-level typed client for Korgi's `/api/v1` REST endpoints.
public final class KorgiAPIClient: Sendable, FileURLSigningClient, BookmarkSourceChatLookup {
    public let http: KorgiHTTPClient

    public init(http: KorgiHTTPClient) {
        self.http = http
    }

    // MARK: - Server & Auth

    public func getServer(at serverURL: ServerURL? = nil) async throws(KorgiAPIError) -> ServerInfo {
        try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/server", requiresAuth: false),
            serverURL: serverURL
        )
    }

    /// Probes a candidate server during onboarding without firing the global version-gate screen,
    /// allowing the onboarding UI to surface an inline update error or let the user edit the URL.
    public func probeServer(at serverURL: ServerURL) async throws(KorgiAPIError) -> ServerInfo {
        try await http.send(
            APIEndpoint(
                method: .get,
                path: "/api/v1/server",
                requiresAuth: false,
                handlesGlobalVersionGate: false
            ),
            serverURL: serverURL
        )
    }

    public func login(
        _ request: LoginRequest,
        at serverURL: ServerURL? = nil
    ) async throws(KorgiAPIError) -> LoginResponse {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/auth/login", requiresAuth: false),
            body: request,
            serverURL: serverURL
        )
    }

    public func logout() async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/auth/logout"))
    }

    public func getMe() async throws(KorgiAPIError) -> Me {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/me"))
    }

    public func changePassword(
        _ request: ChangePasswordRequest
    ) async throws(KorgiAPIError) -> ChangePasswordResponse {
        try await http.send(
            APIEndpoint(method: .put, path: "/api/v1/me/password"),
            body: request
        )
    }

    // MARK: - Chats

    public func listChats() async throws(KorgiAPIError) -> ChatList {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/chats"))
    }

    public func getChat(id: String) async throws(KorgiAPIError) -> ChatDetail {
        try await getChat(id: id, limit: nil)
    }

    public func getChat(id: String, limit: Int?) async throws(KorgiAPIError) -> ChatDetail {
        var queryItems: [URLQueryItem] = []
        if let limit {
            queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        return try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/chats/\(escapePath(id))", queryItems: queryItems)
        )
    }

    public func listChatMessages(
        chatId: String,
        before: String? = nil,
        limit: Int? = nil
    ) async throws(KorgiAPIError) -> ChatMessagesPage {
        var queryItems: [URLQueryItem] = []
        if let before, !before.isEmpty {
            queryItems.append(URLQueryItem(name: "before", value: before))
        }
        if let limit {
            queryItems.append(URLQueryItem(name: "limit", value: String(limit)))
        }
        return try await http.send(
            APIEndpoint(
                method: .get,
                path: "/api/v1/chats/\(escapePath(chatId))/messages",
                queryItems: queryItems
            )
        )
    }

    public func renameChat(id: String, title: String) async throws(KorgiAPIError) -> RenameChatResponse {
        try await http.send(
            APIEndpoint(method: .patch, path: "/api/v1/chats/\(escapePath(id))"),
            body: RenameChatRequest(title: title)
        )
    }

    public func deleteChat(id: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/chats/\(escapePath(id))"))
    }

    public func pinChat(id: String) async throws(KorgiAPIError) -> PinChatResponse {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/chats/\(escapePath(id))/pin"))
    }

    public func unpinChat(id: String) async throws(KorgiAPIError) -> PinChatResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/chats/\(escapePath(id))/pin"))
    }

    public func setChatModel(id: String, modelId: String) async throws(KorgiAPIError) -> SetChatModelResponse {
        try await http.send(
            APIEndpoint(method: .put, path: "/api/v1/chats/\(escapePath(id))/model"),
            body: SetChatModelRequest(modelId: modelId)
        )
    }

    public func branchChat(id: String, messageId: String) async throws(KorgiAPIError) -> ChatSummary {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/chats/\(escapePath(id))/branch"),
            body: BranchChatRequest(messageId: messageId)
        )
    }

    public func listQueuedMessages(chatId: String) async throws(KorgiAPIError) -> [QueuedMessage] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/chats/\(escapePath(chatId))/queue"))
    }

    public func cancelQueuedMessage(chatId: String, messageId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/chats/\(escapePath(chatId))/queue/\(escapePath(messageId))")
        )
    }

    public func listChatFollowUps(chatId: String) async throws(KorgiAPIError) -> [PendingFollowUp] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/chats/\(escapePath(chatId))/follow-ups"))
    }

    public func cancelChatFollowUp(chatId: String, jobId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/chats/\(escapePath(chatId))/follow-ups/\(escapePath(jobId))")
        )
    }

    // MARK: - Runs

    public func getRun(id: String) async throws(KorgiAPIError) -> RunDetail {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/runs/\(escapePath(id))"))
    }

    public func stopRun(id: String) async throws(KorgiAPIError) -> StopRunResponse {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/runs/\(escapePath(id))/stop"))
    }

    // MARK: - Goals

    public func createGoal(
        chatId: String,
        request: CreateGoalRequest
    ) async throws(KorgiAPIError) -> GoalDetail {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/chats/\(escapePath(chatId))/goals"),
            body: request
        )
    }

    public func listGoals(
        status: GoalStatus? = nil,
        botId: String? = nil,
        chatId: String? = nil
    ) async throws(KorgiAPIError) -> [GoalDetail] {
        var queryItems: [URLQueryItem] = []
        if let status {
            queryItems.append(URLQueryItem(name: "status", value: status.rawValue))
        }
        if let botId, !botId.isEmpty {
            queryItems.append(URLQueryItem(name: "botId", value: botId))
        }
        if let chatId, !chatId.isEmpty {
            queryItems.append(URLQueryItem(name: "chatId", value: chatId))
        }
        return try await http.send(APIEndpoint(method: .get, path: "/api/v1/goals", queryItems: queryItems))
    }

    public func getGoal(id: String) async throws(KorgiAPIError) -> GoalDetail {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/goals/\(escapePath(id))"))
    }

    public func pauseGoal(id: String) async throws(KorgiAPIError) -> GoalDetail {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/goals/\(escapePath(id))/pause"))
    }

    public func resumeGoal(
        id: String,
        request: ResumeGoalRequest = ResumeGoalRequest()
    ) async throws(KorgiAPIError) -> GoalDetail {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/goals/\(escapePath(id))/resume"),
            body: request
        )
    }

    public func cancelGoal(id: String) async throws(KorgiAPIError) -> GoalDetail {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/goals/\(escapePath(id))/cancel"))
    }

    // MARK: - Bots

    /// Fetches the user's Korgi bots without swallowing `404 not_found`.
    public func fetchBots() async throws(KorgiAPIError) -> [BotSummary] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/bots"))
    }

    /// Fetches the user's Korgi bots. Older servers that do not expose `/api/v1/bots` yet
    /// respond with `404 not_found`, which degrades cleanly to an empty list.
    public func listBots() async throws(KorgiAPIError) -> [BotSummary] {
        do {
            return try await fetchBots()
        } catch let error {
            if error.errorCode == .notFound {
                return []
            }
            throw error
        }
    }

    public func getBot(id: String) async throws(KorgiAPIError) -> BotSummary {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/bots/\(escapePath(id))"))
    }

    public func createBot(_ request: CreateBotRequest) async throws(KorgiAPIError) -> BotSummary {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/bots"),
            body: request
        )
    }

    public func updateBot(id: String, _ request: UpdateBotRequest) async throws(KorgiAPIError) -> BotSummary {
        try await http.send(
            APIEndpoint(method: .patch, path: "/api/v1/bots/\(escapePath(id))"),
            body: request
        )
    }

    public func deleteBot(id: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/bots/\(escapePath(id))"))
    }

    public func resetBotConversation(id: String) async throws(KorgiAPIError) -> BotSummary {
        try await http.send(APIEndpoint(method: .post, path: "/api/v1/bots/\(escapePath(id))/reset"))
    }

    public func listBotMemories(botId: String) async throws(KorgiAPIError) -> [MemoryItem] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/bots/\(escapePath(botId))/memory"))
    }

    public func createBotMemory(botId: String, content: String) async throws(KorgiAPIError) -> MemoryItem {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/bots/\(escapePath(botId))/memory"),
            body: CreateMemoryRequest(content: content)
        )
    }

    public func updateBotMemory(
        botId: String,
        memoryId: String,
        content: String
    ) async throws(KorgiAPIError) -> MemoryItem {
        try await http.send(
            APIEndpoint(
                method: .patch,
                path: "/api/v1/bots/\(escapePath(botId))/memory/\(escapePath(memoryId))"
            ),
            body: UpdateMemoryRequest(content: content)
        )
    }

    public func deleteBotMemory(botId: String, memoryId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(
                method: .delete,
                path: "/api/v1/bots/\(escapePath(botId))/memory/\(escapePath(memoryId))"
            )
        )
    }

    public func clearBotMemories(botId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/bots/\(escapePath(botId))/memory"))
    }

    public func listBotRoutines(botId: String) async throws(KorgiAPIError) -> [BotRoutine] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/bots/\(escapePath(botId))/routines"))
    }

    public func createBotRoutine(
        botId: String,
        _ request: CreateRoutineRequest
    ) async throws(KorgiAPIError) -> BotRoutine {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/bots/\(escapePath(botId))/routines"),
            body: request
        )
    }

    public func updateBotRoutine(
        botId: String,
        routineId: String,
        _ request: UpdateRoutineRequest
    ) async throws(KorgiAPIError) -> BotRoutine {
        try await http.send(
            APIEndpoint(
                method: .patch,
                path: "/api/v1/bots/\(escapePath(botId))/routines/\(escapePath(routineId))"
            ),
            body: request
        )
    }

    public func pauseBotRoutine(botId: String, routineId: String) async throws(KorgiAPIError) -> BotRoutine {
        try await http.send(
            APIEndpoint(
                method: .post,
                path: "/api/v1/bots/\(escapePath(botId))/routines/\(escapePath(routineId))/pause"
            )
        )
    }

    public func resumeBotRoutine(botId: String, routineId: String) async throws(KorgiAPIError) -> BotRoutine {
        try await http.send(
            APIEndpoint(
                method: .post,
                path: "/api/v1/bots/\(escapePath(botId))/routines/\(escapePath(routineId))/resume"
            )
        )
    }

    public func deleteBotRoutine(botId: String, routineId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(
                method: .delete,
                path: "/api/v1/bots/\(escapePath(botId))/routines/\(escapePath(routineId))"
            )
        )
    }

    // MARK: - Models, Usage, Files, Bookmarks, Notifications, Devices

    public func listModels() async throws(KorgiAPIError) -> ModelList {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/models"))
    }

    public func getUsage(from: String? = nil, to: String? = nil) async throws(KorgiAPIError) -> Usage {
        var queryItems: [URLQueryItem] = []
        if let from { queryItems.append(URLQueryItem(name: "from", value: from)) }
        if let to { queryItems.append(URLQueryItem(name: "to", value: to)) }
        return try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/usage", queryItems: queryItems)
        )
    }

    public func uploadFiles(
        _ files: [FileUploadPayload],
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws(KorgiAPIError) -> [UploadedFile] {
        let multipart = MultipartFormData(files: files, fieldName: "files")
        return try await http.uploadMultipart(
            APIEndpoint(method: .post, path: "/api/v1/files"),
            multipart: multipart,
            onProgress: onProgress
        )
    }

    public func getFileUrl(key: String, downloadName: String? = nil) async throws(KorgiAPIError) -> SignedUrl {
        var queryItems = [URLQueryItem(name: "key", value: key)]
        if let downloadName, !downloadName.isEmpty {
            queryItems.append(URLQueryItem(name: "downloadName", value: downloadName))
        }
        return try await http.send(
            APIEndpoint(
                method: .get,
                path: "/api/v1/files/url",
                queryItems: queryItems
            )
        )
    }

    public func listBookmarks() async throws(KorgiAPIError) -> [ChatMessage] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/bookmarks"))
    }

    public func addBookmark(messageId: String) async throws(KorgiAPIError) -> BookmarkResponse {
        try await http.send(
            APIEndpoint(method: .put, path: "/api/v1/messages/\(escapePath(messageId))/bookmark")
        )
    }

    public func removeBookmark(messageId: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/messages/\(escapePath(messageId))/bookmark")
        )
    }

    // MARK: - Artifacts

    public func listArtifacts(
        botId: String? = nil,
        chatId: String? = nil,
        kind: ArtifactKind? = nil
    ) async throws(KorgiAPIError) -> [ArtifactSummary] {
        var queryItems: [URLQueryItem] = []
        if let botId, !botId.isEmpty {
            queryItems.append(URLQueryItem(name: "botId", value: botId))
        }
        if let chatId, !chatId.isEmpty {
            queryItems.append(URLQueryItem(name: "chatId", value: chatId))
        }
        if let kind {
            queryItems.append(URLQueryItem(name: "kind", value: kind.rawValue))
        }
        return try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/artifacts", queryItems: queryItems)
        )
    }

    public func getArtifact(id: String) async throws(KorgiAPIError) -> ArtifactDetail {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/artifacts/\(escapePath(id))"))
    }

    public func getArtifactVersion(id: String, version: Int) async throws(KorgiAPIError) -> ArtifactVersionDetail {
        try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/artifacts/\(escapePath(id))/versions/\(version)")
        )
    }

    public func deleteArtifact(id: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/artifacts/\(escapePath(id))"))
    }

    public func listNotifications() async throws(KorgiAPIError) -> [NotificationDTO] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/notifications"))
    }

    public func markNotificationsRead(ids: [String]) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/notifications/read"),
            body: MarkNotificationsReadRequest(ids: ids)
        )
    }

    public func registerDevice(
        _ request: RegisterDeviceRequest,
        at serverURL: ServerURL? = nil
    ) async throws(KorgiAPIError) -> Device {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/devices"),
            body: request,
            serverURL: serverURL
        )
    }

    public func unregisterDevice(
        token: String,
        at serverURL: ServerURL? = nil
    ) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/devices"),
            body: UnregisterDeviceRequest(token: token),
            serverURL: serverURL
        )
    }

    // MARK: - Settings, MCP, Memory, Persona

    public func getSettings() async throws(KorgiAPIError) -> UserSettings {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/settings"))
    }

    public func updateSettings(
        _ request: UpdateUserSettingsRequest
    ) async throws(KorgiAPIError) -> UserSettings {
        try await http.send(
            APIEndpoint(method: .patch, path: "/api/v1/settings"),
            body: request
        )
    }

    public func getMcpCatalog() async throws(KorgiAPIError) -> McpCatalogResponse {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/mcp-catalog"))
    }

    public func probeMcpServer(url: String) async throws(KorgiAPIError) -> McpProbeResponse {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/mcp-servers/probe"),
            body: ProbeMcpServerRequest(url: url)
        )
    }

    public func listMcpServers() async throws(KorgiAPIError) -> [McpServerResponse] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/mcp-servers"))
    }

    public func createMcpServer(
        _ request: CreateMcpServerRequest
    ) async throws(KorgiAPIError) -> McpServerResponse {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/mcp-servers"),
            body: request
        )
    }

    public func updateMcpServer(
        id: String,
        _ request: UpdateMcpServerRequest
    ) async throws(KorgiAPIError) -> McpServerResponse {
        try await http.send(
            APIEndpoint(method: .patch, path: "/api/v1/mcp-servers/\(escapePath(id))"),
            body: request
        )
    }

    public func deleteMcpServer(id: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/mcp-servers/\(escapePath(id))")
        )
    }

    public func listMcpServerTools(id: String) async throws(KorgiAPIError) -> [McpToolInfo] {
        try await http.send(
            APIEndpoint(method: .get, path: "/api/v1/mcp-servers/\(escapePath(id))/tools")
        )
    }

    public func setMcpServerToolEnabled(
        serverId: String,
        toolName: String,
        enabled: Bool
    ) async throws(KorgiAPIError) -> McpToolInfo {
        try await http.send(
            APIEndpoint(
                method: .put,
                path: "/api/v1/mcp-servers/\(escapePath(serverId))/tools/\(escapePath(toolName))"
            ),
            body: SetMcpToolEnabledRequest(enabled: enabled)
        )
    }

    public func testMcpServer(id: String) async throws(KorgiAPIError) -> McpTestResponse {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/mcp-servers/\(escapePath(id))/test")
        )
    }

    public func startMcpServerAuth(
        id: String,
        _ request: StartMcpOAuthRequest? = nil
    ) async throws(KorgiAPIError) -> McpOAuthStartResponse {
        let endpoint = APIEndpoint(
            method: .post,
            path: "/api/v1/mcp-servers/\(escapePath(id))/auth"
        )
        if let request {
            return try await http.send(endpoint, body: request)
        }
        return try await http.send(endpoint)
    }

    public func revokeMcpServerAuth(id: String) async throws(KorgiAPIError) -> McpServerResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/mcp-servers/\(escapePath(id))/auth")
        )
    }

    public func listMemories() async throws(KorgiAPIError) -> [MemoryItem] {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/memory"))
    }

    public func createMemory(content: String) async throws(KorgiAPIError) -> MemoryItem {
        try await http.send(
            APIEndpoint(method: .post, path: "/api/v1/memory"),
            body: CreateMemoryRequest(content: content)
        )
    }

    public func updateMemory(id: String, content: String) async throws(KorgiAPIError) -> MemoryItem {
        try await http.send(
            APIEndpoint(method: .patch, path: "/api/v1/memory/\(escapePath(id))"),
            body: UpdateMemoryRequest(content: content)
        )
    }

    public func deleteMemory(id: String) async throws(KorgiAPIError) -> OkResponse {
        try await http.send(
            APIEndpoint(method: .delete, path: "/api/v1/memory/\(escapePath(id))")
        )
    }

    public func clearMemories() async throws(KorgiAPIError) -> OkResponse {
        try await http.send(APIEndpoint(method: .delete, path: "/api/v1/memory"))
    }

    public func getPersona() async throws(KorgiAPIError) -> PersonaResponse {
        try await http.send(APIEndpoint(method: .get, path: "/api/v1/persona"))
    }

    public func updatePersona(content: String) async throws(KorgiAPIError) -> PersonaResponse {
        try await http.send(
            APIEndpoint(method: .put, path: "/api/v1/persona"),
            body: UpdatePersonaRequest(content: content)
        )
    }

    private static let pathSegmentAllowedCharacters: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/")
        return set
    }()

    private func escapePath(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowedCharacters) ?? component
    }
}
