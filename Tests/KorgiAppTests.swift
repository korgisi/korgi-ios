import Foundation
import KorgiCore
import KorgiPersistence
import SwiftUI
import Testing
@testable import Korgi

@Suite("Korgi iOS App Target Configuration Tests")
struct KorgiAppTests {
    @Test("App Info.plist configures ATS local networking, korgi URL scheme, and en/ru localizations")
    func infoPlistSecurityAndSchemes() throws {
        let bundle = Bundle.main
        if let ats = bundle.object(forInfoDictionaryKey: "NSAppTransportSecurity") as? [String: Any] {
            #expect(ats["NSAllowsArbitraryLoads"] as? Bool == false)
            #expect(ats["NSAllowsLocalNetworking"] as? Bool == true)
        }
        if let urlTypes = bundle.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] {
            let schemes = urlTypes.flatMap { $0["CFBundleURLSchemes"] as? [String] ?? [] }
            #expect(schemes.contains(AppConstants.urlScheme))
        }
        #expect((bundle.object(forInfoDictionaryKey: "KorgiAPSEnvironment") as? String) != nil)
        #expect(AppConstants.resolvedAPSEnvironment(bundle: bundle) == .sandbox)
        if let localizations = bundle.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String] {
            #expect(localizations.contains("en"))
            #expect(localizations.contains("ru"))
        }
    }

    @Test("Localizable.xcstrings compiles en and ru bundles with matching translations")
    func compiledLocalizationBundles() throws {
        let enPath = try #require(Bundle.main.path(forResource: "en", ofType: "lproj"))
        let ruPath = try #require(Bundle.main.path(forResource: "ru", ofType: "lproj"))
        let enBundle = try #require(Bundle(path: enPath))
        let ruBundle = try #require(Bundle(path: ruPath))

        #expect(enBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Settings")
        #expect(ruBundle.localizedString(forKey: "settings.title", value: nil, table: nil) == "Настройки")
        #expect(enBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Start chat")
        #expect(ruBundle.localizedString(forKey: "chat.empty.start_chat", value: nil, table: nil) == "Начать чат")
        #expect(enBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Notifications")
        #expect(ruBundle.localizedString(forKey: "notifications.title", value: nil, table: nil) == "Уведомления")
    }

    @Test("SwiftData offline cache initializes on iOS")
    func swiftDataStoreInitializes() async throws {
        let store = try SwiftDataOfflineCacheBackend.makeStore(inMemory: true)
        let server = try ServerURL(rawValue: "https://korgi.example.com")
        let empty = try await store.loadChatList(for: server)
        #expect(empty.pinned.isEmpty)
        #expect(empty.today.isEmpty)
    }

    @Test("ChatScrollMetrics detects overflow and bottom proximity accurately with safeAreaInsets")
    @MainActor
    func chatScrollMetricsSafeAreaInsets() throws {
        guard #available(iOS 18.0, *) else { return }

        // Real iOS ScrollGeometry shape when safeAreaInset(top/bottom) are active:
        // containerSize is the unobscured viewport height (already excluding contentInsets),
        // and contentOffset.y starts at -contentInsets.top.
        let insets = EdgeInsets(top: 134, leading: 0, bottom: 120, trailing: 0)
        let viewport = CGSize(width: 390, height: 590)

        // Short chat: content shorter than unobscured viewport.
        let shortChat = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 220),
            contentInsets: insets,
            containerSize: viewport
        )
        let shortMetrics = ChatScrollMetrics.make(from: shortChat)
        #expect(shortMetrics.isOverflowing == false)
        #expect(shortMetrics.isNearBottom == true)
        #expect(shortMetrics.needsBottomSnap == false)

        // Long chat at the very top.
        let longAtTop = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: -134),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let topMetrics = ChatScrollMetrics.make(from: longAtTop)
        #expect(topMetrics.isOverflowing == true)
        #expect(topMetrics.isNearBottom == false)
        #expect(topMetrics.needsBottomSnap == true)

        // Long chat scrolled all the way to the bottom:
        // maxScrolledY = 1412 - 590 = 822 => contentOffset.y = 822 - 134 = 688.
        let longAtBottom = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 688),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let bottomMetrics = ChatScrollMetrics.make(from: longAtBottom)
        #expect(bottomMetrics.isOverflowing == true)
        #expect(bottomMetrics.isNearBottom == true)
        #expect(bottomMetrics.needsBottomSnap == false)

        // Long chat scrolled up by 100pt from bottom.
        let longScrolledUp = ScrollGeometry(
            contentOffset: CGPoint(x: 0, y: 588),
            contentSize: CGSize(width: 390, height: 1412),
            contentInsets: insets,
            containerSize: viewport
        )
        let scrolledUpMetrics = ChatScrollMetrics.make(from: longScrolledUp)
        #expect(scrolledUpMetrics.isOverflowing == true)
        #expect(scrolledUpMetrics.isNearBottom == false)
        #expect(scrolledUpMetrics.needsBottomSnap == true)
    }
}
