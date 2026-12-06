import SwiftUI
import UIKit

/// Size of the Dynamic Island the compact pill collapses onto.
///
/// iOS has no public API that reports the island's frame, so the size comes
/// from a small model table. Unknown models fall back to the classic island,
/// which is what every Dynamic Island iPhone up to the iPhone 17 Pro uses.
/// Measured from screen recordings of the iOS simulators (pixels / 3):
/// - iPhone 17 Pro (iOS 26.5): 362 x 110 px, about 121 x 37 pt.
/// - iPhone 18 Pro (`iPhone19,2`, iOS 27): 270 x 110 px, about 90 x 37 pt.
/// - iPhone 18 Pro Max (`iPhone19,3`, iOS 27): 284 x 110 px, about 95 x 37 pt.
enum DynamicIslandMetrics {
    static let classicSize = CGSize(width: 121, height: 37)
    static let narrowSize = CGSize(width: 90, height: 37)
    static let narrowMaxSize = CGSize(width: 95, height: 37)

    private static let islandSizes: [String: CGSize] = [
        "iPhone19,2": narrowSize,
        "iPhone19,3": narrowMaxSize
    ]

    static func size(forModelIdentifier identifier: String) -> CGSize {
        islandSizes[identifier] ?? classicSize
    }

    /// The hardware model (`iPhone18,1`), or the simulated model on the simulator.
    static let currentModelIdentifier: String = {
        if let simulated = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"], !simulated.isEmpty {
            return simulated
        }
        var systemInfo = utsname()
        uname(&systemInfo)
        let machine = withUnsafeBytes(of: &systemInfo.machine) { buffer in
            Data(buffer.prefix { $0 != 0 })
        }
        return String(bytes: machine, encoding: .utf8) ?? ""
    }()

    static let current: CGSize = size(forModelIdentifier: currentModelIdentifier)
}

/// Pure geometry of the pill, kept free of SwiftUI so it can be unit-tested.
///
/// All values are in the overlay window's coordinates (full screen, top-left origin).
struct PrettyToastLayout {
    static let dynamicIslandSafeAreaThreshold: CGFloat = 59
    /// Widest the expanded pill gets, so it stays a toast and not a banner on
    /// iPads, unfolded foldables and landscape phones.
    static let maxExpandedWidth: CGFloat = 460
    private static let dynamicIslandBaseHeight: CGFloat = 90
    private static let standardBaseHeight: CGFloat = 70
    private static let topOffsetBase: CGFloat = 11
    private static let expandedTopNudge: CGFloat = -0.5
    private static let dynamicIslandContentGap: CGFloat = 2
    private static let dynamicIslandBottomPadding: CGFloat = 12
    private static let standardContentInset: CGFloat = 20
    private static let standardMinTop: CGFloat = 10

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
    /// Horizontal centre of the pill.
    let centerX: CGFloat
    /// Top edge of the expanded pill.
    let expandedTop: CGFloat

    /// - Parameters:
    ///   - size: the full window size, safe areas included.
    ///   - safeArea: the window's safe-area insets. Left/right insets keep the
    ///     pill clear of side cutouts (landscape notches, the camera of a
    ///     foldable's cover screen).
    init(
        size: CGSize,
        safeArea: UIEdgeInsets,
        measuredContentHeight: CGFloat,
        useDynamicIsland: Bool,
        islandSize: CGSize = DynamicIslandMetrics.current
    ) {
        // A Dynamic Island is centred at the top of a portrait screen. A side
        // inset means the cutout is not there (landscape, or a cover screen
        // with a corner camera), so use the standard slide-in toast instead.
        let hasSideCutout = safeArea.left > 0 || safeArea.right > 0
        hasDynamicIsland = safeArea.top >= Self.dynamicIslandSafeAreaThreshold && useDynamicIsland && !hasSideCutout
        compactWidth = islandSize.width
        compactHeight = islandSize.height
        topOffset = Self.topOffsetBase + max(safeArea.top - Self.dynamicIslandSafeAreaThreshold, 0)
        // Nudge up 0.5pt so the centered stroke clears the DI's top line
        // instead of sitting half-behind it.
        expandedTopOffset = topOffset + Self.expandedTopNudge

        let margin = Self.topOffsetBase + max(safeArea.top - Self.dynamicIslandSafeAreaThreshold, 0)
        if hasDynamicIsland {
            // Grows out of the island, so it stays centred on the screen.
            centerX = size.width / 2
            expandedWidth = max(1, min(size.width - margin * 2, Self.maxExpandedWidth))
            expandedTop = expandedTopOffset
        } else {
            let left = safeArea.left + margin
            let right = size.width - safeArea.right - margin
            centerX = (left + right) / 2
            expandedWidth = max(1, min(right - left, Self.maxExpandedWidth))
            expandedTop = max(safeArea.top, Self.standardMinTop)
        }

        let baseHeight = hasDynamicIsland ? Self.dynamicIslandBaseHeight : Self.standardBaseHeight
        contentTopClearance = hasDynamicIsland ? islandSize.height + Self.dynamicIslandContentGap : 0
        contentBottomPadding = hasDynamicIsland ? Self.dynamicIslandBottomPadding : 0
        let reservedContentInset = hasDynamicIsland
            ? contentTopClearance + contentBottomPadding
            : Self.standardContentInset
        baseContentArea = max(1, baseHeight - reservedContentInset)
        let overflow = max(0, measuredContentHeight - baseContentArea)
        expandedHeight = baseHeight + overflow
    }

    /// Where the expanded pill is drawn; the overlay window only takes
    /// touches inside it.
    var expandedFrame: CGRect {
        CGRect(x: centerX - expandedWidth / 2, y: expandedTop, width: expandedWidth, height: expandedHeight)
    }

    /// The SwiftUI `offset(x:)` that puts the pill's centre at `centerX`.
    /// The layout is in physical coordinates, but SwiftUI mirrors horizontal
    /// offsets in a right-to-left layout, so flip it back there.
    func horizontalOffset(fullWidth: CGFloat, layoutDirection: LayoutDirection) -> CGFloat {
        let offset = centerX - fullWidth / 2
        return layoutDirection == .rightToLeft ? -offset : offset
    }

    /// Converts SwiftUI's leading/trailing insets to physical left/right ones.
    static func physicalInsets(_ insets: EdgeInsets, layoutDirection: LayoutDirection) -> UIEdgeInsets {
        let isRightToLeft = layoutDirection == .rightToLeft
        return UIEdgeInsets(
            top: insets.top,
            left: isRightToLeft ? insets.trailing : insets.leading,
            bottom: insets.bottom,
            right: isRightToLeft ? insets.leading : insets.trailing
        )
    }
}
