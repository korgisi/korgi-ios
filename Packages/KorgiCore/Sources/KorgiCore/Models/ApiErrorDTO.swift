import Foundation

/// Error codes returned by the `/api/v1` error envelope.
/// Client logic must branch on `code` rather than `message`.
public enum ApiErrorCode: Equatable, Hashable, Sendable, Codable {
    case badRequest
    case validationError
    case unauthorized
    case forbidden
    case notFound
    case methodNotAllowed
    case conflict
    case payloadTooLarge
    case rateLimited
    case appOutdated
    case internalError
    case upstreamError
    case unknown(String)

    public init(rawValue: String) {
        switch rawValue {
        case "bad_request": self = .badRequest
        case "validation_error": self = .validationError
        case "unauthorized": self = .unauthorized
        case "forbidden": self = .forbidden
        case "not_found": self = .notFound
        case "method_not_allowed": self = .methodNotAllowed
        case "conflict": self = .conflict
        case "payload_too_large": self = .payloadTooLarge
        case "rate_limited": self = .rateLimited
        case "app_outdated": self = .appOutdated
        case "internal_error": self = .internalError
        case "upstream_error": self = .upstreamError
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .badRequest: "bad_request"
        case .validationError: "validation_error"
        case .unauthorized: "unauthorized"
        case .forbidden: "forbidden"
        case .notFound: "not_found"
        case .methodNotAllowed: "method_not_allowed"
        case .conflict: "conflict"
        case .payloadTooLarge: "payload_too_large"
        case .rateLimited: "rate_limited"
        case .appOutdated: "app_outdated"
        case .internalError: "internal_error"
        case .upstreamError: "upstream_error"
        case .unknown(let value): value
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        self.init(rawValue: raw)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct ErrorBody: Equatable, Hashable, Sendable, Codable {
    public let code: ApiErrorCode
    public let message: String
    public let details: JSONValue?

    public init(code: ApiErrorCode, message: String, details: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.details = details
    }

    public var minVersion: String? {
        details?["minVersion"]?.stringValue
    }

    public var isConcurrencyLimit: Bool {
        details?["reason"]?.stringValue == "concurrency_limit"
    }
}

public struct ErrorResponse: Equatable, Hashable, Sendable, Codable {
    public let error: ErrorBody

    public init(error: ErrorBody) {
        self.error = error
    }
}
