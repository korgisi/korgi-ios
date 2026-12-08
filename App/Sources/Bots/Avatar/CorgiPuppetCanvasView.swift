import KorgiCore
import SwiftUI

/// Pure stateless SwiftUI `Canvas` renderer for Korgi's Layered 2.5D Pixel Puppet.
///
/// Renders crisp, pixel-snapped cells from declarative `24x24` sprite layers at
/// distinct `z` depths (`-0.35 ... +0.82`) with optional 2.5D parallax, stepped
/// pixel drop-shadows, blinking, breathing, and squash-and-stretch boop physics.
/// Compact mode skips shadows/parallax for 120fps scrolling in small badges.
struct CorgiPuppetCanvasView: View, @preconcurrency Animatable {
    let recipe: BotAvatarRecipe
    var lookOffset: CGSize = .zero
    var blinkProgress: CGFloat = 0
    var boopProgress: CGFloat = 0
    var breathPhase: CGFloat = 0
    var isAttentive: Bool = false
    var isCompact: Bool = false

    @Environment(\.displayScale) private var displayScale

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get {
            AnimatablePair(
                AnimatablePair(lookOffset.width, lookOffset.height),
                boopProgress
            )
        }
        set {
            lookOffset = CGSize(width: newValue.first.first, height: newValue.first.second)
            boopProgress = newValue.second
        }
    }

    var body: some View {
        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            let minSide = min(size.width, size.height)
            guard minSide > 0 else { return }

            let gridCount = CGFloat(PixelSprite.gridDimension)
            // Leave a tiny breathing margin when interactive so parallax & boop never clip.
            let paddingRatio: CGFloat = isCompact ? 0.04 : 0.08
            let drawableSide = minSide * (1.0 - paddingRatio * 2.0)
            let rawCell = drawableSide / gridCount
            let scaleFactor = max(displayScale, 1.0)
            // Snap cell size up slightly or to display pixels for crisp pixel-art edges.
            let cellSize = max(1.0 / scaleFactor, (rawCell * scaleFactor).rounded() / scaleFactor)
            let totalGridSide = cellSize * gridCount
            let originX = (size.width - totalGridSide) * 0.5
            let originY = (size.height - totalGridSide) * 0.5

            let coatColors = recipe.coat.colors
            let isBlinking = blinkProgress > 0.5

            var layers = CorgiBaseSprites.baseLayers
            layers.append(contentsOf: AvatarExpressionSprites.layers(for: recipe.expression, isBlinking: isBlinking))
            if let eyewearLayer = AvatarEyewearSprites.layer(for: recipe.eyewear) {
                layers.append(eyewearLayer)
            }
            if let headwearLayer = AvatarHeadwearSprites.layer(for: recipe.headwear) {
                layers.append(headwearLayer)
            }
            layers.sort { $0.zDepth < $1.zDepth }

            // Squash-and-stretch around the lower-center anchor during boop.
            let squashX: CGFloat = 1.0 + boopProgress * 0.10
            let squashY: CGFloat = 1.0 - boopProgress * 0.11
            let breathOffsetY: CGFloat = isCompact ? 0 : sin(breathPhase) * cellSize * 0.22
            let attentiveLiftY: CGFloat = (!isCompact && isAttentive) ? -cellSize * 0.18 : 0

            let parallaxMagnitude = isCompact ? 0 : cellSize * 1.35

            for layer in layers {
                let earBounce: CGFloat = (layer.isEarLayer && !isCompact)
                    ? (-boopProgress * cellSize * 0.65 + (isAttentive ? -cellSize * 0.35 : 0))
                    : 0

                let layerParallaxX = lookOffset.width * parallaxMagnitude * layer.zDepth
                let layerParallaxY = lookOffset.height * parallaxMagnitude * layer.zDepth

                // Draw subtle 1-pixel stepped 2.5D drop shadow beneath elevated layers in hero mode.
                if !isCompact && layer.castsShadow {
                    let shadowOffsetX = cellSize * 0.35 - lookOffset.width * cellSize * 0.20
                    let shadowOffsetY = cellSize * 0.45 - lookOffset.height * cellSize * 0.15
                    let shadowColor = Color.black.opacity(0.16)

                    for cell in layer.sprite.cells {
                        let rect = cellRect(
                            x: cell.x,
                            y: cell.y,
                            originX: originX + layerParallaxX + shadowOffsetX,
                            originY: originY + layerParallaxY + breathOffsetY + attentiveLiftY + earBounce + shadowOffsetY,
                            cellSize: cellSize,
                            totalSide: totalGridSide,
                            squashX: squashX,
                            squashY: squashY,
                            displayScale: scaleFactor
                        )
                        context.fill(Path(rect), with: .color(shadowColor))
                    }
                }

                for cell in layer.sprite.cells {
                    let color = coatColors.color(for: cell.role, overrides: layer.colorOverrides)
                    let rect = cellRect(
                        x: cell.x,
                        y: cell.y,
                        originX: originX + layerParallaxX,
                        originY: originY + layerParallaxY + breathOffsetY + attentiveLiftY + earBounce,
                        cellSize: cellSize,
                        totalSide: totalGridSide,
                        squashX: squashX,
                        squashY: squashY,
                        displayScale: scaleFactor
                    )
                    context.fill(Path(rect), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func cellRect(
        x: Int,
        y: Int,
        originX: CGFloat,
        originY: CGFloat,
        cellSize: CGFloat,
        totalSide: CGFloat,
        squashX: CGFloat,
        squashY: CGFloat,
        displayScale: CGFloat
    ) -> CGRect {
        let centerX = originX + totalSide * 0.5
        let anchorBottomY = originY + totalSide * 0.90

        let rawMinX = originX + CGFloat(x) * cellSize
        let rawMinY = originY + CGFloat(y) * cellSize

        let scaledMinX = centerX + (rawMinX - centerX) * squashX
        let scaledMinY = anchorBottomY + (rawMinY - anchorBottomY) * squashY
        let scaledMaxX = centerX + (rawMinX + cellSize - centerX) * squashX
        let scaledMaxY = anchorBottomY + (rawMinY + cellSize - anchorBottomY) * squashY

        let snappedMinX = (scaledMinX * displayScale).rounded() / displayScale
        let snappedMinY = (scaledMinY * displayScale).rounded() / displayScale
        let snappedMaxX = (scaledMaxX * displayScale).rounded() / displayScale
        let snappedMaxY = (scaledMaxY * displayScale).rounded() / displayScale

        return CGRect(
            x: snappedMinX,
            y: snappedMinY,
            width: max(1.0 / displayScale, snappedMaxX - snappedMinX),
            height: max(1.0 / displayScale, snappedMaxY - snappedMinY)
        )
    }
}
