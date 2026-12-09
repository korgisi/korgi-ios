import Foundation

/// An unconfirmed user message kept strictly in memory until the server's `ChatDetail` includes it.
public struct PendingUserMessageEntry: Equatable, Sendable {
    public let message: ChatMessage
    public let afterStoredMessageId: String?
    public let runId: String?

    public init(
        message: ChatMessage,
        afterStoredMessageId: String? = nil,
        runId: String? = nil
    ) {
        self.message = message
        self.afterStoredMessageId = afterStoredMessageId
        self.runId = runId
    }
}

/// Origin of a run lifecycle transition recorded in `ChatTruthStore`.
public enum RunTruthSource: Equatable, Hashable, Sendable {
    case localSend
    case streamAttach
    case realtimeEvent
    case serverReconcile
    case streamError
}

/// Authoritative in-memory snapshot of a chat's active or waiting run.
public struct ChatRunTruth: Equatable, Sendable {
    public let runId: String
    public let chatId: String
    public let status: RunStatus
    public let stopReason: String?
    public let errorMessage: String?
    public let startedAt: Date
    public let lastConfirmedAt: Date
    public let unreachableSince: Date?
    public let source: RunTruthSource

    public init(
        runId: String,
        chatId: String,
        status: RunStatus,
        stopReason: String? = nil,
        errorMessage: String? = nil,
        startedAt: Date,
        lastConfirmedAt: Date,
        unreachableSince: Date? = nil,
        source: RunTruthSource
    ) {
        self.runId = runId
        self.chatId = chatId
        self.status = status
        self.stopReason = stopReason
        self.errorMessage = errorMessage
        self.startedAt = startedAt
        self.lastConfirmedAt = lastConfirmedAt
        self.unreachableSince = unreachableSince
        self.source = source
    }
}

/// Centralized in-memory source of truth for per-chat details, unconfirmed user messages,
/// staleness tracking, and active run states across drawer/list views and open chat screens.
public struct ChatTruthStore: Sendable {
    private static let maxTrackedTerminalRunsPerChat = 32

    public let maxCachedDetails: Int
    public private(set) var confirmedDetailsByChatId: [String: ChatDetail] = [:]
    public private(set) var pendingUserMessagesByChatId: [String: [PendingUserMessageEntry]] = [:]
    public private(set) var runStatesByChatId: [String: ChatRunTruth] = [:]
    public private(set) var terminalRunIdsByChatId: [String: [String]] = [:]
    public private(set) var unreachableRunIdsByChatId: [String: String] = [:]
    public private(set) var detailStalenessVersionByChatId: [String: Int] = [:]
    public private(set) var freshDetailVersionByChatId: [String: Int] = [:]
    public private(set) var committedDetailVersionByChatId: [String: Int] = [:]
    public private(set) var runMutationVersionByChatId: [String: Int] = [:]
    private var detailAccessOrder: [String] = []

    public init(maxCachedDetails: Int = AppConstants.defaultMaxCachedChats) {
        self.maxCachedDetails = max(0, maxCachedDetails)
    }

    // MARK: - Confirmed Detail & Staleness

    public func confirmedDetail(for chatId: String) -> ChatDetail? {
        confirmedDetailsByChatId[chatId]
    }

    public func isDetailStale(for chatId: String) -> Bool {
        guard let currentVersion = detailStalenessVersionByChatId[chatId] else {
            return false
        }
        return freshDetailVersionByChatId[chatId] != currentVersion
    }

    public func hasFreshDetail(for chatId: String) -> Bool {
        confirmedDetailsByChatId[chatId] != nil && !isDetailStale(for: chatId)
    }

    public mutating func markDetailStale(chatId: String) {
        detailStalenessVersionByChatId[chatId, default: 0] += 1
    }

    public func beginDetailFetch(chatId: String) -> Int {
        detailStalenessVersionByChatId[chatId, default: 0]
    }

    @discardableResult
    public mutating func commitConfirmedDetail(_ detail: ChatDetail, fetchedAtVersion: Int) -> Bool {
        if let committedVersion = committedDetailVersionByChatId[detail.id],
           fetchedAtVersion < committedVersion
        {
            return false
        }

        let confirmedIds = Set(detail.messages.map(\.id))
        if var entries = pendingUserMessagesByChatId[detail.id] {
            entries.removeAll { confirmedIds.contains($0.message.id) }
            if entries.isEmpty {
                pendingUserMessagesByChatId.removeValue(forKey: detail.id)
            } else {
                pendingUserMessagesByChatId[detail.id] = entries
            }
        }

        committedDetailVersionByChatId[detail.id] = fetchedAtVersion

        if detail.isIncognito || maxCachedDetails == 0 {
            confirmedDetailsByChatId.removeValue(forKey: detail.id)
            detailAccessOrder.removeAll { $0 == detail.id }
            freshDetailVersionByChatId.removeValue(forKey: detail.id)
            return true
        }

        confirmedDetailsByChatId[detail.id] = detail
        detailAccessOrder.removeAll { $0 == detail.id }
        detailAccessOrder.append(detail.id)

        if detailStalenessVersionByChatId[detail.id, default: 0] == fetchedAtVersion {
            freshDetailVersionByChatId[detail.id] = fetchedAtVersion
        }

        while detailAccessOrder.count > maxCachedDetails {
            let evictedId = detailAccessOrder.removeFirst()
            confirmedDetailsByChatId.removeValue(forKey: evictedId)
            freshDetailVersionByChatId.removeValue(forKey: evictedId)
        }
        return true
    }

    public mutating func touchConfirmedDetail(chatId: String) {
        guard confirmedDetailsByChatId[chatId] != nil else { return }
        detailAccessOrder.removeAll { $0 == chatId }
        detailAccessOrder.append(chatId)
    }

    /// Evicts cached full transcripts under iOS memory pressure while preserving active chats,
    /// staleness versions, unconfirmed pending user messages, and live run state.
    public mutating func evictCachedDetails(keeping retainedChatIds: Set<String> = []) {
        for chatId in Array(confirmedDetailsByChatId.keys) where !retainedChatIds.contains(chatId) {
            confirmedDetailsByChatId.removeValue(forKey: chatId)
            freshDetailVersionByChatId.removeValue(forKey: chatId)
        }
        detailAccessOrder.removeAll { !retainedChatIds.contains($0) || confirmedDetailsByChatId[$0] == nil }
    }

    // MARK: - Pending User Messages (In-Memory Only)

    public mutating func recordPendingUserMessage(chatId: String, entry: PendingUserMessageEntry) {
        var entries = pendingUserMessagesByChatId[chatId] ?? []
        if let existingIndex = entries.firstIndex(where: { $0.message.id == entry.message.id }) {
            entries[existingIndex] = entry
        } else {
            entries.append(entry)
        }
        pendingUserMessagesByChatId[chatId] = entries
    }

    public mutating func removePendingUserMessage(chatId: String, messageId: String) {
        guard var entries = pendingUserMessagesByChatId[chatId] else { return }
        entries.removeAll { $0.message.id == messageId }
        if entries.isEmpty {
            pendingUserMessagesByChatId.removeValue(forKey: chatId)
        } else {
            pendingUserMessagesByChatId[chatId] = entries
        }
    }

    public func pendingUserMessages(for chatId: String) -> [PendingUserMessageEntry] {
        pendingUserMessagesByChatId[chatId] ?? []
    }

    // MARK: - Run Truth

    public func isChatRunning(_ chatId: String) -> Bool {
        runStatesByChatId[chatId]?.status == .running
    }

    public func runningRunId(for chatId: String) -> String? {
        guard let state = runStatesByChatId[chatId], state.status == .running else {
            return nil
        }
        return state.runId
    }

    public var hasRunningChats: Bool {
        runStatesByChatId.values.contains { $0.status == .running }
    }

    public func runMutationVersion(for chatId: String) -> Int {
        runMutationVersionByChatId[chatId, default: 0]
    }

    public func needsRunHeartbeat(
        chatId: String,
        runId: String?,
        now: Date = Date(),
        minInterval: TimeInterval
    ) -> Bool {
        guard let current = runStatesByChatId[chatId], current.status == .running else {
            return false
        }
        if let runId, !runId.isEmpty, current.runId != runId {
            return false
        }
        if current.unreachableSince != nil {
            return true
        }
        return now.timeIntervalSince(current.lastConfirmedAt) >= minInterval
    }

    @discardableResult
    public mutating func recordRunStarted(
        chatId: String,
        runId: String,
        source: RunTruthSource,
        now: Date = Date()
    ) -> Bool {
        if let terminalIds = terminalRunIdsByChatId[chatId], terminalIds.contains(runId) {
            return false
        }

        unreachableRunIdsByChatId.removeValue(forKey: chatId)
        let existing = runStatesByChatId[chatId]
        let startedAt = (existing?.runId == runId ? existing?.startedAt : nil) ?? now
        runStatesByChatId[chatId] = ChatRunTruth(
            runId: runId,
            chatId: chatId,
            status: .running,
            stopReason: nil,
            errorMessage: nil,
            startedAt: startedAt,
            lastConfirmedAt: now,
            unreachableSince: nil,
            source: source
        )
        runMutationVersionByChatId[chatId, default: 0] += 1
        markDetailStale(chatId: chatId)
        return true
    }

    public mutating func recordRunHeartbeat(
        chatId: String,
        runId: String?,
        now: Date = Date()
    ) {
        guard let current = runStatesByChatId[chatId] else { return }
        if let runId, !runId.isEmpty, current.runId != runId {
            return
        }
        runStatesByChatId[chatId] = ChatRunTruth(
            runId: current.runId,
            chatId: current.chatId,
            status: current.status,
            stopReason: current.stopReason,
            errorMessage: current.errorMessage,
            startedAt: current.startedAt,
            lastConfirmedAt: now,
            unreachableSince: nil,
            source: current.source
        )
    }

    public mutating func recordRunWaitingInput(
        chatId: String,
        runId: String,
        source: RunTruthSource,
        now: Date = Date()
    ) {
        unreachableRunIdsByChatId.removeValue(forKey: chatId)
        let existing = runStatesByChatId[chatId]
        let startedAt = (existing?.runId == runId ? existing?.startedAt : nil) ?? now
        runStatesByChatId[chatId] = ChatRunTruth(
            runId: runId,
            chatId: chatId,
            status: .waitingInput,
            stopReason: nil,
            errorMessage: nil,
            startedAt: startedAt,
            lastConfirmedAt: now,
            unreachableSince: nil,
            source: source
        )
        runMutationVersionByChatId[chatId, default: 0] += 1
        markDetailStale(chatId: chatId)
    }

    /// Clears a waiting-input state without marking the run ID as terminally completed so the
    /// same run ID can resume immediately when the user answers the final pending request.
    public mutating func clearWaitingInput(chatId: String, runId: String? = nil) {
        guard let current = runStatesByChatId[chatId], current.status == .waitingInput else {
            return
        }
        if let runId, !runId.isEmpty, current.runId != runId {
            return
        }
        runStatesByChatId.removeValue(forKey: chatId)
        runMutationVersionByChatId[chatId, default: 0] += 1
    }

    /// Records a client-side transport drop where the server run outcome is unknown: clears the
    /// active spinner without blacklisting the run ID, and tracks it for reconnect reconciliation.
    public mutating func recordRunTransportInterrupted(chatId: String, runId: String?) {
        let resolvedRunId = (runId?.isEmpty == false ? runId : nil) ?? runStatesByChatId[chatId]?.runId
        if let current = runStatesByChatId[chatId],
           resolvedRunId == nil || current.runId == resolvedRunId || current.runId.isEmpty
        {
            runStatesByChatId.removeValue(forKey: chatId)
        }
        if let resolvedRunId, !resolvedRunId.isEmpty {
            unreachableRunIdsByChatId[chatId] = resolvedRunId
        }
        runMutationVersionByChatId[chatId, default: 0] += 1
        markDetailStale(chatId: chatId)
    }

    public mutating func recordRunTerminal(
        chatId: String,
        runId: String?,
        status: RunStatus,
        stopReason: String? = nil,
        errorMessage: String? = nil,
        source: RunTruthSource,
        now: Date = Date()
    ) {
        if let runId, !runId.isEmpty {
            let isFinalStatus = status == .completed || status == .aborted || status == .failed
            if isFinalStatus {
                var tracked = terminalRunIdsByChatId[chatId] ?? []
                if !tracked.contains(runId) {
                    tracked.append(runId)
                    if tracked.count > Self.maxTrackedTerminalRunsPerChat {
                        tracked.removeFirst(tracked.count - Self.maxTrackedTerminalRunsPerChat)
                    }
                    terminalRunIdsByChatId[chatId] = tracked
                }
            }
            if unreachableRunIdsByChatId[chatId] == runId {
                unreachableRunIdsByChatId.removeValue(forKey: chatId)
            }
            if let current = runStatesByChatId[chatId],
               current.runId == runId || current.runId.isEmpty
            {
                runStatesByChatId.removeValue(forKey: chatId)
            }
        } else {
            unreachableRunIdsByChatId.removeValue(forKey: chatId)
            runStatesByChatId.removeValue(forKey: chatId)
        }

        runMutationVersionByChatId[chatId, default: 0] += 1
        markDetailStale(chatId: chatId)
    }

    @discardableResult
    public mutating func recordRunProbeFailure(
        chatId: String,
        runId: String,
        now: Date = Date(),
        maxUnreachableDuration: TimeInterval
    ) -> Bool {
        guard let current = runStatesByChatId[chatId],
              current.status == .running,
              current.runId == runId
        else {
            return false
        }

        let unreachableSince = current.unreachableSince ?? now
        if now.timeIntervalSince(unreachableSince) >= maxUnreachableDuration {
            runStatesByChatId.removeValue(forKey: chatId)
            unreachableRunIdsByChatId[chatId] = runId
            runMutationVersionByChatId[chatId, default: 0] += 1
            markDetailStale(chatId: chatId)
            return true
        }

        runStatesByChatId[chatId] = ChatRunTruth(
            runId: current.runId,
            chatId: current.chatId,
            status: current.status,
            stopReason: current.stopReason,
            errorMessage: current.errorMessage,
            startedAt: current.startedAt,
            lastConfirmedAt: current.lastConfirmedAt,
            unreachableSince: unreachableSince,
            source: current.source
        )
        return false
    }

    public func staleRunningRuns(
        now: Date = Date(),
        staleThreshold: TimeInterval
    ) -> [(chatId: String, runId: String)] {
        runStatesByChatId.values
            .filter { state in
                state.status == .running
                    && !state.runId.isEmpty
                    && now.timeIntervalSince(state.lastConfirmedAt) >= staleThreshold
            }
            .sorted { $0.startedAt < $1.startedAt }
            .map { (chatId: $0.chatId, runId: $0.runId) }
    }

    public func allRunsToReconcile() -> [(chatId: String, runId: String)] {
        var seenChatIds = Set<String>()
        var result: [(chatId: String, runId: String)] = []

        for state in runStatesByChatId.values.sorted(by: { $0.startedAt < $1.startedAt }) {
            guard state.status == .running, !state.runId.isEmpty else { continue }
            if seenChatIds.insert(state.chatId).inserted {
                result.append((chatId: state.chatId, runId: state.runId))
            }
        }

        for (chatId, runId) in unreachableRunIdsByChatId.sorted(by: { $0.key < $1.key }) {
            guard !runId.isEmpty else { continue }
            if seenChatIds.insert(chatId).inserted {
                result.append((chatId: chatId, runId: runId))
            }
        }

        return result
    }

    public mutating func clearChat(chatId: String) {
        confirmedDetailsByChatId.removeValue(forKey: chatId)
        detailAccessOrder.removeAll { $0 == chatId }
        pendingUserMessagesByChatId.removeValue(forKey: chatId)
        runStatesByChatId.removeValue(forKey: chatId)
        terminalRunIdsByChatId.removeValue(forKey: chatId)
        unreachableRunIdsByChatId.removeValue(forKey: chatId)
        detailStalenessVersionByChatId.removeValue(forKey: chatId)
        freshDetailVersionByChatId.removeValue(forKey: chatId)
        committedDetailVersionByChatId.removeValue(forKey: chatId)
        runMutationVersionByChatId.removeValue(forKey: chatId)
    }

    public mutating func resetAll() {
        confirmedDetailsByChatId.removeAll()
        detailAccessOrder.removeAll()
        pendingUserMessagesByChatId.removeAll()
        runStatesByChatId.removeAll()
        terminalRunIdsByChatId.removeAll()
        unreachableRunIdsByChatId.removeAll()
        detailStalenessVersionByChatId.removeAll()
        freshDetailVersionByChatId.removeAll()
        committedDetailVersionByChatId.removeAll()
        runMutationVersionByChatId.removeAll()
    }
}
