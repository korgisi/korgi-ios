import KorgiCore
import SwiftUI

/// User-editable default Goal mode caps (`GET / PATCH /api/v1/settings`)
/// plus read-only server per-turn run limits.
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
    @State private var isLoading: Bool = false
    @State private var isSaving: Bool = false
    @State private var isResetting: Bool = false
    @State private var isUnsupportedByServer: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var parsedCost: Double? {
        let normalized = costText
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized),
              value.isFinite,
              value > 0,
              value <= UserSettingsLimits.maxGoalCostUsd
        else {
            return nil
        }
        return (value * 100).rounded() / 100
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

    private var hasUnsavedChanges: Bool {
        guard let loaded = loadedSettings,
              let cost = parsedCost,
              let steps = parsedSteps,
              let duration = parsedDurationSeconds
        else {
            return false
        }
        return abs(cost - loaded.goalMaxCostUsd) > 0.0001
            || steps != loaded.goalMaxSteps
            || duration != loaded.goalMaxDurationSeconds
    }

    private var canSave: Bool {
        !isSaving
            && !isResetting
            && parsedCost != nil
            && parsedSteps != nil
            && parsedDurationSeconds != nil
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
                    actionButtons
                    serverRunLimitsCard(settings: settings)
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
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(NSLocalizedString("settings.goal_limits.max_cost", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                    HStack(spacing: 4) {
                        Text("$")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(KorgiTheme.textMuted)
                        TextField("5.00", text: $costText)
                            .font(.body.monospacedDigit())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 88)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                presetChipRow(values: [2.0, 5.0, 10.0, 25.0], label: { value in
                    UsageCostFormatter.formatUSD(value, locale: controller.appLocale)
                }, isSelected: { value in
                    if let current = parsedCost { abs(current - value) < 0.001 } else { false }
                }, onTap: { value in
                    costText = Self.formatDecimalInput(value)
                })

                if !costText.isEmpty && parsedCost == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.cost", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Steps
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(NSLocalizedString("settings.goal_limits.max_steps", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                    TextField("200", text: $stepsText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 96)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }

                presetChipRow(values: [50, 100, 200, 500], label: { "\($0)" }, isSelected: {
                    parsedSteps == $0
                }, onTap: { value in
                    stepsText = "\(value)"
                })

                if !stepsText.isEmpty && parsedSteps == nil {
                    Text(NSLocalizedString("settings.goal_limits.error.steps", comment: ""))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
            .padding(16)

            Divider().padding(.leading, 16)

            // Max Duration
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text(NSLocalizedString("settings.goal_limits.max_duration", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                    TextField("60", text: $durationText)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 72)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    Picker("", selection: $durationUnit) {
                        ForEach(DurationUnit.allCases) { unit in
                            Text(unit.localizedShortLabel).tag(unit)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(KorgiTheme.textSecondary)
                }

                presetChipRow(values: [1_800, 3_600, 7_200, 21_600], label: { seconds in
                    Self.formatDurationBadge(seconds)
                }, isSelected: { seconds in
                    parsedDurationSeconds == seconds
                }, onTap: { seconds in
                    applyDuration(seconds: seconds)
                })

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

    private func serverRunLimitsCard(settings: UserSettings) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("settings.goal_limits.section.server_run_limits", comment: ""),
            footer: NSLocalizedString("settings.goal_limits.server_run_limits_footer", comment: "")
        ) {
            readOnlyRow(
                label: NSLocalizedString("settings.goal_limits.run.max_steps", comment: ""),
                value: UsageCostFormatter.formatTokens(settings.runMaxSteps, locale: controller.appLocale)
            )
            Divider().padding(.leading, 16)
            readOnlyRow(
                label: NSLocalizedString("settings.goal_limits.run.max_tokens", comment: ""),
                value: UsageCostFormatter.formatTokens(settings.runMaxTokens, locale: controller.appLocale)
            )
            Divider().padding(.leading, 16)
            readOnlyRow(
                label: NSLocalizedString("settings.goal_limits.run.max_cost", comment: ""),
                value: UsageCostFormatter.formatUSD(settings.runMaxCostUsd, locale: controller.appLocale)
            )
            Divider().padding(.leading, 16)
            readOnlyRow(
                label: NSLocalizedString("settings.goal_limits.run.timeout", comment: ""),
                value: Self.formatDurationBadge(Int(settings.runTimeoutSeconds.rounded()))
            )
            Divider().padding(.leading, 16)
            readOnlyRow(
                label: NSLocalizedString("settings.goal_limits.run.max_tool_failures", comment: ""),
                value: "\(settings.runMaxToolFailures)"
            )
        }
    }

    private func readOnlyRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textPrimary)
            Spacer()
            Text(value)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(KorgiTheme.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func presetChipRow<T: Hashable>(
        values: [T],
        label: @escaping (T) -> String,
        isSelected: @escaping (T) -> Bool,
        onTap: @escaping (T) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { value in
                let selected = isSelected(value)
                Button {
                    onTap(value)
                } label: {
                    Text(label(value))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(selected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(selected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle)
                        )
                        .overlay(
                            Capsule()
                                .stroke(
                                    selected ? KorgiTheme.primary.opacity(0.45) : KorgiTheme.border.opacity(0.55),
                                    lineWidth: 0.7
                                )
                        )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    private func applyLoadedSettings(_ settings: UserSettings) {
        loadedSettings = settings
        costText = Self.formatDecimalInput(settings.goalMaxCostUsd)
        stepsText = "\(settings.goalMaxSteps)"
        applyDuration(seconds: settings.goalMaxDurationSeconds)
    }

    private func applyDuration(seconds: Int) {
        if seconds >= 3_600 && seconds % 3_600 == 0 {
            durationUnit = .hours
            durationText = "\(seconds / 3_600)"
        } else if seconds >= 60 && seconds % 60 == 0 {
            durationUnit = .minutes
            durationText = "\(seconds / 60)"
        } else {
            durationUnit = .seconds
            durationText = "\(seconds)"
        }
    }

    private func loadSettings() async {
        isLoading = true
        errorMessage = nil
        isUnsupportedByServer = false
        defer { isLoading = false }

        do {
            let settings = try await controller.apiClient.getSettings()
            applyLoadedSettings(settings)
        } catch let error {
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
              let loaded = loadedSettings
        else {
            return
        }

        isSaving = true
        errorMessage = nil
        successMessage = nil
        defer { isSaving = false }

        let request = UpdateUserSettingsRequest(
            goalMaxCostUsd: abs(cost - loaded.goalMaxCostUsd) > 0.0001 ? .set(cost) : .unchanged,
            goalMaxSteps: steps != loaded.goalMaxSteps ? .set(steps) : .unchanged,
            goalMaxDurationSeconds: duration != loaded.goalMaxDurationSeconds ? .set(duration) : .unchanged
        )

        do {
            let updated = try await controller.apiClient.updateSettings(request)
            applyLoadedSettings(updated)
            successMessage = NSLocalizedString("settings.goal_limits.saved", comment: "")
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.goal_limits.error.save"
            )
        }
    }

    private func resetToDefaults() async {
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

    private static func formatDurationBadge(_ seconds: Int) -> String {
        if seconds >= 3_600 && seconds % 3_600 == 0 {
            return "\(seconds / 3_600)h"
        }
        if seconds >= 60 && seconds % 60 == 0 {
            return "\(seconds / 60)m"
        }
        return "\(seconds)s"
    }
}
