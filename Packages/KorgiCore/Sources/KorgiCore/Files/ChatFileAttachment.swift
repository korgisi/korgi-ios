import Foundation

/// Transfer / readiness status for a file part (stored `file` or streamed `data-file`).
public enum ChatFileStatus: Equatable, Hashable, Sendable {
    case transferring
    case done
    case error(String?)
}

/// Unified renderable representation of both stored `file` parts and streamed `data-file` parts.
public struct ChatFileAttachment: Equatable, Hashable, Sendable, Identifiable {
    public let id: String
    /// Opaque S3 key (`uploads/<uuid>` or `generated/<uuid>`) resolved via `GET /api/v1/files/url`.
    public let storageKey: String?
    /// Optional non-key direct URL fallback (only used when no `storageKey` exists).
    public let directURL: URL?
    public let filename: String
    public let mediaType: String
    public let status: ChatFileStatus
    public let sizeBytes: Int?

    public var kind: ChatFileKind {
        AttachmentPolicy.fileKind(forMimeType: mediaType, filename: filename)
    }

    public init(
        id: String,
        storageKey: String?,
        directURL: URL? = nil,
        filename: String,
        mediaType: String,
        status: ChatFileStatus = .done,
        sizeBytes: Int? = nil
    ) {
        self.id = id
        self.storageKey = storageKey
        self.directURL = directURL
        self.filename = AttachmentPolicy.sanitizeFilename(filename)
        self.mediaType = AttachmentPolicy.normalizeMimeType(mediaType, filename: filename)
        self.status = status
        self.sizeBytes = sizeBytes
    }

    /// Builds a `ChatFileAttachment` from a stored `MessagePart.FilePart`.
    public static func from(filePart: MessagePart.FilePart, fallbackId: String) -> ChatFileAttachment {
        let storageKey = filePart.storageKey
        let directURL: URL? = {
            guard storageKey == nil,
                  let rawURL = filePart.url,
                  let parsed = URL(string: rawURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else {
                return nil
            }
            return parsed
        }()

        let filename = filePart.displayFilename
        let mediaType = filePart.resolvedMediaType
        let sizeBytes = filePart.extra["size"]?.intValue
            ?? filePart.extra["sizeBytes"]?.intValue
            ?? filePart.extra["size_bytes"]?.intValue

        return ChatFileAttachment(
            id: storageKey ?? fallbackId,
            storageKey: storageKey,
            directURL: directURL,
            filename: filename,
            mediaType: mediaType,
            status: .done,
            sizeBytes: sizeBytes
        )
    }

    /// Builds a `ChatFileAttachment` from a `data-file` payload (`MessagePart.DataPart` or `StreamingDataEvent`).
    public static func fromDataFile(id: String?, data: JSONValue, fallbackId: String) -> ChatFileAttachment {
        let rawKeyCandidates: [String?] = [
            data["key"]?.stringValue,
            data["s3Key"]?.stringValue,
            data["s3_key"]?.stringValue,
            data["s3Path"]?.stringValue,
            data["s3_path"]?.stringValue,
            data["url"]?.stringValue,
        ]
        let storageKey = rawKeyCandidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { SignedURLSanitizer.isOpaqueStorageKey($0) }

        let directURL: URL? = {
            guard storageKey == nil,
                  let rawURL = data["url"]?.stringValue,
                  let parsed = URL(string: rawURL),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https"
            else {
                return nil
            }
            return parsed
        }()

        let rawFilename = data["filename"]?.stringValue
            ?? data["name"]?.stringValue
            ?? storageKey.map { ($0 as NSString).lastPathComponent }
            ?? "file"

        let rawMediaType = data["mediaType"]?.stringValue
            ?? data["contentType"]?.stringValue
            ?? data["mimeType"]?.stringValue
            ?? data["mime_type"]?.stringValue
            ?? "application/octet-stream"

        let sizeBytes = data["size"]?.intValue
            ?? data["sizeBytes"]?.intValue
            ?? data["size_bytes"]?.intValue

        let errorText = data["error"]?.stringValue
            ?? data["errorMessage"]?.stringValue
            ?? data["message"]?.stringValue

        let rawStatus = data["status"]?.stringValue?.lowercased()
        let status: ChatFileStatus
        switch rawStatus {
        case "transferring", "uploading", "pending", "in_progress":
            status = .transferring
        case "error", "failed":
            status = .error(errorText)
        case "done", "completed", "ready":
            status = .done
        default:
            status = (storageKey != nil || directURL != nil) ? .done : .transferring
        }

        let resolvedId = id
            ?? data["id"]?.stringValue
            ?? data["fileId"]?.stringValue
            ?? storageKey
            ?? fallbackId

        return ChatFileAttachment(
            id: resolvedId,
            storageKey: storageKey,
            directURL: directURL,
            filename: rawFilename,
            mediaType: rawMediaType,
            status: status,
            sizeBytes: sizeBytes
        )
    }

    /// Extracts all `file` and `data-file` attachments from a message's parts in order,
    /// deduplicating entries that refer to the same opaque `storageKey` (preferring `.done`).
    public static func extract(from parts: [MessagePart]) -> [ChatFileAttachment] {
        var result: [ChatFileAttachment] = []
        var indexByStorageKey: [String: Int] = [:]

        for (offset, part) in parts.enumerated() {
            let attachment: ChatFileAttachment
            switch part {
            case .file(let filePart):
                attachment = .from(filePart: filePart, fallbackId: "file-\(offset)")
            case .data(let dataPart) where dataPart.type == "data-file":
                attachment = .fromDataFile(
                    id: dataPart.id,
                    data: dataPart.data,
                    fallbackId: "data-file-\(offset)"
                )
            default:
                continue
            }

            if let key = attachment.storageKey, let existingIndex = indexByStorageKey[key] {
                if attachment.status == .done || result[existingIndex].status != .done {
                    result[existingIndex] = attachment
                }
            } else {
                if let key = attachment.storageKey {
                    indexByStorageKey[key] = result.count
                }
                result.append(attachment)
            }
        }

        return result
    }
}

public extension MessagePart.FilePart {
    /// Creates a user-message `file` part carrying the opaque S3 key in `url`
    /// (`{ type: "file", mediaType, filename, url: "uploads/<uuid>" }`).
    static func uploadReference(
        key: String,
        mediaType: String,
        filename: String
    ) -> MessagePart.FilePart {
        MessagePart.FilePart(
            key: nil,
            url: key,
            mediaType: mediaType,
            contentType: nil,
            filename: AttachmentPolicy.sanitizeFilename(filename),
            name: nil,
            extra: [:]
        )
    }

    /// Resolves the opaque S3 storage key from `key`, `extra["s3Key"]`, `extra["s3_path"]`, or `url`.
    var storageKey: String? {
        let candidates: [String?] = [
            key,
            extra["s3Key"]?.stringValue,
            extra["s3_key"]?.stringValue,
            extra["s3Path"]?.stringValue,
            extra["s3_path"]?.stringValue,
            url,
        ]
        return candidates
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { SignedURLSanitizer.isOpaqueStorageKey($0) }
    }

    /// Best available MIME type for the file part.
    var resolvedMediaType: String {
        let raw = mediaType
            ?? contentType
            ?? extra["mimeType"]?.stringValue
            ?? extra["mime_type"]?.stringValue
        let normalized = AttachmentPolicy.normalizeMimeType(raw, filename: displayFilename)
        return normalized.isEmpty ? "application/octet-stream" : normalized
    }

    /// Best human-readable filename for the file part.
    var displayFilename: String {
        let raw = filename
            ?? name
            ?? storageKey.map { ($0 as NSString).lastPathComponent }
            ?? "file"
        return AttachmentPolicy.sanitizeFilename(raw)
    }
}
