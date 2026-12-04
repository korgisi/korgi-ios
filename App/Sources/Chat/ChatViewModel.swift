import Foundation
import KorgiCore
import Observation
import UIKit

enum ChatScrollTarget: Equatable {
    case goalBanner(goalId: String?, status: String?)
    case pendingRequest(requestId: String?)
}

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
    private(set) var activeGoalId: String?
    private(set) var activeGoalStatus: String?
    var pendingScrollTarget: ChatScrollTarget?
    private(set) var highlightedRequestId: String?
    private(set) var isGoalBannerHighlighted: Bool = false

    // MARK: - Messages & Live Stream State

    private(set) var storedMessages: [ChatMessage] = []
    private(set) var streamingTurn: StreamingTurnState?
    private(set) var queuedMessages: [QueuedMessage] = []
    private(set) var todos: [TodoItem] = []
    private(set) var pendingRequests: [PendingRunRequest] = []
    private(set) var activeRunId: String?
    private(set) var isStreaming: Bool = false
    private(set) var isLoadingChat: Bool = false
    private(set) var hasLoadedChatFromServer: Bool = false
    private(set) var isOffline: Bool = false
    private(set) var inlineError: String?
    private(set) var toast: KorgiToast?
    private(set) var lastFailedPrompt: String?
    private var lastFailedFileParts: [MessagePart] = []

    // MARK: - Composer & Attachments

    var composerText: String = ""
    var queueMode: QueueMode = .steer
    private(set) var pendingAttachments: [PendingAttachment] = []
    var attachmentError: String?

    // MARK: - Computed Properties

    var hasMessages: Bool {
        !storedMessages.isEmpty || streamingTurn != nil
    }

    var hasUploadingAttachments: Bool {
        pendingAttachments.contains { $0.isUploading }
    }

    var uploadedAttachments: [UploadedFile] {
        pendingAttachments.compactMap(\.uploadedFile)
    }

    var remainingAttachmentSlots: Int {
        max(0, AttachmentPolicy.maxUploadFiles - pendingAttachments.count)
    }

    var canSendCurrentMessage: Bool {
        let hasText = !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUploadedFiles = !uploadedAttachments.isEmpty
        return !isOffline && !hasUploadingAttachments && (hasText || hasUploadedFiles)
    }

    /// Incognito can only be toggled before the first message of a new chat.
    var canToggleIncognito: Bool {
        !isExistingChat && !hasMessages && !isStreaming
    }

    var effectiveModelId: String? {
        selectedModelId ?? activeBot?.modelId ?? controller.effectiveDefaultModelId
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
    private var toastDismissTask: Task<Void, Never>?
    private var highlightClearTask: Task<Void, Never>?
    private var uploadTasks: [String: Task<Void, Never>] = [:]
    private var pendingModelOverride: String?
    private var pendingBookmarkMessageIds: Set<String> = []
    private var bookmarkMutationVersion: Int = 0
    private var streamAttachGeneration: Int = 0
    private var chatGeneration: Int = 0

    init(
        controller: AppSessionController,
        chatId: String? = nil,
        initialTitle: String? = nil,
        initialModelId: String? = nil,
        isIncognito: Bool = false,
        bot: BotSummary? = nil,
        initialDetail: ChatDetail? = nil,
        initialGoalStatus: String? = nil,
        initialGoalId: String? = nil,
        initialScrollTarget: ChatScrollTarget? = nil
    ) {
        self.controller = controller
        if let initialDetail {
            self.chatId = initialDetail.id
            self.isExistingChat = true
            self.title = initialDetail.title
            self.selectedModelId = initialDetail.modelId
            self.isIncognito = initialDetail.isIncognito
            self.activeBot = bot
            self.storedMessages = initialDetail.messages
            self.queuedMessages = initialDetail.queuedMessages
            self.todos = initialDetail.todos
            self.pendingRequests = initialDetail.pendingRequests
        } else {
            self.chatId = chatId ?? ClientIDGenerator.makeID()
            self.isExistingChat = chatId != nil
            self.title = initialTitle ?? Self.newChatPlaceholderTitle
            self.selectedModelId = initialModelId
            self.isIncognito = isIncognito
            self.activeBot = bot
        }
        self.activeGoalStatus = initialGoalStatus
        self.activeGoalId = initialGoalId
        self.pendingScrollTarget = initialScrollTarget
        self.isOffline = controller.isOffline
    }

    // MARK: - Lifecycle (Open / Foreground Reattach / Disappear)

    func openChat() async {
        guard isExistingChat else { return }
        syncGoalStatusFromController()
        await loadFromCacheIfAllowed()
        if !isIncognito {
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.controller.markNotificationsRead(forChatId: self.chatId)
            }
        }
        await reloadChatAndAttachIfActive()
    }

    /// Called when returning to foreground (`scenePhase == .active`) or after SSE reconnect.
    /// Drops partial in-memory stream state and replays from start via `GET /api/v1/chats/{id}/stream`.
    func handleForegroundResume() async {
        guard isExistingChat || hasMessages else { return }
        disconnectStream()
        streamingTurn = nil
        syncGoalStatusFromController()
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
        toastDismissTask?.cancel()
        highlightClearTask?.cancel()
        cancelAllPendingUploads()
        chatId = ClientIDGenerator.makeID()
        isExistingChat = false
        title = Self.newChatPlaceholderTitle
        self.isIncognito = isIncognito
        activeBot = bot
        selectedModelId = nil
        activeGoalId = nil
        activeGoalStatus = nil
        pendingScrollTarget = nil
        highlightedRequestId = nil
        isGoalBannerHighlighted = false
        storedMessages = []
        hasLoadedChatFromServer = false
        streamingTurn = nil
        queuedMessages = []
        todos = []
        pendingRequests = []
        activeRunId = nil
        inlineError = nil
        toast = nil
        lastFailedPrompt = nil
        lastFailedFileParts = []
        composerText = ""
        pendingAttachments = []
        attachmentError = nil
        pendingBookmarkMessageIds = []
        bookmarkMutationVersion += 1
        streamAttachGeneration += 1
        chatGeneration += 1
    }

    func applyScrollTarget(_ target: ChatScrollTarget) {
        switch target {
        case .goalBanner(let goalId, let status):
            if let goalId, !goalId.isEmpty {
                activeGoalId = goalId
            }
            if let status, !status.isEmpty {
                activeGoalStatus = status
            } else {
                syncGoalStatusFromController()
            }
            isGoalBannerHighlighted = true
            highlightedRequestId = nil
        case .pendingRequest(let requestId):
            highlightedRequestId = requestId
            isGoalBannerHighlighted = false
        }
        pendingScrollTarget = target

        highlightClearTask?.cancel()
        highlightClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard let self, !Task.isCancelled else { return }
            self.isGoalBannerHighlighted = false
            self.highlightedRequestId = nil
        }
    }

    func consumePendingScrollTarget() -> ChatScrollTarget? {
        guard let target = pendingScrollTarget else { return nil }
        pendingScrollTarget = nil
        return target
    }

    func applyGoalUpdated(_ signal: RealtimeGoalUpdatedSignal) {
        guard signal.chatId == chatId else { return }
        if let goalId = signal.goalId, !goalId.isEmpty {
            activeGoalId = goalId
        }
        if let status = signal.status, !status.isEmpty {
            activeGoalStatus = status
        } else {
            activeGoalStatus = nil
        }
    }

    func applyRunStatus(_ signal: RealtimeRunStatusSignal) async {
        guard signal.chatId == chatId else { return }
        switch signal.status {
        case .running:
            if !isStreaming {
                await attachIfActiveRun()
            }
        case .waitingInput, .completed, .failed, .aborted, .interrupted:
            if !isStreaming {
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
            }
        case .unknown:
            break
        }
    }

    func syncActiveBot(from bots: [BotSummary]) {
        guard let currentBotId = activeBot?.id else { return }
        if let updated = bots.first(where: { $0.id == currentBotId }) {
            activeBot = updated
        }
    }

    private func syncGoalStatusFromController() {
        if let live = controller.liveGoalStatusByChatId[chatId] {
            if let goalId = live.goalId {
                activeGoalId = goalId
            }
            if let status = live.status, !status.isEmpty {
                activeGoalStatus = status
                return
            }
        }
        if let item = controller.cachedChatList.allItems.first(where: { $0.id == chatId }) {
            let trimmed = item.activeGoalStatus?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let trimmed, !trimmed.isEmpty {
                activeGoalStatus = trimmed
            } else {
                activeGoalStatus = nil
                activeGoalId = nil
            }
        }
    }

    // MARK: - Message Bookmarking & Toasts

    func toggleBookmark(for message: ChatMessage) async {
        guard message.canBookmark(inIncognitoChat: isIncognito) else { return }
        guard !pendingBookmarkMessageIds.contains(message.id) else { return }
        guard !isOffline else {
            showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            return
        }
        guard let index = storedMessages.firstIndex(where: { $0.id == message.id }) else { return }

        let startGeneration = chatGeneration
        pendingBookmarkMessageIds.insert(message.id)
        defer {
            if chatGeneration == startGeneration {
                pendingBookmarkMessageIds.remove(message.id)
            }
        }

        let previousDate = storedMessages[index].bookmarkedAt
        let isAdding = previousDate == nil
        bookmarkMutationVersion += 1
        storedMessages[index] = storedMessages[index].withBookmarkedAt(isAdding ? Date() : nil)

        do {
            if isAdding {
                let response = try await controller.addBookmark(
                    messageId: message.id,
                    chatId: chatId,
                    chatTitle: title
                )
                guard chatGeneration == startGeneration else { return }
                bookmarkMutationVersion += 1
                if let currentIndex = storedMessages.firstIndex(where: { $0.id == message.id }) {
                    storedMessages[currentIndex] = storedMessages[currentIndex].withBookmarkedAt(response.bookmarkedAt)
                }
                showToast(
                    NSLocalizedString("chat.bookmark.added", comment: ""),
                    systemImage: "bookmark.fill"
                )
            } else {
                try await controller.removeBookmark(messageId: message.id)
                guard chatGeneration == startGeneration else { return }
                bookmarkMutationVersion += 1
                showToast(
                    NSLocalizedString("bookmarks.toast.removed", comment: ""),
                    systemImage: "bookmark.slash"
                )
            }
        } catch let error {
            guard chatGeneration == startGeneration else { return }
            bookmarkMutationVersion += 1
            if let currentIndex = storedMessages.firstIndex(where: { $0.id == message.id }) {
                storedMessages[currentIndex] = storedMessages[currentIndex].withBookmarkedAt(previousDate)
            }
            if error.isOfflineError {
                isOffline = true
                showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            } else if error.errorCode == .notFound {
                showToast(
                    NSLocalizedString("chat.bookmark.error.unavailable", comment: ""),
                    systemImage: "info.circle"
                )
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                showToast(
                    NSLocalizedString("chat.bookmark.error.failed", comment: ""),
                    systemImage: "exclamationmark.triangle"
                )
            }
        }
    }

    func applyBookmarkChange(_ signal: BookmarkChangedSignal) {
        guard let index = storedMessages.firstIndex(where: { $0.id == signal.messageId }) else { return }
        bookmarkMutationVersion += 1
        storedMessages[index] = storedMessages[index].withBookmarkedAt(signal.bookmarkedAt)
    }

    func showToast(_ message: String, systemImage: String? = nil) {
        toastDismissTask?.cancel()
        let next = KorgiToast(message: message, systemImage: systemImage)
        toast = next
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard let self, !Task.isCancelled else { return }
            if self.toast?.id == next.id {
                self.toast = nil
            }
        }
    }

    // MARK: - Attachments (Immediate Multipart Upload)

    func enqueuePreparedAttachments(_ results: [Result<PreparedAttachment, AttachmentValidationError>]) {
        guard !results.isEmpty else { return }
        var errors: [String] = []

        for result in results {
            switch result {
            case .failure(let error):
                errors.append(AttachmentPreprocessor.localizedMessage(for: error))

            case .success(let prepared):
                if pendingAttachments.count >= AttachmentPolicy.maxUploadFiles {
                    errors.append(
                        AttachmentPreprocessor.localizedMessage(
                            for: .tooManyFiles(maxCount: AttachmentPolicy.maxUploadFiles)
                        )
                    )
                    continue
                }

                let attachmentID = UUID().uuidString
                let thumb = prepared.thumbnailData.flatMap { UIImage(data: $0) }
                let item = PendingAttachment(
                    id: attachmentID,
                    filename: prepared.filename,
                    mediaType: prepared.mediaType,
                    sizeBytes: prepared.sizeBytes,
                    kind: prepared.kind,
                    thumbnail: thumb,
                    payload: prepared.payload,
                    state: .uploading(progress: 0.0)
                )
                pendingAttachments.append(item)
                startUpload(for: attachmentID, payload: prepared.payload)
            }
        }

        if !errors.isEmpty {
            attachmentError = errors.joined(separator: "\n")
        } else {
            attachmentError = nil
        }
    }

    func removePendingAttachment(id: String) {
        uploadTasks[id]?.cancel()
        uploadTasks.removeValue(forKey: id)
        pendingAttachments.removeAll { $0.id == id }
    }

    func retryPendingAttachment(id: String) {
        guard let idx = pendingAttachments.firstIndex(where: { $0.id == id }),
              let payload = pendingAttachments[idx].payload
        else {
            return
        }
        attachmentError = nil
        pendingAttachments[idx].state = .uploading(progress: 0.0)
        startUpload(for: id, payload: payload)
    }

    func dismissAttachmentError() {
        attachmentError = nil
    }

    private func cancelAllPendingUploads() {
        for task in uploadTasks.values {
            task.cancel()
        }
        uploadTasks.removeAll()
    }

    private func startUpload(for attachmentID: String, payload: FileUploadPayload) {
        uploadTasks[attachmentID]?.cancel()
        uploadTasks[attachmentID] = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let uploaded = try await self.controller.apiClient.uploadFiles([payload]) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.updateUploadProgress(id: attachmentID, progress: progress)
                    }
                }
                if Task.isCancelled { return }
                self.uploadTasks.removeValue(forKey: attachmentID)

                guard let first = uploaded.first else {
                    self.markUploadFailed(
                        id: attachmentID,
                        message: NSLocalizedString("chat.attachments.error.upload_failed", comment: "")
                    )
                    return
                }

                // Seed the fresh 1-hour signed URL in RAM only so the optimistic bubble renders immediately.
                if let signedURL = URL(string: first.url) {
                    await self.controller.signedURLCache.seed(key: first.key, url: signedURL)
                }

                if let idx = self.pendingAttachments.firstIndex(where: { $0.id == attachmentID }) {
                    self.pendingAttachments[idx].state = .uploaded(first)
                    self.pendingAttachments[idx].payload = nil
                }
            } catch let error as KorgiAPIError {
                if Task.isCancelled { return }
                self.uploadTasks.removeValue(forKey: attachmentID)
                if error.isOfflineError {
                    self.isOffline = true
                }
                self.markUploadFailed(id: attachmentID, message: self.localizedUploadError(for: error, filename: payload.filename))
            } catch {
                if Task.isCancelled { return }
                self.uploadTasks.removeValue(forKey: attachmentID)
                self.markUploadFailed(
                    id: attachmentID,
                    message: NSLocalizedString("chat.attachments.error.upload_failed", comment: "")
                )
            }
        }
    }

    private func updateUploadProgress(id: String, progress: Double) {
        guard let idx = pendingAttachments.firstIndex(where: { $0.id == id }),
              case .uploading = pendingAttachments[idx].state
        else {
            return
        }
        pendingAttachments[idx].state = .uploading(progress: progress)
    }

    private func markUploadFailed(id: String, message: String) {
        if let idx = pendingAttachments.firstIndex(where: { $0.id == id }) {
            pendingAttachments[idx].state = .failed(message)
        }
        attachmentError = message
    }

    private func localizedUploadError(for error: KorgiAPIError, filename: String) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .payloadTooLarge:
                let maxMB = AttachmentPolicy.maxAttachmentBytes / (1024 * 1024)
                return String(format: NSLocalizedString("chat.attachments.error.too_large", comment: ""), filename, maxMB)
            case .badRequest, .validationError:
                return body.message
            default:
                return NSLocalizedString("chat.attachments.error.upload_failed", comment: "")
            }
        case .rateLimited:
            return NSLocalizedString("chat.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("chat.attachments.error.upload_failed", comment: "")
        }
    }

    // MARK: - Send, Steer/Queue, Retry

    func sendCurrentMessage(mode overrideMode: QueueMode? = nil) async {
        guard canSendCurrentMessage else { return }
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        let uploadedFiles = uploadedAttachments
        guard !trimmed.isEmpty || !uploadedFiles.isEmpty else { return }

        if let overrideMode {
            queueMode = overrideMode
        }

        let fileParts: [MessagePart] = uploadedFiles.map { uploaded in
            .file(.uploadReference(
                key: uploaded.key,
                mediaType: uploaded.contentType,
                filename: uploaded.name
            ))
        }

        composerText = ""
        pendingAttachments.removeAll { $0.uploadedFile != nil }
        attachmentError = nil

        await sendPrompt(trimmed, fileParts: fileParts, mode: overrideMode ?? queueMode)
    }

    func sendSuggestion(_ prompt: String) async {
        guard !isOffline else { return }
        await sendPrompt(prompt)
    }

    func retryLastPrompt() async {
        guard !isOffline else { return }
        guard lastFailedPrompt != nil || !lastFailedFileParts.isEmpty else { return }
        let prompt = lastFailedPrompt ?? ""
        let files = lastFailedFileParts
        // Retry always generates a fresh message.id
        await sendPrompt(prompt, fileParts: files)
    }

    func sendPrompt(_ text: String, fileParts: [MessagePart] = [], mode: QueueMode? = nil) async {
        inlineError = nil
        lastFailedPrompt = nil
        lastFailedFileParts = []

        let resolvedMode = mode ?? queueMode
        let freshMessageId = ClientIDGenerator.makeID()
        var parts: [MessagePart] = []
        if !text.isEmpty {
            parts.append(.text(.init(text: text)))
        }
        parts.append(contentsOf: fileParts)
        guard !parts.isEmpty else { return }

        let uiMessage = UiMessage(id: freshMessageId, role: "user", parts: parts)
        let request = SendMessageRequest(
            message: uiMessage,
            modelId: selectedModelId ?? activeBot?.modelId ?? controller.preferredDefaultModelId,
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
            parts: parts,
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
        streamAttachGeneration += 1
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
                        parts: parts
                    )
                }
                await self.consumeStream(connection, wasNewChat: wasNewChat)
            } catch let error as KorgiAPIError {
                self.handleStreamError(error, failedPrompt: text, failedFileParts: fileParts)
            } catch {
                if !Task.isCancelled {
                    self.inlineError = error.localizedDescription
                    self.lastFailedPrompt = text
                    self.lastFailedFileParts = fileParts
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
        streamAttachGeneration += 1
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
            if let status = item.activeGoalStatus, !status.isEmpty {
                activeGoalStatus = status
            }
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
                case .data(let type, _, _) where type == "data-run-status" || type == "data-queued-message" || type == "data-compaction" || type == "data-question" || type == "data-permission" || type == "data-file":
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
        await attachIfActiveRun()
    }

    private func attachIfActiveRun() async {
        // Probe GET /api/v1/chats/{id}/stream to attach if a run is active on the server
        streamTask?.cancel()
        streamAttachGeneration += 1
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let connection = try await self.controller.streamClient.attachStream(chatId: self.chatId)
                guard !Task.isCancelled, let attachedRunId = connection.metadata.effectiveRunId else {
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
        for attempt in 0..<2 {
            let requestedChatId = chatId
            let startBookmarkVersion = bookmarkMutationVersion
            let startStreamGeneration = streamAttachGeneration
            do {
                let detail = try await controller.apiClient.getChat(id: requestedChatId)
                guard chatId == requestedChatId else { return }
                if bookmarkMutationVersion != startBookmarkVersion || !pendingBookmarkMessageIds.isEmpty {
                    // Discard stale fetch so an older snapshot cannot restore removed bookmarks
                    // or write stale bookmark state into offline cache.
                    if streamingTurn != nil && attempt == 0 && pendingBookmarkMessageIds.isEmpty {
                        continue
                    }
                    return
                }

                isOffline = false
                isExistingChat = true
                hasLoadedChatFromServer = true
                title = detail.title
                isIncognito = detail.isIncognito
                if pendingModelOverride == nil {
                    selectedModelId = detail.modelId
                }
                storedMessages = detail.messages
                queuedMessages = detail.queuedMessages
                todos = detail.todos
                pendingRequests = detail.pendingRequests
                let canClearStreamingTurn = streamAttachGeneration == startStreamGeneration && !isStreaming
                if canClearStreamingTurn {
                    if !keepStreamingErrorOnFailure {
                        streamingTurn = nil
                    } else if storedMessages.last?.role == .assistant {
                        streamingTurn = nil
                    }
                }
                if let serverURL = controller.activeSession?.serverURL, !detail.isIncognito {
                    _ = try? await controller.offlineCache.saveChatDetail(detail, for: serverURL)
                }
                return
            } catch let error {
                if error.isOfflineError {
                    isOffline = true
                    await loadFromCacheIfAllowed()
                }
                return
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

    private func handleStreamError(_ error: KorgiAPIError, failedPrompt: String?, failedFileParts: [MessagePart] = []) {
        isStreaming = false
        streamTask = nil
        if error.isOfflineError {
            isOffline = true
        }
        inlineError = localizedError(for: error)
        lastFailedPrompt = failedPrompt
        lastFailedFileParts = failedFileParts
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
