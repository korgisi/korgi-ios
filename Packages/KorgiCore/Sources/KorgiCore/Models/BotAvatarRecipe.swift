import Foundation

/// Compact, versioned pixel-puppet avatar recipe stored inside `BotSummary.avatar` (`<= 64` chars).
///
/// Format: `kc:1:<species>:<coat>:<headwear>:<eyewear>:<expression>`
/// Example: `kc:1:corgi:fawn:wizard:patch:blep`
public struct BotAvatarRecipe: Equatable, Hashable, Sendable, Codable {
    public enum Species: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
        case corgi
    }

    public enum CoatPalette: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
        case fawn
        case tricolor
        case cream
        case midnight
        case coral
        case matcha
    }

    public enum Headwear: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
        case none
        case wizard
        case pirate
        case beanie
        case chef
        case crown
        case headphones
        case mohawk
        case tuft
        case sprout
    }

    public enum Eyewear: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
        case none
        case patch
        case shades
        case glasses
        case monocle
    }

    public enum Expression: String, CaseIterable, Equatable, Hashable, Sendable, Codable {
        case happy
        case blep
        case wink
        case focused
        case starry
        case sleepy
    }

    public static let formatPrefix = "kc"
    public static let currentVersion = "1"

    public static let `default` = BotAvatarRecipe(
        species: .corgi,
        coat: .fawn,
        headwear: .none,
        eyewear: .none,
        expression: .happy
    )

    public var species: Species
    public var coat: CoatPalette
    public var headwear: Headwear
    public var eyewear: Eyewear
    public var expression: Expression

    public init(
        species: Species = .corgi,
        coat: CoatPalette = .fawn,
        headwear: Headwear = .none,
        eyewear: Eyewear = .none,
        expression: Expression = .happy
    ) {
        self.species = species
        self.coat = coat
        self.headwear = headwear
        self.eyewear = eyewear
        self.expression = expression
    }

    /// Canonical compact token string guaranteed to fit well under `BotLimits.maxAvatarChars`.
    public var serialized: String {
        [
            Self.formatPrefix,
            Self.currentVersion,
            species.rawValue,
            coat.rawValue,
            headwear.rawValue,
            eyewear.rawValue,
            expression.rawValue,
        ].joined(separator: ":")
    }

    /// Parses a `kc:...` token defensively, falling back per slot for unknown or missing values.
    /// Returns `nil` when the input does not begin with `kc:`.
    public static func parse(_ raw: String?) -> BotAvatarRecipe? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let segments = trimmed.split(separator: ":", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
        guard segments.count >= 2,
              segments[0] == formatPrefix,
              !segments[1].isEmpty
        else {
            return nil
        }

        let species = segments.count > 2 ? (Species(rawValue: segments[2]) ?? .corgi) : .corgi
        let coat = segments.count > 3 ? (CoatPalette(rawValue: segments[3]) ?? .fawn) : .fawn
        let headwear = segments.count > 4 ? (Headwear(rawValue: segments[4]) ?? .none) : .none
        let eyewear = segments.count > 5 ? (Eyewear(rawValue: segments[5]) ?? .none) : .none
        let expression = segments.count > 6 ? (Expression(rawValue: segments[6]) ?? .happy) : .happy

        return BotAvatarRecipe(
            species: species,
            coat: coat,
            headwear: headwear,
            eyewear: eyewear,
            expression: expression
        )
    }

    /// Deterministically derives a lively pixel-corgi recipe from any arbitrary seed string.
    public static func seeded(from seed: String) -> BotAvatarRecipe {
        let trimmed = seed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .default }

        var hash: UInt64 = 14_695_981_039_346_656_037 // FNV-1a 64-bit offset basis
        for byte in trimmed.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }

        let coats = CoatPalette.allCases
        let headwears = Headwear.allCases
        let eyewearOptions = Eyewear.allCases
        let expressions = Expression.allCases

        let coat = coats[Int(hash % UInt64(coats.count))]
        let headwear = headwears[Int((hash >> 8) % UInt64(headwears.count))]
        let eyewear = eyewearOptions[Int((hash >> 16) % UInt64(eyewearOptions.count))]
        let expression = expressions[Int((hash >> 24) % UInt64(expressions.count))]

        return BotAvatarRecipe(
            species: .corgi,
            coat: coat,
            headwear: headwear,
            eyewear: eyewear,
            expression: expression
        )
    }

    /// Resolves any `BotSummary.avatar` value into a renderable recipe without failing.
    public static func resolve(from raw: String?) -> BotAvatarRecipe {
        if let parsed = parse(raw) {
            return parsed
        }
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty {
            return seeded(from: trimmed)
        }
        return .default
    }

    /// Generates a randomized pixel-corgi combination for "Surprise Me".
    public static func random() -> BotAvatarRecipe {
        var generator = SystemRandomNumberGenerator()
        return random(using: &generator)
    }

    public static func random<G: RandomNumberGenerator>(using generator: inout G) -> BotAvatarRecipe {
        BotAvatarRecipe(
            species: .corgi,
            coat: CoatPalette.allCases.randomElement(using: &generator) ?? .fawn,
            headwear: Headwear.allCases.randomElement(using: &generator) ?? .none,
            eyewear: Eyewear.allCases.randomElement(using: &generator) ?? .none,
            expression: Expression.allCases.randomElement(using: &generator) ?? .happy
        )
    }
}

/// Decoded representation of `BotSummary.avatar`.
public enum BotAvatarValue: Equatable, Hashable, Sendable {
    case recipe(BotAvatarRecipe)
    case defaultCorgi(BotAvatarRecipe)

    public init(rawValue: String?) {
        if let parsed = BotAvatarRecipe.parse(rawValue) {
            self = .recipe(parsed)
        } else {
            self = .defaultCorgi(BotAvatarRecipe.resolve(from: rawValue))
        }
    }

    public var resolvedRecipe: BotAvatarRecipe {
        switch self {
        case .recipe(let recipe), .defaultCorgi(let recipe):
            return recipe
        }
    }
}
