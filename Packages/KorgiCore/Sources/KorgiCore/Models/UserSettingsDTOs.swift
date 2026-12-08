import Foundation

/// Validation bounds mirroring the Korgi server's settings, persona, memory, and password rules.
public enum UserSettingsLimits {
    public static let maxGoalCostUsd: Double = 1_000
    public static let minGoalSteps: Int = 1
    public static let maxGoalSteps: Int = 10_000
    public static let minGoalDurationSeconds: Int = 1
    public static let maxGoalDurationSeconds: Int = 7 * 24 * 3_600

    public static let minRunSteps: Int = 1
    public static let maxRunSteps: Int = 1_000
    public static let minRunTokens: Int = 1
    public static let maxRunTokens: Int = 10_000_000
    public static let maxRunCostUsd: Double = 1_000
    public static let minRunTimeoutSeconds: Int = 1
    public static let maxRunTimeoutSeconds: Int = 86_400
    public static let minRunToolFailures: Int = 1
    public static let maxRunToolFailures: Int = 50

    public static let maxPersonaChars: Int = 32_000
    public static let maxMemoryContentChars: Int = 500
    public static let maxMemoriesPerUser: Int = 100

    public static let minPasswordLength: Int = 8
    public static let maxPasswordLength: Int = 256
}

/// Effective default Goal mode caps and per-turn / per-segment run limits
/// (user overrides falling back to server env defaults) (`GET / PATCH /api/v1/settings`).
public struct UserSettings: Equatable, Hashable, Sendable, Codable {
    public let goalMaxCostUsd: Double
    public let goalMaxSteps: Int
    public let goalMaxDurationSeconds: Int
    public let runMaxSteps: Int
    public let runMaxTokens: Int
    public let runMaxCostUsd: Double
    public let runTimeoutSeconds: Double
    public let runMaxToolFailures: Int

    public init(
        goalMaxCostUsd: Double,
        goalMaxSteps: Int,
        goalMaxDurationSeconds: Int,
        runMaxSteps: Int,
        runMaxTokens: Int,
        runMaxCostUsd: Double,
        runTimeoutSeconds: Double,
        runMaxToolFailures: Int
    ) {
        self.goalMaxCostUsd = goalMaxCostUsd
        self.goalMaxSteps = goalMaxSteps
        self.goalMaxDurationSeconds = goalMaxDurationSeconds
        self.runMaxSteps = runMaxSteps
        self.runMaxTokens = runMaxTokens
        self.runMaxCostUsd = runMaxCostUsd
        self.runTimeoutSeconds = runTimeoutSeconds
        self.runMaxToolFailures = runMaxToolFailures
    }
}

/// Tri-state field representation for JSON Merge-Patch style endpoints where omitting a field keeps
/// its current value and sending explicit `null` resets the field to its server default.
public enum PatchValue<Value: Equatable & Hashable & Sendable & Encodable>: Equatable, Hashable, Sendable {
    case unchanged
    case resetToDefault
    case set(Value)
}

/// Request body for `PATCH /api/v1/settings`.
public struct UpdateUserSettingsRequest: Equatable, Hashable, Sendable, Encodable {
    public let goalMaxCostUsd: PatchValue<Double>
    public let goalMaxSteps: PatchValue<Int>
    public let goalMaxDurationSeconds: PatchValue<Int>
    public let runMaxSteps: PatchValue<Int>
    public let runMaxTokens: PatchValue<Int>
    public let runMaxCostUsd: PatchValue<Double>
    public let runTimeoutSeconds: PatchValue<Double>
    public let runMaxToolFailures: PatchValue<Int>

    public init(
        goalMaxCostUsd: PatchValue<Double> = .unchanged,
        goalMaxSteps: PatchValue<Int> = .unchanged,
        goalMaxDurationSeconds: PatchValue<Int> = .unchanged,
        runMaxSteps: PatchValue<Int> = .unchanged,
        runMaxTokens: PatchValue<Int> = .unchanged,
        runMaxCostUsd: PatchValue<Double> = .unchanged,
        runTimeoutSeconds: PatchValue<Double> = .unchanged,
        runMaxToolFailures: PatchValue<Int> = .unchanged
    ) {
        self.goalMaxCostUsd = goalMaxCostUsd
        self.goalMaxSteps = goalMaxSteps
        self.goalMaxDurationSeconds = goalMaxDurationSeconds
        self.runMaxSteps = runMaxSteps
        self.runMaxTokens = runMaxTokens
        self.runMaxCostUsd = runMaxCostUsd
        self.runTimeoutSeconds = runTimeoutSeconds
        self.runMaxToolFailures = runMaxToolFailures
    }

    public static var resetAllToDefaults: UpdateUserSettingsRequest {
        UpdateUserSettingsRequest(
            goalMaxCostUsd: .resetToDefault,
            goalMaxSteps: .resetToDefault,
            goalMaxDurationSeconds: .resetToDefault,
            runMaxSteps: .resetToDefault,
            runMaxTokens: .resetToDefault,
            runMaxCostUsd: .resetToDefault,
            runTimeoutSeconds: .resetToDefault,
            runMaxToolFailures: .resetToDefault
        )
    }

    private enum CodingKeys: String, CodingKey {
        case goalMaxCostUsd
        case goalMaxSteps
        case goalMaxDurationSeconds
        case runMaxSteps
        case runMaxTokens
        case runMaxCostUsd
        case runTimeoutSeconds
        case runMaxToolFailures
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try encodePatchValue(goalMaxCostUsd, forKey: .goalMaxCostUsd, into: &container)
        try encodePatchValue(goalMaxSteps, forKey: .goalMaxSteps, into: &container)
        try encodePatchValue(goalMaxDurationSeconds, forKey: .goalMaxDurationSeconds, into: &container)
        try encodePatchValue(runMaxSteps, forKey: .runMaxSteps, into: &container)
        try encodePatchValue(runMaxTokens, forKey: .runMaxTokens, into: &container)
        try encodePatchValue(runMaxCostUsd, forKey: .runMaxCostUsd, into: &container)
        try encodePatchValue(runTimeoutSeconds, forKey: .runTimeoutSeconds, into: &container)
        try encodePatchValue(runMaxToolFailures, forKey: .runMaxToolFailures, into: &container)
    }

    private func encodePatchValue<Value: Encodable>(
        _ value: PatchValue<Value>,
        forKey key: CodingKeys,
        into container: inout KeyedEncodingContainer<CodingKeys>
    ) throws {
        switch value {
        case .unchanged:
            break
        case .resetToDefault:
            try container.encodeNil(forKey: key)
        case .set(let wrapped):
            try container.encode(wrapped, forKey: key)
        }
    }
}
