import Foundation
import KorgiCore
import Observation

/// Drives a single chat screen: ~30 fps throttled SSE streaming, steering/queueing,
/// foreground reattach via `/stream`, Stop, Resume, model selection, and incognito lock.
@Observable
@MainActor
final class ChatViewModel {
    static let newChatPlaceholderTitle = "New Chat"
    private static let frameIntervalNanoseconds: UInt64 = 33_333_333 // ~30 fps

    // MARK: - Identity & Chat State

    private(set) var chatId: String
    private(set) var isExistingChat: Bool
    var title: String
    var isIncognito: Bool
    var selectedModelId: String?
    var activeBot: BotSummary?
    var goalModeEnabled: Bool = false

    // MARK: - Messages & Live Stream State

    private(set) var storedMessages: [ChatMessage] = []
    private(set) var streamingTurn: StreamingTurnState?
    private(set) var queuedMessages: [QueuedMessage] = []
    private(set) var todos: [TodoItem] = []
    private(set) var pendingRequests: [PendingRunRequest] = []
    private(set) var activeRunId: String?
    private(set) var isStreaming: Bool = false
    private(set) var isLoadingChat: Bool = false
    private(set) var isOffline: Bool = false
    private(set) var inlineError: String?
    private(set) var lastFailedPrompt: String?

    // MARK: - Composer

    var composerText: String = ""
    var queueMode: QueueMode = .steer

    // MARK: - Computed Properties

    var hasMessages: Bool {
        !storedMessages.isEmpty || streamingTurn != nil
    }

    /// Incognito can only be toggled before the first message of a new chat.
    var canToggleIncognito: Bool {
        !isExistingChat && !hasMessages && !isStreaming
    }

    var effectiveModelId: String? {
        selectedModelId ?? activeBot?.modelId ?? controller.models?.defaultModel
    }

    var interruptedRunId: String? {
        if let streamingTurn, streamingTurn.runStatus == .interrupted {
            return streamingTurn.runId ?? activeRunId
        }
        for message in storedMessages.reversed() where message.role == .assistant {
            if message.metadata?["runStatus"]?.stringValue == "interrupted" {
                return message.runId
            }
            break
        }
        return nil
    }

    var waitingInputRunId: String? {
        if let streamingTurn, streamingTurn.runStatus == .waitingInput {
            return streamingTurn.runId ?? activeRunId
        }
        if let pending = pendingRequests.first(where: { $0.status == .pending }) {
            return pending.runId
        }
        return nil
    }

    // MARK: - Dependencies & Stream Lifecycle

    private let controller: AppSessionController
    private var streamTask: Task<Void, Never>?
    private var titlePollTask: Task<Void, Never>?
    private var pendingModelOverride: String?

    init(
        controller: AppSessionController,
        chatId: String? = nil,
        initialTitle: String? = nil,
        initialModelId: String? = nil,
        isIncognito: Bool = false,
        bot: BotSummary? = nil
    ) {
        self.controller = controller
        self.chatId = chatId ?? ClientIDGenerator.makeID()
        self.isExistingChat = chatId != nil
        self.title = initialTitle ?? Self.newChatPlaceholderTitle
        self.selectedModelId = initialModelId
        self.isIncognito = isIncognito
        self.activeBot = bot
        self.isOffline = controller.isOffline
    }

    // MARK: - Lifecycle (Open / Foreground Reattach / Disappear)

    func openChat() async {
        guard isExistingChat else { return }
        await loadFromCacheIfAllowed()
        await reloadChatAndAttachIfActive()
    }

    /// Called when returning to foreground (`scenePhase == .active`).
    /// Drops partial in-memory stream state and replays from start via `GET /api/v1/chats/{id}/stream`.
    func handleForegroundResume() async {
        guard isExistingChat || hasMessages else { return }
        disconnectStream()
        streamingTurn = nil
        await reloadChatAndAttachIfActive()
    }

    /// Cancels only the local SSE task when leaving the screen or backgrounding. Never stops the server run.
    func disconnectStream() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
    }

    func resetForNewChat(bot: BotSummary? = nil, isIncognito: Bool = false) {
        disconnectStream()
        titlePollTask?.cancel()
        chatId = ClientIDGenerator.makeID()
        isExistingChat = false
        title = Self.newChatPlaceholderTitle
        self.isIncognito = isIncognito
        activeBot = bot
        selectedModelId = nil
        storedMessages = []
        streamingTurn = nil
        queuedMessages = []
        todos = []
        pendingRequests = []
        activeRunId = nil
        inlineError = nil
        lastFailedPrompt = nil
        composerText = ""
    }

    // MARK: - Send, Steer/Queue, Retry

    func sendCurrentMessage(mode overrideMode: QueueMode? = nil) async {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isOffline else { return }
        if let overrideMode {
            queueMode = overrideMode
        }
        composerText = ""
        await sendPrompt(trimmed, mode: overrideMode ?? queueMode)
    }

    func sendSuggestion(_ prompt: String) async {
        guard !isOffline else { return }
        await sendPrompt(prompt)
    }

    func retryLastPrompt() async {
        guard let prompt = lastFailedPrompt, !isOffline else { return }
        // Retry always generates a fresh message.id
        await sendPrompt(prompt)
    }

    func sendPrompt(_ text: String, mode: QueueMode? = nil) async {
        inlineError = nil
        lastFailedPrompt = nil

        let resolvedMode = mode ?? queueMode
        let freshMessageId = ClientIDGenerator.makeID()
        let userPart = MessagePart.text(.init(text: text))
        let uiMessage = UiMessage(id: freshMessageId, role: "user", parts: [userPart])
        let request = SendMessageRequest(
            message: uiMessage,
            modelId: selectedModelId ?? activeBot?.modelId,
            isIncognito: isIncognito,
            mode: resolvedMode,
            botId: activeBot?.id,
            goalMode: goalModeEnabled ? true : nil
        )

        if isStreaming {
            await enqueueOntoActiveRun(request: request, text: text)
            return
        }

        let wasNewChat = !isExistingChat
        isExistingChat = true

        // Optimistically render user message and prepare active streaming turn
        let optimisticUser = ChatMessage(
            id: freshMessageId,
            role: .user,
            parts: [userPart],
            runId: freshMessageId,
            createdAt: Date()
        )
        storedMessages.append(optimisticUser)
        activeRunId = freshMessageId
        streamingTurn = StreamingTurnState(
            runId: freshMessageId,
            runStatus: .running,
            speakingBotName: activeBot?.name,
            speakingBotAvatar: activeBot?.avatarEmoji
        )
        isStreaming = true

        streamTask?.cancel()
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let connection = try await self.controller.streamClient.sendMessage(
                    chatId: self.chatId,
                    request: request
                )
                self.isOffline = false
                if let effectiveRunId = connection.metadata.effectiveRunId {
                    self.activeRunId = effectiveRunId
                }
                if let queuedId = connection.metadata.queuedMessageId {
                    self.recordOptimisticQueuedMessage(
                        id: queuedId,
                        mode: connection.metadata.queueMode ?? request.mode,
                        parts: [userPart]
                    )
                }
                await self.consumeStream(connection, wasNewChat: wasNewChat)
            } catch let error as KorgiAPIError {
                self.handleStreamError(error, failedPrompt: text)
            } catch {
                if !Task.isCancelled {
                    self.inlineError = error.localizedDescription
                    self.lastFailedPrompt = text
                    self.isStreaming = false
                }
            }
        }
    }

    private func enqueueOntoActiveRun(request: SendMessageRequest, text: String) async {
        let parts = request.message.parts
        do {
            let connection = try await controller.streamClient.sendMessage(
                chatId: chatId,
                request: request
            )
            isOffline = false
            let queuedId = connection.metadata.queuedMessageId ?? request.message.id
            let mode = connection.metadata.queueMode ?? request.mode
            recordOptimisticQueuedMessage(id: queuedId, mode: mode, parts: parts)

            // If our local stream wasn't actually attached yet, consume the returned active stream
            if streamTask == nil {
                activeRunId = connection.metadata.effectiveRunId
                isStreaming = true
                streamTask = Task { @MainActor [weak self] in
                    await self?.consumeStream(connection, wasNewChat: false)
                }
            }
        } catch let error {
            if error.isOfflineError {
                isOffline = true
            }
            inlineError = localizedError(for: error)
            composerText = text
        }
    }

    // MARK: - Stop, Resume & Queue Cancellation

    func stopActiveRun() async {
        guard let runId = activeRunId ?? streamingTurn?.runId else { return }
        _ = try? await controller.apiClient.stopRun(id: runId)
    }

    func resumeInterruptedRun() async {
        guard let runId = interruptedRunId, !isStreaming, !isOffline else { return }
        inlineError = nil
        activeRunId = runId
        streamingTurn = StreamingTurnState(
            runId: runId,
            runStatus: .running,
            speakingBotName: activeBot?.name,
            speakingBotAvatar: activeBot?.avatarEmoji
        )
        isStreaming = true

        streamTask?.cancel()
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let connection = try await self.controller.streamClient.resumeRun(runId: runId)
                self.isOffline = false
                await self.consumeStream(connection, wasNewChat: false)
            } catch let error as KorgiAPIError {
                self.handleStreamError(error, failedPrompt: nil)
            } catch {
                if !Task.isCancelled {
                    self.inlineError = error.localizedDescription
                    self.isStreaming = false
                }
            }
        }
    }

    func cancelQueuedMessage(_ message: QueuedMessage) async {
        queuedMessages.removeAll { $0.id == message.id }
        do {
            _ = try await controller.apiClient.cancelQueuedMessage(
                chatId: chatId,
                messageId: message.id
            )
        } catch {
            // Re-sync queue from server if cancel conflicted (e.g. already delivered)
            if let freshQueue = try? await controller.apiClient.listQueuedMessages(chatId: chatId) {
                queuedMessages = freshQueue
            }
        }
    }

    // MARK: - Per-Chat Model Picker

    func selectModel(_ modelId: String) async {
        let previous = selectedModelId
        selectedModelId = modelId
        guard isExistingChat else { return }

        pendingModelOverride = modelId
        do {
            let response = try await controller.apiClient.setChatModel(id: chatId, modelId: modelId)
            selectedModelId = response.modelId
            pendingModelOverride = nil
            await controller.reloadFilteredChats()
        } catch {
            if pendingModelOverride == modelId {
                selectedModelId = previous
                pendingModelOverride = nil
            }
        }
    }

    /// Syncs chat title and metadata when a realtime `chat.updated` event arrives.
    func syncLiveMetadata() async {
        guard isExistingChat else { return }
        if let item = controller.cachedChatList.allItems.first(where: { $0.id == chatId }) {
            title = item.title
            if pendingModelOverride == nil, let serverModel = item.modelId {
                selectedModelId = serverModel
            }
            return
        }
        if let detail = try? await controller.apiClient.getChat(id: chatId) {
            title = detail.title
            if pendingModelOverride == nil {
                selectedModelId = detail.modelId
            }
        }
    }

    // MARK: - Stream Consumption (~30 fps Throttled Reducer)

    private func consumeStream(_ connection: RunStreamConnection, wasNewChat: Bool) async {
        var staging = streamingTurn ?? StreamingTurnState(
            runId: connection.metadata.effectiveRunId ?? activeRunId,
            runStatus: .running,
            speakingBotName: activeBot?.name,
            speakingBotAvatar: activeBot?.avatarEmoji
        )
        staging.queuedMessages = queuedMessages
        var lastCommitTime = DispatchTime.now().uptimeNanoseconds
        var hasUncommittedDelta = false
        var receivedAnyChunk = false

        do {
            for try await chunk in connection.chunks {
                if Task.isCancelled { return }
                receivedAnyChunk = true
                ChatStreamReducer.reduce(&staging, chunk: chunk)
                hasUncommittedDelta = true

                let shouldFlushImmediately: Bool
                switch chunk {
                case .finish, .error, .start, .toolInputAvailable, .toolOutputAvailable:
                    shouldFlushImmediately = true
                case .data(let type, _, _) where type == "data-run-status" || type == "data-queued-message" || type == "data-compaction" || type == "data-question" || type == "data-permission":
                    shouldFlushImmediately = true
                default:
                    let now = DispatchTime.now().uptimeNanoseconds
                    shouldFlushImmediately = (now - lastCommitTime) >= Self.frameIntervalNanoseconds
                }

                if shouldFlushImmediately {
                    commitStagingState(staging)
                    lastCommitTime = DispatchTime.now().uptimeNanoseconds
                    hasUncommittedDelta = false
                }
            }

            if hasUncommittedDelta {
                commitStagingState(staging)
            }
        } catch {
            if !Task.isCancelled {
                inlineError = error.localizedDescription
            }
        }

        if Task.isCancelled { return }

        isStreaming = false
        streamTask = nil

        if let errorText = staging.errorMessage {
            inlineError = errorText
        }

        // On [DONE], refetch GET /api/v1/chats/{id} to replace streamed turn with stored rows
        // carrying full metadata (toolCalls, usage, cost).
        if receivedAnyChunk || isExistingChat {
            await fetchStoredChat(keepStreamingErrorOnFailure: staging.errorMessage != nil)
        }

        if wasNewChat {
            scheduleTitleRefresh()
        } else if let serverURL = controller.activeSession?.serverURL {
            await controller.refreshAuthenticatedSession(for: serverURL)
        }
    }

    private func commitStagingState(_ staging: StreamingTurnState) {
        streamingTurn = staging
        if let runId = staging.runId {
            activeRunId = runId
        }
        queuedMessages = staging.queuedMessages
        if !staging.todos.isEmpty {
            todos = staging.todos
        }
    }

    // MARK: - Reload & Attach

    private func reloadChatAndAttachIfActive() async {
        isLoadingChat = storedMessages.isEmpty
        defer { isLoadingChat = false }

        await fetchStoredChat(keepStreamingErrorOnFailure: false)
        guard !isOffline else { return }

        // Probe GET /api/v1/chats/{id}/stream to attach if a run is active on the server
        streamTask?.cancel()
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let connection = try await self.controller.streamClient.attachStream(chatId: self.chatId)
                guard let attachedRunId = connection.metadata.effectiveRunId else {
                    // Empty [DONE] stream: no active run
                    return
                }
                self.activeRunId = attachedRunId
                self.isStreaming = true
                self.streamingTurn = StreamingTurnState(
                    runId: attachedRunId,
                    runStatus: .running,
                    speakingBotName: self.activeBot?.name,
                    speakingBotAvatar: self.activeBot?.avatarEmoji
                )
                await self.consumeStream(connection, wasNewChat: false)
            } catch {
                // Attach failure does not wipe stored messages
                self.isStreaming = false
            }
        }
    }

    private func fetchStoredChat(keepStreamingErrorOnFailure: Bool) async {
        do {
            let detail = try await controller.apiClient.getChat(id: chatId)
            isOffline = false
            isExistingChat = true
            title = detail.title
            isIncognito = detail.isIncognito
            if pendingModelOverride == nil {
                selectedModelId = detail.modelId
            }
            storedMessages = detail.messages
            queuedMessages = detail.queuedMessages
            todos = detail.todos
            pendingRequests = detail.pendingRequests
            if !keepStreamingErrorOnFailure {
                streamingTurn = nil
            } else if storedMessages.last?.role == .assistant {
                streamingTurn = nil
            }
            if let serverURL = controller.activeSession?.serverURL, !detail.isIncognito {
                _ = try? await controller.offlineCache.saveChatDetail(detail, for: serverURL)
            }
        } catch let error {
            if error.isOfflineError {
                isOffline = true
                await loadFromCacheIfAllowed()
            }
        }
    }

    private func loadFromCacheIfAllowed() async {
        guard !isIncognito, let serverURL = controller.activeSession?.serverURL else { return }
        if let cached = try? await controller.offlineCache.loadChatDetail(id: chatId, for: serverURL) {
            title = cached.title
            selectedModelId = cached.modelId
            storedMessages = cached.messages
            queuedMessages = cached.queuedMessages
            todos = cached.todos
            pendingRequests = cached.pendingRequests
        }
    }

    private func scheduleTitleRefresh() {
        titlePollTask?.cancel()
        titlePollTask = Task { @MainActor [weak self] in
            guard let self else { return }
            // Chat title generation runs in background queue shortly after the first turn finishes
            for delay in [1.5, 3.0] {
                try? await Task.sleep(for: .seconds(delay))
                if Task.isCancelled { return }
                if let detail = try? await self.controller.apiClient.getChat(id: self.chatId) {
                    self.title = detail.title
                    if let serverURL = self.controller.activeSession?.serverURL {
                        await self.controller.refreshAuthenticatedSession(for: serverURL)
                    }
                    if detail.title != Self.newChatPlaceholderTitle {
                        return
                    }
                }
            }
        }
    }

    private func recordOptimisticQueuedMessage(id: String, mode: QueueMode, parts: [MessagePart]) {
        guard !queuedMessages.contains(where: { $0.id == id }) else { return }
        queuedMessages.append(
            QueuedMessage(
                id: id,
                chatId: chatId,
                runId: activeRunId,
                mode: mode,
                parts: parts,
                createdAt: Date()
            )
        )
    }

    private func handleStreamError(_ error: KorgiAPIError, failedPrompt: String?) {
        isStreaming = false
        streamTask = nil
        if error.isOfflineError {
            isOffline = true
        }
        inlineError = localizedError(for: error)
        lastFailedPrompt = failedPrompt
        if streamingTurn?.combinedText.isEmpty == true {
            streamingTurn = nil
        }
    }

    private func localizedError(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            return body.message
        case .rateLimited:
            return NSLocalizedString("chat.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("chat.error.generic", comment: "")
        }
    }
}
