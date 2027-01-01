import Foundation

/// Pure pagination merge helpers for combining newly fetched chat detail pages with
/// already-loaded older message history.
public enum ChatMessagePagination {
    public struct State: Equatable, Sendable {
        public let messages: [ChatMessage]
        public let hasMore: Bool
        public let nextCursor: String?

        public init(
            messages: [ChatMessage],
            hasMore: Bool,
            nextCursor: String?
        ) {
            self.messages = messages
            self.hasMore = hasMore
            self.nextCursor = nextCursor
        }
    }

    /// Prepends an older page ahead of `existing`, deduplicating by message ID while preserving
    /// chronological order (oldest to newest).
    public static func prependOlderPage(
        existing: [ChatMessage],
        olderPage: ChatMessagesPage
    ) -> State {
        let existingIds = Set(existing.map(\.id))
        var seenOlderIds = Set<String>()
        let uniqueOlder = olderPage.messages.filter { message in
            !existingIds.contains(message.id) && seenOlderIds.insert(message.id).inserted
        }
        let resolvedHasMore = olderPage.hasMore && olderPage.nextCursor != nil
        return State(
            messages: uniqueOlder + existing,
            hasMore: resolvedHasMore,
            nextCursor: resolvedHasMore ? olderPage.nextCursor : nil
        )
    }

    /// Reconciles a fresh `GET /api/v1/chats/{id}` snapshot against already-loaded messages.
    ///
    /// When the user has scrolled up and paged in older messages, a subsequent refresh of the
    /// latest page preserves the contiguous older prefix whenever the latest page overlaps
    /// `existing`. If the server returned the full transcript (`!latest.hasMoreMessages`) or
    /// there is a gap between `existing` and `latest.messages`, the latest snapshot replaces
    /// `existing` cleanly so no silent middle gap is ever shown.
    public static func mergeLatestPage(
        existing: [ChatMessage],
        existingHasMore: Bool,
        existingNextCursor: String?,
        latest: ChatDetail
    ) -> State {
        let latestHasMore = latest.hasMoreMessages && latest.nextCursor != nil
        let latestCursor = latestHasMore ? latest.nextCursor : nil

        guard !existing.isEmpty,
              latestHasMore,
              let oldestLatestId = latest.messages.first?.id,
              let overlapIndex = existing.firstIndex(where: { $0.id == oldestLatestId }),
              overlapIndex > 0
        else {
            return State(
                messages: latest.messages,
                hasMore: latestHasMore,
                nextCursor: latestCursor
            )
        }

        let latestIds = Set(latest.messages.map(\.id))
        let preservedPrefix = existing[..<overlapIndex].filter { !latestIds.contains($0.id) }
        let resolvedHasMore = existingHasMore && existingNextCursor != nil
        return State(
            messages: Array(preservedPrefix) + latest.messages,
            hasMore: resolvedHasMore,
            nextCursor: resolvedHasMore ? existingNextCursor : nil
        )
    }
}
