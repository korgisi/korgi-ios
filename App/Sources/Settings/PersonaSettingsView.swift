import KorgiCore
import SwiftUI

/// Regular-chat persona editor (`GET / PUT /api/v1/persona`).
struct PersonaSettingsView: View {
    @Bindable var controller: AppSessionController

    @State private var originalContent: String = ""
    @State private var content: String = ""
    @State private var updatedAt: Date?
    @State private var isLoading: Bool = false
    @State private var isSaving: Bool = false
    @State private var hasLoaded: Bool = false
    @State private var showClearConfirm: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @State private var mutationVersion: Int = 0

    private var isOverLimit: Bool {
        content.count > UserSettingsLimits.maxPersonaChars
    }

    private var hasUnsavedChanges: Bool {
        content != originalContent
    }

    private var canSave: Bool {
        hasLoaded && !isSaving && !isOverLimit && hasUnsavedChanges
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if let successMessage {
                    SettingsStatusBanner(message: successMessage, tone: .success)
                }

                if isLoading && !hasLoaded {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                } else {
                    SettingsSectionCard(
                        title: NSLocalizedString("settings.persona.section.instructions", comment: ""),
                        footer: NSLocalizedString("settings.persona.footer", comment: "")
                    ) {
                        ZStack(alignment: .topLeading) {
                            if content.isEmpty {
                                Text(NSLocalizedString("settings.persona.placeholder", comment: ""))
                                    .font(.body)
                                    .foregroundStyle(KorgiTheme.textMuted)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }

                            TextEditor(text: $content)
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 220)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .disabled(isSaving)
                        }

                        Divider().padding(.leading, 16)

                        HStack {
                            if let updatedAt {
                                Text(
                                    String(
                                        format: NSLocalizedString("settings.persona.updated_at", comment: ""),
                                        updatedAt.formatted(date: .abbreviated, time: .shortened)
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(KorgiTheme.textMuted)
                            }
                            Spacer()
                            Text(
                                "\(UsageCostFormatter.formatTokens(content.count, locale: controller.appLocale)) / \(UsageCostFormatter.formatTokens(UserSettingsLimits.maxPersonaChars, locale: controller.appLocale))"
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(isOverLimit ? .red : KorgiTheme.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }

                    VStack(spacing: 10) {
                        Button {
                            Task { await savePersona(content) }
                        } label: {
                            HStack(spacing: 8) {
                                if isSaving {
                                    ProgressView().tint(.white)
                                }
                                Text(
                                    isSaving
                                        ? NSLocalizedString("settings.persona.saving", comment: "")
                                        : NSLocalizedString("settings.persona.save", comment: "")
                                )
                                .font(.body.weight(.semibold))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(KorgiTheme.primary)
                        .disabled(!canSave)

                        if !originalContent.isEmpty || !content.isEmpty {
                            Button(role: .destructive) {
                                showClearConfirm = true
                            } label: {
                                Text(NSLocalizedString("settings.persona.clear", comment: ""))
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                            .disabled(isSaving)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.persona", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await loadPersona()
        }
        .task {
            if !hasLoaded {
                await loadPersona()
            }
        }
        .alert(
            NSLocalizedString("settings.persona.clear_title", comment: ""),
            isPresented: $showClearConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("settings.persona.clear_confirm", comment: ""), role: .destructive) {
                Task { await savePersona("") }
            }
        } message: {
            Text(NSLocalizedString("settings.persona.clear_message", comment: ""))
        }
    }

    private func loadPersona() async {
        let startVersion = mutationVersion
        let initialDraft = content
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let response = try await controller.apiClient.getPersona()
            guard mutationVersion == startVersion, !isSaving else { return }
            originalContent = response.content
            if !hasLoaded || content == initialDraft {
                content = response.content
            }
            updatedAt = response.updatedAt
            hasLoaded = true
        } catch let error {
            guard mutationVersion == startVersion, !isSaving else { return }
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.persona.error.load"
            )
        }
    }

    private func savePersona(_ nextContent: String) async {
        let submittedDraft = content
        mutationVersion += 1
        isSaving = true
        errorMessage = nil
        successMessage = nil
        defer { isSaving = false }

        do {
            let response = try await controller.apiClient.updatePersona(content: nextContent)
            originalContent = response.content
            if content == submittedDraft || nextContent.isEmpty {
                content = response.content
            }
            updatedAt = response.updatedAt
            hasLoaded = true
            successMessage = NSLocalizedString("settings.persona.saved", comment: "")
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.persona.error.save"
            )
        }
    }
}
