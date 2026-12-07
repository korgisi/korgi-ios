import KorgiCore
import SwiftUI
import UIKit

/// Create or edit a Korgi bot (`POST /api/v1/bots`, `PATCH /api/v1/bots/{id}`, `DELETE /api/v1/bots/{id}`).
struct BotEditorSheet: View {
    enum Mode: Identifiable {
        case create
        case edit(BotSummary)

        var id: String {
            switch self {
            case .create: "create"
            case .edit(let bot): "edit-\(bot.id)"
            }
        }

        var existingBot: BotSummary? {
            switch self {
            case .create: nil
            case .edit(let bot): bot
            }
        }
    }

    @Bindable var controller: AppSessionController
    let mode: Mode
    var onSaved: (BotSummary) -> Void = { _ in }
    var onResetConversation: (BotSummary) -> Void = { _ in }
    var onDeleted: (String) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var draft: BotDraft
    @State private var personaTab: PersonaEditorTab = .write
    @State private var isSaving: Bool = false
    @State private var isResetting: Bool = false
    @State private var isDeleting: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var serverNameConflict: String?
    @State private var errorMessage: String?

    private enum PersonaEditorTab: Int, CaseIterable {
        case write
        case preview
    }

    init(
        controller: AppSessionController,
        mode: Mode,
        onSaved: @escaping (BotSummary) -> Void = { _ in },
        onResetConversation: @escaping (BotSummary) -> Void = { _ in },
        onDeleted: @escaping (String) -> Void = { _ in }
    ) {
        self.controller = controller
        self.mode = mode
        self.onSaved = onSaved
        self.onResetConversation = onResetConversation
        self.onDeleted = onDeleted
        if let bot = mode.existingBot {
            self._draft = State(initialValue: BotDraft(bot: bot))
        } else {
            self._draft = State(initialValue: BotDraft())
        }
    }

    private var editingBot: BotSummary? {
        mode.existingBot
    }

    private var validationErrors: [BotDraftValidationError] {
        draft.validate(existingBots: controller.cachedBots, editingBotId: editingBot?.id)
    }

    private var nameInlineError: String? {
        if let serverNameConflict {
            return serverNameConflict
        }
        for error in validationErrors {
            switch error {
            case .duplicateName(let existing):
                return String(
                    format: NSLocalizedString("bots.validation.duplicate_name", comment: ""),
                    existing
                )
            case .nameTooLong(let max):
                return String(
                    format: NSLocalizedString("bots.validation.name_too_long", comment: ""),
                    max
                )
            default:
                break
            }
        }
        return nil
    }

    private var isDescriptionOverLimit: Bool {
        (draft.normalizedDescription?.count ?? 0) > BotLimits.maxDescriptionChars
    }

    private var isAvatarOverLimit: Bool {
        (draft.normalizedAvatar?.count ?? 0) > BotLimits.maxAvatarChars
    }

    private var isPersonaOverLimit: Bool {
        draft.persona.count > BotLimits.maxPersonaChars
    }

    private var hasUnsavedChanges: Bool {
        guard let editingBot else { return true }
        return !draft.toUpdateRequest(from: editingBot).isEmpty
    }

    private var canSave: Bool {
        !isSaving
            && !isResetting
            && !isDeleting
            && !controller.isOffline
            && validationErrors.isEmpty
            && hasUnsavedChanges
    }

    private var selectedModelDisplayName: String {
        guard let modelId = draft.normalizedDefaultModelId else {
            return NSLocalizedString("bots.model.server_default", comment: "")
        }
        if let option = controller.models?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return ModelProviderInfo.shortModelName(for: modelId)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if controller.isOffline {
                        SettingsStatusBanner(
                            message: NSLocalizedString("offline.banner", comment: ""),
                            tone: .info
                        )
                    }

                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    }

                    livePreviewHeader
                    avatarSection
                    identitySection
                    preferredModelSection
                    personaSection

                    if let editingBot {
                        manageSection(for: editingBot)
                        deleteSection(for: editingBot)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(KorgiSunbeamBackground())
            .navigationTitle(
                editingBot == nil
                    ? NSLocalizedString("bots.editor.create_title", comment: "")
                    : NSLocalizedString("bots.editor.edit_title", comment: "")
            )
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(isSaving || isResetting || isDeleting)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(
                                editingBot == nil
                                    ? NSLocalizedString("bots.editor.create_action", comment: "")
                                    : NSLocalizedString("sidebar.rename.save", comment: "")
                            )
                            .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSave)
                    .accessibilityIdentifier("bots.editor.save_button")
                }
            }
            .alert(
                NSLocalizedString("bots.reset.title", comment: ""),
                isPresented: $showResetConfirm
            ) {
                Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
                Button(NSLocalizedString("bots.reset.confirm", comment: ""), role: .destructive) {
                    if let editingBot {
                        Task { await performReset(editingBot) }
                    }
                }
            } message: {
                Text(
                    String(
                        format: NSLocalizedString("bots.reset.message", comment: ""),
                        editingBot?.name ?? ""
                    )
                )
            }
            .alert(
                NSLocalizedString("bots.delete.title", comment: ""),
                isPresented: $showDeleteConfirm
            ) {
                Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
                Button(NSLocalizedString("bots.delete.confirm", comment: ""), role: .destructive) {
                    if let editingBot {
                        Task { await performDelete(editingBot) }
                    }
                }
            } message: {
                Text(
                    String(
                        format: NSLocalizedString("bots.delete.message", comment: ""),
                        editingBot?.name ?? ""
                    )
                )
            }
            .onChange(of: draft.name) { _, _ in
                if serverNameConflict != nil {
                    serverNameConflict = nil
                }
            }
            .task {
                if controller.models == nil {
                    _ = try? await controller.refreshModels()
                }
            }
        }
        .interactiveDismissDisabled(isSaving || isResetting || isDeleting)
        .presentationCornerRadius(32)
    }

    // MARK: - Live Preview Header

    private var livePreviewHeader: some View {
        HStack(spacing: 14) {
            BotAvatarCircle(avatar: draft.normalizedAvatar, size: 54)

            VStack(alignment: .leading, spacing: 5) {
                Text(
                    draft.trimmedName.isEmpty
                        ? NSLocalizedString("bots.editor.preview_name_fallback", comment: "")
                        : draft.trimmedName
                )
                .font(.headline)
                .foregroundStyle(draft.trimmedName.isEmpty ? KorgiTheme.textMuted : KorgiTheme.textPrimary)
                .lineLimit(1)

                BotModelBadgeView(
                    modelId: draft.normalizedDefaultModelId,
                    availableModels: controller.models
                )
            }

            Spacer()
        }
        .padding(16)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
    }

    // MARK: - Avatar / Emoji Picker

    private var avatarSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.section.avatar", comment: "")
        ) {
            VStack(alignment: .leading, spacing: 12) {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 6)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(BotAvatarPresets.emojis, id: \.self) { emoji in
                        let isSelected = draft.normalizedAvatar == emoji
                        Button {
                            draft.avatar = isSelected ? "" : emoji
                            triggerHaptic(.light)
                        } label: {
                            Text(emoji)
                                .font(.title3)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(
                                    isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .stroke(
                                            isSelected ? KorgiTheme.primary : Color.clear,
                                            lineWidth: 1.5
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(emoji)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }

                Divider()

                HStack(spacing: 10) {
                    TextField(
                        "",
                        text: $draft.avatar,
                        prompt: Text(NSLocalizedString("bots.editor.avatar_custom_placeholder", comment: ""))
                            .foregroundStyle(KorgiTheme.textMuted)
                    )
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .disabled(isSaving || isDeleting)
                    .accessibilityIdentifier("bots.editor.avatar_field")

                    if !draft.avatar.isEmpty {
                        Button {
                            draft.avatar = ""
                        } label: {
                            Text(NSLocalizedString("bots.editor.avatar_clear", comment: ""))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KorgiTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if isAvatarOverLimit {
                    Text(
                        String(
                            format: NSLocalizedString("bots.validation.avatar_too_long", comment: ""),
                            BotLimits.maxAvatarChars
                        )
                    )
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }
            .padding(16)
        }
    }

    // MARK: - Name & Specialty Description

    private var identitySection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.section.identity", comment: ""),
            footer: NSLocalizedString("bots.editor.description_footer", comment: "")
        ) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(NSLocalizedString("bots.editor.name_label", comment: ""))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                    Spacer()
                    if draft.trimmedName.count > BotLimits.maxNameChars - 20 {
                        Text("\(draft.trimmedName.count) / \(BotLimits.maxNameChars)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(
                                draft.trimmedName.count > BotLimits.maxNameChars ? .red : KorgiTheme.textMuted
                            )
                    }
                }

                TextField(
                    "",
                    text: $draft.name,
                    prompt: Text(NSLocalizedString("bots.editor.name_placeholder", comment: ""))
                        .foregroundStyle(KorgiTheme.textMuted)
                )
                .font(.body)
                .foregroundStyle(KorgiTheme.textPrimary)
                .textInputAutocapitalization(.words)
                .disabled(isSaving || isDeleting)
                .accessibilityIdentifier("bots.editor.name_field")

                if let nameInlineError {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                        Text(nameInlineError)
                            .font(.caption)
                    }
                    .foregroundStyle(.red)
                    .padding(.top, 2)
                    .accessibilityIdentifier("bots.editor.name_error")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)

            Divider().padding(.leading, 16)

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(NSLocalizedString("bots.editor.description_label", comment: ""))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                    Spacer()
                    Text("\(draft.normalizedDescription?.count ?? 0) / \(BotLimits.maxDescriptionChars)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(isDescriptionOverLimit ? .red : KorgiTheme.textMuted)
                }

                TextField(
                    "",
                    text: $draft.description,
                    prompt: Text(NSLocalizedString("bots.editor.description_placeholder", comment: ""))
                        .foregroundStyle(KorgiTheme.textMuted),
                    axis: .vertical
                )
                .lineLimit(2...5)
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textPrimary)
                .disabled(isSaving || isDeleting)
                .accessibilityIdentifier("bots.editor.description_field")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
    }

    // MARK: - Preferred Model Picker

    private var preferredModelSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.section.model", comment: ""),
            footer: NSLocalizedString("bots.editor.model_footer", comment: "")
        ) {
            NavigationLink {
                BotModelPickerView(
                    controller: controller,
                    selectedModelId: $draft.defaultModelId
                )
            } label: {
                HStack(spacing: 12) {
                    if let modelId = draft.normalizedDefaultModelId {
                        ModelProviderGlyphView(modelId: modelId, isHighlighted: true, size: 30)
                    } else {
                        Image("OpenRouterGlyph")
                            .renderingMode(.template)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 18, height: 14)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .frame(width: 30, height: 30)
                            .background(KorgiTheme.surfaceSubtle, in: Circle())
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedModelDisplayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        if let modelId = draft.normalizedDefaultModelId {
                            Text(modelId)
                                .font(.caption.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        } else if let serverDefault = controller.models?.defaultModel {
                            Text(serverDefault)
                                .font(.caption.monospaced())
                                .foregroundStyle(KorgiTheme.textMuted)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving || isDeleting)
            .accessibilityIdentifier("bots.editor.model_picker_row")
        }
    }

    // MARK: - SOUL.md Markdown Persona Editor

    private var personaSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.section.persona", comment: ""),
            footer: NSLocalizedString("bots.editor.persona_footer", comment: "")
        ) {
            Picker("", selection: $personaTab) {
                Text(NSLocalizedString("bots.editor.persona.write", comment: ""))
                    .tag(PersonaEditorTab.write)
                Text(NSLocalizedString("bots.editor.persona.preview", comment: ""))
                    .tag(PersonaEditorTab.preview)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Divider()

            if personaTab == .write {
                ZStack(alignment: .topLeading) {
                    if draft.persona.isEmpty {
                        Text(NSLocalizedString("bots.editor.persona_placeholder", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }

                    TextEditor(text: $draft.persona)
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 190)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .disabled(isSaving || isDeleting)
                        .accessibilityIdentifier("bots.editor.persona_field")
                }
            } else {
                Group {
                    if draft.persona.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Text(NSLocalizedString("bots.editor.persona.preview_empty", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        MarkdownMessageView(markdown: draft.persona)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .frame(minHeight: 190, alignment: .topLeading)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }

            Divider().padding(.leading, 16)

            HStack {
                Text("SOUL.md")
                    .font(.caption.monospaced())
                    .foregroundStyle(KorgiTheme.textMuted)
                Spacer()
                Text(
                    "\(UsageCostFormatter.formatTokens(draft.persona.count, locale: controller.appLocale)) / \(UsageCostFormatter.formatTokens(BotLimits.maxPersonaChars, locale: controller.appLocale))"
                )
                .font(.caption.monospacedDigit())
                .foregroundStyle(isPersonaOverLimit ? .red : KorgiTheme.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
    }

    // MARK: - Manage & Delete Sections (Edit Mode)

    private func manageSection(for bot: BotSummary) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.detail.section.manage", comment: "")
        ) {
            NavigationLink {
                BotRoutinesView(controller: controller, bot: bot)
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "clock.arrow.2.circlepath")
                        .font(.body.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 24)
                    Text(NSLocalizedString("bots.action.manage_routines", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving || isResetting || isDeleting)
            .accessibilityIdentifier("bots.editor.routines_row")

            Divider().padding(.leading, 54)

            NavigationLink {
                MemoriesSettingsView(controller: controller, scope: .bot(bot))
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "brain.head.profile")
                        .font(.body.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 24)
                    Text(NSLocalizedString("bots.action.manage_memory", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving || isResetting || isDeleting)
            .accessibilityIdentifier("bots.editor.memory_row")

            Divider().padding(.leading, 54)

            Button {
                showResetConfirm = true
            } label: {
                HStack(spacing: 14) {
                    if isResetting {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 24)
                    } else {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.body.weight(.medium))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .frame(width: 24)
                    }
                    Text(NSLocalizedString("bots.action.reset_conversation", comment: ""))
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isSaving || isResetting || isDeleting || controller.isOffline)
            .accessibilityIdentifier("bots.editor.reset_button")
        }
    }

    private func deleteSection(for bot: BotSummary) -> some View {
        Button(role: .destructive) {
            showDeleteConfirm = true
        } label: {
            HStack(spacing: 8) {
                if isDeleting {
                    ProgressView().tint(.red)
                } else {
                    Image(systemName: "trash")
                }
                Text(NSLocalizedString("bots.action.delete", comment: ""))
                    .font(.subheadline.weight(.semibold))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
        }
        .buttonStyle(.bordered)
        .tint(.red)
        .disabled(isSaving || isResetting || isDeleting || controller.isOffline)
        .accessibilityIdentifier("bots.editor.delete_button")
    }

    // MARK: - Actions

    private func save() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        serverNameConflict = nil
        defer { isSaving = false }

        do {
            let saved: BotSummary
            if let editingBot {
                let patch = draft.toUpdateRequest(from: editingBot)
                guard !patch.isEmpty else {
                    dismiss()
                    return
                }
                saved = try await controller.updateBot(id: editingBot.id, patch)
            } else {
                saved = try await controller.createBot(draft.toCreateRequest())
            }
            triggerHaptic(.light)
            onSaved(saved)
            dismiss()
        } catch let error {
            if error.errorCode == .conflict {
                serverNameConflict = BotAPIErrorFormatter.saveErrorMessage(
                    for: error,
                    botName: draft.trimmedName
                )
            } else {
                errorMessage = BotAPIErrorFormatter.saveErrorMessage(
                    for: error,
                    botName: draft.trimmedName
                )
            }
        }
    }

    private func performReset(_ bot: BotSummary) async {
        isResetting = true
        errorMessage = nil
        defer { isResetting = false }

        do {
            let updated = try await controller.resetBotConversation(id: bot.id)
            triggerHaptic(.medium)
            onResetConversation(updated)
            dismiss()
        } catch let error {
            errorMessage = BotAPIErrorFormatter.resetErrorMessage(for: error)
        }
    }

    private func performDelete(_ bot: BotSummary) async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await controller.deleteBot(id: bot.id)
            triggerHaptic(.medium)
            onDeleted(bot.id)
            dismiss()
        } catch let error {
            errorMessage = BotAPIErrorFormatter.deleteErrorMessage(for: error)
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Bot Preferred Model Picker (OpenRouter Models + Server Default)

private struct BotModelPickerView: View {
    @Bindable var controller: AppSessionController
    @Binding var selectedModelId: String?

    @Environment(\.dismiss) private var dismiss
    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    private var allModels: [ModelOption] {
        controller.models?.models ?? []
    }

    private var serverDefaultId: String? {
        controller.models?.defaultModel
    }

    private var filteredModels: [ModelOption] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [ModelOption]
        if trimmed.isEmpty {
            base = orderedModels(allModels)
        } else {
            let tokens = trimmed.split(separator: " ").map(String.init)
            base = allModels.filter { model in
                let provider = ModelProviderInfo(modelId: model.id)
                let haystack = "\(model.name) \(model.id) \(provider.displayName)".lowercased()
                return tokens.allSatisfy { haystack.contains($0) }
            }
        }
        return Array(base.prefix(120))
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    }

                    SettingsSectionCard {
                        Button {
                            selectedModelId = nil
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                Image("OpenRouterGlyph")
                                    .renderingMode(.template)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(width: 18, height: 14)
                                    .foregroundStyle(selectedModelId == nil ? KorgiTheme.primary : KorgiTheme.textSecondary)
                                    .frame(width: 30, height: 30)
                                    .background(
                                        selectedModelId == nil ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                                        in: Circle()
                                    )

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(NSLocalizedString("bots.model.server_default", comment: ""))
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KorgiTheme.textPrimary)

                                    if let serverDefaultId {
                                        Text(serverDefaultId)
                                            .font(.caption.monospaced())
                                            .foregroundStyle(KorgiTheme.textMuted)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    } else {
                                        Text(NSLocalizedString("bots.model.server_default_subtitle", comment: ""))
                                            .font(.caption)
                                            .foregroundStyle(KorgiTheme.textMuted)
                                    }
                                }

                                Spacer()

                                if selectedModelId == nil {
                                    Image(systemName: "checkmark")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KorgiTheme.primary)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("bots.model_picker.server_default")
                    }

                    if isLoading && allModels.isEmpty {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 36)
                    } else if filteredModels.isEmpty {
                        Text(
                            allModels.isEmpty
                                ? NSLocalizedString("settings.models.empty", comment: "")
                                : NSLocalizedString("chat.model.no_results", comment: "")
                        )
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                    } else {
                        SettingsSectionCard(
                            title: NSLocalizedString("settings.models.section.available", comment: "")
                        ) {
                            ForEach(Array(filteredModels.enumerated()), id: \.element.id) { index, model in
                                modelRow(model)
                                if index < filteredModels.count - 1 {
                                    Divider().padding(.leading, 56)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await reloadModels()
            }
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("bots.editor.section.model", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if controller.models == nil {
                await reloadModels()
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
            TextField(
                "",
                text: $searchQuery,
                prompt: Text(NSLocalizedString("chat.model.search", comment: ""))
                    .foregroundStyle(KorgiTheme.textMuted)
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)

            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("a11y.clear_search", comment: ""))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 42)
        .background(KorgiTheme.surface, in: Capsule())
        .overlay(Capsule().stroke(KorgiTheme.border.opacity(0.65), lineWidth: 0.7))
        .keepKeyboardOpenOnTap()
    }

    private func modelRow(_ model: ModelOption) -> some View {
        let provider = ModelProviderInfo(modelId: model.id)
        let isSelected = selectedModelId == model.id
        let isServerDefault = serverDefaultId == model.id

        return Button {
            selectedModelId = model.id
            dismiss()
        } label: {
            HStack(spacing: 12) {
                ModelProviderGlyphView(modelId: model.id, isHighlighted: isSelected, size: 30)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(model.name)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        if isServerDefault {
                            Text(NSLocalizedString("settings.models.badge_server_default", comment: ""))
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(KorgiTheme.primary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KorgiTheme.primarySoft, in: Capsule())
                        }
                    }

                    Text(subtitle(for: model, provider: provider))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func orderedModels(_ source: [ModelOption]) -> [ModelOption] {
        var pinned: [ModelOption] = []
        var rest: [ModelOption] = []
        rest.reserveCapacity(source.count)
        for model in source {
            if model.id == selectedModelId || model.id == serverDefaultId {
                pinned.append(model)
            } else {
                rest.append(model)
            }
        }
        pinned.sort { lhs, rhs in
            if lhs.id == selectedModelId { return true }
            if rhs.id == selectedModelId { return false }
            return lhs.id == serverDefaultId
        }
        return pinned + rest
    }

    private func subtitle(for model: ModelOption, provider: ModelProviderInfo) -> String {
        var parts: [String] = [provider.displayName]
        if let pricing = formattedPricing(model.pricing) {
            parts.append(pricing)
        }
        if let ctx = model.contextLength, ctx > 0 {
            let ctxLabel = ctx >= 1000
                ? String(format: NSLocalizedString("chat.model.ctx_k", comment: ""), ctx / 1000)
                : String(format: NSLocalizedString("chat.model.ctx", comment: ""), ctx)
            parts.append(ctxLabel)
        }
        if model.capabilities.reasoning { parts.append(NSLocalizedString("chat.model.cap.reasoning", comment: "")) }
        if model.capabilities.tools { parts.append(NSLocalizedString("chat.model.cap.tools", comment: "")) }
        if model.capabilities.images { parts.append(NSLocalizedString("chat.model.cap.vision", comment: "")) }
        return parts.joined(separator: " · ")
    }

    private func formattedPricing(_ pricing: ModelPricing) -> String? {
        guard let prompt = pricing.prompt, let completion = pricing.completion else {
            return nil
        }
        if prompt == 0 && completion == 0 {
            return NSLocalizedString("chat.model.price_free", comment: "")
        }
        let p = UsageCostFormatter.formatUSD(prompt, locale: controller.appLocale)
        let c = UsageCostFormatter.formatUSD(completion, locale: controller.appLocale)
        return "\(p)/\(c)"
    }

    private func reloadModels() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await controller.refreshModels()
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(for: error, fallbackKey: "settings.models.error.load")
        }
    }
}
