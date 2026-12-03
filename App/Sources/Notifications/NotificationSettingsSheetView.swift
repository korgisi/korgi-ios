import KorgiCore
import SwiftUI
import UIKit

/// Notification preferences & push relay diagnostics sheet presented from Settings.
struct NotificationSettingsSheetView: View {
    @Bindable var controller: AppSessionController
    let onOpenInbox: () -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("korgi.inAppNotifications") private var inAppBannersEnabled: Bool = true

    private var serverPushEnabled: Bool {
        PushRegistrationCoordinator.isPushSupported(
            pushFeatureEnabled: controller.activeSession?.pushFeatureEnabled,
            pushConfig: controller.activeSession?.pushConfig
        ) != nil
    }

    private var permissionLabel: String {
        switch controller.pushPermissionState {
        case .authorized:
            NSLocalizedString("settings.notifications.permission.authorized", comment: "")
        case .provisional, .ephemeral:
            NSLocalizedString("settings.notifications.permission.provisional", comment: "")
        case .denied:
            NSLocalizedString("settings.notifications.permission.denied", comment: "")
        case .notDetermined:
            NSLocalizedString("settings.notifications.permission.not_determined", comment: "")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(NSLocalizedString("settings.row.notifications", comment: ""))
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
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 18)
            .padding(.bottom, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Image(systemName: "bell.badge")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundStyle(KorgiTheme.textSecondary)
                                .frame(width: 24)
                            Toggle(isOn: $inAppBannersEnabled) {
                                Text(NSLocalizedString("settings.notifications.in_app_banners", comment: ""))
                                    .font(.body)
                                    .foregroundStyle(KorgiTheme.textPrimary)
                            }
                            .tint(KorgiTheme.primary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)

                        Divider().padding(.leading, 52)

                        Button {
                            dismiss()
                            onOpenInbox()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "tray")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(KorgiTheme.textSecondary)
                                    .frame(width: 24)
                                Text(NSLocalizedString("settings.notifications.open_inbox", comment: ""))
                                    .font(.body)
                                    .foregroundStyle(KorgiTheme.textPrimary)
                                Spacer()
                                if controller.unreadNotificationCount > 0 {
                                    Text("\(controller.unreadNotificationCount)")
                                        .font(.caption2.bold())
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(KorgiTheme.primary, in: Capsule())
                                }
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(KorgiTheme.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
                    )

                    VStack(alignment: .leading, spacing: 8) {
                        Text(NSLocalizedString("settings.notifications.push_section", comment: ""))
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(KorgiTheme.textMuted)
                            .padding(.leading, 8)

                        VStack(spacing: 0) {
                            statusRow(
                                label: NSLocalizedString("settings.notifications.system_permission", comment: ""),
                                value: permissionLabel
                            )
                            Divider().padding(.leading, 16)
                            statusRow(
                                label: NSLocalizedString("settings.notifications.server_push", comment: ""),
                                value: serverPushEnabled
                                    ? (controller.isPushRegisteredOnServer
                                        ? NSLocalizedString("settings.notifications.server_push.active", comment: "")
                                        : NSLocalizedString("settings.notifications.server_push.enabled", comment: ""))
                                    : NSLocalizedString("settings.notifications.server_push.disabled", comment: "")
                            )
                        }
                        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.6)
                        )

                        Text(
                            serverPushEnabled
                                ? NSLocalizedString("settings.notifications.e2ee_note", comment: "")
                                : NSLocalizedString("settings.notifications.server_disabled_note", comment: "")
                        )
                        .font(.caption)
                        .foregroundStyle(KorgiTheme.textMuted)
                        .padding(.horizontal, 8)
                    }

                    if serverPushEnabled {
                        if controller.pushPermissionState == .notDetermined {
                            Button {
                                Task { await controller.requestPushPermissionAndRegister() }
                            } label: {
                                Text(NSLocalizedString("settings.notifications.enable_push", comment: ""))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(KorgiTheme.primary)
                        } else if controller.pushPermissionState == .denied {
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Text(NSLocalizedString("settings.notifications.open_ios_settings", comment: ""))
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                            }
                            .buttonStyle(.bordered)
                            .tint(KorgiTheme.primary)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 24)
            }
        }
        .background(KorgiSunbeamBackground())
        .presentationCornerRadius(32)
        .presentationDragIndicator(.hidden)
        .task {
            await controller.refreshPushPermissionState()
        }
    }

    private func statusRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.body)
                .foregroundStyle(KorgiTheme.textPrimary)
            Spacer()
            Text(value)
                .font(.subheadline)
                .foregroundStyle(KorgiTheme.textMuted)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }
}
