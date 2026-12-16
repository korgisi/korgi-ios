import Foundation

public enum MarkdownListMarker: Equatable, Hashable, Sendable {
    case bullet
    case ordered(Int)
    case task(isChecked: Bool)
}

public struct MarkdownListItem: Equatable, Hashable, Sendable {
    public let marker: MarkdownListMarker
    public let indentLevel: Int
    public let text: String

    public init(marker: MarkdownListMarker, indentLevel: Int = 0, text: String) {
        self.marker = marker
        self.indentLevel = max(0, min(4, indentLevel))
        self.text = text
    }
}

public enum MarkdownBlock: Equatable, Hashable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String?, code: String, isComplete: Bool)
    case blockquote(String)
    case list([MarkdownListItem])
    case table(headers: [String], rows: [[String]])
    case thematicBreak
}

/// Lightweight native Markdown block parser for assistant messages.
/// Handles nested/mixed lists, loose lists, task items, escaped table pipes,
/// and incomplete streaming fences gracefully without throwing or flickering.
public enum MarkdownBlockParser {
    private struct RawListMatch {
        let leadingSpaces: Int
        let contentColumn: Int
        let rawMarkerKind: RawMarkerKind
        let text: String
    }

    private enum RawMarkerKind {
        case bullet
        case ordered(Int)
        case task(Bool)

        var isOrdered: Bool {
            if case .ordered = self { return true }
            return false
        }
    }

    public static func parse(_ source: String) -> [MarkdownBlock] {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)

        var blocks: [MarkdownBlock] = []
        var index = 0

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                index += 1
                continue
            }

            // Fenced code block (``` or ~~~)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let fenceChar = trimmed.first!
                let fenceLen = trimmed.prefix(while: { $0 == fenceChar }).count
                let langRaw = trimmed.dropFirst(fenceLen).trimmingCharacters(in: .whitespaces)
                let language = langRaw.isEmpty ? nil : langRaw
                index += 1

                var codeLines: [String] = []
                var closed = false
                while index < lines.count {
                    let candidate = lines[index].trimmingCharacters(in: .whitespaces)
                    if candidate.prefix(while: { $0 == fenceChar }).count >= fenceLen,
                       candidate.drop(while: { $0 == fenceChar }).trimmingCharacters(in: .whitespaces).isEmpty
                    {
                        closed = true
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(.codeBlock(language: language, code: codeLines.joined(separator: "\n"), isComplete: closed))
                continue
            }

            let leadingTrimmed = String(line.drop(while: { $0 == " " || $0 == "\t" }))

            // ATX Heading (# ... ######)
            if let heading = parseHeading(leadingTrimmed) {
                blocks.append(heading)
                index += 1
                continue
            }

            // Horizontal rule
            if isThematicBreak(trimmed) {
                blocks.append(.thematicBreak)
                index += 1
                continue
            }

            // Table (header line + separator line)
            if index + 1 < lines.count,
               line.contains("|"),
               isTableSeparator(lines[index + 1])
            {
                let headers = splitTableRow(line)
                index += 2
                var rows: [[String]] = []
                while index < lines.count {
                    let rowLine = lines[index]
                    let rowTrimmed = rowLine.trimmingCharacters(in: .whitespaces)
                    if rowTrimmed.isEmpty || !rowLine.contains("|") {
                        break
                    }
                    rows.append(splitTableRow(rowLine))
                    index += 1
                }
                blocks.append(.table(headers: headers, rows: rows))
                continue
            }

            // Blockquote
            if trimmed.hasPrefix(">") {
                var quoteLines: [String] = []
                while index < lines.count {
                    let qTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    guard qTrimmed.hasPrefix(">") else { break }
                    var content = String(qTrimmed.dropFirst())
                    if content.hasPrefix(" ") { content.removeFirst() }
                    quoteLines.append(content)
                    index += 1
                }
                blocks.append(.blockquote(quoteLines.joined(separator: "\n")))
                continue
            }

            // List (unordered, ordered, task, nested, and loose)
            if matchListLine(line) != nil {
                let (items, nextIndex) = parseList(lines: lines, startIndex: index)
                blocks.append(.list(items))
                index = nextIndex
                continue
            }

            // Paragraph (collect until blank line, Setext H1 underline, or next block opener)
            var paragraphLines: [String] = [trimmed]
            index += 1
            var promotedToSetextH1 = false
            while index < lines.count {
                let nextLine = lines[index]
                let nextLeadingTrimmed = String(nextLine.drop(while: { $0 == " " || $0 == "\t" }))
                let nextTrimmed = nextLeadingTrimmed.trimmingCharacters(in: .whitespaces)
                if isSetextH1Underline(nextTrimmed) {
                    blocks.append(.heading(level: 1, text: paragraphLines.joined(separator: "\n")))
                    index += 1
                    promotedToSetextH1 = true
                    break
                }
                if nextTrimmed.isEmpty
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed.hasPrefix("~~~")
                    || parseHeading(nextLeadingTrimmed) != nil
                    || isThematicBreak(nextTrimmed)
                    || nextTrimmed.hasPrefix(">")
                    || matchListLine(nextLine) != nil
                    || (index + 1 < lines.count && nextLine.contains("|") && isTableSeparator(lines[index + 1]))
                {
                    break
                }
                paragraphLines.append(nextTrimmed)
                index += 1
            }
            if !promotedToSetextH1 {
                blocks.append(.paragraph(paragraphLines.joined(separator: "\n")))
            }
        }

        return blocks
    }

    // MARK: - Lists

    private static func parseList(lines: [String], startIndex: Int) -> ([MarkdownListItem], Int) {
        struct MutableItem {
            let marker: MarkdownListMarker
            let indentLevel: Int
            let contentColumn: Int
            var lines: [String]
        }

        var built: [MutableItem] = []
        var indentColumns: [Int] = []
        var rootIsOrdered: Bool?
        var nextOrderedByLevel: [Int: Int] = [:]
        var index = startIndex

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.isEmpty {
                // Loose list lookahead: stay in the same list if the next non-blank line
                // (after at most one blank-line gap) continues the same list or a nested sub-list.
                var lookahead = index + 1
                while lookahead < lines.count && lines[lookahead].trimmingCharacters(in: .whitespaces).isEmpty {
                    lookahead += 1
                }
                if lookahead - index == 1,
                   lookahead < lines.count,
                   let nextMatch = matchListLine(lines[lookahead])
                {
                    let isRootLevel = indentColumns.isEmpty || nextMatch.leadingSpaces < indentColumns[0] + 2
                    if !isRootLevel || rootIsOrdered == nil || nextMatch.rawMarkerKind.isOrdered == rootIsOrdered {
                        index = lookahead
                        continue
                    }
                }
                break
            }

            let leadingTrimmed = String(line.drop(while: { $0 == " " || $0 == "\t" }))
            if trimmed.hasPrefix("```")
                || trimmed.hasPrefix("~~~")
                || parseHeading(leadingTrimmed) != nil
                || isThematicBreak(trimmed)
                || trimmed.hasPrefix(">")
                || (index + 1 < lines.count && line.contains("|") && isTableSeparator(lines[index + 1]))
            {
                break
            }

            if let match = matchListLine(line) {
                if let expectedRootOrdered = rootIsOrdered,
                   !indentColumns.isEmpty,
                   match.leadingSpaces < indentColumns[0] + 2,
                   match.rawMarkerKind.isOrdered != expectedRootOrdered
                {
                    break
                }
                if indentColumns.isEmpty {
                    indentColumns = [match.leadingSpaces]
                    rootIsOrdered = match.rawMarkerKind.isOrdered
                } else if match.leadingSpaces >= indentColumns[indentColumns.count - 1] + 2 {
                    indentColumns.append(match.leadingSpaces)
                } else if match.leadingSpaces < indentColumns[indentColumns.count - 1] {
                    while indentColumns.count > 1 && match.leadingSpaces < indentColumns[indentColumns.count - 1] {
                        let removedLevel = indentColumns.count - 1
                        nextOrderedByLevel.removeValue(forKey: removedLevel)
                        indentColumns.removeLast()
                    }
                    if match.leadingSpaces >= indentColumns[indentColumns.count - 1] + 2 {
                        indentColumns.append(match.leadingSpaces)
                    }
                }

                let logicalLevel = indentColumns.count - 1
                let displayLevel = min(4, logicalLevel)
                let marker: MarkdownListMarker
                switch match.rawMarkerKind {
                case .bullet:
                    marker = .bullet
                case .task(let checked):
                    marker = .task(isChecked: checked)
                case .ordered(let rawNumber):
                    let resolvedNumber: Int
                    if let expected = nextOrderedByLevel[logicalLevel] {
                        // Support both lazy `1. / 1. / 1.` Markdown and explicit `2. / 3.` numbering.
                        resolvedNumber = (rawNumber == 1 && expected > 1) ? expected : rawNumber
                    } else {
                        resolvedNumber = rawNumber
                    }
                    nextOrderedByLevel[logicalLevel] = resolvedNumber + 1
                    marker = .ordered(resolvedNumber)
                }

                built.append(
                    MutableItem(
                        marker: marker,
                        indentLevel: displayLevel,
                        contentColumn: match.contentColumn,
                        lines: [match.text]
                    )
                )
                index += 1
                continue
            }

            // Indented continuation line belonging to the current list item
            let leading = leadingSpaceCount(line)
            if !built.isEmpty, leading >= max(2, built[built.count - 1].contentColumn) {
                built[built.count - 1].lines.append(trimmed)
                index += 1
                continue
            }

            break
        }

        let items = built.map { item in
            MarkdownListItem(
                marker: item.marker,
                indentLevel: item.indentLevel,
                text: item.lines.joined(separator: "\n")
            )
        }
        return (items, index)
    }

    private static func leadingSpaceCount(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " {
                count += 1
            } else if ch == "\t" {
                count += 4
            } else {
                break
            }
        }
        return count
    }

    private static func matchListLine(_ line: String) -> RawListMatch? {
        let leading = leadingSpaceCount(line)
        let afterLeading = line.drop(while: { $0 == " " || $0 == "\t" })
        let trimmed = afterLeading.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }

        // Avoid mistaking thematic breaks (`* * *`, `- - -`) for bullets.
        if isThematicBreak(trimmed) {
            return nil
        }

        if let first = afterLeading.first, first == "-" || first == "*" || first == "+" {
            let rest = afterLeading.dropFirst()
            if rest.first == " " || rest.first == "\t" {
                let body = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
                if let (checked, taskText) = parseTaskPrefix(body) {
                    return RawListMatch(
                        leadingSpaces: leading,
                        contentColumn: leading + 2,
                        rawMarkerKind: .task(checked),
                        text: taskText
                    )
                }
                return RawListMatch(
                    leadingSpaces: leading,
                    contentColumn: leading + 2,
                    rawMarkerKind: .bullet,
                    text: body
                )
            }
        }

        let digits = afterLeading.prefix(while: { $0.isNumber })
        if !digits.isEmpty, digits.count <= 9, let num = Int(digits) {
            let afterDigits = afterLeading.dropFirst(digits.count)
            if afterDigits.hasPrefix(". ") || afterDigits.hasPrefix(") ")
                || afterDigits.hasPrefix(".\t") || afterDigits.hasPrefix(")\t")
            {
                let body = String(afterDigits.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                return RawListMatch(
                    leadingSpaces: leading,
                    contentColumn: leading + digits.count + 2,
                    rawMarkerKind: .ordered(num),
                    text: body
                )
            }
        }

        return nil
    }

    private static func parseTaskPrefix(_ body: String) -> (Bool, String)? {
        if body.hasPrefix("[ ] ") {
            return (false, String(body.dropFirst(4)))
        }
        if body.hasPrefix("[x] ") || body.hasPrefix("[X] ") {
            return (true, String(body.dropFirst(4)))
        }
        if body == "[ ]" {
            return (false, "")
        }
        if body == "[x]" || body == "[X]" {
            return (true, "")
        }
        return nil
    }

    // MARK: - Headings, Breaks & Tables

    private static func parseHeading(_ leadingTrimmed: String) -> MarkdownBlock? {
        let hashes = leadingTrimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = leadingTrimmed.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // Strip optional CommonMark closing `#` sequence when preceded by whitespace.
        if text.hasSuffix("#") {
            var candidate = text
            while candidate.last == "#" {
                candidate.removeLast()
            }
            if candidate.isEmpty || candidate.last == " " || candidate.last == "\t" {
                text = candidate.trimmingCharacters(in: .whitespaces)
            }
        }
        return .heading(level: hashes, text: text)
    }

    private static func isSetextH1Underline(_ trimmed: String) -> Bool {
        guard trimmed.count >= 3 else { return false }
        return trimmed.allSatisfy { $0 == "=" }
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        let chars = Set(stripped)
        return chars.count == 1 && (chars.contains("-") || chars.contains("*") || chars.contains("_"))
    }

    private static func isTableSeparator(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|"), trimmed.contains("-") else { return false }
        let cells = splitTableRow(trimmed)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { cell in
            let cleaned = cell.trimmingCharacters(in: .whitespaces)
            guard !cleaned.isEmpty else { return false }
            let core = cleaned.trimmingCharacters(in: CharacterSet(charactersIn: ":"))
            return core.count >= 1 && core.allSatisfy { $0 == "-" }
        }
    }

    private static func splitTableRow(_ line: String) -> [String] {
        var trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") { trimmed.removeFirst() }
        if trimmed.hasSuffix("|") {
            let beforePipe = trimmed.dropLast()
            var trailingBackslashes = 0
            for ch in beforePipe.reversed() {
                if ch == "\\" {
                    trailingBackslashes += 1
                } else {
                    break
                }
            }
            if trailingBackslashes.isMultiple(of: 2) {
                trimmed.removeLast()
            }
        }

        var cells: [String] = []
        var current = ""
        var iterator = trimmed.makeIterator()
        while let ch = iterator.next() {
            if ch == "\\" {
                if let next = iterator.next() {
                    if next == "|" || next == "\\" {
                        current.append(next)
                    } else {
                        current.append("\\")
                        current.append(next)
                    }
                } else {
                    current.append("\\")
                }
            } else if ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }
}
