import Foundation
import KorgiCore
import os
import SwiftUI

extension AppAppearance {
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var localizedTitle: String {
        switch self {
        case .system: NSLocalizedString("settings.appearance.system", comment: "")
        case .light: NSLocalizedString("settings.appearance.light", comment: "")
        case .dark: NSLocalizedString("settings.appearance.dark", comment: "")
        }
    }
}

/// Manages live in-app localization bundle lookup so switching between English (`en`) and
/// Russian (`ru`) in Settings updates all localized strings immediately without restarting.
enum KorgiLocalization {
    private struct State: Sendable {
        var language: AppLanguage?
        var bundlePath: String?
    }

    private static let state = OSAllocatedUnfairLock<State>(initialState: State())

    static func setLanguage(_ language: AppLanguage) {
        let lprojPath = Bundle.main.path(forResource: language.rawValue, ofType: "lproj")
        state.withLock {
            $0.language = language
            $0.bundlePath = lprojPath
        }
    }

    static func resetToSystem() {
        state.withLock {
            $0.language = nil
            $0.bundlePath = nil
        }
    }

    static var activeLanguage: AppLanguage {
        state.withLock { $0.language } ?? AppLanguage.fromPreferredLanguages()
    }

    static func localizedString(
        _ key: String,
        tableName: String? = nil,
        bundle: Bundle = .main,
        value: String = ""
    ) -> String {
        let resolvedBundle: Bundle
        if bundle === Bundle.main,
           let path = state.withLock({ $0.bundlePath }),
           let lprojBundle = Bundle(path: path)
        {
            resolvedBundle = lprojBundle
        } else {
            resolvedBundle = bundle
        }
        return resolvedBundle.localizedString(
            forKey: key,
            value: value.isEmpty ? nil : value,
            table: tableName
        )
    }
}

/// Module-level `NSLocalizedString` override within the `Korgi` app target so existing
/// `NSLocalizedString(..., comment: "")` calls dynamically follow the user's in-app language.
func NSLocalizedString(
    _ key: String,
    tableName: String? = nil,
    bundle: Bundle = .main,
    value: String = "",
    comment: String
) -> String {
    KorgiLocalization.localizedString(key, tableName: tableName, bundle: bundle, value: value)
}
