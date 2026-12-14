import Foundation
import KorgiCore
import Testing

@Suite("Centralized Cache Invalidation Registry Tests")
struct CacheInvalidationRegistryTests {
    @Test("First-message and turn-completion mutations map regular, bot, and incognito chats accurately")
    func firstMessageAndTurnCompletionMappings() {
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .firstMessageSent(chatId: "c1", isIncognito: false, botId: nil)
            ) == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .firstMessageSent(chatId: "c2", isIncognito: false, botId: "b1")
            ) == [.bots]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .firstMessageSent(chatId: "c3", isIncognito: true, botId: nil)
            ).isEmpty
        )

        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .turnCompleted(chatId: "c1", isNewChat: true, isIncognito: false, botId: nil)
            ) == [.chatList, .chatDetail(chatId: "c1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .turnCompleted(chatId: "c2", isNewChat: false, isIncognito: false, botId: "b1")
            ) == [.bots, .chatDetail(chatId: "c2")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .turnCompleted(chatId: "c3", isNewChat: true, isIncognito: true, botId: nil)
            ).isEmpty
        )
    }

    @Test("Chat, bot, notification, and bookmark mutations invalidate expected dependent queries")
    func domainMutationMappings() {
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatTitleUpdated(chatId: "c1"))
                == [.chatList, .chatDetail(chatId: "c1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatBranched(sourceChatId: "c1", newChatId: "c2"))
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatRenamed(chatId: "c1"))
                == [.chatList, .chatDetail(chatId: "c1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatPinnedChanged(chatId: "c1"))
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatDeleted(chatId: "c1"))
                == [.chatList, .bookmarks]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .chatModelChanged(chatId: "c1"))
                == [.chatList, .chatDetail(chatId: "c1")]
        )

        #expect(CacheInvalidationRegistry.invalidatedQueries(for: .botCreated(botId: "b1")).isEmpty)
        #expect(CacheInvalidationRegistry.invalidatedQueries(for: .botUpdated(botId: "b1")) == [.chatList])
        #expect(CacheInvalidationRegistry.invalidatedQueries(for: .botDeleted(botId: "b1")) == [.chatList])
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .botConversationReset(botId: "b1", chatId: "cb1"))
                == [.notifications, .chatDetail(chatId: "cb1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .botConversationReset(botId: "b1", chatId: nil))
                == [.notifications]
        )

        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .notificationRead(chatId: "c1", isBotChat: false))
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .allNotificationsRead)
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .bookmarkAdded(messageId: "m1", chatId: "c1"))
                == [.bookmarks]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .bookmarkRemoved(messageId: "m1", chatId: "c1"))
                == [.bookmarks]
        )
    }

    @Test("Realtime events invalidate regular chat list or bot roster appropriately")
    func realtimeMutationMappings() {
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeChatUpdated(chatId: "c1", isBotChat: false))
                == [.chatList, .chatDetail(chatId: "c1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeChatUpdated(chatId: "cb1", isBotChat: true))
                == [.bots, .chatDetail(chatId: "cb1")]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeBotUpdated)
                == [.bots, .chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeGoalUpdated(chatId: "c1", isBotChat: false))
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeGoalUpdated(chatId: "cb1", isBotChat: true))
                == [.bots]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .realtimeNotificationCreated(chatId: "c1", isBotChat: false, hasInlinePayload: true)
            ) == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(
                for: .realtimeNotificationCreated(chatId: "cb1", isBotChat: true, hasInlinePayload: false)
            ) == [.bots, .notifications]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeRunStatus(chatId: "c1", isBotChat: false))
                == [.chatList]
        )
        #expect(
            CacheInvalidationRegistry.invalidatedQueries(for: .realtimeRunStatus(chatId: "cb1", isBotChat: true))
                == [.bots]
        )
    }
}
