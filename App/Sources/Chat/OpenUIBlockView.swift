import Charts
import KorgiCore
import SwiftUI

/// Native SwiftUI + Swift Charts renderer for `openui-lang` v1 display and interactive blocks.
struct OpenUIBlockView: View {
    let document: OpenUIDocument
    var interactiveContext: OpenUIInteractiveContext? = nil

    var body: some View {
        OpenUIElementView(
            element: document.root,
            interactiveContext: interactiveContext,
            path: "root"
        )
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.openui.block")
    }
}

struct OpenUIInteractiveContext {
    var draft: Binding<OpenUIFormDraft>?
    var answerSnapshot: OpenUIAnswerSnapshot?
    var isDisabled: Bool
    var onButtonTap: ((_ label: String, _ value: String, _ submit: Bool) -> Void)?
}

private struct OpenUIElementView: View {
    let element: OpenUIElement
    let interactiveContext: OpenUIInteractiveContext?
    let path: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        switch element {
        case .stack(let children, let spacing):
            VStack(alignment: .leading, spacing: CGFloat(spacing ?? 10)) {
                ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                    OpenUIElementView(
                        element: child,
                        interactiveContext: interactiveContext,
                        path: "\(path).s\(idx)"
                    )
                }
            }

        case .row(let children, let spacing):
            rowView(children: children, spacing: CGFloat(spacing ?? 10))

        case .card(let title, let subtitle, let badge, let children):
            cardView(title: title, subtitle: subtitle, badge: badge, children: children)

        case .tabs(let items):
            OpenUITabsView(items: items, interactiveContext: interactiveContext, path: path)

        case .details(let summary, let children, let initiallyOpen):
            OpenUIDetailsView(
                summary: summary,
                children: children,
                initiallyOpen: initiallyOpen,
                interactiveContext: interactiveContext,
                path: path
            )

        case .text(let content, let style):
            styledTextView(content: content, style: style)

        case .badge(let label, let tone):
            OpenUIBadgePill(label: label, tone: tone)

        case .callout(let title, let message, let tone):
            calloutView(title: title, message: message, tone: tone)

        case .keyValue(let items):
            keyValueView(items: items)

        case .table(let headers, let rows, let caption):
            OpenUITableView(headers: headers, rows: rows, caption: caption)

        case .stat(let label, let value, let delta, let trend):
            statView(label: label, value: value, delta: delta, trend: trend)

        case .progress(let label, let value, let maxVal, let tone):
            progressView(label: label, value: value, maxVal: maxVal, tone: tone)

        case .steps(let items):
            stepsView(items: items)

        case .barChart(let title, let points):
            OpenUIBarChartView(title: title, points: points)

        case .lineChart(let title, let points):
            OpenUILineChartView(title: title, points: points)

        case .choice(let fieldId, let label, let options, let multiple, _):
            choiceControl(fieldId: fieldId, label: label, options: options, multiple: multiple)

        case .input(let fieldId, let label, let placeholder, _, let multiline):
            inputControl(fieldId: fieldId, label: label, placeholder: placeholder, multiline: multiline)

        case .dateInput(let fieldId, let label, let mode, _):
            dateInputControl(fieldId: fieldId, label: label, mode: mode)

        case .slider(let fieldId, let label, let minVal, let maxVal, let step, let defaultVal, let unit):
            sliderControl(
                fieldId: fieldId,
                label: label,
                minVal: minVal,
                maxVal: maxVal,
                step: step,
                defaultVal: defaultVal,
                unit: unit
            )

        case .button(let label, let value, let tone, let submit):
            buttonControl(label: label, value: value, tone: tone, submit: submit)
        }
    }

    // MARK: - Layout Views

    @ViewBuilder
    private func rowView(children: [OpenUIElement], spacing: CGFloat) -> some View {
        let shouldStackVertically = dynamicTypeSize.isAccessibilitySize
            || children.count > 3
            || children.contains(where: Self.prefersFullWidthInRow)

        if shouldStackVertically {
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                    OpenUIElementView(
                        element: child,
                        interactiveContext: interactiveContext,
                        path: "\(path).r\(idx)"
                    )
                }
            }
        } else {
            HStack(alignment: .top, spacing: spacing) {
                ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                    OpenUIElementView(
                        element: child,
                        interactiveContext: interactiveContext,
                        path: "\(path).r\(idx)"
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private static func prefersFullWidthInRow(_ element: OpenUIElement) -> Bool {
        switch element {
        case .table, .barChart, .lineChart, .tabs, .steps:
            return true
        default:
            return false
        }
    }

    private func cardView(
        title: String?,
        subtitle: String?,
        badge: String?,
        children: [OpenUIElement]
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if title != nil || subtitle != nil || badge != nil {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        if let title, !title.isEmpty {
                            MarkdownInlineFormatter.text(title, codeFont: .system(.footnote, design: .monospaced))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                        }
                        Spacer(minLength: 4)
                        if let badge, !badge.isEmpty {
                            OpenUIBadgePill(label: badge, tone: .accent)
                        }
                    }
                    if let subtitle, !subtitle.isEmpty {
                        MarkdownInlineFormatter.text(subtitle, codeFont: .system(.caption, design: .monospaced))
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }
                }
            }

            ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                OpenUIElementView(
                    element: child,
                    interactiveContext: interactiveContext,
                    path: "\(path).c\(idx)"
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }

    // MARK: - Display Views

    private func styledTextView(content: String, style: OpenUITextStyle) -> some View {
        let codeFont: Font = style == .caption ? .system(.caption, design: .monospaced) : .system(.footnote, design: .monospaced)
        return MarkdownInlineFormatter.text(content, codeFont: codeFont)
            .font(font(for: style))
            .lineSpacing(1.5)
            .foregroundStyle(textColor(for: style))
            .fixedSize(horizontal: false, vertical: true)
    }

    private func font(for style: OpenUITextStyle) -> Font {
        switch style {
        case .heading: .headline
        case .lead: .subheadline.weight(.medium)
        case .body: .subheadline
        case .muted: .footnote
        case .caption: .caption
        case .code: .footnote.monospaced()
        }
    }

    private func textColor(for style: OpenUITextStyle) -> Color {
        switch style {
        case .heading, .body, .code: KorgiTheme.textPrimary
        case .lead: KorgiTheme.textSecondary
        case .muted, .caption: KorgiTheme.textMuted
        }
    }

    private func calloutView(title: String?, message: String, tone: OpenUITone) -> some View {
        let tint = OpenUITonePalette.foreground(for: tone)
        let bg = OpenUITonePalette.background(for: tone)

        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: OpenUITonePalette.icon(for: tone))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tint)
                .padding(.top, 1)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                if let title, !title.isEmpty {
                    MarkdownInlineFormatter.text(title, codeFont: .system(.caption, design: .monospaced))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                }
                if !message.isEmpty {
                    styledTextView(content: message, style: .body)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(bg, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(tint.opacity(0.32), lineWidth: 0.75)
        )
    }

    private func keyValueView(items: [OpenUIKeyValuePair]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, pair in
                if idx > 0 {
                    Divider()
                        .overlay(KorgiTheme.border.opacity(0.5))
                }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    MarkdownInlineFormatter.text(pair.key, codeFont: .system(.caption2, design: .monospaced))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Spacer(minLength: 8)
                    MarkdownInlineFormatter.text(pair.value, codeFont: .system(.caption, design: .monospaced))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .multilineTextAlignment(.trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }

    private func statView(label: String, value: String, delta: String?, trend: OpenUITrend) -> some View {
        let trendColor: Color = switch trend {
        case .up: .green
        case .down: .red
        case .neutral: KorgiTheme.textSecondary
        }
        let trendIcon: String = switch trend {
        case .up: "arrow.up.right"
        case .down: "arrow.down.right"
        case .neutral: "minus"
        }

        return VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(KorgiTheme.textSecondary)
                .lineLimit(2)

            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(KorgiTheme.textPrimary)
                .minimumScaleFactor(0.75)
                .lineLimit(1)

            if let delta, !delta.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: trendIcon)
                        .font(.system(size: 10, weight: .bold))
                    Text(delta)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(trendColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(trendColor.opacity(0.13), in: Capsule())
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }

    private func progressView(label: String, value: Double, maxVal: Double, tone: OpenUITone) -> some View {
        let fraction = min(1.0, max(0.0, value / max(0.0001, maxVal)))
        let percent = Int((fraction * 100).rounded())
        let barColor = OpenUITonePalette.foreground(for: tone == .neutral ? .accent : tone)

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textSecondary)
                Spacer()
                Text("\(percent)%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(KorgiTheme.textPrimary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(KorgiTheme.surfaceSubtle)
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(6, geo.size.width * fraction))
                }
            }
            .frame(height: 8)
        }
        .padding(11)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }

    private func stepsView(items: [OpenUIStepItem]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 0) {
                        stepIndicator(for: item.status)
                        if idx < items.count - 1 {
                            Rectangle()
                                .fill(KorgiTheme.border.opacity(0.8))
                                .frame(width: 1.5)
                                .frame(minHeight: 18, maxHeight: .infinity)
                        }
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        MarkdownInlineFormatter.text(item.title, codeFont: .system(.caption, design: .monospaced))
                            .font(.footnote.weight(item.status == .current ? .semibold : .medium))
                            .foregroundStyle(
                                item.status == .pending ? KorgiTheme.textSecondary : KorgiTheme.textPrimary
                            )
                        if let desc = item.description, !desc.isEmpty {
                            MarkdownInlineFormatter.text(desc, codeFont: .system(.caption2, design: .monospaced))
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textMuted)
                        }
                    }
                    .padding(.bottom, idx < items.count - 1 ? 12 : 0)

                    Spacer(minLength: 0)
                }
            }
        }
        .padding(12)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }

    @ViewBuilder
    private func stepIndicator(for status: OpenUIStepStatus) -> some View {
        switch status {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(.green)
        case .current:
            Image(systemName: "record.circle.fill")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.primary)
        case .pending:
            Image(systemName: "circle")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
        }
    }

    // MARK: - Interactive Controls

    @ViewBuilder
    private func choiceControl(
        fieldId: String,
        label: String,
        options: [OpenUIChoiceOption],
        multiple: Bool
    ) -> some View {
        let snapshotValues: Set<String> = {
            guard let snap = interactiveContext?.answerSnapshot,
                  let raw = snap.values[fieldId]
            else {
                return []
            }
            if let arr = raw.arrayValue {
                return Set(arr.compactMap(\.stringValue))
            }
            if let single = raw.stringValue {
                return [single]
            }
            return []
        }()
        let isLocked = interactiveContext?.answerSnapshot != nil || (interactiveContext?.isDisabled ?? true)

        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)

            WrapFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                let anyExactValueMatch = options.contains { snapshotValues.contains($0.value) }
                ForEach(options) { option in
                    let isSelected: Bool = if interactiveContext?.answerSnapshot != nil {
                        if snapshotValues.contains(option.value) {
                            true
                        } else if !anyExactValueMatch,
                                  snapshotValues.contains(option.label),
                                  options.filter({ $0.label == option.label }).count == 1
                        {
                            true
                        } else {
                            false
                        }
                    } else {
                        interactiveContext?.draft?.wrappedValue.isChoiceSelected(
                            fieldId: fieldId,
                            value: option.value
                        ) ?? false
                    }

                    Button {
                        interactiveContext?.draft?.wrappedValue.toggleChoice(
                            fieldId: fieldId,
                            value: option.value,
                            multiple: multiple
                        )
                    } label: {
                        HStack(spacing: 6) {
                            Image(
                                systemName: multiple
                                    ? (isSelected ? "checkmark.square.fill" : "square")
                                    : (isSelected ? "largecircle.fill.circle" : "circle")
                            )
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textMuted)

                            VStack(alignment: .leading, spacing: 1) {
                                Text(option.label)
                                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textPrimary)
                                if let desc = option.description, !desc.isEmpty {
                                    Text(desc)
                                        .font(.caption2)
                                        .foregroundStyle(KorgiTheme.textSecondary)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .frame(minHeight: 40)
                        .background(
                            isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                            in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(
                                    isSelected ? KorgiTheme.primary : KorgiTheme.border.opacity(0.65),
                                    lineWidth: isSelected ? 1.25 : 0.75
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isLocked)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("chat.openui.choice.\(fieldId).\(option.value)")
                }
            }
        }
    }

    @ViewBuilder
    private func inputControl(
        fieldId: String,
        label: String,
        placeholder: String?,
        multiline: Bool
    ) -> some View {
        let isLocked = interactiveContext?.answerSnapshot != nil || (interactiveContext?.isDisabled ?? true)
        let answeredValue = interactiveContext?.answerSnapshot?.values[fieldId]?.stringValue

        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)

            if let answeredValue {
                Text(answeredValue.isEmpty ? "—" : answeredValue)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                let binding = Binding<String>(
                    get: { interactiveContext?.draft?.wrappedValue.textValues[fieldId] ?? "" },
                    set: { interactiveContext?.draft?.wrappedValue.textValues[fieldId] = $0 }
                )
                TextField(
                    "",
                    text: binding,
                    prompt: Text(placeholder ?? "").foregroundStyle(KorgiTheme.textMuted),
                    axis: multiline ? .vertical : .horizontal
                )
                .lineLimit(multiline ? 2...5 : 1...1)
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textPrimary)
                .tint(KorgiTheme.primary)
                .disabled(isLocked)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(minHeight: 42)
                .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
                )
                .accessibilityLabel(label)
                .accessibilityIdentifier("chat.openui.input.\(fieldId)")
            }
        }
    }

    @ViewBuilder
    private func dateInputControl(
        fieldId: String,
        label: String,
        mode: OpenUIDateMode
    ) -> some View {
        let isLocked = interactiveContext?.answerSnapshot != nil || (interactiveContext?.isDisabled ?? true)
        let answeredValue = interactiveContext?.answerSnapshot?.values[fieldId]?.stringValue
        let components: DatePickerComponents = switch mode {
        case .date: [.date]
        case .time: [.hourAndMinute]
        case .datetime: [.date, .hourAndMinute]
        }

        HStack(spacing: 12) {
            Text(label)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)

            Spacer(minLength: 8)

            if let answeredValue {
                Text(answeredValue)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(KorgiTheme.primarySoft, in: Capsule())
            } else {
                let binding = Binding<Date>(
                    get: { interactiveContext?.draft?.wrappedValue.dateValues[fieldId] ?? Date() },
                    set: { interactiveContext?.draft?.wrappedValue.dateValues[fieldId] = $0 }
                )
                DatePicker("", selection: binding, displayedComponents: components)
                    .labelsHidden()
                    .tint(KorgiTheme.primary)
                    .disabled(isLocked)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("chat.openui.date.\(fieldId)")
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func sliderControl(
        fieldId: String,
        label: String,
        minVal: Double,
        maxVal: Double,
        step: Double,
        defaultVal: Double,
        unit: String?
    ) -> some View {
        let isLocked = interactiveContext?.answerSnapshot != nil || (interactiveContext?.isDisabled ?? true)
        let currentVal: Double = {
            if let snapVal = interactiveContext?.answerSnapshot?.values[fieldId]?.doubleValue {
                return snapVal
            }
            return interactiveContext?.draft?.wrappedValue.sliderValues[fieldId] ?? defaultVal
        }()

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                Spacer()
                Text(formatSliderValue(currentVal, step: step, unit: unit))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(KorgiTheme.primary)
            }

            if interactiveContext?.answerSnapshot == nil {
                let binding = Binding<Double>(
                    get: { interactiveContext?.draft?.wrappedValue.sliderValues[fieldId] ?? defaultVal },
                    set: { interactiveContext?.draft?.wrappedValue.sliderValues[fieldId] = $0 }
                )
                Slider(value: binding, in: minVal...maxVal, step: step)
                    .tint(KorgiTheme.primary)
                    .disabled(isLocked)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("chat.openui.slider.\(fieldId)")
            }
        }
    }

    private func formatSliderValue(_ val: Double, step: Double, unit: String?) -> String {
        let numberText = OpenUINumberFormatting.format(val, step: step)
        guard let unit, !unit.isEmpty else { return numberText }
        if unit == "$" || unit == "€" || unit == "£" {
            return "\(unit)\(numberText)"
        }
        return "\(numberText) \(unit)"
    }

    @ViewBuilder
    private func buttonControl(label: String, value: String, tone: OpenUIButtonTone, submit: Bool) -> some View {
        let isLocked = interactiveContext?.answerSnapshot != nil || (interactiveContext?.isDisabled ?? true)
        let wasChosen = submit && (
            interactiveContext?.answerSnapshot?.button == label
                || interactiveContext?.answerSnapshot?.value == value
        )

        let bgColor: Color = switch tone {
        case .primary: KorgiTheme.primary
        case .secondary: KorgiTheme.surfaceSubtle
        case .destructive: Color.red
        }
        let fgColor: Color = switch tone {
        case .primary, .destructive: .white
        case .secondary: KorgiTheme.textPrimary
        }

        Button {
            interactiveContext?.onButtonTap?(label, value, submit)
        } label: {
            HStack(spacing: 6) {
                if wasChosen {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption.weight(.bold))
                }
                Text(label)
                    .font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(fgColor)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(
                bgColor.opacity(isLocked && !wasChosen ? 0.45 : 1.0),
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        tone == .secondary ? KorgiTheme.border.opacity(0.8) : Color.clear,
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
        .accessibilityIdentifier("chat.openui.button.\(value)")
    }
}

// MARK: - Subviews (Tabs, Details, Badge, Table, Swift Charts)

private struct OpenUITabsView: View {
    let items: [OpenUITabItem]
    let interactiveContext: OpenUIInteractiveContext?
    let path: String

    @State private var selectedTabIndex: Int?

    var body: some View {
        if !items.isEmpty {
            let activeOffset = selectedTabIndex.flatMap { id in
                items.firstIndex(where: { $0.index == id })
            } ?? 0
            let activeItem = items[activeOffset]
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(items) { item in
                            let isSelected = item.index == activeItem.index
                            Button {
                                selectedTabIndex = item.index
                            } label: {
                                Text(item.label)
                                    .font(.caption.weight(isSelected ? .semibold : .medium))
                                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(
                                        isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule()
                                            .stroke(
                                                isSelected ? KorgiTheme.primary.opacity(0.6) : KorgiTheme.border.opacity(0.6),
                                                lineWidth: 0.75
                                            )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(isSelected ? .isSelected : [])
                        }
                    }
                }

                OpenUIElementView(
                    element: activeItem.content,
                    interactiveContext: interactiveContext,
                    path: "\(path).tab\(activeItem.index)"
                )
            }
        }
    }
}

private struct OpenUIDetailsView: View {
    let summary: String
    let children: [OpenUIElement]
    let initiallyOpen: Bool
    let interactiveContext: OpenUIInteractiveContext?
    let path: String

    @State private var isExpanded: Bool

    init(
        summary: String,
        children: [OpenUIElement],
        initiallyOpen: Bool,
        interactiveContext: OpenUIInteractiveContext?,
        path: String
    ) {
        self.summary = summary
        self.children = children
        self.initiallyOpen = initiallyOpen
        self.interactiveContext = interactiveContext
        self.path = path
        self._isExpanded = State(initialValue: initiallyOpen)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    MarkdownInlineFormatter.text(summary, codeFont: .system(.caption, design: .monospaced))
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.55))
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(children.enumerated()), id: \.offset) { idx, child in
                        OpenUIElementView(
                            element: child,
                            interactiveContext: interactiveContext,
                            path: "\(path).d\(idx)"
                        )
                    }
                }
                .padding(12)
            }
        }
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }
}

private struct OpenUIBadgePill: View {
    let label: String
    let tone: OpenUITone

    var body: some View {
        let fg = OpenUITonePalette.foreground(for: tone)
        let bg = OpenUITonePalette.background(for: tone)
        Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(bg, in: Capsule())
    }
}

private struct OpenUITableView: View {
    private static let maxRenderedColumns = 32
    private static let maxRenderedRows = 200

    let headers: [String]
    let rows: [[String]]
    let caption: String?

    private var cappedHeaders: ArraySlice<String> {
        headers.prefix(Self.maxRenderedColumns)
    }

    private var cappedRows: ArraySlice<[String]> {
        rows.prefix(Self.maxRenderedRows)
    }

    private var maxCellWidth: CGFloat {
        let widest = max(cappedHeaders.count, cappedRows.map { min(Self.maxRenderedColumns, $0.count) }.max() ?? 0)
        return widest <= 2 ? 265 : 215
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let caption, !caption.isEmpty {
                MarkdownInlineFormatter.text(caption, codeFont: .system(.caption2, design: .monospaced))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textSecondary)
            }

            ScrollView(.horizontal, showsIndicators: true) {
                Grid(alignment: .topLeading, horizontalSpacing: 16, verticalSpacing: 8) {
                    if !cappedHeaders.isEmpty {
                        GridRow(alignment: .top) {
                            ForEach(Array(cappedHeaders.enumerated()), id: \.offset) { _, header in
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
                    }

                    ForEach(Array(cappedRows.enumerated()), id: \.offset) { rowIdx, row in
                        if rowIdx > 0 {
                            Divider()
                                .overlay(KorgiTheme.border.opacity(0.4))
                                .gridCellUnsizedAxes(.horizontal)
                        }
                        let rowCellCount = min(Self.maxRenderedColumns, max(cappedHeaders.count, row.count))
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
}

private struct OpenUIBarChartView: View {
    let title: String?
    let points: [OpenUIChartPoint]

    private var hasSeries: Bool {
        points.contains { ($0.series?.isEmpty == false) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
            }

            if !points.isEmpty {
                Chart(points) { point in
                    if hasSeries, let series = point.series {
                        BarMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(by: .value("Series", series))
                        .cornerRadius(5)
                    } else {
                        BarMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(KorgiTheme.primary.gradient)
                        .cornerRadius(5)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 190)
            }
        }
        .padding(12)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }
}

private struct OpenUILineChartView: View {
    let title: String?
    let points: [OpenUIChartPoint]

    private var hasSeries: Bool {
        points.contains { ($0.series?.isEmpty == false) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
            }

            if !points.isEmpty {
                Chart(points) { point in
                    if hasSeries, let series = point.series {
                        LineMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(by: .value("Series", series))
                        .interpolationMethod(.catmullRom)
                        PointMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(by: .value("Series", series))
                    } else {
                        AreaMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(
                            LinearGradient(
                                colors: [KorgiTheme.primary.opacity(0.24), KorgiTheme.primary.opacity(0.01)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)

                        LineMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(KorgiTheme.primary)
                        .lineStyle(StrokeStyle(lineWidth: 2.25))
                        .interpolationMethod(.catmullRom)

                        PointMark(
                            x: .value("Category", point.label),
                            y: .value("Value", point.value)
                        )
                        .foregroundStyle(KorgiTheme.primary)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading)
                }
                .frame(height: 190)
            }
        }
        .padding(12)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
    }
}

private enum OpenUITonePalette {
    static func foreground(for tone: OpenUITone) -> Color {
        switch tone {
        case .neutral: KorgiTheme.textSecondary
        case .info: .blue
        case .tip: .teal
        case .success: .green
        case .warning: .orange
        case .danger: .red
        case .accent: KorgiTheme.primary
        }
    }

    static func background(for tone: OpenUITone) -> Color {
        switch tone {
        case .neutral: KorgiTheme.surfaceSubtle
        case .info: Color.blue.opacity(0.12)
        case .tip: Color.teal.opacity(0.12)
        case .success: Color.green.opacity(0.13)
        case .warning: Color.orange.opacity(0.14)
        case .danger: Color.red.opacity(0.13)
        case .accent: KorgiTheme.primarySoft
        }
    }

    static func icon(for tone: OpenUITone) -> String {
        switch tone {
        case .neutral: "info.circle.fill"
        case .info: "info.circle.fill"
        case .tip: "lightbulb.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .danger: "xmark.octagon.fill"
        case .accent: "sparkles"
        }
    }
}

// MARK: - Interactive `ui_prompt` Pending & Answered Card

struct PendingOpenUICardView: View {
    let request: PendingRunRequest
    let document: OpenUIDocument
    @Binding var draft: OpenUIFormDraft
    let submissionState: PendingRequestSubmissionState
    let isHighlighted: Bool
    let isOffline: Bool
    let onSubmit: (String?, String?) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnsweredExpanded: Bool = false

    private var resolvedSnapshot: OpenUIAnswerSnapshot? {
        if let stored = OpenUIAnswerSnapshot.from(answerDict: request.answer) {
            return stored
        }
        if let record = submissionState.answeredRecord {
            if let replyText = record.repliedInChatText {
                return OpenUIAnswerSnapshot(repliedInChatText: replyText)
            }
            var reconstructed: [String: JSONValue] = [:]
            for entry in record.entries {
                reconstructed[entry.question] = .string(entry.answer)
            }
            return OpenUIAnswerSnapshot(values: reconstructed)
        }
        return nil
    }

    private var isAnswered: Bool {
        request.status == .answered || submissionState.answeredRecord != nil || request.answer != nil
    }

    private var isSubmitting: Bool {
        submissionState.isSubmitting
    }

    private var headerTitle: String {
        request.openUIPromptTitle ?? NSLocalizedString("chat.pending_request.question_title", comment: "")
    }

    private var answeredSummaryLine: String {
        if let summary = submissionState.answeredRecord?.compactAnswerSummary {
            return summary
        }
        if let snap = resolvedSnapshot {
            if let chatReply = snap.repliedInChatText, !chatReply.isEmpty {
                return chatReply
            }
            let items = snap.summaries(for: document).map(\.displayValue).filter { !$0.isEmpty }
            if !items.isEmpty {
                return items.joined(separator: " · ")
            }
        }
        return "\(headerTitle) · \(NSLocalizedString("chat.hitl.status.answered", comment: ""))"
    }

    var body: some View {
        Group {
            if isAnswered {
                answeredCollapsibleCard
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    cardHeader

                    OpenUIBlockView(
                        document: document,
                        interactiveContext: OpenUIInteractiveContext(
                            draft: $draft,
                            answerSnapshot: nil,
                            isDisabled: isSubmitting || isOffline,
                            onButtonTap: { label, value, submit in
                                if submit {
                                    onSubmit(label, value)
                                } else if value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "reset" {
                                    draft = OpenUIFormDraft.seeded(from: document)
                                }
                            }
                        )
                    )

                    noteField

                    if let errorMessage = submissionState.errorMessage {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .padding(.top, 1)
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }

                    if !document.hasExplicitSubmitButtons {
                        defaultSubmitFooter
                    }
                }
                .padding(14)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: isAnswered ? 14 : 16, style: .continuous)
                .fill(isHighlighted ? Color.orange.opacity(0.14) : KorgiTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: isAnswered ? 14 : 16, style: .continuous)
                .stroke(
                    isHighlighted
                        ? Color.orange.opacity(0.85)
                        : (isAnswered ? Color.green.opacity(0.35) : KorgiTheme.border.opacity(0.85)),
                    lineWidth: isHighlighted ? 1.75 : 0.9
                )
        )
        .shadow(
            color: isHighlighted ? Color.orange.opacity(0.18) : Color.black.opacity(0.04),
            radius: isHighlighted ? 12 : 6,
            y: 2
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isAnswered)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.pending_openui.\(request.id)")
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: "slider.horizontal.below.rectangle")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(KorgiTheme.primary)
                .accessibilityHidden(true)

            Text(headerTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(KorgiTheme.primary)
                .lineLimit(2)

            Spacer(minLength: 8)

            if isSubmitting {
                HStack(spacing: 4) {
                    ProgressView()
                        .controlSize(.mini)
                    Text(NSLocalizedString("chat.hitl.status.submitting", comment: ""))
                        .font(.caption2.weight(.semibold))
                }
                .foregroundStyle(KorgiTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(KorgiTheme.surfaceSubtle, in: Capsule())
            } else {
                Text(NSLocalizedString("chat.hitl.status.waiting", comment: ""))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14), in: Capsule())
            }
        }
    }

    private var noteField: some View {
        TextField(
            "",
            text: $draft.note,
            prompt: Text(NSLocalizedString("chat.openui.note_placeholder", comment: ""))
                .foregroundStyle(KorgiTheme.textMuted),
            axis: .vertical
        )
        .lineLimit(1...3)
        .font(.footnote)
        .foregroundStyle(KorgiTheme.textPrimary)
        .tint(KorgiTheme.primary)
        .disabled(isSubmitting || isOffline)
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.7), lineWidth: 0.75)
        )
        .accessibilityIdentifier("chat.pending_openui.\(request.id).note")
    }

    private var defaultSubmitFooter: some View {
        let canSend = !isOffline && !isSubmitting && draft.canSubmitDefaultButton(for: document)
        return HStack(spacing: 10) {
            Text(NSLocalizedString("chat.hitl.reply_in_chat_hint", comment: ""))
                .font(.caption2)
                .foregroundStyle(KorgiTheme.textMuted)
            Spacer(minLength: 8)
            Button {
                onSubmit(NSLocalizedString("chat.hitl.submit_answer", comment: ""), "submit")
            } label: {
                Text(NSLocalizedString("chat.hitl.submit_answer", comment: ""))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(canSend ? Color.white : KorgiTheme.textMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        canSend ? KorgiTheme.primary : KorgiTheme.surfaceSubtle,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            .accessibilityIdentifier("chat.pending_openui.\(request.id).submit")
        }
    }

    private var answeredCollapsibleCard: some View {
        let snapshot = resolvedSnapshot
        let summaryEntries = snapshot?.summaries(for: document) ?? []

        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    isAnsweredExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(headerTitle)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(1)
                        Text(answeredSummaryLine)
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .rotationEffect(.degrees(isAnsweredExpanded ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("chat.pending_openui.\(request.id).answered_toggle")

            if isAnsweredExpanded {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.45))
                    .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 10) {
                    if let chatReply = snapshot?.repliedInChatText, !chatReply.isEmpty {
                        Text(chatReply)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                    } else if request.answer != nil {
                        OpenUIBlockView(
                            document: document,
                            interactiveContext: OpenUIInteractiveContext(
                                draft: nil,
                                answerSnapshot: snapshot,
                                isDisabled: true,
                                onButtonTap: nil
                            )
                        )
                        if let note = snapshot?.note, !note.isEmpty {
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(NSLocalizedString("chat.openui.note_label", comment: "")):")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                Text(note)
                                    .font(.caption)
                                    .foregroundStyle(KorgiTheme.textPrimary)
                            }
                        }
                    } else if !summaryEntries.isEmpty {
                        ForEach(summaryEntries) { entry in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.label)
                                    .font(.caption)
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                Text(entry.displayValue)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(KorgiTheme.textPrimary)
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 12)
            }
        }
    }
}
