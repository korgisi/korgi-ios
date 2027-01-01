import Foundation
import KorgiCore
import Observation
import UIKit

enum ChatScrollTarget: Equatable {
    case goalBanner(goalId: String?, status: String?)
    case pendingRequest(requestId: String?)
    case message(messageId: String)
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
    var isIncognito: Bool {
        didSet {
            if isIncognito {
                goalModeEnabled = false
            }
        }
    }
    var selectedModelId: String?
    var activeBot: BotSummary?
    private(set) var activeBotId: String?
    var goalModeEnabled: Bool = false {
        didSet {
            if goalModeEnabled != oldValue, !isApplyingComposerRestoration {
                composerDraftVersion += 1
            }
        }
    }
    private(set) var activeGoal: GoalDetail?
    private(set) var activeGoalId: String?
    private(set) var activeGoalStatus: String?
    private(set) var isGoalActionInFlight: Bool = false
    private(set) var goalActionError: String?
    private(set) var dismissedTerminalGoalId: String?
    var pendingScrollTarget: ChatScrollTarget?
    private(set) var startedWithCustomScrollTarget: Bool = false
    private(set) var highlightedRequestId: String?
    private(set) var selectedDockedPermissionRequestId: String?
    private(set) var highlightedMessageId: String?
    private(set) var isGoalBannerHighlighted: Bool = false

    // MARK: - Messages & Live Stream State

    private struct StreamConsumptionResult {
        let receivedAnyChunk: Bool
        let transportError: String?
    }

    private(set) var storedMessages: [ChatMessage] = []
    private(set) var hasMoreMessages: Bool = false
    private(set) var nextMessageCursor: String?
    private(set) var isLoadingOlderMessages: Bool = false
    private(set) var olderMessagesError: String?
    private var loadOlderGeneration: Int = 0
    private var pendingUserMessageEntries: [PendingUserMessageEntry] = []
    var pendingUserMessages: [ChatMessage] {
        pendingUserMessageEntries.map(\.message)
    }
    private(set) var failedTurnErrorByRunId: [String: String] = [:]
    private(set) var streamingTurn: StreamingTurnState? {
        didSet {
            if streamingTurn == nil {
                suppressedStoredRunId = nil
            }
        }
    }
    private(set) var queuedMessages: [QueuedMessage] = []
    private(set) var pendingFollowUps: [PendingFollowUp] = []
    private var followUpMutationVersion: Int = 0
    private var pendingCancelledFollowUpIds: Set<String> = []
    private var confirmedCancelledFollowUpIds: Set<String> = []
    private(set) var todos: [TodoItem] = []
    private(set) var pendingRequests: [PendingRunRequest] = []
    private(set) var storedAnsweredRequests: [PendingRunRequest] = []
    private(set) var locallyAnsweredRequests: [PendingRunRequest] = []
    private(set) var questionDrafts: [String: QuestionAnswerDraft] = [:]
    private(set) var openUIDrafts: [String: OpenUIFormDraft] = [:]
    @ObservationIgnored private var seededOpenUIReferenceDates: [String: Date] = [:]
    private(set) var requestSubmissionStates: [String: PendingRequestSubmissionState] = [:]
    private(set) var activeRunId: String?
    private(set) var isStreaming: Bool = false
    private(set) var isBranching: Bool = false
    private(set) var isLoadingChat: Bool = false
    private(set) var hasLoadedChatFromServer: Bool = false
    private(set) var hasResolvedInitialMessages: Bool = true
    private(set) var isOffline: Bool = false
    private(set) var inlineError: String?
    private(set) var toast: KorgiToast?
    private var streamFailedPrompt: String?
    private var streamFailedFileParts: [MessagePart] = []
    private var streamFailedGoalMode: Bool = false
    private var streamFailedQuote: QuotedMessageReference?
    private var streamFailedUserMessageId: String?
    private var pendingFailedRunReconciliationId: String?
    var lastFailedPrompt: String? {
        if let streamFailedPrompt {
            return streamFailedPrompt
        }
        if streamFailedFileParts.isEmpty, let cancelled = cancelledSendRetry {
            return cancelled.prompt
        }
        return nil
    }
    private(set) var streamingTurnStartedAt: Date? {
        didSet {
            streamingThoughtDurationSeconds = nil
        }
    }
    private(set) var streamingThoughtDurationSeconds: Int?
    private(set) var thoughtDurationByRunId: [String: Int] = [:]
    private(set) var thoughtDurationByMessageId: [String: Int] = [:]

    // MARK: - Composer & Attachments

    var composerText: String = "" {
        didSet {
            if composerText != oldValue, !isApplyingComposerRestoration {
                composerDraftVersion += 1
            }
        }
    }
    var queueMode: QueueMode = .steer
    private(set) var pendingAttachments: [PendingAttachment] = [] {
        didSet {
            if !isApplyingComposerRestoration {
                composerDraftVersion += 1
            }
        }
    }
    var attachmentError: String?
    var replyingToMessage: QuotedMessageReference? {
        didSet {
            if replyingToMessage != oldValue, !isApplyingComposerRestoration {
                composerDraftVersion += 1
            }
        }
    }
    private(set) var composerFocusRequestId: Int = 0

    // MARK: - Computed Properties

    var hasMessages: Bool {
        !visibleStoredMessages.isEmpty || streamingTurn != nil
    }

    /// Stored messages filtered for rendering so an in-progress assistant message for the
    /// active streaming run (or an empty tool-only assistant stub waiting on user input)
    /// is never duplicated alongside the live streaming turn or pending request card.
    var visibleStoredMessages: [ChatMessage] {
        var activeStreamingRunIds: Set<String> = []
        let activeStreamingMessageId = streamingTurn?.messageId
        if let streamingTurn {
            if let runId = streamingTurn.runId, !runId.isEmpty {
                activeStreamingRunIds.insert(runId)
            }
            if let activeRunId, !activeRunId.isEmpty {
                activeStreamingRunIds.insert(activeRunId)
            }
            if let suppressedStoredRunId, !suppressedStoredRunId.isEmpty {
                activeStreamingRunIds.insert(suppressedStoredRunId)
            }
        }

        let currentWaitingRunId = hasActivePendingRequests ? waitingInputRunId : nil

        var visible = storedMessages.filter { message in
            guard message.role == .assistant else { return true }

            if streamingTurn != nil {
                if let activeStreamingMessageId, !activeStreamingMessageId.isEmpty,
                   message.id == activeStreamingMessageId
                {
                    return false
                }
                if let runId = message.runId, !runId.isEmpty,
                   activeStreamingRunIds.contains(runId)
                {
                    return false
                }
            }

            let hasVisibleContent = !message.plainTextContent
                .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !ChatFileAttachment.extract(from: message.parts).isEmpty
                || hasInlineArtifacts(in: message)

            if !hasVisibleContent {
                if message.isFailedAssistantTurn {
                    return true
                }
                if let currentWaitingRunId, message.runId == currentWaitingRunId {
                    return false
                }
                if message.metadata?["runStatus"]?.stringValue == "waiting_input" {
                    return false
                }
                let presentation = AssistantTurnPresentation.from(
                    message: message,
                    knownBots: controller.cachedBots
                )
                if !presentation.hasActivityDetails && message.metadata?["stopReason"]?.stringValue == nil {
                    return false
                }
            }

            return true
        }

        if !pendingUserMessageEntries.isEmpty {
            let storedIds = Set(storedMessages.map(\.id))
            var insertedCountByAnchor: [String: Int] = [:]
            for entry in pendingUserMessageEntries where !storedIds.contains(entry.message.id) {
                let anchorKey = entry.afterStoredMessageId ?? ""
                let offset = insertedCountByAnchor[anchorKey, default: 0]
                let insertionIndex: Int
                if let anchorId = entry.afterStoredMessageId {
                    if let visibleIdx = visible.firstIndex(where: { $0.id == anchorId }) {
                        insertionIndex = visibleIdx + 1 + offset
                    } else if let storedIdx = storedMessages.firstIndex(where: { $0.id == anchorId }) {
                        let visibleIdSet = Set(visible.map(\.id))
                        var fallbackAnchorIdx: Int?
                        for idx in stride(from: storedIdx - 1, through: 0, by: -1) {
                            let candidateId = storedMessages[idx].id
                            if visibleIdSet.contains(candidateId),
                               let visIdx = visible.firstIndex(where: { $0.id == candidateId })
                            {
                                fallbackAnchorIdx = visIdx
                                break
                            }
                        }
                        insertionIndex = (fallbackAnchorIdx.map { $0 + 1 } ?? 0) + offset
                    } else {
                        insertionIndex = visible.endIndex
                    }
                } else {
                    insertionIndex = offset
                }
                let clampedIndex = min(max(0, insertionIndex), visible.endIndex)
                visible.insert(entry.message, at: clampedIndex)
                insertedCountByAnchor[anchorKey] = offset + 1
            }
        }

        return visible
    }

    func shouldShowAssistantActions(for message: ChatMessage) -> Bool {
        guard message.role == .assistant else { return false }
        if hasActivePendingRequests, let waitingRunId = waitingInputRunId, message.runId == waitingRunId {
            return false
        }
        let hasVisibleContent = !message.plainTextContent
            .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !ChatFileAttachment.extract(from: message.parts).isEmpty
            || hasInlineArtifacts(in: message)
        return hasVisibleContent
    }

    private func hasInlineArtifacts(in message: ChatMessage) -> Bool {
        message.parts.contains { part in
            guard case .data(let dataPart) = part, dataPart.type == "data-artifact" else {
                return false
            }
            return InlineArtifactCardData.from(
                dataPartId: dataPart.id,
                data: dataPart.data,
                knownBots: controller.cachedBots
            ) != nil
        }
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

    var hasActiveOrWaitingGoal: Bool {
        if let activeGoal {
            return activeGoal.status.isActiveOrWaiting
        }
        if let raw = activeGoalStatus, !raw.isEmpty {
            return GoalStatus(rawValue: raw).isActiveOrWaiting
        }
        return false
    }

    /// Shows the one-tap Goal toggle when starting a new objective is valid (not incognito,
    /// not currently streaming, not waiting on a pending question/permission, and no goal is
    /// already active or waiting for input).
    var showsGoalModeToggle: Bool {
        !isIncognito && !isStreaming && waitingInputRunId == nil && !hasActiveOrWaitingGoal
    }

    /// Whether sending the current composer message will start a new Goal run.
    var isGoalModeActiveForSend: Bool {
        goalModeEnabled && showsGoalModeToggle
    }

    /// The goal to display in the pinned chat banner, hiding a terminal goal once dismissed.
    var visibleGoalBannerGoal: GoalDetail? {
        guard let activeGoal else { return nil }
        if activeGoal.status.isTerminal && dismissedTerminalGoalId == activeGoal.id {
            return nil
        }
        return activeGoal
    }

    var hasVisibleGoalBanner: Bool {
        if visibleGoalBannerGoal != nil {
            return true
        }
        guard activeGoal == nil else { return false }
        return !(activeGoalStatus?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    var goalTodoProgress: GoalTodoProgress {
        GoalTodoProgress.from(todos: todos)
    }

    /// Run-scoped todos displayed in the compact docked strip above the composer.
    ///
    /// - During a streaming run, only items emitted by the active run (`streamingTurn.hasReceivedTodos`)
    ///   are shown — stale persisted items from prior routine or failed runs never leak into a new turn.
    /// - While a run is paused in `waiting_input`, shows its todos with `.inProgress` demoted to
    ///   `.pending` since no tool is actively executing.
    /// - Once a run finishes, fails, or aborts (or when incognito / Goal banner is visible), returns
    ///   `[]` so the docked strip auto-dismisses cleanly; historical checklists remain viewable inside
    ///   each turn's Activity sheet.
    var dockedLiveTodos: [TodoItem] {
        guard !isIncognito, !hasVisibleGoalBanner else { return [] }
        if isStreaming {
            guard let turn = streamingTurn, turn.hasReceivedTodos, !turn.todos.isEmpty else {
                return []
            }
            return turn.todos
        }
        if waitingInputRunId != nil {
            if let turn = streamingTurn {
                guard turn.hasReceivedTodos, !turn.todos.isEmpty else { return [] }
                return Self.demoteInProgressTodos(turn.todos)
            }
            let hasUnfinished = todos.contains { item in
                item.status != .completed && item.status != .cancelled
            }
            guard hasUnfinished else { return [] }
            return Self.demoteInProgressTodos(todos)
        }
        return []
    }

    var showsDockedTodoStrip: Bool {
        !dockedLiveTodos.isEmpty
    }

    private static func demoteInProgressTodos(_ items: [TodoItem]) -> [TodoItem] {
        items.map { item in
            guard item.status == .inProgress else { return item }
            return TodoItem(
                id: item.id,
                content: item.content,
                status: .pending,
                priority: item.priority,
                position: item.position,
                createdAt: item.createdAt,
                updatedAt: item.updatedAt
            )
        }
    }

    var canSendCurrentMessage: Bool {
        let hasText = !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasUploadedFiles = !uploadedAttachments.isEmpty
        if isGoalModeActiveForSend {
            return !isOffline && !hasUploadingAttachments && hasText
        }
        return !isOffline && !hasUploadingAttachments && (hasText || hasUploadedFiles)
    }

    /// Incognito can only be toggled before the first message of a new regular chat.
    var canToggleIncognito: Bool {
        !isExistingChat && activeBotId == nil && activeBot == nil && !hasMessages && !isStreaming
    }

    var effectiveModelId: String? {
        if let selectedModelId {
            return selectedModelId
        }
        if let activeBot {
            return activeBot.defaultModelId ?? controller.models?.defaultModel
        }
        if activeBotId != nil {
            return controller.models?.defaultModel
        }
        return controller.effectiveDefaultModelId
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
        if let pending = pendingRequests.first(where: { $0.status == .pending }) {
            return pending.runId
        }
        if let streamingTurn, streamingTurn.runStatus == .waitingInput {
            return streamingTurn.runId ?? activeRunId
        }
        return nil
    }

    var hasActivePendingRequests: Bool {
        pendingRequests.contains { $0.status == .pending }
    }

    /// Pending requests plus answered requests kept visible while sibling requests on the same
    /// waiting run remain pending (including stored answers whose `waiting_input` assistant row is
    /// hidden, deduplicated against any cards already attached to visible messages).
    var displayPendingRequests: [PendingRunRequest] {
        var byId: [String: PendingRunRequest] = [:]
        if !isStreaming && hasActivePendingRequests {
            let activeWaitingRunIds = Set(
                pendingRequests.lazy.filter { $0.status == .pending }.map(\.runId)
            )
            let visibleAttachedIds = Set(
                visibleStoredMessages.flatMap { answeredOpenUIRequests(for: $0).map(\.id) }
            )
            for request in storedAnsweredRequests
                where activeWaitingRunIds.contains(request.runId) && !visibleAttachedIds.contains(request.id)
            {
                byId[request.id] = request
            }
            for request in locallyAnsweredRequests where !visibleAttachedIds.contains(request.id) {
                byId[request.id] = request
            }
        }
        for request in pendingRequests where request.status == .pending {
            if requestSubmissionStates[request.id]?.answeredRecord == nil {
                byId[request.id] = request
            }
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id < rhs.id
        }
    }

    func isDisplayRequestAnswered(_ request: PendingRunRequest) -> Bool {
        request.status == .answered || requestSubmissionStates[request.id]?.answeredRecord != nil
    }

    /// Answered requests kept visible while sibling requests on the same run are still waiting;
    /// hidden once no pending requests remain or the resumed turn is streaming.
    var answeredDisplayRequests: [PendingRunRequest] {
        guard !isStreaming, hasActivePendingRequests else { return [] }
        return displayPendingRequests.filter { isDisplayRequestAnswered($0) }
    }

    /// Active pending requests displayed below the current streaming turn for immediate interaction.
    var activeDisplayPendingRequests: [PendingRunRequest] {
        displayPendingRequests.filter { !isDisplayRequestAnswered($0) }
    }

    /// Active non-permission pending requests (`question` / interactive UI) shown inline in the transcript.
    var activeInlinePendingRequests: [PendingRunRequest] {
        activeDisplayPendingRequests.filter { $0.kind != .permission }
    }

    /// Active `permission` requests docked above the chat composer for thumb-reachable approval.
    var activeDockedPermissionRequests: [PendingRunRequest] {
        activeDisplayPendingRequests.filter { $0.kind == .permission }
    }

    var currentDockedPermissionIndex: Int {
        let requests = activeDockedPermissionRequests
        if let selectedId = selectedDockedPermissionRequestId,
           let index = requests.firstIndex(where: { $0.id == selectedId })
        {
            return index
        }
        return 0
    }

    var currentDockedPermissionRequest: PendingRunRequest? {
        let requests = activeDockedPermissionRequests
        guard !requests.isEmpty else { return nil }
        return requests[currentDockedPermissionIndex]
    }

    var showsDockedPermissionCard: Bool {
        !activeDockedPermissionRequests.isEmpty
    }

    func selectDockedPermissionRequest(_ requestId: String) {
        selectedDockedPermissionRequestId = requestId
    }

    /// Answered interactive `openui-lang` requests tied to a stored assistant turn (rendered
    /// inline with that turn after reload/relaunch).
    func answeredOpenUIRequests(for message: ChatMessage) -> [PendingRunRequest] {
        guard message.role == .assistant else { return [] }
        let toolCallIds: Set<String> = {
            guard let calls = message.metadata?["toolCalls"]?.arrayValue else { return [] }
            return Set(calls.compactMap { $0["toolCallId"]?.stringValue }.filter { !$0.isEmpty })
        }()
        let matchedToolCallIdsInRun: Set<String> = {
            guard let runId = message.runId, !runId.isEmpty else { return [] }
            return Set(
                visibleStoredMessages
                    .filter { $0.role == .assistant && $0.runId == runId }
                    .flatMap { msg in
                        (msg.metadata?["toolCalls"]?.arrayValue ?? [])
                            .compactMap { $0["toolCallId"]?.stringValue }
                            .filter { !$0.isEmpty }
                    }
            )
        }()
        let isFirstAssistantForRun: Bool = {
            guard let runId = message.runId, !runId.isEmpty else { return false }
            return visibleStoredMessages.first(where: { $0.role == .assistant && $0.runId == runId })?.id == message.id
        }()

        var combined: [String: PendingRunRequest] = [:]
        for req in storedAnsweredRequests where req.openUISource != nil {
            combined[req.id] = req
        }
        if !isStreaming {
            for req in locallyAnsweredRequests where req.openUISource != nil && combined[req.id] == nil {
                combined[req.id] = req
            }
        }
        let candidates = combined.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }

        return candidates.filter { req in
            if let callId = req.toolCallId, !callId.isEmpty, matchedToolCallIdsInRun.contains(callId) {
                return toolCallIds.contains(callId)
            }
            if isFirstAssistantForRun, let runId = message.runId, !runId.isEmpty {
                return req.runId == runId
            }
            return false
        }
    }

    /// Answered interactive `openui-lang` requests belonging to the currently streaming resumed turn
    /// so the user's submitted form stays visible without blinking before `GET /chats/{id}` settles.
    var streamingAnsweredOpenUIRequests: [PendingRunRequest] {
        guard let turn = streamingTurn,
              let runId = turn.runId ?? activeRunId,
              !runId.isEmpty
        else {
            return []
        }
        var byId: [String: PendingRunRequest] = [:]
        for req in storedAnsweredRequests where req.runId == runId && req.openUISource != nil {
            byId[req.id] = req
        }
        for req in locallyAnsweredRequests where req.runId == runId && req.openUISource != nil {
            byId[req.id] = req
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }

    /// Accepted `openui-lang` answers (from either server-stored `answeredRequests` or in-memory
    /// receipts) that have not attached to a visible stored assistant turn or streaming turn.
    var unattachedAnsweredOpenUIRequests: [PendingRunRequest] {
        guard streamingTurn == nil, !hasActivePendingRequests else { return [] }
        let attachedIds = Set(
            visibleStoredMessages.flatMap { answeredOpenUIRequests(for: $0).map(\.id) }
        )
        var byId: [String: PendingRunRequest] = [:]
        for req in storedAnsweredRequests where req.openUISource != nil && !attachedIds.contains(req.id) {
            byId[req.id] = req
        }
        for req in locallyAnsweredRequests
            where req.openUISource != nil && !attachedIds.contains(req.id) && byId[req.id] == nil
        {
            byId[req.id] = req
        }
        return byId.values.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.id < rhs.id
        }
    }

    /// All request IDs currently rendered as anchors in `ChatScreenView` (pending, streaming, or restored).
    var renderedRequestCardIds: Set<String> {
        let dockedIds = Set(activeDockedPermissionRequests.map(\.id))
        var ids = Set(displayPendingRequests.map(\.id)).subtracting(dockedIds)
        ids.formUnion(streamingAnsweredOpenUIRequests.map(\.id))
        ids.formUnion(unattachedAnsweredOpenUIRequests.map(\.id))
        for msg in visibleStoredMessages {
            for req in answeredOpenUIRequests(for: msg) {
                ids.insert(req.id)
            }
        }
        return ids
    }

    var lastAssistantMessageId: String? {
        storedMessages.last(where: { $0.role == .assistant })?.id
    }

    func canRetry(message: ChatMessage) -> Bool {
        guard !isStreaming,
              waitingInputRunId == nil,
              message.role == .assistant,
              message.id == lastAssistantMessageId
        else {
            return false
        }
        return precedingUserMessage(before: message.id) != nil
    }

    func canBranch(message: ChatMessage) -> Bool {
        !isIncognito && isExistingChat && message.role == .assistant && !message.isSyntheticFailedTurn
    }

    func failedTurnErrorText(for message: ChatMessage) -> String? {
        guard message.isFailedAssistantTurn else { return nil }
        if let runId = message.runId, let text = failedTurnErrorByRunId[runId], !text.isEmpty {
            return text
        }
        return NSLocalizedString("chat.error.generic", comment: "")
    }

    func canInspectRun(for message: ChatMessage) -> Bool {
        guard message.role == .assistant,
              let runId = message.runId?.trimmingCharacters(in: .whitespacesAndNewlines),
              !runId.isEmpty
        else {
            return false
        }
        return true
    }

    func thoughtDurationSeconds(for message: ChatMessage) -> Int? {
        if let seconds = thoughtDurationByMessageId[message.id] {
            return seconds
        }
        if let runId = message.runId, let seconds = thoughtDurationByRunId[runId] {
            return seconds
        }
        return nil
    }

    var currentStreamingElapsedSeconds: Int? {
        guard let startedAt = streamingTurnStartedAt else { return nil }
        return max(1, Int(Date().timeIntervalSince(startedAt).rounded()))
    }

    var activeStreamTaskForTesting: Task<Void, Never>? {
        streamTask
    }

    func waitForActiveStream() async {
        await streamTask?.value
    }

    // MARK: - Dependencies & Stream Lifecycle

    private struct AnsweredQuestionRollbackEntry {
        let requestId: String
        let previousSubmissionState: PendingRequestSubmissionState?
        let previousLocallyAnsweredEntry: PendingRunRequest?
    }

    private struct UnacceptedSendRollback {
        let id: UUID
        let chatGeneration: Int
        let sessionGeneration: Int
        let chatId: String
        let messageId: String
        let expectedRunId: String
        let text: String
        let fileParts: [MessagePart]
        let shouldStartGoal: Bool
        let clearedGoalModeOnSend: Bool
        let consumedAttachments: [PendingAttachment]
        let consumedQuote: QuotedMessageReference?
        let originatedFromComposer: Bool
        let insertedOptimisticChat: Bool
        let wasAnsweringWaitingRun: Bool
        let previousWaitingRunId: String?
        let answeredQuestions: [AnsweredQuestionRollbackEntry]
    }

    private struct CancelledRestoredSend {
        let messageId: String
        let text: String
        let attachmentIds: Set<String>
        let restoredGoalMode: Bool
        let restoredQuote: QuotedMessageReference?
        let restoredAtDraftVersion: Int
    }

    private struct CancelledSendRetryState {
        let messageId: String
        let prompt: String
        let fileParts: [MessagePart]
        let goalMode: Bool
        let quote: QuotedMessageReference?
        let errorMessage: String
    }

    private enum CancelledSendRecoveryMode {
        case restoreComposerOrRecordRetry
        case preserveSeparatelyFromSuccessorSend
        case discardLocal
    }

    private enum UnacceptedSendFailureOutcome {
        case cancelled(mode: CancelledSendRecoveryMode)
        case korgiError(KorgiAPIError)
        case unknownError(Error)
    }

    private let controller: AppSessionController
    private var streamTask: Task<Void, Never>?
    private var goalAttachTask: Task<Void, Never>?
    private var goalTranscriptTask: Task<Void, Never>?
    private var goalMetadataTask: Task<Void, Never>?
    private var titlePollTask: Task<Void, Never>?
    private var toastDismissTask: Task<Void, Never>?
    private var highlightClearTask: Task<Void, Never>?
    private var uploadTasks: [String: Task<Void, Never>] = [:]
    private var pendingModelOverride: String?
    private var pendingBookmarkMessageIds: Set<String> = []
    private var speculativeRowOwnerByRequestId: [String: UUID] = [:]
    private var requestSubmissionOwnerByRequestId: [String: UUID] = [:]
    private var activeUnacceptedSend: UnacceptedSendRollback?
    private var lastCancelledRestoredSend: CancelledRestoredSend?
    private var cancelledSendRetry: CancelledSendRetryState?
    private var pendingTerminalGoalHydrationId: String?
    private var isApplyingComposerRestoration: Bool = false
    private var composerDraftVersion: Int = 0
    private var bookmarkMutationVersion: Int = 0
    private var requestMutationVersion: Int = 0
    private var goalMutationVersion: Int = 0
    private var sendOwnershipGeneration: Int = 0
    private var streamAttachGeneration: Int = 0
    private var chatGeneration: Int = 0
    private var suppressedStoredRunId: String?

    init(
        controller: AppSessionController,
        chatId: String? = nil,
        initialTitle: String? = nil,
        initialModelId: String? = nil,
        isIncognito: Bool = false,
        botId: String? = nil,
        bot: BotSummary? = nil,
        initialDetail: ChatDetail? = nil,
        initialGoalDetail: GoalDetail? = nil,
        initialGoalStatus: String? = nil,
        initialGoalId: String? = nil,
        initialScrollTarget: ChatScrollTarget? = nil
    ) {
        self.controller = controller
        let resolvedInitialDetail: ChatDetail? = initialDetail ?? (
            (!isIncognito ? chatId.flatMap { controller.seedableChatDetail(for: $0) } : nil)
        )
        if let resolvedInitialDetail {
            self.chatId = resolvedInitialDetail.id
            self.isExistingChat = true
            if let initialTitle,
               !initialTitle.isEmpty,
               resolvedInitialDetail.title == Self.newChatPlaceholderTitle
            {
                self.title = initialTitle
            } else {
                self.title = resolvedInitialDetail.title
            }
            self.selectedModelId = resolvedInitialDetail.modelId
            self.isIncognito = resolvedInitialDetail.isIncognito
            self.activeBotId = resolvedInitialDetail.botId ?? botId ?? bot?.id
            self.activeBot = bot ?? self.activeBotId.flatMap { id in
                controller.cachedBots.first { $0.id == id }
            }
            self.storedMessages = resolvedInitialDetail.messages
            self.hasMoreMessages = resolvedInitialDetail.hasMoreMessages && resolvedInitialDetail.nextCursor != nil
            self.nextMessageCursor = self.hasMoreMessages ? resolvedInitialDetail.nextCursor : nil
            self.queuedMessages = resolvedInitialDetail.queuedMessages
            self.pendingFollowUps = resolvedInitialDetail.pendingFollowUps
            self.todos = resolvedInitialDetail.todos
            self.pendingRequests = resolvedInitialDetail.pendingRequests
            self.storedAnsweredRequests = resolvedInitialDetail.answeredRequests
            self.activeGoal = resolvedInitialDetail.activeGoal ?? initialGoalDetail
            self.hasResolvedInitialMessages = true
            self.reconcilePendingRequestStates(with: resolvedInitialDetail.pendingRequests)
        } else {
            self.chatId = chatId ?? ClientIDGenerator.makeID()
            self.isExistingChat = chatId != nil
            self.hasResolvedInitialMessages = (chatId == nil)
            self.title = initialTitle ?? Self.newChatPlaceholderTitle
            self.selectedModelId = initialModelId
            self.isIncognito = isIncognito
            self.activeBotId = botId ?? bot?.id
            self.activeBot = bot ?? self.activeBotId.flatMap { id in
                controller.cachedBots.first { $0.id == id }
            }
            self.activeGoal = initialGoalDetail
        }
        let storedIds = Set(self.storedMessages.map(\.id))
        let retainedPending = controller.pendingUserMessages(for: self.chatId).filter {
            !storedIds.contains($0.message.id)
        }
        self.pendingUserMessageEntries = retainedPending
        if !retainedPending.isEmpty {
            self.hasResolvedInitialMessages = true
        }
        if let runningRunId = controller.chatTruthStore.runningRunId(for: self.chatId) {
            self.activeRunId = runningRunId
            self.suppressedStoredRunId = runningRunId
            self.streamingTurnStartedAt = controller.chatTruthStore.runStatesByChatId[self.chatId]?.startedAt
            self.streamingTurn = StreamingTurnState(runId: runningRunId, runStatus: .running)
            self.isStreaming = true
        }
        self.activeGoalId = self.activeGoal?.id ?? initialGoalId
        self.activeGoalStatus = self.activeGoal?.status.rawValue ?? initialGoalStatus
        self.pendingScrollTarget = initialScrollTarget
        self.startedWithCustomScrollTarget = (initialScrollTarget != nil)
        self.isOffline = controller.isOffline
    }

    // MARK: - Lifecycle (Open / Foreground Reattach / Disappear)

    func openChat() async {
        guard isExistingChat else {
            hasResolvedInitialMessages = true
            return
        }
        let openingChatId = chatId
        let startGeneration = chatGeneration
        syncGoalStatusFromController()
        if storedMessages.isEmpty {
            if controller.isChatDetailStale(for: openingChatId) && !controller.isOffline {
                if let prefetched = await controller.awaitInFlightPrefetchIfAny(for: openingChatId) {
                    guard !Task.isCancelled,
                          chatId == openingChatId,
                          chatGeneration == startGeneration
                    else {
                        return
                    }
                    applyConfirmedDetailSnapshot(prefetched)
                }
            } else {
                await loadFromCacheIfAllowed()
                guard !Task.isCancelled,
                      chatId == openingChatId,
                      chatGeneration == startGeneration
                else {
                    return
                }
            }
        }
        if !storedMessages.isEmpty || !pendingUserMessageEntries.isEmpty {
            hasResolvedInitialMessages = true
        }
        if !isIncognito {
            Task { @MainActor [weak self] in
                guard let self,
                      !Task.isCancelled,
                      self.chatId == openingChatId,
                      self.chatGeneration == startGeneration
                else {
                    return
                }
                await self.controller.markNotificationsRead(forChatId: openingChatId)
            }
        }
        await reloadChatAndAttachIfActive()
        hasResolvedInitialMessages = true
    }

    /// Loads the next older page of messages strictly before `nextMessageCursor` and prepends
    /// them to `storedMessages`. Returns `true` if a page was fetched and applied.
    @discardableResult
    func loadOlderMessages() async -> Bool {
        guard isExistingChat,
              !isOffline,
              !isLoadingOlderMessages,
              hasMoreMessages,
              let cursor = nextMessageCursor,
              !cursor.isEmpty
        else {
            return false
        }

        let requestedChatId = chatId
        let startSessionGeneration = controller.currentAuthSessionGeneration
        let startChatGeneration = chatGeneration
        let startLoadOlderGeneration = loadOlderGeneration

        isLoadingOlderMessages = true
        olderMessagesError = nil
        defer {
            if chatId == requestedChatId && loadOlderGeneration == startLoadOlderGeneration {
                isLoadingOlderMessages = false
            }
        }

        do {
            let page = try await controller.apiClient.listChatMessages(
                chatId: requestedChatId,
                before: cursor
            )
            guard !Task.isCancelled,
                  controller.currentAuthSessionGeneration == startSessionGeneration,
                  chatId == requestedChatId,
                  chatGeneration == startChatGeneration,
                  loadOlderGeneration == startLoadOlderGeneration,
                  nextMessageCursor == cursor
            else {
                // A refresh replaced the transcript (and its paging boundary) while this
                // request was in flight; prepending would leave an unreachable gap.
                return false
            }

            let merged = ChatMessagePagination.prependOlderPage(
                existing: storedMessages,
                olderPage: page
            )
            storedMessages = merged.messages
            hasMoreMessages = merged.hasMore
            nextMessageCursor = merged.nextCursor
            return true
        } catch let error {
            guard !Task.isCancelled,
                  controller.currentAuthSessionGeneration == startSessionGeneration,
                  chatId == requestedChatId,
                  chatGeneration == startChatGeneration,
                  loadOlderGeneration == startLoadOlderGeneration
            else {
                return false
            }
            if error.isOfflineError {
                isOffline = true
            }
            olderMessagesError = NSLocalizedString("chat.pagination.load_error", comment: "")
            return false
        }
    }

    /// Pages backward until `messageId` is present in `visibleStoredMessages`, `hasMoreMessages`
    /// is exhausted, or `maxPages` have been fetched (used when jumping to an older bookmark).
    func loadOlderMessagesUntil(messageId: String, maxPages: Int = 10) async {
        var loadedPages = 0
        while hasMoreMessages,
              !isOffline,
              loadedPages < maxPages,
              !visibleStoredMessages.contains(where: { $0.id == messageId })
        {
            let loaded = await loadOlderMessages()
            if !loaded {
                break
            }
            loadedPages += 1
        }
    }

    /// Called when returning to foreground (`scenePhase == .active`) or after SSE reconnect.
    /// Drops partial in-memory stream state and replays from start via `GET /api/v1/chats/{id}/stream`.
    func handleForegroundResume() async {
        guard isExistingChat || hasMessages else { return }
        inlineError = nil
        disconnectStream()
        streamingTurn = nil
        syncGoalStatusFromController()
        await reloadChatAndAttachIfActive(retryTransientOfflineOnce: true)
    }

    /// Cancels only the local SSE task when leaving the screen or backgrounding. Never stops the server run.
    func disconnectStream() {
        streamTask?.cancel()
        streamTask = nil
        goalAttachTask?.cancel()
        goalAttachTask = nil
        goalTranscriptTask?.cancel()
        goalTranscriptTask = nil
        goalMetadataTask?.cancel()
        goalMetadataTask = nil
        streamAttachGeneration += 1
        isStreaming = false
    }

    func resetForNewChat(bot: BotSummary? = nil, isIncognito: Bool = false) {
        disconnectStream()
        settleSupersededUnacceptedSendIfAny(mode: .discardLocal)
        titlePollTask?.cancel()
        toastDismissTask?.cancel()
        highlightClearTask?.cancel()
        cancelAllPendingUploads()
        chatId = ClientIDGenerator.makeID()
        isExistingChat = false
        title = Self.newChatPlaceholderTitle
        self.isIncognito = isIncognito
        activeBot = bot
        activeBotId = bot?.id
        selectedModelId = nil
        goalModeEnabled = false
        activeGoal = nil
        activeGoalId = nil
        activeGoalStatus = nil
        isGoalActionInFlight = false
        goalActionError = nil
        dismissedTerminalGoalId = nil
        pendingScrollTarget = nil
        startedWithCustomScrollTarget = false
        highlightedRequestId = nil
        selectedDockedPermissionRequestId = nil
        highlightedMessageId = nil
        isGoalBannerHighlighted = false
        storedMessages = []
        hasMoreMessages = false
        nextMessageCursor = nil
        isLoadingOlderMessages = false
        olderMessagesError = nil
        loadOlderGeneration += 1
        pendingUserMessageEntries = []
        failedTurnErrorByRunId = [:]
        hasLoadedChatFromServer = false
        hasResolvedInitialMessages = true
        streamingTurn = nil
        queuedMessages = []
        pendingFollowUps = []
        pendingCancelledFollowUpIds.removeAll()
        confirmedCancelledFollowUpIds.removeAll()
        followUpMutationVersion += 1
        todos = []
        pendingRequests = []
        storedAnsweredRequests = []
        locallyAnsweredRequests = []
        questionDrafts = [:]
        openUIDrafts = [:]
        seededOpenUIReferenceDates = [:]
        requestSubmissionStates = [:]
        speculativeRowOwnerByRequestId = [:]
        requestSubmissionOwnerByRequestId = [:]
        activeUnacceptedSend = nil
        lastCancelledRestoredSend = nil
        cancelledSendRetry = nil
        pendingTerminalGoalHydrationId = nil
        activeRunId = nil
        inlineError = nil
        toast = nil
        streamFailedPrompt = nil
        streamFailedFileParts = []
        streamFailedGoalMode = false
        streamFailedQuote = nil
        streamFailedUserMessageId = nil
        pendingFailedRunReconciliationId = nil
        isBranching = false
        streamingTurnStartedAt = nil
        thoughtDurationByRunId = [:]
        thoughtDurationByMessageId = [:]
        composerText = ""
        pendingAttachments = []
        attachmentError = nil
        replyingToMessage = nil
        pendingBookmarkMessageIds = []
        bookmarkMutationVersion += 1
        requestMutationVersion += 1
        goalMutationVersion += 1
        sendOwnershipGeneration += 1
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
            highlightedMessageId = nil
        case .pendingRequest(let requestId):
            highlightedRequestId = requestId
            highlightedMessageId = nil
            isGoalBannerHighlighted = false
        case .message(let messageId):
            highlightedMessageId = messageId
            highlightedRequestId = nil
            isGoalBannerHighlighted = false
        }
        pendingScrollTarget = target
        restartHighlightClearTimer()
    }

    func highlightPendingRequest(_ requestId: String) {
        highlightedRequestId = requestId
        highlightedMessageId = nil
        isGoalBannerHighlighted = false
        restartHighlightClearTimer()
    }

    func highlightMessage(_ messageId: String) {
        highlightedMessageId = messageId
        highlightedRequestId = nil
        isGoalBannerHighlighted = false
        restartHighlightClearTimer()
    }

    func restartHighlightClearTimer() {
        highlightClearTask?.cancel()
        highlightClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(3.0))
            guard let self, !Task.isCancelled else { return }
            self.isGoalBannerHighlighted = false
            self.highlightedRequestId = nil
            self.highlightedMessageId = nil
        }
    }

    func consumePendingScrollTarget() -> ChatScrollTarget? {
        guard let target = pendingScrollTarget else { return nil }
        pendingScrollTarget = nil
        return target
    }

    func applyGoalUpdated(_ signal: RealtimeGoalUpdatedSignal) {
        guard signal.chatId == chatId else { return }
        let expectedGeneration = chatGeneration
        let expectedChatId = chatId
        if let goal = signal.goal {
            let previousStatus = activeGoal?.status
            let shouldAttachNextSegment = goal.status == .active && !isStreaming && isExistingChat
            let shouldRefreshCompletedTurn = previousStatus?.isActiveOrWaiting == true
                && !goal.status.isActiveOrWaiting
                && !isStreaming
                && isExistingChat
            applyLiveGoalDetail(goal)
            if shouldAttachNextSegment {
                goalAttachTask?.cancel()
                goalAttachTask = Task { @MainActor [weak self] in
                    guard let self,
                          !Task.isCancelled,
                          self.chatGeneration == expectedGeneration,
                          self.chatId == expectedChatId
                    else {
                        return
                    }
                    await self.attachIfActiveRun()
                }
            } else if shouldRefreshCompletedTurn {
                goalTranscriptTask?.cancel()
                goalTranscriptTask = Task { @MainActor [weak self] in
                    guard let self,
                          !Task.isCancelled,
                          self.chatGeneration == expectedGeneration,
                          self.chatId == expectedChatId
                    else {
                        return
                    }
                    await self.fetchStoredChat(keepStreamingErrorOnFailure: false)
                }
            }
            return
        }

        goalMutationVersion += 1
        if let goalId = signal.goalId, !goalId.isEmpty {
            if pendingTerminalGoalHydrationId != nil, pendingTerminalGoalHydrationId != goalId {
                pendingTerminalGoalHydrationId = nil
            }
            activeGoalId = goalId
        }
        if let status = signal.status, !status.isEmpty {
            activeGoalStatus = status
        } else if activeGoal?.status.isTerminal != true {
            activeGoalStatus = nil
            activeGoal = nil
        }

        if let goalId = signal.goalId, !goalId.isEmpty {
            goalMetadataTask?.cancel()
            goalMetadataTask = Task { @MainActor [weak self] in
                guard let self,
                      !Task.isCancelled,
                      self.chatGeneration == expectedGeneration,
                      self.chatId == expectedChatId
                else {
                    return
                }
                await self.refreshGoalDetail(id: goalId)
            }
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
            if isStreaming {
                guard signal.source == .serverReconcile,
                      activeRunId == nil || activeRunId == signal.runId
                else {
                    return
                }
                disconnectStream()
                streamingTurn = nil
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
                if signal.status == .interrupted && isOffline && inlineError == nil {
                    inlineError = NSLocalizedString("offline.banner", comment: "")
                }
            } else {
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
            }
        case .unknown:
            break
        }
    }

    func syncActiveBot(from bots: [BotSummary]) {
        guard let currentBotId = activeBotId ?? activeBot?.id else { return }
        if let updated = bots.first(where: { $0.id == currentBotId }) {
            let previousDefaultModel = activeBot?.defaultModelId
            activeBotId = updated.id
            activeBot = updated
            title = updated.name
            if previousDefaultModel != updated.defaultModelId && pendingModelOverride == nil {
                selectedModelId = nil
            }
        } else if controller.confirmedDeletedBotIds.contains(currentBotId) {
            // Bot was confirmed deleted (locally or via server sync); reset to a fresh regular chat.
            resetForNewChat()
        }
    }

    func applyConversationReset(bot: BotSummary) {
        let matchesChat = bot.chatId.map { $0 == chatId } ?? false
        guard matchesChat || activeBotId == bot.id else { return }
        disconnectStream()
        settleSupersededUnacceptedSendIfAny(mode: .discardLocal)
        titlePollTask?.cancel()
        highlightClearTask?.cancel()
        cancelAllPendingUploads()
        controller.clearChatTruth(chatId: chatId)
        if let resolvedChatId = bot.chatId {
            chatId = resolvedChatId
            controller.clearChatTruth(chatId: resolvedChatId)
        }
        isExistingChat = true
        title = bot.name
        isIncognito = false
        activeBot = bot
        activeBotId = bot.id
        selectedModelId = nil
        goalModeEnabled = false
        activeGoal = nil
        activeGoalId = nil
        activeGoalStatus = nil
        isGoalActionInFlight = false
        goalActionError = nil
        dismissedTerminalGoalId = nil
        pendingScrollTarget = nil
        startedWithCustomScrollTarget = false
        highlightedRequestId = nil
        selectedDockedPermissionRequestId = nil
        highlightedMessageId = nil
        isGoalBannerHighlighted = false
        storedMessages = []
        hasMoreMessages = false
        nextMessageCursor = nil
        isLoadingOlderMessages = false
        olderMessagesError = nil
        loadOlderGeneration += 1
        pendingUserMessageEntries = []
        failedTurnErrorByRunId = [:]
        hasLoadedChatFromServer = true
        hasResolvedInitialMessages = true
        streamingTurn = nil
        queuedMessages = []
        pendingFollowUps = []
        pendingCancelledFollowUpIds.removeAll()
        confirmedCancelledFollowUpIds.removeAll()
        followUpMutationVersion += 1
        todos = []
        pendingRequests = []
        storedAnsweredRequests = []
        locallyAnsweredRequests = []
        questionDrafts = [:]
        openUIDrafts = [:]
        seededOpenUIReferenceDates = [:]
        requestSubmissionStates = [:]
        speculativeRowOwnerByRequestId = [:]
        requestSubmissionOwnerByRequestId = [:]
        activeUnacceptedSend = nil
        lastCancelledRestoredSend = nil
        cancelledSendRetry = nil
        pendingTerminalGoalHydrationId = nil
        activeRunId = nil
        inlineError = nil
        streamFailedPrompt = nil
        streamFailedFileParts = []
        streamFailedGoalMode = false
        streamFailedQuote = nil
        streamFailedUserMessageId = nil
        pendingFailedRunReconciliationId = nil
        isBranching = false
        streamingTurnStartedAt = nil
        thoughtDurationByRunId = [:]
        thoughtDurationByMessageId = [:]
        composerText = ""
        pendingAttachments = []
        attachmentError = nil
        replyingToMessage = nil
        pendingBookmarkMessageIds = []
        bookmarkMutationVersion += 1
        requestMutationVersion += 1
        goalMutationVersion += 1
        sendOwnershipGeneration += 1
        streamAttachGeneration += 1
        chatGeneration += 1
        showToast(
            NSLocalizedString("bots.toast.reset", comment: ""),
            systemImage: "arrow.counterclockwise"
        )
    }

    // MARK: - Goal Mode Controls & Sync

    func pauseActiveGoal() async {
        guard let goalId = activeGoal?.id ?? activeGoalId, !goalId.isEmpty else { return }
        guard !isGoalActionInFlight else { return }
        guard !isOffline else {
            goalActionError = NSLocalizedString("offline.banner", comment: "")
            return
        }

        let startGeneration = chatGeneration
        let targetChatId = chatId
        let startGoalVersion = goalMutationVersion
        isGoalActionInFlight = true
        goalActionError = nil
        defer {
            if chatGeneration == startGeneration {
                isGoalActionInFlight = false
            }
        }

        do {
            let updated = try await controller.apiClient.pauseGoal(id: goalId)
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            isOffline = false
            if goalMutationVersion == startGoalVersion {
                applyLiveGoalDetail(updated)
            } else {
                await refreshGoalDetail(id: goalId)
            }
        } catch let error {
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            if error.isOfflineError {
                isOffline = true
            }
            if error.errorCode == .conflict {
                await refreshGoalDetail(id: goalId)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            }
            if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                goalActionError = localizedGoalActionError(for: error)
            }
        }
    }

    func resumeActiveGoal(extendBudget: Bool) async {
        guard let goalId = activeGoal?.id ?? activeGoalId, !goalId.isEmpty else { return }
        guard !isGoalActionInFlight else { return }
        guard !isOffline else {
            goalActionError = NSLocalizedString("offline.banner", comment: "")
            return
        }

        let startGeneration = chatGeneration
        let targetChatId = chatId
        let startGoalVersion = goalMutationVersion
        isGoalActionInFlight = true
        goalActionError = nil
        defer {
            if chatGeneration == startGeneration {
                isGoalActionInFlight = false
            }
        }

        do {
            let updated = try await controller.apiClient.resumeGoal(
                id: goalId,
                request: ResumeGoalRequest(extendBudget: extendBudget)
            )
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            isOffline = false
            if goalMutationVersion == startGoalVersion {
                applyLiveGoalDetail(updated)
                if updated.status == .active && !isStreaming {
                    await attachIfActiveRun()
                }
            } else {
                await refreshGoalDetail(id: goalId)
            }
        } catch let error {
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            if error.isOfflineError {
                isOffline = true
            }
            if error.errorCode == .conflict {
                await refreshGoalDetail(id: goalId)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            }
            if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                goalActionError = localizedGoalActionError(for: error)
            }
        }
    }

    func cancelActiveGoal() async {
        guard let goalId = activeGoal?.id ?? activeGoalId, !goalId.isEmpty else { return }
        await cancelGoal(id: goalId)
    }

    /// Cancels a specific goal captured when the user opened confirmation so a concurrent
    /// goal transition can never accidentally cancel a newer goal.
    func cancelGoal(id goalId: String) async {
        guard !goalId.isEmpty else { return }
        let currentGoalId = activeGoal?.id ?? activeGoalId
        guard currentGoalId == goalId else { return }
        guard !isGoalActionInFlight else { return }
        guard !isOffline else {
            goalActionError = NSLocalizedString("offline.banner", comment: "")
            return
        }

        let startGeneration = chatGeneration
        let targetChatId = chatId
        let startGoalVersion = goalMutationVersion
        isGoalActionInFlight = true
        goalActionError = nil
        defer {
            if chatGeneration == startGeneration {
                isGoalActionInFlight = false
            }
        }

        do {
            let updated = try await controller.apiClient.cancelGoal(id: goalId)
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            isOffline = false
            if goalMutationVersion == startGoalVersion {
                applyLiveGoalDetail(updated)
            } else {
                await refreshGoalDetail(id: goalId)
            }
        } catch let error {
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            if error.isOfflineError {
                isOffline = true
            }
            if error.errorCode == .conflict {
                await refreshGoalDetail(id: goalId)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            }
            if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                goalActionError = localizedGoalActionError(for: error)
            }
        }
    }

    func dismissTerminalGoalBanner() {
        if let activeGoal, activeGoal.status.isTerminal {
            dismissedTerminalGoalId = activeGoal.id
        } else {
            activeGoalStatus = nil
            activeGoalId = nil
        }
        goalActionError = nil
    }

    func dismissGoalActionError() {
        goalActionError = nil
    }

    private func applyLiveGoalDetail(_ goal: GoalDetail) {
        guard goal.chatId == chatId else { return }
        goalMutationVersion += 1
        pendingTerminalGoalHydrationId = nil
        if activeGoal?.id != goal.id || !goal.status.isTerminal {
            dismissedTerminalGoalId = nil
        }
        if activeGoal?.status != goal.status {
            goalActionError = nil
        }
        activeGoal = goal
        activeGoalId = goal.id
        activeGoalStatus = goal.status.rawValue
        if goal.status.isActiveOrWaiting {
            goalModeEnabled = false
        }
        controller.updateLocalChatGoalStatus(chatId: chatId, goal: goal)
    }

    private func refreshGoalDetail(id goalId: String) async {
        let startGeneration = chatGeneration
        let targetChatId = chatId
        let startGoalVersion = goalMutationVersion
        do {
            let fetched = try await controller.apiClient.getGoal(id: goalId)
            guard chatGeneration == startGeneration,
                  chatId == targetChatId,
                  goalMutationVersion == startGoalVersion
            else {
                return
            }
            let currentGoalId = activeGoal?.id ?? activeGoalId
            if let currentGoalId, !currentGoalId.isEmpty, currentGoalId != goalId {
                return
            }
            applyLiveGoalDetail(fetched)
        } catch let error {
            if error.errorCode == .notFound,
               chatGeneration == startGeneration,
               chatId == targetChatId,
               pendingTerminalGoalHydrationId == goalId
            {
                pendingTerminalGoalHydrationId = nil
            }
        }
    }

    private func localizedGoalActionError(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return NSLocalizedString("chat.goal.error.conflict", comment: "")
            case .notFound:
                return NSLocalizedString("chat.goal.error.not_found", comment: "")
            default:
                return body.message.isEmpty
                    ? NSLocalizedString("chat.goal.error.action_failed", comment: "")
                    : body.message
            }
        case .rateLimited(let retryAfterSeconds, let body):
            if body.isConcurrencyLimit {
                return NSLocalizedString("chat.error.concurrency_limited", comment: "")
            }
            if let seconds = retryAfterSeconds, seconds > 0 {
                return String(
                    format: NSLocalizedString("chat.error.rate_limited_retry_after", comment: ""),
                    Int64(seconds)
                )
            }
            return NSLocalizedString("chat.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("chat.goal.error.action_failed", comment: "")
        }
    }

    private func syncGoalStatusFromController() {
        if let live = controller.liveGoalStatusByChatId[chatId] {
            if let goal = live.goal {
                activeGoal = goal
                activeGoalId = goal.id
                activeGoalStatus = goal.status.rawValue
                return
            }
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
            } else if activeGoal?.status.isTerminal != true {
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
        case .rateLimited(let retryAfterSeconds, let body):
            if body.isConcurrencyLimit {
                return NSLocalizedString("chat.error.concurrency_limited", comment: "")
            }
            if let seconds = retryAfterSeconds, seconds > 0 {
                return String(
                    format: NSLocalizedString("chat.error.rate_limited_retry_after", comment: ""),
                    Int64(seconds)
                )
            }
            return NSLocalizedString("chat.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("chat.attachments.error.upload_failed", comment: "")
        }
    }

    // MARK: - Quote Reply

    func canReply(message: ChatMessage) -> Bool {
        guard !isOffline,
              !message.id.isEmpty,
              !message.id.hasPrefix("failed:"),
              message.role == .user || message.role == .assistant,
              !pendingUserMessageEntries.contains(where: { $0.message.id == message.id })
        else {
            return false
        }
        let hasText = !message.plainTextContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let hasAttachments = !ChatFileAttachment.extract(from: message.parts).isEmpty
        return hasText || hasAttachments
    }

    func beginReply(to message: ChatMessage) {
        guard canReply(message: message) else { return }
        let rawText = message.plainTextContent.trimmingCharacters(in: .whitespacesAndNewlines)
        let snippetSource: String
        if !rawText.isEmpty {
            snippetSource = rawText
        } else {
            let names = ChatFileAttachment.extract(from: message.parts).map { attachment in
                "[Attachment: \(attachment.filename)]"
            }
            snippetSource = names.joined(separator: " ")
        }
        let botId = message.metadata?["botId"]?.stringValue ?? (message.role == .assistant ? activeBotId : nil)
        let botName: String? = message.metadata?["botName"]?.stringValue
            ?? botId.flatMap { id in controller.cachedBots.first(where: { $0.id == id })?.name }
            ?? (message.role == .assistant ? activeBot?.name : nil)

        replyingToMessage = QuotedMessageReference(
            messageId: message.id,
            role: message.role,
            botId: botId,
            botName: botName,
            snippet: QuotedMessageReference.normalizedSnippet(from: snippetSource)
        )
        composerFocusRequestId += 1
    }

    func dismissReplyQuote() {
        replyingToMessage = nil
    }

    func scrollToQuotedMessage(id messageId: String) {
        if visibleStoredMessages.contains(where: { $0.id == messageId }) {
            applyScrollTarget(.message(messageId: messageId))
            return
        }
        let canLoadOlder = !hasLoadedChatFromServer
            || isLoadingChat
            || (hasMoreMessages && !isOffline)
        guard canLoadOlder else {
            showToast(
                NSLocalizedString("chat.quote.message_unavailable", comment: ""),
                systemImage: "info.circle"
            )
            return
        }
        olderMessagesError = nil
        applyScrollTarget(.message(messageId: messageId))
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

        let consumedAttachments = pendingAttachments.filter { $0.uploadedFile != nil }
        let consumedQuote = replyingToMessage
        composerText = ""
        pendingAttachments.removeAll { $0.uploadedFile != nil }
        replyingToMessage = nil
        attachmentError = nil
        lastCancelledRestoredSend = nil

        await sendPrompt(
            trimmed,
            fileParts: fileParts,
            quote: consumedQuote,
            mode: overrideMode ?? queueMode,
            consumedComposerAttachments: consumedAttachments,
            originatedFromComposer: true
        )
    }

    func retryLastPrompt() async {
        guard !isOffline else { return }
        if streamFailedPrompt != nil || !streamFailedFileParts.isEmpty {
            let prompt = streamFailedPrompt ?? ""
            let files = streamFailedFileParts
            let retryAsGoal = streamFailedGoalMode
            let retryQuote = streamFailedQuote
            let replacingId = streamFailedUserMessageId
            // Retry always generates a fresh message.id
            await sendPrompt(
                prompt,
                fileParts: files,
                quote: retryQuote,
                startAsGoal: retryAsGoal,
                replacingPendingUserMessageId: replacingId
            )
            return
        }
        guard let cancelled = cancelledSendRetry else { return }
        cancelledSendRetry = nil
        if inlineError == cancelled.errorMessage {
            inlineError = nil
        }
        await sendPrompt(
            cancelled.prompt,
            fileParts: cancelled.fileParts,
            quote: cancelled.quote,
            startAsGoal: cancelled.goalMode,
            replacingPendingUserMessageId: cancelled.messageId
        )
    }

    /// Resends the user prompt preceding the last assistant turn with a fresh client message ID.
    func retryAssistantTurn(for message: ChatMessage) async {
        guard canRetry(message: message) else { return }
        guard !isOffline else {
            showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            return
        }
        guard let userMessage = precedingUserMessage(before: message.id) else { return }
        let text = userMessage.plainTextContent
        let fileParts = retryFileParts(from: userMessage)
        guard !text.isEmpty || !fileParts.isEmpty else { return }

        showToast(
            NSLocalizedString("chat.action.retrying", comment: ""),
            systemImage: "arrow.clockwise"
        )
        await sendPrompt(
            text,
            fileParts: fileParts,
            quote: userMessage.quotedMessage,
            startAsGoal: false
        )
    }

    /// Branches this non-incognito chat at the given assistant message via `POST /api/v1/chats/{id}/branch`.
    @discardableResult
    func branchChat(at message: ChatMessage) async -> ChatSummary? {
        guard canBranch(message: message) else { return nil }
        guard !isBranching else { return nil }
        guard !isOffline else {
            showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            return nil
        }

        let startGeneration = chatGeneration
        let startSessionGeneration = controller.currentAuthSessionGeneration
        let sourceChatId = chatId
        isBranching = true
        defer {
            if chatGeneration == startGeneration {
                isBranching = false
            }
        }

        do {
            let branched = try await controller.apiClient.branchChat(
                id: sourceChatId,
                messageId: message.id
            )
            guard chatGeneration == startGeneration,
                  controller.currentAuthSessionGeneration == startSessionGeneration
            else {
                return nil
            }
            isOffline = false
            controller.insertConfirmedChat(branched, expectedSessionGeneration: startSessionGeneration)
            controller.invalidateBackground(.chatBranched(sourceChatId: sourceChatId, newChatId: branched.id))
            return branched
        } catch let error {
            guard chatGeneration == startGeneration else { return nil }
            if error.isOfflineError {
                isOffline = true
                showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            } else if error.errorCode == .notFound {
                showToast(
                    NSLocalizedString("chat.branch.error.unavailable", comment: ""),
                    systemImage: "info.circle"
                )
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                showToast(
                    NSLocalizedString("chat.branch.error.failed", comment: ""),
                    systemImage: "exclamationmark.triangle"
                )
            }
            return nil
        }
    }

    /// Builds an immediate optimistic `ChatDetail` snapshot for a branched chat from this chat's
    /// already-loaded messages up to and including `branchMessageId` so the new chat opens with
    /// its message history rendered on frame 1 instead of flashing an empty state.
    func seededBranchedDetail(for summary: ChatSummary, upTo branchMessageId: String) -> ChatDetail {
        let prefixMessages: [ChatMessage]
        if let branchIndex = storedMessages.firstIndex(where: { $0.id == branchMessageId }) {
            prefixMessages = storedMessages[...branchIndex].map { msg in
                ChatMessage(
                    id: msg.id,
                    role: msg.role,
                    parts: msg.parts,
                    metadata: msg.metadata,
                    runId: nil,
                    isForked: true,
                    createdAt: msg.createdAt,
                    bookmarkedAt: nil
                )
            }
        } else {
            prefixMessages = []
        }
        return ChatDetail(
            id: summary.id,
            botId: summary.botId,
            title: summary.title,
            modelId: summary.modelId,
            isIncognito: summary.isIncognito,
            pinnedAt: summary.pinnedAt,
            createdAt: summary.createdAt,
            updatedAt: summary.updatedAt,
            messages: prefixMessages
        )
    }

    private func precedingUserMessage(before assistantMessageId: String) -> ChatMessage? {
        guard let assistantIndex = storedMessages.firstIndex(where: { $0.id == assistantMessageId }) else {
            return nil
        }
        let targetRunId = storedMessages[assistantIndex].runId
        for idx in stride(from: assistantIndex - 1, through: 0, by: -1) {
            let candidate = storedMessages[idx]
            switch candidate.role {
            case .user:
                return candidate
            case .data:
                if isScheduledTriggerMessage(candidate) {
                    return nil
                }
            case .assistant:
                if let targetRunId, !targetRunId.isEmpty, candidate.runId == targetRunId {
                    continue
                }
                return nil
            case .system, .unknown:
                continue
            }
        }
        return nil
    }

    private func isScheduledTriggerMessage(_ message: ChatMessage) -> Bool {
        message.parts.contains { part in
            if case .data(let dataPart) = part {
                return dataPart.type == "data-scheduled-trigger" || dataPart.type == "data-routine-trigger"
            }
            return false
        }
    }

    private func retryFileParts(from userMessage: ChatMessage) -> [MessagePart] {
        ChatFileAttachment.extract(from: userMessage.parts).compactMap { attachment -> MessagePart? in
            guard let key = attachment.storageKey, !key.isEmpty else { return nil }
            return .file(
                .uploadReference(
                    key: key,
                    mediaType: attachment.mediaType,
                    filename: attachment.filename
                )
            )
        }
    }

    private func recordCompletedTurnDuration(runId: String?, messageId: String?) {
        let elapsed: Int
        if let frozen = streamingThoughtDurationSeconds {
            elapsed = frozen
        } else if let startedAt = streamingTurnStartedAt {
            elapsed = max(1, Int(Date().timeIntervalSince(startedAt).rounded()))
        } else {
            return
        }
        if let runId, !runId.isEmpty {
            thoughtDurationByRunId[runId] = elapsed
        }
        if let messageId, !messageId.isEmpty, messageId != "streaming-assistant" {
            thoughtDurationByMessageId[messageId] = elapsed
        }
        streamingTurnStartedAt = nil
    }

    func sendPrompt(
        _ text: String,
        fileParts: [MessagePart] = [],
        quote: QuotedMessageReference? = nil,
        mode: QueueMode? = nil,
        startAsGoal: Bool? = nil,
        replacingPendingUserMessageId: String? = nil,
        consumedComposerAttachments: [PendingAttachment] = [],
        originatedFromComposer: Bool = false
    ) async {
        if !isStreaming {
            let predecessorMode: CancelledSendRecoveryMode = if let replacingPendingUserMessageId,
                                                                activeUnacceptedSend?.messageId == replacingPendingUserMessageId
            {
                .discardLocal
            } else {
                .preserveSeparatelyFromSuccessorSend
            }
            settleSupersededUnacceptedSendIfAny(mode: predecessorMode)
        }
        let trimmedObjective = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isGoalEligible = !isStreaming
            && !isIncognito
            && waitingInputRunId == nil
            && !hasActiveOrWaitingGoal
            && !trimmedObjective.isEmpty

        // If the caller explicitly requested a goal start (e.g. retrying a failed goal send)
        // and the chat is no longer eligible, report why instead of sending it as an ordinary message.
        if startAsGoal == true && !isGoalEligible {
            inlineError = NSLocalizedString("chat.goal.error.cannot_start_retry", comment: "")
            return
        }

        sendOwnershipGeneration += 1
        let startSendGeneration = sendOwnershipGeneration

        if let replacingPendingUserMessageId {
            pendingUserMessageEntries.removeAll { $0.message.id == replacingPendingUserMessageId }
            controller.removePendingUserMessage(chatId: chatId, messageId: replacingPendingUserMessageId)
            if cancelledSendRetry?.messageId == replacingPendingUserMessageId {
                cancelledSendRetry = nil
            }
        }

        inlineError = nil
        streamFailedPrompt = nil
        streamFailedFileParts = []
        streamFailedGoalMode = false
        streamFailedQuote = nil
        streamFailedUserMessageId = nil
        pendingFailedRunReconciliationId = nil

        let resolvedMode = mode ?? queueMode
        let freshMessageId = ClientIDGenerator.makeID()
        var parts: [MessagePart] = []
        if !text.isEmpty {
            parts.append(.text(.init(text: text)))
        }
        parts.append(contentsOf: fileParts)
        guard !parts.isEmpty else { return }

        var displayParts = parts
        if let quote {
            displayParts.append(.data(quote.toDataPart()))
        }

        let shouldStartGoal = (startAsGoal ?? isGoalModeActiveForSend) && isGoalEligible

        let uiMessage = UiMessage(id: freshMessageId, role: "user", parts: parts)
        let resolvedBotId = activeBotId ?? activeBot?.id
        let requestModelId: String? = if resolvedBotId != nil {
            // Only send an explicit override for bot chats; otherwise let the server
            // dynamically resolve `bot.default_model_id ?? DEFAULT_MODEL` on every turn.
            selectedModelId
        } else {
            selectedModelId ?? controller.preferredDefaultModelId
        }
        let request = SendMessageRequest(
            message: uiMessage,
            modelId: requestModelId,
            isIncognito: isIncognito,
            mode: resolvedMode,
            botId: resolvedBotId,
            goal: shouldStartGoal ? true : nil,
            replyToMessageId: quote?.messageId
        )

        if isStreaming {
            await enqueueOntoActiveRun(
                request: request,
                text: text,
                fileParts: fileParts,
                displayParts: displayParts,
                consumedAttachments: consumedComposerAttachments,
                consumedQuote: quote
            )
            return
        }

        let clearedGoalModeOnSend = goalModeEnabled && shouldStartGoal
        if shouldStartGoal {
            goalModeEnabled = false
            dismissedTerminalGoalId = nil
            goalActionError = nil
        }

        let wasNewChat = !isExistingChat
        let insertedOptimisticChat = wasNewChat && !isIncognito && resolvedBotId == nil
        let startSessionGeneration = controller.currentAuthSessionGeneration
        isExistingChat = true
        if insertedOptimisticChat {
            let now = Date()
            controller.insertPendingChat(
                ChatSummary(
                    id: chatId,
                    botId: nil,
                    title: title,
                    modelId: requestModelId ?? effectiveModelId,
                    isIncognito: false,
                    pinnedAt: nil,
                    createdAt: now,
                    updatedAt: now
                ),
                expectedSessionGeneration: startSessionGeneration
            )
        }

        // If the chat is waiting on pending question requests, sending a normal chat message
        // answers those pending questions ("The user replied instead: …") and resumes the run.
        // When only pending permission requests are waiting, sending a steering message auto-denies
        // them ("User sent a new message instead") and resumes the run.
        let pendingQuestionsToAnswer = pendingRequests.filter {
            $0.status == .pending && $0.kind == .question
        }
        let pendingPermissionsToAutoDeny: [PendingRunRequest] = {
            guard pendingQuestionsToAnswer.isEmpty, resolvedMode != .queue else { return [] }
            let activePending = pendingRequests.filter { $0.status == .pending }
            guard !activePending.isEmpty, activePending.allSatisfy({ $0.kind == .permission }) else {
                return []
            }
            return activePending
        }()
        let previousWaitingRunId = waitingInputRunId
        let sendTransactionId = UUID()
        var answeredQuestionEntries: [AnsweredQuestionRollbackEntry] = []
        if !pendingQuestionsToAnswer.isEmpty {
            let replySummary = text.isEmpty
                ? NSLocalizedString("chat.hitl.status.replied_in_chat", comment: "")
                : text
            let replyRecord = AnsweredRequestRecord.repliedInChat(replySummary)
            for pendingQuestion in pendingQuestionsToAnswer {
                answeredQuestionEntries.append(
                    AnsweredQuestionRollbackEntry(
                        requestId: pendingQuestion.id,
                        previousSubmissionState: requestSubmissionStates[pendingQuestion.id],
                        previousLocallyAnsweredEntry: locallyAnsweredRequests.first(where: { $0.id == pendingQuestion.id })
                    )
                )
                // Retain drafts in memory until the server accepts the reply so background
                // cancellation or transport failure never loses edited form values.
                markRequestLocallyAnswered(
                    pendingQuestion,
                    record: replyRecord,
                    clearDrafts: false,
                    ownerToken: sendTransactionId
                )
            }
            if !hasActivePendingRequests {
                controller.updateLocalChatWaitingState(chatId: chatId, waitingRunId: nil)
            }
        } else if !pendingPermissionsToAutoDeny.isEmpty {
            let denyRecord = AnsweredRequestRecord.permission(.deny)
            for pendingPermission in pendingPermissionsToAutoDeny {
                answeredQuestionEntries.append(
                    AnsweredQuestionRollbackEntry(
                        requestId: pendingPermission.id,
                        previousSubmissionState: requestSubmissionStates[pendingPermission.id],
                        previousLocallyAnsweredEntry: locallyAnsweredRequests.first(where: { $0.id == pendingPermission.id })
                    )
                )
                markRequestLocallyAnswered(
                    pendingPermission,
                    record: denyRecord,
                    clearDrafts: false,
                    ownerToken: sendTransactionId
                )
            }
            if !hasActivePendingRequests {
                controller.updateLocalChatWaitingState(chatId: chatId, waitingRunId: nil)
            }
        }

        // Optimistically render user message in pendingUserMessageEntries (in-memory only until server confirms)
        let optimisticUser = ChatMessage(
            id: freshMessageId,
            role: .user,
            parts: displayParts,
            runId: freshMessageId,
            createdAt: Date()
        )
        let anchorId = storedMessages.last?.id
        let expectedRunId = previousWaitingRunId ?? freshMessageId
        let pendingEntry = PendingUserMessageEntry(
            message: optimisticUser,
            afterStoredMessageId: anchorId,
            runId: expectedRunId
        )
        pendingUserMessageEntries.append(pendingEntry)
        controller.recordPendingUserMessage(chatId: chatId, entry: pendingEntry)
        activeRunId = expectedRunId
        suppressedStoredRunId = previousWaitingRunId
        streamingTurnStartedAt = Date()
        streamingTurn = StreamingTurnState(
            runId: expectedRunId,
            runStatus: .running
        )
        isStreaming = true

        let initiatingChatId = chatId
        let startChatGeneration = chatGeneration
        activeUnacceptedSend = UnacceptedSendRollback(
            id: sendTransactionId,
            chatGeneration: startChatGeneration,
            sessionGeneration: startSessionGeneration,
            chatId: initiatingChatId,
            messageId: freshMessageId,
            expectedRunId: expectedRunId,
            text: text,
            fileParts: fileParts,
            shouldStartGoal: shouldStartGoal,
            clearedGoalModeOnSend: clearedGoalModeOnSend,
            consumedAttachments: consumedComposerAttachments,
            consumedQuote: quote,
            originatedFromComposer: originatedFromComposer,
            insertedOptimisticChat: insertedOptimisticChat,
            wasAnsweringWaitingRun: (!pendingQuestionsToAnswer.isEmpty || !pendingPermissionsToAutoDeny.isEmpty) && previousWaitingRunId != nil,
            previousWaitingRunId: previousWaitingRunId,
            answeredQuestions: answeredQuestionEntries
        )

        streamTask?.cancel()
        streamAttachGeneration += 1
        let expectedStreamGeneration = streamAttachGeneration
        streamTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                if Task.isCancelled
                    || self.chatGeneration != startChatGeneration
                    || self.streamAttachGeneration != expectedStreamGeneration
                {
                    throw KorgiAPIError.transport(.cancelled, description: "Request cancelled before send")
                }
                let connection = try await self.controller.streamClient.sendMessage(
                    chatId: initiatingChatId,
                    request: request
                )
                if self.activeUnacceptedSend?.id == sendTransactionId {
                    self.activeUnacceptedSend = nil
                }
                if insertedOptimisticChat {
                    self.controller.confirmPendingChat(
                        id: initiatingChatId,
                        expectedSessionGeneration: startSessionGeneration
                    )
                }
                let effectiveRunId = connection.metadata.effectiveRunId ?? previousWaitingRunId ?? freshMessageId
                if self.controller.currentAuthSessionGeneration == startSessionGeneration {
                    self.controller.recordLocalRunStarted(
                        chatId: initiatingChatId,
                        runId: effectiveRunId,
                        source: .localSend
                    )
                    if wasNewChat {
                        self.controller.invalidateBackground(
                            .firstMessageSent(
                                chatId: initiatingChatId,
                                isIncognito: self.isIncognito,
                                botId: resolvedBotId
                            )
                        )
                    }
                }
                guard !Task.isCancelled, self.chatGeneration == startChatGeneration, self.chatId == initiatingChatId else {
                    return
                }
                self.isOffline = false
                for answeredQuestion in pendingQuestionsToAnswer {
                    if self.speculativeRowOwnerByRequestId[answeredQuestion.id] == sendTransactionId {
                        self.speculativeRowOwnerByRequestId.removeValue(forKey: answeredQuestion.id)
                    }
                    if self.requestSubmissionOwnerByRequestId[answeredQuestion.id] == sendTransactionId {
                        self.requestSubmissionOwnerByRequestId.removeValue(forKey: answeredQuestion.id)
                    }
                    self.questionDrafts.removeValue(forKey: answeredQuestion.id)
                    self.openUIDrafts.removeValue(forKey: answeredQuestion.id)
                    self.seededOpenUIReferenceDates.removeValue(forKey: answeredQuestion.id)
                }
                if let effectiveRunId = connection.metadata.effectiveRunId {
                    self.activeRunId = effectiveRunId
                    self.streamingTurn?.runId = effectiveRunId
                }
                if let goalId = connection.metadata.goalId, !goalId.isEmpty {
                    self.pendingTerminalGoalHydrationId = nil
                    if self.activeGoal?.id != goalId {
                        self.goalMutationVersion += 1
                        self.activeGoal = nil
                        self.dismissedTerminalGoalId = nil
                        self.activeGoalId = goalId
                        self.activeGoalStatus = GoalStatus.active.rawValue
                        self.goalMetadataTask?.cancel()
                        self.goalMetadataTask = Task { @MainActor [weak self] in
                            guard let self,
                                  !Task.isCancelled,
                                  self.chatGeneration == startChatGeneration,
                                  self.chatId == initiatingChatId
                            else {
                                return
                            }
                            await self.refreshGoalDetail(id: goalId)
                        }
                    } else {
                        self.activeGoalId = goalId
                    }
                }
                if let queuedId = connection.metadata.queuedMessageId {
                    self.recordOptimisticQueuedMessage(
                        id: queuedId,
                        mode: connection.metadata.queueMode ?? request.mode,
                        parts: displayParts
                    )
                }
                await self.consumeStream(
                    connection,
                    wasNewChat: wasNewChat,
                    sentPrompt: text,
                    sentFileParts: fileParts,
                    sentAsGoal: shouldStartGoal,
                    sentQuote: quote,
                    sentUserMessageId: freshMessageId
                )
            } catch let error as KorgiAPIError {
                guard let rollback = self.consumeActiveUnacceptedSend(id: sendTransactionId) else {
                    return
                }
                let cancelMode: CancelledSendRecoveryMode = (self.sendOwnershipGeneration == startSendGeneration)
                    ? .restoreComposerOrRecordRetry
                    : .preserveSeparatelyFromSuccessorSend
                let outcome: UnacceptedSendFailureOutcome = Task.isCancelled
                    ? .cancelled(mode: cancelMode)
                    : .korgiError(error)
                self.settleUnacceptedSend(rollback, outcome: outcome)
            } catch {
                guard let rollback = self.consumeActiveUnacceptedSend(id: sendTransactionId) else {
                    return
                }
                let cancelMode: CancelledSendRecoveryMode = (self.sendOwnershipGeneration == startSendGeneration)
                    ? .restoreComposerOrRecordRetry
                    : .preserveSeparatelyFromSuccessorSend
                let outcome: UnacceptedSendFailureOutcome = Task.isCancelled
                    ? .cancelled(mode: cancelMode)
                    : .unknownError(error)
                self.settleUnacceptedSend(rollback, outcome: outcome)
            }
        }
    }

    private func consumeActiveUnacceptedSend(id: UUID) -> UnacceptedSendRollback? {
        guard let current = activeUnacceptedSend, current.id == id else { return nil }
        activeUnacceptedSend = nil
        return current
    }

    private func settleSupersededUnacceptedSendIfAny(
        mode: CancelledSendRecoveryMode = .restoreComposerOrRecordRetry
    ) {
        guard let pending = activeUnacceptedSend else { return }
        activeUnacceptedSend = nil
        settleUnacceptedSend(pending, outcome: .cancelled(mode: mode))
    }

    @discardableResult
    private func rollbackSpeculativeAnsweredQuestions(_ rollback: UnacceptedSendRollback) -> Bool {
        guard !rollback.answeredQuestions.isEmpty else { return false }
        var didRollbackAny = false
        for entry in rollback.answeredQuestions {
            let ownsRow = speculativeRowOwnerByRequestId[entry.requestId] == rollback.id
            let ownsSubmissionState = requestSubmissionOwnerByRequestId[entry.requestId] == rollback.id
            guard ownsRow || ownsSubmissionState else {
                continue
            }
            didRollbackAny = true
            if ownsSubmissionState {
                requestSubmissionOwnerByRequestId.removeValue(forKey: entry.requestId)
                if let previousState = entry.previousSubmissionState {
                    requestSubmissionStates[entry.requestId] = previousState
                } else {
                    requestSubmissionStates.removeValue(forKey: entry.requestId)
                }
            }
            if ownsRow {
                speculativeRowOwnerByRequestId.removeValue(forKey: entry.requestId)
                if let idx = pendingRequests.firstIndex(where: { $0.id == entry.requestId }),
                   pendingRequests[idx].status == .answered
                {
                    pendingRequests[idx] = pendingRequests[idx].withStatus(.pending)
                }
                if let previousLocal = entry.previousLocallyAnsweredEntry {
                    if let idx = locallyAnsweredRequests.firstIndex(where: { $0.id == entry.requestId }) {
                        locallyAnsweredRequests[idx] = previousLocal
                    } else {
                        locallyAnsweredRequests.append(previousLocal)
                    }
                } else {
                    locallyAnsweredRequests.removeAll { $0.id == entry.requestId }
                }
            }
        }
        if didRollbackAny {
            requestMutationVersion += 1
        }
        return didRollbackAny
    }

    private func settleUnacceptedSend(
        _ rollback: UnacceptedSendRollback,
        outcome: UnacceptedSendFailureOutcome
    ) {
        let isSameChat = chatGeneration == rollback.chatGeneration && chatId == rollback.chatId
        let hasSuccessorActiveStream: Bool = if case .cancelled = outcome {
            isSameChat && isStreaming
        } else {
            false
        }
        var rolledBackAnyQuestion = false
        if isSameChat {
            rolledBackAnyQuestion = rollbackSpeculativeAnsweredQuestions(rollback)
        }

        if controller.currentAuthSessionGeneration == rollback.sessionGeneration {
            if rollback.wasAnsweringWaitingRun {
                if isSameChat {
                    if !hasSuccessorActiveStream {
                        let restoredWaitingId = waitingInputRunId
                            ?? (rolledBackAnyQuestion ? rollback.previousWaitingRunId : nil)
                        controller.updateLocalChatWaitingState(
                            chatId: rollback.chatId,
                            waitingRunId: restoredWaitingId
                        )
                    }
                } else {
                    controller.updateLocalChatWaitingState(
                        chatId: rollback.chatId,
                        waitingRunId: rollback.previousWaitingRunId
                    )
                }
            } else {
                switch outcome {
                case .korgiError(let error) where error.isOfflineError && !rollback.insertedOptimisticChat:
                    controller.recordRunTransportDrop(
                        chatId: rollback.chatId,
                        runId: rollback.messageId
                    )
                case .korgiError(let error):
                    controller.recordRunTerminal(
                        chatId: rollback.chatId,
                        runId: rollback.messageId,
                        status: .failed,
                        errorMessage: localizedError(for: error),
                        source: .streamError
                    )
                case .cancelled:
                    if !hasSuccessorActiveStream {
                        controller.recordRunTerminal(
                            chatId: rollback.chatId,
                            runId: rollback.messageId,
                            status: .failed,
                            errorMessage: NSLocalizedString("chat.error.generic", comment: ""),
                            source: .streamError
                        )
                    }
                case .unknownError:
                    controller.recordRunTransportDrop(
                        chatId: rollback.chatId,
                        runId: rollback.messageId
                    )
                }
            }

            let shouldRemoveControllerPendingMessage: Bool = switch outcome {
            case .korgiError(let error):
                rollback.insertedOptimisticChat || !error.isOfflineError
            case .cancelled:
                true
            case .unknownError:
                rollback.insertedOptimisticChat
            }
            if shouldRemoveControllerPendingMessage {
                controller.removePendingUserMessage(
                    chatId: rollback.chatId,
                    messageId: rollback.messageId
                )
            }
        }

        if rollback.insertedOptimisticChat {
            controller.removePendingChat(
                id: rollback.chatId,
                expectedSessionGeneration: rollback.sessionGeneration
            )
        }

        guard isSameChat else { return }

        if !rollback.wasAnsweringWaitingRun && !rollback.answeredQuestions.isEmpty && !hasSuccessorActiveStream {
            let restoredWaitingId = waitingInputRunId
                ?? (rolledBackAnyQuestion ? rollback.previousWaitingRunId : nil)
            controller.updateLocalChatWaitingState(
                chatId: rollback.chatId,
                waitingRunId: restoredWaitingId
            )
        }

        switch outcome {
        case .cancelled(let mode):
            if rollback.insertedOptimisticChat && !hasLoadedChatFromServer && !isStreaming {
                isExistingChat = false
            }
            if !isStreaming && streamTask == nil && streamingTurn?.runId == rollback.expectedRunId {
                streamingTurn = nil
                activeRunId = nil
            }
            let alreadyConfirmed = storedMessages.contains { $0.id == rollback.messageId }
            if alreadyConfirmed || mode == .discardLocal {
                pendingUserMessageEntries.removeAll { $0.message.id == rollback.messageId }
                if cancelledSendRetry?.messageId == rollback.messageId {
                    let previousError = cancelledSendRetry?.errorMessage
                    cancelledSendRetry = nil
                    if streamFailedPrompt == nil && inlineError == previousError {
                        inlineError = nil
                    }
                }
            } else if mode == .restoreComposerOrRecordRetry && rollback.originatedFromComposer {
                let existingAttachmentIds = Set(pendingAttachments.map(\.id))
                let missingAttachments = rollback.consumedAttachments.filter { !existingAttachmentIds.contains($0.id) }
                let canFitAttachments = pendingAttachments.count + missingAttachments.count <= AttachmentPolicy.maxUploadFiles
                let canRestoreGoal = !rollback.clearedGoalModeOnSend
                    || (!isIncognito && waitingInputRunId == nil && !hasActiveOrWaitingGoal)
                let canRestoreQuote = replyingToMessage == nil
                if composerText.isEmpty && canFitAttachments && canRestoreGoal && canRestoreQuote {
                    pendingUserMessageEntries.removeAll { $0.message.id == rollback.messageId }
                    isApplyingComposerRestoration = true
                    composerText = rollback.text
                    if !missingAttachments.isEmpty {
                        pendingAttachments.insert(contentsOf: missingAttachments, at: 0)
                    }
                    if rollback.clearedGoalModeOnSend {
                        goalModeEnabled = true
                    }
                    if let restoredQuote = rollback.consumedQuote {
                        replyingToMessage = restoredQuote
                    }
                    isApplyingComposerRestoration = false
                    lastCancelledRestoredSend = CancelledRestoredSend(
                        messageId: rollback.messageId,
                        text: rollback.text,
                        attachmentIds: Set(missingAttachments.map(\.id)),
                        restoredGoalMode: rollback.clearedGoalModeOnSend,
                        restoredQuote: rollback.consumedQuote,
                        restoredAtDraftVersion: composerDraftVersion
                    )
                } else {
                    let errorMessage = NSLocalizedString("chat.error.generic", comment: "")
                    cancelledSendRetry = CancelledSendRetryState(
                        messageId: rollback.messageId,
                        prompt: rollback.text,
                        fileParts: rollback.fileParts,
                        goalMode: rollback.shouldStartGoal,
                        quote: rollback.consumedQuote,
                        errorMessage: errorMessage
                    )
                    if !isStreaming && streamTask == nil && inlineError == nil {
                        inlineError = errorMessage
                    }
                }
            } else {
                let errorMessage = NSLocalizedString("chat.error.generic", comment: "")
                cancelledSendRetry = CancelledSendRetryState(
                    messageId: rollback.messageId,
                    prompt: rollback.text,
                    fileParts: rollback.fileParts,
                    goalMode: rollback.shouldStartGoal,
                    quote: rollback.consumedQuote,
                    errorMessage: errorMessage
                )
                if !isStreaming && streamTask == nil && inlineError == nil {
                    inlineError = errorMessage
                }
            }

        case .korgiError(let error):
            if rollback.insertedOptimisticChat {
                isExistingChat = false
            }
            handleStreamError(
                error,
                failedPrompt: rollback.text,
                failedFileParts: rollback.fileParts,
                failedGoalMode: rollback.shouldStartGoal,
                failedQuote: rollback.consumedQuote,
                failedUserMessageId: rollback.messageId
            )

        case .unknownError(let error):
            if rollback.insertedOptimisticChat {
                isExistingChat = false
            }
            inlineError = error.localizedDescription
            streamFailedPrompt = rollback.text
            streamFailedFileParts = rollback.fileParts
            streamFailedGoalMode = rollback.shouldStartGoal
            streamFailedQuote = rollback.consumedQuote
            streamFailedUserMessageId = rollback.messageId
            isStreaming = false
            streamTask = nil
            if streamingTurn?.combinedText.isEmpty == true {
                streamingTurn = nil
            }
        }
    }

    private func reconcileConfirmedCancelledSends(confirmedMessageIds: Set<String>) {
        if let restored = lastCancelledRestoredSend,
           confirmedMessageIds.contains(restored.messageId)
        {
            lastCancelledRestoredSend = nil
            if composerDraftVersion == restored.restoredAtDraftVersion {
                isApplyingComposerRestoration = true
                if composerText == restored.text {
                    composerText = ""
                }
                if !restored.attachmentIds.isEmpty {
                    pendingAttachments.removeAll { restored.attachmentIds.contains($0.id) }
                }
                if restored.restoredGoalMode {
                    goalModeEnabled = false
                }
                if let restoredQuote = restored.restoredQuote, replyingToMessage == restoredQuote {
                    replyingToMessage = nil
                }
                isApplyingComposerRestoration = false
            }
        }

        if let cancelled = cancelledSendRetry,
           confirmedMessageIds.contains(cancelled.messageId)
        {
            cancelledSendRetry = nil
            if streamFailedPrompt == nil,
               streamFailedFileParts.isEmpty,
               inlineError == cancelled.errorMessage
            {
                inlineError = nil
            }
        }
    }

    private func enqueueOntoActiveRun(
        request: SendMessageRequest,
        text: String,
        fileParts: [MessagePart],
        displayParts: [MessagePart],
        consumedAttachments: [PendingAttachment],
        consumedQuote: QuotedMessageReference?
    ) async {
        let initiatingChatId = chatId
        let startChatGeneration = chatGeneration
        let startSessionGeneration = controller.currentAuthSessionGeneration
        do {
            let connection = try await controller.streamClient.sendMessage(
                chatId: initiatingChatId,
                request: request
            )
            guard !Task.isCancelled,
                  chatId == initiatingChatId,
                  chatGeneration == startChatGeneration,
                  controller.currentAuthSessionGeneration == startSessionGeneration
            else {
                return
            }
            isOffline = false
            let queuedId = connection.metadata.queuedMessageId ?? request.message.id
            let mode = connection.metadata.queueMode ?? request.mode
            recordOptimisticQueuedMessage(id: queuedId, mode: mode, parts: displayParts)

            // If our local stream wasn't actually attached yet, consume the returned active stream
            if streamTask == nil {
                activeRunId = connection.metadata.effectiveRunId
                if let effectiveRunId = connection.metadata.effectiveRunId {
                    controller.recordLocalRunStarted(
                        chatId: initiatingChatId,
                        runId: effectiveRunId,
                        source: .streamAttach
                    )
                }
                isStreaming = true
                streamTask = Task { @MainActor [weak self] in
                    await self?.consumeStream(connection, wasNewChat: false)
                }
            }
        } catch let error {
            guard !Task.isCancelled,
                  chatId == initiatingChatId,
                  chatGeneration == startChatGeneration,
                  controller.currentAuthSessionGeneration == startSessionGeneration
            else {
                return
            }
            if error.isOfflineError {
                isOffline = true
            }
            let errorMessage = localizedError(for: error)
            inlineError = errorMessage

            let existingAttachmentIds = Set(pendingAttachments.map(\.id))
            let missingAttachments = consumedAttachments.filter { !existingAttachmentIds.contains($0.id) }
            let canFitAttachments = pendingAttachments.count + missingAttachments.count <= AttachmentPolicy.maxUploadFiles
            let hasNewerComposerDraft = !composerText.isEmpty
                || !pendingAttachments.isEmpty
                || replyingToMessage != nil
            if !hasNewerComposerDraft && canFitAttachments {
                isApplyingComposerRestoration = true
                composerText = text
                if !missingAttachments.isEmpty {
                    pendingAttachments.insert(contentsOf: missingAttachments, at: 0)
                }
                if let consumedQuote {
                    replyingToMessage = consumedQuote
                }
                isApplyingComposerRestoration = false
            } else {
                cancelledSendRetry = CancelledSendRetryState(
                    messageId: request.message.id,
                    prompt: text,
                    fileParts: fileParts,
                    goalMode: false,
                    quote: consumedQuote,
                    errorMessage: errorMessage
                )
            }
        }
    }

    // MARK: - Human in the Loop (Questions & Permissions)

    func questionDraft(for request: PendingRunRequest) -> QuestionAnswerDraft {
        let parsedPayload = QuestionRequestPayload.parse(from: request.payload)
        if let existing = questionDrafts[request.id], existing.payload == parsedPayload {
            return existing
        }
        return QuestionAnswerDraft(payload: parsedPayload)
    }

    func updateQuestionDraft(_ draft: QuestionAnswerDraft, for requestId: String) {
        questionDrafts[requestId] = draft
        if case .failed = requestSubmissionStates[requestId] {
            requestSubmissionStates[requestId] = .idle
            requestSubmissionOwnerByRequestId.removeValue(forKey: requestId)
        }
    }

    func openUIDraft(for request: PendingRunRequest, document: OpenUIDocument) -> OpenUIFormDraft {
        if let existing = openUIDrafts[request.id] {
            return existing
        }
        let referenceDate: Date
        if let cachedDate = seededOpenUIReferenceDates[request.id] {
            referenceDate = cachedDate
        } else {
            let now = Date()
            seededOpenUIReferenceDates[request.id] = now
            referenceDate = now
        }
        return OpenUIFormDraft.seeded(from: document, referenceDate: referenceDate)
    }

    func updateOpenUIDraft(_ draft: OpenUIFormDraft, for requestId: String) {
        openUIDrafts[requestId] = draft
        if case .failed = requestSubmissionStates[requestId] {
            requestSubmissionStates[requestId] = .idle
            requestSubmissionOwnerByRequestId.removeValue(forKey: requestId)
        }
    }

    func submitOpenUIAnswer(
        for request: PendingRunRequest,
        document: OpenUIDocument,
        buttonLabel: String?,
        buttonValue: String?
    ) async {
        if !isStreaming {
            settleSupersededUnacceptedSendIfAny()
        }
        guard !isOffline else {
            requestSubmissionStates[request.id] = .failed(NSLocalizedString("offline.banner", comment: ""))
            requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            return
        }
        guard !submissionState(for: request.id).isSubmitting else { return }

        let draft = openUIDraft(for: request, document: document)
        openUIDrafts[request.id] = draft
        let answerJSON = draft.buildAnswerJSON(
            for: document,
            buttonLabel: buttonLabel,
            buttonValue: buttonValue
        )
        let snapshot = OpenUIAnswerSnapshot.from(answerDict: answerJSON.objectValue)
        let summaryEntries = snapshot?.summaries(for: document).map {
            (question: $0.label, answer: $0.displayValue)
        } ?? []
        let record = AnsweredRequestRecord.question(entries: summaryEntries)
        let enrichedRequest = request.withStatus(
            request.status,
            answer: answerJSON.objectValue,
            answeredAt: Date()
        )
        await submitRunAnswer(
            request: enrichedRequest,
            answer: answerJSON,
            record: record,
            permissionDecision: nil
        )
    }

    func submissionState(for requestId: String) -> PendingRequestSubmissionState {
        if let state = requestSubmissionStates[requestId] {
            return state
        }
        if let stored = storedAnsweredRequests.first(where: { $0.id == requestId }),
           let reconstructed = AnsweredRequestRecord.reconstruct(from: stored)
        {
            return .answered(reconstructed)
        }
        return .idle
    }

    func submitQuestionAnswer(for request: PendingRunRequest) async {
        if !isStreaming {
            settleSupersededUnacceptedSendIfAny()
        }
        guard !isOffline else {
            requestSubmissionStates[request.id] = .failed(NSLocalizedString("offline.banner", comment: ""))
            requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            return
        }
        guard !submissionState(for: request.id).isSubmitting else { return }

        let draft = questionDraft(for: request)
        guard let answerJSON = draft.buildAnswerJSON() else { return }
        let record = AnsweredRequestRecord.question(entries: draft.summaryEntries())
        await submitRunAnswer(
            request: request,
            answer: answerJSON,
            record: record,
            permissionDecision: nil
        )
    }

    func submitPermissionDecision(
        _ decision: PermissionDecision,
        scope: PermissionApprovalScope = .once,
        for request: PendingRunRequest
    ) async {
        if !isStreaming {
            settleSupersededUnacceptedSendIfAny()
        }
        guard !isOffline else {
            requestSubmissionStates[request.id] = .failed(NSLocalizedString("offline.banner", comment: ""))
            requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            return
        }
        guard !submissionState(for: request.id).isSubmitting else { return }

        let record = AnsweredRequestRecord.permission(decision)
        await submitRunAnswer(
            request: request,
            answer: decision.answerJSON(scope: scope),
            record: record,
            permissionDecision: decision,
            permissionScope: scope
        )
    }

    private func submitRunAnswer(
        request: PendingRunRequest,
        answer: JSONValue,
        record: AnsweredRequestRecord,
        permissionDecision: PermissionDecision?,
        permissionScope: PermissionApprovalScope = .once
    ) async {
        let resolvedRunId = request.runId.isEmpty ? (waitingInputRunId ?? activeRunId ?? "") : request.runId
        guard !resolvedRunId.isEmpty else {
            requestSubmissionStates[request.id] = .failed(NSLocalizedString("chat.hitl.error.submit", comment: ""))
            requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            return
        }

        let startGeneration = chatGeneration
        let targetChatId = chatId
        inlineError = nil
        requestSubmissionStates[request.id] = .submitting(permissionDecision)
        requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)

        do {
            let connection = try await controller.streamClient.answerRunRequest(
                runId: resolvedRunId,
                request: RunAnswerRequest(requestId: request.id, answer: answer)
            )
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }

            isOffline = false
            markRequestLocallyAnswered(request, record: record)
            if permissionDecision == .allow,
               permissionScope != .once,
               request.kind == .permission
            {
                let autoApprovedSiblings = pendingRequests.filter { sibling in
                    PermissionScopePolicy.shouldAutoApproveSibling(
                        sibling,
                        afterApproving: request,
                        runId: resolvedRunId,
                        scope: permissionScope,
                        activeChatBotId: activeBotId,
                        isIncognito: isIncognito
                    )
                }
                for sibling in autoApprovedSiblings {
                    markRequestLocallyAnswered(sibling, record: record)
                }
            }

            let serverWaitingOnMoreRequests = connection.metadata.activeRunId != nil
                && connection.metadata.runId == nil

            if serverWaitingOnMoreRequests {
                // Drain the finished sentinel frame without starting a streaming turn yet.
                // Handle body-stream failures separately from POST rejection so we never overwrite
                // the already-accepted `.answered` record with `.failed`.
                var bodyDrainFailed = false
                do {
                    for try await _ in connection.chunks {}
                } catch {
                    bodyDrainFailed = true
                }
                guard chatGeneration == startGeneration, chatId == targetChatId else { return }

                // Recompute pending requests after drain and never restore a waiting badge if a
                // sibling answer has already started streaming.
                let currentRemainingPending = pendingRequests.filter {
                    $0.runId == resolvedRunId && $0.status == .pending && $0.id != request.id
                }
                if isStreaming {
                    return
                }
                if bodyDrainFailed || currentRemainingPending.isEmpty {
                    await fetchStoredChat(keepStreamingErrorOnFailure: false)
                    guard chatGeneration == startGeneration, chatId == targetChatId else { return }
                    if !hasActivePendingRequests && !isStreaming {
                        await attachIfActiveRun(preferredRunId: resolvedRunId)
                    }
                } else {
                    controller.updateLocalChatWaitingState(chatId: targetChatId, waitingRunId: resolvedRunId)
                }
                return
            }

            controller.updateLocalChatWaitingState(chatId: targetChatId, waitingRunId: nil)
            let effectiveRunId = connection.metadata.effectiveRunId ?? resolvedRunId
            activeRunId = effectiveRunId
            suppressedStoredRunId = resolvedRunId
            streamingTurnStartedAt = Date()
            streamingTurn = StreamingTurnState(
                runId: effectiveRunId,
                runStatus: .running
            )
            isStreaming = true
            controller.recordLocalRunStarted(
                chatId: targetChatId,
                runId: effectiveRunId,
                source: .localSend
            )

            streamTask?.cancel()
            streamAttachGeneration += 1
            let currentStreamGeneration = streamAttachGeneration
            streamTask = Task { @MainActor [weak self] in
                guard let self else { return }
                defer {
                    if self.streamAttachGeneration == currentStreamGeneration {
                        self.streamTask = nil
                    }
                }
                let streamResult = await self.consumeStreamCore(connection)
                if Task.isCancelled { return }

                var transportError = streamResult.transportError
                if !streamResult.receivedAnyChunk {
                    // Server accepted the final answer with an empty [DONE] stream; attach to
                    // GET /api/v1/chats/{id}/stream to receive the resumed run output.
                    do {
                        let attached = try await self.controller.streamClient.attachStream(
                            chatId: targetChatId,
                            runId: effectiveRunId
                        )
                        if !Task.isCancelled,
                           self.chatGeneration == startGeneration,
                           self.chatId == targetChatId,
                           attached.metadata.effectiveRunId != nil
                        {
                            self.activeRunId = attached.metadata.effectiveRunId ?? effectiveRunId
                            let attachResult = await self.consumeStreamCore(attached)
                            if let attachError = attachResult.transportError {
                                transportError = attachError
                            }
                        }
                    } catch {
                        // Fall through to stored chat refresh below so UI reconciles cleanly.
                    }
                }

                if Task.isCancelled { return }
                guard self.chatGeneration == startGeneration, self.chatId == targetChatId else { return }
                self.recordCompletedTurnDuration(
                    runId: self.streamingTurn?.runId ?? effectiveRunId,
                    messageId: self.streamingTurn?.messageId
                )
                self.isStreaming = false
                let hasPendingForRun = self.pendingRequests.contains(where: { $0.runId == effectiveRunId && $0.status == .pending })
                if !hasPendingForRun {
                    // Retain OpenUI receipts until `fetchStoredChat` confirms `storedAnsweredRequests`
                    // has taken over, so a transient refresh failure never drops the submitted receipt.
                    self.locallyAnsweredRequests.removeAll {
                        $0.runId == effectiveRunId && $0.openUISource == nil
                    }
                }
                if let errorText = self.streamingTurn?.errorMessage ?? transportError {
                    self.inlineError = errorText
                    let isConfirmedServerFailure = self.streamingTurn?.errorMessage != nil
                        || self.streamingTurn?.runStatus == .failed
                        || self.streamingTurn?.finishReason == "error"
                    if isConfirmedServerFailure {
                        self.controller.recordRunTerminal(
                            chatId: targetChatId,
                            runId: effectiveRunId,
                            status: .failed,
                            stopReason: self.streamingTurn?.stopReason,
                            errorMessage: errorText,
                            source: .streamError
                        )
                    } else {
                        self.controller.recordRunTransportDrop(
                            chatId: targetChatId,
                            runId: effectiveRunId
                        )
                    }
                } else if self.streamingTurn?.runStatus == .waitingInput || hasPendingForRun {
                    self.controller.updateLocalChatWaitingState(chatId: targetChatId, waitingRunId: effectiveRunId)
                } else {
                    let finalStatus: RunStatus = (self.streamingTurn?.runStatus == .running ? .completed : self.streamingTurn?.runStatus) ?? .completed
                    self.controller.recordRunTerminal(
                        chatId: targetChatId,
                        runId: effectiveRunId,
                        status: finalStatus,
                        stopReason: self.streamingTurn?.stopReason,
                        source: .streamAttach
                    )
                }
                await self.fetchStoredChat(keepStreamingErrorOnFailure: (self.streamingTurn?.errorMessage ?? transportError) != nil)
                if Task.isCancelled { return }
                guard self.chatGeneration == startGeneration, self.chatId == targetChatId else { return }
                if let serverURL = self.controller.activeSession?.serverURL {
                    await self.controller.refreshAuthenticatedSession(for: serverURL)
                }
            }
        } catch {
            guard chatGeneration == startGeneration, chatId == targetChatId else { return }
            if error.isOfflineError {
                isOffline = true
            }
            switch error.errorCode {
            case .unauthorized, .appOutdated:
                requestSubmissionStates[request.id] = .idle
                requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            case .conflict, .notFound:
                requestSubmissionStates[request.id] = .failed(localizedAnswerError(for: error))
                requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
                await fetchStoredChat(keepStreamingErrorOnFailure: false)
            default:
                requestSubmissionStates[request.id] = .failed(localizedAnswerError(for: error))
                requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
            }
        }
    }

    private func markRequestLocallyAnswered(
        _ request: PendingRunRequest,
        record: AnsweredRequestRecord,
        clearDrafts: Bool = true,
        ownerToken: UUID? = nil
    ) {
        requestMutationVersion += 1
        let answered = request.withStatus(.answered)
        requestSubmissionStates[request.id] = .answered(record)
        if let ownerToken {
            speculativeRowOwnerByRequestId[request.id] = ownerToken
            requestSubmissionOwnerByRequestId[request.id] = ownerToken
        } else {
            speculativeRowOwnerByRequestId.removeValue(forKey: request.id)
            requestSubmissionOwnerByRequestId.removeValue(forKey: request.id)
        }
        if clearDrafts {
            questionDrafts.removeValue(forKey: request.id)
            openUIDrafts.removeValue(forKey: request.id)
            seededOpenUIReferenceDates.removeValue(forKey: request.id)
        }

        if let idx = pendingRequests.firstIndex(where: { $0.id == request.id }) {
            pendingRequests[idx] = answered
        }
        if let idx = locallyAnsweredRequests.firstIndex(where: { $0.id == request.id }) {
            locallyAnsweredRequests[idx] = answered
        } else {
            locallyAnsweredRequests.append(answered)
        }
    }

    private func reconcilePendingRequestStates(with serverRequests: [PendingRunRequest]) {
        let activePendingRequests = serverRequests.filter { $0.status == .pending }
        let activePendingById = Dictionary(uniqueKeysWithValues: activePendingRequests.map { ($0.id, $0) })
        let activePendingIds = Set(activePendingById.keys)
        let activeWaitingRunIds = Set(activePendingRequests.map(\.runId))

        // Preserve drafts only for requests that are still pending with an unchanged question layout.
        questionDrafts = questionDrafts.filter { requestId, draft in
            guard let active = activePendingById[requestId], active.kind == .question else {
                return false
            }
            return draft.payload == QuestionRequestPayload.parse(from: active.payload)
        }
        openUIDrafts = openUIDrafts.filter { requestId, _ in
            guard let active = activePendingById[requestId], active.openUISource != nil else {
                return false
            }
            return true
        }
        seededOpenUIReferenceDates = seededOpenUIReferenceDates.filter { requestId, _ in
            activePendingIds.contains(requestId)
        }

        for (ownedRequestId, _) in Array(speculativeRowOwnerByRequestId)
            where !activePendingIds.contains(ownedRequestId)
        {
            speculativeRowOwnerByRequestId.removeValue(forKey: ownedRequestId)
            locallyAnsweredRequests.removeAll { $0.id == ownedRequestId }
        }
        for (ownedRequestId, _) in Array(requestSubmissionOwnerByRequestId)
            where !activePendingIds.contains(ownedRequestId)
        {
            requestSubmissionOwnerByRequestId.removeValue(forKey: ownedRequestId)
            requestSubmissionStates.removeValue(forKey: ownedRequestId)
            locallyAnsweredRequests.removeAll { $0.id == ownedRequestId }
        }

        if !isStreaming {
            for (ownedRequestId, _) in Array(speculativeRowOwnerByRequestId) {
                locallyAnsweredRequests.removeAll { $0.id == ownedRequestId }
            }
            speculativeRowOwnerByRequestId.removeAll()
            for (ownedRequestId, _) in Array(requestSubmissionOwnerByRequestId) {
                requestSubmissionStates.removeValue(forKey: ownedRequestId)
                locallyAnsweredRequests.removeAll { $0.id == ownedRequestId }
            }
            requestSubmissionOwnerByRequestId.removeAll()
            let storedAnsweredIds = Set(storedAnsweredRequests.map(\.id))
            let activeWaitingStoredAnswered = storedAnsweredRequests.filter {
                activeWaitingRunIds.contains($0.runId)
            }
            let activeWaitingStoredAnsweredIds = Set(activeWaitingStoredAnswered.map(\.id))
            // Keep locally answered cards visible while sibling requests on the same run are still waiting,
            // and keep accepted OpenUI receipts until `storedAnsweredRequests` takes over.
            locallyAnsweredRequests.removeAll { answered in
                if activePendingIds.contains(answered.id) || storedAnsweredIds.contains(answered.id) {
                    return true
                }
                if activeWaitingRunIds.contains(answered.runId) {
                    return false
                }
                return answered.openUISource == nil
            }
            let retainedIds = activePendingIds
                .union(locallyAnsweredRequests.map(\.id))
                .union(activeWaitingStoredAnsweredIds)
            requestSubmissionStates = requestSubmissionStates.filter { retainedIds.contains($0.key) }
            for answeredReq in activeWaitingStoredAnswered
                where requestSubmissionStates[answeredReq.id]?.answeredRecord == nil
            {
                if let reconstructed = AnsweredRequestRecord.reconstruct(from: answeredReq) {
                    requestSubmissionStates[answeredReq.id] = .answered(reconstructed)
                }
            }
        }

        let nextWaitingRunId = activePendingRequests.first?.runId
        controller.updateLocalChatWaitingState(chatId: chatId, waitingRunId: nextWaitingRunId)
    }

    private func mergeStreamedPendingRequests(from staging: StreamingTurnState) {
        let events = staging.pendingQuestions + staging.pendingPermissions
        guard !events.isEmpty else { return }

        var addedWaitingRunId: String?
        var mutatedRequests = false
        for event in events {
            guard let request = PendingRunRequest.fromStreamDataEvent(
                event,
                fallbackRunId: staging.runId ?? activeRunId
            ) else {
                continue
            }
            if requestSubmissionStates[request.id]?.answeredRecord != nil {
                continue
            }
            if let existingIndex = pendingRequests.firstIndex(where: { $0.id == request.id }) {
                if pendingRequests[existingIndex].status == .pending,
                   pendingRequests[existingIndex] != request
                {
                    pendingRequests[existingIndex] = request
                    mutatedRequests = true
                }
            } else {
                pendingRequests.append(request)
                addedWaitingRunId = request.runId
                mutatedRequests = true
            }
        }
        if mutatedRequests {
            requestMutationVersion += 1
        }

        if let waitingId = addedWaitingRunId ?? (staging.runStatus == .waitingInput ? (staging.runId ?? activeRunId) : nil),
           !waitingId.isEmpty
        {
            controller.updateLocalChatWaitingState(chatId: chatId, waitingRunId: waitingId)
        }
    }

    private func localizedAnswerError(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return NSLocalizedString("chat.hitl.error.conflict", comment: "")
            case .notFound:
                return NSLocalizedString("chat.hitl.error.not_found", comment: "")
            case .validationError, .badRequest:
                return body.message.isEmpty
                    ? NSLocalizedString("chat.hitl.error.validation", comment: "")
                    : body.message
            default:
                return NSLocalizedString("chat.hitl.error.submit", comment: "")
            }
        case .rateLimited(let retryAfterSeconds, let body):
            if body.isConcurrencyLimit {
                return NSLocalizedString("chat.error.concurrency_limited", comment: "")
            }
            if let seconds = retryAfterSeconds, seconds > 0 {
                return String(
                    format: NSLocalizedString("chat.error.rate_limited_retry_after", comment: ""),
                    Int64(seconds)
                )
            }
            return NSLocalizedString("chat.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("chat.hitl.error.submit", comment: "")
        }
    }

    // MARK: - Stop, Resume & Queue Cancellation

    func stopActiveRun() async {
        guard let runId = activeRunId ?? streamingTurn?.runId else { return }
        _ = try? await controller.apiClient.stopRun(id: runId)
    }

    func resumeInterruptedRun() async {
        guard let runId = interruptedRunId, !isStreaming, !isOffline else { return }
        settleSupersededUnacceptedSendIfAny()
        inlineError = nil
        activeRunId = runId
        suppressedStoredRunId = runId
        streamingTurnStartedAt = Date()
        streamingTurn = StreamingTurnState(
            runId: runId,
            runStatus: .running
        )
        isStreaming = true

        let startChatGeneration = chatGeneration
        streamTask?.cancel()
        streamAttachGeneration += 1
        let expectedStreamGeneration = streamAttachGeneration
        streamTask = Task { @MainActor [weak self] in
            guard let self,
                  !Task.isCancelled,
                  self.chatGeneration == startChatGeneration,
                  self.streamAttachGeneration == expectedStreamGeneration
            else {
                return
            }
            do {
                let connection = try await self.controller.streamClient.resumeRun(runId: runId)
                self.isOffline = false
                self.controller.recordLocalRunStarted(
                    chatId: self.chatId,
                    runId: connection.metadata.effectiveRunId ?? runId,
                    source: .streamAttach
                )
                await self.consumeStream(connection, wasNewChat: false)
            } catch let error as KorgiAPIError {
                self.controller.recordRunTerminal(
                    chatId: self.chatId,
                    runId: runId,
                    status: .interrupted,
                    errorMessage: self.localizedError(for: error),
                    source: .streamError
                )
                self.handleStreamError(error, failedPrompt: nil)
            } catch {
                self.controller.recordRunTerminal(
                    chatId: self.chatId,
                    runId: runId,
                    status: .interrupted,
                    errorMessage: error.localizedDescription,
                    source: .streamError
                )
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

    func cancelFollowUp(_ followUp: PendingFollowUp) async {
        guard !pendingCancelledFollowUpIds.contains(followUp.jobId) else { return }
        let startChatId = chatId
        let startChatGeneration = chatGeneration
        let startSessionGeneration = controller.currentAuthSessionGeneration

        followUpMutationVersion += 1
        pendingCancelledFollowUpIds.insert(followUp.jobId)
        pendingFollowUps.removeAll { $0.jobId == followUp.jobId }
        inlineError = nil

        do {
            _ = try await controller.apiClient.cancelChatFollowUp(
                chatId: startChatId,
                jobId: followUp.jobId
            )
            pendingCancelledFollowUpIds.remove(followUp.jobId)
            guard controller.currentAuthSessionGeneration == startSessionGeneration,
                  chatId == startChatId,
                  chatGeneration == startChatGeneration
            else { return }
            confirmedCancelledFollowUpIds.insert(followUp.jobId)
            followUpMutationVersion += 1
        } catch {
            pendingCancelledFollowUpIds.remove(followUp.jobId)
            guard controller.currentAuthSessionGeneration == startSessionGeneration,
                  chatId == startChatId,
                  chatGeneration == startChatGeneration
            else { return }
            followUpMutationVersion += 1
            if !confirmedCancelledFollowUpIds.contains(followUp.jobId),
               !pendingFollowUps.contains(where: { $0.jobId == followUp.jobId })
            {
                pendingFollowUps.append(followUp)
                pendingFollowUps.sort { lhs, rhs in
                    if lhs.scheduledFor != rhs.scheduledFor {
                        return lhs.scheduledFor < rhs.scheduledFor
                    }
                    return lhs.createdAt < rhs.createdAt
                }
            }
            inlineError = error.localizedDescription
        }
    }

    // MARK: - Per-Chat Model Picker

    func selectModel(_ modelId: String) async {
        let previous = selectedModelId
        let startSessionGeneration = controller.currentAuthSessionGeneration
        selectedModelId = modelId
        guard isExistingChat else { return }

        pendingModelOverride = modelId
        do {
            let response = try await controller.apiClient.setChatModel(id: chatId, modelId: modelId)
            selectedModelId = response.modelId
            pendingModelOverride = nil
            if !isIncognito {
                await controller.updateConfirmedChatModel(
                    id: chatId,
                    modelId: response.modelId,
                    expectedSessionGeneration: startSessionGeneration
                )
            }
            await controller.invalidate(.chatModelChanged(chatId: chatId))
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
        let requestedChatId = chatId
        let startChatGeneration = chatGeneration
        let startGoalVersion = goalMutationVersion
        if let detail = try? await controller.apiClient.getChat(id: requestedChatId) {
            guard chatId == requestedChatId, chatGeneration == startChatGeneration else { return }
            title = detail.title
            if pendingModelOverride == nil {
                selectedModelId = detail.modelId
            }
            if !isGoalActionInFlight && goalMutationVersion == startGoalVersion {
                reconcileGoal(with: detail.activeGoal)
            }
        }
    }

    // MARK: - Stream Consumption (~30 fps Throttled Reducer)

    private func consumeStream(
        _ connection: RunStreamConnection,
        wasNewChat: Bool,
        sentPrompt: String? = nil,
        sentFileParts: [MessagePart] = [],
        sentAsGoal: Bool = false,
        sentQuote: QuotedMessageReference? = nil,
        sentUserMessageId: String? = nil
    ) async {
        let startGeneration = streamAttachGeneration
        defer {
            if streamAttachGeneration == startGeneration {
                streamTask = nil
            }
        }
        let streamResult = await consumeStreamCore(connection)
        if Task.isCancelled { return }

        let streamErrorMessage = streamingTurn?.errorMessage
        let transportError = streamResult.transportError
        let isServerFailedRun = streamingTurn?.runStatus == .failed || streamingTurn?.finishReason == "error"
        let didRunFail = streamErrorMessage != nil || transportError != nil || isServerFailedRun
        let finishedRunId = streamingTurn?.runId ?? activeRunId
        recordCompletedTurnDuration(runId: finishedRunId, messageId: streamingTurn?.messageId)
        isStreaming = false
        if let finishedRunId,
           !pendingRequests.contains(where: { $0.runId == finishedRunId && $0.status == .pending })
        {
            locallyAnsweredRequests.removeAll { $0.runId == finishedRunId && $0.openUISource == nil }
        }

        if didRunFail {
            let streamExplanationText = isServerFailedRun
                ? streamingTurn?.combinedText.trimmingCharacters(in: .whitespacesAndNewlines)
                : nil
            let resolvedErrorText = streamErrorMessage
                ?? transportError
                ?? ((streamExplanationText?.isEmpty == false) ? streamExplanationText : nil)
                ?? NSLocalizedString("chat.error.generic", comment: "")
            if let finishedRunId, !finishedRunId.isEmpty {
                failedTurnErrorByRunId[finishedRunId] = resolvedErrorText
            }
            pendingFailedRunReconciliationId = finishedRunId
            inlineError = resolvedErrorText
            if sentPrompt != nil || !sentFileParts.isEmpty {
                streamFailedPrompt = sentPrompt
                streamFailedFileParts = sentFileParts
                streamFailedGoalMode = sentAsGoal
                streamFailedQuote = sentQuote
                streamFailedUserMessageId = sentUserMessageId
            }
            let isConfirmedServerFailure = streamErrorMessage != nil || isServerFailedRun
            if isConfirmedServerFailure {
                let terminalFailureStatus: RunStatus = switch streamingTurn?.runStatus {
                case .aborted: .aborted
                case .interrupted: .interrupted
                default: .failed
                }
                controller.recordRunTerminal(
                    chatId: chatId,
                    runId: finishedRunId,
                    status: terminalFailureStatus,
                    stopReason: streamingTurn?.stopReason,
                    errorMessage: resolvedErrorText,
                    source: .streamError
                )
            } else {
                controller.recordRunTransportDrop(
                    chatId: chatId,
                    runId: finishedRunId
                )
            }
        } else if streamingTurn?.runStatus == .waitingInput
                    || (finishedRunId != nil && pendingRequests.contains(where: { $0.runId == finishedRunId && $0.status == .pending }))
        {
            if let finishedRunId, !finishedRunId.isEmpty {
                controller.updateLocalChatWaitingState(chatId: chatId, waitingRunId: finishedRunId)
            }
        } else {
            let resolvedStatus: RunStatus = (streamingTurn?.runStatus == .running ? .completed : streamingTurn?.runStatus) ?? .completed
            controller.recordRunTerminal(
                chatId: chatId,
                runId: finishedRunId,
                status: resolvedStatus,
                stopReason: streamingTurn?.stopReason,
                source: .streamAttach
            )
        }

        // On [DONE], refetch GET /api/v1/chats/{id} to replace streamed turn with stored rows
        // carrying full metadata (toolCalls, usage, cost) and latest activeGoal counters.
        if streamResult.receivedAnyChunk || isExistingChat {
            await fetchStoredChat(
                keepStreamingErrorOnFailure: false,
                expectedFailedRunId: didRunFail ? finishedRunId : nil
            )
        }
        if !Task.isCancelled, inlineError == nil, !isStreaming, let cancelled = cancelledSendRetry {
            inlineError = cancelled.errorMessage
        }

        if Task.isCancelled { return }
        await controller.invalidate(
            .turnCompleted(
                chatId: chatId,
                isNewChat: wasNewChat,
                isIncognito: isIncognito,
                botId: activeBotId
            )
        )
        if wasNewChat && !isIncognito {
            scheduleTitleRefresh()
        }

        // If a multi-segment goal is still active, probe /stream in case the next segment
        // already started while we were reconciling the finished segment.
        if !Task.isCancelled,
           activeGoal?.status == .active,
           !isStreaming,
           !isOffline
        {
            await attachIfActiveRun()
        }
    }

    private func consumeStreamCore(_ connection: RunStreamConnection) async -> StreamConsumptionResult {
        var staging = streamingTurn ?? StreamingTurnState(
            runId: connection.metadata.effectiveRunId ?? activeRunId,
            runStatus: .running
        )
        staging.queuedMessages = queuedMessages
        staging.pendingFollowUps = pendingFollowUps
        staging.cancelledFollowUpIds = []
        staging.hasReceivedFollowUpEvent = false
        var lastCommitTime = DispatchTime.now().uptimeNanoseconds
        var hasUncommittedDelta = false
        var hasPendingGoalUpdate = false
        var receivedAnyChunk = false
        var transportError: String?

        do {
            for try await chunk in connection.chunks {
                if Task.isCancelled {
                    return StreamConsumptionResult(receivedAnyChunk: receivedAnyChunk, transportError: nil)
                }
                receivedAnyChunk = true
                ChatStreamReducer.reduce(&staging, chunk: chunk)
                hasUncommittedDelta = true
                if case .data(let type, _, _) = chunk, type == "data-goal" {
                    hasPendingGoalUpdate = true
                }

                let shouldFlushImmediately: Bool
                switch chunk {
                case .finish, .error, .start, .toolInputAvailable, .toolOutputAvailable:
                    shouldFlushImmediately = true
                case .data(let type, _, _) where type == "data-run-status" || type == "data-queued-message" || type == "data-follow-up" || type == "data-compaction" || type == "data-question" || type == "data-permission" || type == "data-file" || type == "data-goal" || type == "data-todo" || type == "data-step" || type == "data-subagent" || type == "data-bot-call":
                    shouldFlushImmediately = true
                default:
                    let now = DispatchTime.now().uptimeNanoseconds
                    shouldFlushImmediately = (now - lastCommitTime) >= Self.frameIntervalNanoseconds
                }

                if shouldFlushImmediately {
                    commitStagingState(staging, applyGoalUpdate: hasPendingGoalUpdate)
                    lastCommitTime = DispatchTime.now().uptimeNanoseconds
                    hasUncommittedDelta = false
                    hasPendingGoalUpdate = false
                }
            }

            if hasUncommittedDelta {
                commitStagingState(staging, applyGoalUpdate: hasPendingGoalUpdate)
            }
        } catch {
            if !Task.isCancelled {
                transportError = error.localizedDescription
            }
        }

        return StreamConsumptionResult(receivedAnyChunk: receivedAnyChunk, transportError: transportError)
    }

    private func commitStagingState(_ staging: StreamingTurnState, applyGoalUpdate: Bool) {
        streamingTurn = staging
        if let runId = staging.runId {
            activeRunId = runId
        }
        if streamingThoughtDurationSeconds == nil, let startedAt = streamingTurnStartedAt {
            let presentation = AssistantTurnPresentation.from(
                streamingTurn: staging,
                knownBots: controller.cachedBots
            )
            let liveStatus = ChatStatusUpdateFormatter.resolve(
                from: presentation,
                turn: staging
            )
            if liveStatus == nil, presentation.hasActivityDetails {
                streamingThoughtDurationSeconds = max(
                    1,
                    Int(Date().timeIntervalSince(startedAt).rounded())
                )
            }
        }
        controller.recordRunHeartbeat(chatId: chatId, runId: staging.runId ?? activeRunId)
        queuedMessages = staging.queuedMessages
        if staging.hasReceivedFollowUpEvent {
            confirmedCancelledFollowUpIds.formUnion(staging.cancelledFollowUpIds)
            pendingFollowUps = staging.pendingFollowUps.filter {
                !pendingCancelledFollowUpIds.contains($0.jobId)
                    && !confirmedCancelledFollowUpIds.contains($0.jobId)
            }
            followUpMutationVersion += 1
        }
        if staging.hasReceivedTodos || !staging.todos.isEmpty {
            todos = staging.todos
        }
        if applyGoalUpdate, let streamedGoal = staging.activeGoal {
            applyLiveGoalDetail(streamedGoal)
        }
        mergeStreamedPendingRequests(from: staging)
    }

    // MARK: - Reload & Attach

    private enum StreamAttachProbeResult {
        case active(RunStreamConnection, runId: String)
        case noActiveRun
        case failed
        case cancelled
    }

    private func probeAttachStream(
        chatId requestedChatId: String,
        startChatGeneration: Int,
        expectedStreamGeneration: Int,
        retryTransientOfflineOnce: Bool
    ) async -> StreamAttachProbeResult {
        for attempt in 0..<2 {
            if Task.isCancelled
                || chatId != requestedChatId
                || chatGeneration != startChatGeneration
                || streamAttachGeneration != expectedStreamGeneration
            {
                return .cancelled
            }
            do {
                let connection = try await controller.streamClient.attachStream(
                    chatId: requestedChatId,
                    runId: nil
                )
                if Task.isCancelled
                    || chatId != requestedChatId
                    || chatGeneration != startChatGeneration
                    || streamAttachGeneration != expectedStreamGeneration
                {
                    return .cancelled
                }
                if let attachedRunId = connection.metadata.effectiveRunId {
                    return .active(connection, runId: attachedRunId)
                }
                return .noActiveRun
            } catch let error {
                if Task.isCancelled
                    || chatId != requestedChatId
                    || chatGeneration != startChatGeneration
                    || streamAttachGeneration != expectedStreamGeneration
                {
                    return .cancelled
                }
                if attempt == 0, retryTransientOfflineOnce, error.isOfflineError {
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled,
                          chatId == requestedChatId,
                          chatGeneration == startChatGeneration,
                          streamAttachGeneration == expectedStreamGeneration
                    else {
                        return .cancelled
                    }
                    continue
                }
                return .failed
            }
        }
        return .failed
    }

    private func reloadChatAndAttachIfActive(retryTransientOfflineOnce: Bool = false) async {
        isLoadingChat = storedMessages.isEmpty
        defer { isLoadingChat = false }

        let requestedChatId = chatId
        let startChatGeneration = chatGeneration
        streamTask?.cancel()
        streamAttachGeneration += 1
        let expectedStreamGeneration = streamAttachGeneration

        async let attachTask = probeAttachStream(
            chatId: requestedChatId,
            startChatGeneration: startChatGeneration,
            expectedStreamGeneration: expectedStreamGeneration,
            retryTransientOfflineOnce: retryTransientOfflineOnce
        )
        async let fetchTask = fetchStoredChat(
            keepStreamingErrorOnFailure: false,
            retryTransientOfflineOnce: retryTransientOfflineOnce,
            allowClearingStreamingTurn: false
        )

        let probeResult = await attachTask
        let fetchedOK = await fetchTask

        guard !Task.isCancelled,
              chatId == requestedChatId,
              chatGeneration == startChatGeneration,
              streamAttachGeneration == expectedStreamGeneration
        else {
            return
        }

        switch probeResult {
        case .active(let connection, let attachedRunId):
            let hasPromptForRun = storedMessages.contains(where: {
                $0.runId == attachedRunId || $0.id == attachedRunId
            }) || pendingUserMessageEntries.contains(where: {
                $0.message.id == attachedRunId || $0.runId == attachedRunId
            })
            if !fetchedOK && !hasPromptForRun {
                _ = await fetchStoredChat(
                    keepStreamingErrorOnFailure: false,
                    retryTransientOfflineOnce: false,
                    allowClearingStreamingTurn: false
                )
                guard !Task.isCancelled,
                      chatId == requestedChatId,
                      chatGeneration == startChatGeneration,
                      streamAttachGeneration == expectedStreamGeneration
                else {
                    return
                }
            }
            isOffline = false
            activeRunId = attachedRunId
            suppressedStoredRunId = attachedRunId
            isStreaming = true
            streamingTurnStartedAt = Date()
            streamingTurn = StreamingTurnState(
                runId: attachedRunId,
                runStatus: .running
            )
            controller.recordLocalRunStarted(
                chatId: requestedChatId,
                runId: attachedRunId,
                source: .streamAttach
            )
            streamTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.consumeStream(connection, wasNewChat: false)
            }

        case .noActiveRun:
            controller.recordNoActiveRunOnAttach(chatId: requestedChatId)
            isStreaming = false
            streamingTurn = nil

        case .failed:
            // Attach failed transiently; leave run state eligible for watchdog/reconnect reconciliation.
            isStreaming = false
            streamingTurn = nil

        case .cancelled:
            return
        }
    }

    private func attachIfActiveRun(preferredRunId: String? = nil) async {
        // Probe GET /api/v1/chats/{id}/stream to attach if a run is active on the server
        let initiatingChatId = chatId
        let startChatGeneration = chatGeneration
        streamTask?.cancel()
        streamAttachGeneration += 1
        let expectedStreamGeneration = streamAttachGeneration
        streamTask = Task { @MainActor [weak self] in
            guard let self,
                  !Task.isCancelled,
                  self.chatGeneration == startChatGeneration,
                  self.streamAttachGeneration == expectedStreamGeneration
            else {
                return
            }
            do {
                let connection = try await self.controller.streamClient.attachStream(
                    chatId: initiatingChatId,
                    runId: preferredRunId
                )
                guard !Task.isCancelled,
                      self.chatId == initiatingChatId,
                      self.chatGeneration == startChatGeneration,
                      self.streamAttachGeneration == expectedStreamGeneration
                else {
                    return
                }
                guard let attachedRunId = connection.metadata.effectiveRunId else {
                    // Empty [DONE] stream: confirmed no active run
                    self.controller.recordNoActiveRunOnAttach(chatId: initiatingChatId)
                    return
                }
                self.activeRunId = attachedRunId
                self.suppressedStoredRunId = preferredRunId ?? attachedRunId
                self.isStreaming = true
                self.streamingTurnStartedAt = Date()
                self.streamingTurn = StreamingTurnState(
                    runId: attachedRunId,
                    runStatus: .running
                )
                self.controller.recordLocalRunStarted(
                    chatId: initiatingChatId,
                    runId: attachedRunId,
                    source: .streamAttach
                )
                await self.consumeStream(connection, wasNewChat: false)
            } catch {
                // Attach failure does not wipe stored messages or mark server run ended
                self.isStreaming = false
            }
        }
    }

    private func applyConfirmedDetailSnapshot(_ detail: ChatDetail) {
        isOffline = false
        isExistingChat = true
        hasLoadedChatFromServer = true
        if activeBotId != nil,
           detail.title == Self.newChatPlaceholderTitle,
           let botName = activeBot?.name,
           !botName.isEmpty
        {
            title = botName
        } else {
            title = detail.title
        }
        isIncognito = detail.isIncognito
        activeBotId = detail.botId
        if let botId = detail.botId {
            activeBot = controller.cachedBots.first(where: { $0.id == botId })
        } else {
            activeBot = nil
        }
        if pendingModelOverride == nil {
            selectedModelId = detail.modelId
        }
        let merged = ChatMessagePagination.mergeLatestPage(
            existing: storedMessages,
            existingHasMore: hasMoreMessages,
            existingNextCursor: nextMessageCursor,
            latest: detail
        )
        storedMessages = merged.messages
        hasMoreMessages = merged.hasMore
        nextMessageCursor = merged.nextCursor
        let confirmedIds = Set(storedMessages.map(\.id))
        if !pendingUserMessageEntries.isEmpty {
            pendingUserMessageEntries.removeAll { confirmedIds.contains($0.message.id) }
        }
        reconcileConfirmedCancelledSends(confirmedMessageIds: confirmedIds)
        queuedMessages = detail.queuedMessages
        pendingFollowUps = detail.pendingFollowUps.filter {
            !pendingCancelledFollowUpIds.contains($0.jobId)
                && !confirmedCancelledFollowUpIds.contains($0.jobId)
        }
        todos = detail.todos
        pendingRequests = detail.pendingRequests
        storedAnsweredRequests = detail.answeredRequests
        reconcilePendingRequestStates(with: detail.pendingRequests)
        if !isGoalActionInFlight {
            reconcileGoal(with: detail.activeGoal)
        }
    }

    @discardableResult
    private func fetchStoredChat(
        keepStreamingErrorOnFailure: Bool,
        expectedFailedRunId: String? = nil,
        retryTransientOfflineOnce: Bool = false,
        allowClearingStreamingTurn: Bool = true
    ) async -> Bool {
        var hasRetriedOffline = false
        for attempt in 0..<2 {
            let requestedChatId = chatId
            let startSessionGeneration = controller.currentAuthSessionGeneration
            let startChatGeneration = chatGeneration
            let startBookmarkVersion = bookmarkMutationVersion
            let startRequestVersion = requestMutationVersion
            let startGoalVersion = goalMutationVersion
            let startFollowUpVersion = followUpMutationVersion
            let startStreamGeneration = streamAttachGeneration
            let fetchVersion = controller.beginChatDetailFetch(for: requestedChatId)
            do {
                let detail = try await controller.apiClient.getChat(id: requestedChatId)
                guard controller.currentAuthSessionGeneration == startSessionGeneration,
                      chatId == requestedChatId,
                      chatGeneration == startChatGeneration
                else {
                    return false
                }
                if bookmarkMutationVersion != startBookmarkVersion || !pendingBookmarkMessageIds.isEmpty {
                    // Discard stale fetch so an older snapshot cannot restore removed bookmarks
                    // or write stale bookmark state into offline cache.
                    if streamingTurn != nil && attempt == 0 && pendingBookmarkMessageIds.isEmpty {
                        continue
                    }
                    return false
                }

                let hasInFlightRequestSubmission = requestSubmissionStates.values.contains { $0.isSubmitting }
                let requestSnapshotStale = requestMutationVersion != startRequestVersion || hasInFlightRequestSubmission
                if requestSnapshotStale && attempt == 0 && !hasInFlightRequestSubmission {
                    // A local answer or streamed request updated while this GET was in flight;
                    // refetch so we reconcile against a post-mutation server snapshot.
                    continue
                }

                isOffline = false
                isExistingChat = true
                hasLoadedChatFromServer = true
                title = detail.title
                isIncognito = detail.isIncognito
                activeBotId = detail.botId
                if let botId = detail.botId {
                    activeBot = controller.cachedBots.first(where: { $0.id == botId })
                } else {
                    activeBot = nil
                }
                if pendingModelOverride == nil {
                    selectedModelId = detail.modelId
                }
                let merged = ChatMessagePagination.mergeLatestPage(
                    existing: storedMessages,
                    existingHasMore: hasMoreMessages,
                    existingNextCursor: nextMessageCursor,
                    latest: detail
                )
                storedMessages = merged.messages
                hasMoreMessages = merged.hasMore
                nextMessageCursor = merged.nextCursor
                let confirmedIds = Set(storedMessages.map(\.id))
                if !pendingUserMessageEntries.isEmpty {
                    pendingUserMessageEntries.removeAll { confirmedIds.contains($0.message.id) }
                }
                reconcileConfirmedCancelledSends(confirmedMessageIds: confirmedIds)
                let reconcileRunId = expectedFailedRunId ?? pendingFailedRunReconciliationId
                if let reconcileRunId,
                   storedMessages.last?.runId == reconcileRunId,
                   storedMessages.last?.isFailedAssistantTurn == true
                {
                    inlineError = cancelledSendRetry?.errorMessage
                    streamFailedPrompt = nil
                    streamFailedFileParts = []
                    streamFailedGoalMode = false
                    streamFailedUserMessageId = nil
                    pendingFailedRunReconciliationId = nil
                }
                queuedMessages = detail.queuedMessages
                let followUpSnapshotStale = followUpMutationVersion != startFollowUpVersion || !pendingCancelledFollowUpIds.isEmpty
                if !followUpSnapshotStale {
                    let serverJobIds = Set(detail.pendingFollowUps.map(\.jobId))
                    confirmedCancelledFollowUpIds = confirmedCancelledFollowUpIds.intersection(serverJobIds)
                    pendingFollowUps = detail.pendingFollowUps.filter {
                        !confirmedCancelledFollowUpIds.contains($0.jobId)
                    }
                }
                todos = detail.todos
                if !requestSnapshotStale {
                    pendingRequests = detail.pendingRequests
                    storedAnsweredRequests = detail.answeredRequests
                    reconcilePendingRequestStates(with: detail.pendingRequests)
                }
                let goalSnapshotStale = goalMutationVersion != startGoalVersion || isGoalActionInFlight
                if !goalSnapshotStale {
                    reconcileGoal(with: detail.activeGoal)
                }
                let canClearStreamingTurn = allowClearingStreamingTurn
                    && streamAttachGeneration == startStreamGeneration
                    && !isStreaming
                if canClearStreamingTurn {
                    if !keepStreamingErrorOnFailure {
                        streamingTurn = nil
                    } else if storedMessages.last?.role == .assistant {
                        streamingTurn = nil
                    }
                }
                if let botId = detail.botId, controller.confirmedDeletedBotIds.contains(botId) {
                    if let serverURL = controller.activeSession?.serverURL {
                        try? await controller.offlineCache.deleteChat(id: detail.id, for: serverURL)
                    }
                    controller.clearChatTruth(chatId: detail.id)
                    resetForNewChat()
                    return false
                }
                let detailToCache: ChatDetail
                if goalSnapshotStale {
                    let currentNonTerminalGoal = (activeGoal?.status.isNonTerminal == true) ? activeGoal : nil
                    detailToCache = ChatDetail(
                        id: detail.id,
                        botId: detail.botId,
                        title: detail.title,
                        modelId: detail.modelId,
                        isIncognito: detail.isIncognito,
                        pinnedAt: detail.pinnedAt,
                        createdAt: detail.createdAt,
                        updatedAt: detail.updatedAt,
                        messages: detail.messages,
                        hasMoreMessages: detail.hasMoreMessages,
                        nextCursor: detail.nextCursor,
                        pendingRequests: detail.pendingRequests,
                        answeredRequests: detail.answeredRequests,
                        queuedMessages: detail.queuedMessages,
                        pendingFollowUps: detail.pendingFollowUps,
                        todos: detail.todos,
                        activeGoal: currentNonTerminalGoal
                    )
                } else {
                    detailToCache = detail
                }
                await controller.commitConfirmedChatDetail(
                    detailToCache,
                    fetchedAtVersion: fetchVersion,
                    expectedSessionGeneration: startSessionGeneration,
                    persistToOfflineCache: !detail.isIncognito
                )
                guard controller.currentAuthSessionGeneration == startSessionGeneration,
                      chatId == requestedChatId,
                      chatGeneration == startChatGeneration
                else {
                    return false
                }
                return true
            } catch let error {
                if error.isOfflineError {
                    if retryTransientOfflineOnce && !hasRetriedOffline {
                        hasRetriedOffline = true
                        try? await Task.sleep(for: .milliseconds(350))
                        guard !Task.isCancelled,
                              controller.currentAuthSessionGeneration == startSessionGeneration,
                              chatId == requestedChatId,
                              chatGeneration == startChatGeneration
                        else {
                            return false
                        }
                        continue
                    }
                    guard controller.currentAuthSessionGeneration == startSessionGeneration,
                          chatId == requestedChatId,
                          chatGeneration == startChatGeneration
                    else {
                        return false
                    }
                    isOffline = true
                    if storedMessages.isEmpty {
                        await loadFromCacheIfAllowed()
                    }
                }
                return false
            }
        }
        return false
    }

    private func reconcileGoal(with serverGoal: GoalDetail?) {
        goalMutationVersion += 1
        if let serverGoal {
            pendingTerminalGoalHydrationId = nil
            if activeGoal?.id != serverGoal.id || !serverGoal.status.isTerminal {
                dismissedTerminalGoalId = nil
            }
            activeGoal = serverGoal
            activeGoalId = serverGoal.id
            activeGoalStatus = serverGoal.status.rawValue
            if serverGoal.status.isActiveOrWaiting {
                goalModeEnabled = false
            }
            controller.updateLocalChatGoalStatus(chatId: chatId, goal: serverGoal)
            return
        }

        // `ChatDetail.activeGoal` only returns non-terminal goals (`active`, `waiting_input`, `paused`).
        // If we already have a terminal goal detail on screen, keep it visible until dismissed.
        if let current = activeGoal, current.status.isTerminal {
            pendingTerminalGoalHydrationId = nil
            controller.updateLocalChatGoalStatus(chatId: chatId, goal: current)
            return
        }

        // Server no longer reports a non-terminal goal: clear live status/controls immediately so
        // stale Pause/Cancel buttons cannot linger if terminal hydration fails, while retaining
        // `pendingTerminalGoalHydrationId` across background/foreground task cancellation until
        // terminal hydration finishes or a newer goal supersedes it.
        let knownGoalId = activeGoal?.id ?? activeGoalId ?? pendingTerminalGoalHydrationId
        activeGoal = nil
        activeGoalId = nil
        activeGoalStatus = nil
        pendingTerminalGoalHydrationId = (knownGoalId?.isEmpty == false) ? knownGoalId : nil
        controller.updateLocalChatGoalStatus(chatId: chatId, goal: nil)

        if let knownGoalId, !knownGoalId.isEmpty {
            let expectedGeneration = chatGeneration
            let expectedChatId = chatId
            goalMetadataTask?.cancel()
            goalMetadataTask = Task { @MainActor [weak self] in
                guard let self,
                      !Task.isCancelled,
                      self.chatGeneration == expectedGeneration,
                      self.chatId == expectedChatId
                else {
                    return
                }
                await self.refreshGoalDetail(id: knownGoalId)
            }
        }
    }

    private func loadFromCacheIfAllowed() async {
        guard !isIncognito, let serverURL = controller.activeSession?.serverURL else { return }
        if let cached = try? await controller.offlineCache.loadChatDetail(id: chatId, for: serverURL) {
            if let botId = cached.botId, controller.confirmedDeletedBotIds.contains(botId) {
                try? await controller.offlineCache.deleteChat(id: chatId, for: serverURL)
                return
            }
            title = cached.title
            selectedModelId = cached.modelId
            activeBotId = cached.botId
            if let botId = cached.botId {
                activeBot = controller.cachedBots.first(where: { $0.id == botId })
            } else {
                activeBot = nil
            }
            let merged = ChatMessagePagination.mergeLatestPage(
                existing: storedMessages,
                existingHasMore: hasMoreMessages,
                existingNextCursor: nextMessageCursor,
                latest: cached
            )
            storedMessages = merged.messages
            hasMoreMessages = merged.hasMore
            nextMessageCursor = merged.nextCursor
            queuedMessages = cached.queuedMessages
            pendingFollowUps = cached.pendingFollowUps
            todos = cached.todos
            pendingRequests = cached.pendingRequests
            storedAnsweredRequests = cached.answeredRequests
            reconcilePendingRequestStates(with: cached.pendingRequests)
            if activeGoal == nil, let cachedGoal = cached.activeGoal {
                activeGoal = cachedGoal
                activeGoalId = cachedGoal.id
                activeGoalStatus = cachedGoal.status.rawValue
            }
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
                    await self.controller.invalidate(.chatTitleUpdated(chatId: self.chatId))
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

    private func handleStreamError(
        _ error: KorgiAPIError,
        failedPrompt: String?,
        failedFileParts: [MessagePart] = [],
        failedGoalMode: Bool = false,
        failedQuote: QuotedMessageReference? = nil,
        failedUserMessageId: String? = nil
    ) {
        isStreaming = false
        streamTask = nil
        if error.isOfflineError {
            isOffline = true
        }
        inlineError = localizedError(for: error)
        streamFailedPrompt = failedPrompt
        streamFailedFileParts = failedFileParts
        streamFailedGoalMode = failedGoalMode
        streamFailedQuote = failedQuote
        streamFailedUserMessageId = failedUserMessageId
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
        case .rateLimited(let retryAfterSeconds, let body):
            if body.isConcurrencyLimit {
                return NSLocalizedString("chat.error.concurrency_limited", comment: "")
            }
            if let seconds = retryAfterSeconds, seconds > 0 {
                return String(
                    format: NSLocalizedString("chat.error.rate_limited_retry_after", comment: ""),
                    Int64(seconds)
                )
            }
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
