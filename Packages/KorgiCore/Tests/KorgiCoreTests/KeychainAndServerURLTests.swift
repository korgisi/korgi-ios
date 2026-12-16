import Foundation
import KorgiCore
import Security
import Testing

@Suite("Keychain, ServerURL, Push Decryption & URL Routing Tests")
struct KeychainAndServerURLTests {
    @Test("ServerURL normalizes scheme, case, default ports, slashes, and /api/v1 suffix")
    func serverURLNormalization() throws {
        #expect(try ServerURL(rawValue: "korgi.example.com").absoluteString == "https://korgi.example.com")
        #expect(try ServerURL(rawValue: "  HTTPS://KORGI.EXAMPLE.COM:443///  ").absoluteString == "https://korgi.example.com")
        #expect(try ServerURL(rawValue: "http://192.168.1.42:80/api/v1/").absoluteString == "http://192.168.1.42")
        #expect(try ServerURL(rawValue: "http://192.168.1.42:8000/subpath/").absoluteString == "http://192.168.1.42:8000/subpath")
        #expect(try ServerURL(rawValue: "http://0.0.0.0:8080").absoluteString == "http://127.0.0.1:8080")
        #expect(try ServerURL(rawValue: "http://[::]:8080").absoluteString == "http://[::1]:8080")
        #expect(try ServerURL(rawValue: "https://host.example/korgi/api/v1?foo=bar#frag").absoluteString == "https://host.example/korgi")

        #expect(throws: ServerURLError.empty) {
            _ = try ServerURL(rawValue: "   ")
        }
        #expect(throws: ServerURLError.unsupportedScheme("ftp")) {
            _ = try ServerURL(rawValue: "ftp://files.example.com")
        }
        #expect(throws: ServerURLError.credentialsNotAllowed) {
            _ = try ServerURL(rawValue: "https://user:pass@korgi.example.com")
        }
    }

    @Test("ServerURL identifies local network hosts for ATS local networking")
    func serverURLLocalNetworkDetection() throws {
        #expect(try ServerURL(rawValue: "http://localhost:8000").isLocalNetwork)
        #expect(try ServerURL(rawValue: "http://korgi.local").isLocalNetwork)
        #expect(try ServerURL(rawValue: "http://127.0.0.1:8000").isLocalNetwork)
        #expect(try ServerURL(rawValue: "http://10.0.0.5").isLocalNetwork)
        #expect(try ServerURL(rawValue: "http://172.16.4.10").isLocalNetwork)
        #expect(try ServerURL(rawValue: "http://192.168.1.99:8000").isLocalNetwork)
        #expect(try !ServerURL(rawValue: "https://korgi.example.com").isLocalNetwork)
        #expect(try !ServerURL(rawValue: "https://172.32.0.1").isLocalNetwork)
    }

    @Test("Keychain query enforces kSecAttrAccessibleAfterFirstUnlock and shared access group")
    func keychainQueryAttributes() {
        let query = SystemKeychainStore.baseQuery(
            service: AppConstants.keychainService,
            account: "session-token::https://korgi.example.com",
            accessGroup: "TEAMID.group.si.korgi.app"
        )
        #expect(query[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlock as String)
        #expect(query[kSecAttrAccessGroup as String] as? String == "TEAMID.group.si.korgi.app")
        #expect(query[kSecAttrService as String] as? String == AppConstants.keychainService)
    }

    @Test("CredentialStore scopes tokens and 32-byte encryption keys per server URL")
    func credentialStoreServerScoping() throws {
        let store = CredentialStore(keychain: InMemoryKeychainStore())
        let serverA = try ServerURL(rawValue: "https://a.example.com")
        let serverB = try ServerURL(rawValue: "https://b.example.com")

        try store.saveSessionToken("token-a", for: serverA)
        try store.saveSessionToken("token-b", for: serverB)
        #expect(try store.sessionToken(for: serverA) == "token-a")
        #expect(try store.sessionToken(for: serverB) == "token-b")

        let keyA = try store.loadOrGeneratePushEncryptionKey(for: serverA)
        #expect(keyA.count == 32)
        #expect(try store.loadOrGeneratePushEncryptionKey(for: serverA) == keyA)
        #expect(try store.pushEncryptionKey(for: serverB) == nil)

        #expect(throws: KeychainError.invalidEncryptionKeyLength(16)) {
            try store.savePushEncryptionKey(Data(repeating: 0xAB, count: 16), for: serverB)
        }

        try store.clearAllCredentials(for: serverA)
        #expect(try store.sessionToken(for: serverA) == nil)
        #expect(try store.pushEncryptionKey(for: serverA) == nil)
        #expect(try store.sessionToken(for: serverB) == "token-b")
    }

    @Test("PushPreviewDecryptor decrypts server AES-256-GCM vector and rejects wrong key")
    func pushPreviewDecryptor() throws {
        let key = try #require(Data(base64Encoded: "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8="))
        let ciphertext = "6dAkvHnmPVG5Z1U/CIMRqREJXpPUKDgeUVM4k/IlOCF49XV7ZYVStKihSUiDEXgBDDAKXRwdyackKuzpuPyp0uouE/0r5QULW25TPy4vtV3b/aOYnUwOpyHiKNQeOw3XUFc53m7BGZDO/kfe"

        let decrypted = try PushPreviewDecryptor.decrypt(encryptedBase64: ciphertext, key: key)
        #expect(decrypted.title == "Morning brief")
        #expect(decrypted.subtitle == "Daily agent")
        #expect(decrypted.body == "All 3 checks passed.")

        let wrongKey = Data(repeating: 0xFF, count: 32)
        #expect(throws: PushPreviewDecryptionError.decryptionFailed) {
            _ = try PushPreviewDecryptor.decrypt(encryptedBase64: ciphertext, key: wrongKey)
        }
    }

    @Test("KorgiURLRouter parses korgi://mcp-auth callback links")
    func urlRouterParsesMcpOAuth() throws {
        let url = try #require(URL(string: "korgi://mcp-auth?serverId=srv-123&status=connected"))
        #expect(
            KorgiURLRouter.parse(url)
                == .mcpOAuthCallback(serverId: "srv-123", status: "connected", error: nil)
        )

        let other = try #require(URL(string: "https://korgi.si/mcp-auth"))
        #expect(KorgiURLRouter.parse(other) == nil)
    }

    @Test("AppConstants.resolvedAppGroupIdentifier reads KorgiAppGroup from bundle with safe fallback")
    func resolvedAppGroupIdentifier() {
        final class StubBundle: Bundle, @unchecked Sendable {
            private let stubInfo: [String: Any]
            init(info: [String: Any]) {
                self.stubInfo = info
                super.init()
            }
            override func object(forInfoDictionaryKey key: String) -> Any? {
                stubInfo[key]
            }
        }

        let forkBundle = StubBundle(info: ["KorgiAppGroup": "  group.com.example.korgi  "])
        #expect(AppConstants.resolvedAppGroupIdentifier(bundle: forkBundle) == "group.com.example.korgi")

        let unresolvedBundle = StubBundle(info: ["KorgiAppGroup": "$(KORGI_APP_GROUP)"])
        #expect(AppConstants.resolvedAppGroupIdentifier(bundle: unresolvedBundle) == AppConstants.appGroupIdentifier)

        let emptyBundle = StubBundle(info: ["KorgiAppGroup": "   "])
        #expect(AppConstants.resolvedAppGroupIdentifier(bundle: emptyBundle) == AppConstants.appGroupIdentifier)

        let missingBundle = StubBundle(info: [:])
        #expect(AppConstants.resolvedAppGroupIdentifier(bundle: missingBundle) == AppConstants.appGroupIdentifier)
    }
}
