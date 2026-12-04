import AuthenticationServices
import Foundation
import KorgiCore
import UIKit

enum McpWebAuthSessionResult: Equatable, Sendable {
    case callback(URL)
    case cancelled
}

enum McpWebAuthSessionError: Error, Equatable, Sendable {
    case couldNotStart
    case failed(String)
}

@MainActor
protocol McpWebAuthSessionStarting: AnyObject {
    func authenticate(
        url: URL,
        callbackURLScheme: String
    ) async throws -> McpWebAuthSessionResult
}

/// Runs remote MCP OAuth 2.1 PKCE flows inside `ASWebAuthenticationSession`
/// using the `korgi` custom URL scheme so the server's `/api/v1/mcp-oauth/callback`
/// redirect closes the sheet automatically.
@MainActor
final class SystemMcpWebAuthSessionStarter: NSObject, McpWebAuthSessionStarting, ASWebAuthenticationPresentationContextProviding {
    private var activeSession: ASWebAuthenticationSession?

    func authenticate(
        url: URL,
        callbackURLScheme: String
    ) async throws -> McpWebAuthSessionResult {
        try await withCheckedThrowingContinuation { continuation in
            var hasResumed = false
            @MainActor
            func finish(_ result: Result<McpWebAuthSessionResult, Error>) {
                guard !hasResumed else { return }
                hasResumed = true
                self.activeSession = nil
                continuation.resume(with: result)
            }

            let session = ASWebAuthenticationSession(
                url: url,
                callbackURLScheme: callbackURLScheme
            ) { callbackURL, error in
                Task { @MainActor in
                    if let callbackURL {
                        finish(.success(.callback(callbackURL)))
                        return
                    }
                    if let authError = error as? ASWebAuthenticationSessionError,
                       authError.code == .canceledLogin
                    {
                        finish(.success(.cancelled))
                        return
                    }
                    if let error {
                        finish(.failure(McpWebAuthSessionError.failed(error.localizedDescription)))
                    } else {
                        finish(.failure(McpWebAuthSessionError.couldNotStart))
                    }
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session

            if !session.start() {
                finish(.failure(McpWebAuthSessionError.couldNotStart))
            }
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        if let keyWindow = activeScene?.windows.first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let firstWindow = activeScene?.windows.first {
            return firstWindow
        }
        if let activeScene {
            return ASPresentationAnchor(windowScene: activeScene)
        }
        return ASPresentationAnchor()
    }
}
