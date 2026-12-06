import KorgiCore
import SwiftUI

/// Grok-inspired floating frosted-glass model picker overlay with blurred backdrop.
///
/// Uses a fixed-height scroll viewport and debounced filtering so typing stays 120fps
/// even when OpenRouter returns hundreds of models.
struct ModelPickerOverlay: View {
    let models: ModelList?
    let selectedModelId: String?
    let defaultModelId: String?
    let isBotDefault: Bool
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var query: String = ""
    @State private var displayedModels: [ModelOption] = []
    @State private var indexedModels: [(model: ModelOption, searchBlob: String)] = []
    @FocusState private var isSearchFocused: Bool

    private var allModels: [ModelOption] {
        models?.models ?? []
    }

    private var activeId: String? {
        selectedModelId ?? defaultModelId
    }

    private var viewportHeight: CGFloat {
        let count = displayedModels.count + (shouldShowFallbackDefaultRow ? 1 : 0)
        if count == 0 { return 88 }
        return min(340, CGFloat(max(count, 1)) * 64 + 16)
    }

    private var shouldShowFallbackDefaultRow: Bool {
        guard let defaultModelId, query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return false
        }
        return !allModels.contains(where: { $0.id == defaultModelId })
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            // Static blurred backdrop (isolated from search keystrokes)
            ModelPickerBackdrop {
                isSearchFocused = false
                KeyboardDismiss.dismiss()
                onDismiss()
            }

            VStack(spacing: 0) {
                if allModels.count > 6 {
                    searchField
                }

                ScrollView {
                    LazyVStack(spacing: 4) {
                        if shouldShowFallbackDefaultRow, let defaultModelId {
                            modelRow(
                                id: defaultModelId,
                                title: shortModelName(defaultModelId),
                                subtitle: defaultModelId,
                                badge: isBotDefault
                                    ? NSLocalizedString("chat.model.badge_bot", comment: "")
                                    : NSLocalizedString("chat.model.badge_default", comment: ""),
                                isSelected: activeId == defaultModelId
                            )
                        }

                        ForEach(displayedModels) { model in
                            modelRow(
                                id: model.id,
                                title: model.name,
                                subtitle: capabilitySubtitle(for: model),
                                badge: model.id == defaultModelId
                                    ? (isBotDefault
                                        ? NSLocalizedString("chat.model.badge_bot", comment: "")
                                        : NSLocalizedString("chat.model.badge_default", comment: ""))
                                    : nil,
                                isSelected: activeId == model.id
                            )
                        }

                        if displayedModels.isEmpty && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(NSLocalizedString("chat.model.no_results", comment: ""))
                                .font(.footnote)
                                .foregroundStyle(KorgiTheme.textMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                    }
                    .padding(10)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(height: viewportHeight)
            }
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(
                        RoundedRectangle(cornerRadius: 28, style: .continuous)
                            .fill(KorgiTheme.surface.opacity(0.76))
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.85), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.16), radius: 24, y: 10)
            .padding(.horizontal, 24)
            .padding(.bottom, 86)
            .frame(maxWidth: 420)
        }
        .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom)))
        .onAppear {
            buildIndexAndInitialList()
        }
        .task(id: query) {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !trimmed.isEmpty {
                try? await Task.sleep(for: .milliseconds(120))
                if Task.isCancelled { return }
            }
            applyFilter(trimmed: trimmed)
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
            TextField(
                "",
                text: $query,
                prompt: Text(NSLocalizedString("chat.model.search", comment: ""))
                    .foregroundStyle(KorgiTheme.textMuted)
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textPrimary)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled(true)
            .focused($isSearchFocused)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("a11y.clear_search", comment: ""))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(KorgiTheme.surfaceSubtle.opacity(0.85), in: Capsule())
        .keepKeyboardOpenOnTap()
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 6)
    }

    private func buildIndexAndInitialList() {
        let ordered = orderedModels(allModels)
        indexedModels = ordered.map { model in
            (model: model, searchBlob: "\(model.name.lowercased()) \(model.id.lowercased())")
        }
        displayedModels = Array(ordered.prefix(60))
    }

    private func applyFilter(trimmed: String) {
        if trimmed.isEmpty {
            displayedModels = Array(indexedModels.prefix(60).map(\.model))
            return
        }
        let tokens = trimmed.split(separator: " ").map(String.init)
        var matches: [ModelOption] = []
        matches.reserveCapacity(40)
        for entry in indexedModels {
            if tokens.allSatisfy({ entry.searchBlob.contains($0) }) {
                matches.append(entry.model)
                if matches.count >= 50 { break }
            }
        }
        displayedModels = matches
    }

    /// Surfaces the currently selected and default models at the top of the picker.
    private func orderedModels(_ source: [ModelOption]) -> [ModelOption] {
        guard !source.isEmpty else { return [] }
        var pinned: [ModelOption] = []
        var rest: [ModelOption] = []
        rest.reserveCapacity(source.count)

        for model in source {
            if model.id == activeId || model.id == defaultModelId {
                pinned.append(model)
            } else {
                rest.append(model)
            }
        }
        pinned.sort { lhs, rhs in
            if lhs.id == activeId { return true }
            if rhs.id == activeId { return false }
            return lhs.id == defaultModelId
        }
        return pinned + rest
    }

    private func modelRow(
        id: String,
        title: String,
        subtitle: String,
        badge: String?,
        isSelected: Bool
    ) -> some View {
        Button {
            isSearchFocused = false
            onSelect(id)
        } label: {
            HStack(spacing: 14) {
                Image("OpenRouterGlyph")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 20, height: 15)
                    .foregroundStyle(isSelected ? KorgiTheme.primary : KorgiTheme.textSecondary)
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)

                        if let badge {
                            Text(badge)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(KorgiTheme.primary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(KorgiTheme.primarySoft, in: Capsule())
                        }
                    }

                    Text(subtitle)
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
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isSelected ? KorgiTheme.surfaceSubtle : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func capabilitySubtitle(for model: ModelOption) -> String {
        var parts: [String] = []
        if let price = formattedPricing(model.pricing) {
            parts.append(price)
        }
        if let ctx = model.contextLength, ctx > 0 {
            let label = ctx >= 1000
                ? String(format: NSLocalizedString("chat.model.ctx_k", comment: ""), ctx / 1000)
                : String(format: NSLocalizedString("chat.model.ctx", comment: ""), ctx)
            parts.append(label)
        }
        if model.capabilities.reasoning { parts.append(NSLocalizedString("chat.model.cap.reasoning", comment: "")) }
        if model.capabilities.tools { parts.append(NSLocalizedString("chat.model.cap.tools", comment: "")) }
        if model.capabilities.images { parts.append(NSLocalizedString("chat.model.cap.vision", comment: "")) }
        return parts.isEmpty ? model.id : parts.joined(separator: " · ")
    }

    private func formattedPricing(_ pricing: ModelPricing) -> String? {
        guard let prompt = pricing.prompt, let completion = pricing.completion else {
            return nil
        }
        if prompt == 0 && completion == 0 {
            return NSLocalizedString("chat.model.price_free", comment: "")
        }
        return "\(formatUSD(prompt))/\(formatUSD(completion))"
    }

    private func formatUSD(_ value: Double) -> String {
        if value == 0 {
            return "$0"
        }
        if value >= 10 || value.truncatingRemainder(dividingBy: 1) == 0 {
            let rounded = (value * 100).rounded() / 100
            if rounded.truncatingRemainder(dividingBy: 1) == 0 {
                return String(format: "$%.0f", rounded)
            }
            return String(format: "$%.2f", rounded)
        }
        if value < 0.01 {
            return String(format: "$%.3f", value)
        }
        let formatted = String(format: "%.2f", value)
        let trimmed = formatted.hasSuffix("0") ? String(formatted.dropLast()) : formatted
        return "$\(trimmed)"
    }

    private func shortModelName(_ modelId: String) -> String {
        modelId.split(separator: "/").last.map(String.init) ?? modelId
    }
}

private struct ModelPickerBackdrop: View, Equatable {
    let onDismiss: () -> Void

    nonisolated static func == (lhs: ModelPickerBackdrop, rhs: ModelPickerBackdrop) -> Bool {
        true
    }

    var body: some View {
        Rectangle()
            .fill(.ultraThinMaterial)
            .opacity(0.82)
            .overlay(Color.black.opacity(0.10))
            .ignoresSafeArea()
            .onTapGesture(perform: onDismiss)
    }
}
