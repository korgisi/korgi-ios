import KorgiCore
import SwiftUI
import WebKit

/// Strictly sandboxed `WKWebView` for previewing `html` and `svg` artifacts.
///
/// Security invariants:
/// - `WKWebsiteDataStore.nonPersistent()` (zero cookies, zero localStorage persistence across sessions, zero shared auth state).
/// - `loadHTMLString(_:baseURL: nil)` (opaque null origin — no access to the server origin, `/api/v1`, or Keychain).
/// - Locked-down CSP injected via `ArtifactSandboxHTMLBuilder` (`default-src 'none'`, `connect-src 'none'`, `base-uri 'none'`, `form-action 'none'`, `frame-src 'none'`).
/// - Navigation delegate blocks all external URLs, redirects, and custom schemes; UI delegate blocks popup windows.
/// - JavaScript is enabled for interactive `html` mini-apps and disabled for `svg` previews.
struct SandboxedArtifactWebView: UIViewRepresentable {
    let kind: ArtifactKind
    let source: String
    let isDarkMode: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = (kind == .html)
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.allowsInlineMediaPlayback = true

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .automatic
        if kind == .svg {
            webView.scrollView.minimumZoomScale = 0.5
            webView.scrollView.maximumZoomScale = 5.0
        }

        context.coordinator.loadIfNeeded(into: webView, kind: kind, source: source, isDarkMode: isDarkMode)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.loadIfNeeded(into: webView, kind: kind, source: source, isDarkMode: isDarkMode)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private var lastRenderKey: String?

        func loadIfNeeded(into webView: WKWebView, kind: ArtifactKind, source: String, isDarkMode: Bool) {
            let key = "\(kind.rawValue):\(isDarkMode ? "dark" : "light"):\(source)"
            guard lastRenderKey != key else { return }
            lastRenderKey = key

            let document: String = switch kind {
            case .svg:
                ArtifactSandboxHTMLBuilder.buildSVGDocument(rawSVG: source, isDarkMode: isDarkMode)
            default:
                ArtifactSandboxHTMLBuilder.buildHTMLDocument(rawHTML: source)
            }
            webView.loadHTMLString(document, baseURL: nil)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // Allow only the initial opaque `about:blank` / `about:srcdoc` HTML string load.
            // Cancel every external HTTP(S), file, or custom-scheme navigation so nothing can leave the sandbox.
            if navigationAction.navigationType == .other,
               let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               scheme == "about"
            {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
