@preconcurrency import AVFoundation
import CoreTransferable
import Foundation
import ImageIO
import KorgiCore
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Transferable wrapper that copies a picked photo or video to a temporary file URL
/// so large media files are inspected for size before reading into memory.
struct PickedPhotoMedia: Transferable {
    let fileURL: URL
    let contentType: UTType?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = try Self.copyToTemp(received.file, fallbackExt: "mov")
            return PickedPhotoMedia(fileURL: copy, contentType: .movie)
        }
        FileRepresentation(importedContentType: .image) { received in
            let copy = try Self.copyToTemp(received.file, fallbackExt: "jpg")
            return PickedPhotoMedia(fileURL: copy, contentType: .image)
        }
        FileRepresentation(importedContentType: .data) { received in
            let copy = try Self.copyToTemp(received.file, fallbackExt: "bin")
            return PickedPhotoMedia(fileURL: copy, contentType: .data)
        }
    }

    private static func copyToTemp(_ source: URL, fallbackExt: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("korgi-picked", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let ext = source.pathExtension.isEmpty ? fallbackExt : source.pathExtension
        let stem = source.deletingPathExtension().lastPathComponent
        let safeStem = stem.isEmpty ? "media" : stem
        let target = dir.appendingPathComponent("\(UUID().uuidString)-\(safeStem).\(ext)")
        if FileManager.default.fileExists(atPath: target.path) {
            try FileManager.default.removeItem(at: target)
        }
        try FileManager.default.copyItem(at: source, to: target)
        return target
    }
}

/// Validates, normalizes, transcodes (HEIC/HEIF -> JPEG when needed), and thumbnails picked attachments
/// strictly before any upload request is issued.
enum AttachmentPreprocessor {
    private static let composerThumbnailMaxPixels: CGFloat = 180

    // MARK: - PhotosPicker

    static func prepare(photoItem: PhotosPickerItem) async -> Result<PreparedAttachment, AttachmentValidationError> {
        let preferredType = photoItem.supportedContentTypes.first
        do {
            guard let picked = try await photoItem.loadTransferable(type: PickedPhotoMedia.self) else {
                return .failure(.unsupportedMimeType(filename: "photo", mimeType: preferredType?.preferredMIMEType ?? "unknown"))
            }
            defer { try? FileManager.default.removeItem(at: picked.fileURL) }

            let mimeHint = preferredType?.preferredMIMEType ?? picked.contentType?.preferredMIMEType
            let ext = picked.fileURL.pathExtension
            let defaultName: String
            if let itemId = photoItem.itemIdentifier, !itemId.isEmpty {
                let shortId = String(itemId.prefix(8))
                defaultName = ext.isEmpty ? "photo-\(shortId)" : "photo-\(shortId).\(ext)"
            } else {
                defaultName = picked.fileURL.lastPathComponent
            }

            return await prepare(
                fileURL: picked.fileURL,
                overrideFilename: defaultName,
                overrideMimeType: mimeHint
            )
        } catch {
            return .failure(.unsupportedMimeType(filename: "media", mimeType: preferredType?.preferredMIMEType ?? "unknown"))
        }
    }

    // MARK: - Camera Image

    static func prepare(cameraImage: UIImage) async -> Result<PreparedAttachment, AttachmentValidationError> {
        await Task.detached(priority: .userInitiated) {
            let filename = "photo-\(Int(Date().timeIntervalSince1970)).jpg"
            guard let data = encodeJPEG(cameraImage) else {
                return .failure(.emptyFile(filename: filename))
            }
            switch AttachmentPolicy.validate(filename: filename, mimeType: "image/jpeg", sizeBytes: data.count) {
            case .failure(let error):
                return .failure(error)
            case .success(let validated):
                let thumb = downsampleThumbnailData(from: data, maxPixelSize: composerThumbnailMaxPixels)
                let payload = FileUploadPayload(
                    filename: validated.filename,
                    contentType: validated.mimeType,
                    data: data
                )
                return .success(
                    PreparedAttachment(
                        payload: payload,
                        kind: validated.kind,
                        sizeBytes: validated.sizeBytes,
                        thumbnailData: thumb
                    )
                )
            }
        }.value
    }

    // MARK: - Files / Camera Video URL

    static func prepare(
        fileURL: URL,
        overrideFilename: String? = nil,
        overrideMimeType: String? = nil
    ) async -> Result<PreparedAttachment, AttachmentValidationError> {
        await Task.detached(priority: .userInitiated) {
            let accessed = fileURL.startAccessingSecurityScopedResource()
            defer {
                if accessed {
                    fileURL.stopAccessingSecurityScopedResource()
                }
            }

            let rawFilename = overrideFilename ?? fileURL.lastPathComponent
            let sanitizedName = AttachmentPolicy.sanitizeFilename(rawFilename)

            let resourceValues = try? fileURL.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
            let utMime = resourceValues?.contentType?.preferredMIMEType
                ?? UTType(filenameExtension: fileURL.pathExtension)?.preferredMIMEType
            var effectiveMime = AttachmentPolicy.normalizeMimeType(
                overrideMimeType ?? utMime,
                filename: sanitizedName
            )
            var effectiveFilename = sanitizedName

            // Fast size check before reading large files into memory (allow HEIC/HEIF transcode pass
            // only up to 40 MB source size so gigantic files never blow up RAM).
            if let fileSize = resourceValues?.fileSize {
                let isHeic = AttachmentPolicy.shouldTranscodeToJPEG(mimeType: effectiveMime)
                let preReadLimit = isHeic
                    ? AttachmentPolicy.maxAttachmentBytes * 2
                    : AttachmentPolicy.maxAttachmentBytes
                if fileSize == 0 {
                    return .failure(.emptyFile(filename: effectiveFilename))
                }
                if fileSize > preReadLimit {
                    return .failure(
                        .exceedsSizeLimit(
                            filename: effectiveFilename,
                            sizeBytes: fileSize,
                            maxBytes: AttachmentPolicy.maxAttachmentBytes
                        )
                    )
                }
            }

            // Reject obviously unsupported MIME types before reading bytes from disk.
            if !AttachmentPolicy.acceptedMimeTypes.contains(effectiveMime) {
                return .failure(
                    .unsupportedMimeType(
                        filename: effectiveFilename,
                        mimeType: effectiveMime.isEmpty ? "unknown" : effectiveMime
                    )
                )
            }

            let rawData: Data
            do {
                rawData = try Data(contentsOf: fileURL, options: .mappedIfSafe)
            } catch {
                return .failure(.emptyFile(filename: effectiveFilename))
            }

            var finalData = rawData

            // Transcode HEIC/HEIF to JPEG for broad multimodal compatibility when needed.
            if AttachmentPolicy.shouldTranscodeToJPEG(mimeType: effectiveMime),
               let image = UIImage(data: rawData),
               let jpegData = encodeJPEG(image)
            {
                if jpegData.count <= AttachmentPolicy.maxAttachmentBytes || rawData.count > AttachmentPolicy.maxAttachmentBytes {
                    finalData = jpegData
                    effectiveMime = "image/jpeg"
                    effectiveFilename = AttachmentPolicy.jpegFilename(from: effectiveFilename)
                }
            }

            switch AttachmentPolicy.validate(
                filename: effectiveFilename,
                mimeType: effectiveMime,
                sizeBytes: finalData.count
            ) {
            case .failure(let error):
                return .failure(error)
            case .success(let validated):
                let thumbData: Data?
                switch validated.kind {
                case .image:
                    thumbData = downsampleThumbnailData(from: finalData, maxPixelSize: composerThumbnailMaxPixels)
                case .video:
                    thumbData = generateVideoThumbnailData(url: fileURL, maxPixelSize: composerThumbnailMaxPixels)
                case .audio, .pdf, .document:
                    thumbData = nil
                }

                let payload = FileUploadPayload(
                    filename: validated.filename,
                    contentType: validated.mimeType,
                    data: finalData
                )
                return .success(
                    PreparedAttachment(
                        payload: payload,
                        kind: validated.kind,
                        sizeBytes: validated.sizeBytes,
                        thumbnailData: thumbData
                    )
                )
            }
        }.value
    }

    // MARK: - Localized Validation Errors

    static func localizedMessage(for error: AttachmentValidationError) -> String {
        switch error {
        case .emptyFile(let filename):
            return String(format: NSLocalizedString("chat.attachments.error.empty", comment: ""), filename)
        case .exceedsSizeLimit(let filename, _, let maxBytes):
            let maxMB = max(1, maxBytes / (1024 * 1024))
            return String(format: NSLocalizedString("chat.attachments.error.too_large", comment: ""), filename, maxMB)
        case .unsupportedMimeType(let filename, let mimeType):
            return String(format: NSLocalizedString("chat.attachments.error.unsupported_type", comment: ""), filename, mimeType)
        case .tooManyFiles(let maxCount):
            return String(format: NSLocalizedString("chat.attachments.error.too_many", comment: ""), maxCount)
        }
    }

    // MARK: - Helpers

    private static func encodeJPEG(_ image: UIImage) -> Data? {
        if let standard = image.jpegData(compressionQuality: 0.88),
           standard.count <= AttachmentPolicy.maxAttachmentBytes
        {
            return standard
        }
        return image.jpegData(compressionQuality: 0.72)
    }

    private static func downsampleThumbnailData(from data: Data, maxPixelSize: CGFloat) -> Data? {
        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions as CFDictionary) else {
            return nil
        }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8)
    }

    private static func generateVideoThumbnailData(url: URL, maxPixelSize: CGFloat) -> Data? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixelSize, height: maxPixelSize)
        guard let cgImage = try? generator.copyCGImage(at: CMTime(seconds: 0.1, preferredTimescale: 600), actualTime: nil) else {
            return nil
        }
        return UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.8)
    }
}
