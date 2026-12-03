import Foundation

/// High-level visual category for rendering a chat attachment or generated file.
public enum ChatFileKind: Equatable, Hashable, Sendable {
    case image
    case video
    case audio
    case pdf
    case document
}

/// Client-side validation failure raised before uploading a file to `POST /api/v1/files`.
public enum AttachmentValidationError: Error, Equatable, Hashable, Sendable {
    case emptyFile(filename: String)
    case exceedsSizeLimit(filename: String, sizeBytes: Int, maxBytes: Int)
    case unsupportedMimeType(filename: String, mimeType: String)
    case tooManyFiles(maxCount: Int)
}

/// Normalized, validated metadata for a file cleared for upload.
public struct ValidatedAttachmentMetadata: Equatable, Hashable, Sendable {
    public let filename: String
    public let mimeType: String
    public let sizeBytes: Int
    public let kind: ChatFileKind

    public init(filename: String, mimeType: String, sizeBytes: Int, kind: ChatFileKind) {
        self.filename = filename
        self.mimeType = mimeType
        self.sizeBytes = sizeBytes
        self.kind = kind
    }
}

/// Client-side attachment limits and MIME allowlist matching the Korgi server contract.
public enum AttachmentPolicy {
    /// Maximum allowed attachment size per file (20 MB).
    public static let maxAttachmentBytes: Int = 20 * 1024 * 1024

    /// Maximum number of files allowed in a single upload batch / message.
    public static let maxUploadFiles: Int = 10

    public static let acceptedImageMimeTypes: Set<String> = [
        "image/png",
        "image/jpeg",
        "image/webp",
        "image/heic",
        "image/heif",
    ]

    public static let acceptedDocumentMimeTypes: Set<String> = [
        "application/pdf",
        "text/plain",
    ]

    public static let acceptedVideoMimeTypes: Set<String> = [
        "video/mp4",
        "video/quicktime",
        "video/mpeg",
        "video/webm",
        "video/x-flv",
        "video/wmv",
        "video/3gpp",
    ]

    public static let acceptedAudioMimeTypes: Set<String> = [
        "audio/x-aac",
        "audio/flac",
        "audio/mp3",
        "audio/m4a",
        "audio/mpeg",
        "audio/mpga",
        "audio/mp4",
        "audio/ogg",
        "audio/pcm",
        "audio/wav",
        "audio/webm",
    ]

    public static let acceptedMimeTypes: Set<String> = acceptedImageMimeTypes
        .union(acceptedDocumentMimeTypes)
        .union(acceptedVideoMimeTypes)
        .union(acceptedAudioMimeTypes)

    private static let mimeAliases: [String: String] = [
        "image/jpg": "image/jpeg",
        "image/pjpeg": "image/jpeg",
        "image/heic-sequence": "image/heic",
        "image/heif-sequence": "image/heif",
        "audio/x-m4a": "audio/m4a",
        "audio/x-wav": "audio/wav",
        "audio/vnd.wave": "audio/wav",
        "audio/wave": "audio/wav",
        "audio/aac": "audio/x-aac",
        "audio/x-flac": "audio/flac",
        "video/x-ms-wmv": "video/wmv",
        "video/3gp": "video/3gpp",
    ]

    private static let extensionToMimeType: [String: String] = [
        "png": "image/png",
        "jpg": "image/jpeg",
        "jpeg": "image/jpeg",
        "webp": "image/webp",
        "heic": "image/heic",
        "heif": "image/heif",
        "pdf": "application/pdf",
        "txt": "text/plain",
        "mp4": "video/mp4",
        "m4v": "video/mp4",
        "mov": "video/quicktime",
        "qt": "video/quicktime",
        "mpeg": "video/mpeg",
        "mpg": "video/mpeg",
        "webm": "video/webm",
        "flv": "video/x-flv",
        "wmv": "video/wmv",
        "3gp": "video/3gpp",
        "3gpp": "video/3gpp",
        "aac": "audio/x-aac",
        "flac": "audio/flac",
        "mp3": "audio/mpeg",
        "m4a": "audio/m4a",
        "mpga": "audio/mpga",
        "ogg": "audio/ogg",
        "oga": "audio/ogg",
        "pcm": "audio/pcm",
        "wav": "audio/wav",
    ]

    /// Normalizes a MIME type string (stripping parameters, lowercasing, mapping common aliases)
    /// and optionally infers a MIME type from the filename extension when the raw type is missing
    /// or generic (`application/octet-stream`).
    public static func normalizeMimeType(_ raw: String?, filename: String? = nil) -> String {
        let stripped = (raw ?? "")
            .split(separator: ";", maxSplits: 1)
            .first
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() } ?? ""

        let canonical = mimeAliases[stripped] ?? stripped

        if !canonical.isEmpty && canonical != "application/octet-stream" {
            return canonical
        }

        if let filename {
            let ext = (filename as NSString).pathExtension.lowercased()
            if let inferred = extensionToMimeType[ext] {
                return inferred
            }
        }

        return canonical
    }

    /// Returns true when an image should be transcoded to JPEG before uploading for broad model compatibility.
    public static func shouldTranscodeToJPEG(mimeType: String) -> Bool {
        let normalized = normalizeMimeType(mimeType)
        return normalized == "image/heic" || normalized == "image/heif"
    }

    /// Validates a single attachment before upload. Rejects empty files, unsupported MIME types,
    /// and files exceeding `maxAttachmentBytes`.
    public static func validate(
        filename: String,
        mimeType: String?,
        sizeBytes: Int
    ) -> Result<ValidatedAttachmentMetadata, AttachmentValidationError> {
        let sanitizedName = sanitizeFilename(filename)
        let normalizedMime = normalizeMimeType(mimeType, filename: sanitizedName)

        if sizeBytes <= 0 {
            return .failure(.emptyFile(filename: sanitizedName))
        }

        if sizeBytes > maxAttachmentBytes {
            return .failure(
                .exceedsSizeLimit(
                    filename: sanitizedName,
                    sizeBytes: sizeBytes,
                    maxBytes: maxAttachmentBytes
                )
            )
        }

        guard acceptedMimeTypes.contains(normalizedMime) else {
            return .failure(
                .unsupportedMimeType(
                    filename: sanitizedName,
                    mimeType: normalizedMime.isEmpty ? "unknown" : normalizedMime
                )
            )
        }

        return .success(
            ValidatedAttachmentMetadata(
                filename: sanitizedName,
                mimeType: normalizedMime,
                sizeBytes: sizeBytes,
                kind: fileKind(forMimeType: normalizedMime, filename: sanitizedName)
            )
        )
    }

    /// Classifies a MIME type (or filename fallback) into a rendering category.
    public static func fileKind(forMimeType mimeType: String?, filename: String? = nil) -> ChatFileKind {
        let normalized = normalizeMimeType(mimeType, filename: filename)
        if normalized.hasPrefix("image/") {
            return .image
        }
        if normalized.hasPrefix("video/") {
            return .video
        }
        if normalized.hasPrefix("audio/") {
            return .audio
        }
        if normalized == "application/pdf" {
            return .pdf
        }
        return .document
    }

    /// Replaces a file's extension with `.jpg` after HEIC/HEIF -> JPEG transcoding.
    public static func jpegFilename(from filename: String) -> String {
        let trimmed = sanitizeFilename(filename)
        let nsName = trimmed as NSString
        let ext = nsName.pathExtension.lowercased()
        if ext == "jpg" || ext == "jpeg" {
            return trimmed
        }
        let stem = nsName.deletingPathExtension
        return stem.isEmpty ? "photo.jpg" : "\(stem).jpg"
    }

    /// Cleans control characters and path separators out of a filename.
    public static func sanitizeFilename(_ raw: String) -> String {
        let lastComponent = (raw as NSString).lastPathComponent
        let cleaned = lastComponent
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "file" : cleaned
    }
}
