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
    public let appVersion: String
    public let timezoneProvider: @Sendable () -> String

    public init(
        appVersion: String = Self.defaultAppVersion(),
        timezoneProvider: @escaping @Sendable () -> String = { TimeZone.current.identifier }
    ) {
        self.appVersion = appVersion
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
}

public protocol HTTPStatusEventHandler: Sendable {
    func handleAppOutdated(minVersion: String?, error: ErrorBody) async
    func handleUnauthorized(serverURL: ServerURL, error: ErrorBody) async
}
