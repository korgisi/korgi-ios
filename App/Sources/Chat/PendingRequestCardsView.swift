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

    private var isAnswered: Bool {
        request.status == .answered || submissionState.answeredRecord != nil
    }

    private var isSubmitting: Bool {
        submissionState.isSubmitting
    }

    private var canSubmit: Bool {
        !isOffline && !isSubmitting && !isAnswered && draft.isComplete
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            cardHeader

            if let record = submissionState.answeredRecord {
                answeredBody(record)
            } else if request.status == .answered {
                genericAnsweredBody
            } else {
                interactiveBody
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
        .accessibilityIdentifier("chat.pending_question.\(request.id)")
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

                Spacer(minLength: 8)

                Button(action: onSubmit) {
                    HStack(spacing: 6) {
                        if isSubmitting {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        }
                        Text(
                            payload.isMultiQuestion
                                ? NSLocalizedString("chat.hitl.submit_answers", comment: "")
                                : NSLocalizedString("chat.hitl.submit_answer", comment: "")
                        )
                        .font(.subheadline.weight(.semibold))
                    }
                    .foregroundStyle(canSubmit ? Color.white : KorgiTheme.textMuted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        canSubmit ? KorgiTheme.primary : KorgiTheme.surfaceSubtle,
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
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

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(isHighlighted ? Color.orange.opacity(0.14) : KorgiTheme.surface)
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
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
                    if submissionState.submittingDecision == .deny {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    Text(NSLocalizedString("chat.hitl.permission.deny", comment: ""))
                        .font(.subheadline.weight(.semibold))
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
                    if submissionState.submittingDecision == .allow {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.white)
                    } else {
                        Image(systemName: "checkmark")
                            .font(.caption.weight(.bold))
                            .accessibilityHidden(true)
                    }
                    Text(NSLocalizedString("chat.hitl.permission.allow", comment: ""))
                        .font(.subheadline.weight(.semibold))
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
            if currentX > bounds.minX && currentX + size.width > bounds.maxX + 0.5 {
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
