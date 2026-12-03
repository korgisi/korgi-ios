import Foundation

/// A single file part to include in a `multipart/form-data` upload to `POST /api/v1/files`.
public struct FileUploadPayload: Equatable, Hashable, Sendable {
    public let filename: String
    public let contentType: String
    public let data: Data

    public init(filename: String, contentType: String, data: Data) {
        self.filename = AttachmentPolicy.sanitizeFilename(filename)
        self.contentType = contentType
        self.data = data
    }
}

/// Deterministic RFC 7578 `multipart/form-data` encoder for repeatable file upload fields.
public struct MultipartFormData: Sendable {
    public let boundary: String
    public let fieldName: String
    public let files: [FileUploadPayload]

    public var contentTypeHeader: String {
        "multipart/form-data; boundary=\(boundary)"
    }

    public init(
        files: [FileUploadPayload],
        fieldName: String = "files",
        boundary: String = "KorgiBoundary-\(UUID().uuidString.replacingOccurrences(of: "-", with: ""))"
    ) {
        self.files = files
        self.fieldName = fieldName
        self.boundary = boundary
    }

    public func encode() -> Data {
        var body = Data()
        let lineBreak = "\r\n"

        for file in files {
            let escapedFilename = escapeQuotedParameter(file.filename)
            let escapedField = escapeQuotedParameter(fieldName)
            let header = [
                "--\(boundary)",
                "Content-Disposition: form-data; name=\"\(escapedField)\"; filename=\"\(escapedFilename)\"",
                "Content-Type: \(file.contentType)",
                "",
                "",
            ].joined(separator: lineBreak)

            body.append(Data(header.utf8))
            body.append(file.data)
            body.append(Data(lineBreak.utf8))
        }

        body.append(Data("--\(boundary)--\(lineBreak)".utf8))
        return body
    }

    private func escapeQuotedParameter(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }
}
