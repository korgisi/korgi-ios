import Foundation

/// Allowlist policy for externally opened URLs rendered from assistant output or tool metadata.
/// Permits only `http`, `https`, and `mailto`, blocking `javascript:`, `file:`, `data:`,
/// and untrusted custom schemes.
public enum SafeURLPolicy {
    public static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Returns `true` when `url` uses an allowlisted scheme and has a valid target.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), allowedSchemes.contains(scheme) else {
            return false
        }
        switch scheme {
        case "http", "https":
            guard let host = url.host?.trimmingCharacters(in: .whitespacesAndNewlines), !host.isEmpty else {
                return false
            }
            return true
        case "mailto":
            let rawRemainder = String(url.absoluteString.dropFirst("mailto:".count))
            let decoded = (rawRemainder.removingPercentEncoding ?? rawRemainder)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return !decoded.isEmpty
        default:
            return false
        }
    }

    /// Returns `url` if it satisfies the safe scheme allowlist, otherwise `nil`.
    public static func validated(_ url: URL?) -> URL? {
        guard let url, isAllowed(url) else { return nil }
        return url
    }

    /// Parses and validates a raw URL string against the safe scheme allowlist.
    public static func validated(string raw: String?) -> URL? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed)
        else {
            return nil
        }
        return validated(url)
    }
}
