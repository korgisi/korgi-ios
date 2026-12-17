import Foundation
import KorgiCore
import Observation
import UIKit

/// Drives the Bookmarks screen: loads `GET /api/v1/bookmarks`, sorts newest `bookmarkedAt` first,
/// resolves live source chat titles for card headers, handles optimistic immediate removal,
/// and opens the source chat (or shows a deleted toast).
@Observable
@MainActor
final class BookmarksViewModel {
    private(set) var bookmarks: [ChatMessage] = []
    private(set) var isLoading: Bool = false
    private(set) var hasLoadedOnce: Bool = false
    private(set) var isOffline: Bool = false
    private(set) var errorMessage: String?
    private(set) var openingSourceChatForMessageId: String?
    private(set) var toast: KorgiToast?

    private var resolvedChatIdsByMessageId: [String: String] = [:]
    private var resolvedChatTitlesByMessageId: [String: String] = [:]
    private var deletedSourceChatMessageIds: Set<String> = []
    private var pendingRemovalMessageIds: Set<String> = []
    private var confirmedRemovedWhilePending: Set<String> = []
    private var mutationVersion: Int = 0
    private var refreshVersion: Int = 0
    private var resetVersion: Int = 0
    private var navigationGeneration: Int = 0
    private var toastDismissTask: Task<Void, Never>?
    private let controller: AppSessionController

    init(controller: AppSessionController) {
        self.controller = controller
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

        let shouldShowSkeleton = showSkeletonIfEmpty && bookmarks.isEmpty
        if shouldShowSkeleton {
            isLoading = true
        }
        errorMessage = nil
        defer {
            if shouldShowSkeleton && refreshVersion == expectedRefreshVersion {
                isLoading = false
            }
        }

        do {
            let fetched = try await controller.apiClient.listBookmarks()
            guard refreshVersion == expectedRefreshVersion,
                  mutationVersion == expectedMutationVersion
            else {
                return
            }

            let sorted = BookmarkListOrder.sortedNewestFirst(fetched)
                .filter { !pendingRemovalMessageIds.contains($0.id) }
            isOffline = false

            let currentIds = Set(sorted.map(\.id))
            deletedSourceChatMessageIds = deletedSourceChatMessageIds.intersection(currentIds)
            resolvedChatIdsByMessageId = resolvedChatIdsByMessageId.filter { currentIds.contains($0.key) }
            resolvedChatTitlesByMessageId = resolvedChatTitlesByMessageId.filter { currentIds.contains($0.key) }

            for bookmark in sorted where !bookmark.hasSourceChatReference {
                resolvedChatIdsByMessageId.removeValue(forKey: bookmark.id)
                resolvedChatTitlesByMessageId.removeValue(forKey: bookmark.id)
            }

            // Publish the bookmark list once before resolving optional source titles,
            // so metadata completion can never restore a bookmark removed afterward.
            bookmarks = sorted
            hasLoadedOnce = true
            if shouldShowSkeleton {
                isLoading = false
            }

            await resolveSourceChatMetadata(for: sorted, expectedRefreshVersion: expectedRefreshVersion)
        } catch let error {
            guard refreshVersion == expectedRefreshVersion else { return }
            if error.isOfflineError {
                isOffline = true
                if bookmarks.isEmpty {
                    errorMessage = NSLocalizedString("offline.banner", comment: "")
                }
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                let message = NSLocalizedString("bookmarks.error.load", comment: "")
                if bookmarks.isEmpty {
                    errorMessage = message
                } else {
                    showToast(message, systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    func removeBookmark(_ bookmark: ChatMessage) async {
        guard !pendingRemovalMessageIds.contains(bookmark.id) else { return }
        guard let index = bookmarks.firstIndex(where: { $0.id == bookmark.id }) else { return }
        let startResetVersion = resetVersion
        pendingRemovalMessageIds.insert(bookmark.id)
        confirmedRemovedWhilePending.remove(bookmark.id)
        defer {
            if resetVersion == startResetVersion {
                pendingRemovalMessageIds.remove(bookmark.id)
                confirmedRemovedWhilePending.remove(bookmark.id)
            }
        }

        mutationVersion += 1
        bookmarks.remove(at: index)

        do {
            try await controller.removeBookmark(messageId: bookmark.id)
            guard resetVersion == startResetVersion else { return }
            deletedSourceChatMessageIds.remove(bookmark.id)
            resolvedChatIdsByMessageId.removeValue(forKey: bookmark.id)
            resolvedChatTitlesByMessageId.removeValue(forKey: bookmark.id)
            showToast(
                NSLocalizedString("bookmarks.toast.removed", comment: ""),
                systemImage: "bookmark.slash"
            )
        } catch let error {
            guard resetVersion == startResetVersion else { return }
            // Skip restoring if another path confirmed removal of this ID while DELETE was pending.
            if !confirmedRemovedWhilePending.contains(bookmark.id) {
                mutationVersion += 1
                if !bookmarks.contains(where: { $0.id == bookmark.id }) {
                    bookmarks = BookmarkListOrder.sortedNewestFirst(bookmarks + [bookmark])
                }
            }
            if error.isOfflineError {
                isOffline = true
                showToast(
                    NSLocalizedString("offline.banner", comment: ""),
                    systemImage: "wifi.slash"
                )
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                showToast(
                    NSLocalizedString("bookmarks.error.remove", comment: ""),
                    systemImage: "exclamationmark.triangle"
                )
            }
        }
    }

    func cancelPendingNavigation() {
        navigationGeneration += 1
        openingSourceChatForMessageId = nil
    }

    func openSourceChat(
        for bookmark: ChatMessage,
        hapticsEnabled: Bool,
        onOpen: (ChatDetail, String) -> Void
    ) async {
        guard openingSourceChatForMessageId == nil else { return }

        if isKnownDeletedSourceChat(bookmark) {
            if hapticsEnabled {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
            showToast(
                NSLocalizedString("bookmarks.toast.chat_deleted", comment: ""),
                systemImage: "info.circle"
            )
            return
        }

        navigationGeneration += 1
        let expectedNavigationGeneration = navigationGeneration
        openingSourceChatForMessageId = bookmark.id
        defer {
            if navigationGeneration == expectedNavigationGeneration {
                openingSourceChatForMessageId = nil
            }
        }

        let resolution: BookmarkSourceChatResolution
        if let cachedChatId = resolvedChatIdsByMessageId[bookmark.id] {
            do {
                let detail = try await controller.apiClient.getChat(id: cachedChatId)
                resolution = .existing(detail)
            } catch let error {
                if error.errorCode == .notFound {
                    resolution = .deleted
                } else if error.isOfflineError {
                    resolution = .offline
                } else {
                    resolution = .failed
                }
            }
        } else {
            resolution = await BookmarkSourceChatResolver.resolveSourceChat(
                for: bookmark,
                client: controller.apiClient
            )
        }

        guard navigationGeneration == expectedNavigationGeneration else { return }

        switch resolution {
        case .existing(let detail):
            isOffline = false
            resolvedChatIdsByMessageId[bookmark.id] = detail.id
            resolvedChatTitlesByMessageId[bookmark.id] = detail.title
            onOpen(detail, bookmark.id)

        case .deleted:
            deletedSourceChatMessageIds.insert(bookmark.id)
            resolvedChatIdsByMessageId.removeValue(forKey: bookmark.id)
            resolvedChatTitlesByMessageId.removeValue(forKey: bookmark.id)
            if hapticsEnabled {
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
            showToast(
                NSLocalizedString("bookmarks.toast.chat_deleted", comment: ""),
                systemImage: "info.circle"
            )

        case .offline:
            isOffline = true
            showToast(
                NSLocalizedString("bookmarks.toast.chat_offline", comment: ""),
                systemImage: "wifi.slash"
            )

        case .failed:
            showToast(
                NSLocalizedString("bookmarks.toast.chat_error", comment: ""),
                systemImage: "exclamationmark.triangle"
            )
        }
    }

    func isKnownDeletedSourceChat(_ bookmark: ChatMessage) -> Bool {
        deletedSourceChatMessageIds.contains(bookmark.id) || !bookmark.hasSourceChatReference
    }

    func displaySourceChatTitle(for bookmark: ChatMessage) -> String? {
        if let chatId = resolvedChatIdsByMessageId[bookmark.id] ?? bookmark.bookmarkSourceChatId,
           let cached = controller.cachedChatList.allItems.first(where: { $0.id == chatId }),
           !cached.title.isEmpty
        {
            return cached.title
        }
        if let resolved = resolvedChatTitlesByMessageId[bookmark.id], !resolved.isEmpty {
            return resolved
        }
        if let metadataTitle = bookmark.bookmarkSourceChatTitle {
            return metadataTitle
        }
        return nil
    }

    func applyBookmarkChange(_ signal: BookmarkChangedSignal) async {
        mutationVersion += 1
        if signal.bookmarkedAt == nil {
            if pendingRemovalMessageIds.contains(signal.messageId) {
                confirmedRemovedWhilePending.insert(signal.messageId)
            }
            bookmarks.removeAll { $0.id == signal.messageId }
            deletedSourceChatMessageIds.remove(signal.messageId)
            resolvedChatIdsByMessageId.removeValue(forKey: signal.messageId)
            resolvedChatTitlesByMessageId.removeValue(forKey: signal.messageId)
        } else {
            deletedSourceChatMessageIds.remove(signal.messageId)
            if let chatId = signal.chatId, !chatId.isEmpty {
                resolvedChatIdsByMessageId[signal.messageId] = chatId
            }
            if let chatTitle = signal.chatTitle, !chatTitle.isEmpty {
                resolvedChatTitlesByMessageId[signal.messageId] = chatTitle
            }
            if hasLoadedOnce {
                await refresh(showSkeletonIfEmpty: false)
            }
        }
        if !hasLoadedOnce && isLoading {
            await refresh(showSkeletonIfEmpty: true)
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
        navigationGeneration += 1
        bookmarks = []
        isLoading = false
        hasLoadedOnce = false
        isOffline = false
        errorMessage = nil
        openingSourceChatForMessageId = nil
        toast = nil
        resolvedChatIdsByMessageId = [:]
        resolvedChatTitlesByMessageId = [:]
        deletedSourceChatMessageIds = []
        pendingRemovalMessageIds = []
        confirmedRemovedWhilePending = []
    }

    // MARK: - Source Chat Metadata Resolution

    private static let maxConcurrentMetadataLookups = 4

    private enum MetadataResolutionOutcome: Sendable {
        case resolved(messageId: String, chatId: String, title: String?)
        case deleted(messageId: String)
        case unresolved
    }

    private func resolveSourceChatMetadata(
        for items: [ChatMessage],
        expectedRefreshVersion: Int
    ) async {
        let cachedTitlesByChatId = Dictionary(
            uniqueKeysWithValues: controller.cachedChatList.allItems.map { ($0.id, $0.title) }
        )
        let apiClient = controller.apiClient

        var pending: [ChatMessage] = []
        for item in items where item.hasSourceChatReference {
            if let directChatId = item.bookmarkSourceChatId {
                resolvedChatIdsByMessageId[item.id] = directChatId
                if let cachedTitle = cachedTitlesByChatId[directChatId] {
                    resolvedChatTitlesByMessageId[item.id] = cachedTitle
                    continue
                }
            }
            if let knownChatId = resolvedChatIdsByMessageId[item.id],
               let cachedTitle = cachedTitlesByChatId[knownChatId]
            {
                resolvedChatTitlesByMessageId[item.id] = cachedTitle
                continue
            }
            if resolvedChatIdsByMessageId[item.id] != nil && resolvedChatTitlesByMessageId[item.id] != nil {
                continue
            }
            pending.append(item)
        }

        guard !pending.isEmpty else { return }

        let existingChatIds = resolvedChatIdsByMessageId
        let outcomes = await withTaskGroup(of: MetadataResolutionOutcome.self) { group in
            var nextIndex = 0
            let initialBatch = min(Self.maxConcurrentMetadataLookups, pending.count)

            func enqueue(_ bookmark: ChatMessage) {
                let messageId = bookmark.id
                let knownChatId = existingChatIds[messageId] ?? bookmark.bookmarkSourceChatId
                let runId = bookmark.runId

                group.addTask {
                    do {
                        let chatId: String
                        if let knownChatId, !knownChatId.isEmpty {
                            chatId = knownChatId
                        } else if let runId, !runId.isEmpty {
                            let run = try await apiClient.getRun(id: runId)
                            guard let resolvedId = run.chatId, !resolvedId.isEmpty else {
                                return .deleted(messageId: messageId)
                            }
                            chatId = resolvedId
                        } else {
                            return .deleted(messageId: messageId)
                        }

                        if let cachedTitle = cachedTitlesByChatId[chatId], !cachedTitle.isEmpty {
                            return .resolved(messageId: messageId, chatId: chatId, title: cachedTitle)
                        }

                        let detail = try await apiClient.getChat(id: chatId)
                        return .resolved(messageId: messageId, chatId: detail.id, title: detail.title)
                    } catch let error as KorgiAPIError {
                        if error.errorCode == .notFound {
                            return .deleted(messageId: messageId)
                        }
                        return .unresolved
                    } catch {
                        return .unresolved
                    }
                }
            }

            while nextIndex < initialBatch {
                enqueue(pending[nextIndex])
                nextIndex += 1
            }

            var results: [MetadataResolutionOutcome] = []
            for await outcome in group {
                guard refreshVersion == expectedRefreshVersion else {
                    group.cancelAll()
                    break
                }
                results.append(outcome)
                if nextIndex < pending.count {
                    enqueue(pending[nextIndex])
                    nextIndex += 1
                }
            }
            return results
        }

        guard refreshVersion == expectedRefreshVersion else { return }
        let activeBookmarkIds = Set(bookmarks.map(\.id))

        for outcome in outcomes {
            switch outcome {
            case .resolved(let messageId, let chatId, let title):
                guard activeBookmarkIds.contains(messageId) else { continue }
                deletedSourceChatMessageIds.remove(messageId)
                resolvedChatIdsByMessageId[messageId] = chatId
                if let title, !title.isEmpty {
                    resolvedChatTitlesByMessageId[messageId] = title
                }
            case .deleted(let messageId):
                guard activeBookmarkIds.contains(messageId) else { continue }
                deletedSourceChatMessageIds.insert(messageId)
                resolvedChatIdsByMessageId.removeValue(forKey: messageId)
                resolvedChatTitlesByMessageId.removeValue(forKey: messageId)
            case .unresolved:
                break
            }
        }
    }
}
