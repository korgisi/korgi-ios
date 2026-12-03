import Foundation
import KorgiCore

enum KorgiLanguageOverride: String, CaseIterable, Identifiable {
    case system
    case en
    case ru

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .system: AppLocalization.string("settings.language.system")
        case .en: AppLocalization.string("settings.language.en")
        case .ru: AppLocalization.string("settings.language.ru")
        }
    }

    var locale: Locale {
        switch self {
        case .system: .autoupdatingCurrent
        case .en: Locale(identifier: "en")
        case .ru: Locale(identifier: "ru")
        }
    }
}

enum AppLocalization {
    static let storageKey = "korgi.language"

    static func currentOverride(defaults: UserDefaults = .standard) -> KorgiLanguageOverride {
        guard let raw = defaults.string(forKey: storageKey),
              let parsed = KorgiLanguageOverride(rawValue: raw)
        else {
            return .system
        }
        return parsed
    }

    static func effectiveAcceptLanguage(
        defaults: UserDefaults = .standard,
        systemLocale: Locale = .current
    ) -> String {
        switch currentOverride(defaults: defaults) {
        case .en:
            return "en"
        case .ru:
            return "ru"
        case .system:
            return ClientEnvironment.normalizedAcceptLanguage(for: systemLocale)
        }
    }

    static func bundle(
        for override: KorgiLanguageOverride = currentOverride(),
        mainBundle: Bundle = .main
    ) -> Bundle {
        let code: String?
        switch override {
        case .system:
            code = nil
        case .en:
            code = "en"
        case .ru:
            code = "ru"
        }

        if let code,
           let path = mainBundle.path(forResource: code, ofType: "lproj"),
           let localized = Bundle(path: path)
        {
            return localized
        }
        return mainBundle
    }

    static func string(
        _ key: String,
        override: KorgiLanguageOverride? = nil,
        mainBundle: Bundle = .main
    ) -> String {
        let resolvedOverride = override ?? currentOverride()
        let targetBundle = bundle(for: resolvedOverride, mainBundle: mainBundle)
        let localized = targetBundle.localizedString(forKey: key, value: nil, table: nil)
        if localized != key {
            return localized
        }
        return mainBundle.localizedString(forKey: key, value: nil, table: nil)
    }

    static func format(_ key: String, _ arguments: CVarArg...) -> String {
        let template = string(key)
        return String(format: template, locale: currentOverride().locale, arguments: arguments)
    }
}
