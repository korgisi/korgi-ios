import SwiftUI
import UIKit

/// Korgi brand color tokens (aligned with korgi.si) with strong Light & Dark mode contrast.
enum KorgiTheme {
    private static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(
            uiColor: UIColor { traits in
                let c = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1.0)
            }
        )
    }

    /// Subtle warm-white paper background in Light mode, clean charcoal in Dark mode.
    static let background = adaptive(
        light: (0.996, 0.992, 0.988),
        dark: (0.098, 0.094, 0.098)
    )

    /// Elevated card surface (`#FFFFFF` light / `#282427` dark).
    static let surface = adaptive(
        light: (1.000, 1.000, 1.000),
        dark: (0.157, 0.141, 0.153)
    )

    /// Subtle neutral-warm surface for pills, chips, and code blocks.
    static let surfaceSubtle = adaptive(
        light: (0.962, 0.953, 0.946),
        dark: (0.192, 0.176, 0.188)
    )

    /// Crisp primary text (`#262022` light / `#F5EDE8` dark).
    static let textPrimary = adaptive(
        light: (0.149, 0.125, 0.133),
        dark: (0.961, 0.929, 0.910)
    )

    /// High-contrast secondary text for labels, icons, and model pills (`#574E4A` light / `#C7B8B0` dark).
    static let textSecondary = adaptive(
        light: (0.341, 0.306, 0.290),
        dark: (0.780, 0.722, 0.690)
    )

    /// Muted caption/placeholder text that stays clearly legible (`#736964` light / `#9E8F88` dark).
    static let textMuted = adaptive(
        light: (0.451, 0.412, 0.392),
        dark: (0.620, 0.561, 0.533)
    )

    /// Brand Korgi coral accent (`#E86443` light / `#FF7E5F` dark) — strong contrast with white text.
    static let primary = adaptive(
        light: (0.910, 0.392, 0.263),
        dark: (1.000, 0.494, 0.373)
    )

    /// Soft tinted chip background for active toggles (`#FDEAE4` light / `#4A2B24` dark).
    static let primarySoft = adaptive(
        light: (0.992, 0.918, 0.894),
        dark: (0.290, 0.169, 0.141)
    )

    /// Whisper-light coral tint for active sidebar selections.
    static let selectionTint = Color(
        uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 1.000, green: 0.494, blue: 0.373, alpha: 0.09)
            }
            return UIColor(red: 0.910, green: 0.392, blue: 0.263, alpha: 0.065)
        }
    )

    /// Hairline border for glass composer, cards, and chips.
    static let border = adaptive(
        light: (0.878, 0.816, 0.784),
        dark: (0.310, 0.263, 0.286)
    )

    /// Incognito accent purple (`#6D4AFF` light / `#A38BFF` dark).
    static let incognito = adaptive(
        light: (0.427, 0.290, 1.000),
        dark: (0.639, 0.545, 1.000)
    )
}

/// Signature "Corgi Sunbeam" ambient radial background for Light and Dark mode.
struct KorgiSunbeamBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            if colorScheme == .dark {
                Color(red: 0.075, green: 0.071, blue: 0.075)

                RadialGradient(
                    colors: [
                        Color(red: 0.953, green: 0.510, blue: 0.094).opacity(0.07),
                        Color.clear,
                    ],
                    center: UnitPoint(x: 0.88, y: 0.08),
                    startRadius: 10,
                    endRadius: 340
                )

                RadialGradient(
                    colors: [
                        Color(red: 0.659, green: 0.298, blue: 0.141).opacity(0.08),
                        Color.clear,
                    ],
                    center: UnitPoint(x: 0.12, y: 0.94),
                    startRadius: 10,
                    endRadius: 340
                )
            } else {
                Color(red: 0.996, green: 0.992, blue: 0.988)

                RadialGradient(
                    colors: [
                        Color(red: 0.953, green: 0.580, blue: 0.250).opacity(0.055),
                        Color.clear,
                    ],
                    center: UnitPoint(x: 0.88, y: 0.08),
                    startRadius: 10,
                    endRadius: 340
                )

                RadialGradient(
                    colors: [
                        Color(red: 0.980, green: 0.730, blue: 0.500).opacity(0.075),
                        Color.clear,
                    ],
                    center: UnitPoint(x: 0.12, y: 0.94),
                    startRadius: 10,
                    endRadius: 360
                )
            }
        }
        .ignoresSafeArea()
    }
}
