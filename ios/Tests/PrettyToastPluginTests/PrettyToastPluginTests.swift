import XCTest
import CoreGraphics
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
            safeAreaTop: 62,
            measuredContentHeight: 0,
            useDynamicIsland: true
        )

        XCTAssertTrue(layout.hasDynamicIsland)
        XCTAssertGreaterThan(layout.contentTopClearance, PrettyToastLayout.compactIslandHeight)
        XCTAssertEqual(layout.contentBottomPadding, 12)
        XCTAssertGreaterThan(layout.baseContentArea, 0)
    }

    func testDynamicIslandLayoutGrowsWithoutChangingCutoutClearance() {
        let initialLayout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeAreaTop: 62,
            measuredContentHeight: 0,
            useDynamicIsland: true
        )
        let overflowingContentHeight = initialLayout.baseContentArea + 24
        let measuredLayout = PrettyToastLayout(
            size: CGSize(width: 402, height: 874),
            safeAreaTop: 62,
            measuredContentHeight: overflowingContentHeight,
            useDynamicIsland: true
        )

        XCTAssertEqual(measuredLayout.contentTopClearance, initialLayout.contentTopClearance)
        XCTAssertEqual(measuredLayout.expandedHeight, initialLayout.expandedHeight + 24, accuracy: 0.001)
    }

    func testStandardLayoutDoesNotApplyDynamicIslandClearance() {
        let layout = PrettyToastLayout(
            size: CGSize(width: 390, height: 844),
            safeAreaTop: 47,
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
    }

    func testHapticKindFollowsVariantSymbol() {
        XCTAssertEqual(ToastFeedbackKind(symbol: "checkmark.circle.fill"), .success)
        XCTAssertEqual(ToastFeedbackKind(symbol: "xmark.circle.fill"), .error)
        XCTAssertEqual(ToastFeedbackKind(symbol: "exclamationmark.triangle.fill"), .warning)
        XCTAssertNil(ToastFeedbackKind(symbol: "info.circle.fill"))
        XCTAssertNil(ToastFeedbackKind(symbol: "arrow.triangle.2.circlepath"))
    }
}
