import SwiftUI

@main
struct KorgiApp: App {
    @UIApplicationDelegateAdaptor(KorgiAppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase
    @State private var sessionController = AppSessionController()
    @AppStorage("korgi.appearance") private var appearanceRaw: String = KorgiAppearanceMode.system.rawValue

    private var colorScheme: ColorScheme? {
        (KorgiAppearanceMode(rawValue: appearanceRaw) ?? .system).colorScheme
    }

    var body: some Scene {
        WindowGroup {
            RootView(controller: sessionController)
                .preferredColorScheme(colorScheme)
                .onOpenURL { url in
                    sessionController.handleIncomingURL(url)
                }
                .onChange(of: scenePhase, initial: true) { _, newPhase in
                    sessionController.handleScenePhaseChange(newPhase)
                }
        }
    }
}
