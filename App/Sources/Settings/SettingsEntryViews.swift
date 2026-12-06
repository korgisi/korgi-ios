import KorgiCore
import SwiftUI

/// Entry screen for Korgi Bots from Settings.
/// Hosts the Bots roster (open bot conversation, create, edit, per-bot memory, reset, and delete).
struct BotsSettingsEntryView: View {
    @Bindable var controller: AppSessionController
    let onStartNewChat: () -> Void
    let onSelectBot: (BotSummary) -> Void

    var body: some View {
        BotsDirectoryView(
            controller: controller,
            showDrawerButton: false,
            isEmbeddedInSettings: true,
            onStartNewChat: onStartNewChat,
            onSelectBot: onSelectBot
        )
    }
}
