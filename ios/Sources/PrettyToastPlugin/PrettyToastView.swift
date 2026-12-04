import SwiftUI

struct PrettyToastView: View {
    @ObservedObject var window: PassThroughWindow
    @State private var measuredContentHeight: CGFloat = 0
    /// Live vertical drag offset: follows the finger upward, rubber-bands downward.
    /// A @GestureState springs back on its own when the gesture ends or is cancelled.
    @GestureState(resetTransaction: Transaction(animation: .spring(response: 0.3, dampingFraction: 0.85)))
    private var dragOffset: CGFloat = 0
    /// True while a finger is down; mirrored to the window so the timer pauses.
    /// A @GestureState also resets if the system cancels the touch.
    @GestureState private var isTouching = false
    /// Set once the finger leaves the tap slop, so a drag that returns to its
    /// starting point is still not treated as a tap.
    @State private var leftTapSlop = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let safeArea = window.resolvedSafeAreaInsets(geometryInsets: proxy.safeAreaInsets)
            let layout = PrettyToastLayout(
                size: proxy.size,
                safeAreaTop: safeArea.top,
                measuredContentHeight: measuredContentHeight,
                useDynamicIsland: window.useDynamicIsland
            )

            // Reduce Motion: keep the pill at its expanded size and cross-fade it
            // instead of morphing it out of the island / sliding it in.
            let showsExpandedGeometry = isExpanded || reduceMotion
            let scaleX: CGFloat = showsExpandedGeometry ? 1 : (layout.compactWidth / layout.expandedWidth)
            let scaleY: CGFloat = showsExpandedGeometry ? 1 : (layout.compactHeight / layout.expandedHeight)

            // A separate `.onTapGesture` alongside a low-threshold
            // `.gesture(DragGesture())` on the same view is a classic SwiftUI
            // trap: `minimumDistance: 2` makes the drag start recognizing on
            // almost any real touch, taps included, and once it does, it took
            // exclusive priority over the sibling tap gesture — so a plain
            // tap never reached `wasTapped` and the toast could never be
            // dismissed by tapping it. One gesture, one decision on release,
            // fixes that: a short release is always a tap regardless of
            // whether swipe-dismiss is enabled.
            //
            // While the finger is down the pill tracks it (1:1 upward, rubber-banded
            // downward) and the auto-dismiss timer is paused. On release, an upward
            // drag or flick (predicted end uses the release velocity) dismisses, a
            // tiny movement is a tap, and anything else springs back.
            let dismissGesture = DragGesture(minimumDistance: 0)
                .updating($isTouching) { _, touching, _ in
                    touching = true
                }
                .updating($dragOffset) { value, offset, _ in
                    offset = window.enableSwipeDismiss ? PrettyToastDrag.offset(for: value.translation.height) : 0
                }
                .onChanged { value in
                    if !leftTapSlop && !PrettyToastDrag.isTap(value.translation) {
                        leftTapSlop = true
                    }
                }
                .onEnded { value in
                    let translation = value.translation
                    let wasDrag = leftTapSlop || !PrettyToastDrag.isTap(translation)
                    leftTapSlop = false
                    if window.enableSwipeDismiss && PrettyToastDrag.shouldDismiss(
                        translation: translation.height,
                        predictedEndTranslation: value.predictedEndTranslation.height
                    ) {
                        window.swipeDismissRequested = true
                    } else if !wasDrag {
                        window.wasTapped = true
                    }
                }

            ZStack {
                toastBackground()
                    .overlay {
                        toastContent(layout)
                            .frame(width: layout.expandedWidth, height: layout.expandedHeight)
                            .scaleEffect(x: scaleX, y: scaleY)
                    }
                    .frame(
                        width: showsExpandedGeometry ? layout.expandedWidth : layout.compactWidth,
                        height: showsExpandedGeometry ? layout.expandedHeight : layout.compactHeight
                    )
                    .opacity(layout.hasDynamicIsland || reduceMotion ? 1 : (isExpanded ? 1 : 0))
                    .modifier(CapsuleOpacityModifier(
                        haveDynamicIsland: layout.hasDynamicIsland,
                        isExpanded: isExpanded,
                        fadeOnly: reduceMotion
                    ))
                    .modifier(GeometryGroupModifier())
                    .contentShape(Rectangle())
                    .gesture(dismissGesture)
                    .background(
                        GeometryReader { geo in
                            Color.clear.preference(
                                key: ToastFrameKey.self,
                                value: geo.frame(in: .named("overlayWindow"))
                            )
                        }
                    )
                    .onPreferenceChange(ToastFrameKey.self) { frame in
                        if window.toastHitFrame != frame {
                            window.toastHitFrame = frame
                        }
                    }
                    .offset(y: layout.hasDynamicIsland ? (showsExpandedGeometry ? layout.expandedTopOffset : layout.topOffset) : 0)
                    .offset(y: dragOffset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.top, layout.hasDynamicIsland ? 0 : (showsExpandedGeometry ? max(safeArea.top, 10) : 0))
            .ignoresSafeArea()
            .coordinateSpace(name: "overlayWindow")
            .animation(reduceMotion ? .easeOut(duration: 0.2) : .bouncy(duration: 0.3, extraBounce: 0), value: isExpanded)
            .modifier(InteractionMirror(isTouching: isTouching, window: window) {
                leftTapSlop = false
            })
        }
    }

    @ViewBuilder
    func toastContent(_ layout: PrettyToastLayout) -> some View {
        if let toast = window.toast {
            VStack(spacing: 0) {
                if layout.contentTopClearance > 0 {
                    Spacer(minLength: layout.contentTopClearance)
                }

                toastRow(toast)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, layout.contentBottomPadding)
            .compositingGroup()
            .blur(radius: isExpanded ? 0 : 5)
            .opacity(isExpanded ? 1 : 0)

            // Hidden measurer — drives measuredContentHeight so the pill grows
            // for overflowing text.
            toastRow(toast, isMeasuring: true)
                .padding(.horizontal, 20)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ContentHeightKey.self,
                            value: geo.size.height
                        )
                    }
                )
                .hidden()
                .onPreferenceChange(ContentHeightKey.self) { height in
                    measuredContentHeight = height
                }
        }
    }

    @ViewBuilder
    private func toastRow(_ toast: Toast, isMeasuring: Bool = false) -> some View {
        HStack(spacing: 10) {
            ToastIconView(toast: toast, isExpanded: isMeasuring ? true : isExpanded)
                .frame(width: 50)

            VStack(alignment: .leading, spacing: 4) {
                Text(toast.title)
                    .font(.callout)
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)

                if !toast.message.isEmpty {
                    Text(toast.message)
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.6))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let label = toast.actionLabel, !label.isEmpty {
                Button(action: {
                    if !isMeasuring {
                        window.actionTapped = true
                    }
                }, label: {
                    Text(label)
                        .font(.footnote)
                        .fontWeight(.semibold)
                        .foregroundStyle(toast.accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(Color.white.opacity(0.12))
                        )
                })
                .buttonStyle(ToastActionButtonStyle())
                .allowsHitTesting(!isMeasuring)
            }
        }
    }

    private func toastBackground() -> some View {
        let accent = window.toast?.accentColor ?? .white
        let strokeOverride = window.toast?.strokeOverride
        let disableSampling = window.toast?.disableBackdropSampling ?? false
        let tint: BackdropTint = disableSampling ? .gray : window.backdropTint
        return makeStrokeBackground(
            shape: RoundedRectangle(cornerRadius: 30, style: .continuous),
            accent: accent,
            strokeOverride: strokeOverride,
            tint: tint
        )
    }

    private func makeStrokeBackground<S: Shape>(
        shape: S,
        accent: Color,
        strokeOverride: Color?,
        tint: BackdropTint
    ) -> some View {
        shape
            .fill(.black)
            .overlay {
                ZStack {
                    if let override = strokeOverride {
                        strokeLayer(shape: shape, color: override, alpha: 1.0, visible: isExpanded)
                    } else {
                        strokeLayer(shape: shape, color: accent, alpha: 0.2, visible: isExpanded && tint == .colored)
                        strokeLayer(shape: shape, color: .white, alpha: 0.06, visible: isExpanded && tint == .gray)
                    }
                }
            }
    }

    @ViewBuilder
    private func strokeLayer<S: Shape>(shape: S, color: Color, alpha: Double, visible: Bool) -> some View {
        let stroke = shape.stroke(color.opacity(alpha), lineWidth: 1.5)
        if #available(iOS 17, *) {
            // Scope easeInOut to opacity only; frame changes keep the bouncy
            // ambient animation so the stroke tracks the pill geometry.
            stroke.animation(.easeInOut(duration: 0.3)) { view in
                view.opacity(visible ? 1 : 0)
            }
        } else {
            stroke
                .opacity(visible ? 1 : 0)
                .animation(.easeInOut(duration: 0.3), value: visible)
        }
    }

    var isExpanded: Bool {
        window.isPresented
    }
}

struct PrettyToastLayout {
    static let dynamicIslandSafeAreaThreshold: CGFloat = 59
    static let compactIslandWidth: CGFloat = 120
    static let compactIslandHeight: CGFloat = 36
    private static let dynamicIslandBaseHeight: CGFloat = 90
    private static let standardBaseHeight: CGFloat = 70
    private static let topOffsetBase: CGFloat = 11
    private static let expandedTopNudge: CGFloat = -0.5
    private static let dynamicIslandContentGap: CGFloat = 2
    private static let dynamicIslandBottomPadding: CGFloat = 12
    private static let standardContentInset: CGFloat = 20

    let hasDynamicIsland: Bool
    let compactWidth: CGFloat
    let compactHeight: CGFloat
    let topOffset: CGFloat
    let expandedTopOffset: CGFloat
    let expandedWidth: CGFloat
    let expandedHeight: CGFloat
    let contentTopClearance: CGFloat
    let contentBottomPadding: CGFloat
    let baseContentArea: CGFloat

    init(size: CGSize, safeAreaTop: CGFloat, measuredContentHeight: CGFloat, useDynamicIsland: Bool) {
        hasDynamicIsland = safeAreaTop >= Self.dynamicIslandSafeAreaThreshold && useDynamicIsland
        compactWidth = Self.compactIslandWidth
        compactHeight = Self.compactIslandHeight
        topOffset = Self.topOffsetBase + max(safeAreaTop - Self.dynamicIslandSafeAreaThreshold, 0)
        // Nudge up 0.5pt so the centered stroke clears the DI's top line
        // instead of sitting half-behind it.
        expandedTopOffset = topOffset + Self.expandedTopNudge
        expandedWidth = max(1, size.width - (topOffset * 2))

        let baseHeight = hasDynamicIsland ? Self.dynamicIslandBaseHeight : Self.standardBaseHeight
        contentTopClearance = hasDynamicIsland ? Self.compactIslandHeight + Self.dynamicIslandContentGap : 0
        contentBottomPadding = hasDynamicIsland ? Self.dynamicIslandBottomPadding : 0
        let reservedContentInset = hasDynamicIsland
            ? contentTopClearance + contentBottomPadding
            : Self.standardContentInset
        baseContentArea = max(1, baseHeight - reservedContentInset)
        let overflow = max(0, measuredContentHeight - baseContentArea)
        expandedHeight = baseHeight + overflow
    }
}

struct ToastIconView: View {
    let toast: Toast
    let isExpanded: Bool

    var body: some View {
        if let image = toast.customIcon {
            Image(uiImage: image)
                .resizable()
                .renderingMode(.original)
                .aspectRatio(contentMode: .fit)
                .frame(width: 35, height: 35)
        } else {
            Image(systemName: toast.symbol)
                .font(toast.symbolFont)
                .foregroundStyle(toast.symbolForegroundStyle.0, toast.symbolForegroundStyle.1)
                .modifier(WiggleModifier(isExpanded: isExpanded))
        }
    }
}

private struct ContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct ToastFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

private struct WiggleModifier: ViewModifier {
    let isExpanded: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.symbolEffect(.wiggle, value: isExpanded)
        } else {
            content
        }
    }
}

private struct CapsuleOpacityModifier: ViewModifier {
    let haveDynamicIsland: Bool
    let isExpanded: Bool
    /// Reduce Motion: plain cross-fade driven by the ambient animation, no hand-off delay.
    var fadeOnly: Bool = false

    func body(content: Content) -> some View {
        if fadeOnly {
            content.opacity(isExpanded ? 1 : 0)
        } else if #available(iOS 17, *) {
            content
                .animation(.linear(duration: 0.02).delay(isExpanded ? 0 : 0.28)) { inner in
                    inner.opacity(haveDynamicIsland ? (isExpanded ? 1 : 0) : 1)
                }
        } else {
            content
                .opacity(haveDynamicIsland ? (isExpanded ? 1 : 0) : 1)
                .animation(.linear(duration: 0.02).delay(isExpanded ? 0 : 0.28), value: isExpanded)
        }
    }
}

private struct GeometryGroupModifier: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17, *) {
            content.geometryGroup()
        } else {
            content
        }
    }
}
