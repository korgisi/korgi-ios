import Foundation

public enum PushNotificationKind: Equatable, Hashable, Sendable {
    case scheduledFollowUpCompleted
    case scheduledFollowUpFailed
    case goalCompleted
    case goalPaused
    case replyReady
    case inputNeeded
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "scheduled_follow_up_completed": self = .scheduledFollowUpCompleted
        case "scheduled_follow_up_failed": self = .scheduledFollowUpFailed
        case "goal_completed": self = .goalCompleted
        case "goal_paused": self = .goalPaused
        case "reply_ready": self = .replyReady
        case "input_needed": self = .inputNeeded
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .scheduledFollowUpCompleted: "scheduled_follow_up_completed"
        case .scheduledFollowUpFailed: "scheduled_follow_up_failed"
        case .goalCompleted: "goal_completed"
        case .goalPaused: "goal_paused"
        case .replyReady: "reply_ready"
        case .inputNeeded: "input_needed"
        case .unknown(let value): value
        }
    }
}

/// Deep-link navigation destination derived from a tapped APNs notification payload.
public enum PushNotificationTarget: Equatable, Hashable, Sendable {
    case chat(chatId: String, notificationId: String?)
    case chatGoalBanner(chatId: String, goalId: String?, goalStatus: String)
    case chatPendingRequest(chatId: String, runId: String?, requestId: String?)

    public var chatId: String {
        switch self {
        case .chat(let chatId, _): chatId
        case .chatGoalBanner(let chatId, _, _): chatId
        case .chatPendingRequest(let chatId, _, _): chatId
        }
    }
}

/// Typed representation of APNs `userInfo` delivered through `korgisi/push-relay`.
public struct PushNotificationPayload: Equatable, Hashable, Sendable {
    public let kind: PushNotificationKind
    public let chatId: String
    public let notificationId: String?
    public let runId: String?
    public let requestId: String?
    public let goalId: String?
    public let threadId: String?

    public init(
        kind: PushNotificationKind,
        chatId: String,
        notificationId: String? = nil,
        runId: String? = nil,
        requestId: String? = nil,
        goalId: String? = nil,
        threadId: String? = nil
    ) {
        self.kind = kind
        self.chatId = chatId
        self.notificationId = notificationId
        self.runId = runId
        self.requestId = requestId
        self.goalId = goalId
        self.threadId = threadId
    }

    public var routeTarget: PushNotificationTarget {
        switch kind {
        case .scheduledFollowUpCompleted, .scheduledFollowUpFailed:
            return .chat(chatId: chatId, notificationId: notificationId)
        case .goalCompleted:
            return .chatGoalBanner(chatId: chatId, goalId: goalId, goalStatus: "completed")
        case .goalPaused:
            return .chatGoalBanner(chatId: chatId, goalId: goalId, goalStatus: "paused")
        case .replyReady:
            return .chat(chatId: chatId, notificationId: notificationId)
        case .inputNeeded:
            return .chatPendingRequest(chatId: chatId, runId: runId, requestId: requestId)
        case .unknown:
            return .chat(chatId: chatId, notificationId: notificationId)
        }
    }

    public static func parse(userInfo: [AnyHashable: Any]) -> PushNotificationPayload? {
        let aps = userInfo["aps"] as? [AnyHashable: Any]
        let threadId = nonEmptyString(aps?["thread-id"])
        guard let chatId = nonEmptyString(userInfo["chatId"]) ?? threadId else {
            return nil
        }

        let kindRaw = nonEmptyString(userInfo["kind"]) ?? ""
        return PushNotificationPayload(
            kind: PushNotificationKind(rawValue: kindRaw),
            chatId: chatId,
            notificationId: nonEmptyString(userInfo["notificationId"]),
            runId: nonEmptyString(userInfo["runId"]),
            requestId: nonEmptyString(userInfo["requestId"]),
            goalId: nonEmptyString(userInfo["goalId"]),
            threadId: threadId ?? chatId
        )
    }

    private static func nonEmptyString(_ raw: Any?) -> String? {
        guard let string = raw as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
