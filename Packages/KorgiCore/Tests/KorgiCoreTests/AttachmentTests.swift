import Foundation
import KorgiCore
import Testing
import os

@Suite("Attachment Policy, Multipart Upload, Signed URL Cache & Data-File Tests")
struct AttachmentTests {
    // MARK: - AttachmentPolicy Validation

    @Test("Accepts all documented image, document, video, and audio MIME types up to 20 MB")
    func acceptsAllDocumentedMimeTypes() {
        let accepted = [
            "image/png", "image/jpeg", "image/webp", "image/heic", "image/heif",
            "application/pdf", "text/plain",
            "video/mp4", "video/quicktime", "video/mpeg", "video/webm", "video/x-flv", "video/wmv", "video/3gpp",
            "audio/x-aac", "audio/flac", "audio/mp3", "audio/m4a", "audio/mpeg", "audio/mpga",
            "audio/mp4", "audio/ogg", "audio/pcm", "audio/wav", "audio/webm",
        ]

        for mime in accepted {
            let result = AttachmentPolicy.validate(
                filename: "sample",
                mimeType: mime,
                sizeBytes: AttachmentPolicy.maxAttachmentBytes
            )
            switch result {
            case .success(let validated):
                #expect(validated.mimeType == mime)
                #expect(validated.sizeBytes == AttachmentPolicy.maxAttachmentBytes)
            case .failure(let error):
                Issue.record("Expected \(mime) to be accepted, got \(error)")
            }
        }
    }

    @Test("Rejects files exceeding 20 MB, empty files, and unsupported MIME types before upload")
    func rejectsOversizedEmptyAndUnsupportedFiles() {
        let oversized = AttachmentPolicy.validate(
            filename: "large.pdf",
            mimeType: "application/pdf",
            sizeBytes: AttachmentPolicy.maxAttachmentBytes + 1
        )
        #expect(
            oversized
                == .failure(
                    .exceedsSizeLimit(
                        filename: "large.pdf",
                        sizeBytes: AttachmentPolicy.maxAttachmentBytes + 1,
                        maxBytes: AttachmentPolicy.maxAttachmentBytes
                    )
                )
        )

        let empty = AttachmentPolicy.validate(
            filename: "empty.txt",
            mimeType: "text/plain",
            sizeBytes: 0
        )
        #expect(empty == .failure(.emptyFile(filename: "empty.txt")))

        for unsupported in ["application/zip", "image/svg+xml", "text/html", "application/x-msdownload"] {
            let result = AttachmentPolicy.validate(
                filename: "archive.bin",
                mimeType: unsupported,
                sizeBytes: 1024
            )
            #expect(result == .failure(.unsupportedMimeType(filename: "archive.bin", mimeType: unsupported)))
        }
    }

    @Test("Normalizes MIME parameters, aliases, filename fallbacks, and HEIC/HEIF transcode flag")
    func normalizesMimeAndHeicTranscodeFlag() {
        #expect(AttachmentPolicy.normalizeMimeType("text/plain; charset=utf-8") == "text/plain")
        #expect(AttachmentPolicy.normalizeMimeType("IMAGE/JPG") == "image/jpeg")
        #expect(AttachmentPolicy.normalizeMimeType("audio/x-m4a") == "audio/m4a")
        #expect(AttachmentPolicy.normalizeMimeType("audio/x-wav") == "audio/wav")
        #expect(AttachmentPolicy.normalizeMimeType("application/octet-stream", filename: "clip.webm") == "video/webm")
        #expect(AttachmentPolicy.normalizeMimeType(nil, filename: "notes.txt") == "text/plain")

        #expect(AttachmentPolicy.shouldTranscodeToJPEG(mimeType: "image/heic"))
        #expect(AttachmentPolicy.shouldTranscodeToJPEG(mimeType: "image/heif"))
        #expect(!AttachmentPolicy.shouldTranscodeToJPEG(mimeType: "image/jpeg"))
        #expect(!AttachmentPolicy.shouldTranscodeToJPEG(mimeType: "image/png"))
        #expect(AttachmentPolicy.jpegFilename(from: "IMG_1234.HEIC") == "IMG_1234.jpg")
    }

    // MARK: - Multipart Upload & Signed URL API

    @Test("Uploads repeatable multipart files field to POST /api/v1/files with auth headers and error decoding")
    func uploadsMultipartFilesAndHandlesErrors() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-upload-1", for: serverURL)

        let capturedContentType = OSAllocatedUnfairLock<String?>(initialState: nil)
        let capturedBody = OSAllocatedUnfairLock<Data>(initialState: Data())
        let capturedAuth = OSAllocatedUnfairLock<String?>(initialState: nil)

        let session = MockURLProtocol.makeSession { request in
            capturedContentType.withLock { $0 = request.value(forHTTPHeaderField: "Content-Type") }
            capturedAuth.withLock { $0 = request.value(forHTTPHeaderField: "Authorization") }

            let bodyData = Self.readBody(from: request)
            capturedBody.withLock { $0 = bodyData }

            let json = #"""
            [
              {
                "key": "uploads/uuid-1",
                "url": "https://silo.local/uploads/uuid-1?X-Amz-Signature=sig1",
                "name": "photo.jpg",
                "contentType": "image/jpeg"
              },
              {
                "key": "uploads/uuid-2",
                "url": "https://silo.local/uploads/uuid-2?X-Amz-Signature=sig2",
                "name": "report.pdf",
                "contentType": "application/pdf"
              }
            ]
            """#
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 201,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(json.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: session,
                sessionStore: InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL)),
                credentialStore: credentials
            )
        )

        let payloads = [
            FileUploadPayload(filename: "photo.jpg", contentType: "image/jpeg", data: Data([0xFF, 0xD8, 0xFF])),
            FileUploadPayload(filename: "report.pdf", contentType: "application/pdf", data: Data("%PDF-1.7".utf8)),
        ]

        let uploaded = try await client.uploadFiles(payloads)
        #expect(uploaded.count == 2)
        #expect(uploaded[0].key == "uploads/uuid-1")
        #expect(uploaded[1].key == "uploads/uuid-2")

        let contentType = try #require(capturedContentType.withLock { $0 })
        #expect(contentType.hasPrefix("multipart/form-data; boundary="))
        #expect(capturedAuth.withLock { $0 } == "Bearer tok-upload-1")

        let bodyString = String(decoding: capturedBody.withLock { $0 }, as: UTF8.self)
        #expect(bodyString.contains(#"name="files"; filename="photo.jpg""#))
        #expect(bodyString.contains("Content-Type: image/jpeg"))
        #expect(bodyString.contains(#"name="files"; filename="report.pdf""#))
        #expect(bodyString.contains("Content-Type: application/pdf"))
    }

    @Test("GET /api/v1/files/url sends key and optional downloadName query params")
    func getFileUrlSendsKeyAndDownloadName() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.com")
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        try credentials.saveSessionToken("tok-url", for: serverURL)

        let capturedURLs = OSAllocatedUnfairLock<[URL]>(initialState: [])
        let session = MockURLProtocol.makeSession { request in
            capturedURLs.withLock { $0.append(request.url!) }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"url":"https://s3.local/signed?X-Amz-Signature=abc"}"#.utf8))
        }

        let client = KorgiAPIClient(
            http: KorgiHTTPClient(
                session: session,
                sessionStore: InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL)),
                credentialStore: credentials
            )
        )

        _ = try await client.getFileUrl(key: "uploads/abc")
        _ = try await client.getFileUrl(key: "generated/doc", downloadName: "Report.pdf")

        let urls = capturedURLs.withLock { $0 }
        #expect(urls.count == 2)

        let firstItems = URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(firstItems.first(where: { $0.name == "key" })?.value == "uploads/abc")
        #expect(firstItems.first(where: { $0.name == "downloadName" }) == nil)

        let secondItems = URLComponents(url: urls[1], resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(secondItems.first(where: { $0.name == "key" })?.value == "generated/doc")
        #expect(secondItems.first(where: { $0.name == "downloadName" })?.value == "Report.pdf")
    }

    // MARK: - SignedURLCache

    @Test("SignedURLCache caches in memory, expires after TTL, separates downloadName, and coalesces concurrent requests")
    func signedURLCacheLifecycleAndCoalescing() async throws {
        final class MockSigner: FileURLSigningClient, @unchecked Sendable {
            private let lock = OSAllocatedUnfairLock<Int>(initialState: 0)
            var callCount: Int { lock.withLock { $0 } }

            func getFileUrl(key: String, downloadName: String?) async throws(KorgiAPIError) -> SignedUrl {
                let n = lock.withLock { count -> Int in
                    count += 1
                    return count
                }
                try? await Task.sleep(for: .milliseconds(15))
                let suffix = downloadName.map { "&dl=\($0)" } ?? ""
                return SignedUrl(url: "https://s3.local/\(key)?call=\(n)\(suffix)")
            }
        }

        let clock = OSAllocatedUnfairLock<Date>(initialState: Date(timeIntervalSince1970: 1_700_000_000))
        let signer = MockSigner()
        let cache = SignedURLCache(
            signer: signer,
            ttl: 3000,
            now: { clock.withLock { $0 } }
        )

        // Coalesce concurrent requests for the same key
        async let u1 = cache.resolveURL(forKey: "uploads/img-1")
        async let u2 = cache.resolveURL(forKey: "uploads/img-1")
        let (first, second) = try await (u1, u2)
        #expect(first == second)
        #expect(signer.callCount == 1)

        // Subsequent hit within TTL uses memory cache
        let cached = try await cache.resolveURL(forKey: "uploads/img-1")
        #expect(cached == first)
        #expect(signer.callCount == 1)

        // Separate entry for downloadName
        let download = try await cache.resolveURL(forKey: "uploads/img-1", downloadName: "photo.jpg")
        #expect(download.absoluteString.contains("dl=photo.jpg"))
        #expect(signer.callCount == 2)

        // Advance clock past TTL -> refreshes automatically
        clock.withLock { $0 = $0.addingTimeInterval(3001) }
        let refreshed = try await cache.resolveURL(forKey: "uploads/img-1")
        #expect(refreshed != first)
        #expect(signer.callCount == 3)

        // Force refresh bypasses unexpired entry
        let forced = try await cache.resolveURL(forKey: "uploads/img-1", forceRefresh: true)
        #expect(forced != refreshed)
        #expect(signer.callCount == 4)

        // Seed populates cache without network call, clearAll wipes it
        let seededURL = URL(string: "https://s3.local/uploads/seeded?X-Amz-Signature=fresh")!
        await cache.seed(key: "uploads/seeded", url: seededURL)
        let fromSeed = try await cache.resolveURL(forKey: "uploads/seeded")
        #expect(fromSeed == seededURL)
        #expect(signer.callCount == 4)

        await cache.clearAll()
        let afterClear = try await cache.resolveURL(forKey: "uploads/seeded")
        #expect(afterClear != seededURL)
        #expect(signer.callCount == 5)
    }

    // MARK: - S3 Key Contract & Streamed data-file Transitions

    @Test("User file part encodes opaque S3 key in url field and ChatFileAttachment resolves it")
    func userFilePartUsesOpaqueKeyInURLField() throws {
        let part = MessagePart.file(
            .uploadReference(
                key: "uploads/abc-123",
                mediaType: "image/jpeg",
                filename: "vacation.jpg"
            )
        )

        let data = try KorgiCoding.makeEncoder().encode(part)
        let raw = try KorgiCoding.makeDecoder().decode([String: JSONValue].self, from: data)
        #expect(raw["type"]?.stringValue == "file")
        #expect(raw["url"]?.stringValue == "uploads/abc-123")
        #expect(raw["mediaType"]?.stringValue == "image/jpeg")
        #expect(raw["filename"]?.stringValue == "vacation.jpg")
        #expect(raw["key"] == nil)

        let decoded = try KorgiCoding.makeDecoder().decode(MessagePart.self, from: data)
        let attachments = ChatFileAttachment.extract(from: [decoded])
        #expect(attachments.count == 1)
        #expect(attachments[0].storageKey == "uploads/abc-123")
        #expect(attachments[0].kind == .image)
        #expect(attachments[0].status == .done)
    }

    @Test("ChatStreamReducer updates streamed data-file parts in place across transferring, done, and error")
    func chatStreamReducerTracksDataFileStatusTransitions() throws {
        var state = StreamingTurnState()

        let transferring = try StreamChunk.decode(
            from: #"{"type":"data-file","id":"file-1","data":{"id":"file-1","filename":"chart.png","mediaType":"image/png","status":"transferring"}}"#
        )
        ChatStreamReducer.reduce(&state, chunk: transferring)
        #expect(state.fileAttachments.count == 1)
        #expect(state.fileAttachments[0].status == .transferring)
        #expect(state.fileAttachments[0].filename == "chart.png")

        let done = try StreamChunk.decode(
            from: #"{"type":"data-file","id":"file-1","data":{"id":"file-1","key":"generated/chart-uuid","filename":"chart.png","mediaType":"image/png","status":"done"}}"#
        )
        ChatStreamReducer.reduce(&state, chunk: done)
        #expect(state.fileAttachments.count == 1)
        #expect(state.fileAttachments[0].status == .done)
        #expect(state.fileAttachments[0].storageKey == "generated/chart-uuid")
        #expect(state.fileAttachments[0].kind == .image)

        let failed = try StreamChunk.decode(
            from: #"{"type":"data-file","id":"file-2","data":{"id":"file-2","filename":"export.pdf","mediaType":"application/pdf","status":"error","error":"Generation failed"}}"#
        )
        ChatStreamReducer.reduce(&state, chunk: failed)
        #expect(state.fileAttachments.count == 2)
        #expect(state.fileAttachments[1].status == .error("Generation failed"))
        #expect(state.fileAttachments[1].kind == .pdf)
    }

    @Test("Deduplicates stored file and data-file parts sharing the same storage key")
    func deduplicatesStoredAndDataFilePartsByStorageKey() {
        let parts: [MessagePart] = [
            .data(.init(
                type: "data-file",
                id: "df-1",
                data: .object([
                    "key": .string("generated/report-1"),
                    "filename": .string("report.pdf"),
                    "mediaType": .string("application/pdf"),
                    "status": .string("transferring"),
                ])
            )),
            .file(.init(
                url: "generated/report-1",
                mediaType: "application/pdf",
                filename: "report.pdf"
            )),
        ]

        let extracted = ChatFileAttachment.extract(from: parts)
        #expect(extracted.count == 1)
        #expect(extracted[0].storageKey == "generated/report-1")
        #expect(extracted[0].status == .done)
    }

    private static func readBody(from request: URLRequest) -> Data {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else {
            return Data()
        }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count > 0 {
                data.append(buffer, count: count)
            } else {
                break
            }
        }
        return data
    }
}
