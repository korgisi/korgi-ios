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
    @State private var selectedWardrobeCategory: WardrobeCategory = .coat
    @State private var personaTab: PersonaEditorTab = .write
    @State private var isSaving: Bool = false
    @State private var isResetting: Bool = false
    @State private var isDeleting: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var serverNameConflict: String?
    @State private var errorMessage: String?

    private enum WardrobeCategory: String, CaseIterable, Identifiable {
        case coat
        case headwear
        case eyewear
        case expression

        var id: String { rawValue }

        var localizedTitle: String {
            NSLocalizedString("bots.avatar.category.\(rawValue)", comment: "")
        }
    }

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

    private var isPersonaOverLimit: Bool {
        draft.persona.count > BotLimits.maxPersonaChars
    }

    private var currentRecipe: BotAvatarRecipe {
        BotAvatarRecipe.resolve(from: draft.avatar)
    }

    private func updateRecipe(_ mutate: (inout BotAvatarRecipe) -> Void) {
        var next = currentRecipe
        mutate(&next)
        draft.avatar = next.serialized
        triggerHaptic(.light)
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

                    heroEditorCard
                    wardrobeSection
                    preferredModelSection
                    personaSection

                    if let editingBot {
                        if !draft.approvedMcpServerIds.isEmpty {
                            approvedMcpServersSection
                        }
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

    // MARK: - Direct-Edit Hero Header

    private var heroEditorCard: some View {
        VStack(spacing: 14) {
            InteractiveBotAvatarView(
                recipe: currentRecipe,
                size: 124
            )

            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    TextField(
                        "",
                        text: $draft.name,
                        prompt: Text(NSLocalizedString("bots.editor.name_placeholder", comment: ""))
                            .foregroundStyle(KorgiTheme.textMuted)
                    )
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.leading)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .textInputAutocapitalization(.words)
                    .disabled(isSaving || isDeleting)
                    .accessibilityIdentifier("bots.editor.name_field")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(KorgiTheme.surfaceSubtle, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            nameInlineError != nil ? Color.red.opacity(0.7) : KorgiTheme.border.opacity(0.6),
                            lineWidth: 0.8
                        )
                )

                if draft.trimmedName.count > BotLimits.maxNameChars - 20 {
                    Text("\(draft.trimmedName.count) / \(BotLimits.maxNameChars)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(
                            draft.trimmedName.count > BotLimits.maxNameChars ? .red : KorgiTheme.textMuted
                        )
                }

                if let nameInlineError {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.caption)
                        Text(nameInlineError)
                            .font(.caption)
                    }
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("bots.editor.name_error")
                }
            }
        }
        .padding(16)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
    }

    // MARK: - Pixel Puppet Wardrobe

    private var wardrobeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(NSLocalizedString("bots.editor.section.avatar", comment: ""))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityAddTraits(.isHeader)

                Spacer()

                Button {
                    var next = BotAvatarRecipe.random()
                    if next == currentRecipe {
                        next = BotAvatarRecipe.random()
                    }
                    draft.avatar = next.serialized
                    triggerHaptic(.medium)
                } label: {
                    Label(
                        NSLocalizedString("bots.avatar.surprise_me", comment: ""),
                        systemImage: "dice"
                    )
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
                }
                .buttonStyle(.plain)
                .disabled(isSaving || isResetting || isDeleting)
                .accessibilityIdentifier("bots.editor.randomize_avatar_button")
            }
            .padding(.horizontal, 8)

            SettingsSectionCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 6) {
                        ForEach(WardrobeCategory.allCases) { category in
                            let isSelected = selectedWardrobeCategory == category
                            Button {
                                selectedWardrobeCategory = category
                                triggerHaptic(.light)
                            } label: {
                                Text(category.localizedTitle)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        isSelected ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                                        in: Capsule()
                                    )
                                    .overlay(
                                        Capsule().stroke(
                                            isSelected ? KorgiTheme.primary.opacity(0.45) : Color.clear,
                                            lineWidth: 1
                                        )
                                    )
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("bots.editor.wardrobe_tab.\(category.rawValue)")
                        }
                    }
                    .padding(.horizontal, 14)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            wardrobeOptionsRow
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 4)
                    }
                }
                .padding(.vertical, 14)
            }
        }
    }

    @ViewBuilder
    private var wardrobeOptionsRow: some View {
        switch selectedWardrobeCategory {
        case .coat:
            ForEach(BotAvatarRecipe.CoatPalette.allCases, id: \.self) { coat in
                let preview = BotAvatarRecipe(
                    species: currentRecipe.species,
                    coat: coat,
                    headwear: currentRecipe.headwear,
                    eyewear: currentRecipe.eyewear,
                    expression: currentRecipe.expression
                )
                wardrobeChip(
                    title: coat.localizedTitle,
                    previewRecipe: preview,
                    isSelected: currentRecipe.coat == coat,
                    accessibilityId: "bots.editor.wardrobe.coat.\(coat.rawValue)"
                ) {
                    updateRecipe { $0.coat = coat }
                }
            }
        case .headwear:
            ForEach(BotAvatarRecipe.Headwear.allCases, id: \.self) { headwear in
                let preview = BotAvatarRecipe(
                    species: currentRecipe.species,
                    coat: currentRecipe.coat,
                    headwear: headwear,
                    eyewear: currentRecipe.eyewear,
                    expression: currentRecipe.expression
                )
                wardrobeChip(
                    title: headwear.localizedTitle,
                    previewRecipe: preview,
                    isSelected: currentRecipe.headwear == headwear,
                    accessibilityId: "bots.editor.wardrobe.headwear.\(headwear.rawValue)"
                ) {
                    updateRecipe { $0.headwear = headwear }
                }
            }
        case .eyewear:
            ForEach(BotAvatarRecipe.Eyewear.allCases, id: \.self) { eyewear in
                let preview = BotAvatarRecipe(
                    species: currentRecipe.species,
                    coat: currentRecipe.coat,
                    headwear: currentRecipe.headwear,
                    eyewear: eyewear,
                    expression: currentRecipe.expression
                )
                wardrobeChip(
                    title: eyewear.localizedTitle,
                    previewRecipe: preview,
                    isSelected: currentRecipe.eyewear == eyewear,
                    accessibilityId: "bots.editor.wardrobe.eyewear.\(eyewear.rawValue)"
                ) {
                    updateRecipe { $0.eyewear = eyewear }
                }
            }
        case .expression:
            ForEach(BotAvatarRecipe.Expression.allCases, id: \.self) { expression in
                let preview = BotAvatarRecipe(
                    species: currentRecipe.species,
                    coat: currentRecipe.coat,
                    headwear: currentRecipe.headwear,
                    eyewear: currentRecipe.eyewear,
                    expression: expression
                )
                wardrobeChip(
                    title: expression.localizedTitle,
                    previewRecipe: preview,
                    isSelected: currentRecipe.expression == expression,
                    accessibilityId: "bots.editor.wardrobe.expression.\(expression.rawValue)"
                ) {
                    updateRecipe { $0.expression = expression }
                }
            }
        }
    }

    private func wardrobeChip(
        title: String,
        previewRecipe: BotAvatarRecipe,
        isSelected: Bool,
        accessibilityId: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                CorgiPuppetCanvasView(recipe: previewRecipe, isCompact: true)
                    .frame(width: 52, height: 52)
                    .background(
                        previewRecipe.coat.colors.badgeBackground,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(
                                isSelected ? KorgiTheme.primary : previewRecipe.coat.colors.badgeBorder,
                                lineWidth: isSelected ? 2 : 0.75
                            )
                    )
                    .shadow(
                        color: isSelected ? KorgiTheme.primary.opacity(0.22) : .clear,
                        radius: 5,
                        y: 1
                    )

                Text(title)
                    .font(.caption2.weight(isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                    .lineLimit(1)
            }
            .frame(width: 62)
            .contentShape(Rectangle())
            .animation(.easeInOut(duration: 0.16), value: isSelected)
        }
        .buttonStyle(.plain)
        .disabled(isSaving || isResetting || isDeleting)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier(accessibilityId)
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

    private var approvedMcpServersSection: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.approved_mcp.title", comment: ""),
            footer: NSLocalizedString("bots.editor.approved_mcp.footer", comment: "")
        ) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(
                        draft.approvedMcpServerIds.count == 1
                            ? NSLocalizedString("bots.editor.approved_mcp.count_one", comment: "")
                            : String(
                                format: NSLocalizedString("bots.editor.approved_mcp.count_many", comment: ""),
                                draft.approvedMcpServerIds.count
                            )
                    )
                    .font(.body)
                    .foregroundStyle(KorgiTheme.textPrimary)
                    Text(NSLocalizedString("bots.editor.approved_mcp.reset_hint", comment: ""))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                }

                Spacer(minLength: 8)

                Button(NSLocalizedString("bots.editor.approved_mcp.reset", comment: "")) {
                    draft.approvedMcpServerIds = []
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.red)
                .buttonStyle(.plain)
                .disabled(isSaving || isDeleting || controller.isOffline)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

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
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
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
