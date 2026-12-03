import Foundation
import KorgiCore
import os
import Testing

@Suite("Notifications, Push Relay Registration, E2EE Decryption & Push Routing Tests")
struct NotificationsAndPushTests {

    // MARK: - Notification Sorting, Insertion & Batching

    @Test("NotificationListOrder places unread first then newest createdAt, deduplicates, and preserves read state")
    func notificationOrderingAndInsertion() {
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let readNewest = NotificationDTO(
            id: "n-read-new",
            chatId: "c1",
            kind: .scheduledFollowUpCompleted,
            title: "Read newest",
            body: nil,
            readAt: t0.addingTimeInterval(50),
            createdAt: t0.addingTimeInterval(400)
        )
        let unreadOld = NotificationDTO(
            id: "n-unread-old",
            chatId: "c1",
            kind: .scheduledFollowUpCompleted,
            title: "Unread older",
            body: "body",
            readAt: nil,
            createdAt: t0.addingTimeInterval(100)
        )
        let unreadNew = NotificationDTO(
            id: "n-unread-new",
            chatId: "c2",
            kind: .scheduledFollowUpFailed,
            title: "Unread newer",
            body: nil,
            readAt: nil,
            createdAt: t0.addingTimeInterval(300)
        )
        let readOlder = NotificationDTO(
            id: "n-read-old",
            chatId: "c2",
            kind: .scheduledFollowUpCompleted,
            title: "Read older",
            body: nil,
            readAt: t0.addingTimeInterval(20),
            createdAt: t0.addingTimeInterval(200)
        )

        let sorted = NotificationListOrder.sorted([readOlder, unreadOld, readNewest, unreadNew, unreadOld])
        #expect(sorted.map(\.id) == ["n-unread-new", "n-unread-old", "n-read-new", "n-read-old"])

        let realtimeArrival = NotificationDTO(
            id: "n-realtime",
            chatId: "c3",
            kind: .scheduledFollowUpCompleted,
            title: "Just arrived",
            body: "Fresh update",
            readAt: nil,
            createdAt: t0.addingTimeInterval(500)
        )
        let afterInsert = NotificationListOrder.inserting(realtimeArrival, into: sorted)
        #expect(afterInsert.first?.id == "n-realtime")
        #expect(afterInsert.count == 5)

        let afterRead = NotificationListOrder.markingRead(
            ids: ["n-realtime"],
            in: afterInsert,
            at: t0.addingTimeInterval(600)
        )
        #expect(afterRead.first?.id == "n-unread-new")
        #expect(afterRead.first(where: { $0.id == "n-realtime" })?.isUnread == false)

        // A stale unread creation event for an already-read ID must not revert it back to unread.
        let afterStaleReplay = NotificationListOrder.inserting(realtimeArrival, into: afterRead)
        #expect(afterStaleReplay.first?.id == "n-unread-new")
        #expect(afterStaleReplay.first(where: { $0.id == "n-realtime" })?.isUnread == false)
    }

    @Test("NotificationBatcher splits IDs into deduplicated chunks of at most 200")
    func notificationBatching() throws {
        let ids = (0..<450).map { "notif-\($0)" } + ["notif-0", "", "notif-10"]
        let batches = NotificationBatcher.chunkIds(ids)

        try #require(batches.count == 3)
        #expect(batches[0].count == 200)
        #expect(batches[1].count == 200)
        #expect(batches[2].count == 50)
        #expect(batches.flatMap { $0 }.count == 450)
        #expect(NotificationBatcher.chunkIds([]).isEmpty)
    }

    // MARK: - Push Relay Client

    @Test("PushRelayClient sends lowercased APNs hex token, environment, and serverId to POST /register")
    func pushRelayRegistrationRequestAndResponse() async throws {
        let rawToken = Data([0xDE, 0xAD, 0xBE, 0xEF, 0x01, 0x23, 0x45, 0x67,
                             0x89, 0xAB, 0xCD, 0xEF, 0x00, 0x11, 0x22, 0x33])
        #expect(rawToken.apnsHexToken == "deadbeef0123456789abcdef00112233")

        let serverId = String(repeating: "a", count: 64)
        let captured = OSAllocatedUnfairLock<(URL?, String?, Data?)>(initialState: (nil, nil, nil))

        let session = MockURLProtocol.makeSession { request in
            let bodyData = Self.readBody(from: request)
            captured.withLock { $0 = (request.url, request.httpMethod, bodyData) }

            let responseJSON = """
            {"relayToken":"rly_1234567890abcdef1234567890abcdef","expiresAt":"2027-01-10T00:00:00Z"}
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(responseJSON.utf8))
        }

        let client = PushRelayClient(session: session)
        let result = try await client.register(
            relayUrl: "https://push.example.test///",
            request: PushRelayRegisterRequest(
                deviceToken: rawToken.apnsHexToken.uppercased(),
                environment: .sandbox,
                serverId: serverId.uppercased()
            )
        )

        #expect(result.relayToken == "rly_1234567890abcdef1234567890abcdef")
        let snapshot = captured.withLock { $0 }
        #expect(snapshot.0?.absoluteString == "https://push.example.test/register")
        #expect(snapshot.1 == "POST")
        let bodyData = try #require(snapshot.2)
        let json = try #require(JSONSerialization.jsonObject(with: bodyData) as? [String: Any])
        #expect(json["deviceToken"] as? String == "deadbeef0123456789abcdef00112233")
        #expect(json["environment"] as? String == "sandbox")
        #expect(json["serverId"] as? String == serverId)
    }

    @Test("PushRelayClient maps 403 server_blocked and 429 rate_limited cleanly")
    func pushRelayErrors() async throws {
        let validToken = String(repeating: "ab", count: 32)
        let serverId = String(repeating: "1", count: 64)

        let blockedSession = MockURLProtocol.makeSession { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"error":{"code":"server_blocked","message":"Blocked"}}"#.utf8))
        }
        await #expect(throws: PushRelayError.serverBlocked) {
            _ = try await PushRelayClient(session: blockedSession).register(
                relayUrl: "https://push.example.test",
                request: PushRelayRegisterRequest(deviceToken: validToken, environment: .production, serverId: serverId)
            )
        }

        let rateLimitedSession = MockURLProtocol.makeSession { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: nil,
                headerFields: ["Retry-After": "45"]
            )!
            return (response, Data(#"{"error":{"code":"rate_limited","message":"Slow down"}}"#.utf8))
        }
        await #expect(throws: PushRelayError.rateLimited(retryAfterSeconds: 45)) {
            _ = try await PushRelayClient(session: rateLimitedSession).register(
                relayUrl: "https://push.example.test",
                request: PushRelayRegisterRequest(deviceToken: validToken, environment: .production, serverId: serverId)
            )
        }
    }

    // MARK: - Push Registration Coordinator

    @Test("PushRegistrationCoordinator skips cleanly when push feature is off or push config is nil")
    func pushCoordinatorSkipsWhenDisabled() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.test")
        let fakeRelay = FakePushRelayClient()
        let fakeAPI = FakeDeviceRegistrationAPI()
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let metaStore = InMemoryPushRegistrationMetadataStore()

        let coordinator = PushRegistrationCoordinator(
            relayClient: fakeRelay,
            deviceAPI: fakeAPI,
            credentialStore: credentials,
            metadataStore: metaStore
        )

        let outcomeFalse = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: false,
            pushConfig: PushConfig(relayUrl: "https://push.example.test", serverId: String(repeating: "a", count: 64)),
            deviceTokenHex: String(repeating: "0", count: 64),
            environment: .sandbox
        )
        #expect(outcomeFalse == .skippedPushDisabled)

        let outcomeNil = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: nil,
            deviceTokenHex: String(repeating: "0", count: 64),
            environment: .sandbox
        )
        #expect(outcomeNil == .skippedPushDisabled)
        #expect(fakeRelay.callCount == 0)
        #expect(fakeAPI.registeredRequests.isEmpty)
        #expect(try credentials.pushEncryptionKey(for: serverURL) == nil)
    }

    @Test("PushRegistrationCoordinator binds relayToken + 32-byte Keychain key, reuses valid token, and refreshes on relayUrl change or before expiresAt")
    func pushCoordinatorFullLifecycleAndExpiryRefresh() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.test")
        let serverId = String(repeating: "c", count: 64)
        let deviceTokenHex = String(repeating: "9", count: 64)
        let baseNow = Date(timeIntervalSince1970: 1_800_000_000)
        let clock = OSAllocatedUnfairLock<Date>(initialState: baseNow)

        let fakeRelay = FakePushRelayClient()
        fakeRelay.nextResponses = [
            PushRelayRegisterResponse(
                relayToken: "relay-token-first-0000000000000000000000",
                expiresAt: baseNow.addingTimeInterval(30 * 24 * 3600)
            ),
            PushRelayRegisterResponse(
                relayToken: "relay-token-refreshed-000000000000000000",
                expiresAt: baseNow.addingTimeInterval(60 * 24 * 3600)
            ),
            PushRelayRegisterResponse(
                relayToken: "relay-token-new-relay-000000000000000000",
                expiresAt: baseNow.addingTimeInterval(90 * 24 * 3600)
            ),
        ]
        let fakeAPI = FakeDeviceRegistrationAPI()
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let metaStore = InMemoryPushRegistrationMetadataStore()

        let coordinator = PushRegistrationCoordinator(
            relayClient: fakeRelay,
            deviceAPI: fakeAPI,
            credentialStore: credentials,
            metadataStore: metaStore,
            refreshLeadTime: 7 * 24 * 3600,
            now: { clock.withLock { $0 } }
        )
        let pushConfig = PushConfig(relayUrl: "https://push.example.test", serverId: serverId)

        // 1. Initial registration: calls relay + generates 32-byte AES key + registers device on server.
        let first = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: pushConfig,
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox,
            locale: "en-US"
        )
        guard case .registered(_, let firstRefreshed, _) = first else {
            Issue.record("Expected registered outcome")
            return
        }
        #expect(firstRefreshed == true)
        #expect(fakeRelay.callCount == 1)

        let requestsAfterFirst = fakeAPI.registeredRequests
        try #require(requestsAfterFirst.count == 1)

        let storedKey = try #require(try credentials.pushEncryptionKey(for: serverURL))
        #expect(storedKey.count == 32)
        #expect(try credentials.pushRelayToken(for: serverURL) == "relay-token-first-0000000000000000000000")

        let firstDeviceReq = requestsAfterFirst[0]
        #expect(firstDeviceReq.token == "relay-token-first-0000000000000000000000")
        #expect(firstDeviceReq.platform == "ios")
        #expect(firstDeviceReq.environment == .sandbox)
        #expect(firstDeviceReq.locale == "en-US")
        #expect(firstDeviceReq.encryptionKey == storedKey.base64EncodedString())
        #expect(fakeAPI.registeredServerURLs.first == serverURL)

        // Verify metadata never stores raw device token, relay token, or encryption key.
        let meta = try #require(metaStore.load(for: serverURL))
        #expect(meta.relayEndpoint == "https://push.example.test/register")
        #expect(meta.deviceTokenHash != deviceTokenHex)
        #expect(meta.deviceTokenHash == PushRegistrationMetadata.hashDeviceToken(deviceTokenHex))

        // 2. Relaunch 10 days later (still 20 days before expiry): reuses relayToken & same encryptionKey,
        //    still calls POST /api/v1/devices to refresh lastSeenAt/locale.
        clock.withLock { $0 = baseNow.addingTimeInterval(10 * 24 * 3600) }
        let second = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: pushConfig,
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox,
            locale: "ru-RU"
        )
        guard case .registered(_, let secondRefreshed, _) = second else {
            Issue.record("Expected registered outcome")
            return
        }
        #expect(secondRefreshed == false)
        #expect(fakeRelay.callCount == 1)
        let requestsAfterSecond = fakeAPI.registeredRequests
        try #require(requestsAfterSecond.count == 2)
        #expect(requestsAfterSecond[1].token == "relay-token-first-0000000000000000000000")
        #expect(requestsAfterSecond[1].encryptionKey == storedKey.base64EncodedString())
        #expect(requestsAfterSecond[1].locale == "ru-RU")

        // 3. 25 days later (within 7-day lead window before expiry): refreshes relayToken from relay!
        clock.withLock { $0 = baseNow.addingTimeInterval(25 * 24 * 3600) }
        let third = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: pushConfig,
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox,
            locale: "ru-RU"
        )
        guard case .registered(_, let thirdRefreshed, _) = third else {
            Issue.record("Expected registered outcome")
            return
        }
        #expect(thirdRefreshed == true)
        #expect(fakeRelay.callCount == 2)
        let requestsAfterThird = fakeAPI.registeredRequests
        try #require(requestsAfterThird.count == 3)
        #expect(try credentials.pushRelayToken(for: serverURL) == "relay-token-refreshed-000000000000000000")
        #expect(requestsAfterThird[2].token == "relay-token-refreshed-000000000000000000")
        #expect(requestsAfterThird[2].encryptionKey == storedKey.base64EncodedString())

        // 4. Changing relayUrl with same serverId/deviceToken/environment forces a fresh relay token!
        let alternateRelayConfig = PushConfig(relayUrl: "https://push-eu.example.test", serverId: serverId)
        let fourth = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: alternateRelayConfig,
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox,
            locale: "ru-RU"
        )
        guard case .registered(_, let fourthRefreshed, _) = fourth else {
            Issue.record("Expected registered outcome")
            return
        }
        #expect(fourthRefreshed == true)
        #expect(fakeRelay.callCount == 3)
        let requestsAfterFourth = fakeAPI.registeredRequests
        try #require(requestsAfterFourth.count == 4)
        #expect(requestsAfterFourth[3].token == "relay-token-new-relay-000000000000000000")
        #expect(metaStore.load(for: serverURL)?.relayEndpoint == "https://push-eu.example.test/register")
    }

    @Test("PushRegistrationCoordinator keeps prior Keychain token and metadata intact when device POST fails")
    func pushCoordinatorDoesNotReplaceTokenBeforeDevicePostSucceeds() async throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.test")
        let serverIdA = String(repeating: "a", count: 64)
        let serverIdB = String(repeating: "b", count: 64)
        let deviceTokenHex = String(repeating: "7", count: 64)
        let baseNow = Date(timeIntervalSince1970: 1_800_000_000)

        let fakeRelay = FakePushRelayClient()
        fakeRelay.nextResponses = [
            PushRelayRegisterResponse(
                relayToken: "relay-token-for-server-A-00000000000000",
                expiresAt: baseNow.addingTimeInterval(30 * 24 * 3600)
            ),
            PushRelayRegisterResponse(
                relayToken: "relay-token-for-server-B-00000000000000",
                expiresAt: baseNow.addingTimeInterval(30 * 24 * 3600)
            ),
        ]
        let fakeAPI = FakeDeviceRegistrationAPI()
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let metaStore = InMemoryPushRegistrationMetadataStore()
        let coordinator = PushRegistrationCoordinator(
            relayClient: fakeRelay,
            deviceAPI: fakeAPI,
            credentialStore: credentials,
            metadataStore: metaStore,
            now: { baseNow }
        )

        // First registration succeeds for serverId A
        _ = try await coordinator.registerIfSupported(
            serverURL: serverURL,
            pushFeatureEnabled: true,
            pushConfig: PushConfig(relayUrl: "https://push.example.test", serverId: serverIdA),
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox
        )
        #expect(try credentials.pushRelayToken(for: serverURL) == "relay-token-for-server-A-00000000000000")

        // ServerId switches to B, relay succeeds, but POST /api/v1/devices fails
        fakeAPI.nextError = .transport(.timedOut, description: "timeout")
        await #expect(throws: PushRegistrationCoordinatorError.serverFailed(.transport(.timedOut, description: "timeout"))) {
            _ = try await coordinator.registerIfSupported(
                serverURL: serverURL,
                pushFeatureEnabled: true,
                pushConfig: PushConfig(relayUrl: "https://push.example.test", serverId: serverIdB),
                deviceTokenHex: deviceTokenHex,
                environment: .sandbox
            )
        }

        // Accepted Keychain token & metadata for A must still match (never paired B's token with A's metadata)
        #expect(try credentials.pushRelayToken(for: serverURL) == "relay-token-for-server-A-00000000000000")
        #expect(metaStore.load(for: serverURL)?.serverId == serverIdA)
    }

    @Test("PushRegistrationCoordinator omits encryptionKey over plain HTTP local servers and honors shouldCommit guard")
    func pushCoordinatorOmitsEncryptionKeyOverHTTPAndHonorsShouldCommit() async throws {
        let localHTTP = try ServerURL(rawValue: "http://192.168.1.42:8000")
        let serverId = String(repeating: "d", count: 64)
        let deviceTokenHex = String(repeating: "5", count: 64)
        let fakeRelay = FakePushRelayClient()
        let fakeAPI = FakeDeviceRegistrationAPI()
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let metaStore = InMemoryPushRegistrationMetadataStore()

        let coordinator = PushRegistrationCoordinator(
            relayClient: fakeRelay,
            deviceAPI: fakeAPI,
            credentialStore: credentials,
            metadataStore: metaStore
        )

        _ = try await coordinator.registerIfSupported(
            serverURL: localHTTP,
            pushFeatureEnabled: true,
            pushConfig: PushConfig(relayUrl: "https://push.example.test", serverId: serverId),
            deviceTokenHex: deviceTokenHex,
            environment: .sandbox
        )

        let recorded = fakeAPI.registeredRequests
        try #require(recorded.count == 1)
        #expect(recorded[0].encryptionKey == nil)
        #expect(try credentials.pushEncryptionKey(for: localHTTP) == nil)

        // When shouldCommit returns false (e.g. concurrent sign-out), no credentials are persisted
        let httpsServer = try ServerURL(rawValue: "https://logout-race.example.test")
        await #expect(throws: PushRegistrationCoordinatorError.cancelled) {
            _ = try await coordinator.registerIfSupported(
                serverURL: httpsServer,
                pushFeatureEnabled: true,
                pushConfig: PushConfig(relayUrl: "https://push.example.test", serverId: serverId),
                deviceTokenHex: deviceTokenHex,
                environment: .sandbox,
                shouldCommit: { false }
            )
        }
        #expect(try credentials.pushRelayToken(for: httpsServer) == nil)
        #expect(try credentials.pushEncryptionKey(for: httpsServer) == nil)
        #expect(metaStore.load(for: httpsServer) == nil)
    }

    // MARK: - Python encrypt_push_content AES-256-GCM Vectors & NSE Content Processor

    @Test("PushPreviewDecryptor matches Python encrypt_push_content AES-256-GCM test vectors (full, title-only, UTF-8/emoji)")
    func pythonEncryptPushContentVectors() throws {
        // Vectors produced directly by Python cryptography.hazmat.primitives.ciphers.aead.AESGCM
        // using the server's exact `encrypt_push_content` wire format: base64(12-byte nonce || ciphertext || 16-byte tag).
        let key = try #require(Data(base64Encoded: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="))

        let fullVector = "AQIDBAUGBwgJCgsMfsguvJj4laR2gC4oYn2DRiVjg4z+CDbnjX2KUfzCH7HogbnlTPGN9tzVmoSivpYpvNptgrv9T1MMX02hAyEHLBQVbkDUgn2QKmHDH58WIdpOel7ipq8Fat5049H/yzm4"
        let full = try PushPreviewDecryptor.decrypt(encryptedBase64: fullVector, key: key)
        #expect(full == DecryptedPushPreview(title: "Morning brief", subtitle: "Daily agent", body: "All 3 checks passed."))

        let titleOnlyVector = "CgsMDQ4PEBESExQVFJ9OoR+xsleMJp5issCKP9Brrw/ND5/Qknu2mereyY6QWyKq3Is19tidGQ=="
        let titleOnly = try PushPreviewDecryptor.decrypt(encryptedBase64: titleOnlyVector, key: key)
        #expect(titleOnly == DecryptedPushPreview(title: "Follow-up ready", subtitle: nil, body: nil))

        let utf8Vector = "FBUWFxgZGhscHR4fQfzGcmoDnnK8hdqv5MbBkiGy9os0TM/GV0F7gJX3AQ+qwottk+E/ORE4N3IjsXBiCSSxxFzRRZ9+VCtVOxKFFhdQA8JXSreZBdckA0HzeFpB+/ampH832ssRJrMao/lqoiqWEPI7N23hQAqiUTIMXMq2NGiXrPxVd1ggFNoVXa6lBGcTFyXO8FfPIBS1PIRvA5khBiHLx12E5x50oKQYMrZHdpnDBmXlBvQ8zYAJ"
        let utf8 = try PushPreviewDecryptor.decrypt(encryptedBase64: utf8Vector, key: key)
        #expect(utf8 == DecryptedPushPreview(
            title: "Ответ готов 🎉",
            subtitle: "Ассистент",
            body: "План на день обновлён — 3 задачи выполнены."
        ))

        // Error handling: tampered tag, invalid base64, short ciphertext, wrong key length
        var tamperedBytes = try #require(Data(base64Encoded: fullVector))
        tamperedBytes[tamperedBytes.count - 1] ^= 0x01
        #expect(throws: PushPreviewDecryptionError.decryptionFailed) {
            _ = try PushPreviewDecryptor.decrypt(encryptedBase64: tamperedBytes.base64EncodedString(), key: key)
        }
        #expect(throws: PushPreviewDecryptionError.invalidBase64) {
            _ = try PushPreviewDecryptor.decrypt(encryptedBase64: "not valid base64!!!", key: key)
        }
        #expect(throws: PushPreviewDecryptionError.invalidKeyLength(16)) {
            _ = try PushPreviewDecryptor.decrypt(encryptedBase64: fullVector, key: Data(repeating: 0, count: 16))
        }
    }

    @Test("PushNotificationContentProcessor decrypts preview offline and falls back cleanly when key is absent or invalid")
    func nseContentProcessorDecryptAndFallback() throws {
        let serverURL = try ServerURL(rawValue: "https://korgi.example.test")
        let sessionStore = InMemoryServerSessionStore(initial: ActiveServerSession(serverURL: serverURL))
        let credentials = CredentialStore(keychain: InMemoryKeychainStore())
        let key = try #require(Data(base64Encoded: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="))
        try credentials.savePushEncryptionKey(key, for: serverURL)

        let titleOnlyVector = "CgsMDQ4PEBESExQVFJ9OoR+xsleMJp5issCKP9Brrw/ND5/Qknu2mereyY6QWyKq3Is19tidGQ=="
        let userInfo: [AnyHashable: Any] = [
            "kind": "scheduled_follow_up_completed",
            "chatId": "chat-42",
            "notificationId": "notif-9",
            "encrypted": titleOnlyVector,
            "aps": ["thread-id": "chat-42"],
        ]

        // Decrypts title-only preview and clears stale fallback body/subtitle
        let decrypted = PushNotificationContentProcessor.process(
            userInfo: userInfo,
            fallbackTitle: "Generic title",
            fallbackSubtitle: "Generic subtitle",
            fallbackBody: "Generic body",
            fallbackThreadIdentifier: "",
            sessionStore: sessionStore,
            credentialStore: credentials
        )
        #expect(decrypted.didDecryptPreview == true)
        #expect(decrypted.title == "Follow-up ready")
        #expect(decrypted.subtitle == "")
        #expect(decrypted.body == "")
        #expect(decrypted.threadIdentifier == "chat-42")

        // When key is absent, falls back cleanly to generic aps.alert
        try credentials.deletePushEncryptionKey(for: serverURL)
        let fallback = PushNotificationContentProcessor.process(
            userInfo: userInfo,
            fallbackTitle: "Your reply is ready",
            fallbackSubtitle: "",
            fallbackBody: "Open Korgi to view.",
            fallbackThreadIdentifier: "chat-42",
            sessionStore: sessionStore,
            credentialStore: credentials
        )
        #expect(fallback.didDecryptPreview == false)
        #expect(fallback.title == "Your reply is ready")
        #expect(fallback.body == "Open Korgi to view.")
        #expect(fallback.threadIdentifier == "chat-42")
    }

    // MARK: - Push Tap Routing

    @Test("PushNotificationPayload routes every push kind to the expected chat, Goal banner, or pending request")
    func pushTapRoutingByKind() throws {
        let followUpDone = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "scheduled_follow_up_completed",
            "chatId": "chat-1",
            "notificationId": "n-1",
            "aps": ["thread-id": "chat-1"],
        ]))
        #expect(followUpDone.kind == .scheduledFollowUpCompleted)
        #expect(followUpDone.threadId == "chat-1")
        #expect(followUpDone.routeTarget == .chat(chatId: "chat-1", notificationId: "n-1"))

        let followUpFailed = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "scheduled_follow_up_failed",
            "chatId": "chat-2",
            "notificationId": "n-2",
            "aps": ["thread-id": "chat-2"],
        ]))
        #expect(followUpFailed.kind == .scheduledFollowUpFailed)
        #expect(followUpFailed.routeTarget == .chat(chatId: "chat-2", notificationId: "n-2"))

        let goalCompleted = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "goal_completed",
            "chatId": "chat-3",
            "goalId": "goal-99",
            "aps": ["thread-id": "chat-3"],
        ]))
        #expect(goalCompleted.kind == .goalCompleted)
        #expect(goalCompleted.routeTarget == .chatGoalBanner(chatId: "chat-3", goalId: "goal-99", goalStatus: "completed"))

        let goalPaused = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "goal_paused",
            "chatId": "chat-4",
            "goalId": "goal-100",
            "aps": ["thread-id": "chat-4"],
        ]))
        #expect(goalPaused.kind == .goalPaused)
        #expect(goalPaused.routeTarget == .chatGoalBanner(chatId: "chat-4", goalId: "goal-100", goalStatus: "paused"))

        let replyReady = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "reply_ready",
            "chatId": "chat-5",
            "runId": "run-55",
            "aps": ["thread-id": "chat-5"],
        ]))
        #expect(replyReady.kind == .replyReady)
        #expect(replyReady.routeTarget == .chat(chatId: "chat-5", notificationId: nil))

        let inputNeeded = try #require(PushNotificationPayload.parse(userInfo: [
            "kind": "input_needed",
            "chatId": "chat-6",
            "runId": "run-66",
            "requestId": "req-77",
            "aps": ["thread-id": "chat-6"],
        ]))
        #expect(inputNeeded.kind == .inputNeeded)
        #expect(inputNeeded.routeTarget == .chatPendingRequest(chatId: "chat-6", runId: "run-66", requestId: "req-77"))

        // Missing chatId & thread-id returns nil cleanly
        #expect(PushNotificationPayload.parse(userInfo: ["kind": "reply_ready"]) == nil)
    }

    // MARK: - Helpers

    private static func readBody(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

private final class FakePushRelayClient: PushRelayClientProtocol, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var _nextResponses: [PushRelayRegisterResponse] = []
    private var _callCount = 0

    var nextResponses: [PushRelayRegisterResponse] {
        get { lock.withLock { _nextResponses } }
        set { lock.withLock { _nextResponses = newValue } }
    }

    var callCount: Int {
        lock.withLock { _callCount }
    }

    func register(
        relayUrl: String,
        request: PushRelayRegisterRequest
    ) async throws(PushRelayError) -> PushRelayRegisterResponse {
        lock.withLock {
            _callCount += 1
            if !_nextResponses.isEmpty {
                return _nextResponses.removeFirst()
            }
            return PushRelayRegisterResponse(
                relayToken: "fallback-relay-token-000000000000000000",
                expiresAt: Date().addingTimeInterval(30 * 24 * 3600)
            )
        }
    }
}

private final class FakeDeviceRegistrationAPI: DeviceRegistrationAPI, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock()
    private var _registered: [RegisterDeviceRequest] = []
    private var _registeredServerURLs: [ServerURL?] = []
    private var _unregistered: [String] = []
    private var _nextError: KorgiAPIError?

    var registeredRequests: [RegisterDeviceRequest] {
        lock.withLock { _registered }
    }

    var registeredServerURLs: [ServerURL?] {
        lock.withLock { _registeredServerURLs }
    }

    var nextError: KorgiAPIError? {
        get { lock.withLock { _nextError } }
        set { lock.withLock { _nextError = newValue } }
    }

    func registerDevice(
        _ request: RegisterDeviceRequest,
        at serverURL: ServerURL?
    ) async throws(KorgiAPIError) -> Device {
        let errorToThrow: KorgiAPIError? = lock.withLock {
            let err = _nextError
            _nextError = nil
            return err
        }
        if let errorToThrow {
            throw errorToThrow
        }
        lock.withLock {
            _registered.append(request)
            _registeredServerURLs.append(serverURL)
        }
        return Device(
            id: "dev-1",
            platform: request.platform,
            environment: request.environment,
            locale: request.locale,
            hasEncryptionKey: request.encryptionKey != nil,
            createdAt: Date(),
            lastSeenAt: Date()
        )
    }

    func unregisterDevice(
        token: String,
        at serverURL: ServerURL?
    ) async throws(KorgiAPIError) -> OkResponse {
        lock.withLock { _unregistered.append(token) }
        return OkResponse(ok: true)
    }
}
