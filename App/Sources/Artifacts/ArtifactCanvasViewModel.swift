import Foundation
import KorgiCore
import Observation

/// Drives the Artifact Canvas sheet: loads `GET /api/v1/artifacts/{id}`, switches between
/// `v1..vN` via `GET /api/v1/artifacts/{id}/versions/{version}` with in-memory version caching,
/// auto-switches to newer versions when a bot updates an open artifact, and prepares temp files
/// for export/share with the proper file extension.
@Observable
@MainActor
final class ArtifactCanvasViewModel {
    let artifactId: String
    let initialRequestedVersion: Int?

    private(set) var title: String
    private(set) var kind: ArtifactKind
    private(set) var language: String?
    private(set) var chatId: String?
    private(set) var latestVersion: Int
    private(set) var selectedVersion: Int
    private(set) var selectedContent: String = ""
    private(set) var versions: [ArtifactVersionSummary] = []
    private(set) var isLoading: Bool = false
    private(set) var isSwitchingVersion: Bool = false
    private(set) var isRefreshingLiveUpdate: Bool = false
    private(set) var pendingLiveUpdateVersion: Int?
    private(set) var errorMessage: String?
    private(set) var toast: KorgiToast?

    private var cachedContentByVersion: [Int: ArtifactVersionDetail] = [:]
    private var hasCommittedDetail: Bool = false
    private var loadGeneration: Int = 0
    private var versionSwitchGeneration: Int = 0
    private var liveRefreshGeneration: Int = 0
    private var toastDismissTask: Task<Void, Never>?
    private let controller: AppSessionController

    init(
        controller: AppSessionController,
        artifactId: String,
        initialVersion: Int? = nil,
        initialTitle: String? = nil,
        initialKind: ArtifactKind = .code,
        initialLanguage: String? = nil,
        initialChatId: String? = nil
    ) {
        self.controller = controller
        self.artifactId = artifactId
        self.initialRequestedVersion = initialVersion
        self.title = initialTitle?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? initialTitle!
            : NSLocalizedString("artifacts.untitled", comment: "")
        self.kind = initialKind
        self.language = initialLanguage
        self.chatId = initialChatId
        self.latestVersion = max(1, initialVersion ?? 1)
        self.selectedVersion = max(1, initialVersion ?? 1)
    }

    var selectedVersionSummary: ArtifactVersionSummary? {
        versions.first { $0.version == selectedVersion }
    }

    var orderedVersionsDescending: [ArtifactVersionSummary] {
        versions.sorted { $0.version > $1.version }
    }

    var highlightLanguage: String? {
        kind.syntaxHighlightLanguage(explicitLanguage: language)
    }

    var suggestedExportFilename: String {
        kind.suggestedFilename(title: title, language: language, version: selectedVersion)
    }

    func loadInitial() async {
        loadGeneration += 1
        let expectedGen = loadGeneration
        isLoading = true
        errorMessage = nil
        defer {
            if loadGeneration == expectedGen {
                isLoading = false
            }
        }

        do {
            let detail = try await controller.apiClient.getArtifact(id: artifactId)
            guard loadGeneration == expectedGen else { return }
            // Invalidate any older in-flight live refresh superseded by this fresh detail response.
            liveRefreshGeneration += 1
            isRefreshingLiveUpdate = false
            applyDetail(detail)
            if let pending = pendingLiveUpdateVersion, detail.latestVersion >= pending {
                pendingLiveUpdateVersion = nil
            }

            if let requested = initialRequestedVersion,
               requested >= 1,
               requested != detail.latestVersion,
               detail.versions.contains(where: { $0.version == requested })
            {
                let expectedSwitchGen = versionSwitchGeneration
                let versionDetail = try await controller.apiClient.getArtifactVersion(
                    id: artifactId,
                    version: requested
                )
                guard loadGeneration == expectedGen else { return }
                cachedContentByVersion[versionDetail.version] = versionDetail
                if versionSwitchGeneration == expectedSwitchGen {
                    versionSwitchGeneration += 1
                    isSwitchingVersion = false
                    selectedVersion = versionDetail.version
                    selectedContent = versionDetail.content
                }
            } else {
                versionSwitchGeneration += 1
                isSwitchingVersion = false
                selectedVersion = detail.latestVersion
                selectedContent = detail.content
            }
        } catch let error {
            guard loadGeneration == expectedGen, selectedContent.isEmpty else { return }
            if error.errorCode == .notFound {
                errorMessage = NSLocalizedString("artifacts.error.not_found", comment: "")
            } else if error.isOfflineError {
                errorMessage = NSLocalizedString("offline.banner", comment: "")
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                errorMessage = NSLocalizedString("artifacts.error.load", comment: "")
            }
        }
    }

    func selectVersion(_ version: Int) async {
        guard version >= 1 else { return }
        versionSwitchGeneration += 1
        let expectedGen = versionSwitchGeneration

        if let cached = cachedContentByVersion[version] {
            isSwitchingVersion = false
            selectedVersion = cached.version
            selectedContent = cached.content
            errorMessage = nil
            return
        }

        isSwitchingVersion = true
        defer {
            if versionSwitchGeneration == expectedGen {
                isSwitchingVersion = false
            }
        }

        do {
            let versionDetail = try await controller.apiClient.getArtifactVersion(id: artifactId, version: version)
            guard versionSwitchGeneration == expectedGen else { return }
            cachedContentByVersion[versionDetail.version] = versionDetail
            selectedVersion = versionDetail.version
            selectedContent = versionDetail.content
            errorMessage = nil
        } catch let error {
            guard versionSwitchGeneration == expectedGen else { return }
            if error.isOfflineError {
                showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
            } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                showToast(NSLocalizedString("artifacts.error.load_version", comment: ""), systemImage: "exclamationmark.triangle")
            }
        }
    }

    /// Auto-refreshes and switches to the newest version when a live run updates this open artifact.
    func handleLiveVersionUpdate(_ incomingVersion: Int) async {
        guard incomingVersion > latestVersion else { return }
        pendingLiveUpdateVersion = max(pendingLiveUpdateVersion ?? 0, incomingVersion)
        await refreshLatestVersion(showFailureToast: false)
    }

    /// Retries a previously failed live-version refresh on user demand.
    func retryPendingLiveUpdate() async {
        await refreshLatestVersion(showFailureToast: true)
    }

    private func refreshLatestVersion(showFailureToast: Bool) async {
        liveRefreshGeneration += 1
        let expectedLiveGen = liveRefreshGeneration
        isRefreshingLiveUpdate = true
        defer {
            if liveRefreshGeneration == expectedLiveGen {
                isRefreshingLiveUpdate = false
            }
        }

        do {
            let detail = try await controller.apiClient.getArtifact(id: artifactId)
            guard liveRefreshGeneration == expectedLiveGen else { return }
            // Never downgrade already-committed newer metadata with an older detail response.
            guard !hasCommittedDetail || detail.latestVersion >= latestVersion else { return }
            // Invalidate any older initial load or in-flight version switch before committing live data.
            loadGeneration += 1
            isLoading = false
            versionSwitchGeneration += 1
            isSwitchingVersion = false

            let previousLatest = latestVersion
            applyDetail(detail)
            selectedVersion = detail.latestVersion
            selectedContent = detail.content
            errorMessage = nil
            if let pending = pendingLiveUpdateVersion, detail.latestVersion >= pending {
                pendingLiveUpdateVersion = nil
            }
            if detail.latestVersion > previousLatest {
                showToast(
                    String(
                        format: NSLocalizedString("artifacts.canvas.updated_to_version", comment: ""),
                        detail.latestVersion
                    ),
                    systemImage: "sparkles"
                )
            }
        } catch let error {
            guard liveRefreshGeneration == expectedLiveGen else { return }
            if showFailureToast {
                if error.isOfflineError {
                    showToast(NSLocalizedString("offline.banner", comment: ""), systemImage: "wifi.slash")
                } else if error.errorCode != .unauthorized && error.errorCode != .appOutdated {
                    showToast(NSLocalizedString("artifacts.error.load_version", comment: ""), systemImage: "exclamationmark.triangle")
                }
            }
        }
    }

    func prepareExportFileURL() -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("korgi-artifact-exports", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fileURL = dir.appendingPathComponent(suggestedExportFilename)
            try Data(selectedContent.utf8).write(to: fileURL, options: .atomic)
            return fileURL
        } catch {
            showToast(NSLocalizedString("artifacts.error.export", comment: ""), systemImage: "exclamationmark.triangle")
            return nil
        }
    }

    func showToast(_ message: String, systemImage: String? = nil) {
        toastDismissTask?.cancel()
        let next = KorgiToast(message: message, systemImage: systemImage)
        toast = next
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard let self, !Task.isCancelled else { return }
            if self.toast?.id == next.id {
                self.toast = nil
            }
        }
    }

    private func applyDetail(_ detail: ArtifactDetail) {
        hasCommittedDetail = true
        title = detail.title
        kind = detail.kind
        language = detail.language
        chatId = detail.chatId
        latestVersion = detail.latestVersion
        versions = detail.versions

        let latestMeta = detail.versions.first { $0.version == detail.latestVersion }
        cachedContentByVersion[detail.latestVersion] = ArtifactVersionDetail(
            artifactId: detail.id,
            version: detail.latestVersion,
            summary: latestMeta?.summary,
            botId: latestMeta?.botId ?? detail.botId,
            botName: latestMeta?.botName ?? detail.botName,
            content: detail.content,
            createdAt: latestMeta?.createdAt ?? detail.updatedAt
        )
    }
}
