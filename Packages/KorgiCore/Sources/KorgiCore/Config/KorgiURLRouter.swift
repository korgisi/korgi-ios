import Foundation

public enum KorgiDeepLink: Equatable, Sendable {
    case mcpOAuthCallback(
        serverId: String?,
        status: String?,
        error: String?,
        errorDescription: String? = nil
    )
    case unknown(URL)
}

/// Structured interpretation of a `korgi://mcp-auth?...` OAuth callback deep link.
public enum McpOAuthCallbackOutcome: Equatable, Sendable {
    case success(serverId: String?)
    case failure(serverId: String?, error: String?, errorDescription: String?)

    public init?(deepLink: KorgiDeepLink) {
        guard case .mcpOAuthCallback(let serverId, let status, let error, let errorDescription) = deepLink else {
            return nil
        }
        let normalizedStatus = status?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasError = (error?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            || (errorDescription?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
        if normalizedStatus == "error" || hasError {
            self = .failure(serverId: serverId, error: error, errorDescription: errorDescription)
        } else {
            self = .success(serverId: serverId)
        }
    }
}

/// Parses incoming `korgi://` custom URL scheme links (including `korgi://mcp-auth`).
public enum KorgiURLRouter {
    public static func parse(_ url: URL) -> KorgiDeepLink? {
        guard url.scheme?.lowercased() == AppConstants.urlScheme else {
            return nil
        }
        let host = url.host()?.lowercased() ?? ""
        guard host == AppConstants.mcpOAuthCallbackHost else {
            return .unknown(url)
        }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.compactMap { item in
            item.value.map { (item.name, $0) }
        }, uniquingKeysWith: { _, latest in latest })

        return .mcpOAuthCallback(
            serverId: query["serverId"] ?? query["server_id"],
            status: query["status"],
            error: query["error"],
            errorDescription: query["errorDescription"] ?? query["error_description"]
        )
    }
}
