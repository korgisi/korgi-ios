import Foundation

public enum SyntaxTokenKind: Equatable, Hashable, Sendable {
    case plain
    case keyword
    case type
    case string
    case number
    case comment
    case function
    case property
    case attribute
    case tag
    case punctuation
}

public struct SyntaxToken: Equatable, Hashable, Sendable {
    public let text: String
    public let kind: SyntaxTokenKind

    public init(text: String, kind: SyntaxTokenKind) {
        self.text = text
        self.kind = kind
    }
}

/// Fast, linear-time `O(n)` multi-language tokenizer for syntax highlighting in chat and Studio Canvas.
/// Avoids backtracking regular expressions so live-streaming code blocks highlight smoothly at 60 fps.
public enum SyntaxHighlighter {
    private enum LanguageFamily: Equatable {
        case swift
        case python
        case javascript
        case rust
        case go
        case sql
        case shell
        case json
        case yaml
        case markup
        case css
        case cFamily
    }

    public static func tokenize(code: String, language: String?) -> [SyntaxToken] {
        guard !code.isEmpty else { return [] }
        let family = resolveFamily(language)
        switch family {
        case .markup:
            return tokenizeMarkup(code)
        case .json:
            return tokenizeJSON(code)
        case .yaml:
            return tokenizeYAML(code)
        case .css:
            return tokenizeCSS(code)
        default:
            return tokenizeGeneral(code, family: family)
        }
    }

    public static func canonicalDisplayLanguage(_ raw: String?) -> String {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty
        else {
            return "code"
        }
        return trimmed
    }

    private static func resolveFamily(_ raw: String?) -> LanguageFamily {
        guard let lowered = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !lowered.isEmpty
        else {
            return .cFamily
        }
        switch lowered {
        case "swift":
            return .swift
        case "py", "python", "python3", "starlark":
            return .python
        case "js", "javascript", "mjs", "cjs", "ts", "typescript", "jsx", "tsx":
            return .javascript
        case "rs", "rust":
            return .rust
        case "go", "golang":
            return .go
        case "sql", "postgres", "postgresql", "sqlite", "mysql", "plpgsql":
            return .sql
        case "sh", "bash", "zsh", "shell", "console", "dockerfile", "makefile":
            return .shell
        case "json", "jsonc", "jsonl":
            return .json
        case "yml", "yaml", "toml":
            return .yaml
        case "html", "htm", "xml", "svg", "vue", "astro":
            return .markup
        case "css", "scss", "less":
            return .css
        default:
            return .cFamily
        }
    }

    // MARK: - Language Keyword Sets

    private static let swiftKeywords: Set<String> = [
        "actor", "any", "as", "async", "await", "break", "case", "catch", "class", "continue",
        "default", "defer", "deinit", "do", "else", "enum", "extension", "fallthrough", "false",
        "fileprivate", "final", "for", "func", "guard", "if", "import", "in", "indirect", "init",
        "inout", "internal", "is", "isolated", "lazy", "let", "mutating", "nil", "nonisolated",
        "open", "operator", "override", "package", "private", "protocol", "public", "repeat",
        "required", "rethrows", "return", "self", "Self", "some", "static", "struct", "subscript",
        "super", "switch", "throw", "throws", "true", "try", "typealias", "var", "weak", "where", "while",
    ]

    private static let pythonKeywords: Set<String> = [
        "False", "None", "True", "and", "as", "assert", "async", "await", "break", "case", "class",
        "continue", "def", "del", "elif", "else", "except", "finally", "for", "from", "global",
        "if", "import", "in", "is", "lambda", "match", "nonlocal", "not", "or", "pass", "raise",
        "return", "self", "cls", "try", "type", "while", "with", "yield",
    ]

    private static let jsKeywords: Set<String> = [
        "as", "async", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
        "default", "delete", "do", "else", "enum", "export", "extends", "false", "finally", "for",
        "from", "function", "get", "if", "implements", "import", "in", "instanceof", "interface",
        "keyof", "let", "new", "null", "of", "private", "protected", "public", "readonly", "return",
        "satisfies", "set", "static", "super", "switch", "this", "throw", "true", "try", "type",
        "typeof", "undefined", "var", "void", "while", "yield",
    ]

    private static let rustKeywords: Set<String> = [
        "Self", "as", "async", "await", "break", "const", "continue", "crate", "dyn", "else",
        "enum", "extern", "false", "fn", "for", "if", "impl", "in", "let", "loop", "match", "mod",
        "move", "mut", "pub", "ref", "return", "self", "static", "struct", "super", "trait", "true",
        "type", "unsafe", "use", "where", "while",
    ]

    private static let goKeywords: Set<String> = [
        "break", "case", "chan", "const", "continue", "default", "defer", "else", "fallthrough",
        "false", "for", "func", "go", "goto", "if", "import", "interface", "map", "nil", "package",
        "range", "return", "select", "struct", "switch", "true", "type", "var",
    ]

    private static let sqlKeywords: Set<String> = [
        "add", "all", "alter", "and", "as", "asc", "between", "by", "cascade", "case", "check",
        "coalesce", "column", "constraint", "count", "create", "cross", "current_timestamp",
        "database", "default", "delete", "desc", "distinct", "drop", "else", "end", "exists",
        "false", "foreign", "from", "full", "group", "having", "if", "ilike", "in", "index",
        "inner", "insert", "into", "is", "join", "jsonb", "key", "lateral", "left", "like",
        "limit", "not", "null", "offset", "on", "or", "order", "outer", "primary", "references",
        "returning", "right", "select", "set", "sum", "table", "text", "then", "true", "union",
        "unique", "update", "using", "values", "view", "when", "where", "with",
    ]

    private static let shellKeywords: Set<String> = [
        "case", "cd", "curl", "docker", "do", "done", "echo", "elif", "else", "esac", "exit",
        "export", "false", "fi", "for", "function", "git", "if", "in", "local", "npm", "readonly",
        "return", "set", "shift", "source", "then", "true", "unset", "uv", "while",
    ]

    private static let cFamilyKeywords: Set<String> = [
        "auto", "bool", "break", "case", "catch", "char", "class", "const", "constexpr", "continue",
        "default", "delete", "do", "double", "else", "enum", "explicit", "extern", "false", "final",
        "float", "for", "friend", "goto", "if", "import", "inline", "int", "interface", "let",
        "long", "mut", "namespace", "new", "nil", "null", "nullptr", "override", "package",
        "private", "protected", "public", "return", "short", "signed", "sizeof", "static",
        "struct", "super", "switch", "template", "this", "throw", "true", "try", "typedef",
        "typename", "union", "unsigned", "using", "var", "virtual", "void", "volatile", "while",
    ]

    private static let builtinTypes: Set<String> = [
        "Any", "AnyObject", "Array", "Bool", "Boolean", "Byte", "Character", "Data", "Date",
        "Decimal", "Dictionary", "Double", "Error", "Float", "Int", "Int32", "Int64", "List",
        "Map", "Never", "Number", "Object", "Optional", "Promise", "Record", "Result", "Sendable",
        "Sequence", "Set", "String", "Tuple", "UInt", "UInt8", "URL", "UUID", "View", "Void",
        "bool", "byte", "char", "dict", "f32", "f64", "float", "float32", "float64", "i32", "i64",
        "int", "int32", "int64", "isize", "list", "str", "string", "u8", "u32", "u64", "uint", "usize",
    ]

    // MARK: - General Code Scanner

    private static func tokenizeGeneral(_ code: String, family: LanguageFamily) -> [SyntaxToken] {
        let chars = Array(code)
        let n = chars.count
        var i = 0
        var out = TokenAccumulator()
        var plainStart = -1

        func flushPlain(upTo index: Int) {
            if plainStart >= 0 && plainStart < index {
                appendToken(&out, text: String(chars[plainStart..<index]), kind: .plain)
            }
            plainStart = -1
        }

        let usesHashComments = (family == .python || family == .shell || family == .yaml)
        let usesDashComments = (family == .sql)
        let usesSlashComments = (family != .python && family != .shell)

        while i < n {
            let ch = chars[i]

            // Line comments: //, #, --
            if (usesSlashComments && ch == "/" && i + 1 < n && chars[i + 1] == "/")
                || (usesHashComments && ch == "#")
                || (usesDashComments && ch == "-" && i + 1 < n && chars[i + 1] == "-")
            {
                flushPlain(upTo: i)
                let start = i
                while i < n && chars[i] != "\n" { i += 1 }
                appendToken(&out, text: String(chars[start..<i]), kind: .comment)
                continue
            }

            // Block comments: /* ... */
            if usesSlashComments && ch == "/" && i + 1 < n && chars[i + 1] == "*" {
                flushPlain(upTo: i)
                let start = i
                i += 2
                while i < n {
                    if chars[i] == "*" && i + 1 < n && chars[i + 1] == "/" {
                        i += 2
                        break
                    }
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .comment)
                continue
            }

            // Triple-quoted strings: """ or '''
            if (ch == "\"" || ch == "'") && i + 2 < n && chars[i + 1] == ch && chars[i + 2] == ch {
                flushPlain(upTo: i)
                let quote = ch
                let start = i
                i += 3
                while i < n {
                    if chars[i] == "\\" {
                        i = min(n, i + 2)
                        continue
                    }
                    if i + 2 < n && chars[i] == quote && chars[i + 1] == quote && chars[i + 2] == quote {
                        i += 3
                        break
                    }
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .string)
                continue
            }

            // Single/double/backtick strings
            if ch == "\"" || ch == "'" || (ch == "`" && (family == .javascript || family == .go || family == .shell || family == .sql)) {
                // Skip Rust lifetime annotations like 'a or 'static
                if family == .rust && ch == "'" && i + 1 < n && isIdentStart(chars[i + 1]) {
                    if i + 2 >= n || chars[i + 2] != "'" {
                        flushPlain(upTo: i)
                        let start = i
                        i += 1
                        while i < n && isIdentContinue(chars[i]) { i += 1 }
                        appendToken(&out, text: String(chars[start..<i]), kind: .attribute)
                        continue
                    }
                }
                flushPlain(upTo: i)
                let quote = ch
                let allowMultiline = (quote == "`")
                let start = i
                i += 1
                while i < n {
                    let c = chars[i]
                    if c == "\\" {
                        i = min(n, i + 2)
                        continue
                    }
                    if c == quote {
                        i += 1
                        break
                    }
                    if c == "\n" && !allowMultiline {
                        break
                    }
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .string)
                continue
            }

            // Attributes / Decorators / Shell variables: @MainActor, @dataclass, #[derive], $VAR
            if (ch == "@" && i + 1 < n && isIdentStart(chars[i + 1]))
                || (family == .rust && ch == "#" && i + 1 < n && chars[i + 1] == "[")
                || (family == .shell && ch == "$" && i + 1 < n && (isIdentStart(chars[i + 1]) || chars[i + 1] == "{"))
            {
                flushPlain(upTo: i)
                let start = i
                if ch == "#" && i + 1 < n && chars[i + 1] == "[" {
                    i += 2
                    while i < n && chars[i] != "]" && chars[i] != "\n" { i += 1 }
                    if i < n && chars[i] == "]" { i += 1 }
                } else if ch == "$" && i + 1 < n && chars[i + 1] == "{" {
                    i += 2
                    while i < n && chars[i] != "}" && chars[i] != "\n" { i += 1 }
                    if i < n && chars[i] == "}" { i += 1 }
                } else {
                    i += 1
                    while i < n && (isIdentContinue(chars[i]) || chars[i] == ".") { i += 1 }
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .attribute)
                continue
            }

            // Numbers (hex, binary, float, int)
            if ch.isNumber && (i == 0 || !isIdentContinue(chars[i - 1])) {
                flushPlain(upTo: i)
                let start = i
                if ch == "0" && i + 1 < n && (chars[i + 1] == "x" || chars[i + 1] == "X" || chars[i + 1] == "b" || chars[i + 1] == "B" || chars[i + 1] == "o" || chars[i + 1] == "O") {
                    i += 2
                    while i < n && (chars[i].isHexDigit || chars[i] == "_") { i += 1 }
                } else {
                    while i < n && (chars[i].isNumber || chars[i] == "_") { i += 1 }
                    if i + 1 < n && chars[i] == "." && chars[i + 1].isNumber {
                        i += 1
                        while i < n && (chars[i].isNumber || chars[i] == "_") { i += 1 }
                    }
                    if i < n && (chars[i] == "e" || chars[i] == "E") {
                        i += 1
                        if i < n && (chars[i] == "+" || chars[i] == "-") { i += 1 }
                        while i < n && chars[i].isNumber { i += 1 }
                    }
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .number)
                continue
            }

            // Identifiers, Keywords, Types, Functions, Properties
            if isIdentStart(ch) {
                flushPlain(upTo: i)
                let start = i
                let precededByDot = start > 0 && chars[start - 1] == "."
                i += 1
                while i < n && isIdentContinue(chars[i]) { i += 1 }
                let word = String(chars[start..<i])

                var lookahead = i
                while lookahead < n && (chars[lookahead] == " " || chars[lookahead] == "\t") {
                    lookahead += 1
                }
                let followedByParen = lookahead < n && chars[lookahead] == "("

                let kind = classifyWord(
                    word,
                    family: family,
                    precededByDot: precededByDot,
                    followedByParen: followedByParen
                )
                appendToken(&out, text: word, kind: kind)
                continue
            }

            // Operators & Punctuation
            if "{}[]().,:;+-*/%=<>!&|?~^".contains(ch) {
                flushPlain(upTo: i)
                appendToken(&out, text: String(ch), kind: .punctuation)
                i += 1
                continue
            }

            if plainStart < 0 {
                plainStart = i
            }
            i += 1
        }

        flushPlain(upTo: n)
        return out.finish()
    }

    private static func classifyWord(
        _ word: String,
        family: LanguageFamily,
        precededByDot: Bool,
        followedByParen: Bool
    ) -> SyntaxTokenKind {
        let lookup = family == .sql ? word.lowercased() : word
        let isKeyword: Bool = {
            switch family {
            case .swift: return swiftKeywords.contains(lookup)
            case .python: return pythonKeywords.contains(lookup)
            case .javascript: return jsKeywords.contains(lookup)
            case .rust: return rustKeywords.contains(lookup)
            case .go: return goKeywords.contains(lookup)
            case .sql: return sqlKeywords.contains(lookup)
            case .shell: return shellKeywords.contains(lookup)
            default: return cFamilyKeywords.contains(lookup)
            }
        }()

        if !precededByDot && isKeyword {
            return .keyword
        }
        if builtinTypes.contains(word) {
            return .type
        }
        if let first = word.first, first.isUppercase, word.contains(where: \.isLowercase) {
            return .type
        }
        if followedByParen {
            return .function
        }
        if precededByDot {
            return .property
        }
        return .plain
    }

    // MARK: - JSON Scanner

    private static func tokenizeJSON(_ code: String) -> [SyntaxToken] {
        let chars = Array(code)
        let n = chars.count
        var i = 0
        var out = TokenAccumulator()

        while i < n {
            let ch = chars[i]
            if ch == "/" && i + 1 < n && chars[i + 1] == "/" {
                let start = i
                while i < n && chars[i] != "\n" { i += 1 }
                appendToken(&out, text: String(chars[start..<i]), kind: .comment)
                continue
            }
            if ch == "\"" {
                let start = i
                i += 1
                while i < n {
                    if chars[i] == "\\" {
                        i = min(n, i + 2)
                        continue
                    }
                    if chars[i] == "\"" {
                        i += 1
                        break
                    }
                    if chars[i] == "\n" { break }
                    i += 1
                }
                var lookahead = i
                while lookahead < n && (chars[lookahead] == " " || chars[lookahead] == "\t") {
                    lookahead += 1
                }
                let isKey = lookahead < n && chars[lookahead] == ":"
                appendToken(&out, text: String(chars[start..<i]), kind: isKey ? .property : .string)
                continue
            }
            if ch.isNumber || (ch == "-" && i + 1 < n && chars[i + 1].isNumber) {
                let start = i
                if ch == "-" { i += 1 }
                while i < n && (chars[i].isNumber || chars[i] == "." || chars[i] == "e" || chars[i] == "E" || chars[i] == "+" || chars[i] == "-") {
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .number)
                continue
            }
            if ch.isLetter {
                let start = i
                while i < n && chars[i].isLetter { i += 1 }
                let word = String(chars[start..<i])
                let kind: SyntaxTokenKind = (word == "true" || word == "false" || word == "null") ? .keyword : .plain
                appendToken(&out, text: word, kind: kind)
                continue
            }
            if "{}[],:".contains(ch) {
                appendToken(&out, text: String(ch), kind: .punctuation)
                i += 1
                continue
            }
            let start = i
            while i < n && chars[i] != "\"" && chars[i] != "/" && !"{}[],:".contains(chars[i]) && !chars[i].isNumber && !chars[i].isLetter && chars[i] != "-" {
                i += 1
            }
            appendToken(&out, text: String(chars[start..<max(start + 1, i)]), kind: .plain)
            if i == start { i += 1 }
        }
        return out.finish()
    }

    // MARK: - YAML Scanner

    private static func tokenizeYAML(_ code: String) -> [SyntaxToken] {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var out = TokenAccumulator()
        for (lineIdx, line) in lines.enumerated() {
            if lineIdx > 0 {
                appendToken(&out, text: "\n", kind: .plain)
            }
            let chars = Array(line)
            let n = chars.count
            var i = 0
            while i < n && (chars[i] == " " || chars[i] == "\t" || chars[i] == "-") {
                if chars[i] == "-" {
                    appendToken(&out, text: "-", kind: .punctuation)
                } else {
                    appendToken(&out, text: String(chars[i]), kind: .plain)
                }
                i += 1
            }
            if i < n && chars[i] == "#" {
                appendToken(&out, text: String(chars[i..<n]), kind: .comment)
                continue
            }
            if let colonOffset = chars[i..<n].firstIndex(of: ":") {
                let keyText = String(chars[i..<colonOffset])
                if !keyText.isEmpty && !keyText.contains("\"") && !keyText.contains("'") {
                    appendToken(&out, text: keyText, kind: .property)
                    appendToken(&out, text: ":", kind: .punctuation)
                    i = colonOffset + 1
                }
            }
            if i < n {
                let rest = String(chars[i..<n])
                for token in tokenizeGeneral(rest, family: .python) {
                    appendToken(&out, text: token.text, kind: token.kind)
                }
            }
        }
        return out.finish()
    }

    // MARK: - HTML / XML / SVG Scanner

    private static func tokenizeMarkup(_ code: String) -> [SyntaxToken] {
        let chars = Array(code)
        let n = chars.count
        var i = 0
        var out = TokenAccumulator()

        while i < n {
            if chars[i] == "<" {
                if i + 3 < n && chars[i + 1] == "!" && chars[i + 2] == "-" && chars[i + 3] == "-" {
                    let start = i
                    i += 4
                    while i < n {
                        if i + 2 < n && chars[i] == "-" && chars[i + 1] == "-" && chars[i + 2] == ">" {
                            i += 3
                            break
                        }
                        i += 1
                    }
                    appendToken(&out, text: String(chars[start..<i]), kind: .comment)
                    continue
                }

                appendToken(&out, text: "<", kind: .punctuation)
                i += 1
                if i < n && (chars[i] == "/" || chars[i] == "!" || chars[i] == "?") {
                    appendToken(&out, text: String(chars[i]), kind: .punctuation)
                    i += 1
                }
                let tagStart = i
                while i < n && (isIdentContinue(chars[i]) || chars[i] == "-" || chars[i] == ":") {
                    i += 1
                }
                if i > tagStart {
                    appendToken(&out, text: String(chars[tagStart..<i]), kind: .tag)
                }

                while i < n && chars[i] != ">" {
                    let c = chars[i]
                    if c == "\"" || c == "'" {
                        let q = c
                        let sStart = i
                        i += 1
                        while i < n && chars[i] != q {
                            if chars[i] == "\\" { i = min(n, i + 2); continue }
                            i += 1
                        }
                        if i < n { i += 1 }
                        appendToken(&out, text: String(chars[sStart..<i]), kind: .string)
                    } else if isIdentStart(c) {
                        let aStart = i
                        i += 1
                        while i < n && (isIdentContinue(chars[i]) || chars[i] == "-" || chars[i] == ":") {
                            i += 1
                        }
                        appendToken(&out, text: String(chars[aStart..<i]), kind: .attribute)
                    } else if c == "=" || c == "/" {
                        appendToken(&out, text: String(c), kind: .punctuation)
                        i += 1
                    } else {
                        appendToken(&out, text: String(c), kind: .plain)
                        i += 1
                    }
                }
                if i < n && chars[i] == ">" {
                    appendToken(&out, text: ">", kind: .punctuation)
                    i += 1
                }
                continue
            }

            let textStart = i
            while i < n && chars[i] != "<" {
                i += 1
            }
            appendToken(&out, text: String(chars[textStart..<i]), kind: .plain)
        }
        return out.finish()
    }

    // MARK: - CSS Scanner

    private static func tokenizeCSS(_ code: String) -> [SyntaxToken] {
        let chars = Array(code)
        let n = chars.count
        var i = 0
        var out = TokenAccumulator()
        var depth = 0

        while i < n {
            let ch = chars[i]
            if ch == "/" && i + 1 < n && chars[i + 1] == "*" {
                let start = i
                i += 2
                while i < n {
                    if chars[i] == "*" && i + 1 < n && chars[i + 1] == "/" { i += 2; break }
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .comment)
                continue
            }
            if ch == "{" {
                depth += 1
                appendToken(&out, text: "{", kind: .punctuation)
                i += 1
                continue
            }
            if ch == "}" {
                depth = max(0, depth - 1)
                appendToken(&out, text: "}", kind: .punctuation)
                i += 1
                continue
            }
            if ch == "\"" || ch == "'" {
                let q = ch
                let start = i
                i += 1
                while i < n && chars[i] != q && chars[i] != "\n" {
                    if chars[i] == "\\" { i = min(n, i + 2); continue }
                    i += 1
                }
                if i < n && chars[i] == q { i += 1 }
                appendToken(&out, text: String(chars[start..<i]), kind: .string)
                continue
            }
            if ch == "#" && i + 1 < n && chars[i + 1].isHexDigit && depth > 0 {
                let start = i
                i += 1
                while i < n && chars[i].isHexDigit { i += 1 }
                appendToken(&out, text: String(chars[start..<i]), kind: .number)
                continue
            }
            if ch.isNumber {
                let start = i
                while i < n && (chars[i].isNumber || chars[i] == "." || chars[i] == "%" || chars[i].isLetter) {
                    i += 1
                }
                appendToken(&out, text: String(chars[start..<i]), kind: .number)
                continue
            }
            if isIdentStart(ch) || ch == "-" || ch == "." || ch == "@" {
                let start = i
                i += 1
                while i < n && (isIdentContinue(chars[i]) || chars[i] == "-") { i += 1 }
                let text = String(chars[start..<i])
                if text.hasPrefix("@") {
                    appendToken(&out, text: text, kind: .keyword)
                } else if depth == 0 {
                    appendToken(&out, text: text, kind: .tag)
                } else {
                    var look = i
                    while look < n && chars[look] == " " { look += 1 }
                    let isProp = look < n && chars[look] == ":"
                    appendToken(&out, text: text, kind: isProp ? .property : .plain)
                }
                continue
            }
            if ":;,()".contains(ch) {
                appendToken(&out, text: String(ch), kind: .punctuation)
                i += 1
                continue
            }
            appendToken(&out, text: String(ch), kind: .plain)
            i += 1
        }
        return out.finish()
    }

    // MARK: - Helpers

    private struct TokenAccumulator {
        private var tokens: [SyntaxToken] = []
        private var currentKind: SyntaxTokenKind?
        private var currentBuffer: String = ""

        mutating func append(text: String, kind: SyntaxTokenKind) {
            guard !text.isEmpty else { return }
            if currentKind == kind {
                currentBuffer.append(contentsOf: text)
            } else {
                flush()
                currentKind = kind
                currentBuffer = text
            }
        }

        private mutating func flush() {
            if let kind = currentKind, !currentBuffer.isEmpty {
                tokens.append(SyntaxToken(text: currentBuffer, kind: kind))
            }
            currentKind = nil
            currentBuffer.removeAll(keepingCapacity: true)
        }

        mutating func finish() -> [SyntaxToken] {
            flush()
            return tokens
        }
    }

    private static func isIdentStart(_ c: Character) -> Bool {
        c.isLetter || c == "_"
    }

    private static func isIdentContinue(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "_"
    }

    private static func appendToken(_ acc: inout TokenAccumulator, text: String, kind: SyntaxTokenKind) {
        acc.append(text: text, kind: kind)
    }
}
