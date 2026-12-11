import XCTest
@testable import OortLibrary

@MainActor final class UndoOffersTests: XCTestCase {
    func testOnlyTheLastGestureIsUndoneAndOnce() async {
        let offers = UndoOffers()
        XCTAssertFalse(offers.perform())
        var undone: [String] = []
        offers.offer("first") { undone.append("first") }
        offers.offer("second") { undone.append("second") }
        XCTAssertEqual(offers.offer?.message, "second")
        XCTAssertTrue(offers.perform())
        XCTAssertFalse(offers.perform())
        XCTAssertEqual(undone, ["second"])
        XCTAssertNil(offers.offer)
    }

    func testTheNoticeLeavesButTheWayBackStaysUntilReplacedOrDropped() async {
        let offers = UndoOffers()
        offers.offer("a") {}
        let first = offers.offer!.id
        offers.hide(first)
        XCTAssertFalse(offers.isShown)
        XCTAssertEqual(offers.offer?.id, first)
        offers.offer("b") {}
        offers.hide(first)
        XCTAssertTrue(offers.isShown, "An older notice's timer does not hide a newer one")
        offers.drop()
        XCTAssertFalse(offers.perform())
        XCTAssertFalse(offers.isShown)
    }

    func testAnUndoMayOfferItsOwnWayBack() async {
        let offers = UndoOffers()
        offers.offer("hide") { offers.offer("show") {} }
        offers.perform()
        XCTAssertEqual(offers.offer?.message, "show")
    }

    // MARK: - A removal that waits (F1, 0.6.4)

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testAWaitingRemovalHappensOnlyWhenItsTimeIsUp() async {
        let offers = UndoOffers(), game = UUID()
        var removed = 0, undone = 0
        offers.offer("Solar Garden leaves your library", about: game, lasting: 10, now: start,
                     undo: { undone += 1 }, commit: { removed += 1 })
        XCTAssertEqual(offers.pendingSubject, game)
        XCTAssertEqual(offers.countdown?.seconds(at: start), 10)
        XCTAssertEqual(offers.countdown?.seconds(at: start.addingTimeInterval(3.2)), 7)
        XCTAssertFalse(offers.finishIfDue(at: start.addingTimeInterval(9.9)))
        offers.hide(offers.offer!.id)
        XCTAssertTrue(offers.isShown, "the countdown keeps its notice until the time is up")
        XCTAssertTrue(offers.finishIfDue(at: start.addingTimeInterval(10)))
        XCTAssertEqual([removed, undone], [1, 0])
        XCTAssertNil(offers.offer)
        XCTAssertNil(offers.pendingSubject)
        XCTAssertFalse(offers.perform(), "once removed, there is no way back from the notice")
        XCTAssertFalse(offers.finish())
        XCTAssertEqual(removed, 1, "nothing is removed twice")
    }

    func testUndoCancelsTheWaitingRemoval() async {
        let offers = UndoOffers()
        var removed = 0, undone = 0
        offers.offer("leaves", about: UUID(), lasting: 10, now: start, undo: { undone += 1 }, commit: { removed += 1 })
        XCTAssertTrue(offers.perform())
        XCTAssertFalse(offers.finishIfDue(at: start.addingTimeInterval(60)))
        XCTAssertFalse(offers.finish())
        XCTAssertEqual([removed, undone], [0, 1])
        XCTAssertNil(offers.pendingSubject)
    }

    func testThePlayerOnTheNoticePausesTheCountdown() async {
        let offers = UndoOffers()
        var removed = 0
        offers.offer("leaves", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed += 1 })
        offers.pause(at: start.addingTimeInterval(3))
        XCTAssertEqual(offers.countdown?.seconds(at: start.addingTimeInterval(60)), 7)
        XCTAssertFalse(offers.finishIfDue(at: start.addingTimeInterval(60)))
        offers.resume(at: start.addingTimeInterval(60))
        XCTAssertEqual(offers.countdown?.seconds(at: start.addingTimeInterval(62)), 5)
        XCTAssertFalse(offers.finishIfDue(at: start.addingTimeInterval(66.9)))
        XCTAssertTrue(offers.finishIfDue(at: start.addingTimeInterval(67)))
        XCTAssertEqual(removed, 1)
    }

    /// The validated screen says « final at 0 »: another Undo gesture (a favorite, a reset) waits its turn.
    func testAnotherUndoGestureDoesNotEndTheRemovalBeforeItsTime() async {
        let offers = UndoOffers()
        var removed = 0, other = 0
        offers.offer("X leaves your library", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed += 1 })
        offers.offer("Y left your favorites") { other += 1 }
        XCTAssertEqual(removed, 0, "a favorite does not make the removal final")
        XCTAssertEqual(offers.offer?.message, "X leaves your library", "the countdown keeps its notice")
        XCTAssertNotNil(offers.countdown)
        XCTAssertTrue(offers.finishIfDue(at: start.addingTimeInterval(10)))
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(offers.offer?.message, "Y left your favorites", "then the gesture that waited gets its notice")
        XCTAssertTrue(offers.perform())
        XCTAssertEqual(other, 1)
    }

    /// Settings' reset gesture, closed while a removal waits: it takes back its own offer only (PR #61 review, B1).
    func testClosingTheScreenOfAWaitingGestureLeavesTheRemovalAlone() async {
        let offers = UndoOffers()
        var removed = 0, undone = 0
        offers.offer("X leaves your library", about: UUID(), lasting: 10, now: start, undo: { undone += 1 }, commit: { removed += 1 })
        let reset = offers.offer("Row is back to its default") {}
        offers.retract(reset)
        XCTAssertEqual(removed, 0, "closing Settings does not make the removal final")
        XCTAssertNotNil(offers.countdown)
        XCTAssertTrue(offers.finishIfDue(at: start.addingTimeInterval(10)))
        XCTAssertEqual(removed, 1)
        XCTAssertNil(offers.offer, "the retracted gesture's notice never comes")
        // Shown now (no removal waiting): the same call takes it back.
        let shown = offers.offer("Row is back to its default") {}
        XCTAssertNotNil(offers.offer)
        offers.retract(shown)
        XCTAssertNil(offers.offer)
        // A newer gesture's offer is not the old one's to take back.
        let old = offers.offer("a") {}
        offers.offer("b") {}
        offers.retract(old)
        XCTAssertEqual(offers.offer?.message, "b")
        XCTAssertEqual(undone, 0)
    }

    /// A second removal ends the first, and the notice that waited behind it is not lost: it comes after the second.
    func testAWaitingNoticeSurvivesASecondRemoval() async {
        let offers = UndoOffers()
        var removed: [String] = []
        offers.offer("a leaves", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed.append("a") })
        offers.offer("Y left your favorites") {}
        offers.offer("c leaves", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed.append("c") })
        XCTAssertEqual(removed, ["a"])
        XCTAssertEqual(offers.offer?.message, "c leaves")
        XCTAssertTrue(offers.finishIfDue(at: start.addingTimeInterval(10)))
        XCTAssertEqual(offers.offer?.message, "Y left your favorites", "its Undo is still reachable")
    }

    func testTheWaitingGestureTakesItsTurnAfterUndoToo() async {
        let offers = UndoOffers()
        var removed = 0
        offers.offer("X leaves your library", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed += 1 })
        offers.offer("Y left your favorites") {}
        XCTAssertTrue(offers.perform())
        XCTAssertEqual(removed, 0)
        XCTAssertEqual(offers.offer?.message, "Y left your favorites")
        offers.drop()
        XCTAssertNil(offers.offer, "another profile keeps nothing of it")
    }

    func testAnotherGestureAProfileChangeOrQuittingFinishTheRemovalFirst() async {
        let offers = UndoOffers()
        var removed: [String] = []
        func remove(_ name: String) {
            offers.offer("\(name) leaves", about: UUID(), lasting: 10, now: start, undo: {}, commit: { removed.append(name) })
        }
        remove("a")
        offers.offer("b is hidden") {}
        XCTAssertEqual(removed, [], "another gesture's notice waits: the removal is final at its time only")
        XCTAssertNotNil(offers.pendingSubject)
        remove("c")
        XCTAssertEqual(removed, ["a"], "a second removal ends the first at once")
        remove("d")
        XCTAssertEqual(removed, ["a", "c"], "and so on")
        offers.drop()
        XCTAssertEqual(removed, ["a", "c", "d"], "another profile: the removal happens, its way back goes")
        remove("e")
        XCTAssertTrue(offers.finish())
        XCTAssertEqual(removed.last, "e", "quitting ends the removal before the app closes")
    }

    func testActivityListsTheWayBackWithTheResults() async {
        let result = UUID()
        XCTAssertEqual(ActivityCenterFocus.rows(isBuilding: false, undo: true), [.undo])
        XCTAssertEqual(ActivityCenterFocus.rows(isBuilding: true, results: [result], undo: true),
                       [.build(nil), .undo, .result(result), .clearAll])
    }
}

final class NoticeFocusTests: XCTestCase {
    func testTheKeysAreReachedOnRequestAndLetGo() {
        var focus = NoticeFocus()
        focus.move(by: 1)
        XCTAssertFalse(focus.isActive, "Moving never takes the focus")
        focus.enter(keys: 2)
        XCTAssertEqual(focus.index, 0)
        for _ in 0..<3 { focus.move(by: 1) }
        XCTAssertEqual(focus.index, 1)
        for _ in 0..<3 { focus.move(by: -1) }
        XCTAssertEqual(focus.index, 0)
        focus.leave()
        XCTAssertEqual(focus, NoticeFocus())
        focus.enter(keys: 0)
        XCTAssertFalse(focus.isActive)
    }
}
