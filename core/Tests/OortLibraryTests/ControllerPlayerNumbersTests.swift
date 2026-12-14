import XCTest
@testable import OortLibrary

final class ControllerPlayerNumbersTests: XCTestCase {
    private let pads = ["a", "b", "c"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)", modelKey: "pad") }

    func testWithoutAPlanTheyFollowTheOrderTheyConnected() {
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: nil), ["a": 1, "b": 2, "c": 3])
        XCTAssertEqual(ControllerPlayerNumbers.assign([], plan: nil), [:])
    }

    func testTheKeyboardOnItsOwnTakesPlayerOne() {
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: nil, keyboardOwnsPlayerOne: true), ["a": 2, "b": 3, "c": 4])
    }

    func testARememberedControllerKeepsItsPlaceAndTheOthersFillTheGaps() throws {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(stableID: "hid:c")), at: 1)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(stableID: "hid:a")), at: 3)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan), ["c": 1, "a": 3, "b": 2])
        // The keyboard's own player 1 wins over a controller remembered there, as at launch.
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan, keyboardOwnsPlayerOne: true), ["a": 3, "b": 2, "c": 4])
    }

    func testAControllerThatCannotBeToldApartIsNeverReserved() throws {
        let twins = ["x", "y"].map { ConnectedPlayerController(id: $0, modelKey: "same") }
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(modelKey: "same")), at: 2)
        // A press in Players confirms "x" there, but the launch resolves without it and sends no order for the
        // place (`unconfirmedController`): the engine numbers them as they connected, and so do the cards and lights.
        XCTAssertEqual(ControllerPlayerNumbers.assign(twins, plan: plan), ["x": 1, "y": 2])
    }

    func testOneModelMatchIsNotAnIdentity() throws {
        let alone = [ConnectedPlayerController(id: "x", modelKey: "same")]
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(modelKey: "same")), at: 3)
        XCTAssertEqual(ControllerPlayerNumbers.assign(alone, plan: plan), ["x": 1])
    }

    func testTheKeyboardOnItsOwnOnlyDropsThePlayerOneReservation() throws {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(stableID: "hid:c")), at: 1)
        try plan.set(PlayerSlot(controller: RememberedPlayerController(stableID: "hid:b")), at: 2)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan), ["c": 1, "b": 2, "a": 3])
        // The engine refuses a reservation of player 1 and keeps the others: "b" stays 2, nobody else takes 2.
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan, keyboardOwnsPlayerOne: true), ["b": 2, "a": 3, "c": 4])
    }

    func testTheKeyboardOnItsOwnIsIgnoredWhenTheControllersMerge() throws {
        var plan = PlayerPlan(mode: .merge)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan, keyboardOwnsPlayerOne: true), ["a": 1, "b": 1, "c": 1])
        try plan.setMergePlayer(3)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan, keyboardOwnsPlayerOne: true), ["a": 3, "b": 3, "c": 3])
    }

    func testEveryControllerOnOnePlayerIsThatPlayer() throws {
        var plan = PlayerPlan(mode: .merge)
        try plan.setMergePlayer(2)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: plan), ["a": 2, "b": 2, "c": 2])
    }

    func testPastEightPlayersAControllerHasNoNumber() {
        let many = (1...10).map { ConnectedPlayerController(id: "\($0)") }
        let numbers = ControllerPlayerNumbers.assign(many, plan: nil)
        XCTAssertEqual(numbers.count, 8)
        XCTAssertNil(numbers["9"])
        XCTAssertEqual(Set(numbers.values), Set(1...8))
    }
}
