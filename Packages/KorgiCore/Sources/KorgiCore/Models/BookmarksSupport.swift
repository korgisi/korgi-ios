import Foundation

// MARK: - ChatMessage Bookmark Helpers

extension ChatMessage {
    /// Whether this message is currently bookmarked.
    public var isBookmarked: Bool {
        bookmarkedAt != nil
    }

    /// Whether this message is a synthetic failed-turn placeholder emitted for a failed run with no stored assistant rows.
    public var isSyntheticFailedTurn: Bool {
        role == .assistant && id.hasPrefix("failed:")
    }

    /// Whether this assistant message represents a failed run.
    public var isFailedAssistantTurn: Bool {
        role == .assistant && metadata?["runStatus"]?.stringValue == "failed"
    }

    /// Only non-incognito, persisted assistant turns can be bookmarked; synthetic failed turns and incognito turns are excluded.
    public func canBookmark(inIncognitoChat isIncognito: Bool) -> Bool {
        !isIncognito && role == .assistant && !isSyntheticFailedTurn
    }

    /// Returns a copy of this message with an updated `bookmarkedAt` timestamp.
    public func withBookmarkedAt(_ date: Date?) -> ChatMessage {
        ChatMessage(
            id: id,
            role: role,
            parts: parts,
            metadata: metadata,
            runId: runId,
            isForked: isForked,
            createdAt: createdAt,
            bookmarkedAt: date
        )
    }

    /// Optional source chat ID when carried in bookmark metadata.
    public var bookmarkSourceChatId: String? {
        guard let value = metadata?["chatId"]?.stringValue, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Optional source chat title when carried in bookmark metadata.
    public var bookmarkSourceChatTitle: String? {
        guard let value = metadata?["chatTitle"]?.stringValue, !value.isEmpty else {
            return nil
        }
        return value
    }

    /// Whether the bookmark still carries a reference that may resolve to a live source chat.
    /// Deleting a chat sets both `chat_id` and `run_id` to `null` on the server while keeping the bookmark copy intact.
    public var hasSourceChatReference: Bool {
        if bookmarkSourceChatId != nil {
            return true
        }
        if let runId, !runId.isEmpty {
            return true
        }
        return false
    }

    /// Combined plain/Markdown text across `.text` parts, suitable for copying to the pasteboard.
    public var plainTextContent: String {
        parts.compactMap { part in
            if case .text(let textPart) = part {
                return textPart.text
            }
            return nil
        }
        .joined(separator: "\n\n")
    }
}

// MARK: - Bookmark Sorting

public enum BookmarkListOrder {
    /// Sorts bookmarks newest `bookmarkedAt` first (`GET /api/v1/bookmarks` returns oldest first).
    /// Messages without `bookmarkedAt` sort after dated bookmarks, with deterministic tie-breaking.
    public static func sortedNewestFirst(_ bookmarks: [ChatMessage]) -> [ChatMessage] {
        bookmarks.sorted { lhs, rhs in
            switch (lhs.bookmarkedAt, rhs.bookmarkedAt) {
            case (let lDate?, let rDate?) where lDate != rDate:
                return lDate > rDate
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            default:
                switch (lhs.createdAt, rhs.createdAt) {
                case (let lCreated?, let rCreated?) where lCreated != rCreated:
                    return lCreated > rCreated
                case (_?, nil):
                    return true
                case (nil, _?):
                    return false
                default:
                    return lhs.id < rhs.id
                }
            }
        }
    }
}

// MARK: - Source Chat Resolution

public protocol BookmarkSourceChatLookup: Sendable {
    func getRun(id: String) async throws(KorgiAPIError) -> RunDetail
    func getChat(id: String) async throws(KorgiAPIError) -> ChatDetail
}

public enum BookmarkSourceChatResolution: Equatable, Sendable {
    case existing(ChatDetail)
    case deleted
    case offline
    case failed
}

public enum BookmarkSourceChatResolver {
    /// Resolves a bookmark back to its live source chat when it still exists.
    ///
    /// Checks `metadata.chatId` first (if present), then falls back to `runId` via
    /// `GET /api/v1/runs/{runId}` followed by `GET /api/v1/chats/{chatId}`.
    /// When the source chat was deleted (`runId == nil`, `run.chatId == nil`, or `404 not_found`),
    /// returns `.deleted`.
    public static func resolveSourceChat(
        for bookmark: ChatMessage,
        client: any BookmarkSourceChatLookup
    ) async -> BookmarkSourceChatResolution {
        if let directChatId = bookmark.bookmarkSourceChatId {
            return await fetchChat(id: directChatId, client: client)
        }

        guard let runId = bookmark.runId, !runId.isEmpty else {
            return .deleted
        }

        do {
            let run = try await client.getRun(id: runId)
            guard let chatId = run.chatId, !chatId.isEmpty else {
                return .deleted
            }
            return await fetchChat(id: chatId, client: client)
        } catch let error {
            return mapLookupError(error)
        }
    }

    private static func fetchChat(
        id: String,
        client: any BookmarkSourceChatLookup
    ) async -> BookmarkSourceChatResolution {
        do {
            let detail = try await client.getChat(id: id)
            return .existing(detail)
        } catch let error {
            return mapLookupError(error)
        }
    }

    private static func mapLookupError(_ error: KorgiAPIError) -> BookmarkSourceChatResolution {
        if error.errorCode == .notFound {
            return .deleted
        }
        if error.isOfflineError {
            return .offline
        }
        return .failed
    }
}
