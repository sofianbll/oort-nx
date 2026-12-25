import XCTest
@testable import OortCore

final class ControllerReturnTests: XCTestCase {
    private let browser = "com.example.browser", game = "com.example.game"

    private func away(at time: TimeInterval = 10) -> ControllerReturn {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: time)
        rule.frontChanged(to: browser, at: time + 1)
        return rule
    }

    func testHoldingTheButtonWhereOortSentThePlayerBringsItBackOnce() {
        var rule = away()
        rule.press(at: 20)
        XCTAssertFalse(rule.returns(at: 20.9, from: browser))
        XCTAssertTrue(rule.returns(at: 21, from: browser))
        XCTAssertFalse(rule.returns(at: 22, from: browser))
    }

    func testAShortPressDoesNothing() {
        var rule = away()
        rule.press(at: 20)
        rule.release()
        XCTAssertFalse(rule.returns(at: 21, from: browser))
    }

    func testAPressLetGoAndTakenAgainStartsOver() {
        var rule = away()
        rule.press(at: 20)
        rule.release()
        rule.press(at: 20.8)
        XCTAssertFalse(rule.returns(at: 21.2, from: browser))
        XCTAssertTrue(rule.returns(at: 21.8, from: browser))
    }

    /// Whatever the order of events, a game was never named as the place.
    func testAGameIsNeverLeft() {
        // Opened from the browser, or right after the exit, before the browser showed.
        var rule = away()
        rule.press(at: 20)
        XCTAssertFalse(rule.returns(at: 21, from: game))
        XCTAssertFalse(rule.isAway(in: game))
        // Straight from Oort NX, with nothing opened before.
        rule = ControllerReturn()
        rule.frontChanged(to: game, at: 5)
        rule.press(at: 6)
        XCTAssertFalse(rule.returns(at: 7, from: game))
        XCTAssertNil(rule.place)
    }

    func testAnAppWithoutANameIsNotThePlace() {
        XCTAssertFalse(away().isAway(in: nil))
        XCTAssertFalse(ControllerReturn().isAway(in: nil))
    }

    func testTheControllerIsHeardOnlyOnceTheNamedDestinationIsInFront() {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: 10)
        XCTAssertNil(rule.place)
        rule.frontChanged(to: browser, at: 11)
        XCTAssertEqual(rule.place, browser)
        rule.cameBack()
        XCTAssertNil(rule.place)
    }

    func testAnExitThatCameToNothingIsForgotten() {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: 10)
        // Nothing opened; much later the player leaves on their own.
        rule.frontChanged(to: browser, at: 10 + ControllerReturn.openingTime + 1)
        XCTAssertNil(rule.place)
        XCTAssertFalse(rule.isAway(in: browser))
    }

    func testBackInFrontEndsIt() {
        var rule = away()
        rule.press(at: 20)
        rule.cameBack()
        XCTAssertFalse(rule.returns(at: 21, from: browser))
        rule.frontChanged(to: browser, at: 30)
        XCTAssertNil(rule.place)
    }

    func testAPressBeforeLeavingDoesNotCount() {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: 10)
        rule.press(at: 10.1)
        rule.frontChanged(to: browser, at: 10.5)
        XCTAssertFalse(rule.returns(at: 11.5, from: browser))
    }

    /// A question of macOS takes the front during a sign-in, then the browser does.
    func testLeavingAgainNamesThePlaceAgain() {
        var rule = away()
        rule.cameBack()
        rule.sentOut(to: browser, at: 40)
        rule.frontChanged(to: browser, at: 40)
        XCTAssertTrue(rule.isAway(in: browser))
    }

    func testARefusedOpenDoesNotArmTheNextVisitToTheSameApp() {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: 10)
        rule.cameBack()
        rule.frontChanged(to: browser, at: 11)
        XCTAssertFalse(rule.hasDestination)
        rule.press(at: 12)
        XCTAssertFalse(rule.returns(at: 13, from: browser))
    }

    func testAnotherAppCancelsTheTripBeforeOrAfterArrival() {
        var rule = ControllerReturn()
        rule.sentOut(to: browser, at: 10)
        rule.frontChanged(to: game, at: 11)
        rule.frontChanged(to: browser, at: 12)
        XCTAssertFalse(rule.hasDestination)

        rule = away()
        rule.press(at: 20)
        rule.frontChanged(to: game, at: 20.25)
        rule.frontChanged(to: browser, at: 20.5)
        XCTAssertFalse(rule.hasDestination)
        XCTAssertFalse(rule.returns(at: 21, from: browser))
    }

    func testSignInReturnsOnlyOnSuccessFromItsOwnBrowser() {
        let rule = away()
        XCTAssertTrue(rule.returnsAfterSignIn(succeeded: true, browser: browser, front: browser))
        XCTAssertFalse(rule.returnsAfterSignIn(succeeded: false, browser: browser, front: browser))
        XCTAssertFalse(rule.returnsAfterSignIn(succeeded: true, browser: browser, front: game))
        XCTAssertFalse(rule.returnsAfterSignIn(succeeded: true, browser: game, front: browser))
        XCTAssertFalse(rule.returnsAfterSignIn(succeeded: true, browser: browser, front: nil))
        XCTAssertFalse(ControllerReturn().returnsAfterSignIn(succeeded: true, browser: browser, front: browser))
    }
}
