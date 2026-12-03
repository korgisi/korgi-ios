import Foundation

public enum ServerURLError: Error, Equatable, Sendable {
    case empty
    case invalidFormat
    case unsupportedScheme(String)
    case missingHost
    case credentialsNotAllowed
}

/// Normalized runtime server base URL chosen by the user at onboarding.
///
/// Guarantees:
/// - Scheme is always lowercased `https` or `http` (defaults to `https` when omitted).
/// - Host is lowercased and non-empty.
/// - Default ports (`443` for `https`, `80` for `http`), query, fragment, trailing slashes,
///   and any accidental trailing `/api/v1` suffix are stripped.
public struct ServerURL: Hashable, Sendable, Codable, CustomStringConvertible {
    public let url: URL

    public var absoluteString: String { url.absoluteString }
    public var description: String { url.absoluteString }
    public var scheme: String { url.scheme ?? "https" }
    public var host: String { url.host() ?? "" }

    public init(rawValue: String) throws(ServerURLError) {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw .empty
        }

        let candidate: String
        if trimmed.contains("://") {
            candidate = trimmed
        } else {
            candidate = "https://\(trimmed)"
        }

        guard var components = URLComponents(string: candidate) else {
            throw .invalidFormat
        }

        let normalizedScheme = (components.scheme ?? "").lowercased()
        guard normalizedScheme == "https" || normalizedScheme == "http" else {
            throw .unsupportedScheme(normalizedScheme)
        }
        components.scheme = normalizedScheme

        if components.user != nil || components.password != nil {
            throw .credentialsNotAllowed
        }

        guard let rawHost = components.host, !rawHost.isEmpty else {
            throw .missingHost
        }
        let loweredHost = rawHost.lowercased()
        switch loweredHost {
        case "0.0.0.0":
            components.host = "127.0.0.1"
        case "::", "[::]":
            components.percentEncodedHost = "[::1]"
        default:
            components.host = loweredHost
        }

        if (normalizedScheme == "https" && components.port == 443)
            || (normalizedScheme == "http" && components.port == 80)
        {
            components.port = nil
        }

        components.query = nil
        components.fragment = nil

        var normalizedPath = components.path
        while normalizedPath.hasSuffix("/") {
            normalizedPath.removeLast()
        }
        if normalizedPath.lowercased().hasSuffix("/api/v1") {
            normalizedPath.removeLast("/api/v1".count)
            while normalizedPath.hasSuffix("/") {
                normalizedPath.removeLast()
            }
        }
        components.path = normalizedPath

        guard let finalURL = components.url else {
            throw .invalidFormat
        }
        self.url = finalURL
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        do {
            try self.init(rawValue: raw)
        } catch {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid server URL: \(raw)"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(absoluteString)
    }

    /// Builds an absolute URL for a percent-encoded path relative to this server base URL.
    public func endpointURL(path: String, queryItems: [URLQueryItem] = []) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let cleanPath = path.hasPrefix("/") ? path : "/\(path)"
        components.percentEncodedPath = components.percentEncodedPath + cleanPath
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        return components.url
    }

    /// Whether the host points to localhost, `.local`, or an RFC 1918 / link-local private IP.
    /// Matches ATS `NSAllowsLocalNetworking` expectations for self-hosted LAN servers.
    public var isLocalNetwork: Bool {
        let h = host.lowercased()
        if h == "localhost" || h.hasSuffix(".local") || h == "::1" || h == "[::1]" {
            return true
        }
        let unbracketed = h.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if unbracketed.hasPrefix("fc") || unbracketed.hasPrefix("fd") || unbracketed.hasPrefix("fe80:") {
            return true
        }
        let octets = unbracketed.split(separator: ".").compactMap { UInt8($0) }
        guard octets.count == 4 else { return false }
        switch (octets[0], octets[1]) {
        case (127, _): return true
        case (10, _): return true
        case (172, 16...31): return true
        case (192, 168): return true
        case (169, 254): return true
        default: return false
        }
    }
}
