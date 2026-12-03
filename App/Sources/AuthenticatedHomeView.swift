import KorgiCore
import SwiftUI

struct AuthenticatedHomeView: View {
    @Bindable var controller: AppSessionController
    let session: ActiveServerSession

    private var hasAnyChats: Bool {
        let list = controller.cachedChatList
        return !list.pinned.isEmpty
            || !list.today.isEmpty
            || !list.thisWeek.isEmpty
            || !list.thisMonth.isEmpty
            || !list.older.isEmpty
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isOffline {
                    OfflineBannerView {
                        Task {
                            await controller.refreshAuthenticatedSession(for: session.serverURL)
                        }
                    }
                }

                if hasAnyChats || !controller.cachedBots.isEmpty {
                    List {
                        if !controller.cachedBots.isEmpty {
                            Section(NSLocalizedString("home.section.bots", comment: "")) {
                                ForEach(controller.cachedBots) { bot in
                                    HStack(spacing: 10) {
                                        Text(bot.avatarEmoji ?? "🤖")
                                        Text(bot.name)
                                    }
                                }
                            }
                        }

                        chatSection(titleKey: "home.section.pinned", items: controller.cachedChatList.pinned)
                        chatSection(titleKey: "home.section.today", items: controller.cachedChatList.today)
                        chatSection(titleKey: "home.section.this_week", items: controller.cachedChatList.thisWeek)
                        chatSection(titleKey: "home.section.this_month", items: controller.cachedChatList.thisMonth)
                        chatSection(titleKey: "home.section.older", items: controller.cachedChatList.older)
                    }
                    .refreshable {
                        await controller.refreshAuthenticatedSession(for: session.serverURL)
                    }
                } else {
                    ContentUnavailableView(
                        NSLocalizedString("home.empty.title", comment: ""),
                        systemImage: "bubble.left.and.bubble.right",
                        description: Text(
                            String(
                                format: NSLocalizedString("home.empty.subtitle", comment: ""),
                                session.serverName ?? session.serverURL.host
                            )
                        )
                    )
                }
            }
            .navigationTitle(session.serverName ?? NSLocalizedString("app.name", comment: ""))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if let username = controller.me?.username ?? session.username {
                            Text("@\(username)")
                        }
                        Text(session.serverURL.host)

                        Divider()

                        Button {
                            Task {
                                await controller.refreshAuthenticatedSession(for: session.serverURL)
                            }
                        } label: {
                            Label(
                                NSLocalizedString("home.action.refresh", comment: ""),
                                systemImage: "arrow.clockwise"
                            )
                        }

                        Button(role: .destructive) {
                            Task {
                                await controller.signOut()
                            }
                        } label: {
                            Label(
                                NSLocalizedString("home.action.sign_out", comment: ""),
                                systemImage: "rectangle.portrait.and.arrow.right"
                            )
                        }

                        Button(role: .destructive) {
                            Task {
                                await controller.changeServer()
                            }
                        } label: {
                            Label(
                                NSLocalizedString("home.action.change_server", comment: ""),
                                systemImage: "server.rack"
                            )
                        }
                    } label: {
                        Image(systemName: "person.circle")
                    }
                }
            }
            .task(id: session.serverURL) {
                await controller.bootstrapAuthenticatedSession(for: session.serverURL)
            }
        }
    }

    @ViewBuilder
    private func chatSection(titleKey: String, items: [ChatListItem]) -> some View {
        if !items.isEmpty {
            Section(NSLocalizedString(titleKey, comment: "")) {
                ForEach(items) { chat in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title)
                            .font(.body)
                        if let modelId = chat.modelId {
                            Text(modelId)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }
}
