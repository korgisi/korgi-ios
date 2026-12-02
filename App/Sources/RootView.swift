import KorgiCore
import SwiftUI

struct RootView: View {
    @Bindable var controller: AppSessionController

    var body: some View {
        switch controller.route {
        case .updateRequired(let minVersion):
            UpdateRequiredView(minVersion: minVersion)

        case .onboarding:
            NavigationStack {
                VStack(spacing: 16) {
                    Image(systemName: "server.rack")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text(NSLocalizedString("onboarding.title", comment: ""))
                        .font(.title2.weight(.semibold))
                    Text(NSLocalizedString("onboarding.subtitle", comment: ""))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
                .navigationTitle(NSLocalizedString("app.name", comment: ""))
            }

        case .login(let serverURL, let reason):
            NavigationStack {
                VStack(spacing: 16) {
                    Image(systemName: "person.badge.key")
                        .font(.system(size: 44))
                        .foregroundStyle(.tint)
                    Text(NSLocalizedString("login.title", comment: ""))
                        .font(.title2.weight(.semibold))
                    Text(serverURL.absoluteString)
                        .font(.footnote.monospaced())
                        .foregroundStyle(.secondary)
                    if reason == .sessionExpired {
                        Text(NSLocalizedString("login.session_expired", comment: ""))
                            .font(.subheadline)
                            .foregroundStyle(.orange)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding()
                .navigationTitle(NSLocalizedString("app.name", comment: ""))
            }

        case .authenticated(let session):
            NavigationStack {
                VStack(spacing: 0) {
                    if controller.isOffline {
                        OfflineBannerView {
                            Task { await controller.refreshChats() }
                        }
                    }

                    List {
                        Section(session.serverName ?? session.serverURL.host) {
                            ForEach(controller.cachedChatList.pinned + controller.cachedChatList.today) { chat in
                                Text(chat.title)
                            }
                        }
                    }
                }
                .navigationTitle(NSLocalizedString("app.name", comment: ""))
                .task {
                    await controller.loadCachedChats()
                    await controller.refreshChats()
                }
            }
        }
    }
}
