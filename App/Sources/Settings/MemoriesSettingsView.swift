import KorgiCore
import SwiftUI

/// Regular-chat memories manager (`GET / POST / PATCH / DELETE /api/v1/memory`).
struct MemoriesSettingsView: View {
    @Bindable var controller: AppSessionController

    @State private var memories: [MemoryItem] = []
    @State private var searchQuery: String = ""
    @State private var isLoading: Bool = false
    @State private var hasLoaded: Bool = false
    @State private var errorMessage: String?
    @State private var editorState: MemoryEditorState?
    @State private var memoryToDelete: MemoryItem?
    @State private var showClearAllConfirm: Bool = false
    @State private var mutationVersion: Int = 0

    private enum MemoryEditorState: Identifiable {
        case create
        case edit(MemoryItem)

        var id: String {
            switch self {
            case .create: "create"
            case .edit(let item): "edit-\(item.id)"
            }
        }
    }

    private var filteredMemories: [MemoryItem] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return memories }
        return memories.filter { $0.content.lowercased().contains(trimmed) }
    }

    private var isAtLimit: Bool {
        memories.count >= UserSettingsLimits.maxMemoriesPerUser
    }

    var body: some View {
        VStack(spacing: 0) {
            if memories.count > 4 || !searchQuery.isEmpty {
                searchBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    }

                    summaryHeader

                    if isLoading && !hasLoaded {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 44)
                    } else if filteredMemories.isEmpty {
                        emptyStateCard
                    } else {
                        SettingsSectionCard(
                            footer: NSLocalizedString("settings.memories.footer", comment: "")
                        ) {
                            ForEach(Array(filteredMemories.enumerated()), id: \.element.id) { index, item in
                                memoryRow(item)
                                if index < filteredMemories.count - 1 {
                                    Divider().padding(.leading, 16)
                                }
                            }
                        }

                        if !memories.isEmpty {
                            Button(role: .destructive) {
                                showClearAllConfirm = true
                            } label: {
                                Text(NSLocalizedString("settings.memories.clear_all", comment: ""))
                                    .font(.subheadline.weight(.medium))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                            }
                            .buttonStyle(.bordered)
                            .tint(.red)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 28)
            }
            .scrollDismissesKeyboard(.interactively)
            .refreshable {
                await loadMemories()
            }
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.memories", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorState = .create
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                }
                .disabled(isAtLimit)
                .accessibilityLabel(NSLocalizedString("settings.memories.add", comment: ""))
            }
        }
        .task {
            if !hasLoaded {
                await loadMemories()
            }
        }
        .sheet(item: $editorState) { state in
            MemoryEditorSheet(
                initialText: {
                    switch state {
                    case .create: ""
                    case .edit(let item): item.content
                    }
                }(),
                title: {
                    switch state {
                    case .create: NSLocalizedString("settings.memories.add_title", comment: "")
                    case .edit: NSLocalizedString("settings.memories.edit_title", comment: "")
                    }
                }(),
                onSave: { text in
                    switch state {
                    case .create:
                        try await createMemory(content: text)
                    case .edit(let item):
                        try await updateMemory(id: item.id, content: text)
                    }
                }
            )
        }
        .alert(
            NSLocalizedString("settings.memories.delete_title", comment: ""),
            isPresented: Binding(
                get: { memoryToDelete != nil },
                set: { if !$0 { memoryToDelete = nil } }
            )
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {
                memoryToDelete = nil
            }
            Button(NSLocalizedString("sidebar.action.delete", comment: ""), role: .destructive) {
                if let item = memoryToDelete {
                    memoryToDelete = nil
                    Task { await deleteMemory(item) }
                }
            }
        } message: {
            Text(NSLocalizedString("settings.memories.delete_message", comment: ""))
        }
        .alert(
            NSLocalizedString("settings.memories.clear_all_title", comment: ""),
            isPresented: $showClearAllConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("settings.memories.clear_all_confirm", comment: ""), role: .destructive) {
                Task { await clearAllMemories() }
            }
        } message: {
            Text(NSLocalizedString("settings.memories.clear_all_message", comment: ""))
        }
    }

    private var summaryHeader: some View {
        HStack {
            Text(NSLocalizedString("settings.memories.section.saved", comment: ""))
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textMuted)
            Spacer()
            Text("\(memories.count) / \(UserSettingsLimits.maxMemoriesPerUser)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(isAtLimit ? .orange : KorgiTheme.textMuted)
                .padding(.horizontal, 9)
                .padding(.vertical, 3)
                .background(KorgiTheme.surfaceSubtle, in: Capsule())
        }
        .padding(.horizontal, 8)
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
            TextField(
                "",
                text: $searchQuery,
                prompt: Text(NSLocalizedString("settings.memories.search", comment: ""))
                    .foregroundStyle(KorgiTheme.textMuted)
            )
            .font(.subheadline)
            .foregroundStyle(KorgiTheme.textPrimary)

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
    }

    private var emptyStateCard: some View {
        SettingsSectionCard {
            VStack(spacing: 12) {
                Image(systemName: "brain.head.profile")
                    .font(.title2)
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 48, height: 48)
                    .background(KorgiTheme.primarySoft, in: Circle())

                Text(
                    memories.isEmpty
                        ? NSLocalizedString("settings.memories.empty.title", comment: "")
                        : NSLocalizedString("settings.memories.no_results", comment: "")
                )
                .font(.headline)
                .foregroundStyle(KorgiTheme.textPrimary)

                if memories.isEmpty {
                    Text(NSLocalizedString("settings.memories.empty.subtitle", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .multilineTextAlignment(.center)

                    Button {
                        editorState = .create
                    } label: {
                        Text(NSLocalizedString("settings.memories.add", comment: ""))
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(KorgiTheme.primary)
                    .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
    }

    private func memoryRow(_ item: MemoryItem) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                editorState = .edit(item)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.content)
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(item.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(role: .destructive) {
                memoryToDelete = item
            } label: {
                Image(systemName: "trash")
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .frame(width: 36, height: 36)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("sidebar.action.delete", comment: ""))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contextMenu {
            Button {
                editorState = .edit(item)
            } label: {
                Label(NSLocalizedString("settings.memories.edit", comment: ""), systemImage: "pencil")
            }

            Button(role: .destructive) {
                memoryToDelete = item
            } label: {
                Label(NSLocalizedString("sidebar.action.delete", comment: ""), systemImage: "trash")
            }
        }
    }

    private func loadMemories() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        for attempt in 0..<2 {
            let startVersion = mutationVersion
            do {
                let fetched = try await controller.apiClient.listMemories()
                if mutationVersion == startVersion {
                    memories = fetched
                    hasLoaded = true
                    return
                }
                if attempt == 0 {
                    continue
                }
                return
            } catch let error {
                guard mutationVersion == startVersion else { return }
                errorMessage = SettingsAPIErrorFormatter.message(
                    for: error,
                    fallbackKey: "settings.memories.error.load"
                )
                return
            }
        }
    }

    private func createMemory(content: String) async throws {
        do {
            let created = try await controller.apiClient.createMemory(content: content)
            mutationVersion += 1
            memories.removeAll { $0.id == created.id }
            memories.insert(created, at: 0)
            errorMessage = nil
        } catch let error {
            if error.errorCode == .conflict {
                throw MemoryEditorError.message(NSLocalizedString("settings.memories.error.limit_reached", comment: ""))
            }
            throw MemoryEditorError.message(
                SettingsAPIErrorFormatter.message(for: error, fallbackKey: "settings.memories.error.save")
            )
        }
    }

    private func updateMemory(id: String, content: String) async throws {
        do {
            let updated = try await controller.apiClient.updateMemory(id: id, content: content)
            mutationVersion += 1
            if let index = memories.firstIndex(where: { $0.id == id }) {
                memories[index] = updated
            }
            errorMessage = nil
        } catch let error {
            throw MemoryEditorError.message(
                SettingsAPIErrorFormatter.message(for: error, fallbackKey: "settings.memories.error.save")
            )
        }
    }

    private func deleteMemory(_ item: MemoryItem) async {
        errorMessage = nil
        do {
            _ = try await controller.apiClient.deleteMemory(id: item.id)
            mutationVersion += 1
            memories.removeAll { $0.id == item.id }
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.memories.error.delete"
            )
        }
    }

    private func clearAllMemories() async {
        errorMessage = nil
        do {
            _ = try await controller.apiClient.clearMemories()
            mutationVersion += 1
            memories.removeAll()
        } catch let error {
            errorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "settings.memories.error.delete"
            )
        }
    }
}

private enum MemoryEditorError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): text
        }
    }
}

private struct MemoryEditorSheet: View {
    let initialText: String
    let title: String
    let onSave: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSaving: Bool = false
    @State private var errorMessage: String?

    init(
        initialText: String,
        title: String,
        onSave: @escaping (String) async throws -> Void
    ) {
        self.initialText = initialText
        self.title = title
        self.onSave = onSave
        self._text = State(initialValue: initialText)
    }

    private var trimmedText: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isOverLimit: Bool {
        trimmedText.count > UserSettingsLimits.maxMemoryContentChars
    }

    private var canSave: Bool {
        !isSaving && !trimmedText.isEmpty && !isOverLimit
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let errorMessage {
                        SettingsStatusBanner(message: errorMessage, tone: .error)
                    }

                    SettingsSectionCard {
                        ZStack(alignment: .topLeading) {
                            if text.isEmpty {
                                Text(NSLocalizedString("settings.memories.editor_placeholder", comment: ""))
                                    .font(.body)
                                    .foregroundStyle(KorgiTheme.textMuted)
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 16)
                                    .allowsHitTesting(false)
                            }

                            TextEditor(text: $text)
                                .font(.body)
                                .foregroundStyle(KorgiTheme.textPrimary)
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 140)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                        }

                        Divider().padding(.leading, 16)

                        HStack {
                            Spacer()
                            Text("\(trimmedText.count) / \(UserSettingsLimits.maxMemoryContentChars)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(isOverLimit ? .red : KorgiTheme.textMuted)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
                .padding(16)
            }
            .background(KorgiSunbeamBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(NSLocalizedString("common.cancel", comment: "")) {
                        dismiss()
                    }
                    .disabled(isSaving)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submit() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(NSLocalizedString("sidebar.rename.save", comment: ""))
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
        .presentationCornerRadius(28)
    }

    private func submit() async {
        guard canSave else { return }
        isSaving = true
        errorMessage = nil
        defer { isSaving = false }

        do {
            try await onSave(trimmedText)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
