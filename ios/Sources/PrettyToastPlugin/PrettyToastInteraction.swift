import SwiftUI

/// Pure drag maths for the pill gesture, kept separate so it can be unit-tested.
enum PrettyToastDrag {
    /// Finger travel (pt) under which a release counts as a tap.
    static let tapSlop: CGFloat = 10
    /// Maximum downward travel of the rubber band (pt).
    static let rubberBandLimit: CGFloat = 24

    /// Follows the finger 1:1 upward (the dismiss direction) and resists downward.
    static func offset(for translation: CGFloat) -> CGFloat {
        guard translation > 0 else { return translation }
        return rubberBandLimit * (1 - exp(-translation / (rubberBandLimit * 2.5)))
    }

    /// Upward drag past 8pt, or a flick whose velocity-predicted end passes 40pt up.
    static func shouldDismiss(translation: CGFloat, predictedEndTranslation: CGFloat) -> Bool {
        translation < -8 || (translation < 0 && predictedEndTranslation < -40)
    }

    /// Longest press still treated as a tap; holding the pill to read it is not a tap.
    static let maxTapDuration: TimeInterval = 0.5

    static func isTap(_ translation: CGSize, duration: TimeInterval = 0) -> Bool {
        abs(translation.width) < tapSlop && abs(translation.height) < tapSlop && duration <= maxTapDuration
    }
}

/// Mirrors the gesture's touch state onto the window (which the manager observes)
/// without the iOS 17 `onChange` deprecation on the iOS 16 deployment target.
struct InteractionMirror: ViewModifier {
    let isTouching: Bool
    let window: PassThroughWindow
    /// Called when a new touch lands, to reset per-gesture state.
    var onTouchBegan: () -> Void = {}
    /// Called once the touch is gone, ended or cancelled.
    var onTouchEnded: () -> Void = {}

    func body(content: Content) -> some View {
        if #available(iOS 17, *) {
            content.onChange(of: isTouching) { _, touching in
                apply(touching)
            }
        } else {
            content.onChange(of: isTouching) { touching in
                apply(touching)
            }
        }
    }

    private func apply(_ touching: Bool) {
        if touching {
            onTouchBegan()
        } else {
            onTouchEnded()
        }
        window.isInteracting = touching
    }
}

/// Quick press feedback for the action chip, plus a 44pt hit area around it
/// that doesn't change the pill's layout.
struct ToastActionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Rectangle().inset(by: -8))
    }
}
