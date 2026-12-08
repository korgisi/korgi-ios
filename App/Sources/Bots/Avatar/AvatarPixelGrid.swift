import SwiftUI

/// Logical semantic color roles used across modular pixel sprites.
enum PixelColorRole: Hashable {
    case outline
    case coatPrimary
    case coatLight
    case coatShade
    case markings
    case markingsShade
    case innerEar
    case cheek
    case nose
    case eye
    case eyeHighlight
    case tongue
    case accentPrimary
    case accentSecondary
    case accentHighlight
    case accentDark
    case glass
}

/// Single pixel cell on the canonical `24x24` logical sprite grid.
struct PixelCell: Hashable {
    let x: Int
    let y: Int
    let role: PixelColorRole
}

/// Declarative pixel sprite parsed from compact ASCII rows.
struct PixelSprite {
    static let gridDimension: Int = 24

    let cells: [PixelCell]

    init(rows: [String], legend: [Character: PixelColorRole]) {
        var parsed: [PixelCell] = []
        parsed.reserveCapacity(128)
        for (y, row) in rows.enumerated() where y < Self.gridDimension {
            for (x, char) in row.enumerated() where x < Self.gridDimension {
                if let role = legend[char] {
                    parsed.append(PixelCell(x: x, y: y, role: role))
                }
            }
        }
        self.cells = parsed
    }

    static let standardLegend: [Character: PixelColorRole] = [
        "#": .outline,
        "C": .coatPrimary,
        "L": .coatLight,
        "S": .coatShade,
        "W": .markings,
        "M": .markingsShade,
        "I": .innerEar,
        "B": .cheek,
        "N": .nose,
        "E": .eye,
        "H": .eyeHighlight,
        "T": .tongue,
        "A": .accentPrimary,
        "Y": .accentSecondary,
        "P": .accentHighlight,
        "D": .accentDark,
        "G": .glass,
    ]
}

/// Depth-ordered layer rendered by `CorgiPuppetCanvasView`.
struct PixelLayerSpec {
    let zDepth: CGFloat
    let sprite: PixelSprite
    let castsShadow: Bool
    let isEarLayer: Bool
    let colorOverrides: [PixelColorRole: Color]

    init(
        zDepth: CGFloat,
        sprite: PixelSprite,
        castsShadow: Bool = false,
        isEarLayer: Bool = false,
        colorOverrides: [PixelColorRole: Color] = [:]
    ) {
        self.zDepth = zDepth
        self.sprite = sprite
        self.castsShadow = castsShadow
        self.isEarLayer = isEarLayer
        self.colorOverrides = colorOverrides
    }
}

/// Base Pixel Corgi head layers matching Korgi's crisp black-outlined pixel mascot.
enum CorgiBaseSprites {
    // 24x24 canonical corgi ears (`z = -0.35`), extending slightly behind the crown so
    // 2.5D parallax never creates gaps between ears and head.
    static let ears = PixelSprite(
        rows: [
            "........................", // 0
            "........................", // 1
            "........................", // 2
            "........................", // 3
            ".....##..........##.....", // 4
            "....#LC#........#CL#....", // 5
            "...#LCIC#......#CICL#...", // 6
            "...#CIIC#......#CIIC#...", // 7
            "...#CIIC#......#CIIC#...", // 8
            "...#CCCC#......#CCCC#...", // 9
            "....#CC#........#CC#....", // 10
            "....####........####....", // 11
            "........................", // 12
            "........................", // 13
            "........................", // 14
            "........................", // 15
            "........................", // 16
            "........................", // 17
            "........................", // 18
            "........................", // 19
            "........................", // 20
            "........................", // 21
            "........................", // 22
            "........................", // 23
        ],
        legend: PixelSprite.standardLegend
    )

    // 24x24 canonical corgi head base & stepped pixel shading (`z = 0.0`).
    static let headBase = PixelSprite(
        rows: [
            "........................", // 0
            "........................", // 1
            "........................", // 2
            "........................", // 3
            "........................", // 4
            "........................", // 5
            "........................", // 6
            "........................", // 7
            "......############......", // 8
            ".....#LLLLCCCCCCCS#.....", // 9
            "....#LLCCCCCCCCCCCS#....", // 10
            "....#LCCCCCCCCCCCCS#....", // 11
            "....#CCCCCCCCCCCCCS#....", // 12
            "...#CCCCCCCCCCCCCCCS#...", // 13
            "...#CCCCCCCCCCCCCCCS#...", // 14
            "...#CCCCCCCCCCCCCCCS#...", // 15
            "...#SCCCCCCCCCCCCCSS#...", // 16
            "....#SCCCCCCCCCCCSS#....", // 17
            "....#SSCCCCCCCCCCSS#....", // 18
            ".....#SSCCCCCCCCSS#.....", // 19
            "......##SSSSSSSS##......", // 20
            "........########........", // 21
            "........................", // 22
            "........................", // 23
        ],
        legend: PixelSprite.standardLegend
    )

    // 24x24 white forehead blaze, muzzle/cheek markings, and rosy blush (`z = +0.28`).
    static let faceMask = PixelSprite(
        rows: [
            "........................", // 0
            "........................", // 1
            "........................", // 2
            "........................", // 3
            "........................", // 4
            "........................", // 5
            "........................", // 6
            "........................", // 7
            "........................", // 8
            "........................", // 9
            "...........WW...........", // 10
            "...........WW...........", // 11
            "...........WW...........", // 12
            "..........WWWW..........", // 13
            ".........WWWWWW.........", // 14
            "......WWWWWWWWWWWW......", // 15
            ".....BWWWWWWWWWWWWB.....", // 16
            ".....BWWWWWWWWWWWWB.....", // 17
            "......WWWWWWWWWWWW......", // 18
            ".......MMWWWWWWMM.......", // 19
            "........MMMMMMMM........", // 20
            "........................", // 21
            "........................", // 22
            "........................", // 23
        ],
        legend: PixelSprite.standardLegend
    )

    static let baseLayers: [PixelLayerSpec] = [
        PixelLayerSpec(zDepth: -0.35, sprite: ears, castsShadow: false, isEarLayer: true),
        PixelLayerSpec(zDepth: 0.0, sprite: headBase, castsShadow: false),
        PixelLayerSpec(zDepth: 0.28, sprite: faceMask, castsShadow: true),
    ]
}
