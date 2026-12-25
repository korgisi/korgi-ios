import KorgiCore
import SwiftUI

/// Inline chat card for `data-artifact` parts rendered both live over SSE and from stored/bookmarked turns.
/// Tapping opens the interactive Artifact Canvas sheet.
struct InlineArtifactCardView: View {
    let artifact: InlineArtifactCardData
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .center, spacing: 12) {
                kindIconBadge

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .center, spacing: 6) {
                        Text(artifact.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 4)

                        Text("v\(artifact.version)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(KorgiTheme.primary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(KorgiTheme.primarySoft, in: Capsule())
                    }

                    HStack(spacing: 6) {
                        Text(artifact.kind.badgeLabel(language: artifact.language))
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(KorgiTheme.surfaceSubtle, in: Capsule())

                        if let botName = artifact.botName, !botName.isEmpty {
                            HStack(spacing: 4) {
                                if let botAvatar = artifact.botAvatar {
                                    BotAvatarCircle(avatar: botAvatar, size: 16)
                                } else {
                                    Image(systemName: "sparkles")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(KorgiTheme.primary)
                                }
                                Text(botName)
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    if let summary = artifact.summary, !summary.isEmpty {
                        Text(summary)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .padding(.top, 1)
                    }
                }

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.85), lineWidth: 0.75)
            )
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityDescription)
        .accessibilityHint(NSLocalizedString("artifacts.card.open_hint", comment: ""))
        .accessibilityIdentifier("chat.artifact.card.\(artifact.artifactId)")
    }

    private var kindIconBadge: some View {
        Image(systemName: artifact.kind.symbolName)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(KorgiTheme.primary)
            .frame(width: 36, height: 36)
            .background(KorgiTheme.primarySoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityHidden(true)
    }

    private var accessibilityDescription: String {
        var parts = [
            artifact.title,
            artifact.kind.badgeLabel(language: artifact.language),
            "v\(artifact.version)",
        ]
        if let botName = artifact.botName, !botName.isEmpty {
            parts.append(botName)
        }
        if let summary = artifact.summary, !summary.isEmpty {
            parts.append(summary)
        }
        return parts.joined(separator: ", ")
    }
}
