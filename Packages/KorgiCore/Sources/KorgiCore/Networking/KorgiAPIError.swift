import Foundation

public enum KorgiAPIError: Error, Equatable, Sendable {
    case noActiveServer
    case invalidURL
    case appOutdated(minVersion: String?, body: ErrorBody)
    case unauthorized(ErrorBody)
    case rateLimited(retryAfterSeconds: Int?, body: ErrorBody)
    case serverError(statusCode: Int, body: ErrorBody)
    case unexpectedStatusCode(Int, bodyText: String?)
    case transport(URLError.Code, description: String)
    case encoding(String)
    case decoding(String)

    /// Structured server error code when the failure came from the Korgi API error envelope.
    /// Client logic must branch on this code rather than matching `message` strings.
    public var errorCode: ApiErrorCode? {
        switch self {
        case .appOutdated(_, let body),
             .unauthorized(let body),
             .rateLimited(_, let body),
             .serverError(_, let body):
            return body.code
        default:
            return nil
        }
    }

    public var errorBody: ErrorBody? {
        switch self {
        case .appOutdated(_, let body),
             .unauthorized(let body),
             .rateLimited(_, let body),
             .serverError(_, let body):
            return body
        default:
            return nil
        }
    }

    public var isATSBlockedHTTP: Bool {
        if case .transport(.appTransportSecurityRequiresSecureConnection, _) = self {
            return true
        }
        return false
    }

    public var isTLSError: Bool {
        guard case .transport(let code, _) = self else {
            return false
        }
        switch code {
        case .secureConnectionFailed,
             .serverCertificateHasBadDate,
             .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot,
             .serverCertificateNotYetValid,
             .clientCertificateRejected,
             .clientCertificateRequired:
            return true
        default:
            return false
        }
    }

    public var isOfflineError: Bool {
        guard case .transport(let code, _) = self else {
            return false
        }
        switch code {
        case .notConnectedToInternet,
             .networkConnectionLost,
             .timedOut,
             .cannotFindHost,
             .cannotConnectToHost,
             .dnsLookupFailed,
             .dataNotAllowed,
             .internationalRoamingOff:
            return true
        default:
            return false
        }
    }
}
