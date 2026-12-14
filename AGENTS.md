# AGENTS.md

`korgisi/korgi-ios` — native SwiftUI iOS client (`si.korgi.app`, iOS 17+) for a self-hosted `korgisi/korgi` server.

See `README.md` for target overview and `ARCHITECTURE.md` for repo-wide patterns (layers, session truth vs ephemeral view state, two-tier caching & iOS memory bounds, optimistic projections, streaming & lifecycle recovery, and the Architecture Decision Log) — these are enforced conventions, not aspirations. When you change an architectural boundary or introduce a new cross-cutting pattern, update `ARCHITECTURE.md` in the same PR.

## Hard invariants

- **Runtime server URL only:** never hardcode a production server URL in code or `Release.xcconfig` (an optional `KORGI_DEBUG_DEFAULT_SERVER_URL` is allowed in `Debug.xcconfig` / untracked `Config/Local.xcconfig` only). One active server at a time.
- **Secrets live only in Keychain:** bearer session tokens and 32-byte push preview `encryptionKey`s are stored in the shared App Group Keychain (`kSecAttrAccessibleAfterFirstUnlock`) scoped to the normalized `ServerURL`. Never store tokens or keys in `UserDefaults`, SwiftData, or logs.
- **Never persist incognito chats or signed file URLs:** all offline caching goes through `OfflineCacheStore` and `SignedURLSanitizer`. Incognito chats must never be written to disk, and signed S3 URLs must be stripped before persistence.
- **Atomic & transactional optimistic updates:** treat every optimistic mutation as one logical transaction with explicit speculative, commit, and rollback phases:
  - Keep unconfirmed in-flight mutations strictly in memory (tracked in dedicated pending-mutation state). Never mark an optimistic mutation as server-confirmed (e.g., `confirmedDeletedBotIds`), never write speculative state to `OfflineCacheStore`, and never fire irreversible or destructive dependent side effects (such as `resetForNewChat()`, clearing drafts/attachments, cancelling uploads, or evicting offline details) until the server confirms the change (or confirms absence via `404`).
  - Advance mutation-generation counters on every optimistic mutation and guard background refresh/snapshot commits against those counters so late server responses cannot resurrect deleted rows or overwrite newer local state.
  - On failure, roll back all optimistic state atomically (including optimistic sidebar rows for failed first sends when the server did not create the chat) and reconcile dependent views cleanly.
- **Branch on `error.code`, never `message`:** all API error handling inspects `ErrorBody.code` (`ApiErrorCode`). Global `426` (`app_outdated`) presents the blocking "Update Korgi" screen; global `401` (`unauthorized`) on authenticated requests clears the Keychain token for that server and returns to Login for the same server.
- **Defensive decoding:** every API enum includes an `.unknown(String)` fallback, and `MessagePart` decodes unknown future part types into `.unknown` without failing.
- **ATS:** require HTTPS in general (`NSAllowsArbitraryLoads = false`) with `NSAllowsLocalNetworking = true` for self-hosted LAN servers.
- **No ticket keys in code:** never reference issue tracker keys in code, comments, test names, strings, or config files.

## Project structure & commands

`Korgi.xcodeproj` is generated from `project.yml` using XcodeGen (`xcodegen generate`).

```bash
cd Packages/KorgiCore && swift test          # Unit + OpenAPI fixture tests
cd Packages/KorgiPersistence && swift test   # SwiftData tests (requires Xcode)
xcodegen generate                            # Regenerate Korgi.xcodeproj from project.yml
```
