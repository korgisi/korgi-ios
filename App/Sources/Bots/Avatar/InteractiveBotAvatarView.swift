import KorgiCore
import SwiftUI
import UIKit

/// Interactive hero stage for the Layered 2.5D Pixel Puppet.
///
/// Supports spring-damped 2.5D parallax look-around on drag, natural pixel blinking and
/// gentle breathing via `TimelineView`, and tap-to-boop squash/stretch + ear perk + haptics.
/// Automatically disables continuous animations and motion offsets when `accessibilityReduceMotion` is enabled.
struct InteractiveBotAvatarView: View {
    let recipe: BotAvatarRecipe
    var size: CGFloat = 120
    var isAttentive: Bool = false
    var showBackdrop: Bool = true

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("korgi.haptics") private var hapticsEnabled: Bool = true

    @State private var lookOffset: CGSize = .zero
    @State private var boopProgress: CGFloat = 0
    @State private var boopResetTask: Task<Void, Never>?

    var body: some View {
        Group {
            if reduceMotion {
                puppetContent(blinkProgress: 0, breathPhase: 0)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
                    let elapsed = timeline.date.timeIntervalSinceReferenceDate
                    let blink = Self.blinkAmount(at: elapsed)
                    let breath = CGFloat(elapsed * 2.1)
                    puppetContent(blinkProgress: blink, breathPhase: breath)
                }
            }
        }
        .frame(width: size, height: size)
        .background {
            if showBackdrop {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(recipe.coat.colors.badgeBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .stroke(recipe.coat.colors.badgeBorder, lineWidth: 1)
                    )
            }
        }
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    guard !reduceMotion else { return }
                    let maxTravel = max(size * 0.45, 24)
                    let nx = max(-1.0, min(1.0, value.translation.width / maxTravel))
                    let ny = max(-1.0, min(1.0, value.translation.height / maxTravel))
                    withAnimation(.interactiveSpring(response: 0.22, dampingFraction: 0.78)) {
                        lookOffset = CGSize(width: nx, height: ny)
                    }
                }
                .onEnded { _ in
                    guard !reduceMotion else { return }
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) {
                        lookOffset = .zero
                    }
                }
        )
        .onTapGesture {
            triggerBoop()
        }
        .onDisappear {
            boopResetTask?.cancel()
            boopResetTask = nil
        }
        .accessibilityHidden(true)
    }

    private func puppetContent(blinkProgress: CGFloat, breathPhase: CGFloat) -> some View {
        CorgiPuppetCanvasView(
            recipe: recipe,
            lookOffset: reduceMotion ? .zero : (isAttentive && lookOffset == .zero ? CGSize(width: 0, height: -0.18) : lookOffset),
            blinkProgress: blinkProgress,
            boopProgress: reduceMotion ? 0 : boopProgress,
            breathPhase: breathPhase,
            isAttentive: isAttentive,
            isCompact: false
        )
    }

    private func triggerBoop() {
        if hapticsEnabled {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
        guard !reduceMotion else { return }

        boopResetTask?.cancel()
        withAnimation(.spring(response: 0.16, dampingFraction: 0.55)) {
            boopProgress = 1.0
        }
        boopResetTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.36, dampingFraction: 0.52)) {
                boopProgress = 0
            }
        }
    }

    /// Periodic ~140ms blink every ~3.6 seconds.
    private static func blinkAmount(at time: TimeInterval) -> CGFloat {
        let cycle = 3.6
        let phase = time.truncatingRemainder(dividingBy: cycle)
        return (phase >= 3.38 && phase <= 3.52) ? 1.0 : 0.0
    }
}
