import KorgiCore
import SwiftUI
import UIKit

/// Shared inline Markdown parser for chat prose, Markdown table cells, and OpenUI text surfaces.
enum MarkdownInlineFormatter {
    static func normalizeInlineSource(_ raw: String) -> String {
        guard raw.contains("<") else { return raw }
        let chars = Array(raw)
        let count = chars.count
        var out = ""
        out.reserveCapacity(count)
        var i = 0
        var activeCodeFenceTicks = 0

        while i < count {
            if chars[i] == "`" {
                let start = i
                while i < count && chars[i] == "`" { i += 1 }
                let runLen = i - start
                if activeCodeFenceTicks == 0 {
                    activeCodeFenceTicks = runLen
                } else if runLen == activeCodeFenceTicks {
                    activeCodeFenceTicks = 0
                }
                for _ in 0..<runLen { out.append("`") }
                continue
            }

            if activeCodeFenceTicks == 0, chars[i] == "<" {
                if let consumed = matchBreakTagLength(chars: chars, from: i) {
                    out.append("\n")
                    i += consumed
                    continue
                }
            }

            out.append(chars[i])
            i += 1
        }
        return out
    }

    private static func matchBreakTagLength(chars: [Character], from start: Int) -> Int? {
        // Matches `<br>`, `<br/>`, `<br />` case-insensitively.
        let remaining = chars.count - start
        guard remaining >= 4,
              chars[start + 1].lowercased() == "b",
              chars[start + 2].lowercased() == "r"
        else {
            return nil
        }
        var cursor = start + 3
        while cursor < chars.count && chars[cursor] == " " {
            cursor += 1
        }
        if cursor < chars.count && chars[cursor] == "/" {
            cursor += 1
        }
        guard cursor < chars.count && chars[cursor] == ">" else {
            return nil
        }
        return cursor - start + 1
    }

    static func parse(
        _ raw: String,
        codeFont: Font = .system(.callout, design: .monospaced)
    ) -> AttributedString {
        let normalized = normalizeInlineSource(raw)
        var attributed: AttributedString
        if let parsed = try? AttributedString(
            markdown: normalized,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) {
            attributed = parsed
        } else {
            attributed = AttributedString(normalized)
        }

        for run in attributed.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                attributed[run.range].font = codeFont
                attributed[run.range].backgroundColor = KorgiTheme.surfaceSubtle
            }
            // Strip remote/inline Markdown image URLs so arbitrary `![](https://...)`
            // syntax can never auto-fetch external resources.
            if run.imageURL != nil {
                attributed[run.range].imageURL = nil
            }
            if let link = run.link {
                if SafeURLPolicy.isAllowed(link) {
                    attributed[run.range].foregroundColor = KorgiTheme.primary
                } else {
                    attributed[run.range].link = nil
                }
            }
        }
        return attributed
    }

    static func text(
        _ raw: String,
        codeFont: Font = .system(.callout, design: .monospaced)
    ) -> Text {
        Text(parse(raw, codeFont: codeFont))
    }
}

/// Native SwiftUI Markdown renderer for assistant messages (headings, bold/italic,
/// inline code, links, blockquotes, nested/ordered/task lists, tables, and fenced blocks).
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
        Group {
            if enableInlineTextSelection {
                contentStack.textSelection(.enabled)
            } else {
                contentStack
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            SafeURLPolicy.isAllowed(url) ? .systemAction : .discarded
        })
    }

    private var contentStack: some View {
        let parsedBlocks = blocks
        let lastIndex = parsedBlocks.count - 1

        return VStack(alignment: .leading, spacing: 11) {
            ForEach(Array(parsedBlocks.enumerated()), id: \.offset) { idx, block in
                blockView(
                    block,
                    isFirstBlock: idx == 0,
                    fadeTail: isStreaming && streamingFadeStrength > 0.01 && idx == lastIndex
                )
            }
        }
        .foregroundStyle(KorgiTheme.textPrimary)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownBlock, isFirstBlock: Bool, fadeTail: Bool) -> some View {
        switch block {
        case .heading(let level, let text):
            if !text.isEmpty {
                inlineText(text, fadeTail: fadeTail)
                    .font(headingFont(for: level))
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, isFirstBlock ? 0 : headingTopPadding(for: level))
            }

        case .paragraph(let text):
            inlineText(text, fadeTail: fadeTail)
                .font(.body)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)

        case .codeBlock(let language, let code, let isComplete):
            fencedBlockView(language: language, code: code, isComplete: isComplete)

        case .blockquote(let text):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(KorgiTheme.primary.opacity(0.65))
                    .frame(width: 3)
                inlineText(text, fadeTail: fadeTail, baseColor: KorgiTheme.textSecondary)
                    .font(.body)
                    .lineSpacing(2.5)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, 2)
            .padding(.vertical, 2)

        case .list(let items):
            VStack(alignment: .leading, spacing: 7) {
                ForEach(Array(items.enumerated()), id: \.offset) { idx, item in
                    listItemRow(item, fadeTail: fadeTail && idx == items.count - 1)
                }
            }

        case .table(let headers, let rows):
            MarkdownTableView(headers: headers, rows: rows)

        case .thematicBreak:
            Divider()
                .overlay(KorgiTheme.border.opacity(0.75))
                .padding(.vertical, 4)
        }
    }

    @ViewBuilder
    private func listItemRow(_ item: MarkdownListItem, fadeTail: Bool) -> some View {
        let leadingIndent: CGFloat = 10 + CGFloat(item.indentLevel) * 18

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            listMarkerView(for: item)

            inlineText(item.text, fadeTail: fadeTail)
                .font(.body)
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, leadingIndent)
    }

    @ViewBuilder
    private func listMarkerView(for item: MarkdownListItem) -> some View {
        switch item.marker {
        case .bullet:
            let glyph: String = switch item.indentLevel {
            case 0: "•"
            case 1: "◦"
            default: "▪"
            }
            Text(glyph)
                .font(.body.weight(.semibold))
                .foregroundStyle(KorgiTheme.textSecondary)
                .frame(minWidth: 14, alignment: .center)
                .accessibilityHidden(true)

        case .ordered(let number):
            Text("\(number).")
                .font(.body.monospacedDigit().weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)
                .frame(minWidth: 20, alignment: .trailing)

        case .task(let isChecked):
            Image(systemName: isChecked ? "checkmark.square.fill" : "square")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(isChecked ? KorgiTheme.primary : KorgiTheme.textMuted)
                .frame(minWidth: 18, alignment: .center)
                .accessibilityLabel(isChecked ? "Completed" : "Incomplete")
        }
    }

    private func inlineText(
        _ raw: String,
        fadeTail: Bool = false,
        baseColor: Color = KorgiTheme.textPrimary,
        codeFont: Font = .system(.callout, design: .monospaced)
    ) -> Text {
        let baseAttributed = MarkdownInlineFormatter.parse(raw, codeFont: codeFont)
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
            OpenUIFencedBlockView(
                code: code,
                isComplete: isComplete,
                isActivelyStreaming: isActivelyStreaming
            )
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

    private func headingTopPadding(for level: Int) -> CGFloat {
        switch level {
        case 1: 10
        case 2: 8
        case 3: 5
        default: 3
        }
    }
}

/// Stateful streaming wrapper for `openui-lang` blocks that renders progressive
/// snapshots and retains the last valid document across intermediate token boundaries
/// so the view never flashes back to the loading spinner once any component renders.
private struct OpenUIFencedBlockView: View {
    let code: String
    let isComplete: Bool
    let isActivelyStreaming: Bool

    @State private var lastValidStreamingDocument: OpenUIDocument?
    @State private var lastValidCodePrefix: String = ""

    private var isLiveIncompleteFence: Bool {
        !isComplete && isActivelyStreaming
    }

    private func resolveLiveOutcome(for source: String) -> (document: OpenUIDocument?, isRejected: Bool) {
        switch OpenUIParser.parseStreamingOutcome(source) {
        case .document(let doc):
            return (doc, false)
        case .rejected:
            return (nil, true)
        case .incomplete:
            do {
                return (try OpenUIParser.parse(source), false)
            } catch let error as OpenUIParseError where error.isHardLimit {
                return (nil, true)
            } catch {
                return (nil, false)
            }
        }
    }

    var body: some View {
        let liveOutcome = isLiveIncompleteFence ? resolveLiveOutcome(for: code) : nil
        let parsed = isLiveIncompleteFence ? liveOutcome?.document : (try? OpenUIParser.parse(code))
        let isRejected = liveOutcome?.isRejected == true
        let retainedSnapshot = (isLiveIncompleteFence && !isRejected && code.hasPrefix(lastValidCodePrefix))
            ? lastValidStreamingDocument
            : nil
        let effectiveDocument = isLiveIncompleteFence ? (parsed ?? retainedSnapshot) : parsed

        Group {
            if let document = effectiveDocument {
                OpenUIBlockView(document: document)
            } else if isLiveIncompleteFence {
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
                Text(verbatim: code)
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
        }
        .transaction { transaction in
            if isLiveIncompleteFence {
                transaction.animation = nil
            }
        }
        .onAppear {
            if isLiveIncompleteFence, let parsed {
                lastValidStreamingDocument = parsed
                lastValidCodePrefix = code
            }
        }
        .onChange(of: code) { _, newCode in
            if !newCode.hasPrefix(lastValidCodePrefix) {
                lastValidStreamingDocument = nil
                lastValidCodePrefix = ""
            }
            guard isLiveIncompleteFence else { return }
            let outcome = resolveLiveOutcome(for: newCode)
            if outcome.isRejected {
                lastValidStreamingDocument = nil
                lastValidCodePrefix = ""
            } else if let nextDoc = outcome.document {
                lastValidStreamingDocument = nextDoc
                lastValidCodePrefix = newCode
            }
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

/// Measures a table cell at its natural single-line width up to `maxWidth`, and
/// wraps cleanly across multiple lines with accurate height once `maxWidth` is exceeded
/// (even inside an unconstrained horizontal `ScrollView`).
struct CappedWidthCellLayout: Layout {
    let maxWidth: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let subview = subviews.first else { return .zero }
        let natural = subview.sizeThatFits(.unspecified)
        let cap = min(proposal.width ?? maxWidth, maxWidth)
        if natural.width <= cap {
            return natural
        }
        return subview.sizeThatFits(ProposedViewSize(width: cap, height: proposal.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let subview = subviews.first else { return }
        subview.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

private struct MarkdownTableView: View {
    private static let maxSynthesizedPaddingColumns = 32

    let headers: [String]
    let rows: [[String]]

    private var maxCellWidth: CGFloat {
        let hasThreeOrMoreColumns = headers.count > 2 || rows.contains { $0.count > 2 }
        return hasThreeOrMoreColumns ? 215 : 265
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
                GridRow(alignment: .top) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        CappedWidthCellLayout(maxWidth: maxCellWidth) {
                            MarkdownInlineFormatter.text(
                                header,
                                codeFont: .system(.caption2, design: .monospaced)
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                        }
                    }
                }

                Divider()
                    .overlay(KorgiTheme.border.opacity(0.75))
                    .gridCellUnsizedAxes(.horizontal)

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIdx, row in
                    if rowIdx > 0 {
                        Divider()
                            .overlay(KorgiTheme.border.opacity(0.4))
                            .gridCellUnsizedAxes(.horizontal)
                    }
                    let rowCellCount = max(row.count, min(headers.count, Self.maxSynthesizedPaddingColumns))
                    GridRow(alignment: .top) {
                        ForEach(0..<rowCellCount, id: \.self) { col in
                            let rawCell = col < row.count ? row[col] : ""
                            CappedWidthCellLayout(maxWidth: maxCellWidth) {
                                MarkdownInlineFormatter.text(
                                    rawCell,
                                    codeFont: .system(.caption, design: .monospaced)
                                )
                                .font(.footnote)
                                .lineSpacing(1.5)
                                .foregroundStyle(KorgiTheme.textPrimary)
                            }
                        }
                    }
                }
            }
            .padding(12)
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }
}
