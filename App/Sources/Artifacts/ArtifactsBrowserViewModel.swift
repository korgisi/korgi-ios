import Foundation
import KorgiCore
import Observation

/// Drives the Artifacts browser (`GET /api/v1/artifacts`): lists non-incognito artifacts across chats,
/// supports filtering by kind, bot, and search query, and handles transactional optimistic deletion
/// (`DELETE /api/v1/artifacts/{id}`) with mutation-generation guards and rollback on failure.
@Observable
@MainActor
final class ArtifactsBrowserViewModel {
    enum BotFilter: Equatable, Hashable {
        case all
        case regularChats
        case bot(id: String, name: String)
    }

    private(set) var artifacts: [ArtifactSummary] = []
    private(set) var isLoading: Bool = false
    private(set) var hasLoadedOnce: Bool = false
    private(set) var isOffline: Bool = false
    private(set) var errorMessage: String?
    private(set) var toast: KorgiToast?

    var selectedKind: ArtifactKind? = nil
    var selectedBotFilter: BotFilter = .all
    var searchQuery: String = ""

    private var pendingDeletionIds: Set<String> = []
    private var mutationVersion: Int = 0
    private var refreshVersion: Int = 0
    private var resetVersion: Int = 0
    private var toastDismissTask: Task<Void, Never>?
    private let controller: AppSessionController

    init(controller: AppSessionController) {
        self.controller = controller
    }

    var availableBotFilters: [(id: String, name: String)] {
        var namesById: [String: String] = [:]
        for bot in controller.cachedBots {
            namesById[bot.id] = bot.name
        }
        for artifact in artifacts {
            if let botId = artifact.botId, !botId.isEmpty {
                if namesById[botId] == nil {
                    namesById[botId] = artifact.botName ?? botId
                }
            }
        }
        return namesById
            .map { (id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var hasActiveFilters: Bool {
        selectedKind != nil
            || selectedBotFilter != .all
            || !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var filteredArtifacts: [ArtifactSummary] {
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return artifacts.filter { artifact in
            if let selectedKind, artifact.kind != selectedKind {
                return false
            }
            switch selectedBotFilter {
            case .all:
                break
            case .regularChats:
                if artifact.botId != nil { return false }
            case .bot(let botId, _):
                if artifact.botId != botId { return false }
            }
            if !query.isEmpty {
                let titleMatch = artifact.title.lowercased().contains(query)
                let kindMatch = artifact.kind.badgeLabel(language: artifact.language).lowercased().contains(query)
                let botMatch = artifact.botName?.lowercased().contains(query) ?? false
                let chatMatch = sourceChatTitle(for: artifact)?.lowercased().contains(query) ?? false
                return titleMatch || kindMatch || botMatch || chatMatch
            }
            return true
        }
    }

    func sourceChatTitle(for artifact: ArtifactSummary) -> String? {
        if let chat = controller.cachedChatList.allItems.first(where: { $0.id == artifact.chatId }),
           !chat.title.isEmpty
        {
            return chat.title
        }
        if let botId = artifact.botId,
           let bot = controller.cachedBots.first(where: { $0.id == botId })
        {
            return bot.name
        }
        return nil
    }

    func clearFilters() {
        selectedKind = nil
        selectedBotFilter = .all
        searchQuery = ""
    }

    func loadIfNeeded() async {
        guard !hasLoadedOnce else {
            await refresh(showSkeletonIfEmpty: false)
            return
        }
        await refresh(showSkeletonIfEmpty: true)
    }

    func refresh(showSkeletonIfEmpty: Bool = false) async {
        refreshVersion += 1
        let expectedRefreshVersion = refreshVersion
        let expectedMutationVersion = mutationVersion

        let shouldShowSkeleton = showSkeletonIfEmpty && artifacts.isEmpty
        if shouldShowSkeleton {
            isLoading = true
        }
        errorMessage = nil
        defer {
            if refreshVersion == expectedRefreshVersion {
                isLoading = false
            }
        }

        do {
            let fetched = try await controller.apiClient.listArtifacts()
            guard refreshVersion == expectedRefreshVersion,
                  mutationVersion == expectedMutationVersion
            else {
                return
            }

            isOffline = false
            artifacts = fetched
                .filter { !pendingDeletionIds.contains($0.id) }
                .sorted { $0.updatedAt > $1.updatedAt }
            hasLoadedOnce = true
        } catch let error {
            guard refreshVersion == expectedRefreshVersion else { return }
            if error.isOfflineError {
                isOffline = true
                if artifacts.isEmpty {
                    errorMessage = NSLocalizedString("offline.banner", comment: "")
                }
            } else if error.errorCode == .notFound {
                // Older server without `/api/v1/artifacts`: degrade cleanly to empty state.
                isOffline = false
                artifacts = []
                hasLoadedOnce = true
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                let message = NSLocalizedString("artifacts.error.list", comment: "")
                if artifacts.isEmpty {
                    errorMessage = message
                } else {
                    showToast(message, systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    func deleteArtifact(_ artifact: ArtifactSummary) async {
        guard !pendingDeletionIds.contains(artifact.id) else { return }
        guard let index = artifacts.firstIndex(where: { $0.id == artifact.id }) else { return }

        let startResetVersion = resetVersion
        pendingDeletionIds.insert(artifact.id)
        defer {
            if resetVersion == startResetVersion {
                pendingDeletionIds.remove(artifact.id)
            }
        }

        mutationVersion += 1
        artifacts.remove(at: index)

        do {
            _ = try await controller.apiClient.deleteArtifact(id: artifact.id)
            guard resetVersion == startResetVersion else { return }
            // Invalidate any overlapping GET /api/v1/artifacts started while DELETE was in flight
            // before deferred cleanup removes the ID from `pendingDeletionIds`.
            mutationVersion += 1
            showToast(NSLocalizedString("artifacts.toast.deleted", comment: ""), systemImage: "trash")
        } catch let error {
            guard resetVersion == startResetVersion else { return }
            // Roll back speculative removal atomically on failure.
            mutationVersion += 1
            if !artifacts.contains(where: { $0.id == artifact.id }) {
                artifacts = (artifacts + [artifact]).sorted { $0.updatedAt > $1.updatedAt }
            }
            if error.isOfflineError {
                isOffline = true
                showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                showToast(NSLocalizedString("artifacts.error.delete", comment: ""), systemImage: "exclamationmark.triangle")
            }
        }
    }

    func showToast(_ message: String, systemImage: String? = nil) {
        toastDismissTask?.cancel()
        let next = KorgiToast(message: message, systemImage: systemImage)
        toast = next
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.4))
            guard let self, !Task.isCancelled else { return }
            if self.toast?.id == next.id {
                self.toast = nil
            }
        }
    }

    func reset() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        resetVersion += 1
        refreshVersion += 1
        mutationVersion += 1
        artifacts = []
        isLoading = false
        hasLoadedOnce = false
        isOffline = false
        errorMessage = nil
        toast = nil
        selectedKind = nil
        selectedBotFilter = .all
        searchQuery = ""
        pendingDeletionIds = []
    }
}
