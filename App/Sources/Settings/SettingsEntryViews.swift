import KorgiCore
import SwiftUI

/// Entry screen for Korgi Bots from Settings.
/// Hosts the full Bots directory (create, edit, per-bot memory, delete, and start chat).
struct BotsSettingsEntryView: View {
    @Bindable var controller: AppSessionController
    let onStartNewChat: (BotSummary?) -> Void
    let onSelectChat: (ChatListItem) -> Void

    var body: some View {
        BotsDirectoryView(
            controller: controller,
            showDrawerButton: false,
            isEmbeddedInSettings: true,
            onStartNewChat: onStartNewChat,
            onSelectChat: onSelectChat
        )
    }
}
