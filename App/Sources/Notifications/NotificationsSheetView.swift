import KorgiCore
import SwiftUI
import UIKit

/// In-app notifications sheet (`GET /api/v1/notifications`, `POST /api/v1/notifications/read`).
/// Shows unread notifications first, then newest; tapping a row marks it read and navigates to its chat.
struct NotificationsSheetView: View {
    @Bindable var controller: AppSessionController
    let onSelectNotification: (NotificationDTO) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if controller.isOffline {
                OfflineBannerView {
                    Task { await controller.refreshNotifications() }
                }
            }

            Group {
                if controller.isLoadingNotifications && controller.notifications.isEmpty {
                    NotificationsSkeletonList()
                } else if let error = controller.notificationsError, controller.notifications.isEmpty {
                    errorState(message: error)
                } else if controller.notifications.isEmpty {
                    emptyState
                } else {
                    notificationsList
                }
            }
        }
        .background(KorgiSunbeamBackground())
        .presentationCornerRadius(32)
        .presentationDragIndicator(.hidden)
        .task {
            await controller.refreshNotifications()
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        ZStack {
            Text(NSLocalizedString("notifications.title", comment: ""))
                .font(.headline.weight(.semibold))
                .foregroundStyle(KorgiTheme.textPrimary)

            HStack {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("common.close", comment: ""))

                Spacer()

                if controller.unreadNotificationCount > 0 {
                    Button {
                        triggerHaptic(.light)
                        Task { await controller.markAllNotificationsRead() }
                    } label: {
                        HStack(spacing: 5) {
                            if controller.isMarkingAllNotificationsRead {
                                ProgressView()
                                    .controlSize(.mini)
                                    .tint(KorgiTheme.primary)
                            }
                            Text(NSLocalizedString("notifications.mark_all_read", comment: ""))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(KorgiTheme.primary)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(KorgiTheme.primarySoft, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(controller.isMarkingAllNotificationsRead || controller.isOffline)
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 12)
    }

    // MARK: - List

    private var notificationsList: some View {
        List {
            ForEach(controller.notifications) { notification in
                NotificationRowCard(notification: notification) {
                    triggerHaptic(.light)
                    dismiss()
                    onSelectNotification(notification)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .contentMargins(.top, 4, for: .scrollContent)
        .contentMargins(.bottom, 24, for: .scrollContent)
        .refreshable {
            await controller.refreshNotifications()
        }
    }

    // MARK: - Empty & Error States

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 14) {
                Spacer(minLength: 96)

                Image(systemName: "bell")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 68, height: 68)
                    .background(KorgiTheme.primarySoft, in: Circle())

                Text(NSLocalizedString("notifications.empty.title", comment: ""))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .multilineTextAlignment(.center)

                Text(NSLocalizedString("notifications.empty.subtitle", comment: ""))
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .refreshable {
            await controller.refreshNotifications()
        }
    }

    private func errorState(message: String) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                Spacer(minLength: 96)

                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(KorgiTheme.primary)
                    .frame(width: 64, height: 64)
                    .background(KorgiTheme.primarySoft, in: Circle())

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(KorgiTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 300)

                Button(NSLocalizedString("chat.error.retry", comment: "")) {
                    Task { await controller.refreshNotifications() }
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)

                Spacer(minLength: 48)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .refreshable {
            await controller.refreshNotifications()
        }
    }

    private func triggerHaptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
}

// MARK: - Notification Row Card

private struct NotificationRowCard: View {
    let notification: NotificationDTO
    let onTap: () -> Void

    private var iconName: String {
        switch notification.kind {
        case .scheduledFollowUpCompleted:
            "clock.badge.checkmark"
        case .scheduledFollowUpFailed, .routineFailed:
            "exclamationmark.triangle.fill"
        case .routineCompleted:
            "clock.arrow.2.circlepath"
        case .goalCompleted, .goalPaused:
            "target"
        case .unknown(let raw):
            switch raw {
            case "input_needed": "hand.raised.fill"
            default: "bell.fill"
            }
        }
    }

    private var iconColor: Color {
        switch notification.kind {
        case .scheduledFollowUpFailed, .routineFailed, .goalPaused:
            .orange
        default:
            notification.isUnread ? KorgiTheme.primary : KorgiTheme.textSecondary
        }
    }

    private var relativeTimestamp: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: notification.createdAt, relativeTo: Date())
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: iconName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(iconColor)
                        .frame(width: 38, height: 38)
                        .background(
                            notification.isUnread ? KorgiTheme.primarySoft : KorgiTheme.surfaceSubtle,
                            in: Circle()
                        )

                    if notification.isUnread {
                        Circle()
                            .fill(KorgiTheme.primary)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(KorgiTheme.surface, lineWidth: 1.5))
                            .offset(x: 1, y: -1)
                            .accessibilityLabel(NSLocalizedString("notifications.unread_badge", comment: ""))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(notification.title)
                            .font(.subheadline.weight(notification.isUnread ? .semibold : .medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)

                        Spacer(minLength: 4)

                        Text(relativeTimestamp)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textMuted)
                            .lineLimit(1)
                    }

                    if let body = notification.body?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !body.isEmpty
                    {
                        Text(body)
                            .font(.footnote)
                            .foregroundStyle(notification.isUnread ? KorgiTheme.textSecondary : KorgiTheme.textMuted)
                            .lineLimit(3)
                            .multilineTextAlignment(.leading)
                    }
                }
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(notification.isUnread ? KorgiTheme.surface : KorgiTheme.surface.opacity(0.75))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(
                        notification.isUnread ? KorgiTheme.primary.opacity(0.28) : KorgiTheme.border.opacity(0.65),
                        lineWidth: notification.isUnread ? 1.0 : 0.75
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Loading Skeleton

private struct NotificationsSkeletonList: View {
    @State private var pulse = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { index in
                    HStack(alignment: .top, spacing: 12) {
                        Circle()
                            .fill(KorgiTheme.surfaceSubtle)
                            .frame(width: 38, height: 38)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                skeletonPill(width: index.isMultiple(of: 2) ? 160 : 120, height: 13)
                                Spacer()
                                skeletonPill(width: 40, height: 11)
                            }
                            skeletonPill(width: .infinity, height: 12)
                            skeletonPill(width: 190, height: 12)
                        }
                    }
                    .padding(14)
                    .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.75)
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .opacity(pulse ? 0.55 : 0.95)
            .animation(.easeInOut(duration: 0.95).repeatForever(autoreverses: true), value: pulse)
            .onAppear { pulse = true }
        }
        .accessibilityLabel(NSLocalizedString("notifications.loading", comment: ""))
    }

    private func skeletonPill(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: height / 2, style: .continuous)
            .fill(KorgiTheme.surfaceSubtle)
            .frame(maxWidth: width == .infinity ? .infinity : width, minHeight: height, maxHeight: height)
    }
}
