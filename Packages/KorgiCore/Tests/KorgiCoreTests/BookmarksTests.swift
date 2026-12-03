import Foundation
import KorgiCore
import Testing
import os

@Suite("Bookmarks API, Ordering & Source Chat Resolution Tests")
struct BookmarksTests {
    private func makeClient(
        handler: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) throws -> KorgiAPIClient {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-bookmarks", for: serverURL)
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let session = MockURLProtocol.makeSession(handler: handler)
        return KorgiAPIClient(
            http: KorgiHTTPClient(
                session: session,
                sessionStore: sessionStore,
                credentialStore: credentials
            )
        )
    }

    @Test("Sorts bookmarks newest bookmarkedAt first with deterministic tie-breaking")
    func sortsNewestBookmarkedAtFirst() {
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_000_100)
        let t3 = Date(timeIntervalSince1970: 1_700_000_200)

        let oldest = ChatMessage(id: "m-1", role: .assistant, parts: [.text(.init(text: "First"))], bookmarkedAt: t1)
        let middle = ChatMessage(id: "m-2", role: .assistant, parts: [.text(.init(text: "Second"))], bookmarkedAt: t2)
        let newest = ChatMessage(id: "m-3", role: .assistant, parts: [.text(.init(text: "Third"))], bookmarkedAt: t3)
        let tiedA = ChatMessage(id: "m-a", role: .assistant, parts: [.text(.init(text: "Tied A"))], bookmarkedAt: t2)
        let undated = ChatMessage(id: "m-0", role: .assistant, parts: [.text(.init(text: "Undated"))], bookmarkedAt: nil)

        // Server returns oldest first.
        let sorted = BookmarkListOrder.sortedNewestFirst([undated, oldest, middle, tiedA, newest])
        #expect(sorted.map(\.id) == ["m-3", "m-2", "m-a", "m-1", "m-0"])
    }

    @Test("Allows bookmarking only non-incognito assistant turns and preserves fields on toggle")
    func bookmarkEligibilityAndCopyHelper() {
        let assistant = ChatMessage(
            id: "a-1",
            role: .assistant,
            parts: [
                .text(.init(text: "Hello")),
                .text(.init(text: "World")),
            ],
            metadata: ["model": .string("openai/gpt-5")],
            runId: "run-1",
            isForked: true,
            createdAt: Date(timeIntervalSince1970: 1_700_000_000),
            bookmarkedAt: nil
        )
        let user = ChatMessage(id: "u-1", role: .user, parts: [.text(.init(text: "Hi"))])
        let data = ChatMessage(id: "d-1", role: .data, parts: [])

        #expect(assistant.canBookmark(inIncognitoChat: false))
        #expect(!assistant.canBookmark(inIncognitoChat: true))
        #expect(!user.canBookmark(inIncognitoChat: false))
        #expect(!data.canBookmark(inIncognitoChat: false))
        #expect(assistant.plainTextContent == "Hello\n\nWorld")
        #expect(!assistant.isBookmarked)

        let stamp = Date(timeIntervalSince1970: 1_700_000_500)
        let bookmarked = assistant.withBookmarkedAt(stamp)
        #expect(bookmarked.isBookmarked)
        #expect(bookmarked.bookmarkedAt == stamp)
        #expect(bookmarked.id == assistant.id)
        #expect(bookmarked.runId == assistant.runId)
        #expect(bookmarked.isForked == assistant.isForked)
        #expect(bookmarked.metadata == assistant.metadata)

        let removed = bookmarked.withBookmarkedAt(nil)
        #expect(!removed.isBookmarked)
    }

    @Test("Bookmark REST endpoints list, add, remove, and surface 404 for incognito turns")
    func bookmarkRestEndpoints() async throws {
        let seenRequests = OSAllocatedUnfairLock<[(String, String)]>(initialState: [])

        let client = try makeClient { request in
            let method = request.httpMethod ?? "GET"
            let path = request.url?.path ?? ""
            seenRequests.withLock { $0.append((method, path)) }

            func json(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: status,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (response, Data(body.utf8))
            }

            switch (method, path) {
            case ("GET", "/api/v1/bookmarks"):
                return json(
                    200,
                    """
                    [
                      {
                        "id": "msg-older",
                        "role": "assistant",
                        "parts": [{"type": "text", "text": "Older saved reply"}],
                        "metadata": {"model": "anthropic/claude-sonnet-4"},
                        "runId": null,
                        "isForked": false,
                        "createdAt": null,
                        "bookmarkedAt": "2026-12-01T10:00:00Z"
                      },
                      {
                        "id": "msg-newer",
                        "role": "assistant",
                        "parts": [{"type": "text", "text": "Newer saved reply"}],
                        "metadata": {"model": "openai/gpt-5"},
                        "runId": "run-live",
                        "isForked": false,
                        "createdAt": null,
                        "bookmarkedAt": "2026-12-03T12:00:00Z"
                      }
                    ]
                    """
                )

            case ("PUT", "/api/v1/messages/msg-newer/bookmark"):
                return json(200, #"{"id":"bm-1","bookmarkedAt":"2026-12-03T12:00:00Z"}"#)

            case ("PUT", "/api/v1/messages/msg-incognito/bookmark"):
                return json(404, #"{"error":{"code":"not_found","message":"Message not found"}}"#)

            case ("DELETE", "/api/v1/messages/msg-newer/bookmark"):
                return json(200, #"{"ok":true}"#)

            default:
                return json(404, #"{"error":{"code":"not_found","message":"Unexpected"}}"#)
            }
        }

        let listed = try await client.listBookmarks()
        #expect(listed.count == 2)
        let sorted = BookmarkListOrder.sortedNewestFirst(listed)
        #expect(sorted.map(\.id) == ["msg-newer", "msg-older"])
        #expect(sorted[0].hasSourceChatReference)
        #expect(!sorted[1].hasSourceChatReference)

        let added = try await client.addBookmark(messageId: "msg-newer")
        #expect(added.id == "bm-1")

        do {
            _ = try await client.addBookmark(messageId: "msg-incognito")
            Issue.record("Expected 404 not_found for incognito turn")
        } catch let error {
            #expect(error.errorCode == .notFound)
        }

        let removed = try await client.removeBookmark(messageId: "msg-newer")
        #expect(removed.ok)

        let calls = seenRequests.withLock { $0 }
        #expect(calls.count == 4)
    }

    @Test("Resolves live source chat through runId and detects deleted source chats cleanly")
    func resolvesSourceChatViaRunIdAndDeletedStates() async throws {
        let requestCount = OSAllocatedUnfairLock<Int>(initialState: 0)

        let client = try makeClient { request in
            requestCount.withLock { $0 += 1 }
            let path = request.url?.path ?? ""

            func json(_ status: Int, _ body: String) -> (HTTPURLResponse, Data) {
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: status,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (response, Data(body.utf8))
            }

            switch path {
            case "/api/v1/runs/run-existing":
                return json(
                    200,
                    """
                    {
                      "id": "run-existing",
                      "chatId": "chat-42",
                      "status": "completed",
                      "stopReason": null,
                      "trigger": "user",
                      "error": null,
                      "model": "openai/gpt-5",
                      "inputTokens": 10,
                      "outputTokens": 20,
                      "cacheReadTokens": 0,
                      "cacheWriteTokens": 0,
                      "totalTokens": 30,
                      "requests": 1,
                      "toolCalls": 0,
                      "costUsd": 0.001,
                      "startedAt": "2026-12-03T10:00:00Z",
                      "completedAt": "2026-12-03T10:00:05Z",
                      "active": false
                    }
                    """
                )

            case "/api/v1/chats/chat-42":
                return json(
                    200,
                    """
                    {
                      "id": "chat-42",
                      "title": "Architecture notes",
                      "modelId": "openai/gpt-5",
                      "isIncognito": false,
                      "pinnedAt": null,
                      "createdAt": "2026-12-03T09:00:00Z",
                      "updatedAt": "2026-12-03T10:00:05Z",
                      "messages": [],
                      "queuedMessages": [],
                      "pendingRequests": [],
                      "todos": []
                    }
                    """
                )

            case "/api/v1/runs/run-gone", "/api/v1/chats/chat-gone":
                return json(404, #"{"error":{"code":"not_found","message":"Not found"}}"#)

            default:
                return json(404, #"{"error":{"code":"not_found","message":"Not found"}}"#)
            }
        }

        // 1. Deleted bookmark with runId == nil returns .deleted immediately without hitting the network.
        let orphaned = ChatMessage(
            id: "m-orphan",
            role: .assistant,
            parts: [.text(.init(text: "Still readable"))],
            runId: nil,
            bookmarkedAt: Date()
        )
        let orphanResult = await BookmarkSourceChatResolver.resolveSourceChat(for: orphaned, client: client)
        #expect(orphanResult == .deleted)
        #expect(requestCount.withLock { $0 } == 0)

        // 2. Live bookmark with runId resolves to existing ChatDetail.
        let live = ChatMessage(
            id: "m-live",
            role: .assistant,
            parts: [.text(.init(text: "Answer"))],
            runId: "run-existing",
            bookmarkedAt: Date()
        )
        let liveResult = await BookmarkSourceChatResolver.resolveSourceChat(for: live, client: client)
        if case .existing(let detail) = liveResult {
            #expect(detail.id == "chat-42")
            #expect(detail.title == "Architecture notes")
        } else {
            Issue.record("Expected .existing chat detail, got \(liveResult)")
        }

        // 3. Stale bookmark whose chat was just deleted returns .deleted on 404.
        let staleRun = ChatMessage(
            id: "m-stale-run",
            role: .assistant,
            parts: [.text(.init(text: "Stale"))],
            runId: "run-gone",
            bookmarkedAt: Date()
        )
        let staleRunResult = await BookmarkSourceChatResolver.resolveSourceChat(for: staleRun, client: client)
        #expect(staleRunResult == .deleted)

        // 4. Direct metadata.chatId pointing to deleted chat returns .deleted on 404.
        let staleDirect = ChatMessage(
            id: "m-stale-direct",
            role: .assistant,
            parts: [.text(.init(text: "Stale direct"))],
            metadata: ["chatId": .string("chat-gone")],
            runId: nil,
            bookmarkedAt: Date()
        )
        let staleDirectResult = await BookmarkSourceChatResolver.resolveSourceChat(for: staleDirect, client: client)
        #expect(staleDirectResult == .deleted)
    }

    @Test("Maps offline transport errors during source chat lookup to .offline")
    func mapsOfflineLookupError() async throws {
        let client = try makeClient { _ in
            throw URLError(.notConnectedToInternet)
        }

        let bookmark = ChatMessage(
            id: "m-offline",
            role: .assistant,
            parts: [.text(.init(text: "Cached"))],
            runId: "run-1",
            bookmarkedAt: Date()
        )
        let result = await BookmarkSourceChatResolver.resolveSourceChat(for: bookmark, client: client)
        #expect(result == .offline)
    }

    @Test("Does not double-encode colons or reserved characters in message IDs for bookmark endpoints")
    func doesNotDoubleEncodeColonsInMessageIDs() async throws {
        let capturedURLs = OSAllocatedUnfairLock<[String]>(initialState: [])
        let capturedDecodedPaths = OSAllocatedUnfairLock<[String]>(initialState: [])

        let client = try makeClient { request in
            capturedURLs.withLock { $0.append(request.url?.absoluteString ?? "") }
            capturedDecodedPaths.withLock { $0.append(request.url?.path ?? "") }
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            if request.httpMethod == "PUT" {
                return (response, Data(#"{"id":"bm-colon","bookmarkedAt":"2026-12-03T16:33:00Z"}"#.utf8))
            }
            return (response, Data(#"{"ok":true}"#.utf8))
        }

        let compositeId = "3d557ffd-53d0-4bfc-848d-3ebb2b03c5ef:7"
        _ = try await client.addBookmark(messageId: compositeId)
        _ = try await client.removeBookmark(messageId: compositeId)
        _ = try await client.addBookmark(messageId: "seg/with space")

        let rawURLs = capturedURLs.withLock { $0 }
        let decodedPaths = capturedDecodedPaths.withLock { $0 }

        #expect(!rawURLs[0].contains("%25"))
        #expect(!rawURLs[1].contains("%25"))
        #expect(rawURLs[2] == "https://korgi.example.com/api/v1/messages/seg%2Fwith%20space/bookmark")
        #expect(decodedPaths[0] == "/api/v1/messages/3d557ffd-53d0-4bfc-848d-3ebb2b03c5ef:7/bookmark")
        #expect(decodedPaths[1] == "/api/v1/messages/3d557ffd-53d0-4bfc-848d-3ebb2b03c5ef:7/bookmark")
    }
}
