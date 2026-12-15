# Architecture

`korgisi/korgi-ios` is the native SwiftUI iOS client (`si.korgi.app`, iOS 17+, Swift 6 strict concurrency) for a self-hosted [`korgisi/korgi`](https://github.com/korgisi/korgi) server. The app connects to one user-configured server at a time over HTTPS + SSE, decrypts end-to-end push previews in a companion Notification Service Extension, and caches recent non-incognito transcripts for instant launch and read-only offline viewing. The conventions below are enforced patterns, not aspirations.

```
┌────────────────────────────────────────────────────────────────────────────┐
│ si.korgi.app (App target — @MainActor @Observable SwiftUI shell & screens) │
│   ├─ AppSessionController (session-scoped truth, realtime SSE, watchdog)   │
│   └─ Ephemeral screen ViewModels (ChatViewModel ~30fps stream, sheets)     │
└──────────────┬─────────────────────────────────────────┬───────────────────┘
               │                                         │
               ▼                                         ▼
┌─────────────────────────────────────────┐ ┌────────────────────────────────┐
│ KorgiCore (pure Swift package, macOS+iOS)│ │ KorgiPersistence (SwiftData)   │
│  ├─ Networking (KorgiHTTPClient/API)    │ │  └─ SwiftDataOfflineCacheBackend│
│  ├─ Streaming (SSEByteParser, Reducer,  │ │     (@ModelActor disk cache)   │
│  │    RealtimeEventLoop, RunWatchdog)   │ └────────────────┬───────────────┘
│  ├─ Cache & Truth (ChatTruthStore,      │                  │
│  │    OfflineCacheStore, Sanitizer)     │◄─────────────────┘
│  └─ Security (Keychain, PushDecryptor)  │
└──────────────┬──────────────────────────┘
               │ Shared App Group (group.si.korgi.app) + Keychain
               ▼
┌─────────────────────────────────────────┐
│ NotificationService (.appex)            │ ◄── APNs ◄── push.korgi.si ◄── korgi server
│  └─ AES-256-GCM push preview decryption │
└─────────────────────────────────────────┘
```

## Layers and Module Boundaries

| Layer | Where | Responsibility |
|-------|-------|----------------|
| Core domain & networking | `Packages/KorgiCore` | Pure Swift (no `SwiftUI` / `UIKit` imports): OpenAPI `Codable` DTOs, `KorgiHTTPClient` / `KorgiAPIClient`, `KorgiStreamClient`, `SSEByteParser`, `ChatStreamReducer`, `ChatTruthStore`, `RunReconciliationWatchdog`, `OfflineCacheStore`, `SignedURLSanitizer`, `CredentialStore`, `PushPreviewDecryptor`. Must compile and pass `swift test` on macOS in under a second |
| Persistence adapter | `Packages/KorgiPersistence` | SwiftData `@Model` schemas and `SwiftDataOfflineCacheBackend` (`@ModelActor`) implementing `OfflineCacheBackend`. Never accessed directly by views; always mediated by `OfflineCacheStore` |
| Session controller | `App/Sources/AppSessionController.swift` | Single `@Observable @MainActor` owner of authenticated session state, `ChatTruthStore`, confirmed lists + optimistic projections, `/api/v1/events` SSE loop, background detail prefetching, and foreground active-run reconciliation |
| Screen ViewModels & Views | `App/Sources/*` | SwiftUI views and ephemeral `@Observable @MainActor` view models (`ChatViewModel`, `BookmarksViewModel`, `McpServersViewModel`) driving screen-local interaction, drafts, sheets, and ~30fps stream rendering |
| Notification Extension | `NotificationService/` | Stateless `UNNotificationServiceExtension` reading the per-server 32-byte encryption key from the shared App Group Keychain to decrypt AES-256-GCM push payloads (`APPLICATION_EXTENSION_API_ONLY = YES`) |

Put new state machines, reducers, parsers, policies, and pure reconciliation logic in `KorgiCore` as `Sendable` value types or actors with deterministic unit tests in `KorgiCoreTests`. Keep `App/` focused on `@MainActor` orchestration and SwiftUI presentation.

## State Ownership: Session Truth vs Ephemeral View State

In SwiftUI, navigation shells (`AuthenticatedHomeView` drawer / split view) **destroy and recreate** screen view models (`ChatViewModel`) whenever the user switches chats, opens bookmarks, or dismisses a sheet. Meanwhile, server runs, `/api/v1/events`, optimistic mutations, and drawer badges outlive any single screen. Splitting cross-screen truth across `AppSessionController` and a disposable `ChatViewModel` causes split-brain bugs (missing user messages on mid-run reopen, stale-cache flashes after background completion, or drawer spinners stuck after an error).

Follow two strict ownership rules:

1. **Cross-screen and turn-boundary truth lives centrally in `AppSessionController` + `ChatTruthStore`.**
   - Confirmed list snapshots (`confirmedChatList`, `confirmedBots`), bounded in-memory confirmed transcripts (`ChatTruthStore.confirmedDetailsByChatId`), per-chat staleness versions, unconfirmed pending user messages (`pendingUserMessagesByChatId`), and coarse run status (`running`, `waiting_input`, terminal) are owned at the session level.
   - A newly created `ChatViewModel` seeds synchronously on `init` from `ChatTruthStore` (confirmed messages + pending user messages + active run state) so frame 1 is already truthful before any async task runs.
   - `ChatViewModel` reports lifecycle transitions back to `AppSessionController` (`recordPendingUserMessage`, `recordLocalRunStarted`, `recordRunHeartbeat`, `recordRunTerminal`, `recordNoActiveRunOnAttach`, `commitConfirmedChatDetail`). An error state and a `.running` indicator are mutually exclusive: any failed send or stream error immediately clears `.running` in `ChatTruthStore`.

2. **Frame-rate (~30fps) streaming and pure UI state stay local to `ChatViewModel`.**
   - Token deltas (`streamingTurn` throttled at ~33ms in `ChatViewModel`), composer text, pending attachment upload progress, scroll position, and sheet state **must never** be pumped through `AppSessionController`. Mutating properties on `AppSessionController` at 30fps would trigger `@Observable` invalidations across the root shell and drawer on every frame.
   - Central state updates only at **coarse lifecycle boundaries** (run started, periodic liveness heartbeat, waiting on user input, run completed/failed/interrupted, confirmed `ChatDetail` commit).

## Caching, Staleness, and iOS Memory Constraints

Web caching patterns (such as TanStack Query) do **not** map 1:1 to iOS. Browser tabs are short-lived; an iOS app's root `AppSessionController` stays resident for days, iOS jetsam aggressively terminates apps holding excessive dirty RAM, and cellular/battery budgets penalize bulk background refetching.

Korgi uses an explicit **two-tier cache** with staleness versioning:

| Tier | Store | Scope & Eviction | Purpose |
|------|-------|------------------|---------|
| Tier 1 (RAM) | `ChatTruthStore` | Bounded LRU (`AppConstants.defaultMaxCachedChats`, 20 non-incognito chats); evicts non-active transcripts on `UIApplication.didReceiveMemoryWarningNotification` while retaining staleness versions, pending user messages, and run state | Zero-latency synchronous seeding on frame 1 when switching or reopening chats |
| Tier 2 (Disk) | `OfflineCacheStore` (`SwiftData`) | Last `defaultMaxCachedChats` non-incognito chats per `ServerURL`, sanitized via `SignedURLSanitizer`, plus durable quarantine and account-owner metadata in `UserDefaultsOfflineCacheMetadataStore`; wiped on sign-out / server change / account switch | Cold-launch bootstrap and read-only offline fallback |

- **Never persist incognito or speculative state to disk.** `ChatTruthStore` and `OfflineCacheStore` both reject `isIncognito == true` transcripts, and unconfirmed optimistic items (`pendingInsertedChatsById`, `pendingUserMessagesByChatId`, pending renames/pins/deletes) exist strictly in memory.
- **Durable cache quarantine & account binding (`OfflineCacheStore`):**
  - Only `SessionManager` lifecycle entry points (`signIn`, `loadCachedBootstrap`, `refreshSession`, `signOut`) and `AppSessionController` `.login` transitions bind (`bindAccount`) or clear (`unbindAccount`) the active `userId` for a `ServerURL`, storing only non-secret `serverURL -> opaque userId` ownership and quarantine flags in `UserDefaultsOfflineCacheMetadataStore`.
  - When `clearAll(for:)`, `clearEverything()`, or a cross-account purge in `bindAccount` fails, `OfflineCacheStore` persists the quarantine flag across app relaunches. Reads throw `OfflineCacheError.quarantined` or `.accountMismatch` (so `AppSessionController` cleanup retains durable retry markers instead of mistaking quarantine for an empty cache), and server-scoped `save*` methods refuse writes while quarantined/mismatched without running bulk deletes (`clearEverything()` is retried only via explicit `retryGlobalPurgeIfNeeded()` during `SessionManager.signIn`, `loadCachedBootstrap`, and `refreshSession`).
- **Staleness versioning prevents stale-cache flashes.** Mutations and realtime events (`run.status`, `chat.updated`) call `markDetailStale(chatId:)`, incrementing a per-chat counter. Every `GET /api/v1/chats/{id}` captures `beginDetailFetch(chatId:)` *before* the network call and only marks the detail fresh on commit if the counter did not advance while the request was in flight. When opening a chat marked stale while online, `ChatViewModel.openChat()` awaits any in-flight prefetch / fresh GET rather than flashing stale pre-run `OfflineCacheStore` data; disk cache is used immediately when fresh or offline.
- **Mark-stale vs targeted prefetch.** Do not prefetch full chat transcripts in bulk (for example, iterating `ChatList` on launch). Eager background `GET /api/v1/chats/{id}` prefetching (`scheduleBackgroundChatPrefetch`) is reserved for targeted single-chat events—such as a non-active regular or bot chat transitioning to a terminal or `waiting_input` run state—and is deduplicated per `chatId` via `inFlightChatPrefetches`.

## Optimistic Mutations (Base + Pure Overlay Projection)

Every optimistic mutation is modeled as a transaction over **confirmed server state + an in-memory pending overlay**:

- **Lists (`AppSessionController`):** `confirmedChatList` and `confirmedBots` hold only server-confirmed rows (the only data ever written to `OfflineCacheStore`). UI views bind to `cachedChatList` and `cachedBots`, which are pure projections (`reconcilingPendingChatMutations`) overlaying `pendingInsertedChatsById`, `pendingDeletedChatIds`, `pendingDeletedBotIds`, `pendingRenameTitlesByChatId`, and `pendingPinStatesByChatId`.
- **Transcripts (`ChatViewModel` + `ChatTruthStore`):** `storedMessages` holds server-confirmed messages; `pendingUserMessageEntries` holds unconfirmed user sends anchored after the preceding stored message ID and deduplicated by `message.id` as soon as a confirmed `ChatDetail` includes them.
- **Generation guards:** every mutation increments its domain counter (`authSessionGeneration`, `chatMutationVersion`, `botMutationVersion`, `botDeletionVersion`, `notificationMutationVersion`, `bookmarkMutationVersion`, `requestMutationVersion`, `goalMutationVersion`). In-flight GET snapshots compare pre- and post-await versions and discard or retry stale responses so late network replies cannot resurrect deleted items or overwrite newer local actions.
- **Deferred destructive side effects:** never clear composer drafts, cancel uploads, evict disk cache, or reset an open chat until the server confirms the destructive mutation (or returns `404`, confirming absence). On failure, remove only the speculative overlay entry and reconcile cleanly.

## Streaming, Realtime SSE, and iOS Lifecycle Recovery

The server's user-level SSE channel (`GET /api/v1/events`) does **not** store or replay missed events, and active run streams (`KorgiStreamClient`) use a 24-hour request timeout (`URLSession.bytes`). On iOS, two OS behaviors break naive SSE assumptions:
1. **Background suspension:** iOS suspends the process seconds after `scenePhase == .background`, freezing timers and silently severing sockets.
2. **Half-open foreground sockets:** if the server restarts or Wi-Fi/cellular drops without a TCP RST, `URLSession.bytes` can hang indefinitely without throwing, leaving UI spinners stuck while the server has already marked the run `completed` or `interrupted`.

Run liveness is therefore enforced by three cooperating mechanisms:

1. **Concurrent reattach before showing processing UI.** When opening or foreground-resuming a chat (`reloadChatAndAttachIfActive`), `attachStream` (`GET /api/v1/chats/{id}/stream`) and `fetchStoredChat` (`GET /api/v1/chats/{id}`) run **concurrently** (`async let`), and `storedMessages` is applied *before* `streamingTurn` / `isStreaming` is published. Even after a force-quit / cold launch mid-run, the server-persisted user message (`seq 0`) and the processing indicator appear on the same render frame with no missing-prompt gap and no duplicate user bubble. If `attachStream` returns an empty `[DONE]` stream (`effectiveRunId == nil`), `recordNoActiveRunOnAttach` immediately clears any stale `.running` flag.
2. **Foreground-only watchdog (`RunReconciliationWatchdog`).** Started automatically by `AppSessionController` **only** while foregrounded and `chatTruthStore.hasRunningChats == true` (zero timers or network traffic when idle or backgrounded). When a running chat has received no stream chunk or realtime confirmation for `staleThresholdSeconds`, `reconcileActiveRuns(onlyStale: true)` probes `GET /api/v1/runs/{id}` over the standard short-timeout REST client:
   - `status == .running && active`: updates `lastConfirmedAt` heartbeat — legitimately slow runs with sparse events are **never** falsely cleared.
   - `status == .waitingInput` or terminal (`completed`, `failed`, `aborted`, `interrupted`, or `404`): updates `ChatTruthStore`, clears the drawer spinner, refreshes list metadata, prefetches `ChatDetail`, and notifies any open `ChatViewModel` (`.serverReconcile`) to disconnect a hung stream and render the stored outcome.
   - Transient transport/5xx failure: tracks `unreachableSince`; once unreachable for `maxUnreachableSeconds`, clears the stuck spinner and records the `runId` in `unreachableRunIdsByChatId` so reconnect recovery can fetch the final outcome when the server returns.
3. **Event-driven foreground & reconnect recovery.** Returning from background (`handleScenePhaseChange(.active)`) or reconnecting `/api/v1/events` (`RealtimeEventLoop.onReconnect`) refreshes session lists, runs `reconcileActiveRuns(onlyStale: false)` across all running and previously-unreachable runs, and signals the open `ChatViewModel` to reattach.

## Security, Error Handling, and Decoding Invariants

See `AGENTS.md` for the complete list of hard invariants enforced across every PR:
- **Runtime server URL & ATS:** no hardcoded production URLs; HTTPS required globally with `NSAllowsLocalNetworking = true` for LAN self-hosting.
- **Secrets in Keychain only:** bearer tokens and 32-byte push preview keys live exclusively in the shared App Group Keychain (`kSecAttrAccessibleAfterFirstUnlock`) scoped per normalized `ServerURL`.
- **Structured error codes & global status routing:** always branch on `KorgiAPIError.errorCode` (`ApiErrorCode`), never `message`. `SessionStateCoordinator` intercepts `401 unauthorized` (clears token for that server → Login) and `426 app_outdated` (presents blocking Update screen) globally across REST and SSE clients.
- **Defensive OpenAPI decoding:** every enum includes `.unknown(String)` and `MessagePart` preserves unknown future part types as `.unknown` without failing chat decoding.

## Architecture Decision Log

Record significant architectural choices and trade-offs here so future contributors and agents preserve intentional constraints.

| Decision | Context & Alternatives Considered | Consequence |
|----------|-----------------------------------|-------------|
| **Session-scoped `ChatTruthStore` + ephemeral `ChatViewModel`** | Keeping optimistic messages and run status inside `ChatViewModel` lost user messages on navigation and left drawer spinners out of sync; moving everything into `AppSessionController` would broadcast 30fps token deltas globally | `ChatTruthStore` (in `KorgiCore`, owned by `AppSessionController`) owns turn-boundary truth, pending sends, staleness, and run status; `ChatViewModel` owns 30fps `streamingTurn` staging and view-local UI state |
| **Bounded LRU + memory-warning eviction on RAM transcripts** | Unlike web tabs (`gcTime`), `AppSessionController` lives for the entire iOS process lifetime; unbounded `[String: ChatDetail]` risks jetsam termination on long tool-heavy chats | `ChatTruthStore` caps `confirmedDetailsByChatId` to `AppConstants.defaultMaxCachedChats` (20) and evicts non-active transcripts on `didReceiveMemoryWarningNotification` while keeping staleness versions, pending messages, and run status |
| **Staleness versioning + targeted single-chat prefetch** | Flashing stale `OfflineCacheStore` data after a background run finishes causes visible transcript pop-in, while bulk-prefetching all chats wastes cellular data and battery | Realtime `run.status` / `chat.updated` mark affected chats stale and deduplicate a single background `getChat` prefetch for non-active chats; `openChat()` awaits in-flight prefetches when stale and online instead of flashing stale disk cache |
| **Foreground REST watchdog (`GET /runs/{id}`) alongside SSE** | `/api/v1/events` does not replay missed events and `URLSession.bytes` (24h timeout) can hang silently on half-open sockets or server restarts; naive client timeouts would falsely clear slow reasoning/tool runs | `RunReconciliationWatchdog` runs only in foreground while runs are active, probing `GET /api/v1/runs/{id}` when heartbeats go quiet: active runs stay alive, terminal runs clear + prefetch, and unreachable servers clear after a bounded grace window and recover on reconnect |
| **Concurrent `attachStream` + `getChat` before publishing `streamingTurn`** | Attaching to `/stream` before `getChat` finishes on cold launch renders the processing indicator without the user's own prompt until the second request lands | `reloadChatAndAttachIfActive` runs both requests in parallel and applies `storedMessages` before setting `streamingTurn` / `isStreaming`, guaranteeing the user prompt and processing indicator render together |
| **Pure `KorgiCore` Swift package for non-UI logic** | Simulator `xcodebuild test` takes tens of seconds to boot and sign; UI-coupled logic slows iteration and is harder to test deterministically | All DTOs, parsers, reducers, `ChatTruthStore`, `RealtimeEventLoop`, `RunReconciliationWatchdog`, and `OfflineCacheStore` live in `KorgiCore` with injectable clocks/sleeps and run via `swift test` in < 1s |
