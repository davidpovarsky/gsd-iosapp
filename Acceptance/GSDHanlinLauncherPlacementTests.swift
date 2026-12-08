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
}
