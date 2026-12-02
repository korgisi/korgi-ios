import Foundation
import os

public enum AppAuthRoute: Equatable, Sendable {
    case onboarding
    case login(serverURL: ServerURL, reason: LoginPromptReason?)
    case authenticated(ActiveServerSession)
    case updateRequired(minVersion: String?)
}

public enum LoginPromptReason: Equatable, Sendable {
    case sessionExpired
    case signedOut
}

/// Coordinates global authentication and version-gate transitions triggered by the HTTP client.
public final class SessionStateCoordinator: HTTPStatusEventHandler, Sendable {
    private struct State: Sendable {
        var route: AppAuthRoute
        var onRouteChange: (@Sendable (AppAuthRoute) -> Void)?
    }

    private let state: OSAllocatedUnfairLock<State>

    public init(
        initialRoute: AppAuthRoute = .onboarding,
        onRouteChange: (@Sendable (AppAuthRoute) -> Void)? = nil
    ) {
        self.state = OSAllocatedUnfairLock(
            initialState: State(route: initialRoute, onRouteChange: onRouteChange)
        )
    }

    public var currentRoute: AppAuthRoute {
        state.withLock { $0.route }
    }

    public func setRouteChangeHandler(_ handler: (@Sendable (AppAuthRoute) -> Void)?) {
        state.withLock { $0.onRouteChange = handler }
    }

    public func transition(to route: AppAuthRoute) {
        let handler = state.withLock { state -> (@Sendable (AppAuthRoute) -> Void)? in
            state.route = route
            return state.onRouteChange
        }
        handler?(route)
    }

    public func bootstrap(
        sessionStore: any ServerSessionStorage,
        credentialStore: CredentialStore
    ) -> AppAuthRoute {
        guard let session = sessionStore.load() else {
            transition(to: .onboarding)
            return .onboarding
        }
        if let token = try? credentialStore.sessionToken(for: session.serverURL), !token.isEmpty {
            let route = AppAuthRoute.authenticated(session)
            transition(to: route)
            return route
        }
        let route = AppAuthRoute.login(serverURL: session.serverURL, reason: nil)
        transition(to: route)
        return route
    }

    public func handleAppOutdated(minVersion: String?, error: ErrorBody) async {
        transition(to: .updateRequired(minVersion: minVersion))
    }

    public func handleUnauthorized(serverURL: ServerURL, error: ErrorBody) async {
        // Stay on the blocking update screen if the app is already gated on a required update.
        let handler = state.withLock { state -> (@Sendable (AppAuthRoute) -> Void)? in
            if case .updateRequired = state.route {
                return nil
            }
            state.route = .login(serverURL: serverURL, reason: .sessionExpired)
            return state.onRouteChange
        }
        handler?(.login(serverURL: serverURL, reason: .sessionExpired))
    }
}
