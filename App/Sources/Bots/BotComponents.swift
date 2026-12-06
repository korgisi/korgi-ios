import KorgiCore
import SwiftUI

/// Circular avatar badge for a Korgi bot: renders its emoji/icon token or a warm sparkle glyph fallback.
struct BotAvatarCircle: View {
    let avatar: String?
    var size: CGFloat = 44

    private var trimmedAvatar: String? {
        let trimmed = avatar?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    var body: some View {
        Group {
            if let emoji = trimmedAvatar {
                Text(emoji)
                    .font(.system(size: size * 0.52))
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(KorgiTheme.primary)
            }
        }
        .frame(width: size, height: size)
        .background(KorgiTheme.primarySoft, in: Circle())
        .overlay(
            Circle().stroke(KorgiTheme.primary.opacity(0.22), lineWidth: 0.7)
        )
        .accessibilityHidden(true)
    }
}

/// Compact pill showing a bot's preferred OpenRouter model or "Server default".
struct BotModelBadgeView: View {
    let modelId: String?
    let availableModels: ModelList?

    private var resolvedLabel: String {
        guard let modelId, !modelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return NSLocalizedString("bots.model.server_default", comment: "")
        }
        if let option = availableModels?.models.first(where: { $0.id == modelId }) {
            return option.name
        }
        return ModelProviderInfo.shortModelName(for: modelId)
    }

    private var isCustomModel: Bool {
        guard let modelId else { return false }
        return !modelId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        HStack(spacing: 5) {
            if let modelId, isCustomModel {
                ModelProviderGlyphView(modelId: modelId, isHighlighted: true, size: 16)
            } else {
                Image("OpenRouterGlyph")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 12, height: 9)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .accessibilityHidden(true)
            }

            Text(resolvedLabel)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(isCustomModel ? KorgiTheme.primary : KorgiTheme.textSecondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            isCustomModel ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
            in: Capsule()
        )
        .overlay(
            Capsule().stroke(
                isCustomModel ? KorgiTheme.primary.opacity(0.25) : KorgiTheme.border.opacity(0.55),
                lineWidth: 0.6
            )
        )
    }
}

/// Shared helper for formatting bot API errors strictly by `ApiErrorCode`.
enum BotAPIErrorFormatter {
    static func resetErrorMessage(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return NSLocalizedString("bots.error.reset_active_run", comment: "")
            case .notFound:
                return NSLocalizedString("bots.error.not_found", comment: "")
            default:
                return NSLocalizedString("bots.error.reset", comment: "")
            }
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("bots.error.reset", comment: "")
        }
    }

    static func deleteErrorMessage(for error: KorgiAPIError) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return NSLocalizedString("bots.error.delete_active_run", comment: "")
            case .notFound:
                return NSLocalizedString("bots.error.not_found", comment: "")
            default:
                return NSLocalizedString("bots.error.delete", comment: "")
            }
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("bots.error.delete", comment: "")
        }
    }

    static func saveErrorMessage(for error: KorgiAPIError, botName: String) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return String(
                    format: NSLocalizedString("bots.validation.duplicate_name", comment: ""),
                    botName
                )
            case .validationError, .badRequest:
                return NSLocalizedString("settings.error.validation", comment: "")
            case .notFound:
                return NSLocalizedString("bots.error.not_found", comment: "")
            default:
                return NSLocalizedString("bots.error.save", comment: "")
            }
        case .rateLimited(let retryAfterSeconds, _):
            if let seconds = retryAfterSeconds, seconds > 0 {
                return String(
                    format: NSLocalizedString("login.error.rate_limited_seconds", comment: ""),
                    seconds
                )
            }
            return NSLocalizedString("login.error.rate_limited", comment: "")
        case .unauthorized:
            return NSLocalizedString("login.session_expired", comment: "")
        case .appOutdated:
            return NSLocalizedString("update.message", comment: "")
        default:
            return NSLocalizedString("bots.error.save", comment: "")
        }
    }
}
