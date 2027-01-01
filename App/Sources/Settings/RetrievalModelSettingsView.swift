import KorgiCore
import SwiftUI

/// User-editable multimodal attachment retrieval model picker (`GET / PATCH /api/v1/settings`).
struct RetrievalModelSettingsView: View {
    @Bindable var controller: AppSessionController

    @State private var searchQuery: String = ""
    @State private var loadedSettings: UserSettings?
    @State private var isLoading: Bool = false
    @State private var savingModelId: String?
    @State private var isResetting: Bool = false
    @State private var isUnsupportedByServer: Bool = false
    @State private var needsSettingsReloadAfterMutation: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?

    private var allModels: [ModelOption] {
        controller.models?.models ?? []
    }

    private var serverDefaultId: String? {
        loadedSettings?.defaultRetrievalModel
    }

    private var activeModelId: String? {
        loadedSettings?.retrievalModel ?? controller.effectiveRetrievalModelId
    }

    private var isMutating: Bool {
        savingModelId != nil || isResetting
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

                    if let successMessage {
                        SettingsStatusBanner(message: successMessage, tone: .success)
                    }

                    if isUnsupportedByServer {
                        SettingsStatusBanner(
                            message: NSLocalizedString("settings.retrieval_model.unsupported", comment: ""),
                            tone: .info
                        )
                    } else {
                        if let serverDefaultId {
                            SettingsSectionCard {
                                Button {
                                    Task { await resetToServerDefault() }
                                } label: {
                                    HStack(spacing: 12) {
                                        if isResetting {
                                            ProgressView()
                                                .controlSize(.small)
                                                .frame(width: 28)
                                        } else {
                                            Image(systemName: "arrow.counterclockwise")
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(KorgiTheme.primary)
                                                .frame(width: 28)
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(NSLocalizedString("settings.models.use_server_default", comment: ""))
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(KorgiTheme.primary)
                                            Text(serverDefaultId)
                                                .font(.caption.monospaced())
                                                .foregroundStyle(KorgiTheme.textMuted)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }
                                        Spacer()
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(isMutating)
                            }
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
                                title: NSLocalizedString("settings.models.section.available", comment: ""),
                                footer: NSLocalizedString("settings.retrieval_model.footer", comment: "")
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
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await reloadAll()
            }
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.retrieval_model", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            await reloadAll()
        }
        .onChange(of: controller.inFlightRetrievalModelMutations) { _, newCount in
            guard newCount == 0,
                  !isMutating,
                  needsSettingsReloadAfterMutation || loadedSettings == nil
            else {
                return
            }
            Task { await loadSettingsOnly() }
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
        let isSelected = activeModelId == model.id
        let isServerDefault = serverDefaultId == model.id
        let isSavingThis = savingModelId == model.id

        return Button {
            guard !isMutating else { return }
            if isSelected && !isServerDefault { return }
            Task {
                if isServerDefault {
                    await resetToServerDefault()
                } else {
                    await selectModel(model.id)
                }
            }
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

                if isSavingThis {
                    ProgressView()
                        .controlSize(.small)
                } else if isSelected {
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
        .disabled(isMutating)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func orderedModels(_ source: [ModelOption]) -> [ModelOption] {
        var pinned: [ModelOption] = []
        var multimodal: [ModelOption] = []
        var rest: [ModelOption] = []
        for model in source {
            if model.id == activeModelId || model.id == serverDefaultId {
                pinned.append(model)
            } else if model.capabilities.images {
                multimodal.append(model)
            } else {
                rest.append(model)
            }
        }
        pinned.sort { lhs, rhs in
            if lhs.id == activeModelId { return true }
            if rhs.id == activeModelId { return false }
            return lhs.id == serverDefaultId
        }
        return pinned + multimodal + rest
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
        if model.capabilities.images { parts.append(NSLocalizedString("chat.model.cap.vision", comment: "")) }
        if model.capabilities.reasoning { parts.append(NSLocalizedString("chat.model.cap.reasoning", comment: "")) }
        if model.capabilities.tools { parts.append(NSLocalizedString("chat.model.cap.tools", comment: "")) }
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

    private func reloadAll() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        await loadSettingsOnly()

        if controller.models == nil {
            do {
                _ = try await controller.refreshModels()
            } catch let error {
                if errorMessage == nil {
                    errorMessage = SettingsAPIErrorFormatter.message(
                        for: error,
                        fallbackKey: "settings.models.error.load"
                    )
                }
            }
        }
    }

    private func loadSettingsOnly() async {
        let sessionGeneration = controller.currentAuthSessionGeneration
        let startVersion = controller.retrievalModelMutationVersion
        if controller.inFlightRetrievalModelMutations > 0 {
            needsSettingsReloadAfterMutation = true
        }
        isUnsupportedByServer = false

        do {
            let settings = try await controller.apiClient.getSettings()
            guard controller.currentAuthSessionGeneration == sessionGeneration else { return }
            guard controller.retrievalModelMutationVersion == startVersion,
                  controller.inFlightRetrievalModelMutations == 0,
                  !isMutating
            else {
                needsSettingsReloadAfterMutation = true
                return
            }
            needsSettingsReloadAfterMutation = false
            loadedSettings = settings
            controller.effectiveRetrievalModelId = settings.retrievalModel
            if settings.retrievalModel == nil {
                isUnsupportedByServer = true
            }
        } catch let error {
            guard controller.currentAuthSessionGeneration == sessionGeneration else { return }
            guard controller.retrievalModelMutationVersion == startVersion,
                  controller.inFlightRetrievalModelMutations == 0,
                  !isMutating
            else {
                needsSettingsReloadAfterMutation = true
                return
            }
            needsSettingsReloadAfterMutation = false
            if error.errorCode == .notFound {
                isUnsupportedByServer = true
            } else {
                errorMessage = SettingsAPIErrorFormatter.message(
                    for: error,
                    fallbackKey: "settings.retrieval_model.error.load"
                )
            }
        }
    }

    private func selectModel(_ modelId: String) async {
        let sessionGeneration = controller.currentAuthSessionGeneration
        controller.retrievalModelMutationVersion += 1
        let requestVersion = controller.retrievalModelMutationVersion
        controller.inFlightRetrievalModelMutations += 1
        savingModelId = modelId
        errorMessage = nil
        successMessage = nil
        defer {
            savingModelId = nil
            if controller.currentAuthSessionGeneration == sessionGeneration {
                controller.inFlightRetrievalModelMutations = max(
                    0,
                    controller.inFlightRetrievalModelMutations - 1
                )
            }
        }

        do {
            let updated = try await controller.apiClient.updateSettings(
                UpdateUserSettingsRequest(retrievalModel: .set(modelId))
            )
            guard controller.currentAuthSessionGeneration == sessionGeneration,
                  controller.retrievalModelMutationVersion == requestVersion
            else {
                return
            }
            controller.retrievalModelMutationVersion += 1
            loadedSettings = updated
            controller.effectiveRetrievalModelId = updated.retrievalModel
            successMessage = NSLocalizedString("settings.retrieval_model.saved", comment: "")
        } catch let error {
            guard controller.currentAuthSessionGeneration == sessionGeneration else { return }
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.retrieval_model.error.save"
            )
        }
    }

    private func resetToServerDefault() async {
        let sessionGeneration = controller.currentAuthSessionGeneration
        controller.retrievalModelMutationVersion += 1
        let requestVersion = controller.retrievalModelMutationVersion
        controller.inFlightRetrievalModelMutations += 1
        isResetting = true
        errorMessage = nil
        successMessage = nil
        defer {
            isResetting = false
            if controller.currentAuthSessionGeneration == sessionGeneration {
                controller.inFlightRetrievalModelMutations = max(
                    0,
                    controller.inFlightRetrievalModelMutations - 1
                )
            }
        }

        do {
            let updated = try await controller.apiClient.updateSettings(
                UpdateUserSettingsRequest(retrievalModel: .resetToDefault)
            )
            guard controller.currentAuthSessionGeneration == sessionGeneration,
                  controller.retrievalModelMutationVersion == requestVersion
            else {
                return
            }
            controller.retrievalModelMutationVersion += 1
            loadedSettings = updated
            controller.effectiveRetrievalModelId = updated.retrievalModel
            successMessage = NSLocalizedString("settings.retrieval_model.saved", comment: "")
        } catch let error {
            guard controller.currentAuthSessionGeneration == sessionGeneration else { return }
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.retrieval_model.error.save"
            )
        }
    }
}
