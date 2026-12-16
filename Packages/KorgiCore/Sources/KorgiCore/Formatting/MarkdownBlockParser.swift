import Foundation

public enum MarkdownBlock: Equatable, Hashable, Sendable {
    case heading(level: Int, text: String)
    case paragraph(String)
    case codeBlock(language: String?, code: String, isComplete: Bool)
    case blockquote(String)
    case bulletList([String])
    case orderedList([String])
    case table(headers: [String], rows: [[String]])
    case thematicBreak
}

/// Lightweight native Markdown block parser for assistant messages.
/// Handles incomplete streaming fences gracefully without throwing or flickering.
public enum MarkdownBlockParser {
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

            // Heading (# ... ######)
            if let heading = parseHeading(trimmed) {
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

            // Unordered list
            if isBulletItem(trimmed) {
                var items: [String] = []
                while index < lines.count {
                    let itemTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    guard let content = stripBulletPrefix(itemTrimmed) else { break }
                    items.append(content)
                    index += 1
                }
                blocks.append(.bulletList(items))
                continue
            }

            // Ordered list
            if stripOrderedPrefix(trimmed) != nil {
                var items: [String] = []
                while index < lines.count {
                    let itemTrimmed = lines[index].trimmingCharacters(in: .whitespaces)
                    guard let content = stripOrderedPrefix(itemTrimmed) else { break }
                    items.append(content)
                    index += 1
                }
                blocks.append(.orderedList(items))
                continue
            }

            // Paragraph (collect until blank line or next block opener)
            var paragraphLines: [String] = [line]
            index += 1
            while index < lines.count {
                let nextLine = lines[index]
                let nextTrimmed = nextLine.trimmingCharacters(in: .whitespaces)
                if nextTrimmed.isEmpty
                    || nextTrimmed.hasPrefix("```")
                    || nextTrimmed.hasPrefix("~~~")
                    || parseHeading(nextTrimmed) != nil
                    || isThematicBreak(nextTrimmed)
                    || nextTrimmed.hasPrefix(">")
                    || isBulletItem(nextTrimmed)
                    || stripOrderedPrefix(nextTrimmed) != nil
                    || (index + 1 < lines.count && nextLine.contains("|") && isTableSeparator(lines[index + 1]))
                {
                    break
                }
                paragraphLines.append(nextLine)
                index += 1
            }
            blocks.append(.paragraph(paragraphLines.joined(separator: "\n")))
        }

        return blocks
    }

    private static func parseHeading(_ trimmed: String) -> MarkdownBlock? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = trimmed.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        let text = rest.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        return .heading(level: hashes, text: text)
    }

    private static func isThematicBreak(_ trimmed: String) -> Bool {
        let stripped = trimmed.replacingOccurrences(of: " ", with: "")
        guard stripped.count >= 3 else { return false }
        let chars = Set(stripped)
        return chars.count == 1 && (chars.contains("-") || chars.contains("*") || chars.contains("_"))
    }

    private static func isBulletItem(_ trimmed: String) -> Bool {
        stripBulletPrefix(trimmed) != nil
    }

    private static func stripBulletPrefix(_ trimmed: String) -> String? {
        guard let first = trimmed.first, first == "-" || first == "*" || first == "+" else {
            return nil
        }
        let rest = trimmed.dropFirst()
        guard rest.first == " " else { return nil }
        return String(rest.dropFirst())
    }

    private static func stripOrderedPrefix(_ trimmed: String) -> String? {
        let digits = trimmed.prefix(while: { $0.isNumber })
        guard !digits.isEmpty else { return nil }
        let afterDigits = trimmed.dropFirst(digits.count)
        guard afterDigits.hasPrefix(". ") || afterDigits.hasPrefix(") ") else { return nil }
        return String(afterDigits.dropFirst(2))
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
        if trimmed.hasSuffix("|") { trimmed.removeLast() }
        return trimmed.split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }
}
