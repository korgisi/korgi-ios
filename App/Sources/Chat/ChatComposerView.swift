import KorgiCore
import SwiftUI

struct ChatComposerView: View {
    @Bindable var viewModel: ChatViewModel
    let availableModels: ModelList?
    let onTapAttachment: () -> Void

    @State private var showModelPicker = false

    private var trimmedText: String {
        viewModel.composerText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var currentModelShortName: String {
        guard let modelId = viewModel.effectiveModelId else {
            return NSLocalizedString("chat.model.default", comment: "")
        }
        if let option = availableModels?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return modelId.split(separator: "/").last.map(String.init) ?? modelId
    }

    var body: some View {
        VStack(spacing: 8) {
            if !viewModel.queuedMessages.isEmpty {
                queuedMessagesStrip
            }

            VStack(spacing: 8) {
                TextField(
                    "",
                    text: $viewModel.composerText,
                    prompt: Text(
                        viewModel.isStreaming
                            ? NSLocalizedString("chat.composer.placeholder_streaming", comment: "")
                            : NSLocalizedString("chat.composer.placeholder", comment: "")
                    )
                    .foregroundStyle(KorgiTheme.textMuted),
                    axis: .vertical
                )
                .lineLimit(1...6)
                .textFieldStyle(.plain)
                .foregroundStyle(KorgiTheme.textPrimary)
                .tint(KorgiTheme.primary)
                .disabled(viewModel.isOffline)
                .padding(.horizontal, 14)
                .padding(.top, 12)

                HStack(spacing: 8) {
                    Button(action: onTapAttachment) {
                        Image(systemName: "plus")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .frame(width: 30, height: 30)
                            .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isOffline)
                    .accessibilityLabel(NSLocalizedString("chat.composer.attach", comment: ""))

                    Button {
                        showModelPicker = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "cpu")
                                .font(.caption.weight(.medium))
                            Text(currentModelShortName)
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isOffline)

                    Spacer()

                    if viewModel.isStreaming {
                        Button {
                            Task { await viewModel.stopActiveRun() }
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(KorgiTheme.surfaceSubtle, in: Circle())
                                .overlay(
                                    Circle()
                                        .stroke(KorgiTheme.border, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(NSLocalizedString("chat.composer.stop", comment: ""))
                    }

                    if !viewModel.isStreaming || !trimmedText.isEmpty {
                        let sendDisabled = trimmedText.isEmpty || viewModel.isOffline
                        if viewModel.isStreaming {
                            Menu {
                                Button {
                                    Task { await viewModel.sendCurrentMessage(mode: .steer) }
                                } label: {
                                    Label(
                                        NSLocalizedString("chat.queue_mode.steer", comment: ""),
                                        systemImage: "arrow.triangle.turn.up.right.diamond"
                                    )
                                }
                                Button {
                                    Task { await viewModel.sendCurrentMessage(mode: .queue) }
                                } label: {
                                    Label(
                                        NSLocalizedString("chat.queue_mode.queue", comment: ""),
                                        systemImage: "text.append"
                                    )
                                }
                            } label: {
                                sendButtonIcon(disabled: sendDisabled)
                            } primaryAction: {
                                Task { await viewModel.sendCurrentMessage(mode: .steer) }
                            }
                            .disabled(sendDisabled)
                            .accessibilityLabel(NSLocalizedString("chat.composer.send", comment: ""))
                        } else {
                            Button {
                                Task { await viewModel.sendCurrentMessage() }
                            } label: {
                                sendButtonIcon(disabled: sendDisabled)
                            }
                            .buttonStyle(.plain)
                            .disabled(sendDisabled)
                            .accessibilityLabel(NSLocalizedString("chat.composer.send", comment: ""))
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
            .background {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 24, style: .continuous)
                            .fill(KorgiTheme.surface.opacity(0.42))
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(
                        viewModel.isIncognito
                            ? KorgiTheme.incognito.opacity(0.55)
                            : KorgiTheme.border.opacity(0.75),
                        lineWidth: viewModel.isIncognito ? 1.25 : 0.75
                    )
            )
            .shadow(color: .black.opacity(0.08), radius: 14, y: 4)
        }
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .sheet(isPresented: $showModelPicker) {
            ModelPickerSheet(
                models: availableModels,
                selectedModelId: viewModel.selectedModelId,
                defaultLabel: viewModel.activeBot?.modelId ?? availableModels?.defaultModel
            ) { chosenId in
                showModelPicker = false
                Task { await viewModel.selectModel(chosenId) }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func sendButtonIcon(disabled: Bool) -> some View {
        Image(systemName: "arrow.up")
            .font(.subheadline.weight(.bold))
            .foregroundStyle(disabled ? KorgiTheme.textMuted : .white)
            .frame(width: 32, height: 32)
            .background(
                disabled
                    ? KorgiTheme.surfaceSubtle.opacity(0.9)
                    : KorgiTheme.primary,
                in: Circle()
            )
    }

    private var queuedMessagesStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(viewModel.queuedMessages) { queued in
                HStack(spacing: 8) {
                    Text(
                        queued.mode == .steer
                            ? NSLocalizedString("chat.queue_mode.steer_short", comment: "")
                            : NSLocalizedString("chat.queue_mode.queue_short", comment: "")
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(KorgiTheme.primarySoft, in: Capsule())

                    Text(queuedPreviewText(queued))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    Spacer()

                    Button {
                        Task { await viewModel.cancelQueuedMessage(queued) }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textSecondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(NSLocalizedString("chat.queue.cancel", comment: ""))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.7), lineWidth: 0.6)
                )
            }
        }
    }

    private func queuedPreviewText(_ message: QueuedMessage) -> String {
        let text = message.parts.compactMap { part -> String? in
            if case .text(let value) = part { return value.text }
            return nil
        }.joined(separator: " ")
        return text.isEmpty ? NSLocalizedString("chat.queue.queued_item", comment: "") : text
    }
}

private struct ModelPickerSheet: View {
    let models: ModelList?
    let selectedModelId: String?
    let defaultLabel: String?
    let onSelect: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query: String = ""

    private var filteredModels: [ModelOption] {
        let all = models?.models ?? []
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return all }
        return all.filter {
            $0.name.lowercased().contains(trimmed) || $0.id.lowercased().contains(trimmed)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if let defaultLabel {
                    Section(NSLocalizedString("chat.model.default_section", comment: "")) {
                        Button {
                            onSelect(defaultLabel)
                        } label: {
                            HStack {
                                Text(defaultLabel)
                                    .font(.subheadline.monospaced())
                                    .foregroundStyle(KorgiTheme.textPrimary)
                                Spacer()
                                if selectedModelId == nil || selectedModelId == defaultLabel {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(KorgiTheme.primary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }

                Section(NSLocalizedString("chat.model.available_section", comment: "")) {
                    ForEach(filteredModels) { model in
                        Button {
                            onSelect(model.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.name)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                    Text(model.id)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(KorgiTheme.textSecondary)
                                }
                                Spacer()
                                if selectedModelId == model.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(KorgiTheme.primary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .searchable(text: $query, prompt: NSLocalizedString("chat.model.search", comment: ""))
            .navigationTitle(NSLocalizedString("chat.model.picker_title", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.close", comment: "")) {
                        dismiss()
                    }
                }
            }
        }
    }
}
