import KorgiCore
import SwiftUI

/// User-editable default Goal mode caps and per-turn run limits (`GET / PATCH /api/v1/settings`).
struct GoalLimitsSettingsView: View {
    @Bindable var controller: AppSessionController

    private enum DurationUnit: String, CaseIterable, Identifiable {
        case seconds
        case minutes
        case hours

        var id: String { rawValue }

        var multiplier: Int {
            switch self {
            case .seconds: 1
            case .minutes: 60
            case .hours: 3_600
            }
        }

        var localizedShortLabel: String {
            switch self {
            case .seconds: NSLocalizedString("settings.goal_limits.unit.seconds", comment: "")
            case .minutes: NSLocalizedString("settings.goal_limits.unit.minutes", comment: "")
            case .hours: NSLocalizedString("settings.goal_limits.unit.hours", comment: "")
            }
        }
    }

    @State private var loadedSettings: UserSettings?
    @State private var costText: String = ""
    @State private var stepsText: String = ""
    @State private var durationText: String = ""
    @State private var durationUnit: DurationUnit = .minutes
    @State private var runTokensText: String = ""
    @State private var runStepsText: String = ""
    @State private var runCostText: String = ""
    @State private var runTimeoutText: String = ""
    @State private var runTimeoutUnit: DurationUnit = .minutes
    @State private var runToolFailuresText: String = ""
    @State private var isLoading: Bool = false
    @State private var isSaving: Bool = false
    @State private var isResetting: Bool = false
    @State private var isUnsupportedByServer: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var mutationVersion: Int = 0

    private var isMutating: Bool {
        isSaving || isResetting
    }

    private var parsedCost: Double? {
        let normalized = costText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized),
              value.isFinite
        else {
            return nil
        }
        let rounded = (value * 100).rounded() / 100
        guard rounded > 0, rounded <= UserSettingsLimits.maxGoalCostUsd else {
            return nil
        }
        return rounded
    }

    private var parsedSteps: Int? {
        let trimmed = stepsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed),
              value >= UserSettingsLimits.minGoalSteps,
              value <= UserSettingsLimits.maxGoalSteps
        else {
            return nil
        }
        return value
    }

    private var parsedDurationSeconds: Int? {
        let trimmed = durationText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0 else { return nil }
        let (seconds, overflow) = value.multipliedReportingOverflow(by: durationUnit.multiplier)
        guard !overflow,
              seconds >= UserSettingsLimits.minGoalDurationSeconds,
              seconds <= UserSettingsLimits.maxGoalDurationSeconds
        else {
            return nil
        }
        return seconds
    }

    private var parsedRunTokens: Int? {
        let trimmed = runTokensText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed),
              value >= UserSettingsLimits.minRunTokens,
              value <= UserSettingsLimits.maxRunTokens
        else {
            return nil
        }
        return value
    }

    private var parsedRunSteps: Int? {
        let trimmed = runStepsText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed),
              value >= UserSettingsLimits.minRunSteps,
              value <= UserSettingsLimits.maxRunSteps
        else {
            return nil
        }
        return value
    }

    private var parsedRunCost: Double? {
        let normalized = runCostText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized),
              value.isFinite
        else {
            return nil
        }
        let rounded = (value * 100).rounded() / 100
        guard rounded > 0, rounded <= UserSettingsLimits.maxRunCostUsd else {
            return nil
        }
        return rounded
    }

    private var parsedRunTimeoutSeconds: Int? {
        let trimmed = runTimeoutText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed), value > 0 else { return nil }
        let (seconds, overflow) = value.multipliedReportingOverflow(by: runTimeoutUnit.multiplier)
        guard !overflow,
              seconds >= UserSettingsLimits.minRunTimeoutSeconds,
              seconds <= UserSettingsLimits.maxRunTimeoutSeconds
        else {
            return nil
        }
        return seconds
    }

    private var parsedRunToolFailures: Int? {
        let trimmed = runToolFailuresText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = Int(trimmed),
              value >= UserSettingsLimits.minRunToolFailures,
              value <= UserSettingsLimits.maxRunToolFailures
        else {
            return nil
        }
        return value
    }

    private var hasUnsavedChanges: Bool {
        guard let loaded = loadedSettings,
              let cost = parsedCost,
              let steps = parsedSteps,
              let duration = parsedDurationSeconds,
              let runTokens = parsedRunTokens,
              let runSteps = parsedRunSteps,
              let runCost = parsedRunCost,
              let runTimeout = parsedRunTimeoutSeconds,
              let runToolFailures = parsedRunToolFailures
        else {
            return false
        }
        return abs(cost - loaded.goalMaxCostUsd) > 0.0001
            || steps != loaded.goalMaxSteps
            || duration != loaded.goalMaxDurationSeconds
            || runTokens != loaded.runMaxTokens
            || runSteps != loaded.runMaxSteps
            || abs(runCost - loaded.runMaxCostUsd) > 0.0001
            || abs(Double(runTimeout) - loaded.runTimeoutSeconds) > 0.5
            || runToolFailures != loaded.runMaxToolFailures
    }

    private var canSave: Bool {
        !isSaving
            && !isResetting
            && parsedCost != nil
            && parsedSteps != nil
            && parsedDurationSeconds != nil
            && parsedRunTokens != nil
            && parsedRunSteps != nil
            && parsedRunCost != nil
            && parsedRunTimeoutSeconds != nil
            && parsedRunToolFailures != nil
            && hasUnsavedChanges
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if let successMessage {
                    SettingsStatusBanner(message: successMessage, tone: .success)
                }

                if isLoading && loadedSettings == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else if isUnsupportedByServer {
                    SettingsStatusBanner(
                        message: NSLocalizedString("settings.goal_limits.unsupported", comment: ""),
                        tone: .info
                    )
                } else if let settings = loadedSettings {
                    goalCapsForm(settings: settings)
                        .disabled(isMutating)
                    runLimitsForm(settings: settings)
                        .disabled(isMutating)
                    actionButtons
                } else {
                    Button {
                        Task { await loadSettings() }
                    } label: {
                        Text(NSLocalizedString("chat.error.retry", comment: ""))
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                    }
                    .buttonStyle(.bordered)
                    .tint(KorgiTheme.primary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.goal_limits", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadSettings()
        }
        .task {
            if loadedSettings == nil {
                await loadSettings()
            }
        }
        .alert(
            NSLocalizedString("settings.goal_limits.reset_title", comment: ""),
            isPresented: $showResetConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("settings.goal_limits.reset_confirm", comment: ""), role: .destructive) {
                Task { await resetToDefaults() }
            }
        } message: {
            Text(NSLocalizedString("settings.goal_limits.reset_message", comment: ""))
        }
    }

    private func goalCapsForm(settings: UserSettings) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.goal_limits.section.defaults", comment: ""),
            footer: NSLocalizedString("settings.goal_limits.footer", comment: "")
        ) {
            // Max Cost (USD)
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.max_cost", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                HStack(spacing: 6) {
                    Text("$")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textMuted)
                    TextField("5.00", text: $costText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.decimalPad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !costText.isEmpty && parsedCost == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.cost", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Steps
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.max_steps", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                TextField("200", text: $stepsText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .keyboardType(.numberPad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !stepsText.isEmpty && parsedSteps == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.steps", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Duration
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.max_duration", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                HStack(spacing: 10) {
                    TextField("60", text: $durationText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.numberPad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Picker("", selection: $durationUnit) {
                        ForEach(DurationUnit.allCases) { unit in
                            Text(unit.localizedShortLabel).tag(unit)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(KorgiTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if let seconds = parsedDurationSeconds {
                    Text(
                        String(
                            format: NSLocalizedString("settings.goal_limits.duration_seconds_note", comment: ""),
                            UsageCostFormatter.formatTokens(seconds, locale: controller.appLocale)
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
                } else if !durationText.isEmpty {
                    Text(NSLocalizedString("settings.goal_limits.error.duration", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
    }

    private var actionButtons: some View {
        VStack(spacing: 10) {
            Button {
                Task { await saveSettings() }
            } label: {
                HStack(spacing: 8) {
                    if isSaving {
                        ProgressView().tint(.white)
                    }
                    Text(
                        isSaving
                            ? NSLocalizedString("settings.goal_limits.saving", comment: "")
                            : NSLocalizedString("settings.goal_limits.save", comment: "")
                    )
                    .font(.body.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
            }
            .buttonStyle(.borderedProminent)
            .tint(KorgiTheme.primary)
            .disabled(!canSave)

            Button {
                showResetConfirm = true
            } label: {
                HStack(spacing: 8) {
                    if isResetting {
                        ProgressView().tint(KorgiTheme.primary)
                    }
                    Text(NSLocalizedString("settings.goal_limits.reset_button", comment: ""))
                        .font(.subheadline.weight(.medium))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
            }
            .buttonStyle(.bordered)
            .tint(KorgiTheme.primary)
            .disabled(isSaving || isResetting)
        }
    }

    private func runLimitsForm(settings: UserSettings) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.goal_limits.section.server_run_limits", comment: ""),
            footer: NSLocalizedString("settings.goal_limits.server_run_limits_footer", comment: "")
        ) {
            // Max Tokens / Turn
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.run.max_tokens", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                TextField("200000", text: $runTokensText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .keyboardType(.numberPad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !runTokensText.isEmpty && parsedRunTokens == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.run_tokens", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Steps / Turn
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.run.max_steps", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                TextField("25", text: $runStepsText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .keyboardType(.numberPad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !runStepsText.isEmpty && parsedRunSteps == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.run_steps", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Cost / Turn
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.run.max_cost", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                HStack(spacing: 6) {
                    Text("$")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textMuted)
                    TextField("2.00", text: $runCostText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.decimalPad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !runCostText.isEmpty && parsedRunCost == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.run_cost", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Turn Timeout
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.run.timeout", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                HStack(spacing: 10) {
                    TextField("5", text: $runTimeoutText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.numberPad)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    Picker("", selection: $runTimeoutUnit) {
                        ForEach(DurationUnit.allCases) { unit in
                            Text(unit.localizedShortLabel).tag(unit)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(KorgiTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                if !runTimeoutText.isEmpty && parsedRunTimeoutSeconds == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.run_timeout", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Tool Failures
            VStack(alignment: .leading, spacing: 8) {
                Text(NSLocalizedString("settings.goal_limits.run.max_tool_failures", comment: ""))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)

                TextField("3", text: $runToolFailuresText)
                    .font(.body.monospacedDigit())
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .keyboardType(.numberPad)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                if !runToolFailuresText.isEmpty && parsedRunToolFailures == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.run_tool_failures", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
    }

    private func applyLoadedSettings(_ settings: UserSettings) {
        loadedSettings = settings
        costText = Self.formatDecimalInput(settings.goalMaxCostUsd)
        stepsText = "\(settings.goalMaxSteps)"
        applyDuration(seconds: settings.goalMaxDurationSeconds)
        runTokensText = "\(settings.runMaxTokens)"
        runStepsText = "\(settings.runMaxSteps)"
        runCostText = Self.formatDecimalInput(settings.runMaxCostUsd)
        applyRunTimeout(seconds: Int(settings.runTimeoutSeconds.rounded()))
        runToolFailuresText = "\(settings.runMaxToolFailures)"
    }

    private func applyDuration(seconds: Int) {
        let (unit, text) = Self.decomposeDuration(seconds: seconds)
        durationUnit = unit
        durationText = text
    }

    private func applyRunTimeout(seconds: Int) {
        let (unit, text) = Self.decomposeDuration(seconds: seconds)
        runTimeoutUnit = unit
        runTimeoutText = text
    }

    private static func decomposeDuration(seconds: Int) -> (DurationUnit, String) {
        if seconds >= 3_600 && seconds % 3_600 == 0 {
            return (.hours, "\(seconds / 3_600)")
        } else if seconds >= 60 && seconds % 60 == 0 {
            return (.minutes, "\(seconds / 60)")
        } else {
            return (.seconds, "\(seconds)")
        }
    }

    private func loadSettings() async {
        let startVersion = mutationVersion
        isLoading = true
        errorMessage = nil
        isUnsupportedByServer = false
        defer { isLoading = false }

        do {
            let settings = try await controller.apiClient.getSettings()
            guard mutationVersion == startVersion, !isMutating else { return }
            applyLoadedSettings(settings)
        } catch let error {
            guard mutationVersion == startVersion, !isMutating else { return }
            if error.errorCode == .notFound {
                isUnsupportedByServer = true
            } else {
                errorMessage = SettingsAPIErrorFormatter.message(
                    for: error,
                    fallbackKey: "settings.goal_limits.error.load"
                )
            }
        }
    }

    private func saveSettings() async {
        guard let cost = parsedCost,
              let steps = parsedSteps,
              let duration = parsedDurationSeconds,
              let runTokens = parsedRunTokens,
              let runSteps = parsedRunSteps,
              let runCost = parsedRunCost,
              let runTimeout = parsedRunTimeoutSeconds,
              let runToolFailures = parsedRunToolFailures,
              let loaded = loadedSettings
        else {
            return
        }

        let submittedCostText = costText
        let submittedStepsText = stepsText
        let submittedDurationText = durationText
        let submittedDurationUnit = durationUnit
        let submittedRunTokensText = runTokensText
        let submittedRunStepsText = runStepsText
        let submittedRunCostText = runCostText
        let submittedRunTimeoutText = runTimeoutText
        let submittedRunTimeoutUnit = runTimeoutUnit
        let submittedRunToolFailuresText = runToolFailuresText

        mutationVersion += 1
        isSaving = true
        errorMessage = nil
        successMessage = nil
        defer { isSaving = false }

        let request = UpdateUserSettingsRequest(
            goalMaxCostUsd: abs(cost - loaded.goalMaxCostUsd) > 0.0001 ? .set(cost) : .unchanged,
            goalMaxSteps: steps != loaded.goalMaxSteps ? .set(steps) : .unchanged,
            goalMaxDurationSeconds: duration != loaded.goalMaxDurationSeconds ? .set(duration) : .unchanged,
            runMaxSteps: runSteps != loaded.runMaxSteps ? .set(runSteps) : .unchanged,
            runMaxTokens: runTokens != loaded.runMaxTokens ? .set(runTokens) : .unchanged,
            runMaxCostUsd: abs(runCost - loaded.runMaxCostUsd) > 0.0001 ? .set(runCost) : .unchanged,
            runTimeoutSeconds: abs(Double(runTimeout) - loaded.runTimeoutSeconds) > 0.5 ? .set(Double(runTimeout)) : .unchanged,
            runMaxToolFailures: runToolFailures != loaded.runMaxToolFailures ? .set(runToolFailures) : .unchanged
        )

        do {
            let updated = try await controller.apiClient.updateSettings(request)
            loadedSettings = updated
            if costText == submittedCostText {
                costText = Self.formatDecimalInput(updated.goalMaxCostUsd)
            }
            if stepsText == submittedStepsText {
                stepsText = "\(updated.goalMaxSteps)"
            }
            if durationText == submittedDurationText && durationUnit == submittedDurationUnit {
                applyDuration(seconds: updated.goalMaxDurationSeconds)
            }
            if runTokensText == submittedRunTokensText {
                runTokensText = "\(updated.runMaxTokens)"
            }
            if runStepsText == submittedRunStepsText {
                runStepsText = "\(updated.runMaxSteps)"
            }
            if runCostText == submittedRunCostText {
                runCostText = Self.formatDecimalInput(updated.runMaxCostUsd)
            }
            if runTimeoutText == submittedRunTimeoutText && runTimeoutUnit == submittedRunTimeoutUnit {
                applyRunTimeout(seconds: Int(updated.runTimeoutSeconds.rounded()))
            }
            if runToolFailuresText == submittedRunToolFailuresText {
                runToolFailuresText = "\(updated.runMaxToolFailures)"
            }
            successMessage = NSLocalizedString("settings.goal_limits.saved", comment: "")
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.goal_limits.error.save"
            )
        }
    }

    private func resetToDefaults() async {
        mutationVersion += 1
        isResetting = true
        errorMessage = nil
        successMessage = nil
        defer { isResetting = false }

        do {
            let updated = try await controller.apiClient.updateSettings(.resetAllToDefaults)
            applyLoadedSettings(updated)
            successMessage = NSLocalizedString("settings.goal_limits.reset_done", comment: "")
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.goal_limits.error.save"
            )
        }
    }

    private static func formatDecimalInput(_ value: Double) -> String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}
