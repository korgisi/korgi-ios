import KorgiCore
import SwiftUI
import UIKit

/// Korgi brand color tokens (aligned with korgi.si) with strong Light & Dark mode contrast.
/// Derives all colors from `KorgiPalette` so SwiftUI and sandboxed WebViews share one palette.
enum KorgiTheme {
    private static func adaptive(_ token: KeyPath<KorgiPalette, KorgiRGBColor>) -> Color {
        Color(
            uiColor: UIColor { traits in
                let c = KorgiPalette.resolved(isDarkMode: traits.userInterfaceStyle == .dark)[keyPath: token]
                return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: 1.0)
            }
        )
    }

    /// Subtle warm-white paper background in Light mode, clean charcoal in Dark mode.
    static let background = adaptive(\.background)

    /// Elevated card surface.
    static let surface = adaptive(\.surface)

    /// Subtle neutral-warm surface for pills, chips, and code blocks.
    static let surfaceSubtle = adaptive(\.surfaceSubtle)

    /// Crisp primary text.
    static let textPrimary = adaptive(\.textPrimary)

    /// High-contrast secondary text for labels, icons, and model pills.
    static let textSecondary = adaptive(\.textSecondary)

    /// Muted caption/placeholder text that stays clearly legible.
    static let textMuted = adaptive(\.textMuted)

    /// Brand Korgi coral accent — strong contrast with white text.
    static let primary = adaptive(\.primary)

    /// Soft tinted chip background for active toggles.
    static let primarySoft = adaptive(\.primarySoft)

    /// Whisper-light coral tint for active sidebar selections.
    static let selectionTint = Color(
        uiColor: UIColor { traits in
            let isDark = traits.userInterfaceStyle == .dark
            let c = KorgiPalette.resolved(isDarkMode: isDark).primary
            return UIColor(red: c.red, green: c.green, blue: c.blue, alpha: isDark ? 0.09 : 0.065)
        }
    )

    /// Hairline border for glass composer, cards, and chips.
    static let border = adaptive(\.border)

    /// Incognito accent purple.
    static let incognito = adaptive(\.incognito)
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

/// Centralized keyboard dismissal utilities.
enum KeyboardDismiss {
    @MainActor
    static func dismiss() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }
}

extension View {
    /// Installs a non-interfering window-level tap recognizer that dismisses the software keyboard
    /// whenever the user taps anywhere outside an active text input field (including empty areas,
    /// message lists, drawers, and navigation bar / toolbar buttons).
    func dismissKeyboardOnOutsideTap() -> some View {
        background(KeyboardDismissOnOutsideTapInstaller().allowsHitTesting(false))
    }

    /// Marks this view's bounds as part of an active text-input control (such as a search pill
    /// containing a clear button or padded composer input area) so tapping inside it does not
    /// trigger outside-tap keyboard dismissal.
    func keepKeyboardOpenOnTap() -> some View {
        background(KeyboardProtectedRegionInstaller().allowsHitTesting(false))
    }
}

@MainActor
private final class KeyboardProtectedRegionRegistry {
    static let shared = KeyboardProtectedRegionRegistry()
    private let regions = NSHashTable<UIView>.weakObjects()

    func register(_ view: UIView) {
        regions.add(view)
    }

    func unregister(_ view: UIView) {
        regions.remove(view)
    }

    func contains(point: CGPoint, in window: UIWindow) -> Bool {
        for view in regions.allObjects {
            guard view.window === window,
                  !view.isHidden,
                  view.alpha > 0.01,
                  view.bounds.width > 0,
                  view.bounds.height > 0
            else {
                continue
            }
            if view.convert(view.bounds, to: window).contains(point) {
                return true
            }
        }
        return false
    }
}

private struct KeyboardProtectedRegionInstaller: UIViewRepresentable {
    func makeUIView(context: Context) -> ProtectedRegionView {
        let view = ProtectedRegionView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ uiView: ProtectedRegionView, context: Context) {
        if uiView.window != nil {
            KeyboardProtectedRegionRegistry.shared.register(uiView)
        }
    }

    static func dismantleUIView(_ uiView: ProtectedRegionView, coordinator: ()) {
        KeyboardProtectedRegionRegistry.shared.unregister(uiView)
    }

    final class ProtectedRegionView: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                KeyboardProtectedRegionRegistry.shared.register(self)
            } else {
                KeyboardProtectedRegionRegistry.shared.unregister(self)
            }
        }
    }
}

private struct KeyboardDismissOnOutsideTapInstaller: UIViewRepresentable {
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.isHidden = true
        view.isUserInteractionEnabled = false
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        var onWindowChange: ((UIWindow?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var attachedWindow: UIWindow?
        private weak var initialFirstResponder: UIView?
        private lazy var tapRecognizer: UITapGestureRecognizer = {
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleOutsideTap))
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            recognizer.delegate = self
            return recognizer
        }()

        func attach(to window: UIWindow?) {
            guard attachedWindow !== window else { return }
            detach()
            guard let window else { return }
            window.addGestureRecognizer(tapRecognizer)
            attachedWindow = window
        }

        func detach() {
            attachedWindow?.removeGestureRecognizer(tapRecognizer)
            attachedWindow = nil
            initialFirstResponder = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let window = attachedWindow, touch.window === window else {
                initialFirstResponder = nil
                return false
            }
            guard let firstResponder = Self.findTextInputFirstResponder(in: window) else {
                initialFirstResponder = nil
                return false
            }
            if Self.isInsideTextInput(touch.view) {
                initialFirstResponder = nil
                return false
            }
            let touchLocation = touch.location(in: window)
            if KeyboardProtectedRegionRegistry.shared.contains(point: touchLocation, in: window) {
                initialFirstResponder = nil
                return false
            }
            let responderFrame = firstResponder.convert(firstResponder.bounds, to: window)
            let paddedInputZone = CGRect(
                x: responderFrame.minX - 18,
                y: responderFrame.minY - 16,
                width: responderFrame.width + 36,
                height: responderFrame.height + 20
            )
            if paddedInputZone.contains(touchLocation) {
                initialFirstResponder = nil
                return false
            }
            initialFirstResponder = firstResponder
            return true
        }

        @objc private func handleOutsideTap() {
            guard let window = attachedWindow, let target = initialFirstResponder else { return }
            initialFirstResponder = nil
            // Defer to the next main runloop turn so SwiftUI buttons receive touch-up before
            // keyboard dismissal shifts bottom safe-area insets, and avoid dismissing a newly
            // focused input if the tapped control opened one.
            DispatchQueue.main.async { [weak window, weak target] in
                guard let window, let target else { return }
                if Self.findTextInputFirstResponder(in: window) === target {
                    window.endEditing(true)
                }
            }
        }

        private static func isInsideTextInput(_ view: UIView?) -> Bool {
            var cursor = view
            while let current = cursor {
                if current is UITextField || current is UITextView || current is UISearchBar || current is UITextInput {
                    return true
                }
                cursor = current.superview
            }
            return false
        }

        private static func findTextInputFirstResponder(in view: UIView) -> UIView? {
            if view.isFirstResponder,
               (view is UITextField || view is UITextView || view is UISearchBar || view is UITextInput)
            {
                return view
            }
            for subview in view.subviews {
                if let found = findTextInputFirstResponder(in: subview) {
                    return found
                }
            }
            return nil
        }
    }
}
