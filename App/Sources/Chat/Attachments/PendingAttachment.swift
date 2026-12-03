import Foundation
import KorgiCore
import UIKit

/// Validated, pre-processed file ready to be uploaded via `POST /api/v1/files`.
struct PreparedAttachment: Sendable {
    let payload: FileUploadPayload
    let kind: ChatFileKind
    let sizeBytes: Int
    let thumbnailData: Data?

    var filename: String { payload.filename }
    var mediaType: String { payload.contentType }
}

/// Composer attachment item shown above the input field with live upload progress.
struct PendingAttachment: Identifiable {
    enum UploadState: Equatable {
        case uploading(progress: Double)
        case uploaded(UploadedFile)
        case failed(String)
    }

    let id: String
    let filename: String
    let mediaType: String
    let sizeBytes: Int
    let kind: ChatFileKind
    let thumbnail: UIImage?
    var payload: FileUploadPayload?
    var state: UploadState

    var isUploading: Bool {
        if case .uploading = state { return true }
        return false
    }

    var uploadedFile: UploadedFile? {
        if case .uploaded(let file) = state { return file }
        return nil
    }

    var errorMessage: String? {
        if case .failed(let message) = state { return message }
        return nil
    }
}
