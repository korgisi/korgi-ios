import Foundation

public enum KorgiDeepLink: Equatable, Sendable {
    case mcpOAuthCallback(serverId: String?, status: String?, error: String?)
    case unknown(URL)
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
            error: query["error"]
        )
    }
}
