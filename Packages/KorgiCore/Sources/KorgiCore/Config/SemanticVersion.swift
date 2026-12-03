import Foundation

/// Lightweight semantic version parser and comparator (`major.minor.patch`) for `minAppVersion` checks.
public struct SemanticVersion: Equatable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    public var description: String {
        "\(major).\(minor).\(patch)"
    }

    public init(major: Int, minor: Int = 0, patch: Int = 0) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
    }

    public init?(_ rawValue: String) {
        var cleaned = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("v") || cleaned.hasPrefix("V") {
            cleaned.removeFirst()
        }
        // Strip build metadata (+...) and pre-release (-...) suffixes for base comparison
        if let plus = cleaned.firstIndex(of: "+") {
            cleaned = String(cleaned[..<plus])
        }
        if let dash = cleaned.firstIndex(of: "-") {
            cleaned = String(cleaned[..<dash])
        }

        let parts = cleaned.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }

        var numbers: [Int] = []
        for part in parts {
            guard let num = Int(part), num >= 0 else { return nil }
            numbers.append(num)
        }
        self.major = numbers[0]
        self.minor = numbers.count > 1 ? numbers[1] : 0
        self.patch = numbers.count > 2 ? numbers[2] : 0
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        return lhs.patch < rhs.patch
    }

    /// Returns `true` when `current` meets or exceeds `minimum` (or when either version string is empty/unparseable).
    public static func isSupported(current: String, minimum: String?) -> Bool {
        guard let minimum, !minimum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return true
        }
        guard let currentVer = SemanticVersion(current), let minVer = SemanticVersion(minimum) else {
            return true
        }
        return currentVer >= minVer
    }
}
