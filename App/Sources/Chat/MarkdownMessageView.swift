import KorgiCore
import SwiftUI
import UIKit

/// Native SwiftUI Markdown renderer for assistant messages (headings, bold/italic,
/// inline code, links, blockquotes, lists, horizontally scrollable tables, and fenced code blocks with Copy).
struct MarkdownMessageView: View {
    let markdown: String
    var isStreaming: Bool = false
    var isLiveStream: Bool? = nil
    var streamingFadeStrength: Double = 0
    var enableInlineTextSelection: Bool = true

    private var isActivelyStreaming: Bool {
        isLiveStream ?? isStreaming
    }

    private var blocks: [MarkdownBlock] {
        MarkdownBlockParser.parse(markdown)
    }

    var body: some View {
        if enableInlineTextSelection {
            contentStack.textSelection(.enabled)
        } else {
            contentStack
        }
    }

    private var contentStack: some View {
        let parsedBlocks = blocks
        let lastIndex = parsedBlocks.count - 1

        return VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(parsedBlocks.enumerated()), id: \.offset) { idx, block in
                blockView(block, fadeTail: isStreaming && streamingFadeStrength > 0.01 && idx == lastIndex)
            }
        }
        .foregroundStyle(KorgiTheme.textPrimary)
        .animation(isStreaming ? .easeOut(duration: 0.16) : nil, value: parsedBlocks.count)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock, fadeTail: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text, fadeTail: fadeTail)
                .font(headingFont(for: level))
                .padding(.top, level <= 2 ? 4 : 2)

        case .paragraph(let text):
            inlineText(text, fadeTail: fadeTail)
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let language, let code, let isComplete):
            fencedBlockView(language: language, code: code, isComplete: isComplete)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color.accentColor.opacity(0.6))
                    .frame(width: 3)
                inlineText(text, fadeTail: fadeTail, baseColor: KorgiTheme.textSecondary)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)

        case .bulletList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•")
                            .foregroundStyle(.secondary)
                        inlineText(item, fadeTail: fadeTail && idx == items.count - 1)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .orderedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(idx + 1).")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                        inlineText(item, fadeTail: fadeTail && idx == items.count - 1)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)

        case .thematicBreak:
            Divider()
                .padding(.vertical, 4)
        }
    }

    private func inlineText(_ raw: String, fadeTail: Bool = false, baseColor: Color = KorgiTheme.textPrimary) -> Text {
        let baseAttributed: AttributedString
        if let attributed = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            baseAttributed = attributed
        } else {
            baseAttributed = AttributedString(raw)
        }

        if fadeTail {
            return Text(applyStreamingTrailFade(to: baseAttributed, baseColor: baseColor))
        }
        return Text(baseAttributed)
    }

    private func applyStreamingTrailFade(to attributed: AttributedString, baseColor: Color) -> AttributedString {
        let strength = min(1.0, max(0.0, streamingFadeStrength))
        guard strength > 0.01 else { return attributed }

        var copy = attributed
        let chars = copy.characters
        let total = chars.count
        guard total > 0 else { return copy }

        let trailLength = min(12, total)
        let startIndex = chars.index(chars.endIndex, offsetBy: -trailLength)
        var cursor = startIndex
        var offset = 0

        while cursor < chars.endIndex {
            let next = chars.index(after: cursor)
            let progress = Double(offset + 1) / Double(trailLength)
            let opacity = 1.0 - (0.72 * progress * progress * strength)
            copy[cursor..<next].foregroundColor = baseColor.opacity(opacity)
            cursor = next
            offset += 1
        }
        return copy
    }

    @ViewBuilder
    private func fencedBlockView(language: String?, code: String, isComplete: Bool) -> some View {
        let normalizedLanguage = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        if OpenUIParser.isOpenUILanguageTag(normalizedLanguage) {
            if let document = try? OpenUIParser.parse(code) {
                OpenUIBlockView(document: document)
            } else if !isComplete && isActivelyStreaming {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(KorgiTheme.primary)
                    Text(NSLocalizedString("chat.openui.streaming", comment: ""))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Spacer()
                }
                .padding(14)
                .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
                )
            } else {
                // Graceful plain-text fallback on malformed or unclosed finished openui-lang syntax.
                Text(code)
                    .font(.footnote)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
                    )
            }
        } else if normalizedLanguage == "mermaid" {
            MermaidDiagramView(source: code, isStreaming: !isComplete && isActivelyStreaming)
        } else {
            HighlightedCodeBlockView(language: language, code: code)
        }
    }

    private func headingFont(for level: Int) -> Font {
        switch level {
        case 1: .title2.bold()
        case 2: .title3.bold()
        case 3: .headline
        default: .subheadline.bold()
        }
    }
}

/// Smooth 60fps adaptive reveal wrapper for live streaming Markdown (Grok/Gemini-style
/// fluid cadence with soft trailing fade instead of chunky burst pops).
struct StreamingMarkdownMessageView: View {
    let markdown: String
    let isFinished: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealedCharCount: Int = 0
    @State private var previousTargetText: String = ""
    @State private var latestIsFinished: Bool = false
    @State private var fadeStrength: Double = 0
    @State private var revealTask: Task<Void, Never>?

    private var displayedMarkdown: String {
        if reduceMotion || isFinished {
            return markdown
        }
        let targetCount = markdown.count
        let count = min(revealedCharCount, targetCount)
        guard count > 0 else { return "" }
        if count >= targetCount {
            return markdown
        }
        let endIndex = markdown.index(markdown.startIndex, offsetBy: count)
        return String(markdown[..<endIndex])
    }

    var body: some View {
        MarkdownMessageView(
            markdown: displayedMarkdown,
            isStreaming: !isFinished && !reduceMotion,
            isLiveStream: !isFinished,
            streamingFadeStrength: (reduceMotion || isFinished) ? 0 : fadeStrength
        )
        .onAppear {
            syncTarget(markdown, finished: isFinished)
        }
        .onChange(of: markdown) { _, newValue in
            syncTarget(newValue, finished: isFinished)
        }
        .onChange(of: isFinished) { _, finished in
            syncTarget(markdown, finished: finished)
        }
        .onDisappear {
            revealTask?.cancel()
            revealTask = nil
        }
    }

    private func syncTarget(_ target: String, finished: Bool) {
        latestIsFinished = finished
        if reduceMotion || finished {
            revealTask?.cancel()
            revealTask = nil
            previousTargetText = target
            revealedCharCount = target.count
            fadeStrength = 0
            return
        }

        let targetCount = target.count
        if !target.hasPrefix(previousTargetText) {
            // Stream restarted or replaced (e.g., foreground reattach replay)
            revealedCharCount = min(revealedCharCount, targetCount)
        }
        previousTargetText = target

        guard revealedCharCount < targetCount || fadeStrength > 0.01 else { return }
        startRevealLoopIfNeeded()
    }

    private func startRevealLoopIfNeeded() {
        guard revealTask == nil else { return }
        revealTask = Task { @MainActor in
            defer { revealTask = nil }
            while !Task.isCancelled {
                let targetCount = previousTargetText.count
                if reduceMotion || latestIsFinished {
                    revealedCharCount = targetCount
                    fadeStrength = 0
                    return
                }

                if revealedCharCount < targetCount {
                    let backlog = targetCount - revealedCharCount
                    let step: Int
                    if backlog <= 8 {
                        step = 1
                    } else if backlog <= 28 {
                        step = 2
                    } else {
                        step = max(3, Int(ceil(Double(backlog) * 0.22)))
                    }
                    revealedCharCount = min(targetCount, revealedCharCount + step)
                    fadeStrength = 1.0
                } else if fadeStrength > 0.01 {
                    fadeStrength = max(0, fadeStrength - 0.14)
                } else {
                    fadeStrength = 0
                    return
                }

                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }
}

private struct MarkdownTableView: View {
    let headers: [String]
    let rows: [[String]]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        Text(header)
                            .font(.caption.bold())
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()
                    .gridCellUnsizedAxes(.horizontal)

                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(0..<max(headers.count, row.count), id: \.self) { col in
                            Text(col < row.count ? row[col] : "")
                                .font(.footnote)
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }
}
