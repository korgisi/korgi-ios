import KorgiCore
import SwiftUI

struct AnsweredQuestionEntry: Equatable, Hashable, Identifiable {
    let id: Int
    let question: String
    let answer: String
}

struct AnsweredRequestRecord: Equatable, Hashable {
    let entries: [AnsweredQuestionEntry]
    let permissionDecision: PermissionDecision?
    let repliedInChatText: String?

    var isViaChatMessage: Bool {
        repliedInChatText != nil
    }

    var compactAnswerSummary: String? {
        if let replyText = repliedInChatText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !replyText.isEmpty
        {
            return replyText
        }
        let answers = entries
            .map { $0.answer.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !answers.isEmpty else { return nil }
        return answers.joined(separator: " · ")
    }

    static func question(entries: [(question: String, answer: String)]) -> AnsweredRequestRecord {
        AnsweredRequestRecord(
            entries: entries.enumerated().map { offset, entry in
                AnsweredQuestionEntry(id: offset, question: entry.question, answer: entry.answer)
            },
            permissionDecision: nil,
            repliedInChatText: nil
        )
    }

    static func permission(_ decision: PermissionDecision) -> AnsweredRequestRecord {
        AnsweredRequestRecord(
            entries: [],
            permissionDecision: decision,
            repliedInChatText: nil
        )
    }

    static func repliedInChat(_ text: String) -> AnsweredRequestRecord {
        AnsweredRequestRecord(
            entries: [],
            permissionDecision: nil,
            repliedInChatText: text
        )
    }

    static func reconstruct(from request: PendingRunRequest) -> AnsweredRequestRecord? {
        guard let parsed = ReconstructedRequestAnswer.parse(from: request) else { return nil }
        if let decision = parsed.permissionDecision {
            return .permission(decision)
        }
        if let replyText = parsed.repliedInChatText {
            return .repliedInChat(replyText)
        }
        return .question(entries: parsed.entries.map { (question: $0.question, answer: $0.answer) })
    }
}

enum PendingRequestSubmissionState: Equatable {
    case idle
    case submitting(PermissionDecision?)
    case answered(AnsweredRequestRecord)
    case failed(String)

    var isSubmitting: Bool {
        if case .submitting = self { return true }
        return false
    }

    var submittingDecision: PermissionDecision? {
        if case .submitting(let decision) = self { return decision }
        return nil
    }

    var answeredRecord: AnsweredRequestRecord? {
        if case .answered(let record) = self { return record }
        return nil
    }

    var errorMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }
}

// MARK: - Inline Question Card

struct PendingQuestionCardView: View {
    let request: PendingRunRequest
    let payload: QuestionRequestPayload
    @Binding var draft: QuestionAnswerDraft
    let submissionState: PendingRequestSubmissionState
    let isHighlighted: Bool
    let isOffline: Bool
    let onSubmit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnsweredExpanded: Bool = false

    private var isAnswered: Bool {
        request.status == .answered || submissionState.answeredRecord != nil
    }

    private var isSubmitting: Bool {
        submissionState.isSubmitting
    }

    private var canSubmit: Bool {
        !isOffline && !isSubmitting && !isAnswered && draft.isComplete
    }

    private var answeredSummaryLine: String {
        if let summary = submissionState.answeredRecord?.compactAnswerSummary {
            return summary
        }
        return "\(headerTitle) · \(NSLocalizedString("chat.hitl.status.answered", comment: ""))"
    }

    private var canExpandAnsweredDetails: Bool {
        guard let record = submissionState.answeredRecord else { return false }
        return !record.entries.isEmpty || record.repliedInChatText != nil
    }

    var body: some View {
        Group {
            if isAnswered {
                answeredCollapsibleCard
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    cardHeader
                    interactiveBody
                }
                .padding(14)
            }
        }
        .background(cardBackground)
        .overlay(cardBorder)
        .shadow(
            color: isHighlighted ? Color.orange.opacity(0.18) : Color.black.opacity(0.04),
            radius: isHighlighted ? 12 : 6,
            y: 2
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isHighlighted)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isAnswered)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.pending_question.\(request.id)")
    }

    private var answeredCollapsibleCard: some View {
        VStack(alignment: .leading, spacing: 0) {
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

                    Text(answeredSummaryLine)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 6)

                    if let record = submissionState.answeredRecord, record.isViaChatMessage {
                        Text(NSLocalizedString("chat.hitl.status.replied_in_chat", comment: ""))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.14), in: Capsule())
                            .fixedSize()
                    }

                    if canExpandAnsweredDetails {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .rotationEffect(.degrees(isAnsweredExpanded ? 180 : 0))
                            .accessibilityHidden(true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canExpandAnsweredDetails)
            .accessibilityIdentifier("chat.pending_question.\(request.id).answered_toggle")
            .accessibilityValue(
                isAnsweredExpanded
                    ? NSLocalizedString("settings.mcp.tools.a11y.expanded", comment: "")
                    : NSLocalizedString("settings.mcp.tools.a11y.collapsed", comment: "")
            )

            if isAnsweredExpanded, let record = submissionState.answeredRecord {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.45))
                    .padding(.horizontal, 12)

                answeredBody(record)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 12)
            }
        }
    }

    private var cardHeader: some View {
        HStack(spacing: 8) {
            Image(systemName: isAnswered ? "checkmark.circle.fill" : "questionmark.bubble.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isAnswered ? Color.green : KorgiTheme.primary)
                .accessibilityHidden(true)

            Text(headerTitle)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isAnswered ? Color.green : KorgiTheme.primary)

            Spacer(minLength: 8)

            statusBadge
        }
    }

    private var headerTitle: String {
        if payload.isMultiQuestion {
            return String(
                format: NSLocalizedString("chat.hitl.questions_count_title", comment: ""),
                payload.questions.count
            )
        }
        return NSLocalizedString("chat.pending_request.question_title", comment: "")
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let record = submissionState.answeredRecord {
            let label = record.isViaChatMessage
                ? NSLocalizedString("chat.hitl.status.replied_in_chat", comment: "")
                : NSLocalizedString("chat.hitl.status.answered", comment: "")
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
        } else if request.status == .answered {
            Text(NSLocalizedString("chat.hitl.status.answered", comment: ""))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
        } else if isSubmitting {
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

    private var interactiveBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(payload.questions.enumerated()), id: \.element.id) { index, prompt in
                if index > 0 {
                    Divider()
                        .overlay(KorgiTheme.border.opacity(0.5))
                }
                questionSection(prompt: prompt, index: index)
            }

            if let errorMessage = submissionState.errorMessage {
                inlineErrorRow(errorMessage)
            }

            footerActions
        }
    }

    private func questionSection(prompt: QuestionPrompt, index: Int) -> some View {
        let questionText = prompt.question.isEmpty
            ? NSLocalizedString("chat.waiting_input", comment: "")
            : prompt.question

        return VStack(alignment: .leading, spacing: 10) {
            if prompt.header != nil || payload.isMultiQuestion {
                HStack(spacing: 6) {
                    if let header = prompt.header {
                        Text(header)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2.5)
                            .background(KorgiTheme.surfaceSubtle, in: Capsule())
                    }
                    if payload.isMultiQuestion {
                        Text(
                            String(
                                format: NSLocalizedString("chat.hitl.question_progress", comment: ""),
                                index + 1,
                                payload.questions.count
                            )
                        )
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(KorgiTheme.textMuted)
                    }
                    Spacer()
                }
            }

            Text(questionText)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(KorgiTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if !prompt.options.isEmpty {
                if prompt.multiple {
                    Text(NSLocalizedString("chat.hitl.select_multiple_hint", comment: ""))
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textMuted)
                }

                if prompt.hasOptionDescriptions {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(prompt.options) { option in
                            optionTileButton(option: option, prompt: prompt, questionIndex: index)
                        }
                    }
                } else {
                    WrapFlowLayout(horizontalSpacing: 8, verticalSpacing: 8) {
                        ForEach(prompt.options) { option in
                            optionChipButton(option: option, prompt: prompt, questionIndex: index)
                        }
                    }
                }
            }

            customAnswerField(prompt: prompt, questionIndex: index)
        }
    }

    private func optionChipButton(
        option: QuestionOption,
        prompt: QuestionPrompt,
        questionIndex: Int
    ) -> some View {
        let isSelected = draft.isOptionSelected(option.label, forQuestionAt: questionIndex)

        return Button {
            draft.toggleOption(option.label, forQuestionAt: questionIndex)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selectionSymbol(selected: isSelected, multiple: prompt.multiple))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textMuted)
                    .accessibilityHidden(true)

                Text(option.label)
                    .font(.subheadline.weight(isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textPrimary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(minHeight: 40)
            .background(
                isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? KorgiTheme.primary : KorgiTheme.border.opacity(0.65),
                        lineWidth: isSelected ? 1.25 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isSubmitting || isOffline)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("chat.pending_question.\(request.id).q\(questionIndex).option.\(option.label)")
    }

    private func optionTileButton(
        option: QuestionOption,
        prompt: QuestionPrompt,
        questionIndex: Int
    ) -> some View {
        let isSelected = draft.isOptionSelected(option.label, forQuestionAt: questionIndex)

        return Button {
            draft.toggleOption(option.label, forQuestionAt: questionIndex)
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selectionSymbol(selected: isSelected, multiple: prompt.multiple))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textMuted)
                    .padding(.top, 1)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(option.label)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)

                    if let description = option.description, !description.isEmpty {
                        Text(description)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Spacer(minLength: 4)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(
                        isSelected ? KorgiTheme.primary : KorgiTheme.border.opacity(0.65),
                        lineWidth: isSelected ? 1.25 : 0.75
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isSubmitting || isOffline)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("chat.pending_question.\(request.id).q\(questionIndex).option.\(option.label)")
    }

    private func customAnswerField(prompt: QuestionPrompt, questionIndex: Int) -> some View {
        let placeholder = prompt.options.isEmpty
            ? NSLocalizedString("chat.hitl.answer_placeholder", comment: "")
            : NSLocalizedString("chat.hitl.custom_answer_placeholder", comment: "")

        let binding = Binding<String>(
            get: {
                guard draft.answers.indices.contains(questionIndex) else { return "" }
                return draft.answers[questionIndex].customText
            },
            set: { newValue in
                draft.setCustomText(newValue, forQuestionAt: questionIndex)
            }
        )

        return TextField(
            "",
            text: binding,
            prompt: Text(placeholder).foregroundStyle(KorgiTheme.textMuted),
            axis: .vertical
        )
        .lineLimit(1...4)
        .font(.subheadline)
        .foregroundStyle(KorgiTheme.textPrimary)
        .tint(KorgiTheme.primary)
        .disabled(isSubmitting || isOffline)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minHeight: 42, alignment: .leading)
        .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
        .accessibilityLabel(placeholder)
        .accessibilityIdentifier("chat.pending_question.\(request.id).q\(questionIndex).custom_input")
    }

    private var footerActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            if payload.isMultiQuestion && !draft.isComplete {
                Text(
                    String(
                        format: NSLocalizedString("chat.hitl.answer_all_hint", comment: ""),
                        draft.answeredQuestionCount,
                        payload.questions.count
                    )
                )
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
            }

            HStack(spacing: 10) {
                Text(NSLocalizedString("chat.hitl.reply_in_chat_hint", comment: ""))
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(0)

                Spacer(minLength: 8)

                let submitTitle = payload.isMultiQuestion
                    ? NSLocalizedString("chat.hitl.submit_answers", comment: "")
                    : NSLocalizedString("chat.hitl.submit_answer", comment: "")
                let isPrimaryFilled = canSubmit || isSubmitting

                Button(action: onSubmit) {
                    ZStack {
                        Text(submitTitle)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .opacity(isSubmitting ? 0 : 1)

                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                    }
                    .foregroundStyle(isPrimaryFilled ? Color.white : KorgiTheme.textMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        isPrimaryFilled
                            ? KorgiTheme.primary.opacity(isSubmitting ? 0.85 : 1)
                            : KorgiTheme.surfaceSubtle,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .layoutPriority(1)
                .accessibilityLabel(submitTitle)
                .accessibilityIdentifier("chat.pending_question.\(request.id).submit")
            }
        }
    }

    @ViewBuilder
    private func answeredBody(_ record: AnsweredRequestRecord) -> some View {
        if let replyText = record.repliedInChatText {
            VStack(alignment: .leading, spacing: 6) {
                if let firstQuestion = payload.questions.first?.question, !firstQuestion.isEmpty {
                    Text(firstQuestion)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .lineLimit(2)
                }
                Text(replyText)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if !record.entries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(record.entries) { entry in
                    VStack(alignment: .leading, spacing: 3) {
                        if !entry.question.isEmpty {
                            Text(entry.question)
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(entry.answer)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        } else {
            genericAnsweredBody
        }
    }

    private var genericAnsweredBody: some View {
        Text(NSLocalizedString("chat.hitl.status.answered", comment: ""))
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textSecondary)
    }

    private func inlineErrorRow(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.red)
                .padding(.top, 1)
            Text(message)
                .font(.caption)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
    }

    private func selectionSymbol(selected: Bool, multiple: Bool) -> String {
        if multiple {
            return selected ? "checkmark.square.fill" : "square"
        }
        return selected ? "largecircle.fill.circle" : "circle"
    }

    private var cardCornerRadius: CGFloat {
        isAnswered ? 14 : 16
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
            .fill(isHighlighted ? Color.orange.opacity(0.14) : KorgiTheme.surface)
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
            .stroke(
                isHighlighted
                    ? Color.orange.opacity(0.85)
                    : (isAnswered ? Color.green.opacity(0.35) : KorgiTheme.border.opacity(0.85)),
                lineWidth: isHighlighted ? 1.75 : 0.9
            )
    }
}

// MARK: - Inline Resume Permission Card

struct PendingPermissionCardView: View {
    let request: PendingRunRequest
    let payload: PermissionRequestPayload
    let submissionState: PendingRequestSubmissionState
    let isHighlighted: Bool
    let isOffline: Bool
    let onDecide: (PermissionDecision) -> Void

    @State private var isArgumentsExpanded: Bool = false

    private var isAnswered: Bool {
        request.status == .answered || submissionState.answeredRecord != nil
    }

    private var isSubmitting: Bool {
        submissionState.isSubmitting
    }

    private var chosenDecision: PermissionDecision? {
        submissionState.answeredRecord?.permissionDecision
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            Text(descriptionText)
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            toolNameBadge

            if let formattedArgs = payload.formattedArgumentsJSON {
                DisclosureGroup(isExpanded: $isArgumentsExpanded) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        Text(formattedArgs)
                            .font(.caption.monospaced())
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(10)
                    }
                    .background(KorgiTheme.background, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
                    )
                    .padding(.top, 6)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "curlybraces")
                            .font(.caption)
                        Text(NSLocalizedString("chat.hitl.permission.arguments", comment: ""))
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(KorgiTheme.textSecondary)
                }
                .tint(KorgiTheme.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.6)
                )
                .accessibilityIdentifier("chat.pending_permission.\(request.id).arguments")
            } else {
                Text(NSLocalizedString("chat.hitl.permission.no_arguments", comment: ""))
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
            }

            if let errorMessage = submissionState.errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            }

            if !isAnswered {
                actionButtons
            }
        }
        .padding(14)
        .background(cardBackground)
        .overlay(cardBorder)
        .shadow(
            color: isHighlighted ? Color.orange.opacity(0.18) : Color.black.opacity(0.04),
            radius: isHighlighted ? 12 : 6,
            y: 2
        )
        .animation(.easeInOut(duration: 0.25), value: isHighlighted)
        .animation(.easeInOut(duration: 0.2), value: isAnswered)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.pending_permission.\(request.id)")
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: headerIconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(headerTint)
                .accessibilityHidden(true)

            Text(NSLocalizedString("chat.pending_request.permission_title", comment: ""))
                .font(.caption.weight(.semibold))
                .foregroundStyle(headerTint)

            Spacer(minLength: 8)

            statusBadge
        }
    }

    private var headerIconName: String {
        switch chosenDecision {
        case .allow: "checkmark.shield.fill"
        case .deny: "xmark.shield.fill"
        case nil: "lock.shield.fill"
        }
    }

    private var headerTint: Color {
        switch chosenDecision {
        case .allow: .green
        case .deny: .red
        case nil: .orange
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        if let decision = chosenDecision {
            let isAllow = decision == .allow
            Text(
                isAllow
                    ? NSLocalizedString("chat.hitl.permission.status.allowed", comment: "")
                    : NSLocalizedString("chat.hitl.permission.status.denied", comment: "")
            )
            .font(.caption2.weight(.semibold))
            .foregroundStyle(isAllow ? Color.green : Color.red)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background((isAllow ? Color.green : Color.red).opacity(0.14), in: Capsule())
        } else if request.status == .answered {
            Text(NSLocalizedString("chat.hitl.status.answered", comment: ""))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Color.green.opacity(0.14), in: Capsule())
        } else if isSubmitting {
            HStack(spacing: 4) {
                ProgressView().controlSize(.mini)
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

    private var descriptionText: String {
        if payload.isInterruptedMCPToolCall {
            return NSLocalizedString("chat.hitl.permission.interrupted_description", comment: "")
        }
        return NSLocalizedString("chat.hitl.permission.default_description", comment: "")
    }

    private var toolNameBadge: some View {
        HStack(spacing: 8) {
            Image(systemName: "wrench.and.screwdriver")
                .font(.caption)
                .foregroundStyle(KorgiTheme.textSecondary)
                .accessibilityHidden(true)

            Text(payload.toolName)
                .font(.footnote.monospaced().weight(.semibold))
                .foregroundStyle(KorgiTheme.textPrimary)
                .textSelection(.enabled)
                .lineLimit(2)

            Spacer(minLength: 4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.6)
        )
    }

    private var actionButtons: some View {
        HStack(spacing: 10) {
            Button {
                onDecide(.deny)
            } label: {
                HStack(spacing: 6) {
                    Group {
                        if submissionState.submittingDecision == .deny {
                            ProgressView()
                                .controlSize(.small)
                        } else {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.bold))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text(NSLocalizedString("chat.hitl.permission.deny", comment: ""))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.red)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color.red.opacity(0.35), lineWidth: 0.9)
                )
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting || isOffline)
            .accessibilityIdentifier("chat.pending_permission.\(request.id).deny")

            Button {
                onDecide(.allow)
            } label: {
                HStack(spacing: 6) {
                    Group {
                        if submissionState.submittingDecision == .allow {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 16, height: 16)
                    Text(NSLocalizedString("chat.hitl.permission.allow", comment: ""))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(
                    (isSubmitting || isOffline) ? KorgiTheme.textMuted.opacity(0.45) : KorgiTheme.primary,
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting || isOffline)
            .accessibilityIdentifier("chat.pending_permission.\(request.id).allow")
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(isHighlighted ? Color.orange.opacity(0.14) : KorgiTheme.surface)
    }

    private var cardBorder: some View {
        let strokeColor: Color = if isHighlighted {
            Color.orange.opacity(0.85)
        } else if let decision = chosenDecision {
            (decision == .allow ? Color.green : Color.red).opacity(0.35)
        } else {
            Color.orange.opacity(0.45)
        }
        return RoundedRectangle(cornerRadius: 16, style: .continuous)
            .stroke(strokeColor, lineWidth: isHighlighted ? 1.75 : 0.9)
    }
}

// MARK: - Wrapping Chip Layout

struct WrapFlowLayout: Layout {
    var horizontalSpacing: CGFloat = 8
    var verticalSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var lineHeight: CGFloat = 0
        var totalWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil))
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            lineHeight = max(lineHeight, size.height)
            currentX += size.width
            totalWidth = max(totalWidth, currentX)
            currentX += horizontalSpacing
        }

        return CGSize(
            width: maxWidth.isFinite ? maxWidth : totalWidth,
            height: currentY + lineHeight
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX = bounds.minX
        var currentY = bounds.minY
        var lineHeight: CGFloat = 0

        for subview in subviews {
            let maxItemWidth = bounds.width
            let size = subview.sizeThatFits(ProposedViewSize(width: maxItemWidth, height: nil))
            if currentX > bounds.minX && currentX + size.width > bounds.maxX {
                currentX = bounds.minX
                currentY += lineHeight + verticalSpacing
                lineHeight = 0
            }
            subview.place(
                at: CGPoint(x: currentX, y: currentY),
                proposal: ProposedViewSize(width: min(size.width, maxItemWidth), height: size.height)
            )
            lineHeight = max(lineHeight, size.height)
            currentX += size.width + horizontalSpacing
        }
    }
}

// MARK: - Docked Permission Card (Above Composer)

struct DockedPermissionCardView: View {
    let request: PendingRunRequest
    let payload: PermissionRequestPayload
    let currentIndex: Int
    let totalPendingCount: Int
    let isBotChat: Bool
    let botName: String?
    let isIncognito: Bool
    let isHighlighted: Bool
    let submissionState: PendingRequestSubmissionState
    let isOffline: Bool
    let onDecide: (PermissionDecision, PermissionApprovalScope) -> Void

    @State private var isDetailsExpanded: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isSubmitting: Bool {
        submissionState.isSubmitting
    }

    private var supportsScopedTrust: Bool {
        payload.isMcpToolApproval && payload.serverId != nil
    }

    private var hasExpandableDetails: Bool {
        payload.formattedArgumentsJSON != nil || payload.driftReason != nil
    }

    private var accentColor: Color {
        (payload.destructiveHint || payload.isMcpToolSchemaDrift) ? .red : .orange
    }

    private var targetBotName: String? {
        if let payloadBotName = payload.botName, !payloadBotName.isEmpty {
            return payloadBotName
        }
        if isBotChat, let botName, !botName.isEmpty {
            return botName
        }
        return nil
    }

    private var menuScopes: [PermissionApprovalScope] {
        PermissionScopePolicy.menuScopes(
            payload: payload,
            isBotChat: isBotChat,
            isIncognito: isIncognito
        )
    }

    private var contextualScope: PermissionApprovalScope {
        PermissionScopePolicy.defaultMenuScope(
            payload: payload,
            isBotChat: isBotChat,
            isIncognito: isIncognito
        )
    }

    private var botScopeLabel: String {
        if let targetBotName {
            return String(
                format: NSLocalizedString("chat.hitl.permission.allow_for_bot", comment: ""),
                targetBotName
            )
        }
        return NSLocalizedString("chat.hitl.permission.allow_for_this_bot", comment: "")
    }

    private func label(for scope: PermissionApprovalScope) -> String {
        switch scope {
        case .bot:
            return botScopeLabel
        case .chat:
            return NSLocalizedString("chat.hitl.permission.allow_in_chat", comment: "")
        case .server:
            return serverAllowLabel
        case .once:
            return NSLocalizedString("chat.hitl.permission.once", comment: "")
        }
    }

    private func iconName(for scope: PermissionApprovalScope) -> String {
        switch scope {
        case .bot:
            return "sparkles"
        case .chat:
            return "bubble.left.and.bubble.right"
        case .server:
            return "checkmark.shield"
        case .once:
            return "checkmark"
        }
    }

    private var contextualScopeLabel: String {
        label(for: contextualScope)
    }

    private var hasAlternateScopeChoices: Bool {
        menuScopes.count > 1
    }

    private var delegationLabel: String? {
        if payload.isDelegatedByBotConsult, let consultedName = payload.botName, !consultedName.isEmpty {
            return String(
                format: NSLocalizedString("chat.hitl.permission.requested_by_bot", comment: ""),
                consultedName
            )
        }
        if payload.isDelegatedBySubagent {
            return NSLocalizedString("chat.hitl.permission.requested_by_subagent", comment: "")
        }
        return nil
    }

    private var serverAllowLabel: String {
        if let serverLabel = payload.displayServerLabel {
            return String(
                format: NSLocalizedString("chat.hitl.permission.always_allow_named_server", comment: ""),
                serverLabel
            )
        }
        return NSLocalizedString("chat.hitl.permission.always_allow_server", comment: "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerRow

            if let subtitle = statusSubtitle {
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(payload.isMcpToolSchemaDrift ? .red : KorgiTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isDetailsExpanded && hasExpandableDetails {
                Divider()
                    .overlay(KorgiTheme.border.opacity(0.55))

                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if let driftReason = payload.driftReason {
                            Text(driftReason)
                                .font(.caption)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if let formattedArgs = payload.formattedArgumentsJSON {
                            Text(formattedArgs)
                                .font(.caption.monospaced())
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 180)
                .background(KorgiTheme.background.opacity(0.85), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
                )
            }

            if let errorMessage = submissionState.errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                        .padding(.top, 1)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            actionButtons
        }
        .padding(12)
        .background {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(KorgiTheme.surface.opacity(0.82))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(accentColor.opacity(isHighlighted ? 0.9 : 0.45), lineWidth: isHighlighted ? 1.8 : 1)
        )
        .shadow(
            color: isHighlighted ? accentColor.opacity(0.24) : .black.opacity(0.08),
            radius: isHighlighted ? 14 : 12,
            y: 3
        )
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: isHighlighted)
        .onChange(of: request.id) { _, _ in
            isDetailsExpanded = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.docked_permission.\(request.id)")
    }

    private var headerRow: some View {
        HStack(spacing: 8) {
            Image(systemName: payload.destructiveHint || payload.isMcpToolSchemaDrift ? "exclamationmark.shield.fill" : "lock.shield.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if let serverLabel = payload.displayServerLabel {
                        Text(serverLabel)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .lineLimit(1)
                        Text("·")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textMuted)
                    }
                    Text(payload.displayToolLabel)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                if payload.destructiveHint || delegationLabel != nil {
                    HStack(spacing: 6) {
                        if let delegationLabel {
                            Text(delegationLabel)
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(KorgiTheme.textSecondary)
                                .lineLimit(1)
                        }
                        if payload.destructiveHint {
                            Text(NSLocalizedString("settings.mcp.tool.badge.destructive", comment: ""))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if totalPendingCount > 1 {
                Text("\(currentIndex + 1)/\(totalPendingCount)")
                    .font(.caption2.monospacedDigit().weight(.semibold))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
            }

            if hasExpandableDetails {
                Button {
                    withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                        isDetailsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(NSLocalizedString("chat.hitl.permission.args", comment: ""))
                            .font(.caption2.weight(.semibold))
                        Image(systemName: isDetailsExpanded ? "chevron.down" : "chevron.up")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(KorgiTheme.surfaceSubtle, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("chat.docked_permission.\(request.id).args_toggle")
            }
        }
    }

    private var statusSubtitle: String? {
        if payload.isMcpToolSchemaDrift {
            return NSLocalizedString("chat.hitl.permission.schema_drift_subtitle", comment: "")
        }
        if payload.isInterruptedMCPToolCall {
            return NSLocalizedString("chat.hitl.permission.interrupted_description", comment: "")
        }
        return nil
    }

    private var actionButtons: some View {
        HStack(spacing: 8) {
            Button {
                onDecide(.deny, .once)
            } label: {
                Group {
                    if submissionState.submittingDecision == .deny {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(NSLocalizedString("chat.hitl.permission.deny", comment: ""))
                            .font(.footnote.weight(.semibold))
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(.red)
                .padding(.horizontal, 12)
                .frame(minHeight: 38)
                .frame(maxWidth: supportsScopedTrust ? nil : .infinity)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .stroke(Color.red.opacity(0.32), lineWidth: 0.85)
                )
            }
            .buttonStyle(.plain)
            .disabled(isSubmitting || isOffline)
            .accessibilityIdentifier("chat.docked_permission.\(request.id).deny")

            if supportsScopedTrust {
                Button {
                    onDecide(.allow, .once)
                } label: {
                    Text(NSLocalizedString("chat.hitl.permission.once", comment: ""))
                        .font(.footnote.weight(.semibold))
                        .lineLimit(1)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.85)
                        )
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting || isOffline)
                .accessibilityIdentifier("chat.docked_permission.\(request.id).allow_once")

                Menu {
                    ForEach(menuScopes, id: \.self) { scope in
                        Button {
                            onDecide(.allow, scope)
                        } label: {
                            Label(label(for: scope), systemImage: iconName(for: scope))
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        if submissionState.submittingDecision == .allow {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Text(contextualScopeLabel)
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                            if hasAlternateScopeChoices {
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                            }
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        (isSubmitting || isOffline) ? KorgiTheme.textMuted.opacity(0.45) : KorgiTheme.primary,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                } primaryAction: {
                    onDecide(.allow, contextualScope)
                }
                .disabled(isSubmitting || isOffline)
                .accessibilityIdentifier("chat.docked_permission.\(request.id).allow_scoped")
            } else {
                Button {
                    onDecide(.allow, .once)
                } label: {
                    Group {
                        if submissionState.submittingDecision == .allow {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Text(NSLocalizedString("chat.hitl.permission.allow", comment: ""))
                                .font(.footnote.weight(.semibold))
                                .lineLimit(1)
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .background(
                        (isSubmitting || isOffline) ? KorgiTheme.textMuted.opacity(0.45) : KorgiTheme.primary,
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting || isOffline)
                .accessibilityIdentifier("chat.docked_permission.\(request.id).allow")
            }
        }
    }
}
