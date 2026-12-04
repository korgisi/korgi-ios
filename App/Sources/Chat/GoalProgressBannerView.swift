import KorgiCore
import SwiftUI
import UIKit

/// Pinned live progress banner for Goal Mode (`data-goal` + `ChatDetail.activeGoal`).
///
/// Displays live status, segment/step count, cost vs cap, todo progress, pause reason or
/// completion summary, inline Pause / Resume / +Continue / Cancel controls, and an expandable
/// details & todo checklist drawer.
struct GoalProgressBannerView: View {
    let goal: GoalDetail?
    let fallbackStatus: String?
    let todos: [TodoItem]
    let todoProgress: GoalTodoProgress
    let isHighlighted: Bool
    let isActionInFlight: Bool
    let isOffline: Bool
    let actionError: String?
    let onPause: () -> Void
    let onResume: (_ extendBudget: Bool) -> Void
    let onCancel: (_ goalId: String) -> Void
    let onDismissTerminal: () -> Void
    let onDismissError: () -> Void
    let onOpenGoalLimitsSettings: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var isExpanded: Bool = false
    @State private var goalIdPendingCancel: String?

    private var effectiveStatus: GoalStatus {
        if let goal {
            return goal.status
        }
        return GoalStatus(rawValue: (fallbackStatus ?? "active").lowercased())
    }

    private var statusTint: Color {
        switch effectiveStatus {
        case .active: KorgiTheme.primary
        case .waitingInput, .paused: .orange
        case .completed: .green
        case .failed: .red
        case .cancelled: KorgiTheme.textMuted
        case .unknown: KorgiTheme.primary
        }
    }

    private var statusIcon: String {
        switch effectiveStatus {
        case .active: "target"
        case .waitingInput: "hand.raised.fill"
        case .paused: "pause.circle.fill"
        case .completed: "checkmark.circle.fill"
        case .cancelled: "xmark.circle.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .unknown: "target"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow

            if let goal {
                if goal.status.isNonTerminal {
                    progressBar(for: goal)
                }

                if let detailLine = statusContextMessage(for: goal) {
                    statusContextRow(detailLine, isError: goal.status == .failed || goal.pauseReason == .error)
                }

                if let actionError, !actionError.isEmpty {
                    actionErrorRow(actionError)
                }

                if goal.status.isNonTerminal {
                    inlineControlsRow(for: goal)
                }

                if isExpanded {
                    ScrollView {
                        expandedDetails(for: goal)
                    }
                    .frame(maxHeight: 240)
                    .scrollIndicators(.automatic)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            } else if let actionError, !actionError.isEmpty {
                actionErrorRow(actionError)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            isHighlighted
                ? statusTint.opacity(0.14)
                : Color.clear
        )
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            Divider()
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: isHighlighted)
        .animation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08), value: isExpanded)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.goal.banner")
        .onChange(of: goal?.id) { _, newGoalId in
            if let pendingId = goalIdPendingCancel, pendingId != newGoalId {
                goalIdPendingCancel = nil
            }
        }
        .alert(
            NSLocalizedString("chat.goal.cancel_confirm.title", comment: ""),
            isPresented: Binding(
                get: { goalIdPendingCancel != nil },
                set: { if !$0 { goalIdPendingCancel = nil } }
            )
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                goalIdPendingCancel = nil
            }
            Button(NSLocalizedString("chat.goal.cancel_confirm.confirm", comment: ""), role: .destructive) {
                if let targetGoalId = goalIdPendingCancel {
                    goalIdPendingCancel = nil
                    triggerHaptic(.medium)
                    onCancel(targetGoalId)
                }
            }
        } message: {
            Text(NSLocalizedString("chat.goal.cancel_confirm.message", comment: ""))
        }
    }

    // MARK: - Header Row

    private var headerRow: some View {
        HStack(alignment: .center, spacing: 8) {
            Button {
                guard goal != nil else { return }
                withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: statusIcon)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(statusTint)
                            .accessibilityHidden(true)

                        Text(NSLocalizedString("chat.goal.banner_prefix", comment: ""))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)

                        Text(Self.localizedStatusLabel(effectiveStatus))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(statusTint)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(statusTint.opacity(0.14), in: Capsule())

                        if effectiveStatus == .active {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(KorgiTheme.primary)
                        }

                        Spacer(minLength: 0)
                    }

                    if let goal {
                        metricsSummaryLine(for: goal)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(headerAccessibilityLabel)
            .accessibilityHint(
                goal != nil
                    ? NSLocalizedString("chat.goal.a11y.toggle_details", comment: "")
                    : ""
            )

            if goal != nil {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.24, bounce: 0.08)) {
                        isExpanded.toggle()
                    }
                } label: {
                    Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(KorgiTheme.surfaceSubtle.opacity(0.8), in: Circle())
                        .frame(minWidth: 36, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isExpanded
                        ? NSLocalizedString("chat.goal.a11y.collapse", comment: "")
                        : NSLocalizedString("chat.goal.a11y.expand", comment: "")
                )
            }

            if effectiveStatus.isTerminal {
                Button {
                    onDismissTerminal()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 26, height: 26)
                        .background(KorgiTheme.surfaceSubtle.opacity(0.8), in: Circle())
                        .frame(minWidth: 36, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
                .accessibilityIdentifier("chat.goal.dismiss_button")
            }
        }
    }

    private func metricsSummaryLine(for goal: GoalDetail) -> some View {
        let segmentText = String(
            format: NSLocalizedString("chat.goal.metrics.segment_short", comment: ""),
            goal.displaySegmentCount
        )
        let stepsText = String(
            format: NSLocalizedString("chat.goal.metrics.steps_short", comment: ""),
            goal.totalSteps,
            goal.maxSteps
        )
        let costSpent = UsageCostFormatter.formatUSD(goal.costUsd)
        let costCap = UsageCostFormatter.formatUSD(goal.maxCostUsd)
        let costText = "\(costSpent) / \(costCap)"

        return HStack(spacing: 8) {
            Text("\(segmentText) · \(stepsText)")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(KorgiTheme.textSecondary)
                .lineLimit(1)

            Text("·")
                .font(.caption2)
                .foregroundStyle(KorgiTheme.textMuted)
                .accessibilityHidden(true)

            Text(costText)
                .font(.caption2.monospacedDigit().weight(.medium))
                .foregroundStyle(goal.costProgress >= 0.9 ? .orange : KorgiTheme.textSecondary)
                .lineLimit(1)

            if todoProgress.hasTodos {
                HStack(spacing: 3) {
                    Image(systemName: "checklist")
                        .font(.caption2)
                        .accessibilityHidden(true)
                    Text("\(todoProgress.completed)/\(todoProgress.totalActive)")
                        .font(.caption2.monospacedDigit().weight(.medium))
                }
                .foregroundStyle(
                    todoProgress.completed == todoProgress.totalActive
                        ? .green
                        : KorgiTheme.textSecondary
                )
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Capsule())
            }
        }
    }

    private func progressBar(for goal: GoalDetail) -> some View {
        let ratio: Double = {
            if goal.status == .paused && goal.pauseReason == .budgetReached {
                return max(goal.highestBudgetProgress, 1.0)
            }
            if todoProgress.hasTodos && goal.highestBudgetProgress < 0.8 {
                return max(todoProgress.fraction, goal.highestBudgetProgress)
            }
            return goal.highestBudgetProgress
        }()
        let barColor: Color = {
            if goal.status == .paused || goal.highestBudgetProgress >= 0.85 {
                return .orange
            }
            return statusTint
        }()

        return GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(KorgiTheme.border.opacity(0.35))
                Capsule()
                    .fill(barColor)
                    .frame(width: max(geometry.size.width * min(1, max(0.04, ratio)), 6))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    // MARK: - Context Message (Pause Reason / Summary / Error)

    private func statusContextMessage(for goal: GoalDetail) -> String? {
        switch goal.status {
        case .paused:
            switch goal.pauseReason {
            case .budgetReached:
                return NSLocalizedString("chat.goal.pause_reason.budget_reached", comment: "")
            case .stagnant:
                return NSLocalizedString("chat.goal.pause_reason.stagnant", comment: "")
            case .userPaused:
                return NSLocalizedString("chat.goal.pause_reason.user_paused", comment: "")
            case .error:
                if let lastError = goal.lastError?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !lastError.isEmpty
                {
                    return lastError
                }
                return NSLocalizedString("chat.goal.pause_reason.error", comment: "")
            case .unknown(let raw):
                return raw.replacingOccurrences(of: "_", with: " ").capitalized
            case nil:
                return nil
            }
        case .completed:
            let trimmed = goal.summary?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed?.isEmpty == false) ? trimmed : nil
        case .failed:
            let trimmed = goal.lastError?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (trimmed?.isEmpty == false) ? trimmed : nil
        case .active, .waitingInput, .cancelled, .unknown:
            return nil
        }
    }

    private func statusContextRow(_ text: String, isError: Bool) -> some View {
        HStack(alignment: .top, spacing: 6) {
            if isError {
                Image(systemName: "exclamationmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.top, 1)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(.caption)
                .foregroundStyle(isError ? .red : KorgiTheme.textSecondary)
                .lineLimit(isExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func actionErrorRow(_ message: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption2)
                .foregroundStyle(.red)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                onDismissError()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.red.opacity(0.8))
                    .frame(minWidth: 28, minHeight: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    // MARK: - Inline Controls

    private func inlineControlsRow(for goal: GoalDetail) -> some View {
        let controlsDisabled = isOffline || isActionInFlight

        return HStack(spacing: 8) {
            switch goal.status {
            case .active, .waitingInput:
                Button {
                    triggerHaptic(.light)
                    onPause()
                } label: {
                    Label(
                        NSLocalizedString("chat.goal.action.pause", comment: ""),
                        systemImage: "pause.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .disabled(controlsDisabled)
                .accessibilityIdentifier("chat.goal.pause_button")

                Button {
                    goalIdPendingCancel = goal.id
                } label: {
                    Label(
                        NSLocalizedString("chat.goal.action.cancel", comment: ""),
                        systemImage: "xmark"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(controlsDisabled)
                .accessibilityIdentifier("chat.goal.cancel_button")

            case .paused:
                let shouldExtend = goal.pauseReason?.supportsBudgetExtensionContinue == true
                Button {
                    triggerHaptic(.medium)
                    onResume(shouldExtend)
                } label: {
                    Label(
                        shouldExtend
                            ? NSLocalizedString("chat.goal.action.continue_extend", comment: "")
                            : NSLocalizedString("chat.goal.action.resume", comment: ""),
                        systemImage: "play.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(
                        controlsDisabled ? KorgiTheme.textMuted : KorgiTheme.primary,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(controlsDisabled)
                .accessibilityIdentifier(
                    shouldExtend ? "chat.goal.continue_button" : "chat.goal.resume_button"
                )

                if goal.pauseReason == .budgetReached {
                    Button {
                        onOpenGoalLimitsSettings()
                    } label: {
                        Label(
                            NSLocalizedString("chat.goal.action.adjust_limits", comment: ""),
                            systemImage: "slider.horizontal.3"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KorgiTheme.surfaceSubtle, in: Capsule())
                        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chat.goal.limits_button")
                }

                Button {
                    goalIdPendingCancel = goal.id
                } label: {
                    Label(
                        NSLocalizedString("chat.goal.action.cancel", comment: ""),
                        systemImage: "xmark"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.red.opacity(0.1), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(controlsDisabled)
                .accessibilityIdentifier("chat.goal.cancel_button")

            case .completed, .cancelled, .failed, .unknown:
                EmptyView()
            }

            if isActionInFlight {
                ProgressView()
                    .controlSize(.small)
                    .tint(KorgiTheme.primary)
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: - Expanded Details Drawer

    private func expandedDetails(for goal: GoalDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()

            VStack(alignment: .leading, spacing: 3) {
                Text(NSLocalizedString("chat.goal.details.objective", comment: ""))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(goal.objective)
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                detailStat(
                    label: NSLocalizedString("chat.goal.details.segments", comment: ""),
                    value: "\(goal.displaySegmentCount)"
                )
                detailStat(
                    label: NSLocalizedString("chat.goal.details.steps", comment: ""),
                    value: "\(goal.totalSteps)/\(goal.maxSteps)"
                )
                detailStat(
                    label: NSLocalizedString("chat.goal.details.spend", comment: ""),
                    value: "\(UsageCostFormatter.formatUSD(goal.costUsd))/\(UsageCostFormatter.formatUSD(goal.maxCostUsd))"
                )
                detailStat(
                    label: NSLocalizedString("chat.goal.details.elapsed", comment: ""),
                    value: "\(Self.formatDuration(goal.elapsedSeconds, locale: locale))/\(Self.formatDuration(goal.maxDurationSeconds, locale: locale))"
                )
            }

            if !todos.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(NSLocalizedString("chat.goal.details.todos", comment: ""))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                        Spacer()
                        Text("\(todoProgress.completed)/\(todoProgress.totalActive)")
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(todos.sorted(by: { $0.position < $1.position })) { item in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: todoIcon(for: item.status))
                                    .font(.caption2)
                                    .foregroundStyle(todoTint(for: item.status))
                                    .padding(.top, 2)
                                    .accessibilityHidden(true)
                                Text(item.content)
                                    .font(.caption)
                                    .foregroundStyle(
                                        item.status == .completed || item.status == .cancelled
                                            ? KorgiTheme.textMuted
                                            : KorgiTheme.textPrimary
                                    )
                                    .strikethrough(item.status == .cancelled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(Self.localizedTodoStatus(item.status))
                        }
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KorgiTheme.surfaceSubtle.opacity(0.7), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }

            if goal.pauseReason != .budgetReached {
                Button {
                    onOpenGoalLimitsSettings()
                } label: {
                    Label(
                        NSLocalizedString("chat.goal.details.open_limits", comment: ""),
                        systemImage: "slider.horizontal.3"
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.primary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func detailStat(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(KorgiTheme.textMuted)
            Text(value)
                .font(.caption2.monospacedDigit().weight(.semibold))
                .foregroundStyle(KorgiTheme.textPrimary)
                .lineLimit(1)
        }
    }

    private func todoIcon(for status: TodoStatus) -> String {
        switch status {
        case .completed: "checkmark.circle.fill"
        case .inProgress: "circle.inset.filled"
        case .cancelled: "xmark.circle"
        case .pending, .unknown: "circle"
        }
    }

    private func todoTint(for status: TodoStatus) -> Color {
        switch status {
        case .completed: .green
        case .inProgress: KorgiTheme.primary
        case .cancelled, .pending, .unknown: KorgiTheme.textMuted
        }
    }

    private var headerAccessibilityLabel: String {
        let prefix = NSLocalizedString("chat.goal.banner_prefix", comment: "")
        let statusLabel = Self.localizedStatusLabel(effectiveStatus)
        guard let goal else { return "\(prefix): \(statusLabel)" }
        let cost = "\(UsageCostFormatter.formatUSD(goal.costUsd)) / \(UsageCostFormatter.formatUSD(goal.maxCostUsd))"
        return "\(prefix): \(statusLabel), \(goal.totalSteps)/\(goal.maxSteps), \(cost)"
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    // MARK: - Formatting Helpers

    static func localizedStatusLabel(_ status: GoalStatus) -> String {
        switch status {
        case .active:
            NSLocalizedString("goal.status.active", comment: "")
        case .waitingInput:
            NSLocalizedString("goal.status.waiting_input", comment: "")
        case .paused:
            NSLocalizedString("goal.status.paused", comment: "")
        case .completed:
            NSLocalizedString("goal.status.completed", comment: "")
        case .cancelled:
            NSLocalizedString("goal.status.cancelled", comment: "")
        case .failed:
            NSLocalizedString("goal.status.failed", comment: "")
        case .unknown(let raw):
            raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedTodoStatus(_ status: TodoStatus) -> String {
        switch status {
        case .completed:
            NSLocalizedString("todo.status.completed", comment: "")
        case .inProgress:
            NSLocalizedString("todo.status.in_progress", comment: "")
        case .pending:
            NSLocalizedString("todo.status.pending", comment: "")
        case .cancelled:
            NSLocalizedString("todo.status.cancelled", comment: "")
        case .unknown(let raw):
            raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func formatDuration(_ seconds: Int, locale: Locale = KorgiLocalization.activeLanguage.locale) -> String {
        let clamped = max(0, seconds)
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.zeroFormattingBehavior = .dropAll
        if clamped < 60 {
            formatter.allowedUnits = [.second]
            return formatter.string(from: TimeInterval(clamped)) ?? "\(clamped)s"
        }
        let roundedMinutes = (clamped / 60) * 60
        formatter.allowedUnits = [.hour, .minute]
        return formatter.string(from: TimeInterval(roundedMinutes)) ?? "\(clamped / 60)m"
    }
}
