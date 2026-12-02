import SwiftUI

@main
struct KorgiApp: App {
    @State private var sessionController = AppSessionController()

    var body: some Scene {
        WindowGroup {
            RootView(controller: sessionController)
                .onOpenURL { url in
                    sessionController.handleIncomingURL(url)
                }
        }
    }
}
