import Foundation
import os

/// User-selectable color theme persisted locally.
public enum AppAppearance: String, CaseIterable, Identifiable, Sendable, Codable {
    case system
    case light
    case dark

    public var id: String { rawValue }
}

/// Supported in-app languages persisted locally and sent via `Accept-Language` and device `locale`.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable, Codable {
    case english = "en"
    case russian = "ru"

    public var id: String { rawValue }

    public var nativeDisplayName: String {
        switch self {
        case .english: "English"
        case .russian: "Русский"
        }
    }

    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    public var bcp47Identifier: String {
        rawValue
    }

    public static func fromLocale(_ locale: Locale) -> AppLanguage {
        let code = locale.language.languageCode?.identifier.lowercased() ?? "en"
        return code == "ru" ? .russian : .english
    }

    public static func fromPreferredLanguages(_ languages: [String] = Locale.preferredLanguages) -> AppLanguage {
        if let first = languages.first?.lowercased(), first.hasPrefix("ru") {
            return .russian
        }
        return .english
    }
}

/// Parsed OpenRouter model provider metadata for displaying provider glyph + friendly name.
public struct ModelProviderInfo: Equatable, Hashable, Sendable {
    public let slug: String
    public let displayName: String
    public let monogram: String
    public let isOpenRouterNative: Bool

    public init(modelId: String) {
        let parts = modelId.split(separator: "/", maxSplits: 1)
        let rawPrefix = parts.count == 2 ? String(parts[0]).lowercased() : "openrouter"
        let strippedSlug = rawPrefix.drop(while: { $0 == "~" })
        let rawSlug = strippedSlug.isEmpty ? "openrouter" : String(strippedSlug)
        self.slug = rawSlug

        switch rawSlug {
        case "anthropic":
            self.displayName = "Anthropic"
            self.monogram = "A"
            self.isOpenRouterNative = false
        case "openai":
            self.displayName = "OpenAI"
            self.monogram = "O"
            self.isOpenRouterNative = false
        case "google":
            self.displayName = "Google"
            self.monogram = "G"
            self.isOpenRouterNative = false
        case "x-ai":
            self.displayName = "xAI"
            self.monogram = "X"
            self.isOpenRouterNative = false
        case "meta-llama":
            self.displayName = "Meta"
            self.monogram = "M"
            self.isOpenRouterNative = false
        case "deepseek":
            self.displayName = "DeepSeek"
            self.monogram = "D"
            self.isOpenRouterNative = false
        case "mistralai":
            self.displayName = "Mistral"
            self.monogram = "M"
            self.isOpenRouterNative = false
        case "qwen":
            self.displayName = "Qwen"
            self.monogram = "Q"
            self.isOpenRouterNative = false
        case "cohere":
            self.displayName = "Cohere"
            self.monogram = "C"
            self.isOpenRouterNative = false
        case "perplexity":
            self.displayName = "Perplexity"
            self.monogram = "P"
            self.isOpenRouterNative = false
        case "openrouter":
            self.displayName = "OpenRouter"
            self.monogram = "OR"
            self.isOpenRouterNative = true
        default:
            let cleaned = rawSlug
                .split(separator: "-")
                .map { $0.capitalized }
                .joined(separator: " ")
            self.displayName = cleaned.isEmpty ? "OpenRouter" : cleaned
            self.monogram = String((cleaned.first ?? "O")).uppercased()
            self.isOpenRouterNative = false
        }
    }

    public static func shortModelName(for modelId: String) -> String {
        modelId.split(separator: "/").last.map(String.init) ?? modelId
    }
}

/// Non-secret local preference storage (theme, language, per-server preferred default model).
public protocol AppPreferencesStorage: Sendable {
    var appearance: AppAppearance { get }
    func setAppearance(_ appearance: AppAppearance)

    var languageOverride: AppLanguage? { get }
    var effectiveLanguage: AppLanguage { get }
    func setLanguage(_ language: AppLanguage?)

    func preferredDefaultModelId(for serverURL: ServerURL) -> String?
    func setPreferredDefaultModelId(_ modelId: String?, for serverURL: ServerURL)
    func clearServerPreferences(for serverURL: ServerURL)
}

public final class UserDefaultsAppPreferencesStore: AppPreferencesStorage, @unchecked Sendable {
    public static let appearanceKey = "korgi.appearance"
    public static let languageKey = "korgi.language"
    private static let preferredModelKeyPrefix = "si.korgi.app.preferredModel.v1::"

    private let defaults: UserDefaults
    private let mirrorToStandardDefaults: Bool
    private let fallbackLanguageProvider: @Sendable () -> AppLanguage
    private let lock = OSAllocatedUnfairLock()

    public init(
        suiteName: String? = AppConstants.resolvedAppGroupIdentifier(),
        fallbackLanguageProvider: @escaping @Sendable () -> AppLanguage = {
            AppLanguage.fromPreferredLanguages()
        }
    ) {
        if let suiteName, let suite = UserDefaults(suiteName: suiteName) {
            self.defaults = suite
            self.mirrorToStandardDefaults = true
        } else {
            self.defaults = .standard
            self.mirrorToStandardDefaults = false
        }
        self.fallbackLanguageProvider = fallbackLanguageProvider
    }

    public init(
        userDefaults: UserDefaults,
        fallbackLanguageProvider: @escaping @Sendable () -> AppLanguage = {
            AppLanguage.fromPreferredLanguages()
        }
    ) {
        self.defaults = userDefaults
        self.mirrorToStandardDefaults = false
        self.fallbackLanguageProvider = fallbackLanguageProvider
    }

    public var appearance: AppAppearance {
        lock.withLock {
            if let raw = defaults.string(forKey: Self.appearanceKey),
               let parsed = AppAppearance(rawValue: raw)
            {
                return parsed
            }
            if mirrorToStandardDefaults,
               let legacy = UserDefaults.standard.string(forKey: Self.appearanceKey),
               let parsed = AppAppearance(rawValue: legacy)
            {
                return parsed
            }
            return .system
        }
    }

    public func setAppearance(_ appearance: AppAppearance) {
        lock.withLock {
            defaults.set(appearance.rawValue, forKey: Self.appearanceKey)
            if mirrorToStandardDefaults {
                UserDefaults.standard.set(appearance.rawValue, forKey: Self.appearanceKey)
            }
        }
    }

    public var languageOverride: AppLanguage? {
        lock.withLock {
            if let raw = defaults.string(forKey: Self.languageKey),
               let parsed = AppLanguage(rawValue: raw)
            {
                return parsed
            }
            if mirrorToStandardDefaults,
               let legacy = UserDefaults.standard.string(forKey: Self.languageKey),
               let parsed = AppLanguage(rawValue: legacy)
            {
                defaults.set(parsed.rawValue, forKey: Self.languageKey)
                return parsed
            }
            return nil
        }
    }

    public var effectiveLanguage: AppLanguage {
        languageOverride ?? fallbackLanguageProvider()
    }

    public func setLanguage(_ language: AppLanguage?) {
        lock.withLock {
            if let language {
                defaults.set(language.rawValue, forKey: Self.languageKey)
                if mirrorToStandardDefaults {
                    UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
                }
            } else {
                defaults.removeObject(forKey: Self.languageKey)
                if mirrorToStandardDefaults {
                    UserDefaults.standard.removeObject(forKey: Self.languageKey)
                }
            }
        }
    }

    public func preferredDefaultModelId(for serverURL: ServerURL) -> String? {
        lock.withLock {
            let value = defaults.string(forKey: Self.preferredModelKey(for: serverURL))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return (value?.isEmpty == false) ? value : nil
        }
    }

    public func setPreferredDefaultModelId(_ modelId: String?, for serverURL: ServerURL) {
        lock.withLock {
            let key = Self.preferredModelKey(for: serverURL)
            if let trimmed = modelId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                defaults.set(trimmed, forKey: key)
            } else {
                defaults.removeObject(forKey: key)
            }
        }
    }

    public func clearServerPreferences(for serverURL: ServerURL) {
        lock.withLock {
            defaults.removeObject(forKey: Self.preferredModelKey(for: serverURL))
        }
    }

    private static func preferredModelKey(for serverURL: ServerURL) -> String {
        "\(preferredModelKeyPrefix)\(serverURL.absoluteString)"
    }
}

public final class InMemoryAppPreferencesStore: AppPreferencesStorage, Sendable {
    private struct State: Sendable {
        var appearance: AppAppearance = .system
        var languageOverride: AppLanguage?
        var preferredModels: [ServerURL: String] = [:]
    }

    private let state = OSAllocatedUnfairLock<State>(initialState: State())
    private let fallbackLanguage: AppLanguage

    public init(
        appearance: AppAppearance = .system,
        languageOverride: AppLanguage? = nil,
        fallbackLanguage: AppLanguage = .english
    ) {
        self.fallbackLanguage = fallbackLanguage
        self.state.withLock {
            $0.appearance = appearance
            $0.languageOverride = languageOverride
        }
    }

    public var appearance: AppAppearance {
        state.withLock { $0.appearance }
    }

    public func setAppearance(_ appearance: AppAppearance) {
        state.withLock { $0.appearance = appearance }
    }

    public var languageOverride: AppLanguage? {
        state.withLock { $0.languageOverride }
    }

    public var effectiveLanguage: AppLanguage {
        state.withLock { $0.languageOverride } ?? fallbackLanguage
    }

    public func setLanguage(_ language: AppLanguage?) {
        state.withLock { $0.languageOverride = language }
    }

    public func preferredDefaultModelId(for serverURL: ServerURL) -> String? {
        state.withLock { $0.preferredModels[serverURL] }
    }

    public func setPreferredDefaultModelId(_ modelId: String?, for serverURL: ServerURL) {
        state.withLock {
            if let trimmed = modelId?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                $0.preferredModels[serverURL] = trimmed
            } else {
                $0.preferredModels.removeValue(forKey: serverURL)
            }
        }
    }

    public func clearServerPreferences(for serverURL: ServerURL) {
        state.withLock {
            _ = $0.preferredModels.removeValue(forKey: serverURL)
        }
    }
}
