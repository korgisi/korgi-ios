import Foundation

/// Platform-neutral RGB color token shared between SwiftUI (`KorgiTheme`)
/// and sandboxed WebView HTML/CSS renderers.
public struct KorgiRGBColor: Equatable, Hashable, Sendable {
    public let r: UInt8
    public let g: UInt8
    public let b: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8) {
        self.r = r
        self.g = g
        self.b = b
    }

    public var red: Double { Double(r) / 255.0 }
    public var green: Double { Double(g) / 255.0 }
    public var blue: Double { Double(b) / 255.0 }

    /// Uppercase `#RRGGBB` CSS hex representation.
    public var hex: String {
        let hexDigits = Array("0123456789ABCDEF")
        func byteHex(_ v: UInt8) -> [Character] {
            [hexDigits[Int(v >> 4)], hexDigits[Int(v & 0x0F)]]
        }
        return String(["#"] + byteHex(r) + byteHex(g) + byteHex(b))
    }
}

/// Single source of truth for Korgi Light and Dark brand color tokens.
public struct KorgiPalette: Equatable, Hashable, Sendable {
    public let background: KorgiRGBColor
    public let surface: KorgiRGBColor
    public let surfaceSubtle: KorgiRGBColor
    public let textPrimary: KorgiRGBColor
    public let textSecondary: KorgiRGBColor
    public let textMuted: KorgiRGBColor
    public let primary: KorgiRGBColor
    public let primarySoft: KorgiRGBColor
    public let border: KorgiRGBColor
    public let incognito: KorgiRGBColor
    public let svgCanvasBackground: KorgiRGBColor

    public static let light = KorgiPalette(
        background: KorgiRGBColor(0xFE, 0xFD, 0xFC),
        surface: KorgiRGBColor(0xFF, 0xFF, 0xFF),
        surfaceSubtle: KorgiRGBColor(0xF5, 0xF3, 0xF1),
        textPrimary: KorgiRGBColor(0x26, 0x20, 0x22),
        textSecondary: KorgiRGBColor(0x57, 0x4E, 0x4A),
        textMuted: KorgiRGBColor(0x73, 0x69, 0x64),
        primary: KorgiRGBColor(0xE8, 0x64, 0x43),
        primarySoft: KorgiRGBColor(0xFD, 0xEA, 0xE4),
        border: KorgiRGBColor(0xE0, 0xD0, 0xC8),
        incognito: KorgiRGBColor(0x6D, 0x4A, 0xFF),
        svgCanvasBackground: KorgiRGBColor(0xFA, 0xF8, 0xF6)
    )

    public static let dark = KorgiPalette(
        background: KorgiRGBColor(0x19, 0x18, 0x19),
        surface: KorgiRGBColor(0x28, 0x24, 0x27),
        surfaceSubtle: KorgiRGBColor(0x31, 0x2D, 0x30),
        textPrimary: KorgiRGBColor(0xF5, 0xED, 0xE8),
        textSecondary: KorgiRGBColor(0xC7, 0xB8, 0xB0),
        textMuted: KorgiRGBColor(0x9E, 0x8F, 0x88),
        primary: KorgiRGBColor(0xFF, 0x7E, 0x5F),
        primarySoft: KorgiRGBColor(0x4A, 0x2B, 0x24),
        border: KorgiRGBColor(0x4F, 0x43, 0x49),
        incognito: KorgiRGBColor(0xA3, 0x8B, 0xFF),
        svgCanvasBackground: KorgiRGBColor(0x1E, 0x1B, 0x1D)
    )

    public static func resolved(isDarkMode: Bool) -> KorgiPalette {
        isDarkMode ? .dark : .light
    }
}
