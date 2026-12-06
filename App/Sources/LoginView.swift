import KorgiCore
import SwiftUI

struct LoginView: View {
    @Bindable var controller: AppSessionController
    let serverURL: ServerURL
    let reason: LoginPromptReason?

    @State private var username: String = ""
    @State private var password: String = ""
    @State private var isSubmitting: Bool = false
    @State private var loginError: LoginError?
    @State private var cooldownRemaining: Int = 0
    @State private var cooldownTask: Task<Void, Never>?
    @FocusState private var focusedField: Field?

    private enum Field {
        case username
        case password
    }

    private var serverDisplayName: String {
        if let name = controller.verifiedServer?.info.name ?? controller.activeSession?.serverName,
           !name.isEmpty
        {
            return name
        }
        return serverURL.host
    }

    private var serverVersion: String? {
        controller.verifiedServer?.info.version ?? controller.activeSession?.serverVersion
    }

    private var canSubmit: Bool {
        !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
            && !isSubmitting
            && cooldownRemaining == 0
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    verifiedServerCard

                    if let reasonBannerText {
                        InlineErrorBanner(
                            icon: reason == .sessionExpired ? "clock.badge.exclamationmark" : "checkmark.circle",
                            message: reasonBannerText,
                            tint: reason == .sessionExpired ? .orange : .secondary
                        )
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text(NSLocalizedString("login.title", comment: ""))
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text(NSLocalizedString("login.subtitle", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(NSLocalizedString("login.username_label", comment: ""))
                                .font(.subheadline.weight(.medium))
                            TextField(
                                NSLocalizedString("login.username_placeholder", comment: ""),
                                text: $username
                            )
                            .accessibilityIdentifier("login.username_field")
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .submitLabel(.next)
                            .focused($focusedField, equals: .username)
                            .disabled(isSubmitting)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                            .onSubmit {
                                focusedField = .password
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(NSLocalizedString("login.password_label", comment: ""))
                                .font(.subheadline.weight(.medium))
                            SecureField(
                                NSLocalizedString("login.password_placeholder", comment: ""),
                                text: $password
                            )
                            .accessibilityIdentifier("login.password_field")
                            .textContentType(.password)
                            .submitLabel(.go)
                            .focused($focusedField, equals: .password)
                            .disabled(isSubmitting)
                            .padding(12)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                            .onSubmit {
                                submit()
                            }
                        }
                    }

                    if let loginError {
                        InlineErrorBanner(
                            icon: errorIcon(for: loginError),
                            message: errorMessage(for: loginError),
                            tint: cooldownRemaining > 0 ? .orange : .red
                        )
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(.white)
                                    .frame(width: 18, height: 18)
                            }
                            Text(
                                isSubmitting
                                    ? NSLocalizedString("login.signing_in", comment: "")
                                    : NSLocalizedString("login.submit", comment: "")
                            )
                            .fontWeight(.semibold)
                            .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, minHeight: 22)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canSubmit)
                    .accessibilityIdentifier("login.submit_button")
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(KorgiSunbeamBackground())
            .navigationTitle(NSLocalizedString("app.name", comment: ""))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                focusedField = .username
            }
            .onDisappear {
                cooldownTask?.cancel()
            }
        }
    }

    private var verifiedServerCard: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "checkmark.shield.fill")
                .font(.title3)
                .foregroundStyle(.green)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(serverDisplayName)
                        .font(.headline)
                    if let serverVersion, !serverVersion.isEmpty {
                        Text("v\(serverVersion)")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                Text(serverURL.absoluteString)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            Button(NSLocalizedString("login.change_server", comment: "")) {
                Task {
                    cooldownTask?.cancel()
                    await controller.changeServer()
                }
            }
            .font(.footnote.weight(.semibold))
            .disabled(isSubmitting)
        }
        .padding(14)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
    }

    private var reasonBannerText: String? {
        switch reason {
        case .sessionExpired:
            return NSLocalizedString("login.session_expired", comment: "")
        case .signedOut:
            return NSLocalizedString("login.signed_out", comment: "")
        case nil:
            return nil
        }
    }

    private func submit() {
        guard canSubmit else { return }
        focusedField = nil
        loginError = nil
        isSubmitting = true

        Task {
            defer { isSubmitting = false }
            do {
                try await controller.signIn(
                    username: username,
                    password: password,
                    to: serverURL
                )
            } catch let error as LoginError {
                loginError = error
                if case .rateLimited(let seconds) = error, let seconds, seconds > 0 {
                    startCooldown(seconds: seconds)
                }
            } catch {
                loginError = .unreachable
            }
        }
    }

    private func startCooldown(seconds: Int) {
        cooldownTask?.cancel()
        cooldownRemaining = seconds
        cooldownTask = Task { @MainActor in
            while cooldownRemaining > 0 && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { break }
                cooldownRemaining = max(0, cooldownRemaining - 1)
            }
        }
    }

    private func errorIcon(for error: LoginError) -> String {
        switch error {
        case .emptyCredentials: "exclamationmark.triangle"
        case .invalidCredentials: "key.slash"
        case .rateLimited: "hourglass"
        case .appOutdated: "arrow.down.app"
        case .unreachable: "wifi.exclamationmark"
        case .tlsFailure: "lock.slash"
        case .keychainFailure: "lock.trianglebadge.exclamationmark"
        case .serverError: "exclamationmark.circle"
        }
    }

    private func errorMessage(for error: LoginError) -> String {
        switch error {
        case .emptyCredentials:
            return NSLocalizedString("login.error.empty", comment: "")
        case .invalidCredentials:
            return NSLocalizedString("login.error.invalid_credentials", comment: "")
        case .rateLimited(let retryAfter):
            let seconds = cooldownRemaining > 0 ? cooldownRemaining : (retryAfter ?? 0)
            if seconds > 0 {
                return String(
                    format: NSLocalizedString("login.error.rate_limited_seconds", comment: ""),
                    seconds
                )
            }
            return NSLocalizedString("login.error.rate_limited", comment: "")
        case .appOutdated(let minVersion):
            if let minVersion, !minVersion.isEmpty {
                return String(
                    format: NSLocalizedString("onboarding.error.app_outdated_version", comment: ""),
                    minVersion
                )
            }
            return NSLocalizedString("onboarding.error.app_outdated", comment: "")
        case .unreachable:
            return NSLocalizedString("login.error.unreachable", comment: "")
        case .tlsFailure:
            return NSLocalizedString("login.error.tls", comment: "")
        case .keychainFailure:
            return NSLocalizedString("login.error.keychain", comment: "")
        case .serverError(let code):
            return String(
                format: NSLocalizedString("login.error.generic", comment: ""),
                code.rawValue
            )
        }
    }
}
