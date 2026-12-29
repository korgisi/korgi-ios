import Foundation

/// Compact, human-readable preview extracted from a live `ThinkingPart` reasoning stream
/// for display in the chat status ticker while the model is thinking.
public struct LiveReasoningPreview: Equatable, Hashable, Sendable {
    public let headline: String?
    public let snippet: String?

    public init(headline: String? = nil, snippet: String? = nil) {
        self.headline = headline
        self.snippet = snippet
    }

    public var displayText: String? {
        switch (headline, snippet) {
        case (let h?, let s?) where !h.isEmpty && !s.isEmpty:
            return "\(h) — \(s)"
        case (let h?, _) where !h.isEmpty:
            return h
        case (_, let s?) where !s.isEmpty:
            return s
        default:
            return nil
        }
    }

    /// Extracts the latest markdown heading (`**Heading**` or `# Heading`) and/or clean
    /// trailing clause from a live reasoning stream, stripping markdown noise and capping
    /// length so the ticker stays compact and readable.
    public static func extract(
        from rawReasoning: String,
        maxHeadlineLength: Int = 64,
        maxSnippetLength: Int = 140
    ) -> LiveReasoningPreview? {
        let trimmed = rawReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !looksLikeJSON(trimmed) else {
            return nil
        }

        let lines = trimmed
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")

        var latestHeading: String?
        var latestHeadingLineIndex: Int?

        for (index, rawLine) in lines.enumerated() {
            if let heading = extractHeading(from: rawLine) {
                latestHeading = heading
                latestHeadingLineIndex = index
            }
        }

        let headline = latestHeading.flatMap { clampSingleLine($0, maxLength: maxHeadlineLength) }

        let trailingLines: ArraySlice<String>
        if let headingIndex = latestHeadingLineIndex {
            let nextIndex = lines.index(after: headingIndex)
            trailingLines = nextIndex < lines.endIndex ? lines[nextIndex...] : []
        } else {
            trailingLines = lines[...]
        }

        let rawTail = latestNonEmptyParagraph(from: trailingLines)
        let cleanedTail = rawTail.flatMap { sanitizeInlineMarkdown($0) }
        let snippet: String?
        if let cleanedTail, !cleanedTail.isEmpty, !looksLikeJSON(cleanedTail),
           let clause = extractLatestClause(from: cleanedTail, maxLength: maxSnippetLength),
           hasBalancedDelimiters(clause)
        {
            if let headline, clause.caseInsensitiveCompare(headline) == .orderedSame {
                snippet = nil
            } else {
                snippet = clause
            }
        } else {
            snippet = nil
        }

        guard headline != nil || snippet != nil else {
            return nil
        }
        return LiveReasoningPreview(headline: headline, snippet: snippet)
    }

    // MARK: - Private Parsing Helpers

    private static func looksLikeJSON(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return false }
        if first == "{" {
            return true
        }
        if first == "[" {
            // Preserve Markdown links like `[API docs](https://example.com) ...`
            if trimmed.range(of: #"^\[[^\]]+\]\([^)]+\)"#, options: .regularExpression) != nil {
                return false
            }
            return true
        }
        return false
    }

    private static func hasBalancedDelimiters(_ text: String) -> Bool {
        var braceDepth = 0
        var bracketDepth = 0
        for ch in text {
            switch ch {
            case "{":
                braceDepth += 1
            case "}":
                braceDepth -= 1
                if braceDepth < 0 { return false }
            case "[":
                bracketDepth += 1
            case "]":
                bracketDepth -= 1
                if bracketDepth < 0 { return false }
            default:
                break
            }
        }
        return braceDepth == 0 && bracketDepth == 0
    }

    private static func extractHeading(from rawLine: String) -> String? {
        let line = rawLine.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return nil }

        // ATX markdown heading requires 1..6 `#` markers followed by whitespace (`# Heading`)
        if let match = line.range(of: #"^#{1,6}[ \t]+"#, options: .regularExpression) {
            let stripped = String(line[match.upperBound...]).trimmingCharacters(in: .whitespaces)
            let cleaned = sanitizeInlineMarkdown(stripped)
            if !cleaned.isEmpty, !looksLikeJSON(cleaned), cleaned.count <= 90 {
                return cleaned
            }
            return nil
        }

        // Standalone bold heading: `**Checking the database schema**` (optional trailing colon)
        if line.hasPrefix("**") {
            let bodyStart = line.index(line.startIndex, offsetBy: 2)
            if let closingRange = line.range(of: "**", range: bodyStart..<line.endIndex) {
                let trailing = line[closingRange.upperBound...]
                    .trimmingCharacters(in: .whitespaces)
                if trailing.isEmpty || trailing == ":" {
                    let candidate = String(line[bodyStart..<closingRange.lowerBound])
                    let cleaned = sanitizeInlineMarkdown(candidate)
                    if !cleaned.isEmpty, !looksLikeJSON(cleaned), cleaned.count <= 90 {
                        return cleaned
                    }
                }
            }
        }

        return nil
    }

    private static func latestNonEmptyParagraph(from lines: ArraySlice<String>) -> String? {
        var collected: [String] = []
        var foundContent = false

        for rawLine in lines.reversed() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                if foundContent { break }
                continue
            }
            // Skip fenced code delimiters
            if trimmed.hasPrefix("```") {
                if foundContent { break }
                continue
            }
            foundContent = true
            collected.append(trimmed)
        }

        guard !collected.isEmpty else { return nil }
        return collected.reversed().joined(separator: " ")
    }

    private static func sanitizeInlineMarkdown(_ text: String) -> String {
        var result = text
        // Strip leading list markers (`- `, `* `, `1. `)
        result = result.replacingOccurrences(
            of: #"^\s*(?:[-*•]|\d+[.)])\s+"#,
            with: "",
            options: .regularExpression
        )
        // Unwrap markdown links `[label](url)` -> `label`
        result = result.replacingOccurrences(
            of: #"\[([^\]]+)\]\([^)]+\)"#,
            with: "$1",
            options: .regularExpression
        )
        // Strip emphasis & inline code delimiters
        result = result
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "`", with: "")
            .replacingOccurrences(of: "*", with: "")
        // Collapse whitespace
        result = result
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return result
    }

    private static func extractLatestClause(from text: String, maxLength: Int) -> String? {
        guard !looksLikeJSON(text) else {
            return nil
        }
        guard text.count > maxLength else {
            return clampSingleLine(text, maxLength: maxLength)
        }

        // Prefer the last complete sentence; only prepend the prior sentence if both fit.
        let sentences = text
            .replacingOccurrences(of: #"([.!?])\s+"#, with: "$1\n", options: .regularExpression)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let lastSentence = sentences.last {
            if lastSentence.count < 24, sentences.count >= 2 {
                let combined = "\(sentences[sentences.count - 2]) \(lastSentence)"
                if combined.count <= maxLength {
                    return clampSingleLine(combined, maxLength: maxLength)
                }
            }
            return clampSingleLine(lastSentence, maxLength: maxLength)
        }

        return clampSingleLine(text, maxLength: maxLength)
    }

    private static func clampSingleLine(_ text: String, maxLength: Int) -> String? {
        let cleaned = text
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !looksLikeJSON(cleaned) else {
            return nil
        }
        guard cleaned.count > maxLength else {
            return cleaned
        }
        let targetLength = max(1, maxLength - 1)
        let prefix = String(cleaned.prefix(targetLength))
        if let lastSpace = prefix.lastIndex(of: " "),
           prefix.distance(from: prefix.startIndex, to: lastSpace) > targetLength / 2
        {
            let trimmedPrefix = String(prefix[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(trimmedPrefix)…"
        }
        return "\(prefix.trimmingCharacters(in: .whitespacesAndNewlines))…"
    }
}

public extension StreamingTurnState {
    /// The latest non-empty reasoning block streamed during this turn, if any.
    var latestReasoningText: String? {
        for segment in segments.reversed() {
            if case .reasoning(let block) = segment {
                let trimmed = block.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return block.text
                }
            }
        }
        return nil
    }

    /// Rolling headline/snippet extracted from the latest reasoning stream.
    var liveReasoningPreview: LiveReasoningPreview? {
        guard let text = latestReasoningText else { return nil }
        return LiveReasoningPreview.extract(from: text)
    }
}
