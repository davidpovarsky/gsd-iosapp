import CoreGraphics
import XCTest
@testable import GSDHanlinPlacement

final class GSDHanlinLauncherPlacementTests: XCTestCase {
    private let container = CGRect(x: 0, y: 24, width: 1210, height: 790)
    private let launcher = CGSize(width: 145, height: 48)

    private func padding(
        footer: CGRect?, container: CGRect? = nil, launcher: CGSize? = nil,
        left: Bool = false, base: CGFloat = 24
    ) -> CGFloat {
        GSDHanlinLauncherPlacement.bottomPadding(
            container: container ?? self.container, footer: footer,
            launcherSize: launcher ?? self.launcher, trailingIsLeft: left,
            horizontalPadding: 18, basePadding: base, clearance: 0.5)
    }

    func testObservedInstructionFooterKeepsOriginalCanvasAndLauncherSize() {
        let footer = CGRect(x: 320, y: 779.5, width: 890, height: 34.5)
        XCTAssertEqual(padding(footer: footer), 35)
        XCTAssertEqual(container.maxY - padding(footer: footer), 779)
        XCTAssertEqual(launcher, CGSize(width: 145, height: 48))
    }

    func testUnreportedOrOffWindowFooterPreservesOriginalPlacement() {
        XCTAssertEqual(padding(footer: nil), 24)
        XCTAssertEqual(padding(footer: nil, base: 100), 100)
        XCTAssertEqual(padding(footer: CGRect(x: 1400, y: 779.5, width: 890, height: 34.5)), 24)
    }

    func testActualRTLHorizontalIntersectionControlsPlacement() {
        let rightFooter = CGRect(x: 320, y: 779.5, width: 890, height: 34.5)
        let leftFooter = CGRect(x: 0, y: 779.5, width: 890, height: 34.5)
        XCTAssertEqual(padding(footer: rightFooter, left: true), 24)
        XCTAssertEqual(padding(footer: leftFooter, left: true), 35)
        XCTAssertEqual(padding(footer: leftFooter, left: false), 24)
    }

    func testSelectedFooterHeightChangesWithoutCanvasOrFooterMutation() {
        let selected = CGRect(x: 320, y: 700, width: 890, height: 114)
        XCTAssertEqual(padding(footer: selected), 114.5)
        XCTAssertEqual(container.maxY - padding(footer: selected), 699.5)
        XCTAssertEqual(selected, CGRect(x: 320, y: 700, width: 890, height: 114))
    }

    func testCompactBaseAlreadyClearsItsOriginalFooter() {
        let phone = CGRect(x: 0, y: 50, width: 402, height: 750)
        let footer = CGRect(x: 0, y: 765.5, width: 402, height: 34.5)
        XCTAssertEqual(padding(footer: footer, container: phone, base: 100), 100)
    }

    func testWindowTranslationAndResizeUseCurrentGlobalCoordinates() {
        let window = CGRect(x: 400, y: 150, width: 700, height: 500)
        let footer = CGRect(x: 400, y: 610, width: 700, height: 40)
        XCTAssertEqual(padding(footer: footer, container: window), 40.5)
        XCTAssertEqual(window.maxY - padding(footer: footer, container: window), 609.5)
    }

    func testBottomChromeGapDoesNotLeaveLauncherBelowOriginalFooter() {
        let footer = CGRect(x: 320, y: 700, width: 890, height: 30)
        XCTAssertEqual(padding(footer: footer), 114.5)
    }

    func testLimitedSpacePreservesFullLauncherRatherThanClippingIt() {
        let small = CGRect(x: 0, y: 0, width: 402, height: 160)
        let footer = CGRect(x: 0, y: 30, width: 402, height: 130)
        XCTAssertEqual(padding(footer: footer, container: small), 112)
        // Only 30pt exists above this footer; a full 48pt launcher cannot clear it.
        XCTAssertEqual(small.maxY - padding(footer: footer, container: small) - launcher.height, 0)
    }

    func testInvalidOrUnmeasuredGeometryDoesNotMoveTheLauncher() {
        for footer in [CGRect.null, CGRect.infinite, .zero,
                       CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10)] {
            XCTAssertEqual(padding(footer: footer), 24)
        }
        XCTAssertEqual(padding(footer: CGRect(x: 320, y: 779.5, width: 890, height: 34.5),
                               launcher: .zero), 24)
    }


    private func avoiding(
        _ content: [CGRect], container: CGRect? = nil, left: Bool = false,
        base: CGFloat = 24, launcher: CGSize? = nil
    ) -> CGFloat {
        GSDHanlinLauncherPlacement.bottomPaddingAvoidingContent(
            container: container ?? self.container, contentFrames: content,
            launcherSize: launcher ?? self.launcher, trailingIsLeft: left,
            horizontalPadding: 18, basePadding: base, clearance: 0.5)
    }

    func testContentOverlapLiftsOnlyLauncherWithPhysicalPixelClearance() {
        let legend = CGRect(x: 320, y: 770.25, width: 890, height: 40)
        let inset = avoiding([legend])
        XCTAssertEqual(inset, 44.25)
        let placed = CGRect(x: 1047, y: container.maxY - inset - launcher.height,
                            width: launcher.width, height: launcher.height)
        XCTAssertEqual(placed.maxY, 769.75)
        XCTAssertFalse(placed.intersects(legend))
        XCTAssertTrue(container.contains(placed))
        XCTAssertEqual(placed.size, launcher)
    }

    func testAlreadyClearContentDoesNotMoveLauncher() {
        for frame in [
            CGRect(x: 1047, y: 600, width: 145, height: 30),
            CGRect(x: 1047, y: 792, width: 145, height: 20),
            CGRect(x: 0, y: 770.25, width: 100, height: 40),
            CGRect(x: 1047, y: 900, width: 145, height: 40)
        ] {
            XCTAssertEqual(avoiding([frame]), 24)
        }
        XCTAssertEqual(avoiding([]), 24)
    }

    func testContentPlacementUsesTranslatedRTLCoordinates() {
        let window = CGRect(x: 400, y: 150, width: 700, height: 500)
        let leftLegend = CGRect(x: 400, y: 600.25, width: 200, height: 30)
        XCTAssertEqual(avoiding([leftLegend], container: window, left: true), 50.25)
        XCTAssertEqual(avoiding([leftLegend], container: window), 24)
        XCTAssertEqual(window.maxY - avoiding([leftLegend], container: window, left: true), 599.75)
    }

    func testContentLiftStartsAtOriginalFooterPlacement() {
        let footer = CGRect(x: 320, y: 779.5, width: 890, height: 34.5)
        let footerPadding = padding(footer: footer)
        let content = CGRect(x: 1047, y: 750.25, width: 145, height: 10)
        XCTAssertEqual(footerPadding, 35)
        XCTAssertEqual(avoiding([], base: footerPadding), footerPadding)
        XCTAssertEqual(avoiding([content], base: footerPadding), 64.25)
        XCTAssertLessThan(container.maxY - avoiding([content], base: footerPadding), footer.minY)
    }

    func testChainedContentObstructionsAreOrderIndependent() {
        let lower = CGRect(x: 1047, y: 770.25, width: 145, height: 10)
        let upper = CGRect(x: 1047, y: 720.25, width: 145, height: 10)
        for frames in [[lower, upper], [upper, lower]] {
            let inset = avoiding(frames)
            XCTAssertEqual(inset, 94.25)
            let placed = CGRect(x: 1047, y: container.maxY - inset - launcher.height,
                                width: launcher.width, height: launcher.height)
            XCTAssertEqual(placed.maxY, 719.75)
            XCTAssertFalse(frames.contains { placed.intersects($0) })
            XCTAssertTrue(container.contains(placed))
        }
    }

    func testSeparateContentFramesDoNotReserveTheirBoundingUnion() {
        let above = CGRect(x: 1047, y: 600, width: 145, height: 30)
        let below = CGRect(x: 1047, y: 792, width: 145, height: 20)
        XCTAssertEqual(avoiding([above, below]), 24)
    }

    func testInvalidAndLimitedContentPreserveFullSizeAndActualOverlap() {
        let small = CGRect(x: 0, y: 0, width: 402, height: 160)
        let obstruction = CGRect(x: 0, y: 30, width: 402, height: 130)
        let inset = avoiding([obstruction], container: small)
        XCTAssertEqual(inset, 112)
        let placed = CGRect(x: 239, y: small.maxY - inset - launcher.height,
                            width: launcher.width, height: launcher.height)
        XCTAssertEqual(placed.minY, 0)
        XCTAssertEqual(placed.size, launcher)
        XCTAssertTrue(placed.intersects(obstruction))
        for frame in [CGRect.null, CGRect.infinite, .zero,
                      CGRect(x: CGFloat.nan, y: 0, width: 10, height: 10)] {
            XCTAssertEqual(avoiding([frame]), 24)
        }
        XCTAssertEqual(avoiding([obstruction], launcher: .zero), 24)
    }

    func testScrollEndMarginDoesNotChangeWhenLiftLeavesDashboardViewport() {
        let root = CGRect(x: 0, y: 0, width: 402, height: 200)
        let viewport = CGRect(x: 0, y: 60, width: 402, height: 140)
        let legend = CGRect(x: 0, y: 60.25, width: 402, height: 130)
        let inset = avoiding([legend], container: root)
        let original = CGRect(x: 239, y: 128, width: 145, height: 48)
        let lifted = CGRect(x: 239, y: root.maxY - inset - 48, width: 145, height: 48)
        XCTAssertEqual(inset, 140.25)
        XCTAssertEqual(lifted.minY, 11.75)
        XCTAssertEqual(lifted.maxY, 59.75)
        XCTAssertTrue(viewport.intersects(original))
        XCTAssertFalse(viewport.intersects(lifted))
        XCTAssertTrue(root.contains(lifted))
        for frame in [original, lifted] {
            XCTAssertEqual(GSDHanlinLauncherPlacement.scrollContentBottomMargin(
                container: viewport, visibleLauncher: frame, measuredClearance: 88), 88)
        }
    }

    func testScrollEndMarginRequiresVisibleMeasuredLauncherAndFiniteExtent() {
        XCTAssertEqual(GSDHanlinLauncherPlacement.scrollContentBottomMargin(
            container: container, visibleLauncher: nil, measuredClearance: 88), 0)
        XCTAssertEqual(GSDHanlinLauncherPlacement.scrollContentBottomMargin(
            container: container, visibleLauncher: .zero, measuredClearance: 88), 0)
        for extent in [CGFloat?.none, 0, -1, .nan, .infinity] {
            XCTAssertEqual(GSDHanlinLauncherPlacement.scrollContentBottomMargin(
                container: container, visibleLauncher: container, measuredClearance: extent), 0)
        }
        XCTAssertEqual(GSDHanlinLauncherPlacement.scrollContentBottomMargin(
            container: CGRect(x: 0, y: 0, width: 402, height: 40),
            visibleLauncher: container, measuredClearance: 88), 40)
    }
}
