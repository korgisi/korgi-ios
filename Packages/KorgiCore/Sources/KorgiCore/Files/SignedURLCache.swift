import Foundation

/// Minimal signing interface used by `SignedURLCache` so tests can inject a mock signer.
public protocol FileURLSigningClient: Sendable {
    func getFileUrl(key: String, downloadName: String?) async throws(KorgiAPIError) -> SignedUrl
}

/// Short-lived, purely in-memory cache of signed S3 file URLs resolved via `GET /api/v1/files/url`.
///
/// Server signed URLs expire after 1 hour. Entries are cached only in RAM (never written to
/// SwiftData, `UserDefaults`, or disk) with a conservative TTL so stale links are refreshed
/// before expiry. Concurrent callers requesting the same `(key, downloadName)` share one flight.
public actor SignedURLCache {
    private struct CacheKey: Hashable, Sendable {
        let storageKey: String
        let downloadName: String?
    }

    private struct Entry: Sendable {
        let url: URL
        let expiresAt: Date
    }

    public static let defaultTTL: TimeInterval = 50 * 60 // 50 minutes (10-min safety margin under 1h server expiry)

    private let signer: any FileURLSigningClient
    private let ttl: TimeInterval
    private let now: @Sendable () -> Date

    private var entries: [CacheKey: Entry] = [:]
    private var inFlight: [CacheKey: Task<URL, any Error>] = [:]

    public init(
        signer: any FileURLSigningClient,
        ttl: TimeInterval = SignedURLCache.defaultTTL,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.signer = signer
        self.ttl = ttl
        self.now = now
    }

    /// Resolves a fresh playable/renderable signed URL for an opaque S3 storage key.
    public func resolveURL(
        forKey key: String,
        downloadName: String? = nil,
        forceRefresh: Bool = false
    ) async throws(KorgiAPIError) -> URL {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            throw .invalidURL
        }

        let normalizedDownloadName = downloadName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveDownloadName = (normalizedDownloadName?.isEmpty == false) ? normalizedDownloadName : nil
        let cacheKey = CacheKey(storageKey: trimmedKey, downloadName: effectiveDownloadName)

        if !forceRefresh, let entry = entries[cacheKey], entry.expiresAt > now() {
            return entry.url
        }

        if forceRefresh {
            entries.removeValue(forKey: cacheKey)
        }

        if let existingTask = inFlight[cacheKey] {
            do {
                return try await existingTask.value
            } catch let error as KorgiAPIError {
                throw error
            } catch {
                throw .transport(.unknown, description: error.localizedDescription)
            }
        }

        let signer = self.signer
        let task = Task<URL, any Error> {
            let signed = try await signer.getFileUrl(key: trimmedKey, downloadName: effectiveDownloadName)
            guard let url = URL(string: signed.url) else {
                throw KorgiAPIError.invalidURL
            }
            return url
        }
        inFlight[cacheKey] = task

        do {
            let url = try await task.value
            inFlight.removeValue(forKey: cacheKey)
            entries[cacheKey] = Entry(url: url, expiresAt: now().addingTimeInterval(ttl))
            return url
        } catch let error as KorgiAPIError {
            inFlight.removeValue(forKey: cacheKey)
            throw error
        } catch {
            inFlight.removeValue(forKey: cacheKey)
            throw .transport(.unknown, description: error.localizedDescription)
        }
    }

    /// Seeds a freshly minted signed URL (for example, returned by `POST /api/v1/files`) in RAM only.
    public func seed(key: String, url: URL, downloadName: String? = nil) {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else { return }
        let cacheKey = CacheKey(storageKey: trimmedKey, downloadName: downloadName)
        entries[cacheKey] = Entry(url: url, expiresAt: now().addingTimeInterval(ttl))
    }

    /// Invalidates all cached signed URLs for a given storage key.
    public func invalidate(key: String) {
        entries = entries.filter { $0.key.storageKey != key }
    }

    /// Clears all in-memory signed URLs (for example on sign-out or server switch).
    public func clearAll() {
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
        entries.removeAll()
    }
}
