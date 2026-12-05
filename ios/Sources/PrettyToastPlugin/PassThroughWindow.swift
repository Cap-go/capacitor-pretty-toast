import SwiftUI
import Combine

enum BackdropTint {
    case colored
    case gray
}

class PassThroughWindow: UIWindow, ObservableObject {
    @Published var toast: Toast?
    @Published var isPresented: Bool = false
    @Published var useDynamicIsland: Bool = true
    @Published var enableSwipeDismiss: Bool = true
    @Published var swipeDismissRequested: Bool = false
    @Published var wasTapped: Bool = false
    @Published var actionTapped: Bool = false
    /// True while a finger is on the pill; the manager pauses the auto-dismiss timer meanwhile.
    @Published var isInteracting: Bool = false
    /// Where the expanded pill is drawn, in window coordinates. Written by the
    /// view from its layout maths; a plain property, not `@Published`, so the
    /// view can update it while it renders without invalidating itself.
    private(set) var toastHitFrame: CGRect = .zero

    @Published var backdropTint: BackdropTint = .gray

    private var backdropTimer: Timer?
    // Debounce so the stroke doesn't flicker when the sampled luma
    // briefly crosses the flip point during scroll/transition.
    private var pendingTint: BackdropTint?
    private var pendingTintSince: CFAbsoluteTime = 0

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard toast != nil, isPresented else { return false }

        let frame = toastHitFrame
        if frame.isEmpty {
            return false
        }

        // Expand slightly so edge drags still latch the pill.
        return frame.insetBy(dx: -8, dy: -8).contains(point)
    }

    /// Stores the layout's pill frame for `point(inside:)` and passes the
    /// layout through. A plain property write, so calling it while the view
    /// renders does not invalidate the view.
    /// - Parameter dragOffset: the pill's current vertical drag offset, so the
    ///   hit frame follows the pill while it is dragged.
    func recordingHitFrame(of layout: PrettyToastLayout, dragOffset: CGFloat = 0) -> PrettyToastLayout {
        toastHitFrame = layout.expandedFrame.offsetBy(dx: 0, dy: dragOffset)
        return layout
    }

    /// The window's safe-area insets in physical (left/right) terms.
    /// `geometryInsets` are leading/trailing, which swap sides in RTL.
    func resolvedSafeAreaInsets(geometryInsets: EdgeInsets, layoutDirection: LayoutDirection) -> UIEdgeInsets {
        let geometrySafeArea = PrettyToastLayout.physicalInsets(geometryInsets, layoutDirection: layoutDirection)

        // Never read this window's own `safeAreaInsets` here: this runs inside
        // the hosting view's layout, and asking the overlay window for its insets
        // mid-layout makes AttributeGraph report a cycle on the first render.
        // SwiftUI then stops updating the overlay for the rest of the launch,
        // so `isPresented` never reaches the view and the toast is never drawn.
        // The geometry insets already are this window's insets.
        guard let scene = windowScene else {
            return geometrySafeArea
        }

        return scene.windows
            .filter { $0 !== self && !$0.isHidden }
            .map(\.safeAreaInsets)
            .reduce(geometrySafeArea, mergedSafeAreaInsets)
    }

    // MARK: - Backdrop sampling

    func startBackdropSampling() {
        stopBackdropSampling()
        sampleBackdrop()
        // `.common` mode keeps the timer firing during scroll tracking;
        // the default mode would pause while a ScrollView is being dragged.
        let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.sampleBackdrop()
        }
        RunLoop.main.add(timer, forMode: .common)
        backdropTimer = timer
    }

    func stopBackdropSampling() {
        backdropTimer?.invalidate()
        backdropTimer = nil
        pendingTint = nil
    }

    deinit {
        stopBackdropSampling()
    }

    private func sampleBackdrop() {
        guard let scene = windowScene else { return }
        // Pick the backmost window so we sample the app, not transient
        // overlays (dev menu, keyboard, alerts). `windows` isn't ordered.
        let candidates = scene.windows.filter { $0 !== self && !$0.isHidden }
        guard let contentWindow = candidates.min(by: { $0.windowLevel < $1.windowLevel }) else { return }

        let bitmapWidth = 32
        let bitmapHeight = 8
        var pixels = [UInt8](repeating: 0, count: bitmapWidth * bitmapHeight * 4)

        guard let context = CGContext(
            data: &pixels,
            width: bitmapWidth,
            height: bitmapHeight,
            bitsPerComponent: 8,
            bytesPerRow: bitmapWidth * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }

        // Top strip under the pill. `layer.render` cost scales with area.
        let sampleRect = CGRect(
            x: 0, y: 0,
            width: contentWindow.bounds.width,
            height: 80
        )

        // Flip + scale CG coords to UIKit (top-left origin) for layer.render.
        context.saveGState()
        context.translateBy(x: 0, y: CGFloat(bitmapHeight))
        context.scaleBy(x: 1, y: -1)
        let scaleX = CGFloat(bitmapWidth) / sampleRect.width
        let scaleY = CGFloat(bitmapHeight) / sampleRect.height
        context.scaleBy(x: scaleX, y: scaleY)
        context.translateBy(x: -sampleRect.origin.x, y: -sampleRect.origin.y)
        contentWindow.layer.render(in: context)
        context.restoreGState()

        var totalLuma: Double = 0
        let pixelCount = bitmapWidth * bitmapHeight
        for pixelIndex in 0..<pixelCount {
            let red = Double(pixels[pixelIndex * 4 + 0]) / 255.0
            let green = Double(pixels[pixelIndex * 4 + 1]) / 255.0
            let blue = Double(pixels[pixelIndex * 4 + 2]) / 255.0
            totalLuma += 0.299 * red + 0.587 * green + 0.114 * blue
        }
        let avgLuma = totalLuma / Double(pixelCount)

        // Flip around ~#0E luma with ±0.005 hysteresis: below → accent
        // stroke, above → neutral. Matches Apple's DI behavior.
        let tint: BackdropTint
        switch backdropTint {
        case .colored:
            tint = avgLuma > 0.060 ? .gray : .colored
        default:
            tint = avgLuma < 0.050 ? .colored : .gray
        }

        if tint == backdropTint {
            pendingTint = nil
            return
        }

        let now = CFAbsoluteTimeGetCurrent()
        if pendingTint != tint {
            pendingTint = tint
            pendingTintSince = now
            return
        }

        if now - pendingTintSince >= 0.25 {
            backdropTint = tint
            pendingTint = nil
        }
    }
}

/// Only the top inset is borrowed from the app's windows: it shrinks on this
/// window once it hides the status bar. The side insets are always this
/// window's own, which stay correct across a fold or a rotation, while another
/// window's can still hold the previous screen's values during the relayout.
private func mergedSafeAreaInsets(_ lhs: UIEdgeInsets, _ rhs: UIEdgeInsets) -> UIEdgeInsets {
    UIEdgeInsets(
        top: max(lhs.top, rhs.top),
        left: lhs.left,
        bottom: max(lhs.bottom, rhs.bottom),
        right: lhs.right
    )
}
