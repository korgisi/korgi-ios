import KorgiCore
import SwiftUI

/// OpenRouter BYOK usage & cost breakdown (`GET /api/v1/usage`) by UTC day, bot, and model.
struct UsageSettingsView: View {
    @Bindable var controller: AppSessionController

    private enum BreakdownMode: String, CaseIterable, Identifiable {
        case byDay
        case byBot
        case byModel

        var id: String { rawValue }

        var localizedTitle: String {
            switch self {
            case .byDay: NSLocalizedString("settings.usage.tab.day", comment: "")
            case .byBot: NSLocalizedString("settings.usage.tab.bot", comment: "")
            case .byModel: NSLocalizedString("settings.usage.tab.model", comment: "")
            }
        }
    }

    @State private var rangePreset: UsageDateRangePreset = .thirtyDays
    @State private var breakdownMode: BreakdownMode = .byDay
    @State private var usage: Usage?
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?
    @State private var loadSequence: Int = 0

    private var breakdown: UsageBreakdown {
        UsageBreakdown(entries: usage?.entries ?? [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SettingsStatusBanner(
                    message: NSLocalizedString("settings.usage.byok_notice", comment: ""),
                    tone: .info
                )

                // UTC Date Range Picker
                Picker("", selection: $rangePreset) {
                    Text(NSLocalizedString("settings.usage.range.7d", comment: ""))
                        .tag(UsageDateRangePreset.sevenDays)
                    Text(NSLocalizedString("settings.usage.range.30d", comment: ""))
                        .tag(UsageDateRangePreset.thirtyDays)
                    Text(NSLocalizedString("settings.usage.range.90d", comment: ""))
                        .tag(UsageDateRangePreset.ninetyDays)
                }
                .pickerStyle(.segmented)

                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if isLoading && usage == nil {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else if let usage {
                    totalsCard(usage)

                    Picker("", selection: $breakdownMode) {
                        ForEach(BreakdownMode.allCases) { mode in
                            Text(mode.localizedTitle).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    if usage.entries.isEmpty {
                        emptyUsageCard
                    } else {
                        switch breakdownMode {
                        case .byDay:
                            dayBreakdownList
                        case .byBot:
                            botBreakdownList(totalCost: usage.totals.costUsd, totalTokens: usage.totals.totalTokens)
                        case .byModel:
                            modelBreakdownList(totalCost: usage.totals.costUsd, totalTokens: usage.totals.totalTokens)
                        }
                    }
                } else {
                    Button {
                        Task { await loadUsage() }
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
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.usage", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadUsage()
        }
        .task(id: rangePreset) {
            await loadUsage()
        }
    }

    private func totalsCard(_ usage: Usage) -> some View {
        SettingsSectionCard(
            title: String(
                format: NSLocalizedString("settings.usage.period_utc", comment: ""),
                usage.from,
                usage.to
            )
        ) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(NSLocalizedString("settings.usage.total_cost", comment: ""))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textMuted)
                        Text(UsageCostFormatter.formatUSD(usage.totals.costUsd, locale: controller.appLocale))
                            .font(.title.bold().monospacedDigit())
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    Spacer()
                    if isLoading {
                        ProgressView()
                    }
                }

                Divider()

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), alignment: .leading),
                        GridItem(.flexible(), alignment: .leading),
                    ],
                    spacing: 12
                ) {
                    metricCell(
                        label: NSLocalizedString("settings.usage.metric.total_tokens", comment: ""),
                        value: UsageCostFormatter.formatTokens(usage.totals.totalTokens, locale: controller.appLocale)
                    )
                    metricCell(
                        label: NSLocalizedString("settings.usage.metric.runs_requests", comment: ""),
                        value: "\(UsageCostFormatter.formatTokens(usage.totals.runs, locale: controller.appLocale)) / \(UsageCostFormatter.formatTokens(usage.totals.requests, locale: controller.appLocale))"
                    )
                    metricCell(
                        label: NSLocalizedString("settings.usage.metric.input_tokens", comment: ""),
                        value: UsageCostFormatter.formatTokens(usage.totals.inputTokens, locale: controller.appLocale)
                    )
                    metricCell(
                        label: NSLocalizedString("settings.usage.metric.output_tokens", comment: ""),
                        value: UsageCostFormatter.formatTokens(usage.totals.outputTokens, locale: controller.appLocale)
                    )
                }
            }
            .padding(16)
        }
    }

    private func metricCell(label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
            Text(value)
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(KorgiTheme.textPrimary)
        }
    }

    private var emptyUsageCard: some View {
        SettingsSectionCard {
            VStack(spacing: 8) {
                Image(systemName: "chart.bar.xaxis")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.textMuted)
                Text(NSLocalizedString("settings.usage.empty.title", comment: ""))
                    .font(.headline)
                    .foregroundStyle(KorgiTheme.textPrimary)
                Text(NSLocalizedString("settings.usage.empty.subtitle", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private var dayBreakdownList: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(breakdown.byDay) { day in
                SettingsSectionCard {
                    VStack(spacing: 0) {
                        HStack {
                            Text("\(day.date) UTC")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                                .foregroundStyle(KorgiTheme.textPrimary)
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(UsageCostFormatter.formatUSD(day.totals.costUsd, locale: controller.appLocale))
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .foregroundStyle(KorgiTheme.textPrimary)
                                Text(
                                    String(
                                        format: NSLocalizedString("settings.usage.tokens_short", comment: ""),
                                        UsageCostFormatter.formatTokens(day.totals.totalTokens, locale: controller.appLocale)
                                    )
                                )
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(KorgiTheme.textMuted)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 16)

                        ForEach(Array(day.entries.enumerated()), id: \.offset) { index, entry in
                            HStack(spacing: 10) {
                                ModelProviderGlyphView(modelId: entry.model, size: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ModelProviderInfo.shortModelName(for: entry.model))
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                        .lineLimit(1)

                                    Text(entryContextLine(entry))
                                        .font(.caption2)
                                        .foregroundStyle(KorgiTheme.textMuted)
                                        .lineLimit(1)
                                }

                                Spacer(minLength: 8)

                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(UsageCostFormatter.formatUSD(entry.costUsd, locale: controller.appLocale))
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                    Text(
                                        String(
                                            format: NSLocalizedString("settings.usage.tokens_short", comment: ""),
                                            UsageCostFormatter.formatTokens(entry.totalTokens, locale: controller.appLocale)
                                        )
                                    )
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(KorgiTheme.textMuted)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)

                            if index < day.entries.count - 1 {
                                Divider().padding(.leading, 50)
                            }
                        }
                    }
                }
            }
        }
    }

    private func botBreakdownList(totalCost: Double, totalTokens: Int) -> some View {
        let botGroups = breakdown.byBot
        return SettingsSectionCard {
            ForEach(Array(botGroups.enumerated()), id: \.element.id) { index, group in
                let displayName = group.isRegularChats
                    ? NSLocalizedString("settings.usage.regular_chats", comment: "")
                    : (group.botName ?? group.botId ?? NSLocalizedString("sidebar.nav.bots", comment: ""))
                let ratio = shareRatio(
                    partCost: group.totals.costUsd,
                    totalCost: totalCost,
                    partTokens: group.totals.totalTokens,
                    totalTokens: totalTokens
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image(systemName: group.isRegularChats ? "bubble.left.and.bubble.right" : "sparkles")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KorgiTheme.primary)
                            .frame(width: 28, height: 28)
                            .background(KorgiTheme.primarySoft, in: Circle())

                        VStack(alignment: .leading, spacing: 2) {
                            Text(displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)
                            Text(tokenAndRunDetail(group.totals))
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text(UsageCostFormatter.formatUSD(group.totals.costUsd, locale: controller.appLocale))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }

                    shareBar(ratio: ratio)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if index < botGroups.count - 1 {
                    Divider().padding(.leading, 16)
                }
            }
        }
    }

    private func modelBreakdownList(totalCost: Double, totalTokens: Int) -> some View {
        let modelGroups = breakdown.byModel
        return SettingsSectionCard {
            ForEach(Array(modelGroups.enumerated()), id: \.element.id) { index, group in
                let provider = ModelProviderInfo(modelId: group.model)
                let ratio = shareRatio(
                    partCost: group.totals.costUsd,
                    totalCost: totalCost,
                    partTokens: group.totals.totalTokens,
                    totalTokens: totalTokens
                )

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        ModelProviderGlyphView(modelId: group.model, size: 28)

                        VStack(alignment: .leading, spacing: 2) {
                            Text(ModelProviderInfo.shortModelName(for: group.model))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .lineLimit(1)
                            Text("\(provider.displayName) · \(tokenAndRunDetail(group.totals))")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 8)

                        Text(UsageCostFormatter.formatUSD(group.totals.costUsd, locale: controller.appLocale))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }

                    shareBar(ratio: ratio)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                if index < modelGroups.count - 1 {
                    Divider().padding(.leading, 16)
                }
            }
        }
    }

    private func shareBar(ratio: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(KorgiTheme.surfaceSubtle)
                Capsule()
                    .fill(KorgiTheme.primary)
                    .frame(width: max(4, geo.size.width * min(1, max(0, ratio))))
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }

    private func shareRatio(
        partCost: Double,
        totalCost: Double,
        partTokens: Int,
        totalTokens: Int
    ) -> Double {
        if totalCost > 0 {
            return partCost / totalCost
        }
        if totalTokens > 0 {
            return Double(partTokens) / Double(totalTokens)
        }
        return 0
    }

    private func entryContextLine(_ entry: UsageEntry) -> String {
        let botLabel = entry.botId == nil
            ? NSLocalizedString("settings.usage.regular_chats", comment: "")
            : (entry.botName ?? entry.botId ?? "")
        let runsLabel = String(
            format: NSLocalizedString("settings.usage.runs_count", comment: ""),
            entry.runs
        )
        return "\(botLabel) · \(runsLabel)"
    }

    private func tokenAndRunDetail(_ totals: UsageTotals) -> String {
        let tokens = String(
            format: NSLocalizedString("settings.usage.tokens_short", comment: ""),
            UsageCostFormatter.formatTokens(totals.totalTokens, locale: controller.appLocale)
        )
        let runs = String(
            format: NSLocalizedString("settings.usage.runs_count", comment: ""),
            totals.runs
        )
        return "\(tokens) · \(runs)"
    }

    private func loadUsage() async {
        let requestedPreset = rangePreset
        loadSequence += 1
        let sequence = loadSequence
        isLoading = true
        errorMessage = nil
        defer {
            if sequence == loadSequence {
                isLoading = false
            }
        }

        let bounds = requestedPreset.utcDateBounds()
        do {
            let response = try await controller.apiClient.getUsage(from: bounds.from, to: bounds.to)
            guard sequence == loadSequence, requestedPreset == rangePreset else { return }
            usage = response
        } catch let error {
            guard sequence == loadSequence, requestedPreset == rangePreset else { return }
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.usage.error.load"
            )
        }
    }
}
