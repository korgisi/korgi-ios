import KorgiCore
import SwiftUI

/// Preferred default OpenRouter model picker (`GET /api/v1/models`, provider glyph + name).
struct DefaultModelSettingsView: View {
    @Bindable var controller: AppSessionController

    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    private var allModels: [ModelOption] {
        controller.models?.models ?? []
    }

    private var serverDefaultId: String? {
        controller.models?.defaultModel
    }

    private var activeModelId: String? {
        controller.effectiveDefaultModelId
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

                    if let serverDefaultId, controller.preferredDefaultModelId != nil {
                        SettingsSectionCard {
                            Button {
                                controller.setPreferredDefaultModel(nil)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(KorgiTheme.primary)
                                        .frame(width: 28)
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
                            footer: NSLocalizedString("settings.models.footer", comment: "")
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
        .navigationTitle(NSLocalizedString("settings.row.models", comment: ""))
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
        let isSelected = activeModelId == model.id
        let isServerDefault = serverDefaultId == model.id

        return Button {
            if isServerDefault {
                controller.setPreferredDefaultModel(nil)
            } else {
                controller.setPreferredDefaultModel(model.id)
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
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func orderedModels(_ source: [ModelOption]) -> [ModelOption] {
        var pinned: [ModelOption] = []
        var rest: [ModelOption] = []
        rest.reserveCapacity(source.count)
        for model in source {
            if model.id == activeModelId || model.id == serverDefaultId {
                pinned.append(model)
            } else {
                rest.append(model)
            }
        }
        pinned.sort { lhs, rhs in
            if lhs.id == activeModelId { return true }
            if rhs.id == activeModelId { return false }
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
