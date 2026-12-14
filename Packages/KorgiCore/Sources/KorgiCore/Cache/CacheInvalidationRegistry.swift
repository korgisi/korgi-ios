import Foundation

/// Canonical cacheable query slices across the app.
public enum AppQueryKey: Hashable, Sendable {
    case chatList
    case chatDetail(chatId: String)
    case bots
    case notifications
    case bookmarks
    case models
    case session
}

/// Controls whether a query invalidation runs immediately (awaited) or coalesces in the background.
public enum CacheInvalidationExecution: Equatable, Sendable {
    case background
    case immediate
}

/// Domain mutations and realtime events that invalidate dependent queries and cached views.
public enum CacheMutation: Equatable, Sendable {
    case firstMessageSent(chatId: String, isIncognito: Bool, botId: String?)
    case turnCompleted(chatId: String, isNewChat: Bool, isIncognito: Bool, botId: String?)
    case chatTitleUpdated(chatId: String)
    case chatBranched(sourceChatId: String, newChatId: String)
    case chatRenamed(chatId: String)
    case chatPinnedChanged(chatId: String)
    case chatDeleted(chatId: String)
    case chatModelChanged(chatId: String)
    case botCreated(botId: String)
    case botUpdated(botId: String)
    case botDeleted(botId: String)
    case botConversationReset(botId: String, chatId: String?)
    case notificationRead(chatId: String?, isBotChat: Bool)
    case allNotificationsRead
    case bookmarkAdded(messageId: String, chatId: String?)
    case bookmarkRemoved(messageId: String, chatId: String?)
    case realtimeChatUpdated(chatId: String, isBotChat: Bool)
    case realtimeBotUpdated
    case realtimeGoalUpdated(chatId: String?, isBotChat: Bool)
    case realtimeNotificationCreated(chatId: String?, isBotChat: Bool, hasInlinePayload: Bool)
    case realtimeRunStatus(chatId: String, isBotChat: Bool)
}

/// Centralized invalidation registry mapping every mutation or realtime event to its dependent query keys.
public enum CacheInvalidationRegistry {
    public static func invalidatedQueries(for mutation: CacheMutation) -> Set<AppQueryKey> {
        switch mutation {
        case .firstMessageSent(_, let isIncognito, let botId):
            if isIncognito {
                return []
            }
            if botId != nil {
                return [.bots]
            }
            return [.chatList]

        case .turnCompleted(let chatId, _, let isIncognito, let botId):
            if isIncognito {
                return []
            }
            if botId != nil {
                return [.bots, .chatDetail(chatId: chatId)]
            }
            return [.chatList, .chatDetail(chatId: chatId)]

        case .chatTitleUpdated(let chatId):
            return [.chatList, .chatDetail(chatId: chatId)]

        case .chatBranched:
            return [.chatList]

        case .chatRenamed(let chatId):
            return [.chatList, .chatDetail(chatId: chatId)]

        case .chatPinnedChanged:
            return [.chatList]

        case .chatDeleted:
            return [.chatList, .bookmarks]

        case .chatModelChanged(let chatId):
            return [.chatList, .chatDetail(chatId: chatId)]

        case .botCreated:
            return []

        case .botUpdated:
            return [.chatList]

        case .botDeleted:
            return [.chatList]

        case .botConversationReset(_, let chatId):
            if let chatId {
                return [.notifications, .chatDetail(chatId: chatId)]
            }
            return [.notifications]

        case .notificationRead:
            return [.chatList]

        case .allNotificationsRead:
            return [.chatList]

        case .bookmarkAdded, .bookmarkRemoved:
            return [.bookmarks]

        case .realtimeChatUpdated(let chatId, let isBotChat):
            return isBotChat
                ? [.bots, .chatDetail(chatId: chatId)]
                : [.chatList, .chatDetail(chatId: chatId)]

        case .realtimeBotUpdated:
            return [.bots, .chatList]

        case .realtimeGoalUpdated(_, let isBotChat):
            return isBotChat ? [.bots] : [.chatList]

        case .realtimeNotificationCreated(_, let isBotChat, let hasInlinePayload):
            var keys: Set<AppQueryKey> = isBotChat ? [.bots] : [.chatList]
            if !hasInlinePayload {
                keys.insert(.notifications)
            }
            return keys

        case .realtimeRunStatus(_, let isBotChat):
            return isBotChat ? [.bots] : [.chatList]
        }
    }
}
