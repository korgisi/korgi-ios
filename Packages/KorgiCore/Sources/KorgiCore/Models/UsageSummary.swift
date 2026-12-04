import Foundation

/// Standard UTC date windows for `GET /api/v1/usage`.
public enum UsageDateRangePreset: String, CaseIterable, Identifiable, Sendable {
    case sevenDays = "7d"
    case thirtyDays = "30d"
    case ninetyDays = "90d"

    public var id: String { rawValue }

    public var dayCount: Int {
        switch self {
        case .sevenDays: 7
        case .thirtyDays: 30
        case .ninetyDays: 90
        }
    }

    /// Computes inclusive UTC `YYYY-MM-DD` `from` and `to` strings ending on `referenceDate`.
    public func utcDateBounds(referenceDate: Date = Date()) -> (from: String, to: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let endDay = calendar.startOfDay(for: referenceDate)
        let startDay = calendar.date(byAdding: .day, value: -(dayCount - 1), to: endDay) ?? endDay
        return (Self.formatUTCDate(startDay), Self.formatUTCDate(endDay))
    }

    public static func formatUTCDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

/// Aggregated usage for a single UTC calendar day (`YYYY-MM-DD`).
public struct UsageDayGroup: Equatable, Hashable, Sendable, Identifiable {
    public let date: String
    public let totals: UsageTotals
    public let entries: [UsageEntry]

    public var id: String { date }

    public init(date: String, totals: UsageTotals, entries: [UsageEntry]) {
        self.date = date
        self.totals = totals
        self.entries = entries
    }
}

/// Aggregated usage for a single bot (or regular non-bot chats when `botId == nil`).
public struct UsageBotGroup: Equatable, Hashable, Sendable, Identifiable {
    public let botId: String?
    public let botName: String?
    public let totals: UsageTotals
    public let models: [String]

    public var id: String { botId ?? "__regular__" }
    public var isRegularChats: Bool { botId == nil }

    public init(botId: String?, botName: String?, totals: UsageTotals, models: [String]) {
        self.botId = botId
        self.botName = botName
        self.totals = totals
        self.models = models
    }
}

/// Aggregated usage for a single OpenRouter model ID.
public struct UsageModelGroup: Equatable, Hashable, Sendable, Identifiable {
    public let model: String
    public let totals: UsageTotals

    public var id: String { model }

    public init(model: String, totals: UsageTotals) {
        self.model = model
        self.totals = totals
    }
}

/// Pure, deterministic breakdown of `GET /api/v1/usage` entries by UTC day, bot, and model.
public struct UsageBreakdown: Equatable, Sendable {
    public let byDay: [UsageDayGroup]
    public let byBot: [UsageBotGroup]
    public let byModel: [UsageModelGroup]

    public init(usage: Usage) {
        self.init(entries: usage.entries)
    }

    public init(entries: [UsageEntry]) {
        // Group by UTC day (newest day first)
        let groupedByDay = Dictionary(grouping: entries, by: \.date)
        self.byDay = groupedByDay.map { date, dayEntries in
            let sortedEntries = dayEntries.sorted { lhs, rhs in
                if lhs.costUsd != rhs.costUsd { return lhs.costUsd > rhs.costUsd }
                if lhs.totalTokens != rhs.totalTokens { return lhs.totalTokens > rhs.totalTokens }
                if lhs.model != rhs.model { return lhs.model < rhs.model }
                return (lhs.botName ?? "") < (rhs.botName ?? "")
            }
            return UsageDayGroup(
                date: date,
                totals: Self.sumTotals(sortedEntries),
                entries: sortedEntries
            )
        }
        .sorted { $0.date > $1.date }

        // Group by bot (`nil` represents regular chats)
        let groupedByBot = Dictionary(grouping: entries) { entry -> String in
            entry.botId ?? "__regular__"
        }
        self.byBot = groupedByBot.values.map { botEntries in
            let first = botEntries[0]
            let resolvedName = botEntries.compactMap(\.botName).first { !$0.isEmpty }
            let uniqueModels = Array(Set(botEntries.map(\.model))).sorted()
            return UsageBotGroup(
                botId: first.botId,
                botName: resolvedName,
                totals: Self.sumTotals(botEntries),
                models: uniqueModels
            )
        }
        .sorted { lhs, rhs in
            if lhs.totals.costUsd != rhs.totals.costUsd {
                return lhs.totals.costUsd > rhs.totals.costUsd
            }
            if lhs.totals.totalTokens != rhs.totals.totalTokens {
                return lhs.totals.totalTokens > rhs.totals.totalTokens
            }
            if lhs.isRegularChats != rhs.isRegularChats {
                return lhs.isRegularChats
            }
            return (lhs.botName ?? lhs.botId ?? "") < (rhs.botName ?? rhs.botId ?? "")
        }

        // Group by model
        let groupedByModel = Dictionary(grouping: entries, by: \.model)
        self.byModel = groupedByModel.map { model, modelEntries in
            UsageModelGroup(
                model: model,
                totals: Self.sumTotals(modelEntries)
            )
        }
        .sorted { lhs, rhs in
            if lhs.totals.costUsd != rhs.totals.costUsd {
                return lhs.totals.costUsd > rhs.totals.costUsd
            }
            if lhs.totals.totalTokens != rhs.totals.totalTokens {
                return lhs.totals.totalTokens > rhs.totals.totalTokens
            }
            return lhs.model < rhs.model
        }
    }

    private static func sumTotals(_ entries: [UsageEntry]) -> UsageTotals {
        var runs = 0
        var requests = 0
        var inputTokens = 0
        var outputTokens = 0
        var totalTokens = 0
        var costUsd = 0.0
        for entry in entries {
            runs += entry.runs
            requests += entry.requests
            inputTokens += entry.inputTokens
            outputTokens += entry.outputTokens
            totalTokens += entry.totalTokens
            costUsd += entry.costUsd
        }
        return UsageTotals(
            runs: runs,
            requests: requests,
            inputTokens: inputTokens,
            outputTokens: outputTokens,
            totalTokens: totalTokens,
            costUsd: costUsd
        )
    }
}

/// Formats OpenRouter-reported USD costs via `NumberFormatter` (`currencyCode = "USD"`).
public enum UsageCostFormatter {
    public static func formatUSD(_ amount: Double, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        formatter.locale = locale

        let absAmount = abs(amount)
        if absAmount > 0 && absAmount < 0.01 {
            formatter.minimumFractionDigits = 4
            formatter.maximumFractionDigits = 4
        } else {
            formatter.minimumFractionDigits = 2
            formatter.maximumFractionDigits = 2
        }
        return formatter.string(from: NSNumber(value: amount)) ?? String(format: "$%.2f", amount)
    }

    public static func formatTokens(_ count: Int, locale: Locale = .current) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }
}
