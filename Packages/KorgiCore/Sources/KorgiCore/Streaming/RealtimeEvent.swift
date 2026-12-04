import Foundation

/// User-level realtime events streamed from `GET /api/v1/events`.
public enum RealtimeEvent: Equatable, Hashable, Sendable {
    case chatUpdated(chatId: String)
    case botUpdated(botId: String?)
    case goalUpdated(chatId: String?, goalId: String?, status: String? = nil, goal: GoalDetail? = nil)
    case notificationCreated(NotificationDTO?)
    case runStatus(runId: String, chatId: String, status: RunStatus, stopReason: String?)
    case unknown(event: String, data: JSONValue)

    public static func decode(from frame: SSEFrame) -> RealtimeEvent? {
        guard !frame.isDone, !frame.data.isEmpty else { return nil }
        let eventName = frame.event ?? ""
        let payload = (try? KorgiCoding.makeDecoder().decode(JSONValue.self, from: Data(frame.data.utf8))) ?? .null

        switch eventName {
        case "chat.updated":
            guard let chatId = payload["chatId"]?.stringValue else { return nil }
            return .chatUpdated(chatId: chatId)

        case "bot.updated":
            return .botUpdated(botId: payload["botId"]?.stringValue)

        case "goal.updated":
            if let goalValue = payload["goal"] {
                let decodedGoal = GoalDetail.fromStreamData(goalValue)
                let chatId = decodedGoal?.chatId ?? goalValue["chatId"]?.stringValue ?? payload["chatId"]?.stringValue
                let goalId = decodedGoal?.id
                    ?? goalValue["goalId"]?.stringValue
                    ?? goalValue["id"]?.stringValue.map { $0.hasPrefix("goal:") ? String($0.dropFirst("goal:".count)) : $0 }
                    ?? payload["goalId"]?.stringValue
                let status = decodedGoal?.status.rawValue ?? goalValue["status"]?.stringValue ?? payload["status"]?.stringValue
                return .goalUpdated(chatId: chatId, goalId: goalId, status: status, goal: decodedGoal)
            }
            return .goalUpdated(
                chatId: payload["chatId"]?.stringValue,
                goalId: payload["goalId"]?.stringValue,
                status: payload["status"]?.stringValue,
                goal: nil
            )

        case "notification.created":
            var decodedNotification: NotificationDTO?
            if let notifValue = payload["notification"],
               let encoded = try? KorgiCoding.makeEncoder().encode(notifValue)
            {
                decodedNotification = try? KorgiCoding.makeDecoder().decode(NotificationDTO.self, from: encoded)
            }
            return .notificationCreated(decodedNotification)

        case "run.status":
            guard let runId = payload["runId"]?.stringValue,
                  let chatId = payload["chatId"]?.stringValue,
                  let statusRaw = payload["status"]?.stringValue
            else {
                return nil
            }
            return .runStatus(
                runId: runId,
                chatId: chatId,
                status: RunStatus(rawValue: statusRaw),
                stopReason: payload["stopReason"]?.stringValue
            )

        default:
            return .unknown(event: eventName, data: payload)
        }
    }
}
