@preconcurrency import AVFoundation
import AVKit
import KorgiCore
import SwiftUI

struct AttachmentActions {
    let onPreview: (ChatFileAttachment) -> Void
    let onDownload: (ChatFileAttachment) -> Void
    let onShare: (ChatFileAttachment) -> Void
}

/// Renders stored `file` parts and streamed `data-file` parts for both user and assistant messages.
struct MessageAttachmentsView: View {
    let attachments: [ChatFileAttachment]
    let alignment: HorizontalAlignment
    let transferManager: AttachmentTransferManager
    let actions: AttachmentActions

    var body: some View {
        VStack(alignment: alignment, spacing: 8) {
            ForEach(attachments) { attachment in
                attachmentView(for: attachment)
            }
        }
    }

    @ViewBuilder
    private func attachmentView(for attachment: ChatFileAttachment) -> some View {
        switch attachment.status {
        case .transferring:
            TransferringAttachmentCard(attachment: attachment)

        case .error(let message):
            ErrorAttachmentCard(attachment: attachment, message: message)

        case .done:
            switch attachment.kind {
            case .image:
                InlineImageAttachmentView(
                    attachment: attachment,
                    transferManager: transferManager,
                    actions: actions
                )
            case .video:
                InlineVideoAttachmentView(
                    attachment: attachment,
                    transferManager: transferManager,
                    actions: actions
                )
            case .audio:
                InlineAudioAttachmentView(
                    attachment: attachment,
                    transferManager: transferManager,
                    actions: actions
                )
            case .pdf, .document:
                DocumentAttachmentRowView(
                    attachment: attachment,
                    actions: actions
                )
            }
        }
    }
}

// MARK: - Transferring & Error States

private struct TransferringAttachmentCard: View {
    let attachment: ChatFileAttachment

    var body: some View {
        HStack(spacing: 10) {
            ProgressView()
                .controlSize(.small)
                .tint(KorgiTheme.primary)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.filename)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)
                Text(NSLocalizedString("chat.attachments.transferring", comment: ""))
                    .font(.caption2)
                    .foregroundStyle(KorgiTheme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }
}

private struct ErrorAttachmentCard: View {
    let attachment: ChatFileAttachment
    let message: String?

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.red)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 2) {
                Text(attachment.filename)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)
                Text(
                    (message?.isEmpty == false ? message : nil)
                        ?? NSLocalizedString("chat.attachments.transfer_failed", comment: "")
                )
                .font(.caption)
                .foregroundStyle(.red)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Color.red.opacity(0.35), lineWidth: 0.75)
        )
    }
}

// MARK: - Inline Image (Downsampled, Tap -> Quick Look)

private struct InlineImageAttachmentView: View {
    let attachment: ChatFileAttachment
    let transferManager: AttachmentTransferManager
    let actions: AttachmentActions

    @State private var image: UIImage?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let image {
                Button {
                    actions.onPreview(attachment)
                } label: {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260, maxHeight: 260)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button {
                        actions.onPreview(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.preview", comment: ""), systemImage: "eye")
                    }
                    Button {
                        actions.onDownload(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.download", comment: ""), systemImage: "arrow.down.circle")
                    }
                    Button {
                        actions.onShare(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.share", comment: ""), systemImage: "square.and.arrow.up")
                    }
                }
                .accessibilityLabel(attachment.filename)
            } else if let errorMessage {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .foregroundStyle(.orange)
                        Text(attachment.filename)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)
                    }
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(KorgiTheme.textSecondary)
                    Button(NSLocalizedString("chat.error.retry", comment: "")) {
                        Task { await load(forceRefresh: true) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(12)
                .frame(maxWidth: 240, alignment: .leading)
                .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
                )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(KorgiTheme.surfaceSubtle)
                        .frame(width: 200, height: 150)
                    ProgressView()
                        .tint(KorgiTheme.primary)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(KorgiTheme.border.opacity(0.6), lineWidth: 0.75)
                )
            }
        }
        .task(id: attachment.storageKey ?? attachment.id) {
            await load(forceRefresh: false)
        }
    }

    private func load(forceRefresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            image = try await transferManager.loadDownsampledImage(
                for: attachment,
                maxPixelSize: 960,
                forceRefresh: forceRefresh
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Inline Video (`AVPlayer`)

private struct InlineVideoAttachmentView: View {
    let attachment: ChatFileAttachment
    let transferManager: AttachmentTransferManager
    let actions: AttachmentActions

    @State private var player: AVPlayer?
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                if let player {
                    VideoPlayer(player: player)
                        .frame(height: 190)
                } else if let errorMessage {
                    VStack(spacing: 8) {
                        Image(systemName: "video.slash")
                            .font(.title3)
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .multilineTextAlignment(.center)
                        Button(NSLocalizedString("chat.error.retry", comment: "")) {
                            Task { await resolvePlayer(forceRefresh: true) }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 150)
                    .background(KorgiTheme.surfaceSubtle)
                } else {
                    ZStack {
                        KorgiTheme.surfaceSubtle
                        ProgressView()
                            .tint(KorgiTheme.primary)
                    }
                    .frame(height: 170)
                }
            }

            HStack(spacing: 8) {
                Image(systemName: "film")
                    .font(.caption)
                    .foregroundStyle(KorgiTheme.textSecondary)
                Text(attachment.filename)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(KorgiTheme.textPrimary)
                    .lineLimit(1)
                Spacer()
                Button {
                    actions.onPreview(attachment)
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.caption)
                }
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.preview", comment: ""))

                Button {
                    actions.onDownload(attachment)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.caption)
                }
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.download", comment: ""))

                Button {
                    actions.onShare(attachment)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption)
                }
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.share", comment: ""))
            }
            .foregroundStyle(KorgiTheme.textSecondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(KorgiTheme.surface)
        }
        .frame(maxWidth: 290)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
        .task(id: attachment.storageKey ?? attachment.id) {
            await resolvePlayer(forceRefresh: false)
        }
        .onDisappear {
            player?.pause()
        }
    }

    private func resolvePlayer(forceRefresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let url = try await transferManager.resolvePlayableURL(
                for: attachment,
                forceRefresh: forceRefresh
            )
            player?.pause()
            player = AVPlayer(url: url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - Inline Audio (`AVPlayer`)

private struct InlineAudioAttachmentView: View {
    let attachment: ChatFileAttachment
    let transferManager: AttachmentTransferManager
    let actions: AttachmentActions

    @State private var player: AVPlayer?
    @State private var timeObserver: Any?
    @State private var endObserver: (any NSObjectProtocol)?
    @State private var isPlaying = false
    @State private var isLoading = false
    @State private var currentTime: Double = 0
    @State private var duration: Double = 0
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    Task { await togglePlayback() }
                } label: {
                    ZStack {
                        Circle()
                            .fill(KorgiTheme.primary)
                            .frame(width: 36, height: 36)
                        if isLoading {
                            ProgressView()
                                .controlSize(.small)
                                .tint(.white)
                        } else {
                            Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.white)
                                .offset(x: isPlaying ? 0 : 1)
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(
                    isPlaying
                        ? NSLocalizedString("chat.attachments.audio.pause", comment: "")
                        : NSLocalizedString("chat.attachments.audio.play", comment: "")
                )

                VStack(alignment: .leading, spacing: 4) {
                    Text(attachment.filename)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(KorgiTheme.textPrimary)
                        .lineLimit(1)

                    if duration > 0 {
                        Slider(
                            value: Binding(
                                get: { currentTime },
                                set: { newValue in
                                    currentTime = newValue
                                    player?.seek(to: CMTime(seconds: newValue, preferredTimescale: 600))
                                }
                            ),
                            in: 0...max(duration, 0.1)
                        )
                        .tint(KorgiTheme.primary)
                    }

                    HStack {
                        Text(formatTime(currentTime))
                        Spacer()
                        Text(duration > 0 ? formatTime(duration) : attachment.mediaType)
                    }
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(KorgiTheme.textMuted)
                }

                Menu {
                    Button {
                        actions.onPreview(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.preview", comment: ""), systemImage: "eye")
                    }
                    Button {
                        actions.onDownload(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.download", comment: ""), systemImage: "arrow.down.circle")
                    }
                    Button {
                        actions.onShare(attachment)
                    } label: {
                        Label(NSLocalizedString("chat.attachments.action.share", comment: ""), systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.body)
                        .foregroundStyle(KorgiTheme.textSecondary)
                }
            }

            if let errorMessage {
                HStack(spacing: 8) {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                    Spacer()
                    Button(NSLocalizedString("chat.error.retry", comment: "")) {
                        Task { await prepareAndPlay(forceRefresh: true) }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 290)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
        .onDisappear {
            tearDownPlayer()
        }
    }

    private func togglePlayback() async {
        if let player {
            if isPlaying {
                player.pause()
                isPlaying = false
            } else {
                if duration > 0 && currentTime >= duration - 0.2 {
                    await player.seek(to: .zero)
                    currentTime = 0
                }
                player.play()
                isPlaying = true
            }
            return
        }
        await prepareAndPlay(forceRefresh: false)
    }

    private func prepareAndPlay(forceRefresh: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)

            let url = try await transferManager.resolvePlayableURL(
                for: attachment,
                forceRefresh: forceRefresh
            )
            tearDownPlayer()

            let item = AVPlayerItem(url: url)
            let newPlayer = AVPlayer(playerItem: item)
            self.player = newPlayer

            let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
            self.timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
                Task { @MainActor in
                    self.currentTime = max(0, time.seconds.isFinite ? time.seconds : 0)
                    if let itemDuration = newPlayer.currentItem?.duration.seconds,
                       itemDuration.isFinite,
                       itemDuration > 0
                    {
                        self.duration = itemDuration
                    }
                }
            }

            self.endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in
                Task { @MainActor in
                    self.isPlaying = false
                    self.currentTime = self.duration
                }
            }

            newPlayer.play()
            isPlaying = true
        } catch {
            errorMessage = error.localizedDescription
            isPlaying = false
        }
    }

    private func tearDownPlayer() {
        player?.pause()
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player = nil
        isPlaying = false
    }

    private func formatTime(_ seconds: Double) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

// MARK: - PDF & Other Files Row (Quick Look, Download, Share)

private struct DocumentAttachmentRowView: View {
    let attachment: ChatFileAttachment
    let actions: AttachmentActions

    private var iconName: String {
        switch attachment.kind {
        case .pdf: "doc.richtext.fill"
        case .document where attachment.mediaType == "text/plain": "doc.plaintext.fill"
        default: "doc.fill"
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if attachment.kind == .pdf {
            parts.append("PDF")
        } else if attachment.mediaType == "text/plain" {
            parts.append("TXT")
        } else if !attachment.mediaType.isEmpty {
            parts.append(attachment.mediaType)
        }
        if let sizeBytes = attachment.sizeBytes, sizeBytes > 0 {
            parts.append(ByteCountFormatter.string(fromByteCount: Int64(sizeBytes), countStyle: .file))
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                actions.onPreview(attachment)
            } label: {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(attachment.kind == .pdf ? Color.red.opacity(0.14) : KorgiTheme.primarySoft)
                            .frame(width: 38, height: 38)
                        Image(systemName: iconName)
                            .font(.body)
                            .foregroundStyle(attachment.kind == .pdf ? Color.red : KorgiTheme.primary)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(attachment.filename)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(KorgiTheme.textPrimary)
                            .lineLimit(1)
                        Text(subtitle)
                            .font(.caption2)
                            .foregroundStyle(KorgiTheme.textSecondary)
                            .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Button {
                    actions.onPreview(attachment)
                } label: {
                    Image(systemName: "eye")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(KorgiTheme.surfaceSubtle, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.preview", comment: ""))

                Button {
                    actions.onDownload(attachment)
                } label: {
                    Image(systemName: "arrow.down.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(KorgiTheme.surfaceSubtle, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.download", comment: ""))

                Button {
                    actions.onShare(attachment)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(KorgiTheme.textSecondary)
                        .frame(width: 28, height: 28)
                        .background(KorgiTheme.surfaceSubtle, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(NSLocalizedString("chat.attachments.action.share", comment: ""))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: 320, alignment: .leading)
        .background(KorgiTheme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(KorgiTheme.border.opacity(0.75), lineWidth: 0.75)
        )
    }
}
