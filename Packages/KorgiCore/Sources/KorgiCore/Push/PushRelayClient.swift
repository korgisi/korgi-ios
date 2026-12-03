import Foundation

public struct PushRelayRegisterRequest: Equatable, Hashable, Sendable, Codable {
    public let deviceToken: String
    public let environment: DeviceEnvironment
    public let serverId: String

    public init(deviceToken: String, environment: DeviceEnvironment, serverId: String) {
        self.deviceToken = deviceToken
        self.environment = environment
        self.serverId = serverId
    }
}

public struct PushRelayRegisterResponse: Equatable, Hashable, Sendable, Codable {
    public let relayToken: String
    public let expiresAt: Date

    public init(relayToken: String, expiresAt: Date) {
        self.relayToken = relayToken
        self.expiresAt = expiresAt
    }
}

public enum PushRelayError: Error, Equatable, Sendable {
    case invalidRelayURL(String)
    case invalidDeviceToken
    case serverBlocked
    case rateLimited(retryAfterSeconds: Int?)
    case httpError(statusCode: Int, code: String?)
    case transport(URLError.Code, description: String)
    case decoding(String)
}

public protocol PushRelayClientProtocol: Sendable {
    func register(
        relayUrl: String,
        request: PushRelayRegisterRequest
    ) async throws(PushRelayError) -> PushRelayRegisterResponse
}

public extension Data {
    /// Converts a raw APNs device token `Data` into the lowercase hex string expected by the push relay.
    var apnsHexToken: String {
        map { String(format: "%02x", $0) }.joined()
    }
}

/// Stateless client for `korgisi/push-relay`'s `POST /register` endpoint.
public final class PushRelayClient: PushRelayClientProtocol, Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func register(
        relayUrl: String,
        request body: PushRelayRegisterRequest
    ) async throws(PushRelayError) -> PushRelayRegisterResponse {
        let trimmedToken = body.deviceToken.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmedToken.count >= 32,
              trimmedToken.count <= 400,
              trimmedToken.unicodeScalars.allSatisfy({
                  ($0 >= "0" && $0 <= "9") || ($0 >= "a" && $0 <= "f")
              })
        else {
            throw .invalidDeviceToken
        }

        let endpointURL = try Self.registerEndpointURL(from: relayUrl)
        let normalizedBody = PushRelayRegisterRequest(
            deviceToken: trimmedToken,
            environment: body.environment,
            serverId: body.serverId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )

        var urlRequest = URLRequest(url: endpointURL)
        urlRequest.httpMethod = "POST"
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Accept")
        urlRequest.timeoutInterval = 15

        do {
            urlRequest.httpBody = try KorgiCoding.makeEncoder().encode(normalizedBody)
        } catch {
            throw .decoding(String(describing: error))
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: urlRequest)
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
            let errorCode = Self.decodeErrorCode(from: data)
            if statusCode == 403 || errorCode == "server_blocked" {
                throw .serverBlocked
            }
            if statusCode == 429 || errorCode == "rate_limited" {
                let retryAfter = httpResponse.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init)
                throw .rateLimited(retryAfterSeconds: retryAfter)
            }
            throw .httpError(statusCode: statusCode, code: errorCode)
        }

        do {
            return try KorgiCoding.makeDecoder().decode(PushRelayRegisterResponse.self, from: data)
        } catch {
            throw .decoding(String(describing: error))
        }
    }

    public static func registerEndpointURL(from rawRelayUrl: String) throws(PushRelayError) -> URL {
        let trimmed = rawRelayUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              var components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              scheme == "https" || scheme == "http",
              let host = components.host, !host.isEmpty
        else {
            throw .invalidRelayURL(rawRelayUrl)
        }

        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = path + "/register"
        components.query = nil
        components.fragment = nil

        guard let url = components.url else {
            throw .invalidRelayURL(rawRelayUrl)
        }
        return url
    }

    private struct RelayErrorEnvelope: Decodable {
        struct Body: Decodable {
            let code: String?
        }
        let error: Body?
    }

    private static func decodeErrorCode(from data: Data) -> String? {
        try? KorgiCoding.makeDecoder().decode(RelayErrorEnvelope.self, from: data).error?.code
    }
}
