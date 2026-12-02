# Korgi for iOS

Native SwiftUI iOS client (`si.korgi.app`, iOS 17+) for a self-hosted [Korgi](https://github.com/korgisi/korgi) server.

## Architecture

- **`App/`** — Main SwiftUI iOS app target (`si.korgi.app`), Debug/Release `xcconfig` wiring, `Info.plist` (ATS with `NSAllowsLocalNetworking = true`, custom URL scheme `korgi://mcp-auth`, `en`/`ru` localizations), and App Group / Keychain entitlements.
- **`NotificationService/`** — Notification Service Extension (`si.korgi.app.notification-service`) sharing App Group `group.si.korgi.app` and Keychain access group with the main app to decrypt end-to-end AES-256-GCM push notification previews.
- **`Packages/KorgiCore/`** — Local Swift Package containing:
  - Runtime server URL normalization (`ServerURL`) and non-secret session metadata (`UserDefaultsServerSessionStore`).
  - `URLSession` HTTP client (`KorgiHTTPClient`, `KorgiAPIClient`) with automatic headers (`Authorization`, `Accept`, `Accept-Language: en|ru`, `X-Timezone`, `X-App-Version`), structured `{ error: { code, message, details? } }` parsing, and global `401` / `426` handling.
  - Shared App Group Keychain storage (`SystemKeychainStore`, `CredentialStore`, `kSecAttrAccessibleAfterFirstUnlock`) scoped per server URL for bearer tokens and 32-byte push preview encryption keys, plus AES-256-GCM preview decryption (`PushPreviewDecryptor`).
  - OpenAPI-backed `Codable` DTOs with ISO-8601 UTC date decoding (with and without fractional seconds), open `parts`/`metadata` dictionaries (`JSONValue`), and unknown enum/part fallbacks.
  - Offline cache invariants (`OfflineCacheStore`, `SignedURLSanitizer`) guaranteeing incognito chats and signed S3 URLs are never written to disk.
- **`Packages/KorgiPersistence/`** — SwiftData `@Model` entities (`CachedChatSummary`, `CachedChatDetail`, `CachedBot`) and `@ModelActor` backend (`SwiftDataOfflineCacheBackend`) powering `OfflineCacheStore`.

## Commands

```bash
# Run core unit & OpenAPI fixture tests (works with Command Line Tools or Xcode)
cd Packages/KorgiCore && swift test

# Run SwiftData integration tests (requires Xcode)
cd Packages/KorgiPersistence && swift test

# Regenerate Korgi.xcodeproj after editing project.yml
xcodegen generate

# Build for iOS Simulator / generic iOS device (requires Xcode)
xcodebuild build -project Korgi.xcodeproj -scheme Korgi -destination "generic/platform=iOS" CODE_SIGNING_ALLOWED=NO
```
