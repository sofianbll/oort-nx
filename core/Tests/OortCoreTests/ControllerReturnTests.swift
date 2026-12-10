import XCTest
@testable import OortCore

final class ControllerReturnTests: XCTestCase {
    private let browser = "com.example.browser", game = "com.example.game"

    private func away(at time: TimeInterval = 10) -> ControllerReturn {
        var rule = ControllerReturn()
        rule.sentOut(at: time)
        rule.cameForward(browser)
        rule.lostFront(at: time + 1)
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

    func testAnotherAppInFrontIsNeverLeft() {
        var rule = away()
        rule.press(at: 20)
        XCTAssertFalse(rule.returns(at: 21, from: game))
        XCTAssertFalse(rule.isAway(in: nil))
        XCTAssertTrue(rule.isAway(in: browser))
    }

    func testOnlyTheFirstAppIsThePlace() {
        var rule = away()
        rule.cameForward(game)
        XCTAssertFalse(rule.isAway(in: game))
        XCTAssertTrue(rule.isAway(in: browser))
    }

    func testOortLeftByHandListensToNothing() {
        var rule = ControllerReturn()
        rule.cameForward(game)
        rule.lostFront(at: 5)
        XCTAssertFalse(rule.listens)
        rule.press(at: 6)
        XCTAssertFalse(rule.returns(at: 7, from: game))
    }

    func testAnExitThatCameToNothingIsForgotten() {
        var rule = ControllerReturn()
        rule.sentOut(at: 10)
        XCTAssertTrue(rule.listens)
        // Nothing opened; much later the player starts a game.
        rule.cameForward(game)
        rule.lostFront(at: 10 + ControllerReturn.openingTime + 1)
        XCTAssertFalse(rule.listens)
        XCTAssertFalse(rule.isAway(in: game))
    }

    func testThePlaceMayComeForwardBeforeOrAfterOortLosesTheFront() {
        var rule = ControllerReturn()
        rule.sentOut(at: 10)
        rule.lostFront(at: 11)
        XCTAssertFalse(rule.isAway(in: browser))
        rule.cameForward(browser)
        XCTAssertTrue(rule.isAway(in: browser))
    }

    func testBackInFrontEndsIt() {
        var rule = away()
        rule.press(at: 20)
        rule.cameBack()
        XCTAssertFalse(rule.listens)
        XCTAssertFalse(rule.returns(at: 21, from: browser))
        // The button still held means nothing more.
        rule.lostFront(at: 30)
        XCTAssertFalse(rule.listens)
    }

    func testAPressBeforeLeavingDoesNotCount() {
        var rule = ControllerReturn()
        rule.sentOut(at: 10)
        rule.press(at: 10.1)
        rule.cameForward(browser)
        rule.lostFront(at: 10.5)
        XCTAssertFalse(rule.returns(at: 11.5, from: browser))
    }
}
