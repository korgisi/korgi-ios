import KorgiCore
import SwiftUI

/// Entry screen for Korgi Bots from Settings.
/// Shows existing bots (with preferred model & summary) and explains per-bot isolation.
struct BotsSettingsEntryView: View {
    @Bindable var controller: AppSessionController

    @State private var isRefreshing: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                SettingsStatusBanner(
                    message: NSLocalizedString("settings.bots.entry_info", comment: ""),
                    tone: .info
                )

                if controller.cachedBots.isEmpty {
                    SettingsSectionCard {
                        VStack(spacing: 12) {
                            Image(systemName: "sparkles")
                                .font(.title2)
                                .foregroundStyle(KorgiTheme.primary)
                                .frame(width: 48, height: 48)
                                .background(KorgiTheme.primarySoft, in: Circle())

                            Text(NSLocalizedString("settings.bots.empty.title", comment: ""))
                                .font(.headline)
                                .foregroundStyle(KorgiTheme.textPrimary)

                            Text(NSLocalizedString("settings.bots.empty.subtitle", comment: ""))
                                .font(.subheadline)
                                .foregroundStyle(KorgiTheme.textMuted)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                    }
                } else {
                    SettingsSectionCard(
                        title: NSLocalizedString("settings.bots.section.configured", comment: "")
                    ) {
                        ForEach(Array(controller.cachedBots.enumerated()), id: \.element.id) { index, bot in
                            HStack(spacing: 12) {
                                botAvatarView(bot)

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(bot.name)
                                        .font(.body.weight(.medium))
                                        .foregroundStyle(KorgiTheme.textPrimary)
                                        .lineLimit(1)

                                    if let description = bot.description, !description.isEmpty {
                                        Text(description)
                                            .font(.caption)
                                            .foregroundStyle(KorgiTheme.textSecondary)
                                            .lineLimit(2)
                                    }

                                    if let modelId = bot.modelId {
                                        Text(ModelProviderInfo.shortModelName(for: modelId))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(KorgiTheme.textMuted)
                                            .lineLimit(1)
                                    }
                                }

                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            if index < controller.cachedBots.count - 1 {
                                Divider().padding(.leading, 62)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.bots", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            isRefreshing = true
            await controller.refreshBots()
            isRefreshing = false
        }
        .task {
            await controller.refreshBots()
        }
    }

    private func botAvatarView(_ bot: BotSummary) -> some View {
        Group {
            if let avatar = bot.avatar, !avatar.isEmpty {
                Text(avatar)
                    .font(.title3)
            } else {
                Image(systemName: "sparkles")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.primary)
            }
        }
        .frame(width: 34, height: 34)
        .background(KorgiTheme.primarySoft, in: Circle())
        .accessibilityHidden(true)
    }
}
