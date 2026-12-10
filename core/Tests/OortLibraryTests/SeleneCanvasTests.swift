import XCTest
import Foundation
@testable import OortLibrary

final class SeleneCanvasTests: XCTestCase {
    func testScaleIsMinOfAxes() {
        XCTAssertEqual(SeleneCanvas(size: .init(width: 1920, height: 1080)).scale, 1)
        XCTAssertEqual(SeleneCanvas(size: .init(width: 1440, height: 900)).scale, 0.75)
        XCTAssertEqual(SeleneCanvas(size: .init(width: 3440, height: 1440)).scale, 1440.0 / 1080.0, accuracy: 0.0001)
    }

    func testUnitsScale() {
        XCTAssertEqual(SeleneCanvas(size: .init(width: 1440, height: 900)).u(19), 14.25, accuracy: 0.0001)
    }

    func testStageIsCentered16by9() {
        let c = SeleneCanvas(size: .init(width: 3440, height: 1440))
        XCTAssertEqual(c.stageSize.width, 2560, accuracy: 0.01)
        XCTAssertEqual(c.stageSize.height, 1440, accuracy: 0.01)
        XCTAssertEqual(c.stageOrigin.x, 440, accuracy: 0.01)
        XCTAssertEqual(c.stageOrigin.y, 0, accuracy: 0.01)
    }

    func testMinimumWindowAndZero() {
        XCTAssertEqual(SeleneCanvas(size: .init(width: 1100, height: 700)).scale, 1100.0 / 1920.0, accuracy: 0.0001)
        XCTAssertEqual(SeleneCanvas(size: .init(width: 0, height: 0)).scale, 0)
    }

    func testClampedWindowAndZoomPreserveCanvasGeometry() {
        let collapsed = SeleneCanvas(size: .init(width: -40, height: 900))
        XCTAssertEqual(collapsed, SeleneCanvas(size: .init(width: 0, height: 900)))
        XCTAssertEqual(collapsed.u(19), 0)
        let zoomed = SeleneCanvas(size: .init(width: 1440, height: 900), zoom: 1.25)
        XCTAssertEqual(zoomed.u(19), 17.8125, accuracy: 0.0001)
        XCTAssertEqual(zoomed.stageOrigin.y, 45, accuracy: 0.0001)
    }

    /// 12 points for a text and 11 for a badge, from the smallest window to 4K, at every interface size.
    func testTextStaysAtTheReadingFloor() {
        let roles: [SeleneTokens.Text] = [.badge, .text, .row, .heading, .screen, .hero]
        for (width, height) in [(1100.0, 700.0), (1440, 900), (1920, 1080), (3840, 2160)] {
            for zoom: CGFloat in [0.8, 1, 1.25] {
                let canvas = SeleneCanvas(size: .init(width: width, height: height), zoom: zoom)
                for role in roles {
                    XCTAssertGreaterThanOrEqual(canvas.textPoints(role.rawValue), role == .badge ? 11 : 12,
                                                "\(role) at \(width) × \(height), \(zoom)")
                }
            }
        }
    }

    func testTextAboveTheFloorKeepsItsSize() {
        let canvas = SeleneCanvas(size: .init(width: 1440, height: 900))
        XCTAssertEqual(canvas.textPoints(19), 14.25, accuracy: 0.0001)
        XCTAssertEqual(canvas.textPoints(16), 12, accuracy: 0.0001)
        XCTAssertEqual(SeleneCanvas(size: SeleneCanvas.design).textPoints(22), 22, accuracy: 0.0001)
    }

    /// On a 4K screen the system's larger text was drawn smaller than Oort's own.
    func testLargerTextFollowsTheCanvas() {
        let uhd = SeleneCanvas(size: .init(width: 3840, height: 2160))
        XCTAssertEqual(uhd.textPoints(19, larger: 1.25), 47.5, accuracy: 0.0001)
        XCTAssertGreaterThan(uhd.textPoints(19, larger: 1.25), uhd.textPoints(19))
    }

    /// Up to the reading size, two lines stand 1.4 apart; headings keep the face's own lines.
    func testRunningTextBreathes() {
        XCTAssertEqual(SeleneCanvas.lineSpacing(SeleneTokens.Text.row.rawValue, points: 20), 4, accuracy: 0.0001)
        XCTAssertEqual(SeleneCanvas.lineSpacing(SeleneTokens.Text.badge.rawValue, points: 12), 2.4, accuracy: 0.0001)
        XCTAssertEqual(SeleneCanvas.lineSpacing(SeleneTokens.Text.heading.rawValue, points: 28), 0)
    }

    /// A game's description holds five lines, and fewer rather than half of one where the reading floor enlarges it.
    func testAFixedHeightHoldsWholeLines() {
        func lines(_ width: Double, _ height: Double) -> Int {
            let canvas = SeleneCanvas(size: .init(width: width, height: height))
            return canvas.wholeLines(SeleneTokens.Text.text.rawValue, in: canvas.u(130))
        }
        XCTAssertEqual(lines(1440, 900), 5)
        XCTAssertEqual(lines(3840, 2160), 5)
        XCTAssertEqual(lines(1100, 700), 4)
        XCTAssertEqual(SeleneCanvas(size: SeleneCanvas.design).wholeLines(19, in: 1), 1)
    }
}
