# Korgi for iOS

Native SwiftUI iOS client (`si.korgi.app`, iOS 17+) for a self-hosted [Korgi](https://github.com/korgisi/korgi) server.

## Architecture

- **`App/`** — Main SwiftUI iOS app target (`si.korgi.app`), Debug/Release `xcconfig` wiring, `Info.plist` (ATS with `NSAllowsLocalNetworking = true`, custom URL scheme `korgi://mcp-auth`, `en`/`ru` localizations), `PrivacyInfo.xcprivacy`, and App Group / Keychain entitlements.
- **`NotificationService/`** — Notification Service Extension (`si.korgi.app.notification-service`) sharing App Group `group.si.korgi.app` and Keychain access group with the main app to decrypt end-to-end AES-256-GCM push notification previews.
- **`Packages/KorgiCore/`** — Local Swift Package containing:
  - Runtime server URL normalization (`ServerURL`) and non-secret session metadata (`UserDefaultsServerSessionStore`).
  - `URLSession` HTTP client (`KorgiHTTPClient`, `KorgiAPIClient`) with automatic headers (`Authorization`, `Accept`, `Accept-Language: en|ru`, `X-Timezone`, `X-App-Version`), structured `{ error: { code, message, details? } }` parsing, and global `401` / `426` handling.
  - Shared App Group Keychain storage (`SystemKeychainStore`, `CredentialStore`, `kSecAttrAccessibleAfterFirstUnlock`) scoped per server URL for bearer tokens and 32-byte push preview encryption keys, plus AES-256-GCM preview decryption (`PushPreviewDecryptor`).
  - OpenAPI-backed `Codable` DTOs with ISO-8601 UTC date decoding (with and without fractional seconds), open `parts`/`metadata` dictionaries (`JSONValue`), and unknown enum/part fallbacks.
  - Offline cache invariants (`OfflineCacheStore`, `SignedURLSanitizer`) guaranteeing incognito chats and signed S3 URLs are never written to disk.
- **`Packages/KorgiPersistence/`** — SwiftData `@Model` entities (`CachedChatSummary`, `CachedChatDetail`, `CachedBot`) and `@ModelActor` backend (`SwiftDataOfflineCacheBackend`) powering `OfflineCacheStore`.

## Building and Running from Source

### Prerequisites

- macOS with **Xcode 16+** (iOS 17+ SDK)
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) — only needed if you edit `project.yml`
- A running [Korgi server](https://github.com/korgisi/korgi) (local dev server or self-hosted HTTPS instance)

### 1. Clone and configure local signing

`Config/Base.xcconfig` automatically includes an untracked `Config/Local.xcconfig` if present. Create it to set your Apple Development Team (and optionally a prefilled Debug server URL):

```bash
cat > Config/Local.xcconfig <<'EOF'
DEVELOPMENT_TEAM = YOUR_APPLE_TEAM_ID
// Optional: prefill the onboarding URL in Debug builds only (never applied to Release).
// Note: `//` starts a comment in xcconfig files, so `$()` is required to escape `//`.
KORGI_DEBUG_DEFAULT_SERVER_URL = http:/$()/127.0.0.1:8080
EOF
```

### 2. Run on iOS Simulator

1. Open `Korgi.xcodeproj` in Xcode.
2. Select the **Korgi** scheme and any iPhone or iPad Simulator (iOS 17+).
3. Press **Run (`⌘R`)**.
4. Enter your Korgi server URL (e.g. `http://127.0.0.1:8080` for a local server) and sign in with your server's `ADMIN_USERNAME` and `ADMIN_PASSWORD`.

### 3. Run on a physical device (custom forks / personal builds)

Apple requires bundle IDs and App Groups to be unique per Apple Developer account. If you are building your own signed copy for a physical device:

1. Update `bundleIdPrefix` and the `PRODUCT_BUNDLE_IDENTIFIER` values in `project.yml` (e.g. `com.example.korgi` and `com.example.korgi.notification-service`).
2. Override `KORGI_APP_GROUP` in `Config/Local.xcconfig` (e.g. `group.com.example.korgi`). `KORGI_KEYCHAIN_ACCESS_GROUP`, the entitlements, and the runtime `KorgiAppGroup` / `KorgiKeychainAccessGroup` Info.plist keys automatically follow this override for both the main app and the Notification Service Extension.
3. Regenerate the Xcode project:
   ```bash
   xcodegen generate
   ```
4. Ensure Push Notifications and App Groups are enabled for your bundle ID in Xcode's **Signing & Capabilities** tab (or remove `aps-environment` from `App/Korgi.entitlements` if building with a free personal Apple ID without push notifications).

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

## TestFlight & App Store Release Pipeline

Releases are automated via [`.github/workflows/release.yml`](.github/workflows/release.yml) using `xcodebuild` and the App Store Connect API (no Fastlane required). It triggers on `v*` git tags or manual `workflow_dispatch` runs and uploads signed Release archives + dSYMs directly to TestFlight.

### Required GitHub Actions Secrets (`testflight` environment)

Configure the `testflight` GitHub Actions environment with **Deployment branches and tags** restricted to `main` and `v*` tags, and enable **Required reviewers** so unreviewed branches or revisions cannot access signing credentials.

| Secret | Description |
|---|---|
| `APPLE_TEAM_ID` | 10-character Apple Developer Team ID |
| `APP_STORE_CONNECT_API_KEY_ID` | App Store Connect API Key ID (use the narrowest role needed, e.g. App Manager scoped to Korgi) |
| `APP_STORE_CONNECT_API_ISSUER_ID` | App Store Connect API Issuer ID (UUID) |
| `APP_STORE_CONNECT_API_KEY_P8` | Base64-encoded contents of `AuthKey_<KEY_ID>.p8` (`base64 -i AuthKey_*.p8 \| pbcopy`) |
| `APPLE_DISTRIBUTION_CERT_P12` | Base64-encoded Apple Distribution signing certificate (`.p12`) exported from Keychain Access |
| `APPLE_DISTRIBUTION_CERT_PASSWORD` | Password protecting the `.p12` file |

### Manual upload via Xcode Organizer

You can also archive and upload locally without CI:

1. Set `DEVELOPMENT_TEAM` in `Config/Local.xcconfig` and set `CURRENT_PROJECT_VERSION` in `Config/Base.xcconfig` to a build number that will not collide with CI.
   - CI defaults `CURRENT_PROJECT_VERSION` to `github.run_number` (not `Config/Base.xcconfig`). If you upload manually with a number that CI would pick next, App Store Connect will reject the duplicate — either reserve a distinct higher build number for manual uploads or pass the `build_number` input override when triggering `workflow_dispatch` in GitHub Actions.
2. In Xcode, select **Any iOS Device (arm64)** and choose **Product → Archive**.
3. In the Organizer window, click **Distribute App → App Store Connect → Upload**.
