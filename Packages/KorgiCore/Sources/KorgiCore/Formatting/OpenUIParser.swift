import Foundation

public struct OpenUIParseError: Error, Equatable, Sendable, LocalizedError {
    public let message: String
    public let line: Int?
    public let isHardLimit: Bool

    public init(_ message: String, line: Int? = nil, isHardLimit: Bool = false) {
        self.message = message
        self.line = line
        self.isHardLimit = isHardLimit
    }

    public var errorDescription: String? {
        if let line {
            return "Line \(line): \(message)"
        }
        return message
    }
}

public enum OpenUITone: String, Equatable, Hashable, Sendable {
    case neutral
    case info
    case tip
    case success
    case warning
    case danger
    case accent

    public static func resolve(_ raw: String?) -> OpenUITone {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .neutral
        }
        switch normalized {
        case "info", "blue": return .info
        case "tip", "hint": return .tip
        case "success", "green", "ok", "positive": return .success
        case "warning", "warn", "orange", "amber": return .warning
        case "danger", "error", "destructive", "red", "negative": return .danger
        case "accent", "primary", "coral": return .accent
        default: return .neutral
        }
    }
}

public enum OpenUITextStyle: String, Equatable, Hashable, Sendable {
    case body
    case lead
    case muted
    case caption
    case heading
    case code

    public static func resolve(_ raw: String?) -> OpenUITextStyle {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .body
        }
        switch normalized {
        case "lead", "subtitle": return .lead
        case "muted", "secondary": return .muted
        case "caption", "small", "footnote": return .caption
        case "heading", "title", "h3": return .heading
        case "code", "mono", "monospace": return .code
        default: return .body
        }
    }
}

public enum OpenUITrend: String, Equatable, Hashable, Sendable {
    case up
    case down
    case neutral

    public static func resolve(_ raw: String?, delta: String?) -> OpenUITrend {
        if let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            switch normalized {
            case "up", "positive", "increase": return .up
            case "down", "negative", "decrease": return .down
            case "neutral", "flat": return .neutral
            default: break
            }
        }
        if let trimmed = delta?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if trimmed.hasPrefix("+") { return .up }
            if trimmed.hasPrefix("-") { return .down }
        }
        return .neutral
    }
}

public enum OpenUIStepStatus: String, Equatable, Hashable, Sendable {
    case done
    case current
    case pending

    public static func resolve(_ raw: String?) -> OpenUIStepStatus {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .pending
        }
        switch normalized {
        case "done", "completed", "complete", "success": return .done
        case "current", "active", "in_progress", "in-progress", "running": return .current
        default: return .pending
        }
    }
}

public enum OpenUIDateMode: String, Equatable, Hashable, Sendable {
    case date
    case time
    case datetime

    public static func resolve(_ raw: String?) -> OpenUIDateMode {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .date
        }
        switch normalized {
        case "time": return .time
        case "datetime", "date_time", "date-time": return .datetime
        default: return .date
        }
    }
}

public enum OpenUIButtonTone: String, Equatable, Hashable, Sendable {
    case primary
    case secondary
    case destructive

    public static func resolve(_ raw: String?) -> OpenUIButtonTone {
        guard let normalized = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return .primary
        }
        switch normalized {
        case "secondary", "neutral", "outline": return .secondary
        case "destructive", "danger", "red": return .destructive
        default: return .primary
        }
    }
}

public struct OpenUITabItem: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(index):\(label)" }
    public let index: Int
    public let label: String
    public let content: OpenUIElement

    public init(index: Int, label: String, content: OpenUIElement) {
        self.index = index
        self.label = label
        self.content = content
    }
}

public struct OpenUIKeyValuePair: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(index):\(key)" }
    public let index: Int
    public let key: String
    public let value: String

    public init(index: Int, key: String, value: String) {
        self.index = index
        self.key = key
        self.value = value
    }
}

public struct OpenUIStepItem: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(index):\(title)" }
    public let index: Int
    public let title: String
    public let description: String?
    public let status: OpenUIStepStatus

    public init(index: Int, title: String, description: String? = nil, status: OpenUIStepStatus = .pending) {
        self.index = index
        self.title = title
        self.description = description
        self.status = status
    }
}

public struct OpenUIChartPoint: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { "\(index):\(series ?? ""):\(label)" }
    public let index: Int
    public let label: String
    public let value: Double
    public let series: String?

    public init(index: Int, label: String, value: Double, series: String? = nil) {
        self.index = index
        self.label = label
        self.value = value
        self.series = series
    }
}

public struct OpenUIChoiceOption: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { value }
    public let label: String
    public let value: String
    public let description: String?

    public init(label: String, value: String? = nil, description: String? = nil) {
        self.label = label
        self.value = value ?? label
        self.description = description
    }
}

public indirect enum OpenUIElement: Equatable, Hashable, Sendable {
    // Layout
    case stack(children: [OpenUIElement], spacing: Double?)
    case row(children: [OpenUIElement], spacing: Double?)
    case card(title: String?, subtitle: String?, badge: String?, children: [OpenUIElement])
    case tabs(items: [OpenUITabItem])
    case details(summary: String, children: [OpenUIElement], initiallyOpen: Bool)

    // Display
    case text(content: String, style: OpenUITextStyle)
    case badge(label: String, tone: OpenUITone)
    case callout(title: String?, message: String, tone: OpenUITone)
    case keyValue(items: [OpenUIKeyValuePair])
    case table(headers: [String], rows: [[String]], caption: String?)
    case stat(label: String, value: String, delta: String?, trend: OpenUITrend)
    case progress(label: String, value: Double, max: Double, tone: OpenUITone)
    case steps(items: [OpenUIStepItem])
    case barChart(title: String?, points: [OpenUIChartPoint])
    case lineChart(title: String?, points: [OpenUIChartPoint])

    // Interactive
    case choice(
        fieldId: String,
        label: String,
        options: [OpenUIChoiceOption],
        multiple: Bool,
        defaultValues: [String]
    )
    case input(
        fieldId: String,
        label: String,
        placeholder: String?,
        defaultValue: String,
        multiline: Bool
    )
    case dateInput(
        fieldId: String,
        label: String,
        mode: OpenUIDateMode,
        defaultValue: String?
    )
    case slider(
        fieldId: String,
        label: String,
        min: Double,
        max: Double,
        step: Double,
        defaultValue: Double,
        unit: String?
    )
    case button(
        label: String,
        value: String,
        tone: OpenUIButtonTone,
        submit: Bool
    )

    public var containsInteractiveControls: Bool {
        switch self {
        case .choice, .input, .dateInput, .slider, .button:
            return true
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            return children.contains(where: \.containsInteractiveControls)
        case .tabs(let items):
            return items.contains { $0.content.containsInteractiveControls }
        case .text, .badge, .callout, .keyValue, .table, .stat, .progress, .steps, .barChart, .lineChart:
            return false
        }
    }

    public var containsExplicitButtons: Bool {
        switch self {
        case .button:
            return true
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            return children.contains(where: \.containsExplicitButtons)
        case .tabs(let items):
            return items.contains { $0.content.containsExplicitButtons }
        default:
            return false
        }
    }

    public var containsExplicitSubmitButtons: Bool {
        switch self {
        case .button(_, _, _, let submit):
            return submit
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            return children.contains(where: \.containsExplicitSubmitButtons)
        case .tabs(let items):
            return items.contains { $0.content.containsExplicitSubmitButtons }
        default:
            return false
        }
    }
}

public struct OpenUIDocument: Equatable, Hashable, Sendable {
    public let root: OpenUIElement

    public init(root: OpenUIElement) {
        self.root = root
    }

    public var isInteractive: Bool {
        root.containsInteractiveControls
    }

    public var hasExplicitButtons: Bool {
        root.containsExplicitButtons
    }

    public var hasExplicitSubmitButtons: Bool {
        root.containsExplicitSubmitButtons
    }
}

public enum OpenUINumberFormatting {
    public static func exactInt64(_ value: Double) -> Int64? {
        guard value.isFinite,
              value.rounded() == value,
              value >= -9_223_372_036_854_775_808.0,
              value < 9_223_372_036_854_775_808.0
        else {
            return nil
        }
        return Int64(value)
    }

    public static func decimalPlaces(forStep step: Double) -> Int {
        guard step.isFinite, step > 0, step.rounded() != step else { return 0 }
        for places in 1...8 {
            let scale = pow(10.0, Double(places))
            let scaled = step * scale
            if scaled.isFinite && scaled.rounded() >= 1 && abs(scaled - scaled.rounded()) < 1e-6 {
                return places
            }
        }
        return 8
    }

    public static func quantize(_ value: Double, step: Double) -> Double {
        guard value.isFinite else { return 0 }
        let places = decimalPlaces(forStep: step)
        guard places > 0 else {
            return value.rounded() == value ? value : (value * 1_000_000).rounded() / 1_000_000
        }
        let scale = pow(10.0, Double(places))
        let scaled = value * scale
        guard scaled.isFinite else { return value }
        return scaled.rounded() / scale
    }

    public static func format(_ value: Double, step: Double? = nil) -> String {
        guard value.isFinite else { return "0" }
        if let step {
            let places = decimalPlaces(forStep: step)
            let quantized = quantize(value, step: step)
            if places == 0, let intVal = exactInt64(quantized) {
                return String(intVal)
            }
            if places > 0 {
                let formatted = String(format: "%.\(places)f", quantized)
                var trimmed = formatted
                while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
                    let wasDot = trimmed.hasSuffix(".")
                    trimmed.removeLast()
                    if wasDot { break }
                }
                return trimmed == "-0" ? "0" : trimmed
            }
        }
        if let intVal = exactInt64(value) {
            return String(intVal)
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 8
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }
}

// MARK: - Interactive Form State & Answer Snapshot

public struct OpenUIFieldSummary: Equatable, Hashable, Sendable, Identifiable {
    public var id: String { fieldId }
    public let fieldId: String
    public let label: String
    public let displayValue: String

    public init(fieldId: String, label: String, displayValue: String) {
        self.fieldId = fieldId
        self.label = label
        self.displayValue = displayValue
    }
}

public struct OpenUIAnswerSnapshot: Equatable, Hashable, Sendable {
    public let button: String?
    public let value: String?
    public let values: [String: JSONValue]
    public let note: String?
    public let repliedInChatText: String?

    public init(
        button: String? = nil,
        value: String? = nil,
        values: [String: JSONValue] = [:],
        note: String? = nil,
        repliedInChatText: String? = nil
    ) {
        self.button = button
        self.value = value
        self.values = values
        self.note = note
        self.repliedInChatText = repliedInChatText
    }

    public static func from(answerDict: [String: JSONValue]?) -> OpenUIAnswerSnapshot? {
        guard let answerDict, !answerDict.isEmpty else { return nil }
        if answerDict["via"]?.stringValue == "message" {
            let text = answerDict["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            return OpenUIAnswerSnapshot(repliedInChatText: text)
        }
        let button = answerDict["button"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        let topValue: String? = {
            guard let raw = answerDict["value"] else { return nil }
            return Self.renderScalar(raw)
        }()
        let values = answerDict["values"]?.objectValue ?? [:]
        let note = answerDict["note"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let textOnly = answerDict["text"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
           !textOnly.isEmpty,
           button == nil,
           topValue == nil,
           values.isEmpty
        {
            return OpenUIAnswerSnapshot(value: textOnly, note: note)
        }
        return OpenUIAnswerSnapshot(
            button: (button?.isEmpty == false) ? button : nil,
            value: (topValue?.isEmpty == false) ? topValue : nil,
            values: values,
            note: (note?.isEmpty == false) ? note : nil
        )
    }

    public func summaries(for document: OpenUIDocument) -> [OpenUIFieldSummary] {
        var specs: [(id: String, label: String, options: [OpenUIChoiceOption], unit: String?, step: Double?)] = []
        Self.collectFieldSpecs(from: document.root, into: &specs)

        var entries: [OpenUIFieldSummary] = []
        if let button, !button.isEmpty {
            entries.append(OpenUIFieldSummary(fieldId: "__button", label: "Action", displayValue: button))
        } else if let value, !value.isEmpty, values.isEmpty {
            entries.append(OpenUIFieldSummary(fieldId: "__value", label: "Selection", displayValue: value))
        }

        var seenIds: Set<String> = []
        for spec in specs where seenIds.insert(spec.id).inserted {
            guard let val = values[spec.id] else { continue }
            let rendered = Self.renderValue(val, options: spec.options, unit: spec.unit, step: spec.step)
            guard !rendered.isEmpty else { continue }
            entries.append(OpenUIFieldSummary(fieldId: spec.id, label: spec.label, displayValue: rendered))
        }

        for (key, val) in values.sorted(by: { $0.key < $1.key }) where !seenIds.contains(key) {
            let rendered = Self.renderValue(val, options: [], unit: nil, step: nil)
            guard !rendered.isEmpty else { continue }
            entries.append(OpenUIFieldSummary(fieldId: key, label: key, displayValue: rendered))
        }

        if let note, !note.isEmpty {
            entries.append(OpenUIFieldSummary(fieldId: "__note", label: "Note", displayValue: note))
        }
        return entries
    }

    private static func collectFieldSpecs(
        from element: OpenUIElement,
        into out: inout [(id: String, label: String, options: [OpenUIChoiceOption], unit: String?, step: Double?)]
    ) {
        switch element {
        case .choice(let id, let label, let options, _, _):
            out.append((id: id, label: label, options: options, unit: nil, step: nil))
        case .input(let id, let label, _, _, _):
            out.append((id: id, label: label, options: [], unit: nil, step: nil))
        case .dateInput(let id, let label, _, _):
            out.append((id: id, label: label, options: [], unit: nil, step: nil))
        case .slider(let id, let label, _, _, let step, _, let unit):
            out.append((id: id, label: label, options: [], unit: unit, step: step))
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            for child in children { collectFieldSpecs(from: child, into: &out) }
        case .tabs(let items):
            for item in items { collectFieldSpecs(from: item.content, into: &out) }
        default:
            break
        }
    }

    fileprivate static func renderValue(
        _ val: JSONValue,
        options: [OpenUIChoiceOption],
        unit: String?,
        step: Double? = nil
    ) -> String {
        let optionLabelByValue = Dictionary(
            options.map { ($0.value, $0.label) },
            uniquingKeysWith: { first, _ in first }
        )
        switch val {
        case .array(let arr):
            let mapped = arr.compactMap { renderScalar($0, step: step) }.map { optionLabelByValue[$0] ?? $0 }
            return mapped.joined(separator: ", ")
        default:
            guard let scalar = renderScalar(val, step: step) else { return "" }
            if let mapped = optionLabelByValue[scalar] {
                return mapped
            }
            if let unit, !unit.isEmpty {
                return unit == "$" || unit == "€" || unit == "£" ? "\(unit)\(scalar)" : "\(scalar) \(unit)"
            }
            return scalar
        }
    }

    fileprivate static func renderScalar(_ val: JSONValue, step: Double? = nil) -> String? {
        switch val {
        case .string(let s):
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        case .integer(let i):
            return String(i)
        case .number(let d):
            guard d.isFinite else { return nil }
            return OpenUINumberFormatting.format(d, step: step)
        case .bool(let b):
            return b ? "Yes" : "No"
        case .null, .array, .object:
            return nil
        }
    }
}

public struct OpenUIFormDraft: Equatable, Hashable, Sendable {
    public var choiceSelections: [String: [String]]
    public var textValues: [String: String]
    public var dateValues: [String: Date]
    public var sliderValues: [String: Double]
    public var note: String

    public init(
        choiceSelections: [String: [String]] = [:],
        textValues: [String: String] = [:],
        dateValues: [String: Date] = [:],
        sliderValues: [String: Double] = [:],
        note: String = ""
    ) {
        self.choiceSelections = choiceSelections
        self.textValues = textValues
        self.dateValues = dateValues
        self.sliderValues = sliderValues
        self.note = note
    }

    public static func seeded(from document: OpenUIDocument, referenceDate: Date = Date()) -> OpenUIFormDraft {
        var draft = OpenUIFormDraft()
        seedElement(document.root, into: &draft, referenceDate: referenceDate)
        return draft
    }

    private static func seedElement(_ element: OpenUIElement, into draft: inout OpenUIFormDraft, referenceDate: Date) {
        switch element {
        case .choice(let fieldId, _, _, let multiple, let defaults):
            if !defaults.isEmpty {
                draft.choiceSelections[fieldId] = multiple ? defaults : [defaults[0]]
            } else {
                draft.choiceSelections[fieldId] = []
            }
        case .input(let fieldId, _, _, let defaultValue, _):
            draft.textValues[fieldId] = defaultValue
        case .dateInput(let fieldId, _, let mode, let defaultValue):
            draft.dateValues[fieldId] = parseDefaultDate(defaultValue, mode: mode) ?? referenceDate
        case .slider(let fieldId, _, let minVal, let maxVal, _, let defaultValue, _):
            draft.sliderValues[fieldId] = min(maxVal, max(minVal, defaultValue))
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            for child in children { seedElement(child, into: &draft, referenceDate: referenceDate) }
        case .tabs(let items):
            for item in items { seedElement(item.content, into: &draft, referenceDate: referenceDate) }
        default:
            break
        }
    }

    public mutating func toggleChoice(fieldId: String, value: String, multiple: Bool) {
        var current = choiceSelections[fieldId] ?? []
        if multiple {
            if let idx = current.firstIndex(of: value) {
                current.remove(at: idx)
            } else {
                current.append(value)
            }
        } else {
            current = (current == [value]) ? [] : [value]
        }
        choiceSelections[fieldId] = current
    }

    public func isChoiceSelected(fieldId: String, value: String) -> Bool {
        choiceSelections[fieldId]?.contains(value) ?? false
    }

    public func buildValuesMap(for document: OpenUIDocument) -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        collectFieldValues(from: document.root, into: &values)
        return values
    }

    public func canSubmitDefaultButton(for document: OpenUIDocument) -> Bool {
        let values = buildValuesMap(for: document)
        if !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return values.values.contains { val in
            switch val {
            case .string(let s): return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            case .array(let arr): return !arr.isEmpty
            case .integer, .number, .bool: return true
            case .null, .object: return false
            }
        }
    }

    public func buildAnswerJSON(
        for document: OpenUIDocument,
        buttonLabel: String? = nil,
        buttonValue: String? = nil
    ) -> JSONValue {
        var dict: [String: JSONValue] = [:]
        if let buttonLabel, !buttonLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["button"] = .string(buttonLabel.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if let buttonValue, !buttonValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dict["value"] = .string(buttonValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let values = buildValuesMap(for: document)
        if !values.isEmpty {
            dict["values"] = .object(values)
        }
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty {
            dict["note"] = .string(trimmedNote)
        }
        return .object(dict)
    }

    private func collectFieldValues(from element: OpenUIElement, into out: inout [String: JSONValue]) {
        switch element {
        case .choice(let fieldId, _, _, let multiple, _):
            let selected = (choiceSelections[fieldId] ?? []).filter { !$0.isEmpty }
            if multiple {
                if !selected.isEmpty {
                    out[fieldId] = .array(selected.map(JSONValue.string))
                }
            } else if let first = selected.first {
                out[fieldId] = .string(first)
            }
        case .input(let fieldId, _, _, _, _):
            let trimmed = (textValues[fieldId] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                out[fieldId] = .string(trimmed)
            }
        case .dateInput(let fieldId, _, let mode, _):
            if let date = dateValues[fieldId] {
                out[fieldId] = .string(Self.formatDate(date, mode: mode))
            }
        case .slider(let fieldId, _, _, _, let step, let defaultVal, _):
            let number = sliderValues[fieldId] ?? defaultVal
            let quantized = OpenUINumberFormatting.quantize(number, step: step)
            if step.rounded() == step, let intVal = OpenUINumberFormatting.exactInt64(quantized) {
                out[fieldId] = .integer(intVal)
            } else {
                out[fieldId] = .number(quantized)
            }
        case .stack(let children, _), .row(let children, _), .card(_, _, _, let children), .details(_, let children, _):
            for child in children { collectFieldValues(from: child, into: &out) }
        case .tabs(let items):
            for item in items { collectFieldValues(from: item.content, into: &out) }
        default:
            break
        }
    }

    public static func parseDefaultDate(_ raw: String?, mode: OpenUIDateMode) -> Date? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        let isoFull = ISO8601DateFormatter()
        if let parsed = isoFull.date(from: trimmed) {
            return parsed
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        switch mode {
        case .date:
            formatter.dateFormat = "yyyy-MM-dd"
        case .time:
            formatter.dateFormat = "HH:mm"
        case .datetime:
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        }
        return formatter.date(from: trimmed)
    }

    public static func formatDate(_ date: Date, mode: OpenUIDateMode) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        switch mode {
        case .date:
            formatter.dateFormat = "yyyy-MM-dd"
        case .time:
            formatter.dateFormat = "HH:mm"
        case .datetime:
            formatter.dateFormat = "yyyy-MM-dd'T'HH:mm"
        }
        return formatter.string(from: date)
    }
}

// MARK: - Recursive-Descent `openui-lang` v1 Parser

public enum OpenUIParser {
    public static let maxSourceUTF8Bytes = 65_536
    public static let maxTokenCount = 8_192
    public static let maxBindingCount = 256
    public static let maxNestingDepth = 32
    public static let maxExpandedNodeCount = 512

    private struct ExpansionBudget {
        var remainingNodes: Int = OpenUIParser.maxExpandedNodeCount
        let maxDepth: Int = OpenUIParser.maxNestingDepth
        var maxUsedDepth: Int = 0

        mutating func consumeNode(depth: Int, line: Int? = nil) throws {
            if depth > maxDepth {
                throw OpenUIParseError("openui-lang exceeds maximum nesting depth (\(maxDepth))", line: line, isHardLimit: true)
            }
            if depth > maxUsedDepth {
                maxUsedDepth = depth
            }
            remainingNodes -= 1
            if remainingNodes < 0 {
                throw OpenUIParseError("openui-lang exceeds maximum expanded element count (\(OpenUIParser.maxExpandedNodeCount))", line: line, isHardLimit: true)
            }
        }
    }

    public static func isOpenUILanguageTag(_ language: String?) -> Bool {
        guard let normalized = language?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        return normalized == "openui-lang" || normalized == "openui"
    }

    public static func parse(_ rawSource: String) throws -> OpenUIDocument {
        if rawSource.utf8.count > maxSourceUTF8Bytes {
            throw OpenUIParseError("openui-lang block exceeds maximum size (\(maxSourceUTF8Bytes) bytes)", isHardLimit: true)
        }
        let cleaned = stripOuterFence(rawSource)
        guard !cleaned.isEmpty else {
            throw OpenUIParseError("Empty openui-lang block")
        }
        let tokens = try tokenize(cleaned, allowIncompleteTail: false)
        guard !tokens.isEmpty else {
            throw OpenUIParseError("openui-lang block contains no statements")
        }
        if tokens.count > maxTokenCount {
            throw OpenUIParseError("openui-lang block exceeds maximum token count (\(maxTokenCount))", isHardLimit: true)
        }

        var cursor = TokenCursor(tokens: tokens)
        let (bindings, order) = try cursor.parseBindings(allowIncompleteTail: false)
        guard !bindings.isEmpty else {
            throw OpenUIParseError("openui-lang block defines no components")
        }

        let rootName = bindings["root"] != nil ? "root" : order[order.count - 1]
        guard let rootNode = bindings[rootName] else {
            throw OpenUIParseError("Missing root component")
        }

        var budget = ExpansionBudget()
        guard let rootElement = try buildElement(
            from: .node(rootNode),
            bindings: bindings,
            activeStack: [rootName],
            depth: 1,
            budget: &budget,
            allowMissingReferences: false
        ) else {
            throw OpenUIParseError("Missing root component")
        }
        return OpenUIDocument(root: rootElement)
    }

    public enum StreamingParseOutcome: Equatable, Sendable {
        case document(OpenUIDocument)
        case incomplete
        case rejected
    }

    /// Best-effort progressive parser for live-streaming `openui-lang` fences.
    /// Ignores an incomplete trailing statement or token, skips not-yet-defined child
    /// references inside containers, and synthesizes a temporary vertical stack when
    /// top-level bindings arrive before `root = ...` so completed blocks render
    /// incrementally without flashing back to a loading placeholder.
    public static func parseStreaming(_ rawSource: String) -> OpenUIDocument? {
        if case .document(let doc) = parseStreamingOutcome(rawSource) {
            return doc
        }
        return nil
    }

    public static func parseStreamingOutcome(_ rawSource: String) -> StreamingParseOutcome {
        guard rawSource.utf8.count <= maxSourceUTF8Bytes else { return .rejected }
        let cleaned = stripOuterFence(rawSource)
        guard !cleaned.isEmpty else { return .incomplete }
        guard let tokens = try? tokenize(cleaned, allowIncompleteTail: true),
              !tokens.isEmpty
        else {
            return .incomplete
        }
        guard tokens.count <= maxTokenCount else { return .rejected }

        var cursor = TokenCursor(tokens: tokens)
        var bindings: [String: ASTNode]
        var order: [String]
        do {
            (bindings, order) = try cursor.parseBindings(allowIncompleteTail: true)
        } catch let error as OpenUIParseError where error.isHardLimit {
            return .rejected
        } catch {
            return .incomplete
        }

        if cursor.pos < tokens.count {
            guard bindings.count < maxBindingCount else { return .rejected }
            if let (tailName, tailNode) = recoverTrailingIncompleteBinding(
                tailTokens: Array(tokens[cursor.pos...]),
                endsMidWord: rawSource.last.map { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" } ?? false
            ) {
                bindings[tailName] = tailNode
                if !order.contains(tailName) {
                    order.append(tailName)
                }
            }
        }

        guard !bindings.isEmpty else { return .incomplete }

        if let rootNode = bindings["root"] {
            var budget = ExpansionBudget()
            do {
                guard let rootElement = try buildElement(
                    from: .node(rootNode),
                    bindings: bindings,
                    activeStack: ["root"],
                    depth: 1,
                    budget: &budget,
                    allowMissingReferences: true
                ),
                isRenderableDuringStreaming(rootElement)
                else {
                    return .incomplete
                }
                return .document(OpenUIDocument(root: rootElement))
            } catch let error as OpenUIParseError where error.isHardLimit {
                return .rejected
            } catch {
                return .incomplete
            }
        }

        // Bottom-up streaming (`a = Card(...)\nb = Table(...)\nroot = Stack([a, b])`):
        // render completed top-level bindings not already referenced inside another binding.
        let referenced = collectReferencedBindingNames(in: bindings)
        let topLevelNames = order.filter { !referenced.contains($0) }
        let candidateNames = topLevelNames.isEmpty ? [order[order.count - 1]] : topLevelNames

        var budget = ExpansionBudget()
        var maxRenderedDepth = 0
        var elements: [OpenUIElement] = []
        for name in candidateNames {
            guard let node = bindings[name] else { continue }
            var candidateBudget = budget
            candidateBudget.maxUsedDepth = 0
            do {
                if let built = try buildElement(
                    from: .node(node),
                    bindings: bindings,
                    activeStack: [name],
                    depth: 1,
                    budget: &candidateBudget,
                    allowMissingReferences: true
                ),
                isRenderableDuringStreaming(built) {
                    budget.remainingNodes = candidateBudget.remainingNodes
                    maxRenderedDepth = max(maxRenderedDepth, candidateBudget.maxUsedDepth)
                    elements.append(built)
                }
            } catch let error as OpenUIParseError where error.isHardLimit {
                return .rejected
            } catch {
                continue
            }
        }

        guard !elements.isEmpty else { return .incomplete }
        if elements.count == 1 {
            return .document(OpenUIDocument(root: elements[0]))
        }
        guard maxRenderedDepth + 1 <= maxNestingDepth, budget.remainingNodes >= 1 else {
            return .rejected
        }
        return .document(OpenUIDocument(root: .stack(children: elements, spacing: nil)))
    }

    private static func isRenderableDuringStreaming(_ element: OpenUIElement) -> Bool {
        switch element {
        case .stack(let children, _), .row(let children, _):
            return children.contains(where: isRenderableDuringStreaming)
        case .card(let title, let subtitle, let badge, let children):
            let hasHeader = [title, subtitle, badge].contains {
                guard let value = $0 else { return false }
                return !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return hasHeader || children.contains(where: isRenderableDuringStreaming)
        case .details(let summary, let children, _):
            return !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || children.contains(where: isRenderableDuringStreaming)
        case .tabs(let items):
            return items.contains { isRenderableDuringStreaming($0.content) }
        case .text(let content, _):
            return !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .badge(let label, _):
            return !label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .callout(let title, let message, _):
            return (title?.isEmpty == false) || !message.isEmpty
        case .keyValue(let items):
            return !items.isEmpty
        case .table(let headers, let rows, let caption):
            let hasHeaders = headers.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            let hasCaption = !(caption?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
            return hasHeaders || !rows.isEmpty || hasCaption
        case .stat(let label, let value, _, _):
            return !label.isEmpty && !value.isEmpty
        case .progress(let label, _, _, _):
            return !label.isEmpty
        case .steps(let items):
            return !items.isEmpty
        case .barChart(_, let points), .lineChart(_, let points):
            return !points.isEmpty
        case .choice(_, _, let options, _, _):
            return !options.isEmpty
        case .input, .dateInput, .slider, .button:
            return true
        }
    }

    private static func collectReferencedBindingNames(in bindings: [String: ASTNode]) -> Set<String> {
        var names: Set<String> = []
        func visit(_ value: ASTValue) {
            switch value {
            case .ref(let refName, _):
                if bindings[refName] != nil {
                    names.insert(refName)
                }
            case .array(let list):
                for item in list { visit(item) }
            case .object(let pairs):
                for (_, val) in pairs { visit(val) }
            case .node(let childNode):
                for arg in childNode.args { visit(arg) }
                for (_, val) in childNode.kwargs { visit(val) }
            case .string, .number, .bool, .null:
                break
            }
        }
        for (_, node) in bindings {
            for arg in node.args { visit(arg) }
            for (_, val) in node.kwargs { visit(val) }
        }
        return names
    }

    private static func recoverTrailingIncompleteBinding(
        tailTokens: [Token],
        endsMidWord: Bool
    ) -> (String, ASTNode)? {
        guard tailTokens.count >= 4,
              case .ident = tailTokens[0].kind,
              tailTokens[1].kind == .equals,
              case .ident = tailTokens[2].kind,
              tailTokens[3].kind == .lParen
        else {
            return nil
        }

        var openClosers: [TokenKind] = []
        var checkpoints: [(endIndex: Int, closers: [TokenKind])] = []

        for idx in 2..<tailTokens.count {
            let kind = tailTokens[idx].kind
            switch kind {
            case .lParen:
                openClosers.append(.rParen)
            case .lBracket:
                openClosers.append(.rBracket)
            case .lBrace:
                openClosers.append(.rBrace)
            case .rParen, .rBracket, .rBrace:
                guard openClosers.last == kind else { return nil }
                openClosers.removeLast()
                if !openClosers.isEmpty && openClosers.count <= maxNestingDepth {
                    checkpoints.append((idx, Array(openClosers.reversed())))
                }
            case .string, .number, .bool, .null:
                if !openClosers.isEmpty && openClosers.count <= maxNestingDepth {
                    checkpoints.append((idx, Array(openClosers.reversed())))
                }
            case .ident:
                let isFinalMidWordToken = endsMidWord && idx == tailTokens.count - 1
                let nextKind = idx + 1 < tailTokens.count ? tailTokens[idx + 1].kind : nil
                let followedByCallOrAssign = nextKind == .lParen || nextKind == .equals || nextKind == .colon
                if !openClosers.isEmpty
                    && openClosers.count <= maxNestingDepth
                    && !isFinalMidWordToken
                    && !followedByCallOrAssign
                {
                    checkpoints.append((idx, Array(openClosers.reversed())))
                }
            case .comma, .equals, .colon:
                break
            }
            if openClosers.count > maxNestingDepth {
                break
            }
        }

        for checkpoint in checkpoints.suffix(12).reversed() {
            let line = tailTokens[checkpoint.endIndex].line
            let candidate = Array(tailTokens[0...checkpoint.endIndex])
                + checkpoint.closers.map { Token(kind: $0, line: line) }
            var subCursor = TokenCursor(tokens: candidate)
            if let (parsed, order) = try? subCursor.parseBindings(allowIncompleteTail: false),
               subCursor.isAtEnd,
               let name = order.first,
               let node = parsed[name]
            {
                return (name, node)
            }
        }
        return nil
    }

    private static func stripOuterFence(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") else {
            return trimmed
        }
        var lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        guard lines.count >= 2 else { return trimmed }
        let fenceChar = lines[0].first!
        let fenceLen = lines[0].prefix(while: { $0 == fenceChar }).count
        lines.removeFirst()
        if let last = lines.last?.trimmingCharacters(in: .whitespaces),
           last.prefix(while: { $0 == fenceChar }).count >= fenceLen,
           last.drop(while: { $0 == fenceChar }).trimmingCharacters(in: .whitespaces).isEmpty
        {
            lines.removeLast()
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Tokenizer

    fileprivate enum TokenKind: Equatable {
        case ident(String)
        case string(String)
        case number(Double, isInt: Bool)
        case bool(Bool)
        case null
        case lParen, rParen
        case lBracket, rBracket
        case lBrace, rBrace
        case comma, equals, colon
    }

    fileprivate struct Token {
        let kind: TokenKind
        let line: Int
    }

    fileprivate indirect enum ASTValue {
        case string(String)
        case number(Double, isInt: Bool)
        case bool(Bool)
        case null
        case array([ASTValue])
        case object([(String, ASTValue)])
        case ref(String, line: Int)
        case node(ASTNode)

        var stringValue: String? {
            switch self {
            case .string(let s): return s
            case .number(let n, let isInt):
                if let exact = OpenUINumberFormatting.exactInt64(n) {
                    return String(exact)
                }
                if isInt, n.isFinite {
                    return String(format: "%.0f", n)
                }
                return OpenUINumberFormatting.format(n)
            case .bool(let b): return b ? "true" : "false"
            default: return nil
            }
        }

        var doubleValue: Double? {
            switch self {
            case .number(let n, _): return n
            case .string(let s): return Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
            default: return nil
            }
        }

        var boolValue: Bool? {
            switch self {
            case .bool(let b): return b
            case .string(let s):
                switch s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
                case "true", "1", "yes": return true
                case "false", "0", "no": return false
                default: return nil
                }
            default: return nil
            }
        }

        var arrayValue: [ASTValue]? {
            if case .array(let items) = self { return items }
            return nil
        }

        var objectMap: [String: ASTValue]? {
            guard case .object(let pairs) = self else { return nil }
            var dict: [String: ASTValue] = [:]
            for (k, v) in pairs { dict[k] = v }
            return dict
        }
    }

    fileprivate struct ASTNode {
        let component: String
        let args: [ASTValue]
        let kwargs: [String: ASTValue]
        let line: Int
    }

    private static func tokenize(_ source: String, allowIncompleteTail: Bool = false) throws -> [Token] {
        let chars = Array(source)
        let count = chars.count
        var i = 0
        var line = 1
        var tokens: [Token] = []

        while i < count {
            let ch = chars[i]
            if ch == "\n" {
                line += 1
                i += 1
                continue
            }
            if ch == " " || ch == "\t" || ch == "\r" {
                i += 1
                continue
            }
            if ch == "#" || (ch == "/" && i + 1 < count && chars[i + 1] == "/") {
                while i < count && chars[i] != "\n" { i += 1 }
                continue
            }
            switch ch {
            case "(": tokens.append(Token(kind: .lParen, line: line)); i += 1; continue
            case ")": tokens.append(Token(kind: .rParen, line: line)); i += 1; continue
            case "[": tokens.append(Token(kind: .lBracket, line: line)); i += 1; continue
            case "]": tokens.append(Token(kind: .rBracket, line: line)); i += 1; continue
            case "{": tokens.append(Token(kind: .lBrace, line: line)); i += 1; continue
            case "}": tokens.append(Token(kind: .rBrace, line: line)); i += 1; continue
            case ",": tokens.append(Token(kind: .comma, line: line)); i += 1; continue
            case "=": tokens.append(Token(kind: .equals, line: line)); i += 1; continue
            case ":": tokens.append(Token(kind: .colon, line: line)); i += 1; continue
            default: break
            }

            if ch == "\"" || ch == "'" {
                let quote = ch
                let startLine = line
                i += 1
                var buf = ""
                var closed = false
                while i < count {
                    let c = chars[i]
                    if c == "\\" {
                        guard i + 1 < count else {
                            if allowIncompleteTail { return tokens }
                            throw OpenUIParseError("Unterminated string escape", line: startLine)
                        }
                        let esc = chars[i + 1]
                        switch esc {
                        case "n": buf.append("\n")
                        case "t": buf.append("\t")
                        case "r": buf.append("\r")
                        default: buf.append(esc)
                        }
                        if esc == "\n" { line += 1 }
                        i += 2
                        continue
                    }
                    if c == quote {
                        closed = true
                        i += 1
                        break
                    }
                    if c == "\n" { line += 1 }
                    buf.append(c)
                    i += 1
                }
                guard closed else {
                    if allowIncompleteTail { return tokens }
                    throw OpenUIParseError("Unterminated string literal", line: startLine)
                }
                tokens.append(Token(kind: .string(buf), line: startLine))
                continue
            }

            if ch.isNumber || (ch == "-" && i + 1 < count && chars[i + 1].isNumber) {
                let start = i
                if ch == "-" { i += 1 }
                while i < count && chars[i].isNumber { i += 1 }
                var isFloat = false
                if i + 1 < count && chars[i] == "." && chars[i + 1].isNumber {
                    isFloat = true
                    i += 1
                    while i < count && chars[i].isNumber { i += 1 }
                } else if allowIncompleteTail && i < count && chars[i] == "." && i + 1 == count {
                    return tokens
                }
                let raw = String(chars[start..<i])
                guard let num = Double(raw) else {
                    if allowIncompleteTail { return tokens }
                    throw OpenUIParseError("Invalid number '\(raw)'", line: line)
                }
                tokens.append(Token(kind: .number(num, isInt: !isFloat), line: line))
                continue
            }

            if ch.isLetter || ch == "_" {
                let start = i
                while i < count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "-") {
                    i += 1
                }
                let word = String(chars[start..<i])
                switch word {
                case "true": tokens.append(Token(kind: .bool(true), line: line))
                case "false": tokens.append(Token(kind: .bool(false), line: line))
                case "null": tokens.append(Token(kind: .null, line: line))
                default: tokens.append(Token(kind: .ident(word), line: line))
                }
                continue
            }

            if allowIncompleteTail && i + 1 == count && (ch == "-" || ch == "/") {
                return tokens
            }
            throw OpenUIParseError("Unexpected character '\(ch)'", line: line)
        }

        return tokens
    }

    // MARK: - Recursive-Descent AST Cursor

    private struct TokenCursor {
        let tokens: [Token]
        var pos: Int = 0
        var depth: Int = 0

        var isAtEnd: Bool { pos >= tokens.count }

        mutating func enter(line: Int) throws {
            depth += 1
            if depth > OpenUIParser.maxNestingDepth {
                throw OpenUIParseError("openui-lang exceeds maximum nesting depth (\(OpenUIParser.maxNestingDepth))", line: line, isHardLimit: true)
            }
        }

        mutating func leave() {
            depth -= 1
        }

        func peek(_ offset: Int = 0) -> Token? {
            let idx = pos + offset
            return (0..<tokens.count).contains(idx) ? tokens[idx] : nil
        }

        mutating func advance() -> Token {
            let tok = tokens[pos]
            pos += 1
            return tok
        }

        mutating func consumeIdent() throws -> (String, Int) {
            guard let tok = peek() else {
                throw OpenUIParseError("Unexpected end of input (expected identifier)")
            }
            guard case .ident(let name) = tok.kind else {
                throw OpenUIParseError("Expected identifier", line: tok.line)
            }
            pos += 1
            return (name, tok.line)
        }

        mutating func expect(_ expected: TokenKind, description: String) throws {
            guard let tok = peek() else {
                throw OpenUIParseError("Unexpected end of input (expected \(description))")
            }
            guard tok.kind == expected else {
                throw OpenUIParseError("Expected \(description)", line: tok.line)
            }
            pos += 1
        }

        mutating func parseBindings(allowIncompleteTail: Bool = false) throws -> ([String: ASTNode], [String]) {
            var bindings: [String: ASTNode] = [:]
            var order: [String] = []
            var count = 0
            while !isAtEnd {
                let savedPos = pos
                let savedDepth = depth
                do {
                    let (name, line) = try consumeIdent()
                    count += 1
                    if count > OpenUIParser.maxBindingCount {
                        throw OpenUIParseError("openui-lang exceeds maximum binding count (\(OpenUIParser.maxBindingCount))", line: line, isHardLimit: true)
                    }
                    try expect(.equals, description: "'='")
                    let node = try parseComponentCall()
                    bindings[name] = node
                    if !order.contains(name) {
                        order.append(name)
                    }
                } catch {
                    if allowIncompleteTail, (error as? OpenUIParseError)?.isHardLimit != true {
                        pos = savedPos
                        depth = savedDepth
                        break
                    }
                    throw error
                }
            }
            return (bindings, order)
        }

        mutating func parseComponentCall() throws -> ASTNode {
            let (component, startLine) = try consumeIdent()
            try enter(line: startLine)
            defer { leave() }
            try expect(.lParen, description: "'('")
            var args: [ASTValue] = []
            var kwargs: [String: ASTValue] = [:]

            while true {
                guard let nxt = peek() else {
                    throw OpenUIParseError("Unclosed '\(component)(...)'", line: startLine)
                }
                if nxt.kind == .rParen {
                    pos += 1
                    break
                }
                if case .ident(let key) = nxt.kind,
                   let second = peek(1),
                   (second.kind == .equals || second.kind == .colon)
                {
                    pos += 2
                    kwargs[key] = try parseValue()
                } else {
                    args.append(try parseValue())
                }

                guard let after = peek() else {
                    throw OpenUIParseError("Unclosed '\(component)(...)'", line: startLine)
                }
                if after.kind == .comma {
                    pos += 1
                } else if after.kind == .rParen {
                    continue
                } else {
                    throw OpenUIParseError("Expected ',' or ')' in '\(component)(...)'", line: after.line)
                }
            }

            return ASTNode(component: component, args: args, kwargs: kwargs, line: startLine)
        }

        mutating func parseValue() throws -> ASTValue {
            guard let tok = peek() else {
                throw OpenUIParseError("Unexpected end of value")
            }
            switch tok.kind {
            case .string(let s):
                pos += 1
                return .string(s)
            case .number(let n, let isInt):
                pos += 1
                return .number(n, isInt: isInt)
            case .bool(let b):
                pos += 1
                return .bool(b)
            case .null:
                pos += 1
                return .null
            case .lBracket:
                return try parseArray()
            case .lBrace:
                return try parseObject()
            case .ident(let name):
                if peek(1)?.kind == .lParen {
                    return .node(try parseComponentCall())
                }
                pos += 1
                return .ref(name, line: tok.line)
            default:
                throw OpenUIParseError("Unexpected token in expression", line: tok.line)
            }
        }

        mutating func parseArray() throws -> ASTValue {
            let startLine = advance().line
            try enter(line: startLine)
            defer { leave() }
            var items: [ASTValue] = []
            while true {
                guard let nxt = peek() else {
                    throw OpenUIParseError("Unclosed '['", line: startLine)
                }
                if nxt.kind == .rBracket {
                    pos += 1
                    break
                }
                items.append(try parseValue())
                guard let after = peek() else {
                    throw OpenUIParseError("Unclosed '['", line: startLine)
                }
                if after.kind == .comma {
                    pos += 1
                } else if after.kind == .rBracket {
                    continue
                } else {
                    throw OpenUIParseError("Expected ',' or ']'", line: after.line)
                }
            }
            return .array(items)
        }

        mutating func parseObject() throws -> ASTValue {
            let startLine = advance().line
            try enter(line: startLine)
            defer { leave() }
            var pairs: [(String, ASTValue)] = []
            while true {
                guard let nxt = peek() else {
                    throw OpenUIParseError("Unclosed '{'", line: startLine)
                }
                if nxt.kind == .rBrace {
                    pos += 1
                    break
                }
                let key: String
                switch nxt.kind {
                case .ident(let id):
                    key = id
                    pos += 1
                case .string(let s):
                    key = s
                    pos += 1
                default:
                    throw OpenUIParseError("Expected object key", line: nxt.line)
                }
                guard let sep = peek(), (sep.kind == .colon || sep.kind == .equals) else {
                    throw OpenUIParseError("Expected ':' after key '\(key)'", line: nxt.line)
                }
                pos += 1
                let val = try parseValue()
                pairs.append((key, val))

                guard let after = peek() else {
                    throw OpenUIParseError("Unclosed '{'", line: startLine)
                }
                if after.kind == .comma {
                    pos += 1
                } else if after.kind == .rBrace {
                    continue
                } else {
                    throw OpenUIParseError("Expected ',' or '}'", line: after.line)
                }
            }
            return .object(pairs)
        }
    }

    // MARK: - AST -> Typed `OpenUIElement` Builder

    private static func buildChildren(
        from raw: ASTValue?,
        bindings: [String: ASTNode],
        activeStack: [String],
        depth: Int,
        budget: inout ExpansionBudget,
        allowMissingReferences: Bool
    ) throws -> [OpenUIElement] {
        guard let raw else { return [] }
        switch raw {
        case .ref:
            if let child = try buildElement(
                from: raw,
                bindings: bindings,
                activeStack: activeStack,
                depth: depth,
                budget: &budget,
                allowMissingReferences: allowMissingReferences
            ) {
                return [child]
            }
            return []
        case .array(let list):
            var built: [OpenUIElement] = []
            for item in list {
                if let child = try buildElement(
                    from: item,
                    bindings: bindings,
                    activeStack: activeStack,
                    depth: depth,
                    budget: &budget,
                    allowMissingReferences: allowMissingReferences
                ) {
                    built.append(child)
                }
            }
            return built
        case .string(let text):
            try budget.consumeNode(depth: depth)
            return [.text(content: text, style: .body)]
        case .node:
            if let child = try buildElement(
                from: raw,
                bindings: bindings,
                activeStack: activeStack,
                depth: depth,
                budget: &budget,
                allowMissingReferences: allowMissingReferences
            ) {
                return [child]
            }
            return []
        case .null:
            return []
        default:
            if let s = raw.stringValue {
                try budget.consumeNode(depth: depth)
                return [.text(content: s, style: .body)]
            }
            return []
        }
    }

    private static func buildElement(
        from value: ASTValue,
        bindings: [String: ASTNode],
        activeStack: [String],
        depth: Int,
        budget: inout ExpansionBudget,
        allowMissingReferences: Bool
    ) throws -> OpenUIElement? {
        if case .ref(let name, let line) = value {
            if activeStack.contains(name) {
                throw OpenUIParseError("Cyclic reference '\(name)'", line: line, isHardLimit: true)
            }
            guard let target = bindings[name] else {
                if allowMissingReferences {
                    return nil
                }
                throw OpenUIParseError("Undefined reference '\(name)'", line: line)
            }
            return try buildNode(
                target,
                bindings: bindings,
                activeStack: activeStack + [name],
                depth: depth,
                budget: &budget,
                allowMissingReferences: allowMissingReferences
            )
        }
        if case .node(let node) = value {
            return try buildNode(
                node,
                bindings: bindings,
                activeStack: activeStack,
                depth: depth,
                budget: &budget,
                allowMissingReferences: allowMissingReferences
            )
        }
        if let str = value.stringValue {
            try budget.consumeNode(depth: depth)
            return .text(content: str, style: .body)
        }
        throw OpenUIParseError("Expected component reference or call")
    }

    private static func arg(
        _ node: ASTNode,
        index: Int,
        keys: [String] = []
    ) -> ASTValue? {
        for key in keys {
            if let v = node.kwargs[key] { return v }
        }
        return node.args.indices.contains(index) ? node.args[index] : nil
    }

    private static func buildNode(
        _ node: ASTNode,
        bindings: [String: ASTNode],
        activeStack: [String],
        depth: Int,
        budget: inout ExpansionBudget,
        allowMissingReferences: Bool
    ) throws -> OpenUIElement {
        try budget.consumeNode(depth: depth, line: node.line)
        switch node.component {
        case "Stack":
            let childrenVal = arg(node, index: 0, keys: ["children", "items"])
            let gap = arg(node, index: 1, keys: ["gap", "spacing"])?.doubleValue
            return .stack(
                children: try buildChildren(from: childrenVal, bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences),
                spacing: gap
            )

        case "Row":
            let childrenVal = arg(node, index: 0, keys: ["children", "items"])
            let gap = arg(node, index: 1, keys: ["gap", "spacing"])?.doubleValue
            return .row(
                children: try buildChildren(from: childrenVal, bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences),
                spacing: gap
            )

        case "Card":
            let first = node.args.first
            let firstIsArray: Bool = {
                guard let first else { return false }
                if case .array = first { return true }
                return false
            }()
            let title: String?
            let childrenVal: ASTValue?
            let subtitle: String?
            let badge: String?
            if firstIsArray && node.kwargs["title"] == nil {
                title = nil
                childrenVal = first
                subtitle = arg(node, index: 1, keys: ["subtitle"])?.stringValue
                badge = arg(node, index: 2, keys: ["badge"])?.stringValue
            } else {
                title = arg(node, index: 0, keys: ["title"])?.stringValue
                childrenVal = arg(node, index: 1, keys: ["children", "content", "items"])
                subtitle = arg(node, index: 2, keys: ["subtitle", "description"])?.stringValue
                badge = arg(node, index: 3, keys: ["badge", "tag"])?.stringValue
            }
            return .card(
                title: title,
                subtitle: subtitle,
                badge: badge,
                children: try buildChildren(from: childrenVal, bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences)
            )

        case "Tabs":
            let rawItems = arg(node, index: 0, keys: ["items", "tabs"])?.arrayValue ?? []
            var tabs: [OpenUITabItem] = []
            for (descriptorIndex, item) in rawItems.enumerated() {
                if let map = item.objectMap {
                    let label = firstString(in: map, fallbackKeys: ["label", "title"]) ?? "Tab \(descriptorIndex + 1)"
                    let contentRaw = map["content"] ?? map["children"] ?? map["view"]
                    let children = try buildChildren(from: contentRaw, bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences)
                    if allowMissingReferences && children.isEmpty && contentRaw != nil {
                        continue
                    }
                    let content: OpenUIElement = children.count == 1 ? children[0] : .stack(children: children, spacing: nil)
                    tabs.append(OpenUITabItem(index: descriptorIndex, label: label, content: content))
                } else if let arr = item.arrayValue, arr.count >= 2 {
                    let label = arr[0].stringValue ?? "Tab \(descriptorIndex + 1)"
                    let children = try buildChildren(from: arr[1], bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences)
                    if allowMissingReferences && children.isEmpty {
                        continue
                    }
                    let content: OpenUIElement = children.count == 1 ? children[0] : .stack(children: children, spacing: nil)
                    tabs.append(OpenUITabItem(index: descriptorIndex, label: label, content: content))
                }
            }
            return .tabs(items: tabs)

        case "Details":
            let summary = arg(node, index: 0, keys: ["summary", "title", "label"])?.stringValue ?? "Details"
            let childrenVal = arg(node, index: 1, keys: ["children", "content", "items"])
            let open = arg(node, index: 2, keys: ["open", "expanded"])?.boolValue ?? false
            return .details(
                summary: summary,
                children: try buildChildren(from: childrenVal, bindings: bindings, activeStack: activeStack, depth: depth + 1, budget: &budget, allowMissingReferences: allowMissingReferences),
                initiallyOpen: open
            )

        default:
            return try buildLeafNode(node)
        }
    }

    private static func buildLeafNode(_ node: ASTNode) throws -> OpenUIElement {
        switch node.component {
        case "Text":
            let content = arg(node, index: 0, keys: ["content", "text", "value"])?.stringValue ?? ""
            let style = OpenUITextStyle.resolve(arg(node, index: 1, keys: ["style", "variant"])?.stringValue)
            return .text(content: content, style: style)

        case "Badge":
            let label = arg(node, index: 0, keys: ["label", "text"])?.stringValue ?? ""
            let tone = OpenUITone.resolve(arg(node, index: 1, keys: ["tone", "variant", "color"])?.stringValue)
            return .badge(label: label, tone: tone)

        case "Callout":
            let first = arg(node, index: 0, keys: ["title"])?.stringValue
            let second = arg(node, index: 1, keys: ["message", "content", "text"])?.stringValue
            let tone = OpenUITone.resolve(arg(node, index: 2, keys: ["tone", "variant", "type"])?.stringValue)
            if let second {
                return .callout(title: first, message: second, tone: tone)
            }
            return .callout(title: nil, message: first ?? "", tone: tone)

        case "KeyValue":
            let rawItems = arg(node, index: 0, keys: ["items", "rows", "entries"])?.arrayValue ?? []
            var pairs: [OpenUIKeyValuePair] = []
            for (idx, item) in rawItems.enumerated() {
                if let map = item.objectMap {
                    let k = firstString(in: map, fallbackKeys: ["key", "label", "name"]) ?? ""
                    let v = map["value"]?.stringValue ?? ""
                    pairs.append(OpenUIKeyValuePair(index: idx, key: k, value: v))
                } else if let arr = item.arrayValue, arr.count >= 2 {
                    pairs.append(
                        OpenUIKeyValuePair(
                            index: idx,
                            key: arr[0].stringValue ?? "",
                            value: arr[1].stringValue ?? ""
                        )
                    )
                }
            }
            return .keyValue(items: pairs)

        case "Table":
            let rawHeaders = arg(node, index: 0, keys: ["headers", "columns"])?.arrayValue ?? []
            let headers = rawHeaders.map { $0.stringValue ?? "" }
            let rawRows = arg(node, index: 1, keys: ["rows", "data"])?.arrayValue ?? []
            let rows: [[String]] = rawRows.map { rowVal in
                if let arr = rowVal.arrayValue {
                    return arr.map { $0.stringValue ?? "" }
                }
                if let map = rowVal.objectMap {
                    return headers.map { h in map[h]?.stringValue ?? "" }
                }
                return [rowVal.stringValue ?? ""]
            }
            let caption = arg(node, index: 2, keys: ["caption", "title"])?.stringValue
            return .table(headers: headers, rows: rows, caption: caption)

        case "Stat":
            let label = arg(node, index: 0, keys: ["label", "title"])?.stringValue ?? ""
            let value = arg(node, index: 1, keys: ["value"])?.stringValue ?? ""
            let delta = arg(node, index: 2, keys: ["delta", "change", "subtitle"])?.stringValue
            let trendRaw = arg(node, index: 3, keys: ["trend"])?.stringValue
            return .stat(
                label: label,
                value: value,
                delta: delta,
                trend: OpenUITrend.resolve(trendRaw, delta: delta)
            )

        case "Progress":
            let label = arg(node, index: 0, keys: ["label", "title"])?.stringValue ?? ""
            let val = arg(node, index: 1, keys: ["value"])?.doubleValue ?? 0
            let maxVal = max(0.0001, arg(node, index: 2, keys: ["max", "total"])?.doubleValue ?? 100)
            let tone = OpenUITone.resolve(arg(node, index: 3, keys: ["tone", "color"])?.stringValue ?? "accent")
            return .progress(label: label, value: val, max: maxVal, tone: tone)

        case "Steps":
            let rawItems = arg(node, index: 0, keys: ["items", "steps"])?.arrayValue ?? []
            var steps: [OpenUIStepItem] = []
            for (idx, item) in rawItems.enumerated() {
                if let map = item.objectMap {
                    let title = map["title"]?.stringValue ?? map["label"]?.stringValue ?? "Step \(idx + 1)"
                    let desc = map["description"]?.stringValue ?? map["subtitle"]?.stringValue
                    let status = OpenUIStepStatus.resolve(map["status"]?.stringValue)
                    steps.append(OpenUIStepItem(index: idx, title: title, description: desc, status: status))
                } else if let text = item.stringValue {
                    steps.append(OpenUIStepItem(index: idx, title: text, status: .pending))
                }
            }
            return .steps(items: steps)

        case "BarChart", "LineChart":
            let firstIsArray: Bool = {
                guard let first = node.args.first else { return false }
                if case .array = first { return true }
                return false
            }()
            let title: String?
            let rawData: [ASTValue]
            let xKey: String?
            let yKey: String?
            if firstIsArray && node.kwargs["title"] == nil {
                title = nil
                rawData = node.args[0].arrayValue ?? []
                xKey = arg(node, index: 1, keys: ["xKey", "x"])?.stringValue
                yKey = arg(node, index: 2, keys: ["yKey", "y"])?.stringValue
            } else {
                title = arg(node, index: 0, keys: ["title"])?.stringValue
                rawData = arg(node, index: 1, keys: ["data", "points", "items"])?.arrayValue ?? []
                xKey = arg(node, index: 2, keys: ["xKey", "x"])?.stringValue
                yKey = arg(node, index: 3, keys: ["yKey", "y"])?.stringValue
            }
            let points = parseChartPoints(rawData, xKey: xKey, yKey: yKey)
            return node.component == "BarChart"
                ? .barChart(title: title, points: points)
                : .lineChart(title: title, points: points)

        case "Choice":
            let fieldId = arg(node, index: 0, keys: ["id", "name"])?.stringValue ?? "choice"
            let label = arg(node, index: 1, keys: ["label", "question", "title"])?.stringValue ?? fieldId
            let rawOptions = arg(node, index: 2, keys: ["options", "choices"])?.arrayValue ?? []
            var options: [OpenUIChoiceOption] = []
            var seenOptionValues: Set<String> = []
            for item in rawOptions {
                if let map = item.objectMap {
                    let optLabel = map["label"]?.stringValue ?? map["value"]?.stringValue ?? ""
                    guard !optLabel.isEmpty else { continue }
                    let optVal = map["value"]?.stringValue ?? optLabel
                    guard seenOptionValues.insert(optVal).inserted else { continue }
                    let desc = map["description"]?.stringValue
                    options.append(OpenUIChoiceOption(label: optLabel, value: optVal, description: desc))
                } else if let text = item.stringValue, !text.isEmpty {
                    guard seenOptionValues.insert(text).inserted else { continue }
                    options.append(OpenUIChoiceOption(label: text))
                }
            }
            let multiple = arg(node, index: 3, keys: ["multiple"])?.boolValue ?? false
            var defaults: [String] = []
            if let defVal = arg(node, index: 4, keys: ["default", "value"]) {
                if let arr = defVal.arrayValue {
                    defaults = arr.compactMap(\.stringValue)
                } else if let s = defVal.stringValue, !s.isEmpty {
                    defaults = [s]
                }
            }
            return .choice(
                fieldId: fieldId,
                label: label,
                options: options,
                multiple: multiple,
                defaultValues: defaults
            )

        case "Input":
            let fieldId = arg(node, index: 0, keys: ["id", "name"])?.stringValue ?? "input"
            let label = arg(node, index: 1, keys: ["label", "title"])?.stringValue ?? fieldId
            let placeholder = arg(node, index: 2, keys: ["placeholder"])?.stringValue
            let defaultVal = arg(node, index: 3, keys: ["default", "value"])?.stringValue ?? ""
            let multiline = arg(node, index: 4, keys: ["multiline"])?.boolValue ?? false
            return .input(
                fieldId: fieldId,
                label: label,
                placeholder: placeholder,
                defaultValue: defaultVal,
                multiline: multiline
            )

        case "DateInput":
            let fieldId = arg(node, index: 0, keys: ["id", "name"])?.stringValue ?? "date"
            let label = arg(node, index: 1, keys: ["label", "title"])?.stringValue ?? fieldId
            let mode = OpenUIDateMode.resolve(arg(node, index: 2, keys: ["mode", "type"])?.stringValue)
            let defaultVal = arg(node, index: 3, keys: ["default", "value"])?.stringValue
            return .dateInput(fieldId: fieldId, label: label, mode: mode, defaultValue: defaultVal)

        case "Slider":
            let fieldId = arg(node, index: 0, keys: ["id", "name"])?.stringValue ?? "slider"
            let label = arg(node, index: 1, keys: ["label", "title"])?.stringValue ?? fieldId
            let rawMin = arg(node, index: 2, keys: ["min"])?.doubleValue ?? 0
            let rawMax = arg(node, index: 3, keys: ["max"])?.doubleValue ?? 100
            let rawStep = arg(node, index: 4, keys: ["step"])?.doubleValue ?? 1
            let maxMagnitude = 1_000_000_000_000.0
            guard rawMin.isFinite, rawMax.isFinite, rawStep.isFinite,
                  abs(rawMin) <= maxMagnitude, abs(rawMax) <= maxMagnitude, abs(rawStep) <= maxMagnitude
            else {
                throw OpenUIParseError("Slider numeric bounds out of supported finite range", line: node.line)
            }
            let minVal = min(rawMin, rawMax)
            let maxVal = max(minVal + 0.000001, max(rawMin, rawMax))
            let step = rawStep > 0 ? rawStep : 1
            let rawDefault = arg(node, index: 5, keys: ["default", "value"])?.doubleValue ?? minVal
            let defaultVal = rawDefault.isFinite ? rawDefault : minVal
            let unit = arg(node, index: 6, keys: ["unit", "suffix"])?.stringValue
            return .slider(
                fieldId: fieldId,
                label: label,
                min: minVal,
                max: maxVal,
                step: step,
                defaultValue: min(maxVal, max(minVal, defaultVal)),
                unit: unit
            )

        case "Button":
            let label = arg(node, index: 0, keys: ["label", "title", "text"])?.stringValue ?? "Submit"
            let val = arg(node, index: 1, keys: ["value", "id"])?.stringValue ?? label
            let tone = OpenUIButtonTone.resolve(arg(node, index: 2, keys: ["tone", "variant"])?.stringValue)
            let submit = arg(node, index: 3, keys: ["submit"])?.boolValue ?? true
            return .button(label: label, value: val, tone: tone, submit: submit)

        default:
            throw OpenUIParseError("Unknown openui-lang component '\(node.component)'", line: node.line)
        }
    }

    private static func parseChartPoints(
        _ rawData: [ASTValue],
        xKey: String?,
        yKey: String?
    ) -> [OpenUIChartPoint] {
        var points: [OpenUIChartPoint] = []
        for (idx, entry) in rawData.enumerated() {
            if let map = entry.objectMap {
                let resolvedLabel = firstString(
                    in: map,
                    preferredKey: xKey,
                    fallbackKeys: ["label", "x", "name", "date"]
                ) ?? "\(idx + 1)"
                let resolvedValue = firstDouble(
                    in: map,
                    preferredKey: yKey,
                    fallbackKeys: ["value", "y", "count"]
                )
                let series = firstString(in: map, fallbackKeys: ["series", "group"])
                if let resolvedValue {
                    points.append(
                        OpenUIChartPoint(index: idx, label: resolvedLabel, value: resolvedValue, series: series)
                    )
                }
            } else if let arr = entry.arrayValue, arr.count >= 2,
                      let yVal = arr[1].doubleValue
            {
                let xLabel = arr[0].stringValue ?? "\(idx + 1)"
                let series = arr.count >= 3 ? arr[2].stringValue : nil
                points.append(OpenUIChartPoint(index: idx, label: xLabel, value: yVal, series: series))
            } else if let yOnly = entry.doubleValue {
                points.append(OpenUIChartPoint(index: idx, label: "\(idx + 1)", value: yOnly))
            }
        }
        return points
    }

    /// Returns the first non-nil string value matching `preferredKey` or one of `fallbackKeys`.
    private static func firstString(
        in map: [String: ASTValue],
        preferredKey: String? = nil,
        fallbackKeys: [String]
    ) -> String? {
        if let preferredKey, let value = map[preferredKey]?.stringValue {
            return value
        }
        for key in fallbackKeys {
            if let value = map[key]?.stringValue {
                return value
            }
        }
        return nil
    }

    /// Returns the first non-nil numeric value matching `preferredKey` or one of `fallbackKeys`.
    private static func firstDouble(
        in map: [String: ASTValue],
        preferredKey: String? = nil,
        fallbackKeys: [String]
    ) -> Double? {
        if let preferredKey, let value = map[preferredKey]?.doubleValue {
            return value
        }
        for key in fallbackKeys {
            if let value = map[key]?.doubleValue {
                return value
            }
        }
        return nil
    }
}
