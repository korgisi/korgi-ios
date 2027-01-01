import Foundation

/// Strips ephemeral signed file URLs from chat payloads before offline persistence.
///
/// Signed S3/storage URLs are short-lived credentials and must never be written to disk;
/// cached messages keep object `key`s so the app can request a fresh signed URL once online.
public enum SignedURLSanitizer {
    private static let signedURLFieldNames: Set<String> = [
        "signedurl",
        "signed_url",
        "presignedurl",
        "presigned_url",
    ]

    private static let signedQueryIndicators: [String] = [
        "x-amz-signature",
        "x-amz-credential",
        "x-amz-security-token",
        "x-goog-signature",
        "awsaccesskeyid",
        "sig=",
    ]

    public static func sanitize(_ chat: ChatDetail) -> ChatDetail {
        ChatDetail(
            id: chat.id,
            botId: chat.botId,
            title: chat.title,
            modelId: chat.modelId,
            isIncognito: chat.isIncognito,
            pinnedAt: chat.pinnedAt,
            createdAt: chat.createdAt,
            updatedAt: chat.updatedAt,
            messages: chat.messages.map(sanitize),
            hasMoreMessages: chat.hasMoreMessages,
            nextCursor: chat.nextCursor,
            pendingRequests: chat.pendingRequests.map(sanitize),
            answeredRequests: chat.answeredRequests.map(sanitize),
            queuedMessages: chat.queuedMessages.map(sanitize),
            pendingFollowUps: chat.pendingFollowUps.map(sanitize),
            todos: chat.todos,
            artifacts: chat.artifacts.map(sanitize),
            activeGoal: chat.activeGoal
        )
    }

    public static func sanitize(_ followUp: PendingFollowUp) -> PendingFollowUp {
        PendingFollowUp(
            jobId: followUp.jobId,
            chatId: followUp.chatId,
            title: redactEmbeddedSignedURLs(followUp.title),
            scheduledFor: followUp.scheduledFor,
            timezone: followUp.timezone,
            createdAt: followUp.createdAt
        )
    }

    public static func sanitize(_ artifact: ArtifactSummary) -> ArtifactSummary {
        ArtifactSummary(
            id: artifact.id,
            chatId: artifact.chatId,
            botId: artifact.botId,
            botName: artifact.botName.map(redactEmbeddedSignedURLs),
            title: redactEmbeddedSignedURLs(artifact.title),
            kind: artifact.kind,
            language: artifact.language.map(redactEmbeddedSignedURLs),
            latestVersion: artifact.latestVersion,
            createdAt: artifact.createdAt,
            updatedAt: artifact.updatedAt
        )
    }

    public static func sanitize(_ message: ChatMessage) -> ChatMessage {
        ChatMessage(
            id: message.id,
            role: message.role,
            parts: message.parts.map(sanitize),
            metadata: message.metadata.map(sanitizeDictionary),
            runId: message.runId,
            isForked: message.isForked,
            createdAt: message.createdAt,
            bookmarkedAt: message.bookmarkedAt
        )
    }

    public static func sanitize(_ queued: QueuedMessage) -> QueuedMessage {
        QueuedMessage(
            id: queued.id,
            chatId: queued.chatId,
            runId: queued.runId,
            mode: queued.mode,
            parts: queued.parts.map(sanitize),
            createdAt: queued.createdAt
        )
    }

    public static func sanitize(_ request: PendingRunRequest) -> PendingRunRequest {
        PendingRunRequest(
            id: request.id,
            runId: request.runId,
            kind: request.kind,
            status: request.status,
            toolCallId: request.toolCallId,
            toolName: request.toolName,
            payload: sanitizeDictionary(request.payload),
            answer: request.answer.map(sanitizeDictionary),
            createdAt: request.createdAt,
            answeredAt: request.answeredAt
        )
    }

    public static func sanitize(_ part: MessagePart) -> MessagePart {
        switch part {
        case .text(let text):
            return .text(
                MessagePart.TextPart(
                    text: text.text,
                    extra: sanitizeDictionary(text.extra)
                )
            )
        case .file(let file):
            let sanitizedURL: String? = {
                guard let raw = file.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                      isOpaqueStorageKey(raw)
                else {
                    return nil
                }
                return raw
            }()
            return .file(
                MessagePart.FilePart(
                    key: file.key,
                    url: sanitizedURL,
                    mediaType: file.mediaType,
                    contentType: file.contentType,
                    filename: file.filename,
                    name: file.name,
                    extra: sanitizeDictionary(file.extra)
                )
            )
        case .reasoning(let reasoning):
            return .reasoning(
                MessagePart.ReasoningPart(
                    text: reasoning.text,
                    extra: sanitizeDictionary(reasoning.extra)
                )
            )
        case .data(let data):
            return .data(
                MessagePart.DataPart(
                    type: data.type,
                    id: data.id,
                    data: sanitizeValue(data.data),
                    extra: sanitizeDictionary(data.extra)
                )
            )
        case .unknown(let unknown):
            return .unknown(
                MessagePart.UnknownPart(
                    type: unknown.type,
                    raw: sanitizeDictionary(unknown.raw)
                )
            )
        }
    }

    public static func sanitizeDictionary(_ dict: [String: JSONValue]) -> [String: JSONValue] {
        var result: [String: JSONValue] = [:]
        result.reserveCapacity(dict.count)

        for (key, value) in dict {
            let loweredKey = key.lowercased()
            if signedURLFieldNames.contains(loweredKey) {
                continue
            }
            if case .string(let string) = value, isSignedFileURL(string) {
                continue
            }
            result[key] = sanitizeValue(value)
        }
        return result
    }

    public static func sanitizeValue(_ value: JSONValue) -> JSONValue {
        switch value {
        case .object(let dict):
            return .object(sanitizeDictionary(dict))
        case .array(let items):
            return .array(items.map(sanitizeValue))
        case .string(let string):
            if isSignedFileURL(string) {
                return .null
            }
            return .string(redactEmbeddedSignedURLs(string))
        case .integer, .number, .bool, .null:
            return value
        }
    }

    /// Redacts signed S3/storage URLs embedded inside free-form prose (such as answer notes or
    /// text inputs) while preserving surrounding text and ordinary unsigned URLs.
    public static func redactEmbeddedSignedURLs(_ text: String) -> String {
        let lowered = text.lowercased()
        guard lowered.contains("http://") || lowered.contains("https://") else {
            return text
        }
        guard let detector = try? NSRegularExpression(
            pattern: #"https?://[^\s"'<>)\]]+"#,
            options: [.caseInsensitive]
        ) else {
            return text
        }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let matches = detector.matches(in: text, options: [], range: nsRange)
        guard !matches.isEmpty else { return text }

        let trailingPunctuation = CharacterSet(charactersIn: ".,;:!?")
        var output = text
        for match in matches.reversed() {
            guard let range = Range(match.range, in: output) else { continue }
            var urlRange = range
            while urlRange.lowerBound < urlRange.upperBound {
                let prevIndex = output.index(before: urlRange.upperBound)
                let scalarView = output[prevIndex...prevIndex].unicodeScalars
                if let scalar = scalarView.first, trailingPunctuation.contains(scalar) {
                    urlRange = urlRange.lowerBound..<prevIndex
                } else {
                    break
                }
            }
            let candidate = String(output[urlRange])
            if isSignedFileURL(candidate) {
                output.replaceSubrange(urlRange, with: "[redacted-url]")
            }
        }
        return output
    }

    public static func isSignedFileURL(_ string: String) -> Bool {
        let lowered = string.lowercased()
        guard lowered.hasPrefix("http://") || lowered.hasPrefix("https://"),
              let queryStart = lowered.firstIndex(of: "?")
        else {
            return false
        }
        let query = String(lowered[queryStart...])
        if signedQueryIndicators.contains(where: { query.contains($0) }) {
            return true
        }
        if query.contains("signature=") && query.contains("expires=") {
            return true
        }
        return false
    }

    /// Returns true when `string` represents an opaque object storage key (e.g. `uploads/<uuid>`,
    /// `generated/<uuid>`) rather than an HTTP(S), blob, data, or signed URL.
    public static func isOpaqueStorageKey(_ string: String) -> Bool {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lowered = trimmed.lowercased()
        if lowered.hasPrefix("http://")
            || lowered.hasPrefix("https://")
            || lowered.hasPrefix("blob:")
            || lowered.hasPrefix("data:")
            || lowered.hasPrefix("file:")
        {
            return false
        }
        return !isSignedFileURL(trimmed)
    }
}
