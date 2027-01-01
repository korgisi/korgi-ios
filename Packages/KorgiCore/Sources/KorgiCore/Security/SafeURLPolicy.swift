import Foundation

/// Allowlist policy for externally opened URLs rendered from assistant output or tool metadata.
/// Permits only `http`, `https`, and `mailto`, blocking `javascript:`, `file:`, `data:`,
/// embedded HTTP(S) userinfo spoofing (`user@host`), and untrusted custom schemes.
public enum SafeURLPolicy {
    public static let allowedSchemes: Set<String> = ["http", "https", "mailto"]

    /// Returns `true` when `url` uses an allowlisted scheme and has a valid, non-spoofed target.
    public static func isAllowed(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = components.scheme?.lowercased(),
              allowedSchemes.contains(scheme)
        else {
            return false
        }
        switch scheme {
        case "http", "https":
            guard let host = components.host?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !host.isEmpty,
                  components.user == nil,
                  components.password == nil
            else {
                return false
            }
            return true
        case "mailto":
            guard components.host == nil else {
                return false
            }
            let recipient = components.path.trimmingCharacters(in: .whitespacesAndNewlines)
            return !recipient.isEmpty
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
