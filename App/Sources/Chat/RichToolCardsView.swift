import KorgiCore
import SwiftUI

// MARK: - Docked Compact Todo Strip (Above Composer)

struct DockedTodoStripView: View {
    let todos: [TodoItem]
    let runId: String?

    @State private var isExpanded: Bool = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var orderedTodos: [TodoItem] {
        todos.sorted {
            if $0.position != $1.position { return $0.position < $1.position }
            return $0.id < $1.id
        }
    }

    private var completedCount: Int {
        orderedTodos.filter { $0.status == .completed }.count
    }

    private var activeTotalCount: Int {
        orderedTodos.filter { $0.status != .cancelled }.count
    }

    private var allActiveCompleted: Bool {
        activeTotalCount > 0 && completedCount == activeTotalCount
    }

    /// Show priority pills only when priorities actually differentiate items.
    private var showsPriorityBadges: Bool {
        Set(orderedTodos.map(\.priority)).count > 1
    }

    private var activeStepSummary: String {
        if let active = orderedTodos.first(where: { $0.status == .inProgress }) {
            return active.content
        }
        if let nextPending = orderedTodos.first(where: { $0.status == .pending }) {
            return nextPending.content
        }
        return NSLocalizedString("chat.todo.card.title", comment: "")
    }

    private var hasInProgressStep: Bool {
        orderedTodos.contains { $0.status == .inProgress }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isExpanded {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(orderedTodos) { item in
                            todoRow(item)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
                .frame(maxHeight: 200)
                .scrollIndicators(.automatic)

                Divider()
                    .overlay(KorgiTheme.border.opacity(0.55))
            }

            Button {
                withAnimation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.08)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: hasInProgressStep ? "circle.inset.filled" : "checklist")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(allActiveCompleted ? Color.green : KorgiTheme.primary)
                        .accessibilityHidden(true)

                    Text("\(completedCount)/\(max(activeTotalCount, completedCount))")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(
                            allActiveCompleted
                                ? Color.green
                                : KorgiTheme.textSecondary
                        )
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(KorgiTheme.surfaceSubtle, in: Capsule())

                    Text("·")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .accessibilityHidden(true)

                    Text(activeStepSummary)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Image(systemName: isExpanded ? "chevron.down" : "chevron.up")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(KorgiTheme.surface.opacity(0.76))
                )
        }
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.75)
        )
        .onChange(of: runId) { _, _ in
            isExpanded = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat.todo.card")
    }

    private func todoRow(_ item: TodoItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            todoStatusGlyph(item.status)
                .padding(.top, 2)

            Text(item.content)
                .font(.footnote)
                .foregroundStyle(
                    item.status == .completed || item.status == .cancelled
                        ? KorgiTheme.textMuted
                        : KorgiTheme.textPrimary
                )
                .strikethrough(item.status == .cancelled || item.status == .completed)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if showsPriorityBadges {
                priorityBadge(item.priority)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(
            "\(GoalProgressBannerView.localizedTodoStatus(item.status)), \(ChatToolLocalizer.localizedTodoPriority(item.priority))"
        )
    }

    @ViewBuilder
    private func todoStatusGlyph(_ status: TodoStatus) -> some View {
        switch status {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green)
        case .inProgress:
            Image(systemName: "circle.inset.filled")
                .font(.caption)
                .foregroundStyle(KorgiTheme.primary)
        case .cancelled:
            Image(systemName: "xmark.circle")
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
        case .pending, .unknown:
            Image(systemName: "circle")
                .font(.caption)
                .foregroundStyle(KorgiTheme.textMuted)
        }
    }

    private func priorityBadge(_ priority: TodoPriority) -> some View {
        let tint: Color = switch priority {
        case .high: .red
        case .medium: .orange
        case .low, .unknown: KorgiTheme.textMuted
        }
        return Text(ChatToolLocalizer.localizedTodoPriority(priority))
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

// MARK: - Sources Action Button (Inline on Message Action Row) & Sheet

struct SourcesActionButton: View {
    let sources: [SourceCitation]
    let onTap: () -> Void

    private var labelText: String {
        if sources.count == 1 {
            return NSLocalizedString("chat.sources.count_one", comment: "")
        }
        return String(format: NSLocalizedString("chat.sources.count_many", comment: ""), sources.count)
    }

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Image(systemName: "link")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .accessibilityHidden(true)

                Text(labelText)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(KorgiTheme.surfaceSubtle, in: Capsule())
            .overlay(
                Capsule().stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.65)
            )
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(labelText)
        .accessibilityIdentifier("chat.sources.button")
    }
}

struct SourcesSheetView: View {
    let sources: [SourceCitation]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                ForEach(sources) { source in
                    Button {
                        if let safeURL = SafeURLPolicy.validated(source.url) {
                            openURL(safeURL)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(source.host)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.primary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(KorgiTheme.primarySoft, in: Capsule())

                                Spacer(minLength: 4)

                                Image(systemName: "arrow.up.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }

                            Text(source.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .multilineTextAlignment(.leading)

                            if let snippet = source.snippet, !snippet.isEmpty {
                                Text(snippet)
                                    .font(.caption)
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .lineLimit(3)
                                    .multilineTextAlignment(.leading)
                            }

                            Text(source.url.absoluteString)
                                .font(.caption2.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(NSLocalizedString("chat.sources.title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(NSLocalizedString("common.close", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
