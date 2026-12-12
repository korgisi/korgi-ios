import KorgiCore
import SwiftUI
import UIKit

/// Reusable syntax-highlighted code view for inline chat code fences, Mermaid raw-source toggles,
/// and the Artifact Canvas Code tab.
struct HighlightedCodeBlockView: View {
    let language: String?
    let code: String
    var showLineNumbers: Bool = false
    var showHeader: Bool = true

    @State private var copied = false
    @State private var cachedKey: CacheKey?
    @State private var cachedAttributed: AttributedString?

    private struct CacheKey: Equatable {
        let language: String?
        let code: String
    }

    private var displayLanguage: String {
        SyntaxHighlighter.canonicalDisplayLanguage(language)
    }

    private var lineCount: Int {
        guard !code.isEmpty else { return 1 }
        var count = 1
        for ch in code where ch == "\n" {
            count += 1
        }
        return count
    }

    private var highlightedText: AttributedString {
        if cachedKey == CacheKey(language: language, code: code),
           let cachedAttributed
        {
            return cachedAttributed
        }
        return Self.buildHighlightedAttributedString(code: code, language: language)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if showHeader {
                headerBar
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 0) {
                    if showLineNumbers {
                        lineNumberGutter
                    }

                    Text(highlightedText)
                        .font(.footnote.monospaced())
                        .lineSpacing(2)
                        .textSelection(.enabled)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .background(KorgiTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
        .onAppear {
            refreshHighlightCache()
        }
        .onChange(of: code) { _, _ in
            refreshHighlightCache()
        }
        .onChange(of: language) { _, _ in
            refreshHighlightCache()
        }
    }

    private var headerBar: some View {
        HStack {
            Text(displayLanguage)
                .font(.caption.monospaced().weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)

            Spacer()

            Button {
                UIPasteboard.general.string = code
                copied = true
                Task {
                    try? await Task.sleep(for: .seconds(1.5))
                    copied = false
                }
            } label: {
                Label(
                    copied
                        ? NSLocalizedString("chat.code.copied", comment: "")
                        : NSLocalizedString("chat.code.copy", comment: ""),
                    systemImage: copied ? "checkmark" : "doc.on.doc"
                )
                .font(.caption.weight(.medium))
                .foregroundStyle(copied ? KorgiTheme.primary : KorgiTheme.textSecondary)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.code.copy_button")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(KorgiTheme.surfaceSubtle)
    }

    private var lineNumberGutter: some View {
        let numbers = (1...max(1, lineCount)).map(String.init).joined(separator: "\n")
        return Text(numbers)
            .font(.footnote.monospaced())
            .lineSpacing(2)
            .foregroundStyle(KorgiTheme.textMuted.opacity(0.8))
            .multilineTextAlignment(.trailing)
            .textSelection(.disabled)
            .padding(.leading, 10)
            .padding(.trailing, 8)
            .padding(.vertical, 12)
            .background(KorgiTheme.surfaceSubtle.opacity(0.55))
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(KorgiTheme.border.opacity(0.55))
                    .frame(width: 0.5)
            }
            .accessibilityHidden(true)
    }

    private func refreshHighlightCache() {
        let key = CacheKey(language: language, code: code)
        guard cachedKey != key else { return }
        cachedKey = key
        cachedAttributed = Self.buildHighlightedAttributedString(code: code, language: language)
    }

    static func buildHighlightedAttributedString(code: String, language: String?) -> AttributedString {
        let tokens = SyntaxHighlighter.tokenize(code: code, language: language)
        guard !tokens.isEmpty else {
            return AttributedString(code)
        }
        var result = AttributedString()
        for token in tokens {
            var segment = AttributedString(token.text)
            segment.foregroundColor = KorgiSyntaxPalette.color(for: token.kind)
            result.append(segment)
        }
        return result
    }
}

/// Adaptive Light & Dark syntax palette tuned for WCAG contrast on Korgi's warm surfaces.
enum KorgiSyntaxPalette {
    private static func adaptive(
        light: (CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(
            uiColor: UIColor { traits in
                let c = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1.0)
            }
        )
    }

    static let keyword = adaptive(light: (0.765, 0.208, 0.165), dark: (1.000, 0.525, 0.420))
    static let type = adaptive(light: (0.047, 0.424, 0.467), dark: (0.420, 0.835, 0.882))
    static let string = adaptive(light: (0.125, 0.459, 0.239), dark: (0.545, 0.855, 0.616))
    static let number = adaptive(light: (0.616, 0.310, 0.031), dark: (0.965, 0.718, 0.408))
    static let function = adaptive(light: (0.153, 0.333, 0.675), dark: (0.529, 0.714, 1.000))
    static let property = adaptive(light: (0.459, 0.212, 0.561), dark: (0.851, 0.627, 0.957))
    static let attribute = adaptive(light: (0.686, 0.290, 0.114), dark: (1.000, 0.635, 0.482))
    static let tag = adaptive(light: (0.745, 0.216, 0.165), dark: (1.000, 0.525, 0.420))

    static func color(for kind: SyntaxTokenKind) -> Color {
        switch kind {
        case .plain: KorgiTheme.textPrimary
        case .keyword: keyword
        case .type: type
        case .string: string
        case .number: number
        case .comment: KorgiTheme.textMuted
        case .function: function
        case .property: property
        case .attribute: attribute
        case .tag: tag
        case .punctuation: KorgiTheme.textSecondary
        }
    }
}
