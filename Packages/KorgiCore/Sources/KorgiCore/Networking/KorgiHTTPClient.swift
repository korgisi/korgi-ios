import Foundation

/// `URLSession`-backed HTTP client for the Korgi `/api/v1` API.
///
/// Automatically attaches standard headers (`Authorization`, `Accept`, `Accept-Language`,
/// `X-Timezone`, `X-App-Version`), decodes server error envelopes `{ error: { code, message, details? } }`,
/// and enforces global `401` (`unauthorized`) and `426` (`app_outdated`) handling.
public final class KorgiHTTPClient: Sendable {
    public let environment: ClientEnvironment

    private let session: URLSession
    private let sessionStore: any ServerSessionStorage
    private let credentialStore: CredentialStore
    private let statusHandler: (any HTTPStatusEventHandler)?

    public init(
        session: URLSession = .shared,
        sessionStore: any ServerSessionStorage,
        credentialStore: CredentialStore,
        environment: ClientEnvironment = ClientEnvironment(),
        statusHandler: (any HTTPStatusEventHandler)? = nil
    ) {
        self.session = session
        self.sessionStore = sessionStore
        self.credentialStore = credentialStore
        self.environment = environment
        self.statusHandler = statusHandler
    }

    public func send<Response: Decodable & Sendable>(
        _ endpoint: APIEndpoint,
        serverURL overrideServerURL: ServerURL? = nil,
        responseType: Response.Type = Response.self
    ) async throws(KorgiAPIError) -> Response {
        let serverURL = try resolveServerURL(overrideServerURL)
        let request = try buildRequest(for: endpoint, bodyData: nil, serverURL: serverURL)
        return try await execute(
            request: request,
            endpoint: endpoint,
            serverURL: serverURL,
            responseType: responseType
        )
    }

    public func send<Body: Encodable & Sendable, Response: Decodable & Sendable>(
        _ endpoint: APIEndpoint,
        body: Body,
        serverURL overrideServerURL: ServerURL? = nil,
        responseType: Response.Type = Response.self
    ) async throws(KorgiAPIError) -> Response {
        let serverURL = try resolveServerURL(overrideServerURL)
        let encodedBody: Data
        do {
            encodedBody = try KorgiCoding.makeEncoder().encode(body)
        } catch {
            throw .encoding(String(describing: error))
        }
        let request = try buildRequest(for: endpoint, bodyData: encodedBody, serverURL: serverURL)
        return try await execute(
            request: request,
            endpoint: endpoint,
            serverURL: serverURL,
            responseType: responseType
        )
    }

    public func uploadMultipart<Response: Decodable & Sendable>(
        _ endpoint: APIEndpoint,
        multipart: MultipartFormData,
        serverURL overrideServerURL: ServerURL? = nil,
        responseType: Response.Type = Response.self,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws(KorgiAPIError) -> Response {
        let serverURL = try resolveServerURL(overrideServerURL)
        var request = try buildRequest(for: endpoint, bodyData: nil, serverURL: serverURL)
        let bodyData = multipart.encode()
        request.setValue(multipart.contentTypeHeader, forHTTPHeaderField: "Content-Type")
        request.setValue(String(bodyData.count), forHTTPHeaderField: "Content-Length")

        if Task.isCancelled {
            throw .transport(.cancelled, description: "Cancelled")
        }
        let data: Data
        let urlResponse: URLResponse
        do {
            if let onProgress {
                let delegate = UploadProgressDelegate(onProgress: onProgress)
                (data, urlResponse) = try await session.upload(for: request, from: bodyData, delegate: delegate)
            } else {
                (data, urlResponse) = try await session.upload(for: request, from: bodyData)
            }
        } catch let error as URLError {
            throw .transport(error.code, description: error.localizedDescription)
        } catch {
            throw .transport(.unknown, description: error.localizedDescription)
        }

        guard let httpResponse = urlResponse as? HTTPURLResponse else {
            throw .transport(.badServerResponse, description: "Expected HTTPURLResponse")
        }

        let statusCode = httpResponse.statusCode
        if (200..<300).contains(statusCode) {
            onProgress?(1.0)
            do {
                return try KorgiCoding.makeDecoder().decode(responseType, from: data)
            } catch {
                throw .decoding(String(describing: error))
            }
        }

        try await handleErrorResponse(
            httpResponse: httpResponse,
            data: data,
            endpoint: endpoint,
            serverURL: serverURL
        )
    }

    public func buildRequest(
        for endpoint: APIEndpoint,
        bodyData: Data?,
        serverURL overrideServerURL: ServerURL? = nil
    ) throws(KorgiAPIError) -> URLRequest {
        let serverURL = try resolveServerURL(overrideServerURL)
        guard let url = serverURL.endpointURL(path: endpoint.path, queryItems: endpoint.queryItems) else {
            throw .invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = endpoint.method.rawValue
        request.setValue(endpoint.acceptHeader, forHTTPHeaderField: "Accept")
        request.setValue(environment.acceptLanguageProvider(), forHTTPHeaderField: "Accept-Language")
        request.setValue(environment.timezoneProvider(), forHTTPHeaderField: "X-Timezone")
        request.setValue(environment.appVersion, forHTTPHeaderField: "X-App-Version")
        let normalizedCaps = environment.capabilities
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !normalizedCaps.isEmpty {
            request.setValue(normalizedCaps.joined(separator: ","), forHTTPHeaderField: "X-Korgi-Capabilities")
        }

        if endpoint.requiresAuth,
           let token = try? credentialStore.sessionToken(for: serverURL),
           !token.isEmpty
        {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        if let bodyData {
            request.httpBody = bodyData
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        return request
    }

    private func resolveServerURL(_ overrideServerURL: ServerURL?) throws(KorgiAPIError) -> ServerURL {
        if let overrideServerURL {
            return overrideServerURL
        }
        if let active = sessionStore.load()?.serverURL {
            return active
        }
        throw .noActiveServer
    }

    private func execute<Response: Decodable & Sendable>(
        request: URLRequest,
        endpoint: APIEndpoint,
        serverURL: ServerURL,
        responseType: Response.Type
    ) async throws(KorgiAPIError) -> Response {
        if Task.isCancelled {
            throw .transport(.cancelled, description: "Cancelled")
        }
        let data: Data
        let urlResponse: URLResponse
        do {
            (data, urlResponse) = try await session.data(for: request)
        } catch let error as URLError {
            throw .transport(error.code, description: error.localizedDescription)
        } catch {
            throw .transport(.unknown, description: error.localizedDescription)
        }

        guard let httpResponse = urlResponse as? HTTPURLResponse else {
            throw .transport(.badServerResponse, description: "Expected HTTPURLResponse")
        }

        let statusCode = httpResponse.statusCode
        if (200..<300).contains(statusCode) {
            do {
                return try KorgiCoding.makeDecoder().decode(responseType, from: data)
            } catch {
                throw .decoding(String(describing: error))
            }
        }

        try await handleErrorResponse(
            httpResponse: httpResponse,
            data: data,
            endpoint: endpoint,
            serverURL: serverURL
        )
    }

    private func handleErrorResponse(
        httpResponse: HTTPURLResponse,
        data: Data,
        endpoint: APIEndpoint,
        serverURL: ServerURL
    ) async throws(KorgiAPIError) -> Never {
        let statusCode = httpResponse.statusCode
        let headerRetryAfter = parseRetryAfterHeader(httpResponse)

        if let envelope = try? KorgiCoding.makeDecoder().decode(ErrorResponse.self, from: data) {
            let body = envelope.error

            if body.code == .appOutdated || statusCode == 426 {
                if endpoint.handlesGlobalVersionGate {
                    await statusHandler?.handleAppOutdated(minVersion: body.minVersion, error: body)
                }
                throw .appOutdated(minVersion: body.minVersion, body: body)
            }

            if body.code == .unauthorized || statusCode == 401 {
                if endpoint.requiresAuth {
                    await resetSessionForUnauthorized(serverURL: serverURL, body: body)
                }
                throw .unauthorized(body)
            }

            if body.code == .rateLimited || statusCode == 429 {
                let retryAfter = body.details?["retryAfterSeconds"]?.intValue ?? headerRetryAfter
                throw .rateLimited(retryAfterSeconds: retryAfter, body: body)
            }

            throw .serverError(statusCode: statusCode, body: body)
        }

        if statusCode == 426 {
            let fallback = ErrorBody(
                code: .appOutdated,
                message: "This version of the app is no longer supported"
            )
            if endpoint.handlesGlobalVersionGate {
                await statusHandler?.handleAppOutdated(minVersion: nil, error: fallback)
            }
            throw .appOutdated(minVersion: nil, body: fallback)
        }

        if statusCode == 401 {
            let fallback = ErrorBody(code: .unauthorized, message: "Authentication required")
            if endpoint.requiresAuth {
                await resetSessionForUnauthorized(serverURL: serverURL, body: fallback)
            }
            throw .unauthorized(fallback)
        }

        if statusCode == 429 {
            let fallback = ErrorBody(code: .rateLimited, message: "Too many requests")
            throw .rateLimited(retryAfterSeconds: headerRetryAfter, body: fallback)
        }

        let bodyText = String(data: data, encoding: .utf8)
        throw .unexpectedStatusCode(statusCode, bodyText: bodyText)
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

    private func resetSessionForUnauthorized(serverURL: ServerURL, body: ErrorBody) async {
        try? credentialStore.deleteSessionToken(for: serverURL)
        if let current = sessionStore.load(), current.serverURL == serverURL {
            try? sessionStore.save(current.clearingUserSession())
        }
        await statusHandler?.handleUnauthorized(serverURL: serverURL, error: body)
    }
}

private final class UploadProgressDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        let fraction = min(1.0, max(0.0, Double(totalBytesSent) / Double(totalBytesExpectedToSend)))
        onProgress(fraction)
    }
}
