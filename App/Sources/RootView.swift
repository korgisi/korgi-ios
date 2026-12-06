import KorgiCore
import SwiftUI

struct RootView: View {
    @Bindable var controller: AppSessionController

    var body: some View {
        Group {
            switch controller.route {
            case .updateRequired(let minVersion):
                UpdateRequiredView(minVersion: minVersion)

            case .onboarding:
                ServerOnboardingView(controller: controller)

            case .login(let serverURL, let reason):
                LoginView(
                    controller: controller,
                    serverURL: serverURL,
                    reason: reason
                )

            case .authenticated(let session):
                AuthenticatedHomeView(
                    controller: controller,
                    session: session
                )
            }
        }
        .dismissKeyboardOnOutsideTap()
    }
}
