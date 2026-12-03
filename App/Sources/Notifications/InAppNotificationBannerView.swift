import KorgiCore
import SwiftUI

/// Floating in-app notification banner shown when a foreground `notification.created`
/// event arrives while the user is viewing another chat or screen.
struct InAppNotificationBannerView: View {
    let notification: NotificationDTO
    let onTap: () -> Void
    let onDismiss: () -> Void

    private var iconName: String {
        switch notification.kind {
        case .scheduledFollowUpFailed:
            "exclamationmark.triangle.fill"
        default:
            "bell.badge.fill"
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(notification.kind == .scheduledFollowUpFailed ? .orange : KorgiTheme.primary)
                .frame(width: 34, height: 34)
                .background(KorgiTheme.primarySoft, in: Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(notification.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)

                if let body = notification.body?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !body.isEmpty
                {
                    Text(body)
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 4)

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textMuted)
                    .frame(width: 26, height: 26)
                    .background(KorgiTheme.surfaceSubtle, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(NSLocalizedString("common.close", comment: ""))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.8), lineWidth: 0.75)
        )
        .shadow(color: .black.opacity(0.14), radius: 14, y: 5)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .gesture(
            DragGesture(minimumDistance: 12)
                .onEnded { value in
                    if value.translation.height < -18 {
                        onDismiss()
                    }
                }
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }
}

/// Compact bell toolbar button with unread dot / count badge.
struct NotificationsBellToolbarButton: View {
    let unreadCount: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: unreadCount > 0 ? "bell.badge" : "bell")
                    .foregroundStyle(unreadCount > 0 ? KorgiTheme.primary : KorgiTheme.textPrimary)

                if unreadCount > 0 {
                    Text(unreadCount > 99 ? "99+" : "\(unreadCount)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 15, minHeight: 15)
                        .background(KorgiTheme.primary, in: Capsule())
                        .offset(x: 7, y: -6)
                }
            }
        }
        .accessibilityLabel(
            unreadCount > 0
                ? String(format: NSLocalizedString("notifications.bell.unread_a11y", comment: ""), unreadCount)
                : NSLocalizedString("sidebar.nav.notifications", comment: "")
        )
    }
}
