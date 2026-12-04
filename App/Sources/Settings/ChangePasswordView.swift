import KorgiCore
import SwiftUI

/// Change account password via `PUT /api/v1/me/password` (min 8 chars + confirmation).
struct ChangePasswordView: View {
    @Bindable var controller: AppSessionController
    @Environment(\.dismiss) private var dismiss

    @State private var currentPassword: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var signOutOtherSessions: Bool = false
    @State private var isSubmitting: Bool = false
    @State private var errorMessage: String?
    @State private var successMessage: String?
    @FocusState private var focusedField: Field?

    private enum Field {
        case current
        case new
        case confirm
    }

    private var isNewPasswordTooShort: Bool {
        !newPassword.isEmpty && newPassword.count < UserSettingsLimits.minPasswordLength
    }

    private var isNewPasswordTooLong: Bool {
        newPassword.count > UserSettingsLimits.maxPasswordLength
    }

    private var isConfirmationMismatch: Bool {
        !confirmPassword.isEmpty && confirmPassword != newPassword
    }

    private var canSubmit: Bool {
        !isSubmitting
            && !currentPassword.isEmpty
            && newPassword.count >= UserSettingsLimits.minPasswordLength
            && newPassword.count <= UserSettingsLimits.maxPasswordLength
            && confirmPassword == newPassword
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let errorMessage {
                    SettingsStatusBanner(message: errorMessage, tone: .error)
                }

                if let successMessage {
                    SettingsStatusBanner(message: successMessage, tone: .success)
                }

                SettingsSectionCard(
                    title: NSLocalizedString("settings.password.section.credentials", comment: ""),
                    footer: NSLocalizedString("settings.password.min_length_hint", comment: "")
                ) {
                    passwordRow(
                        label: NSLocalizedString("settings.password.current", comment: ""),
                        placeholder: NSLocalizedString("settings.password.current_placeholder", comment: ""),
                        text: $currentPassword,
                        field: .current,
                        contentType: .password
                    )

                    Divider().padding(.leading, 16)

                    passwordRow(
                        label: NSLocalizedString("settings.password.new", comment: ""),
                        placeholder: NSLocalizedString("settings.password.new_placeholder", comment: ""),
                        text: $newPassword,
                        field: .new,
                        contentType: .newPassword
                    )

                    if isNewPasswordTooShort {
                        inlineValidationText(NSLocalizedString("settings.password.error.too_short", comment: ""))
                    } else if isNewPasswordTooLong {
                        inlineValidationText(NSLocalizedString("settings.password.error.too_long", comment: ""))
                    }

                    Divider().padding(.leading, 16)

                    passwordRow(
                        label: NSLocalizedString("settings.password.confirm", comment: ""),
                        placeholder: NSLocalizedString("settings.password.confirm_placeholder", comment: ""),
                        text: $confirmPassword,
                        field: .confirm,
                        contentType: .newPassword
                    )

                    if isConfirmationMismatch {
                        inlineValidationText(NSLocalizedString("settings.password.error.mismatch", comment: ""))
                    }
                }

                SettingsSectionCard(
                    footer: NSLocalizedString("settings.password.sign_out_others_footer", comment: "")
                ) {
                    Toggle(isOn: $signOutOtherSessions) {
                        Text(NSLocalizedString("settings.password.sign_out_others", comment: ""))
                            .font(.body)
                            .foregroundStyle(KorgiTheme.textPrimary)
                    }
                    .tint(KorgiTheme.primary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }

                Button {
                    Task { await submit() }
                } label: {
                    HStack(spacing: 8) {
                        if isSubmitting {
                            ProgressView()
                                .tint(.white)
                        }
                        Text(
                            isSubmitting
                                ? NSLocalizedString("settings.password.saving", comment: "")
                                : NSLocalizedString("settings.password.submit", comment: "")
                        )
                        .font(.body.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                }
                .buttonStyle(.borderedProminent)
                .tint(KorgiTheme.primary)
                .disabled(!canSubmit)
                .accessibilityIdentifier("settings.password.submit_button")
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 28)
        }
        .background(KorgiSunbeamBackground())
        .navigationTitle(NSLocalizedString("settings.row.change_password", comment: ""))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func passwordRow(
        label: String,
        placeholder: String,
        text: Binding<String>,
        field: Field,
        contentType: UITextContentType
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(KorgiTheme.textMuted)
            SecureField(placeholder, text: text)
                .font(.body)
                .foregroundStyle(KorgiTheme.textPrimary)
                .textContentType(contentType)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .focused($focusedField, equals: field)
                .submitLabel(field == .confirm ? .done : .next)
                .onSubmit {
                    switch field {
                    case .current: focusedField = .new
                    case .new: focusedField = .confirm
                    case .confirm:
                        if canSubmit {
                            Task { await submit() }
                        }
                    }
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func inlineValidationText(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
    }

    private func submit() async {
        guard canSubmit else { return }
        focusedField = nil
        isSubmitting = true
        errorMessage = nil
        successMessage = nil
        defer { isSubmitting = false }

        do {
            let response = try await controller.apiClient.changePassword(
                ChangePasswordRequest(
                    currentPassword: currentPassword,
                    newPassword: newPassword,
                    signOutOtherSessions: signOutOtherSessions
                )
            )
            currentPassword = ""
            newPassword = ""
            confirmPassword = ""
            if response.signedOutSessions > 0 {
                successMessage = String(
                    format: NSLocalizedString("settings.password.success_signed_out", comment: ""),
                    response.signedOutSessions
                )
            } else {
                successMessage = NSLocalizedString("settings.password.success", comment: "")
            }
            try? await Task.sleep(for: .seconds(1.2))
            if !Task.isCancelled {
                dismiss()
            }
        } catch let error {
            errorMessage = localizedPasswordError(error)
        }
    }

    /// Branches strictly on `error.code` and validation detail field path (never on `message`).
    private func localizedPasswordError(_ error: KorgiAPIError) -> String {
        if case .serverError(_, let body) = error, body.code == .validationError {
            if let details = body.details?.arrayValue {
                for item in details {
                    let path = item["path"]?.stringValue ?? ""
                    if path.contains("currentPassword") {
                        return NSLocalizedString("settings.password.error.incorrect_current", comment: "")
                    }
                    if path.contains("newPassword") {
                        return NSLocalizedString("settings.password.error.too_short", comment: "")
                    }
                }
            }
            return NSLocalizedString("settings.password.error.validation", comment: "")
        }
        return SettingsAPIErrorFormatter.message(for: error, fallbackKey: "settings.password.error.generic")
    }
}
