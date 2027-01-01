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

    public static func buildHTML(
        source: String,
        isDarkMode: Bool,
        zoomable: Bool,
        palette: KorgiPalette? = nil
    ) -> String {
        let encodedJSON = encodeJavaScriptStringExpression(source)
        let theme = palette ?? KorgiPalette.resolved(isDarkMode: isDarkMode)

        let bg = theme.surface.hex
        let fg = theme.textPrimary.hex
        let primaryColor = theme.primarySoft.hex
        let borderColor = theme.primary.hex
        let lineColor = theme.textSecondary.hex
        let secondaryBg = theme.surfaceSubtle.hex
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
            :root {
              --korgi-surface: \(bg);
              --korgi-text-primary: \(fg);
            }
            html, body {
              margin: 0;
              padding: 0;
              background: var(--korgi-surface);
              color: var(--korgi-text-primary);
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
        // Defensively escape HTML script-breakout sequences.
        arrString = arrString
            .replacingOccurrences(of: "</", with: "<\\/")
            .replacingOccurrences(of: "<!--", with: "<\\!--")
        return "\(arrString)[0]"
    }
}
