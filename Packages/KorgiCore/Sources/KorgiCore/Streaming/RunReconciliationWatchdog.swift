import Foundation

/// Timing thresholds governing periodic reconciliation of active runs.
public struct RunWatchdogConfig: Equatable, Sendable {
    public let probeIntervalSeconds: TimeInterval
    public let staleThresholdSeconds: TimeInterval
    public let maxUnreachableSeconds: TimeInterval

    public init(
        probeIntervalSeconds: TimeInterval = 15.0,
        staleThresholdSeconds: TimeInterval = 12.0,
        maxUnreachableSeconds: TimeInterval = 45.0
    ) {
        self.probeIntervalSeconds = max(0.01, probeIntervalSeconds)
        self.staleThresholdSeconds = max(0, staleThresholdSeconds)
        self.maxUnreachableSeconds = max(0, maxUnreachableSeconds)
    }
}

/// Periodically triggers reconciliation while any chat has an active running turn so a
/// missed terminal SSE event or server drop never leaves a drawer spinner stuck indefinitely.
public struct RunReconciliationWatchdog: Sendable {
    public typealias SleepOperation = @Sendable (TimeInterval) async throws -> Void

    private let config: RunWatchdogConfig
    private let sleep: SleepOperation

    public init(
        config: RunWatchdogConfig = RunWatchdogConfig(),
        sleep: @escaping SleepOperation = { seconds in
            try await Task.sleep(for: .seconds(seconds))
        }
    ) {
        self.config = config
        self.sleep = sleep
    }

    public func run(onTick: @escaping @Sendable () async -> Bool) async {
        while !Task.isCancelled {
            do {
                try await sleep(config.probeIntervalSeconds)
            } catch {
                return
            }
            if Task.isCancelled { return }
            let keepRunning = await onTick()
            if !keepRunning {
                return
            }
        }
    }
}
