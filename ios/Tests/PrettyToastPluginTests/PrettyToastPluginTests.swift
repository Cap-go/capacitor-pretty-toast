import XCTest
import CoreGraphics
import SwiftUI
import UIKit
@testable import PrettyToastPlugin

final class PrettyToastPluginTests: XCTestCase {
    func testPluginMetadata() {
        let plugin = PrettyToastPlugin()
        XCTAssertEqual(plugin.identifier, "PrettyToastPlugin")
        XCTAssertEqual(plugin.jsName, "PrettyToast")
    }

    func testPluginMethods() {
        let plugin = PrettyToastPlugin()
        let methodNames = plugin.pluginMethods.map(\.name)
        XCTAssertEqual(methodNames, ["showCurrentToast", "updateCurrentToast", "dismissCurrentToast", "getPluginVersion"])
    }

    func testHexColorParsing() {
        let color = PrettyToastColorParser.parse("#FF0000")
        XCTAssertNotNil(color)
    }

    func testDynamicIslandLayoutReservesCutoutClearanceBeforeTextMeasurement() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )

        XCTAssertTrue(layout.hasDynamicIsland)
        XCTAssertGreaterThan(layout.contentTopClearance, layout.compactHeight)
        XCTAssertEqual(layout.contentBottomPadding, 12)
        XCTAssertGreaterThan(layout.baseContentArea, 0)
    }

    func testDynamicIslandLayoutGrowsWithoutChangingCutoutClearance() {
        let initialLayout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        let overflowingContentHeight = initialLayout.baseContentArea + 24
        let measuredLayout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: overflowingContentHeight,
            useDynamicIsland: true
        )

        XCTAssertEqual(measuredLayout.contentTopClearance, initialLayout.contentTopClearance)
        XCTAssertEqual(measuredLayout.expandedHeight, initialLayout.expandedHeight + 24, accuracy: 0.001)
    }

    func testStandardLayoutDoesNotApplyDynamicIslandClearance() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 390, height: 844),
            safeArea: UIEdgeInsets(top: 47, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )

        XCTAssertFalse(layout.hasDynamicIsland)
        XCTAssertEqual(layout.contentTopClearance, 0)
        XCTAssertEqual(layout.contentBottomPadding, 0)
    }

    func testDragFollowsUpwardAndRubberBandsDownward() {
        XCTAssertEqual(PrettyToastDrag.offset(for: -30), -30)
        XCTAssertGreaterThan(PrettyToastDrag.offset(for: 20), 0)
        XCTAssertLessThan(PrettyToastDrag.offset(for: 20), 20)
        XCTAssertLessThan(PrettyToastDrag.offset(for: 1000), PrettyToastDrag.rubberBandLimit + 0.001)
    }

    func testSwipeDismissUsesDistanceOrVelocity() {
        XCTAssertTrue(PrettyToastDrag.shouldDismiss(translation: -12, predictedEndTranslation: -12))
        XCTAssertTrue(PrettyToastDrag.shouldDismiss(translation: -4, predictedEndTranslation: -80))
        XCTAssertFalse(PrettyToastDrag.shouldDismiss(translation: -4, predictedEndTranslation: -10))
        XCTAssertFalse(PrettyToastDrag.shouldDismiss(translation: 30, predictedEndTranslation: -80))
    }

    func testOnlyTinyMovementCountsAsTap() {
        XCTAssertTrue(PrettyToastDrag.isTap(CGSize(width: 3, height: -4)))
        XCTAssertFalse(PrettyToastDrag.isTap(CGSize(width: 0, height: 40)))
        XCTAssertTrue(PrettyToastDrag.isTap(CGSize(width: 1, height: 1), duration: 0.1))
        XCTAssertFalse(PrettyToastDrag.isTap(CGSize(width: 1, height: 1), duration: 2.5))
    }

    func testHapticKindFollowsVariantSymbol() {
        XCTAssertEqual(ToastFeedbackKind(symbol: "checkmark.circle.fill"), .success)
        XCTAssertEqual(ToastFeedbackKind(symbol: "xmark.circle.fill"), .error)
        XCTAssertEqual(ToastFeedbackKind(symbol: "exclamationmark.triangle.fill"), .warning)
        XCTAssertNil(ToastFeedbackKind(symbol: "info.circle.fill"))
        XCTAssertNil(ToastFeedbackKind(symbol: "arrow.triangle.2.circlepath"))
    }

    func testIslandSizeFollowsModelTable() {
        XCTAssertEqual(DynamicIslandMetrics.size(forModelIdentifier: "iPhone19,2"), DynamicIslandMetrics.narrowSize)
        XCTAssertEqual(DynamicIslandMetrics.size(forModelIdentifier: "iPhone19,3"), DynamicIslandMetrics.narrowMaxSize)
        XCTAssertEqual(DynamicIslandMetrics.size(forModelIdentifier: "iPhone18,1"), DynamicIslandMetrics.classicSize)
        XCTAssertEqual(DynamicIslandMetrics.size(forModelIdentifier: "unknown"), DynamicIslandMetrics.classicSize)
    }

    func testDynamicIslandCompactPillUsesIslandSize() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true,
            islandSize: DynamicIslandMetrics.narrowSize
        )
        XCTAssertEqual(layout.compactWidth, DynamicIslandMetrics.narrowSize.width)
        XCTAssertEqual(layout.contentTopClearance, DynamicIslandMetrics.narrowSize.height + 2)
        XCTAssertEqual(layout.centerX, 201)
    }

    func testHitFrameMatchesExpandedPill() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        let frame = layout.expandedFrame
        XCTAssertFalse(frame.isEmpty)
        XCTAssertEqual(frame.midX, 201, accuracy: 0.001)
        XCTAssertEqual(frame.width, layout.expandedWidth)
        XCTAssertEqual(frame.height, layout.expandedHeight)
        XCTAssertEqual(frame.minY, layout.expandedTopOffset)
    }

    func testHitFrameFollowsTheDraggedPill() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeArea: UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        let window = PassThroughWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        _ = window.recordingHitFrame(of: layout, dragOffset: -30)
        XCTAssertEqual(window.toastHitFrame, layout.expandedFrame.offsetBy(dx: 0, dy: -30))
    }

    func testSideCutoutKeepsPillInsideSafeArea() {
        // Foldable cover screen with the camera on the right edge.
        let layout = PrettyToastLayout(
            size: CGSize(width: 466, height: 678),
            safeArea: UIEdgeInsets(top: 20, left: 0, bottom: 20, right: 60),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        XCTAssertFalse(layout.hasDynamicIsland)
        XCTAssertLessThanOrEqual(layout.expandedFrame.maxX, 466 - 60)
        XCTAssertGreaterThanOrEqual(layout.expandedFrame.minX, 0)
    }

    func testRightToLeftHitFrameMatchesMirroredPill() {
        // Cover screen, camera on the physical right. In RTL that is the leading edge.
        let width: CGFloat = 466
        let insets = EdgeInsets(top: 0, leading: 84, bottom: 34, trailing: 0)
        let safeArea = PrettyToastLayout.physicalInsets(insets, layoutDirection: .rightToLeft)
        XCTAssertEqual(safeArea.right, 84)
        XCTAssertEqual(safeArea.left, 0)

        let layout = PrettyToastLayout(
            size: CGSize(width: width, height: 678),
            safeArea: safeArea,
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        XCTAssertLessThanOrEqual(layout.expandedFrame.maxX, width - 84)

        // SwiftUI mirrors offset(x:) in RTL; the physical centre must still be the hit frame's.
        let swiftUIOffset = layout.horizontalOffset(fullWidth: width, layoutDirection: .rightToLeft)
        XCTAssertEqual(width / 2 - swiftUIOffset, layout.expandedFrame.midX, accuracy: 0.001)
        let ltrOffset = layout.horizontalOffset(fullWidth: width, layoutDirection: .leftToRight)
        XCTAssertEqual(width / 2 + ltrOffset, layout.expandedFrame.midX, accuracy: 0.001)
    }

    func testWideScreensCapThePillWidth() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 1024, height: 1366),
            safeArea: UIEdgeInsets(top: 24, left: 0, bottom: 20, right: 0),
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        XCTAssertEqual(layout.expandedWidth, PrettyToastLayout.maxExpandedWidth)
        XCTAssertEqual(layout.centerX, 512)
    }
}
