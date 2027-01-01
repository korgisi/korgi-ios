import Foundation
import KorgiCore
import Testing

@Suite("Chat Message Pagination Tests")
struct ChatMessagePaginationTests {
    private func makeMessage(_ id: String, text: String = "hello") -> ChatMessage {
        ChatMessage(
            id: id,
            role: .user,
            parts: [.text(.init(text: text))],
            createdAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
    }

    private func makeDetail(
        messages: [ChatMessage],
        hasMoreMessages: Bool,
        nextCursor: String?
    ) -> ChatDetail {
        ChatDetail(
            id: "chat-1",
            title: "Test Chat",
            modelId: "openrouter/model",
            isIncognito: false,
            pinnedAt: nil,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100),
            messages: messages,
            hasMoreMessages: hasMoreMessages,
            nextCursor: nextCursor
        )
    }

    @Test("Prepending an older page preserves order and deduplicates overlapping IDs")
    func prependOlderPageDeduplicates() {
        let existing = [makeMessage("m3"), makeMessage("m4")]
        let olderPage = ChatMessagesPage(
            messages: [makeMessage("m1"), makeMessage("m2"), makeMessage("m3")],
            hasMore: true,
            nextCursor: "m1"
        )

        let merged = ChatMessagePagination.prependOlderPage(existing: existing, olderPage: olderPage)
        #expect(merged.messages.map(\.id) == ["m1", "m2", "m3", "m4"])
        #expect(merged.hasMore == true)
        #expect(merged.nextCursor == "m1")
    }

    @Test("Prepending final page clears hasMore and nextCursor")
    func prependFinalPageClearsCursor() {
        let existing = [makeMessage("m3"), makeMessage("m4")]
        let olderPage = ChatMessagesPage(
            messages: [makeMessage("m1"), makeMessage("m2")],
            hasMore: false,
            nextCursor: nil
        )

        let merged = ChatMessagePagination.prependOlderPage(existing: existing, olderPage: olderPage)
        #expect(merged.messages.map(\.id) == ["m1", "m2", "m3", "m4"])
        #expect(merged.hasMore == false)
        #expect(merged.nextCursor == nil)
    }

    @Test("Refreshing latest page preserves already-loaded older prefix when contiguous")
    func mergeLatestPagePreservesLoadedOlderPrefix() {
        let existing = [makeMessage("m1"), makeMessage("m2"), makeMessage("m3"), makeMessage("m4")]
        let latest = makeDetail(
            messages: [makeMessage("m3", text: "updated"), makeMessage("m4"), makeMessage("m5")],
            hasMoreMessages: true,
            nextCursor: "m3"
        )

        let merged = ChatMessagePagination.mergeLatestPage(
            existing: existing,
            existingHasMore: true,
            existingNextCursor: "m1",
            latest: latest
        )
        #expect(merged.messages.map(\.id) == ["m1", "m2", "m3", "m4", "m5"])
        #expect(merged.messages[2].parts == [.text(.init(text: "updated"))])
        #expect(merged.hasMore == true)
        #expect(merged.nextCursor == "m1")
    }

    @Test("Refreshing latest page replaces messages when there is a gap")
    func mergeLatestPageReplacesOnGap() {
        let existing = [makeMessage("m1"), makeMessage("m2")]
        let latest = makeDetail(
            messages: [makeMessage("m10"), makeMessage("m11")],
            hasMoreMessages: true,
            nextCursor: "m10"
        )

        let merged = ChatMessagePagination.mergeLatestPage(
            existing: existing,
            existingHasMore: true,
            existingNextCursor: "m1",
            latest: latest
        )
        #expect(merged.messages.map(\.id) == ["m10", "m11"])
        #expect(merged.hasMore == true)
        #expect(merged.nextCursor == "m10")
    }

    @Test("ChatDetail and ChatMessagesPage decode pagination fields defensively")
    func defensivePaginationDecoding() throws {
        let decoder = KorgiCoding.makeDecoder()
        let legacyChatJSON = """
        {
          "id": "c1",
          "title": "Legacy",
          "modelId": null,
          "isIncognito": false,
          "pinnedAt": null,
          "createdAt": "2026-01-01T00:00:00Z",
          "updatedAt": "2026-01-01T00:00:00Z",
          "messages": []
        }
        """
        let legacy = try decoder.decode(ChatDetail.self, from: Data(legacyChatJSON.utf8))
        #expect(legacy.hasMoreMessages == false)
        #expect(legacy.nextCursor == nil)

        let pageJSON = """
        {
          "messages": [
            {
              "id": "m1",
              "role": "user",
              "parts": [{"type": "text", "text": "Hi"}],
              "metadata": null,
              "runId": "r1",
              "isForked": false,
              "createdAt": "2026-01-01T00:00:00Z",
              "bookmarkedAt": null
            }
          ],
          "hasMore": true,
          "nextCursor": "m1"
        }
        """
        let page = try decoder.decode(ChatMessagesPage.self, from: Data(pageJSON.utf8))
        #expect(page.messages.map(\.id) == ["m1"])
        #expect(page.hasMore == true)
        #expect(page.nextCursor == "m1")
    }

    @Test("SignedURLSanitizer preserves ChatDetail pagination metadata")
    func sanitizerPreservesPaginationFields() {
        let detail = makeDetail(
            messages: [makeMessage("m50")],
            hasMoreMessages: true,
            nextCursor: "m50"
        )
        let sanitized = SignedURLSanitizer.sanitize(detail)
        #expect(sanitized.hasMoreMessages == true)
        #expect(sanitized.nextCursor == "m50")
    }
}
