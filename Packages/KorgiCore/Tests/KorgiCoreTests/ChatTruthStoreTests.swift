import Foundation
import KorgiCore
import os
import Testing

@Suite("Chat Truth Store & Run Watchdog Tests")
struct ChatTruthStoreTests {
    private func makeDetail(
        id: String,
        isIncognito: Bool = false,
        messages: [ChatMessage] = []
    ) -> ChatDetail {
        let now = Date(timeIntervalSince1970: 1_796_372_000)
        return ChatDetail(
            id: id,
            title: "Chat \(id)",
            modelId: "qwen/qwen4",
            isIncognito: isIncognito,
            pinnedAt: nil,
            createdAt: now,
            updatedAt: now,
            messages: messages
        )
    }

    private func makeUserMessage(id: String, text: String) -> ChatMessage {
        ChatMessage(
            id: id,
            role: .user,
            parts: [.text(.init(text: text))],
            runId: id,
            createdAt: Date(timeIntervalSince1970: 1_796_372_000)
        )
    }

    @Test("Pending user messages are retained, deduped on confirmed commit, and removed explicitly")
    func pendingUserMessagesLifecycle() {
        var store = ChatTruthStore()
        let msgA = makeUserMessage(id: "u-1", text: "First")
        let msgB = makeUserMessage(id: "u-2", text: "Second")

        store.recordPendingUserMessage(
            chatId: "chat-1",
            entry: PendingUserMessageEntry(message: msgA, afterStoredMessageId: nil, runId: "u-1")
        )
        store.recordPendingUserMessage(
            chatId: "chat-1",
            entry: PendingUserMessageEntry(message: msgB, afterStoredMessageId: "u-1", runId: "u-2")
        )
        // Re-recording the same message id updates in place rather than duplicating
        store.recordPendingUserMessage(
            chatId: "chat-1",
            entry: PendingUserMessageEntry(message: msgA, afterStoredMessageId: "anchor-0", runId: "u-1")
        )

        #expect(store.pendingUserMessages(for: "chat-1").count == 2)
        #expect(store.pendingUserMessages(for: "chat-1").first?.afterStoredMessageId == "anchor-0")

        // Server confirms msgA -> pruned; msgB stays pending
        let v0 = store.beginDetailFetch(chatId: "chat-1")
        store.commitConfirmedDetail(makeDetail(id: "chat-1", messages: [msgA]), fetchedAtVersion: v0)

        #expect(store.pendingUserMessages(for: "chat-1").map(\.message.id) == ["u-2"])

        store.removePendingUserMessage(chatId: "chat-1", messageId: "u-2")
        #expect(store.pendingUserMessages(for: "chat-1").isEmpty)
    }

    @Test("Staleness versioning prevents an in-flight stale fetch from marking detail fresh")
    func stalenessVersioning() {
        var store = ChatTruthStore()
        #expect(store.isDetailStale(for: "chat-1") == false)
        #expect(store.hasFreshDetail(for: "chat-1") == false)

        let v0 = store.beginDetailFetch(chatId: "chat-1")
        // Mutation/event happens while fetch is in flight
        store.markDetailStale(chatId: "chat-1")
        #expect(store.isDetailStale(for: "chat-1") == true)

        // Old fetch completes at v0 -> stores detail, but does not clear staleness
        store.commitConfirmedDetail(makeDetail(id: "chat-1"), fetchedAtVersion: v0)
        #expect(store.confirmedDetail(for: "chat-1") != nil)
        #expect(store.isDetailStale(for: "chat-1") == true)
        #expect(store.hasFreshDetail(for: "chat-1") == false)

        // Fresh fetch starts at v1 and completes without concurrent staleness
        let v1 = store.beginDetailFetch(chatId: "chat-1")
        store.commitConfirmedDetail(makeDetail(id: "chat-1"), fetchedAtVersion: v1)
        #expect(store.isDetailStale(for: "chat-1") == false)
        #expect(store.hasFreshDetail(for: "chat-1") == true)
    }

    @Test("Incognito ChatDetail is never cached in ChatTruthStore")
    func incognitoDetailNeverCached() {
        var store = ChatTruthStore()
        let v0 = store.beginDetailFetch(chatId: "incognito-1")
        store.commitConfirmedDetail(makeDetail(id: "incognito-1", isIncognito: true), fetchedAtVersion: v0)
        #expect(store.confirmedDetail(for: "incognito-1") == nil)
        #expect(store.hasFreshDetail(for: "incognito-1") == false)
    }

    @Test("Run transitions prevent stale running events from resurrecting completed runs while allowing interrupted resume")
    func runTransitionsAndTerminalProtection() {
        var store = ChatTruthStore()
        let t0 = Date(timeIntervalSince1970: 1_000)

        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-1", source: .localSend, now: t0) == true)
        #expect(store.isChatRunning("chat-1") == true)
        #expect(store.hasRunningChats == true)

        store.recordRunTerminal(chatId: "chat-1", runId: "run-1", status: .completed, source: .realtimeEvent, now: t0.addingTimeInterval(5))
        #expect(store.isChatRunning("chat-1") == false)
        #expect(store.hasRunningChats == false)

        // Late .running event for the already-completed run-1 is ignored
        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-1", source: .realtimeEvent, now: t0.addingTimeInterval(6)) == false)
        #expect(store.isChatRunning("chat-1") == false)

        // An interrupted run can later resume with the same runId
        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-2", source: .localSend, now: t0.addingTimeInterval(10)) == true)
        store.recordRunTerminal(chatId: "chat-1", runId: "run-2", status: .interrupted, source: .serverReconcile, now: t0.addingTimeInterval(20))
        #expect(store.isChatRunning("chat-1") == false)
        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-2", source: .streamAttach, now: t0.addingTimeInterval(30)) == true)
        #expect(store.isChatRunning("chat-1") == true)
    }

    @Test("Probe failures keep slow runs alive before threshold and clear plus track unreachable runs past threshold")
    func probeFailureTimeoutAndReconnectRecovery() {
        var store = ChatTruthStore()
        let t0 = Date(timeIntervalSince1970: 1_000)
        store.recordRunStarted(chatId: "chat-1", runId: "run-1", source: .localSend, now: t0)

        // Below maxUnreachableDuration: stays running
        let clearedEarly = store.recordRunProbeFailure(
            chatId: "chat-1",
            runId: "run-1",
            now: t0.addingTimeInterval(15),
            maxUnreachableDuration: 45
        )
        #expect(clearedEarly == false)
        #expect(store.isChatRunning("chat-1") == true)

        // Heartbeat resets unreachableSince when server responds
        store.recordRunHeartbeat(chatId: "chat-1", runId: "run-1", now: t0.addingTimeInterval(20))
        #expect(store.runStatesByChatId["chat-1"]?.unreachableSince == nil)

        // Start a new unreachable window at t=30, exceed 45s at t=76
        #expect(store.recordRunProbeFailure(chatId: "chat-1", runId: "run-1", now: t0.addingTimeInterval(30), maxUnreachableDuration: 45) == false)
        let clearedAtTimeout = store.recordRunProbeFailure(
            chatId: "chat-1",
            runId: "run-1",
            now: t0.addingTimeInterval(76),
            maxUnreachableDuration: 45
        )
        #expect(clearedAtTimeout == true)
        #expect(store.isChatRunning("chat-1") == false)

        // Still tracked in allRunsToReconcile so reconnect recovers final outcome
        let reconcileTargets = store.allRunsToReconcile()
        #expect(reconcileTargets.count == 1)
        #expect(reconcileTargets.first?.chatId == "chat-1")
        #expect(reconcileTargets.first?.runId == "run-1")

        // Terminal reconciliation clears unreachable tracking
        store.recordRunTerminal(chatId: "chat-1", runId: "run-1", status: .completed, source: .serverReconcile)
        #expect(store.allRunsToReconcile().isEmpty)
    }

    @Test("RunReconciliationWatchdog ticks on schedule and stops when handler returns false")
    func watchdogTicksAndStops() async {
        let tickCount = OSAllocatedUnfairLock<Int>(initialState: 0)
        let sleepDurations = OSAllocatedUnfairLock<[TimeInterval]>(initialState: [])

        let watchdog = RunReconciliationWatchdog(
            config: RunWatchdogConfig(probeIntervalSeconds: 2.5, staleThresholdSeconds: 1.0, maxUnreachableSeconds: 10.0),
            sleep: { seconds in
                sleepDurations.withLock { $0.append(seconds) }
            }
        )

        await watchdog.run {
            let count = tickCount.withLock { value -> Int in
                value += 1
                return value
            }
            return count < 3
        }

        #expect(tickCount.withLock { $0 } == 3)
        #expect(sleepDurations.withLock { $0 } == [2.5, 2.5, 2.5])
    }

    @Test("LRU capacity cap and memory-warning eviction bound cached details while preserving staleness and active chat")
    func lruCapAndMemoryWarningEviction() {
        var store = ChatTruthStore(maxCachedDetails: 3)

        for id in ["c-1", "c-2", "c-3"] {
            let v = store.beginDetailFetch(chatId: id)
            store.commitConfirmedDetail(makeDetail(id: id), fetchedAtVersion: v)
        }
        #expect(Set(store.confirmedDetailsByChatId.keys) == ["c-1", "c-2", "c-3"])

        // Touch c-1 so c-2 becomes least-recently-used; committing c-4 evicts c-2
        store.touchConfirmedDetail(chatId: "c-1")
        let v4 = store.beginDetailFetch(chatId: "c-4")
        store.commitConfirmedDetail(makeDetail(id: "c-4"), fetchedAtVersion: v4)
        #expect(Set(store.confirmedDetailsByChatId.keys) == ["c-1", "c-3", "c-4"])
        #expect(store.confirmedDetail(for: "c-2") == nil)

        // Mark c-3 stale, then simulate iOS memory warning keeping only active c-1
        store.markDetailStale(chatId: "c-3")
        store.recordPendingUserMessage(
            chatId: "c-3",
            entry: PendingUserMessageEntry(message: makeUserMessage(id: "u-p", text: "Pending"), runId: "u-p")
        )
        store.recordRunStarted(chatId: "c-3", runId: "u-p", source: .localSend)

        store.evictCachedDetails(keeping: ["c-1"])

        #expect(Set(store.confirmedDetailsByChatId.keys) == ["c-1"])
        #expect(store.hasFreshDetail(for: "c-1") == true)
        #expect(store.confirmedDetail(for: "c-3") == nil)
        // Staleness, pending messages, and run liveness survive memory-warning transcript eviction
        #expect(store.isDetailStale(for: "c-3") == true)
        #expect(store.pendingUserMessages(for: "c-3").count == 1)
        #expect(store.isChatRunning("c-3") == true)
    }

    @Test("Superseded older fetch does not overwrite a newer committed transcript or remove its pending messages")
    func supersededFetchRejected() {
        var store = ChatTruthStore()
        let v0 = store.beginDetailFetch(chatId: "chat-1")
        store.markDetailStale(chatId: "chat-1")
        let v1 = store.beginDetailFetch(chatId: "chat-1")

        let newerUser = makeUserMessage(id: "u-new", text: "Newest")
        let acceptedNewer = store.commitConfirmedDetail(
            makeDetail(id: "chat-1", messages: [newerUser]),
            fetchedAtVersion: v1
        )
        #expect(acceptedNewer == true)
        #expect(store.hasFreshDetail(for: "chat-1") == true)

        // Add a pending message after v1 committed; stale v0 arrival must be rejected completely
        let pendingAfterV1 = makeUserMessage(id: "u-older", text: "Pending")
        store.recordPendingUserMessage(
            chatId: "chat-1",
            entry: PendingUserMessageEntry(message: pendingAfterV1, runId: "u-older")
        )

        let acceptedOlder = store.commitConfirmedDetail(
            makeDetail(id: "chat-1", messages: [pendingAfterV1]),
            fetchedAtVersion: v0
        )
        #expect(acceptedOlder == false)
        #expect(store.confirmedDetail(for: "chat-1")?.messages.map(\.id) == ["u-new"])
        #expect(store.pendingUserMessages(for: "chat-1").map(\.message.id) == ["u-older"])
    }

    @Test("clearWaitingInput and transport interruption allow the same runId to resume or reconcile")
    func waitingClearAndTransportDropKeepRunResumable() {
        var store = ChatTruthStore()
        let t0 = Date(timeIntervalSince1970: 1_000)

        store.recordRunWaitingInput(chatId: "chat-1", runId: "run-hitl", source: .localSend, now: t0)
        let vAfterWaiting = store.runMutationVersion(for: "chat-1")
        store.clearWaitingInput(chatId: "chat-1", runId: "run-hitl")
        #expect(store.runStatesByChatId["chat-1"] == nil)
        #expect(store.runMutationVersion(for: "chat-1") > vAfterWaiting)

        // Same runId resumes cleanly after final HITL answer
        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-hitl", source: .localSend, now: t0) == true)
        #expect(store.isChatRunning("chat-1") == true)

        // Heartbeat throttling respects minInterval
        #expect(store.needsRunHeartbeat(chatId: "chat-1", runId: "run-hitl", now: t0.addingTimeInterval(0.5), minInterval: 2.0) == false)
        #expect(store.needsRunHeartbeat(chatId: "chat-1", runId: "run-hitl", now: t0.addingTimeInterval(2.1), minInterval: 2.0) == true)

        // Transport drop clears spinner without blacklisting runId and keeps it queued for reconcile
        store.recordRunTransportInterrupted(chatId: "chat-1", runId: "run-hitl")
        #expect(store.isChatRunning("chat-1") == false)
        #expect(store.allRunsToReconcile().map(\.runId) == ["run-hitl"])
        #expect(store.recordRunStarted(chatId: "chat-1", runId: "run-hitl", source: .serverReconcile, now: t0.addingTimeInterval(5)) == true)
    }
}
