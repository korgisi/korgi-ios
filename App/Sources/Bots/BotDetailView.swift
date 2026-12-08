import KorgiCore
import SwiftUI
import UIKit

/// Per-bot detail screen in Settings: displays identity, preferred model, persona preview,
/// and quick actions (Open conversation, Edit, Memory, Reset conversation, Delete).
struct BotDetailView: View {
    @Bindable var controller: AppSessionController
    let initialBot: BotSummary
    let onOpenBot: (BotSummary) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true
    @State private var isPersonaExpanded: Bool = false
    @State private var isEditSheetPresented: Bool = false
    @State private var showResetConfirm: Bool = false
    @State private var showDeleteConfirm: Bool = false
    @State private var isResetting: Bool = false
    @State private var isDeleting: Bool = false
    @State private var errorMessage: String?

    private var bot: BotSummary {
        controller.cachedBots.first(where: { $0.id == initialBot.id }) ?? initialBot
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
                    onOpenBot(bot)
                } label: {
                    Label(
                        String(format: NSLocalizedString("bots.action.open_chat", comment: ""), bot.name),
                        systemImage: "bubble.left.and.bubble.right.fill"
                    )
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                .disabled(bot.chatId == nil && controller.isOffline)
                .accessibilityIdentifier("bots.detail.open_chat_button")

                if let persona = bot.persona,
                   !persona.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                {
                    personaPreviewCard(persona)
                }

                managementActionsCard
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
                .disabled(isDeleting || isResetting)
                .accessibilityIdentifier("bots.detail.edit_button")
            }
        }
        .refreshable {
            await controller.refreshBots()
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
            NSLocalizedString("bots.reset.title", comment: ""),
            isPresented: $showResetConfirm
        ) {
            Button(NSLocalizedString("common.cancel", comment: ""), role: .cancel) {}
            Button(NSLocalizedString("bots.reset.confirm", comment: ""), role: .destructive) {
                Task { await performReset() }
            }
        } message: {
            Text(String(format: NSLocalizedString("bots.reset.message", comment: ""), bot.name))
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

    private var heroCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                InteractiveBotAvatarView(
                    recipe: BotAvatarRecipe.resolve(from: bot.avatar),
                    size: 88
                )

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
            .accessibilityIdentifier("bots.detail.routines_row")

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
            .disabled(isResetting || isDeleting || controller.isOffline)
            .accessibilityIdentifier("bots.detail.reset_row")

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
            .disabled(isDeleting || isResetting || controller.isOffline)
            .accessibilityIdentifier("bots.detail.delete_row")
        }
    }

    private func performReset() async {
        isResetting = true
        errorMessage = nil
        defer { isResetting = false }

        do {
            _ = try await controller.resetBotConversation(id: bot.id)
            triggerHaptic(.medium)
        } catch let error {
            errorMessage = BotAPIErrorFormatter.resetErrorMessage(for: error)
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

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}
