import KorgiCore
import SwiftUI

/// Concrete color palette for a pixel corgi coat variant.
struct AvatarCoatColors {
    let outline: Color
    let coatPrimary: Color
    let coatLight: Color
    let coatShade: Color
    let markings: Color
    let markingsShade: Color
    let innerEar: Color
    let cheek: Color
    let nose: Color
    let eye: Color
    let eyeHighlight: Color
    let tongue: Color
    let badgeBackground: Color
    let badgeBorder: Color

    func color(for role: PixelColorRole, overrides: [PixelColorRole: Color] = [:]) -> Color {
        if let override = overrides[role] {
            return override
        }
        switch role {
        case .outline: return outline
        case .coatPrimary: return coatPrimary
        case .coatLight: return coatLight
        case .coatShade: return coatShade
        case .markings: return markings
        case .markingsShade: return markingsShade
        case .innerEar: return innerEar
        case .cheek: return cheek
        case .nose: return nose
        case .eye: return eye
        case .eyeHighlight: return eyeHighlight
        case .tongue: return tongue
        case .accentPrimary: return coatPrimary
        case .accentSecondary: return coatLight
        case .accentHighlight: return .white
        case .accentDark: return outline
        case .glass: return Color.white.opacity(0.45)
        }
    }
}

extension BotAvatarRecipe.CoatPalette {
    var colors: AvatarCoatColors {
        switch self {
        case .fawn:
            // Classic Pembroke Korgi orange (#F2841D) matching LaunchLogo & logo.svg
            return AvatarCoatColors(
                outline: Color(red: 0.07, green: 0.06, blue: 0.07),
                coatPrimary: Color(red: 0.949, green: 0.518, blue: 0.114),
                coatLight: Color(red: 0.988, green: 0.659, blue: 0.278),
                coatShade: Color(red: 0.788, green: 0.376, blue: 0.059),
                markings: Color(red: 1.000, green: 1.000, blue: 1.000),
                markingsShade: Color(red: 0.922, green: 0.890, blue: 0.863),
                innerEar: Color(red: 0.961, green: 0.643, blue: 0.620),
                cheek: Color(red: 0.980, green: 0.620, blue: 0.588),
                nose: Color(red: 0.110, green: 0.090, blue: 0.100),
                eye: Color(red: 0.080, green: 0.070, blue: 0.080),
                eyeHighlight: Color.white,
                tongue: Color(red: 0.953, green: 0.431, blue: 0.541),
                badgeBackground: Color(red: 0.996, green: 0.933, blue: 0.871),
                badgeBorder: Color(red: 0.949, green: 0.518, blue: 0.114).opacity(0.32)
            )
        case .tricolor:
            return AvatarCoatColors(
                outline: Color(red: 0.06, green: 0.06, blue: 0.08),
                coatPrimary: Color(red: 0.220, green: 0.204, blue: 0.239),
                coatLight: Color(red: 0.898, green: 0.561, blue: 0.255),
                coatShade: Color(red: 0.145, green: 0.133, blue: 0.165),
                markings: Color(red: 0.992, green: 0.988, blue: 0.980),
                markingsShade: Color(red: 0.878, green: 0.867, blue: 0.886),
                innerEar: Color(red: 0.933, green: 0.592, blue: 0.600),
                cheek: Color(red: 0.945, green: 0.576, blue: 0.549),
                nose: Color(red: 0.080, green: 0.075, blue: 0.090),
                eye: Color(red: 0.070, green: 0.065, blue: 0.080),
                eyeHighlight: Color.white,
                tongue: Color(red: 0.949, green: 0.427, blue: 0.537),
                badgeBackground: Color(red: 0.933, green: 0.925, blue: 0.949),
                badgeBorder: Color(red: 0.345, green: 0.314, blue: 0.400).opacity(0.30)
            )
        case .cream:
            return AvatarCoatColors(
                outline: Color(red: 0.14, green: 0.11, blue: 0.09),
                coatPrimary: Color(red: 0.945, green: 0.824, blue: 0.647),
                coatLight: Color(red: 0.988, green: 0.910, blue: 0.776),
                coatShade: Color(red: 0.831, green: 0.678, blue: 0.478),
                markings: Color(red: 1.000, green: 0.996, blue: 0.984),
                markingsShade: Color(red: 0.937, green: 0.898, blue: 0.847),
                innerEar: Color(red: 0.961, green: 0.690, blue: 0.678),
                cheek: Color(red: 0.976, green: 0.686, blue: 0.663),
                nose: Color(red: 0.220, green: 0.160, blue: 0.140),
                eye: Color(red: 0.120, green: 0.090, blue: 0.080),
                eyeHighlight: Color.white,
                tongue: Color(red: 0.957, green: 0.471, blue: 0.565),
                badgeBackground: Color(red: 0.988, green: 0.957, blue: 0.902),
                badgeBorder: Color(red: 0.816, green: 0.659, blue: 0.467).opacity(0.35)
            )
        case .midnight:
            return AvatarCoatColors(
                outline: Color(red: 0.05, green: 0.06, blue: 0.11),
                coatPrimary: Color(red: 0.239, green: 0.294, blue: 0.510),
                coatLight: Color(red: 0.369, green: 0.443, blue: 0.710),
                coatShade: Color(red: 0.157, green: 0.196, blue: 0.369),
                markings: Color(red: 0.918, green: 0.949, blue: 0.996),
                markingsShade: Color(red: 0.776, green: 0.831, blue: 0.933),
                innerEar: Color(red: 0.588, green: 0.643, blue: 0.922),
                cheek: Color(red: 0.620, green: 0.698, blue: 0.980),
                nose: Color(red: 0.080, green: 0.090, blue: 0.150),
                eye: Color(red: 0.070, green: 0.080, blue: 0.130),
                eyeHighlight: Color(red: 0.698, green: 0.941, blue: 1.000),
                tongue: Color(red: 0.961, green: 0.486, blue: 0.627),
                badgeBackground: Color(red: 0.894, green: 0.918, blue: 0.984),
                badgeBorder: Color(red: 0.286, green: 0.349, blue: 0.608).opacity(0.32)
            )
        case .coral:
            return AvatarCoatColors(
                outline: Color(red: 0.12, green: 0.06, blue: 0.07),
                coatPrimary: Color(red: 0.937, green: 0.427, blue: 0.353),
                coatLight: Color(red: 0.992, green: 0.580, blue: 0.506),
                coatShade: Color(red: 0.776, green: 0.286, blue: 0.235),
                markings: Color(red: 1.000, green: 0.984, blue: 0.969),
                markingsShade: Color(red: 0.945, green: 0.875, blue: 0.855),
                innerEar: Color(red: 0.988, green: 0.710, blue: 0.663),
                cheek: Color(red: 0.992, green: 0.580, blue: 0.592),
                nose: Color(red: 0.140, green: 0.080, blue: 0.090),
                eye: Color(red: 0.100, green: 0.060, blue: 0.070),
                eyeHighlight: Color.white,
                tongue: Color(red: 0.976, green: 0.427, blue: 0.549),
                badgeBackground: Color(red: 0.992, green: 0.918, blue: 0.894),
                badgeBorder: Color(red: 0.910, green: 0.392, blue: 0.263).opacity(0.32)
            )
        case .matcha:
            return AvatarCoatColors(
                outline: Color(red: 0.08, green: 0.12, blue: 0.08),
                coatPrimary: Color(red: 0.451, green: 0.729, blue: 0.424),
                coatLight: Color(red: 0.616, green: 0.843, blue: 0.553),
                coatShade: Color(red: 0.314, green: 0.557, blue: 0.298),
                markings: Color(red: 0.973, green: 0.992, blue: 0.945),
                markingsShade: Color(red: 0.863, green: 0.922, blue: 0.816),
                innerEar: Color(red: 0.945, green: 0.686, blue: 0.686),
                cheek: Color(red: 0.976, green: 0.635, blue: 0.620),
                nose: Color(red: 0.110, green: 0.140, blue: 0.100),
                eye: Color(red: 0.080, green: 0.110, blue: 0.080),
                eyeHighlight: Color.white,
                tongue: Color(red: 0.957, green: 0.455, blue: 0.561),
                badgeBackground: Color(red: 0.910, green: 0.969, blue: 0.890),
                badgeBorder: Color(red: 0.369, green: 0.627, blue: 0.345).opacity(0.32)
            )
        }
    }

    var localizedTitle: String {
        NSLocalizedString("bots.avatar.coat.\(rawValue)", comment: "")
    }
}

extension BotAvatarRecipe.Headwear {
    var localizedTitle: String {
        NSLocalizedString("bots.avatar.headwear.\(rawValue)", comment: "")
    }
}

extension BotAvatarRecipe.Eyewear {
    var localizedTitle: String {
        NSLocalizedString("bots.avatar.eyewear.\(rawValue)", comment: "")
    }
}

extension BotAvatarRecipe.Expression {
    var localizedTitle: String {
        NSLocalizedString("bots.avatar.expression.\(rawValue)", comment: "")
    }
}
