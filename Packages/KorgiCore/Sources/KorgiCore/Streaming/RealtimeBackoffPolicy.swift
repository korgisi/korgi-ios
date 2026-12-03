import Foundation

/// Exponential backoff schedule for the user-level realtime SSE channel (`GET /api/v1/events`).
/// Starts at 1 s and doubles up to 30 s, resetting on a successful connection.
public struct RealtimeBackoffPolicy: Equatable, Hashable, Sendable {
    public let initialDelaySeconds: Double
    public let maxDelaySeconds: Double
    public let multiplier: Double

    public private(set) var currentDelaySeconds: Double

    public init(
        initialDelaySeconds: Double = 1.0,
        maxDelaySeconds: Double = 30.0,
        multiplier: Double = 2.0
    ) {
        self.initialDelaySeconds = max(0.05, initialDelaySeconds)
        self.maxDelaySeconds = max(self.initialDelaySeconds, maxDelaySeconds)
        self.multiplier = max(1.0, multiplier)
        self.currentDelaySeconds = self.initialDelaySeconds
    }

    public mutating func nextDelay() -> Double {
        let delay = currentDelaySeconds
        currentDelaySeconds = min(currentDelaySeconds * multiplier, maxDelaySeconds)
        return delay
    }

    public mutating func reset() {
        currentDelaySeconds = initialDelaySeconds
    }
}

/// Lifecycle notifications emitted by `RealtimeEventLoop`.
public enum RealtimeConnectionEvent: Equatable, Sendable {
    case connected(isReconnect: Bool)
    case event(RealtimeEvent)
    case disconnected(isOffline: Bool)
}

/// Manages the resilient SSE consume/reconnect loop for `GET /api/v1/events`.
///
/// - Stops immediately on terminal auth/version errors (`401 unauthorized`, `426 app_outdated`).
/// - Reconnects with exponential backoff (1 s -> 30 s) on transient transport/EOF errors.
/// - Invokes `onReconnect` after re-establishing a dropped connection so the caller can
///   perform a full state refetch (the server does not replay missed events).
public struct RealtimeEventLoop: Sendable {
    public typealias StreamProvider = @Sendable () async throws -> AsyncThrowingStream<RealtimeEvent, any Error>
    public typealias SleepOperation = @Sendable (Double) async throws -> Void

    private let initialPolicy: RealtimeBackoffPolicy
    private let sleep: SleepOperation

    public init(
        backoff: RealtimeBackoffPolicy = RealtimeBackoffPolicy(),
        sleep: @escaping SleepOperation = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.initialPolicy = backoff
        self.sleep = sleep
    }

    public func run(
        connect: @escaping StreamProvider,
        onEvent: @escaping @Sendable (RealtimeEvent) async -> Void,
        onReconnect: @escaping @Sendable () async -> Void,
        onStateChange: (@Sendable (RealtimeConnectionEvent) async -> Void)? = nil
    ) async {
        var backoff = initialPolicy
        var hasDisconnectedOnce = false

        while !Task.isCancelled {
            do {
                let stream = try await connect()
                backoff.reset()

                let isReconnect = hasDisconnectedOnce
                await onStateChange?(.connected(isReconnect: isReconnect))
                if isReconnect {
                    await onReconnect()
                }

                for try await event in stream {
                    if Task.isCancelled { return }
                    await onStateChange?(.event(event))
                    await onEvent(event)
                }

                // Clean EOF on an infinite SSE channel means the server or proxy closed it.
                if Task.isCancelled { return }
                hasDisconnectedOnce = true
                await onStateChange?(.disconnected(isOffline: false))
            } catch let error as KorgiAPIError {
                if error.errorCode == .unauthorized || error.errorCode == .appOutdated {
                    return
                }
                if Task.isCancelled { return }
                hasDisconnectedOnce = true
                await onStateChange?(.disconnected(isOffline: error.isOfflineError))
            } catch is CancellationError {
                return
            } catch {
                if Task.isCancelled { return }
                hasDisconnectedOnce = true
                let isOffline = (error as? URLError).map {
                    switch $0.code {
                    case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                         .cannotConnectToHost, .timedOut, .dnsLookupFailed, .dataNotAllowed:
                        true
                    default:
                        false
                    }
                } ?? false
                await onStateChange?(.disconnected(isOffline: isOffline))
            }

            if Task.isCancelled { return }
            let delay = backoff.nextDelay()
            do {
                try await sleep(delay)
            } catch {
                return
            }
        }
    }
}
