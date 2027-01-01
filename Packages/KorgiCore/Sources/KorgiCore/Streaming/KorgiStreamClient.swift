import Foundation

public struct RunStreamMetadata: Equatable, Hashable, Sendable {
    public let runId: String?
    public let activeRunId: String?
    public let queuedMessageId: String?
    public let queueMode: QueueMode?
    public let goalId: String?

    public var effectiveRunId: String? {
        activeRunId ?? runId
    }

    public init(
        runId: String? = nil,
        activeRunId: String? = nil,
        queuedMessageId: String? = nil,
        queueMode: QueueMode? = nil,
        goalId: String? = nil
    ) {
        self.runId = runId
        self.activeRunId = activeRunId
        self.queuedMessageId = queuedMessageId
        self.queueMode = queueMode
        self.goalId = goalId
    }
}

public struct RunStreamConnection: Sendable {
    public let metadata: RunStreamMetadata
    public let chunks: AsyncThrowingStream<StreamChunk, any Error>

    public init(
        metadata: RunStreamMetadata,
        chunks: AsyncThrowingStream<StreamChunk, any Error>
    ) {
        self.metadata = metadata
        self.chunks = chunks
    }
}

/// Long-lived SSE streaming client using `URLSession.bytes(for:)` and `SSEByteParser`.
///
/// Disconnecting / cancelling the consumer task only closes the local HTTP stream and
/// never stops the run on the server.
public final class KorgiStreamClient: Sendable {
    private let streamSession: URLSession
    private let httpClient: KorgiHTTPClient
    private let sessionStore: any ServerSessionStorage
    private let credentialStore: CredentialStore
    private let statusHandler: (any HTTPStatusEventHandler)?

    public init(
        streamSession: URLSession = KorgiStreamClient.makeDefaultStreamSession(),
        httpClient: KorgiHTTPClient,
        sessionStore: any ServerSessionStorage,
        credentialStore: CredentialStore,
        statusHandler: (any HTTPStatusEventHandler)? = nil
    ) {
        self.streamSession = streamSession
        self.httpClient = httpClient
        self.sessionStore = sessionStore
        self.credentialStore = credentialStore
        self.statusHandler = statusHandler
    }

    public static func makeDefaultStreamSession() -> URLSession {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60 * 60 * 24 // 24h idle timeout; server emits heartbeats every 10s
        config.timeoutIntervalForResource = 60 * 60 * 24
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        return URLSession(configuration: config)
    }

    public func sendMessage(
        chatId: String,
        request body: SendMessageRequest
    ) async throws(KorgiAPIError) -> RunStreamConnection {
        let encodedBody: Data
        do {
            encodedBody = try KorgiCoding.makeEncoder().encode(body)
        } catch {
            throw .encoding(String(describing: error))
        }
        let endpoint = APIEndpoint(
            method: .post,
            path: "/api/v1/chats/\(escapePath(chatId))/messages",
            acceptHeader: "text/event-stream"
        )
        return try await openStream(endpoint: endpoint, bodyData: encodedBody)
    }

    public func attachStream(
        chatId: String,
        runId: String? = nil
    ) async throws(KorgiAPIError) -> RunStreamConnection {
        var query: [URLQueryItem] = []
        if let runId, !runId.isEmpty {
            query.append(URLQueryItem(name: "runId", value: runId))
        }
        let endpoint = APIEndpoint(
            method: .get,
            path: "/api/v1/chats/\(escapePath(chatId))/stream",
            queryItems: query,
            acceptHeader: "text/event-stream"
        )
        return try await openStream(endpoint: endpoint, bodyData: nil)
    }

    public func resumeRun(runId: String) async throws(KorgiAPIError) -> RunStreamConnection {
        let endpoint = APIEndpoint(
            method: .post,
            path: "/api/v1/runs/\(escapePath(runId))/resume",
            acceptHeader: "text/event-stream"
        )
        return try await openStream(endpoint: endpoint, bodyData: nil)
    }

    public func answerRunRequest(
        runId: String,
        request body: RunAnswerRequest
    ) async throws(KorgiAPIError) -> RunStreamConnection {
        let encodedBody: Data
        do {
            encodedBody = try KorgiCoding.makeEncoder().encode(body)
        } catch {
            throw .encoding(String(describing: error))
        }
        let endpoint = APIEndpoint(
            method: .post,
            path: "/api/v1/runs/\(escapePath(runId))/answers",
            acceptHeader: "text/event-stream"
        )
        return try await openStream(endpoint: endpoint, bodyData: encodedBody)
    }

    /// Connects to the user-level realtime event stream (`GET /api/v1/events`).
    public func streamEvents() async throws(KorgiAPIError) -> AsyncThrowingStream<RealtimeEvent, any Error> {
        let endpoint = APIEndpoint(
            method: .get,
            path: "/api/v1/events",
            acceptHeader: "text/event-stream"
        )
        if Task.isCancelled {
            throw .transport(.cancelled, description: "Cancelled")
        }
        var request = try httpClient.buildRequest(for: endpoint, bodyData: nil)
        request.timeoutInterval = 60 * 60 * 24

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await streamSession.bytes(for: request)
        } catch let error as URLError {
            throw .transport(error.code, description: error.localizedDescription)
        } catch {
            throw .transport(.unknown, description: error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw .transport(.badServerResponse, description: "Expected HTTPURLResponse")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            let errorData = await collectErrorBody(from: bytes)
            try await handleNon2xxError(httpResponse: httpResponse, data: errorData, endpoint: endpoint)
        }

        return AsyncThrowingStream<RealtimeEvent, any Error> { continuation in
            let task = Task {
                var parser = SSEByteParser()
                var batch: [UInt8] = []
                batch.reserveCapacity(512)

                do {
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        batch.append(byte)
                        if byte == 0x0A || batch.count >= 512 {
                            let frames = parser.feed(batch)
                            batch.removeAll(keepingCapacity: true)
                            for frame in frames {
                                if let event = RealtimeEvent.decode(from: frame) {
                                    continuation.yield(event)
                                }
                            }
                        }
                    }
                    if !batch.isEmpty {
                        for frame in parser.feed(batch) {
                            if let event = RealtimeEvent.decode(from: frame) {
                                continuation.yield(event)
                            }
                        }
                    }
                    for frame in parser.finish() {
                        if let event = RealtimeEvent.decode(from: frame) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func openStream(
        endpoint: APIEndpoint,
        bodyData: Data?
    ) async throws(KorgiAPIError) -> RunStreamConnection {
        if Task.isCancelled {
            throw .transport(.cancelled, description: "Cancelled")
        }
        var request = try httpClient.buildRequest(for: endpoint, bodyData: bodyData)
        request.timeoutInterval = 60 * 60 * 24

        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await streamSession.bytes(for: request)
        } catch let error as URLError {
            throw .transport(error.code, description: error.localizedDescription)
        } catch {
            throw .transport(.unknown, description: error.localizedDescription)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw .transport(.badServerResponse, description: "Expected HTTPURLResponse")
        }

        let statusCode = httpResponse.statusCode
        guard (200..<300).contains(statusCode) else {
            let errorData = await collectErrorBody(from: bytes)
            try await handleNon2xxError(
                httpResponse: httpResponse,
                data: errorData,
                endpoint: endpoint
            )
        }

        let metadata = RunStreamMetadata(
            runId: httpResponse.value(forHTTPHeaderField: "x-stream-id"),
            activeRunId: httpResponse.value(forHTTPHeaderField: "x-active-run-id"),
            queuedMessageId: httpResponse.value(forHTTPHeaderField: "x-queued-message-id"),
            queueMode: httpResponse.value(forHTTPHeaderField: "x-queue-mode").map(QueueMode.init(rawValue:)),
            goalId: httpResponse.value(forHTTPHeaderField: "x-goal-id")
        )

        let stream = AsyncThrowingStream<StreamChunk, any Error> { continuation in
            let task = Task {
                var parser = SSEByteParser()
                var batch: [UInt8] = []
                batch.reserveCapacity(1024)

                do {
                    for try await byte in bytes {
                        if Task.isCancelled { break }
                        batch.append(byte)
                        // Flush eagerly on newline or when batch fills so tokens stream immediately
                        if byte == 0x0A || batch.count >= 512 {
                            let frames = parser.feed(batch)
                            batch.removeAll(keepingCapacity: true)
                            if yieldFrames(frames, to: continuation) {
                                continuation.finish()
                                return
                            }
                        }
                    }

                    if !batch.isEmpty {
                        let frames = parser.feed(batch)
                        if yieldFrames(frames, to: continuation) {
                            continuation.finish()
                            return
                        }
                    }

                    let trailing = parser.finish()
                    _ = yieldFrames(trailing, to: continuation)
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }

        return RunStreamConnection(metadata: metadata, chunks: stream)
    }

    private func yieldFrames(
        _ frames: [SSEFrame],
        to continuation: AsyncThrowingStream<StreamChunk, any Error>.Continuation
    ) -> Bool {
        for frame in frames {
            if frame.isDone {
                return true
            }
            guard !frame.data.isEmpty else { continue }
            if let chunk = try? StreamChunk.decode(from: frame.data) {
                continuation.yield(chunk)
            }
        }
        return false
    }

    private func collectErrorBody(from bytes: URLSession.AsyncBytes) async -> Data {
        var collected = Data()
        do {
            for try await byte in bytes {
                collected.append(byte)
                if collected.count >= 65_536 { break }
            }
        } catch {
            // Best-effort read of error payload
        }
        return collected
    }

    private func handleNon2xxError(
        httpResponse: HTTPURLResponse,
        data: Data,
        endpoint: APIEndpoint
    ) async throws(KorgiAPIError) -> Never {
        let statusCode = httpResponse.statusCode
        let activeServer = sessionStore.load()?.serverURL
        let headerRetryAfter = parseRetryAfterHeader(httpResponse)

        if let envelope = try? KorgiCoding.makeDecoder().decode(ErrorResponse.self, from: data) {
            let body = envelope.error
            if body.code == .appOutdated || statusCode == 426 {
                await statusHandler?.handleAppOutdated(minVersion: body.minVersion, error: body)
                throw .appOutdated(minVersion: body.minVersion, body: body)
            }
            if body.code == .unauthorized || statusCode == 401 {
                if endpoint.requiresAuth, let serverURL = activeServer {
                    try? credentialStore.deleteSessionToken(for: serverURL)
                    if let current = sessionStore.load(), current.serverURL == serverURL {
                        try? sessionStore.save(current.clearingUserSession())
                    }
                    await statusHandler?.handleUnauthorized(serverURL: serverURL, error: body)
                }
                throw .unauthorized(body)
            }
            if body.code == .rateLimited || statusCode == 429 {
                let retry = body.details?["retryAfterSeconds"]?.intValue ?? headerRetryAfter
                throw .rateLimited(retryAfterSeconds: retry, body: body)
            }
            throw .serverError(statusCode: statusCode, body: body)
        }

        if statusCode == 426 {
            let fallback = ErrorBody(code: .appOutdated, message: "App outdated")
            await statusHandler?.handleAppOutdated(minVersion: nil, error: fallback)
            throw .appOutdated(minVersion: nil, body: fallback)
        }
        if statusCode == 401 {
            let fallback = ErrorBody(code: .unauthorized, message: "Authentication required")
            if endpoint.requiresAuth, let serverURL = activeServer {
                try? credentialStore.deleteSessionToken(for: serverURL)
                if let current = sessionStore.load(), current.serverURL == serverURL {
                    try? sessionStore.save(current.clearingUserSession())
                }
                await statusHandler?.handleUnauthorized(serverURL: serverURL, error: fallback)
            }
            throw .unauthorized(fallback)
        }
        if statusCode == 429 {
            let fallback = ErrorBody(code: .rateLimited, message: "Too many requests")
            throw .rateLimited(retryAfterSeconds: headerRetryAfter, body: fallback)
        }

        throw .unexpectedStatusCode(statusCode, bodyText: String(data: data, encoding: .utf8))
    }

    private func parseRetryAfterHeader(_ response: HTTPURLResponse) -> Int? {
        guard let raw = response.value(forHTTPHeaderField: "Retry-After")?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              let seconds = Int(raw),
              seconds > 0
        else {
            return nil
        }
        return seconds
    }

    private static let pathSegmentAllowedCharacters: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/")
        return set
    }()

    private func escapePath(_ component: String) -> String {
        component.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowedCharacters) ?? component
    }
}
