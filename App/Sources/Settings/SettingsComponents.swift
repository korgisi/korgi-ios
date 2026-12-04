import KorgiCore
import SwiftUI

/// Shared rounded surface card matching Korgi's Settings visual language.
struct SettingsSectionCard<Content: View>: View {
    let title: String?
    let footer: String?
    @ViewBuilder let content: () -> Content

    init(
        title: String? = nil,
        footer: String? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title, !title.isEmpty {
                Text(title)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .padding(.leading, 8)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(spacing: 0) {
                content()
            }
            .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
            )

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textMuted)
                    .padding(.horizontal, 8)
            }
        }
    }
}

/// Provider glyph badge used in Default Model picker and Usage breakdowns.
struct ModelProviderGlyphView: View {
    let modelId: String
    var isHighlighted: Bool = false
    var size: CGFloat = 28

    private var info: ModelProviderInfo {
        ModelProviderInfo(modelId: modelId)
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(isHighlighted ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle)

            if info.isOpenRouterNative {
                Image("OpenRouterGlyph")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size * 0.62, height: size * 0.48)
                    .foregroundStyle(isHighlighted ? KorgiTheme.primary : KorgiTheme.textSecondary)
            } else {
                Text(info.monogram)
                    .font(.system(size: size * 0.44, weight: .bold, design: .rounded))
                    .foregroundStyle(isHighlighted ? KorgiTheme.primary : KorgiTheme.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            Circle()
                .stroke(
                    isHighlighted ? KorgiTheme.primary.opacity(0.35) : KorgiTheme.border.opacity(0.6),
                    lineWidth: 0.6
                )
        )
        .accessibilityHidden(true)
    }
}

/// Inline status banner for Settings sub-screens (success, info, or error).
struct SettingsStatusBanner: View {
    enum Tone {
        case success
        case info
        case error
    }

    let message: String
    let tone: Tone

    private var iconName: String {
        switch tone {
        case .success: "checkmark.circle.fill"
        case .info: "info.circle.fill"
        case .error: "exclamationmark.triangle.fill"
        }
    }

    private var accentColor: Color {
        switch tone {
        case .success: .green
        case .info: KorgiTheme.primary
        case .error: .red
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accentColor)
                .accessibilityHidden(true)

            Text(message)
                .font(.footnote)
                .foregroundStyle(KorgiTheme.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(accentColor.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(accentColor.opacity(0.28), lineWidth: 0.75)
        )
    }
}

/// Shared error mapping for Settings API operations, branching strictly on `ApiErrorCode`.
enum SettingsAPIErrorFormatter {
    static func message(for error: KorgiAPIError, fallbackKey: String) -> String {
        switch error {
        case .transport where error.isOfflineError:
            return NSLocalizedString("offline.banner", comment: "")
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
        case .serverError(_, let body):
            switch body.code {
            case .conflict:
                return NSLocalizedString("settings.error.conflict", comment: "")
            case .validationError, .badRequest:
                return NSLocalizedString("settings.error.validation", comment: "")
            case .notFound:
                return NSLocalizedString("settings.error.not_found", comment: "")
            case .upstreamError:
                return NSLocalizedString("settings.error.upstream", comment: "")
            default:
                return NSLocalizedString(fallbackKey, comment: "")
            }
        default:
            return NSLocalizedString(fallbackKey, comment: "")
        }
    }
}
