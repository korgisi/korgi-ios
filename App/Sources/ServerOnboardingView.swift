import KorgiCore
import SwiftUI

struct ServerOnboardingView: View {
    @Bindable var controller: AppSessionController

    @State private var urlText: String = AppConstants.debugDefaultServerURL() ?? ""
    @State private var isVerifying: Bool = false
    @State private var connectionError: ServerConnectionError?
    @FocusState private var isURLFieldFocused: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var heroIconSize: CGFloat = 48

    private var trimmedInput: String {
        urlText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var normalizedPreview: String? {
        guard !trimmedInput.isEmpty else { return nil }
        return try? ServerURL(rawValue: trimmedInput).absoluteString
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(spacing: 12) {
                        Image(systemName: "server.rack")
                            .font(.system(size: heroIconSize))
                            .foregroundStyle(.tint)
                            .padding(.top, 24)
                            .accessibilityHidden(true)

                        Text(AppLocalization.string("onboarding.title"))
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)

                        Text(AppLocalization.string("onboarding.subtitle"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)

                    VStack(alignment: .leading, spacing: 8) {
                        Text(AppLocalization.string("onboarding.url_label"))
                            .font(.subheadline.weight(.medium))

                        TextField(
                            AppLocalization.string("onboarding.url_placeholder"),
                            text: $urlText
                        )
                        .accessibilityIdentifier("onboarding.url_field")
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .submitLabel(.continue)
                        .focused($isURLFieldFocused)
                        .disabled(isVerifying)
                        .padding(12)
                        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        .onSubmit {
                            submit()
                        }
                        .onChange(of: urlText) { _, _ in
                            if connectionError != nil {
                                connectionError = nil
                            }
                        }

                        if let preview = normalizedPreview, preview != trimmedInput {
                            Text(preview)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        } else {
                            Text(AppLocalization.string("onboarding.url_hint"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    if let connectionError {
                        InlineErrorBanner(
                            icon: errorIcon(for: connectionError),
                            message: errorMessage(for: connectionError),
                            tint: connectionErrorTint(for: connectionError)
                        )
                    }

                    Button {
                        submit()
                    } label: {
                        HStack(spacing: 8) {
                            if isVerifying {
                                ProgressView()
                                    .tint(.white)
                            }
                            Text(
                                isVerifying
                                    ? AppLocalization.string("onboarding.verifying")
                                    : AppLocalization.string("onboarding.continue")
                            )
                            .fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(trimmedInput.isEmpty || isVerifying)
                    .accessibilityIdentifier("onboarding.continue_button")
                }
                .padding(24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity)
            }
            .background(KorgiSunbeamBackground())
            .navigationTitle(AppLocalization.string("app.name"))
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                isURLFieldFocused = true
            }
        }
    }

    private func submit() {
        guard !trimmedInput.isEmpty, !isVerifying else { return }
        isURLFieldFocused = false
        connectionError = nil
        isVerifying = true

        Task {
            defer { isVerifying = false }
            do {
                try await controller.verifyServer(rawURL: trimmedInput)
            } catch let error as ServerConnectionError {
                connectionError = error
            } catch {
                connectionError = .unreachable
            }
        }
    }

    private func errorIcon(for error: ServerConnectionError) -> String {
        switch error {
        case .invalidURL: "exclamationmark.triangle"
        case .httpsRequired: "lock.trianglebadge.exclamationmark"
        case .unreachable: "wifi.exclamationmark"
        case .tlsFailure: "lock.slash"
        case .notAKorgiServer: "questionmark.app.dashed"
        case .appOutdated: "arrow.down.app"
        case .serverError: "exclamationmark.circle"
        }
    }

    private func connectionErrorTint(for error: ServerConnectionError) -> Color {
        switch error {
        case .appOutdated: .orange
        default: .red
        }
    }

    private func errorMessage(for error: ServerConnectionError) -> String {
        switch error {
        case .invalidURL:
            return AppLocalization.string("onboarding.error.invalid_url")
        case .httpsRequired:
            return AppLocalization.string("onboarding.error.https_required")
        case .unreachable:
            return AppLocalization.string("onboarding.error.unreachable")
        case .tlsFailure:
            return AppLocalization.string("onboarding.error.tls")
        case .notAKorgiServer:
            return AppLocalization.string("onboarding.error.not_korgi")
        case .appOutdated(let minVersion):
            if let minVersion, !minVersion.isEmpty {
                return String(
                    format: AppLocalization.string("onboarding.error.app_outdated_version"),
                    minVersion
                )
            }
            return AppLocalization.string("onboarding.error.app_outdated")
        case .serverError(let code):
            return String(
                format: AppLocalization.string("onboarding.error.generic"),
                code.rawValue
            )
        }
    }
}
