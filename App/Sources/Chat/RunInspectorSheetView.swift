import KorgiCore
import SwiftUI
import UIKit

/// Sheet presenting full telemetry for a run (`GET /api/v1/runs/{id}`), including bot identity,
/// model, status & stop reason, steps/requests, tool call count, token breakdown, OpenRouter-reported
/// cost, duration, linked goal ID, and tappable child `subagent` / `bot_consult` runs.
struct RunInspectorSheetView: View {
    @Bindable var controller: AppSessionController
    let runId: String

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            RunInspectorDetailView(controller: controller, runId: runId)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(NSLocalizedString("common.close", comment: "")) {
                            dismiss()
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}

struct RunInspectorDetailView: View {
    @Bindable var controller: AppSessionController
    let runId: String

    @Environment(\.locale) private var locale
    @State private var run: RunDetail?
    @State private var isLoading: Bool = true
    @State private var errorMessage: String?
    @State private var copiedFieldId: String?

    var body: some View {
        Group {
            if isLoading && run == nil {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(KorgiTheme.primary)
                    Text(NSLocalizedString("chat.run_inspector.loading", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textSecondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage, run == nil {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(KorgiTheme.primary)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                    Button(NSLocalizedString("chat.error.retry", comment: "")) {
                        Task { await loadRun() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KorgiTheme.primary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let run {
                runContentList(run)
            }
        }
        .navigationTitle(navigationTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: runId) {
            await loadRun()
        }
    }

    private var navigationTitle: String {
        guard let run else {
            return NSLocalizedString("chat.run_inspector.title", comment: "")
        }
        switch run.trigger {
        case .subagent:
            return NSLocalizedString("chat.run_inspector.title_subagent", comment: "")
        case .botConsult:
            return NSLocalizedString("chat.run_inspector.title_bot_consult", comment: "")
        default:
            return NSLocalizedString("chat.run_inspector.title", comment: "")
        }
    }

    private func runContentList(_ run: RunDetail) -> some View {
        List {
            overviewSection(run)
            activityAndCostSection(run)
            tokensSection(run)

            if !run.childRuns.isEmpty {
                childRunsSection(run.childRuns)
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await loadRun()
        }
    }

    // MARK: - Sections

    private func overviewSection(_ run: RunDetail) -> some View {
        Section(NSLocalizedString("chat.run_inspector.section.overview", comment: "")) {
            if let botIdentity = resolvedBotIdentity(for: run) {
                HStack(spacing: 10) {
                    Text(NSLocalizedString("chat.run_inspector.field.bot", comment: ""))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Spacer()
                    HStack(spacing: 6) {
                        if let avatar = botIdentity.avatar, !avatar.isEmpty {
                            Text(avatar)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.primary)
                        }
                        Text(botIdentity.name)
                            .fontWeight(.semibold)
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                }
            }

            if let agentType = run.agentType, !agentType.isEmpty {
                inspectorRow(
                    label: NSLocalizedString("chat.run_inspector.field.agent_type", comment: ""),
                    value: ChatToolLocalizer.localizedSubagentType(SubagentKind(rawValue: agentType))
                )
            }

            if let description = run.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty
            {
                VStack(alignment: .leading, spacing: 4) {
                    Text(NSLocalizedString("chat.run_inspector.field.description", comment: ""))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Text(description)
                        .font(.footnote)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }

            if let model = run.model, !model.isEmpty {
                HStack(spacing: 8) {
                    Text(NSLocalizedString("chat.run_inspector.field.model", comment: ""))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Spacer()
                    Text(model)
                        .font(.footnote.monospaced())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .multilineTextAlignment(.trailing)
                        .textSelection(.enabled)
                }
            }

            HStack {
                Text(NSLocalizedString("chat.run_inspector.field.status", comment: ""))
                    .foregroundStyle(KorgiTheme.textSecondary)
                Spacer()
                runStatusBadge(run.status)
            }

            if let stopReason = run.stopReason, !stopReason.isEmpty {
                inspectorRow(
                    label: NSLocalizedString("chat.run_inspector.field.stop_reason", comment: ""),
                    value: ChatToolLocalizer.localizedStopReason(stopReason)
                )
            }

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.trigger", comment: ""),
                value: Self.localizedTrigger(run.trigger)
            )

            if let duration = run.duration() {
                inspectorRow(
                    label: NSLocalizedString("chat.run_inspector.field.duration", comment: ""),
                    value: Self.formatDuration(duration)
                )
            }

            if let goalId = run.goalId, !goalId.isEmpty {
                copyableIdRow(
                    id: "goalId",
                    label: NSLocalizedString("chat.run_inspector.field.goal_id", comment: ""),
                    value: goalId
                )
            }

            copyableIdRow(
                id: "runId",
                label: NSLocalizedString("chat.run_inspector.field.run_id", comment: ""),
                value: run.id
            )

            if let error = run.error, !error.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Label(
                        NSLocalizedString("chat.run_inspector.field.error", comment: ""),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    Text(error)
                        .font(.caption.monospaced())
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private func activityAndCostSection(_ run: RunDetail) -> some View {
        Section(NSLocalizedString("chat.run_inspector.section.activity", comment: "")) {
            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.requests", comment: ""),
                value: Self.formatInt(run.requests, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.tool_calls", comment: ""),
                value: Self.formatInt(run.toolCalls, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.cost", comment: ""),
                value: run.costUsd.map { UsageCostFormatter.formatUSD($0) } ?? "—",
                monospaced: true,
                emphasized: true
            )
        }
    }

    private func tokensSection(_ run: RunDetail) -> some View {
        Section(NSLocalizedString("chat.run_inspector.section.tokens", comment: "")) {
            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.input_tokens", comment: ""),
                value: Self.formatInt(run.inputTokens, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.output_tokens", comment: ""),
                value: Self.formatInt(run.outputTokens, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.cache_read_tokens", comment: ""),
                value: Self.formatInt(run.cacheReadTokens, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.cache_write_tokens", comment: ""),
                value: Self.formatInt(run.cacheWriteTokens, locale: locale),
                monospaced: true
            )

            inspectorRow(
                label: NSLocalizedString("chat.run_inspector.field.total_tokens", comment: ""),
                value: Self.formatInt(run.totalTokens, locale: locale),
                monospaced: true,
                emphasized: true
            )
        }
    }

    private func childRunsSection(_ childRuns: [ChildRunSummary]) -> some View {
        Section(
            String(
                format: NSLocalizedString("chat.run_inspector.section.child_runs", comment: ""),
                childRuns.count
            )
        ) {
            ForEach(childRuns) { child in
                NavigationLink {
                    RunInspectorDetailView(controller: controller, runId: child.id)
                } label: {
                    childRunRow(child)
                }
            }
        }
    }

    private func childRunRow(_ child: ChildRunSummary) -> some View {
        let isBotConsult = child.resolvedTrigger == .botConsult
        let matchedBot = child.botId.flatMap { botId in
            controller.cachedBots.first { $0.id == botId }
        }
        let avatar = child.botAvatar ?? matchedBot?.avatarEmoji
        let title: String = {
            if isBotConsult {
                let name = child.botName ?? matchedBot?.name
                if let name, !name.isEmpty { return name }
                return NSLocalizedString("chat.bot_call.default_bot_name", comment: "")
            }
            if let description = child.description?.trimmingCharacters(in: .whitespacesAndNewlines),
               !description.isEmpty
            {
                return description
            }
            if let agentType = child.agentType, !agentType.isEmpty {
                return ChatToolLocalizer.localizedSubagentType(SubagentKind(rawValue: agentType))
            }
            return NSLocalizedString("chat.tool.name.task", comment: "")
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if isBotConsult {
                    if let avatar, !avatar.isEmpty {
                        Text(avatar)
                            .font(.subheadline)
                    } else {
                        Image(systemName: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                    }
                } else {
                    let kind = SubagentKind(rawValue: child.agentType ?? "general")
                    Image(systemName: kind.symbolName)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                }

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(2)

                Spacer(minLength: 6)

                runStatusBadge(child.status)
            }

            HStack(spacing: 8) {
                Text(
                    isBotConsult
                        ? NSLocalizedString("chat.run_inspector.trigger.bot_consult", comment: "")
                        : ChatToolLocalizer.localizedSubagentType(SubagentKind(rawValue: child.agentType ?? "general"))
                )
                .font(.caption2.weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)

                Text("·")
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)

                Text(
                    String(
                        format: NSLocalizedString("chat.run_inspector.child.tokens_short", comment: ""),
                        Self.formatInt(child.totalTokens, locale: locale)
                    )
                )
                .font(.caption2.monospacedDigit())
                .foregroundStyle(KorgiTheme.textSecondary)

                if let cost = child.costUsd {
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                    Text(UsageCostFormatter.formatUSD(cost))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textSecondary)
                }

                if let duration = child.duration() {
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                    Text(Self.formatDuration(duration))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(KorgiTheme.textSecondary)
                }
            }
        }
        .padding(.vertical, 3)
    }

    // MARK: - Helpers

    private func inspectorRow(
        label: String,
        value: String,
        monospaced: Bool = false,
        emphasized: Bool = false
    ) -> some View {
        HStack(spacing: 12) {
            Text(label)
                .foregroundStyle(KorgiTheme.textSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(monospaced ? .subheadline.monospacedDigit().weight(emphasized ? .semibold : .regular) : .subheadline.weight(emphasized ? .semibold : .regular))
                .foregroundStyle(KorgiTheme.textPrimary)
                .multilineTextAlignment(.trailing)
        }
    }

    private func copyableIdRow(id: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .foregroundStyle(KorgiTheme.textSecondary)
            Spacer(minLength: 8)
            Button {
                UIPasteboard.general.string = value
                copiedFieldId = id
                Task { @MainActor in
                    try? await Task.sleep(for: .seconds(1.5))
                    if copiedFieldId == id {
                        copiedFieldId = nil
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(value)
                        .font(.caption.monospaced())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: copiedFieldId == id ? "checkmark" : "doc.on.doc")
                        .font(.caption2)
                        .foregroundStyle(copiedFieldId == id ? .green : KorgiTheme.textMuted)
                }
            }
            .buttonStyle(.plain)
        }
    }

    private func runStatusBadge(_ status: RunStatus) -> some View {
        let tint: Color = switch status {
        case .running: KorgiTheme.primary
        case .completed: .green
        case .waitingInput, .interrupted: .orange
        case .aborted: KorgiTheme.textMuted
        case .failed: .red
        case .unknown: KorgiTheme.textSecondary
        }
        return Text(Self.localizedRunStatus(status))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }

    private func resolvedBotIdentity(for run: RunDetail) -> (name: String, avatar: String?)? {
        if let name = run.botName, !name.isEmpty {
            return (name, run.botAvatar)
        }
        if let botId = run.botId,
           let matched = controller.cachedBots.first(where: { $0.id == botId })
        {
            return (matched.name, run.botAvatar ?? matched.avatarEmoji)
        }
        return nil
    }

    private func loadRun() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            run = try await controller.apiClient.getRun(id: runId)
        } catch let error {
            if error.isOfflineError {
                errorMessage = NSLocalizedString("offline.banner", comment: "")
            } else if error.errorCode == .notFound {
                errorMessage = NSLocalizedString("chat.run_inspector.error.not_found", comment: "")
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                errorMessage = NSLocalizedString("chat.run_inspector.error.load", comment: "")
            }
        }
    }

    // MARK: - Formatting

    static func localizedRunStatus(_ status: RunStatus) -> String {
        switch status {
        case .running: NSLocalizedString("chat.run.status.running", comment: "")
        case .waitingInput: NSLocalizedString("chat.run.status.waiting_input", comment: "")
        case .completed: NSLocalizedString("chat.run.status.completed", comment: "")
        case .aborted: NSLocalizedString("chat.run.status.aborted", comment: "")
        case .failed: NSLocalizedString("chat.run.status.failed", comment: "")
        case .interrupted: NSLocalizedString("chat.run.status.interrupted", comment: "")
        case .unknown(let raw): raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func localizedTrigger(_ trigger: RunTrigger) -> String {
        switch trigger {
        case .user: NSLocalizedString("chat.run_inspector.trigger.user", comment: "")
        case .scheduled: NSLocalizedString("chat.run_inspector.trigger.scheduled", comment: "")
        case .subagent: NSLocalizedString("chat.run_inspector.trigger.subagent", comment: "")
        case .botConsult: NSLocalizedString("chat.run_inspector.trigger.bot_consult", comment: "")
        case .goal: NSLocalizedString("chat.run_inspector.trigger.goal", comment: "")
        case .unknown(let raw): raw.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, seconds)
        if clamped < 1 {
            let ms = Int((clamped * 1000).rounded())
            return "\(ms) ms"
        }
        if clamped < 60 {
            return String(format: "%.1f s", clamped)
        }
        let totalSeconds = Int(clamped.rounded())
        let minutes = totalSeconds / 60
        let remainder = totalSeconds % 60
        if minutes < 60 {
            return "\(minutes)m \(remainder)s"
        }
        let hours = minutes / 60
        let remMinutes = minutes % 60
        return "\(hours)h \(remMinutes)m"
    }

    static func formatInt(_ value: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
