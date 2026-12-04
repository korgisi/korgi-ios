import KorgiCore
import SwiftUI
import UIKit

/// Per-bot detail screen: displays identity, preferred model, persona preview,
/// quick actions (Start chat, Edit, Memory, Delete), and the bot's conversations (`GET /api/v1/chats?botId=...`).
struct BotDetailView: View {
    @Bindable var controller: AppSessionController
    let initialBot: BotSummary
    let onStartChat: (BotSummary) -> Void
    let onSelectChat: (ChatListItem) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var botChats: ChatList = ChatList()
    @State private var isLoadingChats: Bool = false
    @State private var hasLoadedChats: Bool = false
    @State private var chatsLoadGeneration: Int = 0
    @State private var chatsErrorMessage: String?
    @State private var isPersonaExpanded: Bool = false
    @State private var isEditSheetPresented: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isDeleting: Bool = false
    @State private var errorMessage: String?

    private var bot: BotSummary {
        controller.cachedBots.first(where: { $0.id == initialBot.id }) ?? initialBot
    }

    private var botDoesExist: Bool {
        controller.cachedBots.contains(where: { $0.id == initialBot.id })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                heroCard

                Button {
                    triggerHaptic(.light)
                    onStartChat(bot)
                } label: {
                    Label(
                        String(format: NSLocalizedString("sidebar.bot.new_chat", comment: ""), bot.name),
                        systemImage: "square.and.pencil"
                    )
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                .accessibilityIdentifier("bots.detail.start_chat_button")

                if let persona = bot.persona,
                   !persona.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    personaPreviewCard(persona)
                }

                managementActionsCard

                conversationsSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(bot.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(NSLocalizedString("bots.action.edit_short", comment: "")) {
                    isEditSheetPresented = true
                }
                .disabled(isDeleting)
                .accessibilityIdentifier("bots.detail.edit_button")
            }
        }
        .refreshable {
            await controller.refreshBots()
            await loadBotChats()
        }
        .task(id: initialBot.id) {
            await loadBotChats()
        }
        .onChange(of: controller.lastChatUpdatedSignal) { _, _ in
            Task { await loadBotChats() }
        }
        .onChange(of: controller.cachedBots) { _, bots in
            if !bots.contains(where: { $0.id == initialBot.id }) {
                dismiss()
            }
        }
        .sheet(isPresented: $isEditSheetPresented) {
            BotEditorSheet(
                controller: controller,
                mode: .edit(bot),
                onDeleted: { _ in
                    dismiss()
                }
            )
        }
        .alert(
            NSLocalizedString("bots.delete.title", comment: ""),
            isPresented: $showDeleteConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("bots.delete.confirm", comment: ""), role: .destructive) {
                Task { await performDelete() }
            }
        } message: {
            Text(String(format: NSLocalizedString("bots.delete.message", comment: ""), bot.name))
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                BotAvatarCircle(avatar: bot.avatar, size: 56)

                VStack(alignment: .leading, spacing: 6) {
                    Text(bot.name)
                        .font(.title3.bold())
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(2)

                    BotModelBadgeView(
                        modelId: bot.defaultModelId,
                        availableModels: controller.models
                    )
                }

                Spacer()
            }

            if let description = bot.description,
               !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            {
                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
        )
    }

    // MARK: - Persona Preview

    private func personaPreviewCard(_ persona: String) -> some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.editor.section.persona", comment: "")
        ) {
            VStack(alignment: .leading, spacing: 10) {
                if isPersonaExpanded {
                    MarkdownMessageView(markdown: persona)
                } else {
                    Text(persona)
                        .font(.subheadline)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .lineLimit(4)
                }

                if persona.count > 160 || persona.contains("\n") {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            isPersonaExpanded.toggle()
                        }
                    } label: {
                        Text(
                            isPersonaExpanded
                                ? NSLocalizedString("bots.detail.persona.show_less", comment: "")
                                : NSLocalizedString("bots.detail.persona.show_more", comment: "")
                        )
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.primary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }

    // MARK: - Management Actions

    private var managementActionsCard: some View {
        SettingsSectionCard(
            title: NSLocalizedString("bots.detail.section.manage", comment: "")
        ) {
            Button {
                isEditSheetPresented = true
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "slider.horizontal.3")
                        .font(.body.weight(.medium))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 24)
                    Text(NSLocalizedString("bots.action.edit", comment: ""))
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
            .accessibilityIdentifier("bots.detail.memory_row")

            Divider().padding(.leading, 54)

            Button(role: .destructive) {
                showDeleteConfirm = true
            } label: {
                HStack(spacing: 14) {
                    if isDeleting {
                        ProgressView()
                            .controlSize(.small)
                            .frame(width: 24)
                    } else {
                        Image(systemName: "trash")
                            .font(.body.weight(.medium))
                            .foregroundStyle(.red)
                            .frame(width: 24)
                    }
                    Text(NSLocalizedString("bots.action.delete", comment: ""))
                        .font(.body)
                        .foregroundStyle(.red)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isDeleting || controller.isOffline)
            .accessibilityIdentifier("bots.detail.delete_row")
        }
    }

    // MARK: - Bot Conversations

    private var conversationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(NSLocalizedString("bots.detail.section.conversations", comment: ""))
                .font(.footnote.weight(.medium))
                .foregroundStyle(KorgiTheme.textMuted)
                .padding(.leading, 8)
                .accessibilityAddTraits(.isHeader)

            if isLoadingChats && !hasLoadedChats {
                SettingsSectionCard {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                }
            } else if let chatsErrorMessage, botChats.isEmpty {
                SettingsSectionCard {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.title3)
                            .foregroundStyle(KorgiTheme.primary)
                            .frame(width: 44, height: 44)
                            .background(KorgiTheme.primarySoft, in: Circle())

                        Text(chatsErrorMessage)
                            .font(.subheadline)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .multilineTextAlignment(.center)

                        Button(NSLocalizedString("chat.error.retry", comment: "")) {
                            Task { await loadBotChats() }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(KorgiTheme.primary)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else if botChats.isEmpty {
                SettingsSectionCard {
                    VStack(spacing: 10) {
                        Image(systemName: "bubble.left.and.text.bubble.right")
                            .font(.title3)
                            .foregroundStyle(KorgiTheme.primary)
                            .frame(width: 44, height: 44)
                            .background(KorgiTheme.primarySoft, in: Circle())

                        Text(NSLocalizedString("bots.detail.conversations.empty_title", comment: ""))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)

                        Text(
                            String(
                                format: NSLocalizedString("bots.detail.conversations.empty_subtitle", comment: ""),
                                bot.name
                            )
                        )
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                if let chatsErrorMessage {
                    SettingsStatusBanner(message: chatsErrorMessage, tone: .error)
                }

                let allItems = botChats.allItems
                SettingsSectionCard {
                    ForEach(Array(allItems.enumerated()), id: \.element.id) { index, chat in
                        Button {
                            onSelectChat(chat)
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 5) {
                                        if chat.isPinned {
                                            Image(systemName: "pin.fill")
                                                .font(.caption2)
                                                .foregroundStyle(KorgiTheme.primary)
                                        }
                                        Text(chat.title)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(KorgiTheme.textPrimary)
                                            .lineLimit(1)
                                    }

                                    Text(formattedTimestamp(chat.updatedAt))
                                        .font(.caption)
                                        .foregroundStyle(KorgiTheme.textMuted)
                                }

                                Spacer()

                                if controller.isChatWaitingInput(chat) {
                                    Image(systemName: "hand.raised.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.orange)
                                } else if controller.isChatRunning(chat.id) {
                                    ProgressView()
                                        .controlSize(.mini)
                                        .tint(KorgiTheme.primary)
                                }

                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if index < allItems.count - 1 {
                            Divider().padding(.leading, 16)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Data & Actions

    private func loadBotChats() async {
        guard botDoesExist else { return }
        chatsLoadGeneration += 1
        let expectedGeneration = chatsLoadGeneration
        isLoadingChats = true
        chatsErrorMessage = nil
        defer {
            if chatsLoadGeneration == expectedGeneration {
                isLoadingChats = false
            }
        }

        do {
            let fetched = try await controller.apiClient.listChats(botId: initialBot.id)
            guard chatsLoadGeneration == expectedGeneration else { return }
            botChats = fetched
            hasLoadedChats = true
            chatsErrorMessage = nil
        } catch let error {
            guard chatsLoadGeneration == expectedGeneration else { return }
            if error.isOfflineError,
               let serverURL = controller.activeSession?.serverURL,
               let cached = try? await controller.offlineCache.loadChatList(for: serverURL)
            {
                guard chatsLoadGeneration == expectedGeneration else { return }
                let filtered = cached.filtered(query: "", botId: initialBot.id)
                if !filtered.isEmpty {
                    botChats = filtered
                    hasLoadedChats = true
                    chatsErrorMessage = nil
                    return
                }
            }
            chatsErrorMessage = SettingsAPIErrorFormatter.message(
                for: error,
                fallbackKey: "bots.detail.conversations.error.load"
            )
        }
    }

    private func performDelete() async {
        isDeleting = true
        errorMessage = nil
        defer { isDeleting = false }

        do {
            try await controller.deleteBot(id: bot.id)
            triggerHaptic(.medium)
            dismiss()
        } catch let error {
            errorMessage = BotAPIErrorFormatter.deleteErrorMessage(for: error)
        }
    }

    private func formattedTimestamp(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
