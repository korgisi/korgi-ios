import KorgiCore
import SwiftUI

struct BotRoutinesView: View {
    let controller: AppSessionController
    let bot: BotSummary

    @State private var routines: [BotRoutine] = []
    @State private var isLoading = false
    @State private var loadErrorMessage: String?
    @State private var mutationErrorMessage: String?
    @State private var mutatingIds: Set<String> = []
    @State private var pendingDeleteRoutine: BotRoutine?
    @State private var loadGeneration = 0
    @State private var mutationVersion = 0
    @State private var needsReloadAfterMutation = false

    private var displayedErrorMessage: String? {
        mutationErrorMessage ?? loadErrorMessage
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let errorMessage = displayedErrorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if isLoading && routines.isEmpty {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 48)
                } else if routines.isEmpty {
                    emptyStateCard
                } else {
                    routinesListCard
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 32)
        }
        .background(KorgiTheme.background)
        .navigationTitle(NSLocalizedString("bots.routines.title", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadRoutines()
        }
        .task {
            await loadRoutines()
        }
        .onChange(of: controller.lastBotUpdatedSignal) { _, _ in
            Task { await loadRoutines() }
        }
        .alert(
            NSLocalizedString("bots.routines.delete_confirm.title", comment: ""),
            isPresented: Binding(
                get: { pendingDeleteRoutine != nil },
                set: { if !$0 { pendingDeleteRoutine = nil } }
            ),
            presenting: pendingDeleteRoutine
        ) { routine in
            Button(NSLocalizedString("common.delete", comment: ""), role: .destructive) {
                Task { await deleteRoutine(routine) }
            }
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
        } message: { routine in
            Text(
                String(
                    format: NSLocalizedString("bots.routines.delete_confirm.message", comment: ""),
                    routine.title
                )
            )
        }
    }

    private var emptyStateCard: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.routines.section.title", comment: "")
        ) {
            VStack(spacing: 12) {
                Image(systemName: "clock.arrow.2.circlepath")
                    .font(.system(size: 32, weight: .light))
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(NSLocalizedString("bots.routines.empty.title", comment: ""))
                    .font(.headline)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Text(
                    String(
                        format: NSLocalizedString("bots.routines.empty.subtitle", comment: ""),
                        bot.name
                    )
                )
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textSecondary)
                .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 28)
        }
    }

    private var routinesListCard: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.routines.section.title", comment: ""),
            footer: NSLocalizedString("bots.routines.section.footer", comment: "")
        ) {
            ForEach(Array(routines.enumerated()), id: \.element.id) { index, routine in
                if index > 0 {
                    Divider().padding(.leading, 16)
                }
                routineRow(routine)
            }
        }
    }

    private func routineRow(_ routine: BotRoutine) -> some View {
        let isMutating = mutatingIds.contains(routine.id)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(routine.title)
                            .font(.body.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(2)
                        statusPill(enabled: routine.enabled)
                    }
                    Text(CronScheduleFormatter.describe(cron: routine.cron, timezone: routine.timezone))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                }

                Spacer(minLength: 8)

                if isMutating {
                    ProgressView()
                        .controlSize(.small)
                        .frame(width: 51, height: 31)
                } else {
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { routine.enabled },
                            set: { newValue in
                                Task { await setEnabled(newValue, for: routine) }
                            }
                        )
                    )
                    .labelsHidden()
                    .disabled(controller.isOffline)
                    .accessibilityLabel(routine.title)
                }
            }

            HStack(spacing: 12) {
                if routine.enabled, let nextRunAt = routine.nextRunAt {
                    Label(
                        String(
                            format: NSLocalizedString("bots.routines.next_run", comment: ""),
                            nextRunAt.formatted(date: .abbreviated, time: .shortened)
                        ),
                        systemImage: "calendar.badge.clock"
                    )
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                } else if !routine.enabled {
                    Label(
                        NSLocalizedString("bots.routines.status.paused", comment: ""),
                        systemImage: "pause.circle"
                    )
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                }

                if routine.lastRunStatus == .failed {
                    Label(
                        NSLocalizedString("bots.routines.last_run_failed", comment: ""),
                        systemImage: "exclamationmark.triangle.fill"
                    )
                    .font(.caption2)
                    .foregroundStyle(.orange)
                }

                Spacer()

                Button(role: .destructive) {
                    pendingDeleteRoutine = routine
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(Color.red.opacity(0.85))
                        .padding(6)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isMutating || controller.isOffline)
                .accessibilityLabel(NSLocalizedString("common.delete", comment: ""))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityIdentifier("bots.routines.row.\(routine.id)")
    }

    private func statusPill(enabled: Bool) -> some View {
        Text(
            NSLocalizedString(
                enabled ? "bots.routines.status.active" : "bots.routines.status.paused",
                comment: ""
            )
        )
        .font(.caption2.weight(.semibold))
        .foregroundStyle(enabled ? Color.green : KorgiTheme.textMuted)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            (enabled ? Color.green.opacity(0.14) : KorgiTheme.textMuted.opacity(0.12)),
            in: Capsule()
        )
    }

    @MainActor
    private func loadRoutines() async {
        loadGeneration += 1
        let generation = loadGeneration
        let startingMutation = mutationVersion
        let startedWhileMutating = !mutatingIds.isEmpty
        isLoading = true
        defer {
            if generation == loadGeneration {
                isLoading = false
            }
        }
        do {
            let loaded = try await controller.apiClient.listBotRoutines(botId: bot.id)
            guard generation == loadGeneration else { return }
            if startedWhileMutating || mutationVersion != startingMutation || !mutatingIds.isEmpty {
                if mutatingIds.isEmpty {
                    Task { await loadRoutines() }
                } else {
                    needsReloadAfterMutation = true
                }
                return
            }
            routines = loaded
            loadErrorMessage = nil
        } catch {
            guard generation == loadGeneration else { return }
            loadErrorMessage = routineErrorMessage(for: error)
        }
    }

    @MainActor
    private func finishMutation(id: String) {
        mutatingIds.remove(id)
        mutationVersion += 1
        if mutatingIds.isEmpty && needsReloadAfterMutation {
            needsReloadAfterMutation = false
            Task { await loadRoutines() }
        }
    }

    @MainActor
    private func setEnabled(_ enabled: Bool, for routine: BotRoutine) async {
        guard !mutatingIds.contains(routine.id) else { return }
        mutatingIds.insert(routine.id)
        mutationVersion += 1
        mutationErrorMessage = nil
        defer { finishMutation(id: routine.id) }

        do {
            let updated: BotRoutine = if enabled {
                try await controller.apiClient.resumeBotRoutine(botId: bot.id, routineId: routine.id)
            } else {
                try await controller.apiClient.pauseBotRoutine(botId: bot.id, routineId: routine.id)
            }
            if let idx = routines.firstIndex(where: { $0.id == routine.id }) {
                routines[idx] = updated
            }
        } catch {
            mutationErrorMessage = routineErrorMessage(for: error)
        }
    }

    @MainActor
    private func deleteRoutine(_ routine: BotRoutine) async {
        guard !mutatingIds.contains(routine.id) else { return }
        mutatingIds.insert(routine.id)
        mutationVersion += 1
        mutationErrorMessage = nil
        defer { finishMutation(id: routine.id) }

        do {
            _ = try await controller.apiClient.deleteBotRoutine(botId: bot.id, routineId: routine.id)
            routines.removeAll { $0.id == routine.id }
        } catch {
            mutationErrorMessage = routineErrorMessage(for: error)
        }
    }

    private func routineErrorMessage(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .notFound:
                return NSLocalizedString("bots.error.not_found", comment: "")
            default:
                return NSLocalizedString("error.generic", comment: "")
            }
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        default:
            return NSLocalizedString("error.generic", comment: "")
        }
    }
}
