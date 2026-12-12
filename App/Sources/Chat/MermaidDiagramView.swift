import KorgiCore
import SwiftUI
import UIKit
import WebKit

/// Reusable, strictly sandboxed offline Mermaid diagram renderer (`mermaid.min.js` bundled locally).
/// Used both for inline ```mermaid fences in chat and for `mermaid` artifacts in the Studio Canvas.
struct MermaidDiagramView: View {
    let source: String
    var title: String? = nil
    var isStreaming: Bool = false
    var showChrome: Bool = true
    var maxInlineHeight: CGFloat = 380

    @Environment(\.colorScheme) private var colorScheme
    @State private var showRawSource = false
    @State private var isExpandedPresented = false
    @State private var copied = false
    @State private var renderedHeight: CGFloat = 180
    @State private var isRendering = true
    @State private var renderError: String?

    private var trimmedSource: String {
        source.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showChrome {
                headerBar
            }

            if isStreaming {
                streamingPlaceholder
            } else if showRawSource || renderError != nil {
                VStack(alignment: .leading, spacing: 0) {
                    if let renderError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption2)
                            Text(renderError)
                                .font(.caption2)
                                .lineLimit(2)
                        }
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.1))
                    }
                    HighlightedCodeBlockView(
                        language: "mermaid",
                        code: trimmedSource,
                        showLineNumbers: true,
                        showHeader: false
                    )
                }
            } else {
                ZStack {
                    SandboxedMermaidWebView(
                        source: trimmedSource,
                        isDarkMode: colorScheme == .dark,
                        allowsPinchZoom: !showChrome,
                        onRendered: { height in
                            renderedHeight = max(96, height)
                            isRendering = false
                            renderError = nil
                        },
                        onError: { message in
                            isRendering = false
                            renderError = message
                        }
                    )
                    .frame(
                        height: showChrome
                            ? min(maxInlineHeight, max(110, renderedHeight))
                            : max(220, renderedHeight)
                    )

                    if isRendering {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(KorgiTheme.primary)
                            Text(NSLocalizedString("chat.mermaid.rendering", comment: ""))
                                .font(.caption.weight(.medium))
                                .foregroundStyle(KorgiTheme.textSecondary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture {
                    if showChrome && !isRendering && renderError == nil {
                        isExpandedPresented = true
                    }
                }
            }
        }
        .background(KorgiTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
        .onChange(of: trimmedSource) { _, _ in
            renderError = nil
            isRendering = true
        }
        .sheet(isPresented: $isExpandedPresented) {
            MermaidExpandedSheetView(
                source: trimmedSource,
                title: title ?? NSLocalizedString("chat.mermaid.title", comment: "")
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.mermaid.card")
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "point.3.connected.trianglepath.dotted")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                Text(title ?? NSLocalizedString("chat.mermaid.title", comment: ""))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if !isStreaming {
                if renderError == nil {
                    Button {
                        showRawSource.toggle()
                    } label: {
                        Label(
                            showRawSource
                                ? NSLocalizedString("chat.mermaid.show_diagram", comment: "")
                                : NSLocalizedString("chat.mermaid.show_code", comment: ""),
                            systemImage: showRawSource ? "eye" : "chevron.left.forwardslash.chevron.right"
                        )
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("chat.mermaid.toggle_source")
                }

                Button {
                    UIPasteboard.general.string = trimmedSource
                    copied = true
                    Task {
                        try? await Task.sleep(for: .seconds(1.5))
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(copied ? KorgiTheme.primary : KorgiTheme.textSecondary)
                        .frame(minWidth: 28, minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    copied
                        ? NSLocalizedString("chat.code.copied", comment: "")
                        : NSLocalizedString("chat.code.copy", comment: "")
                )

                if renderError == nil {
                    Button {
                        isExpandedPresented = true
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .frame(minWidth: 28, minHeight: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("chat.mermaid.expand", comment: ""))
                    .accessibilityIdentifier("chat.mermaid.expand_button")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(KorgiTheme.surfaceSubtle)
    }

    private var streamingPlaceholder: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.small)
                .tint(KorgiTheme.primary)
            Text(NSLocalizedString("chat.mermaid.streaming", comment: ""))
                .font(.caption.weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)
            Spacer()
        }
        .padding(16)
    }
}

/// Full-screen pinch-to-zoom viewer for Mermaid diagrams.
struct MermaidExpandedSheetView: View {
    let source: String
    let title: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showCode = false
    @State private var copied = false

    var body: some View {
        NavigationStack {
            Group {
                if showCode {
                    ScrollView {
                        HighlightedCodeBlockView(
                            language: "mermaid",
                            code: source,
                            showLineNumbers: true,
                            showHeader: false
                        )
                        .padding(16)
                    }
                } else {
                    SandboxedMermaidWebView(
                        source: source,
                        isDarkMode: colorScheme == .dark,
                        allowsPinchZoom: true,
                        onRendered: { _ in },
                        onError: { _ in }
                    )
                    .ignoresSafeArea(edges: .bottom)
                }
            }
            .background(KorgiTheme.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(NSLocalizedString("common.done", comment: "")) {
                        dismiss()
                    }
                    .foregroundStyle(KorgiTheme.primary)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showCode.toggle()
                    } label: {
                        Image(systemName: showCode ? "eye" : "chevron.left.forwardslash.chevron.right")
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(
                        showCode
                            ? NSLocalizedString("chat.mermaid.show_diagram", comment: "")
                            : NSLocalizedString("chat.mermaid.show_code", comment: "")
                    )

                    Button {
                        UIPasteboard.general.string = source
                        copied = true
                        Task {
                            try? await Task.sleep(for: .seconds(1.5))
                            copied = false
                        }
                    } label: {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .foregroundStyle(copied ? KorgiTheme.primary : KorgiTheme.textPrimary)
                    }
                    .accessibilityLabel(NSLocalizedString("chat.code.copy", comment: ""))
                }
            }
        }
    }
}

// MARK: - Strictly Sandboxed WKWebView Wrapper

@MainActor
private enum MermaidBundleLoader {
    static let cachedScript: WKUserScript? = {
        guard let url = Bundle.main.url(forResource: "mermaid.min", withExtension: "js"),
              let js = try? String(contentsOf: url, encoding: .utf8),
              !js.isEmpty
        else {
            return nil
        }
        return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true)
    }()
}

private struct SandboxedMermaidWebView: UIViewRepresentable {
    let source: String
    let isDarkMode: Bool
    let allowsPinchZoom: Bool
    let onRendered: (CGFloat) -> Void
    let onError: (String) -> Void

    private static let messageHandlerName = "mermaidBridge"

    func makeCoordinator() -> Coordinator {
        Coordinator(onRendered: onRendered, onError: onError)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        let contentController = WKUserContentController()
        if let script = MermaidBundleLoader.cachedScript {
            contentController.addUserScript(script)
        }
        contentController.add(
            WeakScriptMessageProxy(delegate: context.coordinator),
            name: Self.messageHandlerName
        )
        config.userContentController = contentController

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.bounces = allowsPinchZoom
        webView.scrollView.showsVerticalScrollIndicator = allowsPinchZoom
        webView.scrollView.showsHorizontalScrollIndicator = true
        if allowsPinchZoom {
            webView.scrollView.minimumZoomScale = 0.5
            webView.scrollView.maximumZoomScale = 4.0
        }
        context.coordinator.loadIfNeeded(into: webView, source: source, isDarkMode: isDarkMode, zoomable: allowsPinchZoom)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onRendered = onRendered
        context.coordinator.onError = onError
        context.coordinator.loadIfNeeded(into: webView, source: source, isDarkMode: isDarkMode, zoomable: allowsPinchZoom)
    }

    static func dismantleUIView(_ webView: WKWebView, coordinator: Coordinator) {
        webView.configuration.userContentController.removeScriptMessageHandler(forName: Self.messageHandlerName)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var onRendered: (CGFloat) -> Void
        var onError: (String) -> Void
        private var lastRenderedKey: String?

        init(onRendered: @escaping (CGFloat) -> Void, onError: @escaping (String) -> Void) {
            self.onRendered = onRendered
            self.onError = onError
        }

        func loadIfNeeded(into webView: WKWebView, source: String, isDarkMode: Bool, zoomable: Bool) {
            let key = "\(isDarkMode ? "dark" : "light"):\(zoomable):\(source)"
            guard lastRenderedKey != key else { return }
            lastRenderedKey = key

            guard MermaidBundleLoader.cachedScript != nil else {
                onError(NSLocalizedString("chat.mermaid.error.unavailable", comment: ""))
                return
            }

            let html = Self.buildHTML(source: source, isDarkMode: isDarkMode, zoomable: zoomable)
            webView.loadHTMLString(html, baseURL: nil)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            // Strictly block all external network or scheme navigations; allow only initial about:blank HTML load.
            if navigationAction.navigationType == .other,
               let scheme = navigationAction.request.url?.scheme?.lowercased(),
               scheme == "about"
            {
                decisionHandler(.allow)
            } else {
                decisionHandler(.cancel)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any],
                  let status = body["status"] as? String
            else {
                return
            }
            if status == "ok", let heightNumber = body["height"] as? NSNumber {
                onRendered(CGFloat(truncating: heightNumber))
            } else if status == "error" {
                let errText = (body["message"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                onError(
                    (errText?.isEmpty == false)
                        ? errText!
                        : NSLocalizedString("chat.mermaid.error.syntax", comment: "")
                )
            }
        }

        private static func buildHTML(source: String, isDarkMode: Bool, zoomable: Bool) -> String {
            let encodedJSON: String = {
                if let data = try? JSONSerialization.data(withJSONObject: [source]),
                   let arrString = String(data: data, encoding: .utf8)
                {
                    return "\(arrString)[0]"
                }
                return "\"\""
            }()

            let bg = isDarkMode ? "#282427" : "#FFFFFF"
            let fg = isDarkMode ? "#F5EDE8" : "#262022"
            let primaryColor = isDarkMode ? "#4A2B24" : "#FDEAE4"
            let borderColor = isDarkMode ? "#FF7E5F" : "#E86443"
            let lineColor = isDarkMode ? "#C7B8B0" : "#574E4A"
            let secondaryBg = isDarkMode ? "#312D30" : "#F5F3F1"
            let viewportMeta = zoomable
                ? "width=device-width, initial-scale=1.0, minimum-scale=0.5, maximum-scale=4.0, user-scalable=yes"
                : "width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no"

            return """
            <!doctype html>
            <html>
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="\(viewportMeta)">
              <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:;">
              <style>
                html, body {
                  margin: 0;
                  padding: 0;
                  background: \(bg);
                  color: \(fg);
                  font-family: -apple-system, BlinkMacSystemFont, sans-serif;
                }
                #wrap {
                  padding: 14px;
                  display: flex;
                  justify-content: center;
                  align-items: center;
                  min-height: \(zoomable ? "85vh" : "60px");
                  box-sizing: border-box;
                }
                #wrap svg {
                  max-width: 100%;
                  height: auto;
                }
              </style>
            </head>
            <body>
              <div id="wrap"></div>
              <script>
              (async function() {
                const post = (payload) => {
                  try { window.webkit.messageHandlers.mermaidBridge.postMessage(payload); } catch (_) {}
                };
                if (!window.mermaid) {
                  post({ status: "error", message: "Mermaid runtime unavailable" });
                  return;
                }
                try {
                  window.mermaid.initialize({
                    startOnLoad: false,
                    securityLevel: "strict",
                    theme: "base",
                    themeVariables: {
                      darkMode: \(isDarkMode ? "true" : "false"),
                      background: "\(bg)",
                      primaryColor: "\(primaryColor)",
                      primaryTextColor: "\(fg)",
                      primaryBorderColor: "\(borderColor)",
                      lineColor: "\(lineColor)",
                      secondaryColor: "\(secondaryBg)",
                      tertiaryColor: "\(secondaryBg)",
                      fontFamily: "-apple-system, BlinkMacSystemFont, sans-serif"
                    }
                  });
                  const src = \(encodedJSON);
                  const { svg } = await window.mermaid.render("korgi_mermaid_svg", src);
                  const wrap = document.getElementById("wrap");
                  wrap.innerHTML = svg;
                  requestAnimationFrame(() => {
                    const rect = wrap.getBoundingClientRect();
                    post({ status: "ok", height: Math.ceil(rect.height || wrap.scrollHeight || 180) });
                  });
                } catch (err) {
                  post({ status: "error", message: String((err && err.message) || err || "Invalid Mermaid syntax") });
                }
              })();
              </script>
            </body>
            </html>
            """
        }
    }
}

/// Weak wrapper preventing `WKUserContentController` retain cycles on `Coordinator`.
private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    private weak var delegate: (any WKScriptMessageHandler)?

    init(delegate: any WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}
