import Foundation

public enum HTTPMethod: String, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

public struct APIEndpoint: Sendable {
    public let method: HTTPMethod
    public let path: String
    public let queryItems: [URLQueryItem]
    public let requiresAuth: Bool
    public let handlesGlobalVersionGate: Bool
    public let acceptHeader: String

    public init(
        method: HTTPMethod,
        path: String,
        queryItems: [URLQueryItem] = [],
        requiresAuth: Bool = true,
        handlesGlobalVersionGate: Bool = true,
        acceptHeader: String = "application/json"
    ) {
        self.method = method
        self.path = path
        self.queryItems = queryItems
        self.requiresAuth = requiresAuth
        self.handlesGlobalVersionGate = handlesGlobalVersionGate
        self.acceptHeader = acceptHeader
    }
}

public struct ClientEnvironment: Sendable {
    public static let openUICapabilityV1 = "openui-v1"
    public static let defaultCapabilities: [String] = [openUICapabilityV1]

    public let appVersion: String
    public let capabilities: [String]
    public let acceptLanguageProvider: @Sendable () -> String
    public let timezoneProvider: @Sendable () -> String

    public init(
        appVersion: String = Self.defaultAppVersion(),
        capabilities: [String] = Self.defaultCapabilities,
        acceptLanguageProvider: @escaping @Sendable () -> String = { Self.normalizedAcceptLanguage(for: .current) },
        timezoneProvider: @escaping @Sendable () -> String = { TimeZone.current.identifier }
    ) {
        self.appVersion = appVersion
        self.capabilities = capabilities
        self.acceptLanguageProvider = acceptLanguageProvider
        self.timezoneProvider = timezoneProvider
    }

    public static func defaultAppVersion(bundle: Bundle = .main) -> String {
        if let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !version.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            return version
        }
        return "0.1.0"
    }

    /// Maps the current locale to one of Korgi's supported `Accept-Language` values (`en` or `ru`).
    public static func normalizedAcceptLanguage(for locale: Locale) -> String {
        let languageCode = locale.language.languageCode?.identifier.lowercased() ?? "en"
        return languageCode == "ru" ? "ru" : "en"
    }
}

public protocol HTTPStatusEventHandler: Sendable {
    func handleAppOutdated(minVersion: String?, error: ErrorBody) async
    func handleUnauthorized(serverURL: ServerURL, error: ErrorBody) async
}
