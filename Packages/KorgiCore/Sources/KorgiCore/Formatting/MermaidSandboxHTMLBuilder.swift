import Foundation

/// Builds strictly sandboxed offline HTML documents for Mermaid diagram rendering
/// inside `WKWebView` with `loadHTMLString(_:baseURL: nil)`.
public enum MermaidSandboxHTMLBuilder {
    /// Strict zero-network CSP: allows only inline scripts/styles (for bundled `mermaid.min.js`
    /// and SVG styling) and `data:` images; blocks all network requests, frames, plugins,
    /// form submissions, and base-URI overrides.
    public static let csp =
        "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; "
        + "img-src data:; connect-src 'none'; form-action 'none'; frame-src 'none'; "
        + "base-uri 'none'; object-src 'none';"

    /// Navigation allowlist for the sandboxed Mermaid webview: permits only the initial
    /// main-frame `about:` document load (`loadHTMLString(..., baseURL: nil)`) and blocks
    /// every external, subframe, file, and custom-scheme navigation.
    public static func isAllowedNavigation(
        isOtherNavigation: Bool,
        isMainFrame: Bool,
        url: URL?
    ) -> Bool {
        guard isOtherNavigation,
              isMainFrame,
              let scheme = url?.scheme?.lowercased(),
              scheme == "about"
        else {
            return false
        }
        return true
    }

    public static func buildHTML(source: String, isDarkMode: Bool, zoomable: Bool) -> String {
        let encodedJSON = encodeJavaScriptStringExpression(source)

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
          <meta http-equiv="Content-Security-Policy" content="\(csp)">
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

    private static func encodeJavaScriptStringExpression(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              var arrString = String(data: data, encoding: .utf8)
        else {
            return "\"\""
        }
        // Defensively escape HTML script-breakout sequences and JS line terminators.
        arrString = arrString
            .replacingOccurrences(of: "</", with: "<\\/")
            .replacingOccurrences(of: "<!--", with: "<\\!--")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        return "\(arrString)[0]"
    }
}
