import Foundation

public enum RoutineLastRunStatus: Equatable, Hashable, Sendable, Codable {
    case completed
    case failed
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "completed": self = .completed
        case "failed": self = .failed
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .completed: "completed"
        case .failed: "failed"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        self.init(rawValue: try container.decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct BotRoutine: Equatable, Hashable, Sendable, Codable, Identifiable {
    public let id: String
    public let botId: String
    public let chatId: String
    public let title: String
    public let instruction: String
    public let cron: String
    public let timezone: String
    public let enabled: Bool
    public let nextRunAt: Date?
    public let lastRunAt: Date?
    public let lastRunStatus: RoutineLastRunStatus?
    public let lastError: String?
    public let createdAt: Date
    public let updatedAt: Date

    public init(
        id: String,
        botId: String,
        chatId: String,
        title: String,
        instruction: String,
        cron: String,
        timezone: String,
        enabled: Bool,
        nextRunAt: Date? = nil,
        lastRunAt: Date? = nil,
        lastRunStatus: RoutineLastRunStatus? = nil,
        lastError: String? = nil,
        createdAt: Date,
        updatedAt: Date
    ) {
        self.id = id
        self.botId = botId
        self.chatId = chatId
        self.title = title
        self.instruction = instruction
        self.cron = cron
        self.timezone = timezone
        self.enabled = enabled
        self.nextRunAt = nextRunAt
        self.lastRunAt = lastRunAt
        self.lastRunStatus = lastRunStatus
        self.lastError = lastError
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct CreateRoutineRequest: Equatable, Hashable, Sendable, Codable {
    public let title: String
    public let instruction: String
    public let cron: String
    public let timezone: String?
    public let enabled: Bool

    public init(
        title: String,
        instruction: String,
        cron: String,
        timezone: String? = nil,
        enabled: Bool = true
    ) {
        self.title = title
        self.instruction = instruction
        self.cron = cron
        self.timezone = timezone
        self.enabled = enabled
    }
}

public struct UpdateRoutineRequest: Equatable, Hashable, Sendable, Encodable {
    public let title: String?
    public let instruction: String?
    public let cron: String?
    public let timezone: String?
    public let enabled: Bool?

    public init(
        title: String? = nil,
        instruction: String? = nil,
        cron: String? = nil,
        timezone: String? = nil,
        enabled: Bool? = nil
    ) {
        self.title = title
        self.instruction = instruction
        self.cron = cron
        self.timezone = timezone
        self.enabled = enabled
    }
}

/// Human-readable formatting for common 5-field cron expressions.
/// Falls back to the raw cron string for complex or non-standard patterns.
public enum CronScheduleFormatter {
    public static func describe(cron: String, timezone: String? = nil) -> String {
        let base = describeCron(cron)
        let tz = timezone?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if tz.isEmpty || tz.uppercased() == "UTC" {
            return tz.isEmpty ? base : "\(base) (UTC)"
        }
        if tz.hasPrefix("Etc/") {
            return "\(base) (\(tz))"
        }
        let shortTz = tz.split(separator: "/").last.map { String($0).replacingOccurrences(of: "_", with: " ") } ?? tz
        return "\(base) (\(shortTz))"
    }

    public static func describeCron(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard parts.count == 5 else { return trimmed }
        let (minute, hour, dom, month, dow) = (parts[0], parts[1], parts[2], parts[3], parts[4])

        // Every N minutes: */N * * * * (only when N evenly divides 60)
        if minute.hasPrefix("*/"),
           let step = Int(minute.dropFirst(2)),
           step > 0,
           60 % step == 0,
           hour == "*", dom == "*", month == "*", dow == "*" {
            return step == 1 ? "Every minute" : "Every \(step) minutes"
        }

        // Every N hours: 0 */N * * * (only when N evenly divides 24)
        if minute == "0",
           hour.hasPrefix("*/"),
           let step = Int(hour.dropFirst(2)),
           step > 0,
           24 % step == 0,
           dom == "*", month == "*", dow == "*" {
            return step == 1 ? "Every hour" : "Every \(step) hours"
        }

        // Fixed time of day: M H * * <dow>
        if let m = Int(minute), (0...59).contains(m),
           let h = Int(hour), (0...23).contains(h),
           dom == "*", month == "*" {
            let timeLabel = formatTime(hour: h, minute: m)
            switch dow.uppercased() {
            case "*":
                return "Daily at \(timeLabel)"
            case "1-5", "MON-FRI":
                return "Weekdays at \(timeLabel)"
            case "0,6", "6,0", "SAT,SUN", "SUN,SAT":
                return "Weekends at \(timeLabel)"
            default:
                if let weekday = weekdayPluralName(for: dow) {
                    return "\(weekday) at \(timeLabel)"
                }
            }
        }

        return trimmed
    }

    private static func formatTime(hour: Int, minute: Int) -> String {
        let period = hour < 12 ? "AM" : "PM"
        let displayHour = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", displayHour, minute, period)
    }

    private static func weekdayPluralName(for token: String) -> String? {
        switch token.uppercased() {
        case "0", "7", "SUN": return "Sundays"
        case "1", "MON": return "Mondays"
        case "2", "TUE": return "Tuesdays"
        case "3", "WED": return "Wednesdays"
        case "4", "THU": return "Thursdays"
        case "5", "FRI": return "Fridays"
        case "6", "SAT": return "Saturdays"
        default: return nil
        }
    }
}
