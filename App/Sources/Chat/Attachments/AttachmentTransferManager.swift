import CryptoKit
import Foundation
import ImageIO
import KorgiCore
import UIKit

enum AttachmentTransferError: LocalizedError {
    case missingSource
    case invalidImage
    case downloadFailed(statusCode: Int)

    var errorDescription: String? {
        switch self {
        case .missingSource:
            return NSLocalizedString("chat.attachments.error.unavailable", comment: "")
        case .invalidImage:
            return NSLocalizedString("chat.attachments.error.image_decode", comment: "")
        case .downloadFailed:
            return NSLocalizedString("chat.attachments.error.download_failed", comment: "")
        }
    }
}

/// Resolves ephemeral signed URLs in memory, downloads and downsamples images without writing
/// signed URLs to `URLCache`/disk, and stages temporary files for Quick Look, Save, and Share.
final class AttachmentTransferManager: @unchecked Sendable {
    let signedURLCache: SignedURLCache

    /// Ephemeral session guarantees signed S3 URLs are never written to `URLCache.shared` on disk.
    private let ephemeralSession: URLSession
    private let imageCache = NSCache<NSString, UIImage>()
    private let previewRootDirectory: URL

    init(signedURLCache: SignedURLCache) {
        self.signedURLCache = signedURLCache

        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 180
        self.ephemeralSession = URLSession(configuration: config)

        self.imageCache.countLimit = 80
        self.imageCache.totalCostLimit = 48 * 1024 * 1024 // 48 MB RAM cap

        self.previewRootDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("korgi-file-previews", isDirectory: true)
    }

    // MARK: - Signed URL Resolution (RAM only)

    func resolvePlayableURL(
        for attachment: ChatFileAttachment,
        downloadName: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> URL {
        if let key = attachment.storageKey {
            return try await signedURLCache.resolveURL(
                forKey: key,
                downloadName: downloadName,
                forceRefresh: forceRefresh
            )
        }
        if let direct = attachment.directURL {
            return direct
        }
        throw AttachmentTransferError.missingSource
    }

    // MARK: - Downsampled Image Loading (RAM only)

    func loadDownsampledImage(
        for attachment: ChatFileAttachment,
        maxPixelSize: CGFloat = 960,
        forceRefresh: Bool = false
    ) async throws -> UIImage {
        let cacheIdentifier = attachment.storageKey ?? attachment.directURL?.absoluteString ?? attachment.id
        let cacheKey = "\(cacheIdentifier)#\(Int(maxPixelSize))" as NSString

        if !forceRefresh, let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }

        let data = try await fetchRemoteData(for: attachment, downloadName: nil, forceRefresh: forceRefresh)
        let image = try await Task.detached(priority: .userInitiated) { () throws -> UIImage in
            guard let downsampled = Self.downsampleImage(data: data, maxPixelSize: maxPixelSize) else {
                throw AttachmentTransferError.invalidImage
            }
            return downsampled
        }.value

        let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
        imageCache.setObject(image, forKey: cacheKey, cost: max(1, cost))
        return image
    }

    // MARK: - Temporary File Download (Quick Look / Save / Share)

    /// Downloads the attachment bytes to a temporary file carrying the user-visible filename
    /// so Quick Look, Share (`UIActivityViewController`), and Save to Files work natively.
    /// Signed URLs are resolved in RAM and never written to disk.
    func downloadToTemporaryFile(
        for attachment: ChatFileAttachment,
        forDownload: Bool = false
    ) async throws -> URL {
        let downloadName = forDownload ? attachment.filename : nil
        let data = try await fetchRemoteData(for: attachment, downloadName: downloadName, forceRefresh: false)

        let directoryKey = attachment.storageKey ?? attachment.id
        let digest = SHA256.hash(data: Data(directoryKey.utf8))
            .prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()

        let folder = previewRootDirectory.appendingPathComponent(digest, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let fileName = ensureExtension(filename: attachment.filename, mediaType: attachment.mediaType)
        let destination = folder.appendingPathComponent(fileName)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    // MARK: - Cleanup

    func clearAll() async {
        await signedURLCache.clearAll()
        imageCache.removeAllObjects()
        try? FileManager.default.removeItem(at: previewRootDirectory)
    }

    // MARK: - Private

    private func fetchRemoteData(
        for attachment: ChatFileAttachment,
        downloadName: String?,
        forceRefresh: Bool
    ) async throws -> Data {
        let url = try await resolvePlayableURL(
            for: attachment,
            downloadName: downloadName,
            forceRefresh: forceRefresh
        )

        let (data, response) = try await ephemeralSession.data(from: url)
        if let http = response as? HTTPURLResponse {
            if (200..<300).contains(http.statusCode) {
                return data
            }
            // If an S3 signed URL expired early (403/401), refresh once from `/api/v1/files/url`.
            if (http.statusCode == 403 || http.statusCode == 401),
               !forceRefresh,
               attachment.storageKey != nil
            {
                let refreshedURL = try await resolvePlayableURL(
                    for: attachment,
                    downloadName: downloadName,
                    forceRefresh: true
                )
                let (retryData, retryResponse) = try await ephemeralSession.data(from: refreshedURL)
                if let retryHTTP = retryResponse as? HTTPURLResponse, (200..<300).contains(retryHTTP.statusCode) {
                    return retryData
                }
                let code = (retryResponse as? HTTPURLResponse)?.statusCode ?? http.statusCode
                throw AttachmentTransferError.downloadFailed(statusCode: code)
            }
            throw AttachmentTransferError.downloadFailed(statusCode: http.statusCode)
        }
        return data
    }

    private static func downsampleImage(data: Data, maxPixelSize: CGFloat) -> UIImage? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return UIImage(data: data)
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) {
            return UIImage(cgImage: cgImage)
        }
        return UIImage(data: data)
    }

    private func ensureExtension(filename: String, mediaType: String) -> String {
        let sanitized = AttachmentPolicy.sanitizeFilename(filename)
        if !(sanitized as NSString).pathExtension.isEmpty {
            return sanitized
        }
        let ext: String?
        switch mediaType {
        case "image/png": ext = "png"
        case "image/jpeg": ext = "jpg"
        case "image/webp": ext = "webp"
        case "image/heic": ext = "heic"
        case "image/heif": ext = "heif"
        case "application/pdf": ext = "pdf"
        case "text/plain": ext = "txt"
        case "video/mp4": ext = "mp4"
        case "video/quicktime": ext = "mov"
        case "video/webm": ext = "webm"
        case "audio/mpeg", "audio/mp3": ext = "mp3"
        case "audio/m4a", "audio/mp4": ext = "m4a"
        case "audio/wav": ext = "wav"
        case "audio/ogg": ext = "ogg"
        case "audio/flac": ext = "flac"
        default: ext = nil
        }
        return ext.map { "\(sanitized).\($0)" } ?? sanitized
    }
}
