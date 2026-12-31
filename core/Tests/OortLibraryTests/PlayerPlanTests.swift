import Foundation
import XCTest
import OortLibrary

final class PlayerPlanTests: XCTestCase {
    func testPreparedDefaultAndEightNumberedSlotsWithoutRenumbering() throws {
        var plan = PlayerPlan()
        XCTAssertEqual(plan.mode, .pressToJoin)
        for number in 1...8 { try plan.set(.init(), at: number) }
        XCTAssertThrowsError(try plan.set(.init(), at: 0))
        XCTAssertThrowsError(try plan.set(.init(), at: 9))
        plan.remove(at: 2)
        XCTAssertEqual(plan.slots.keys.sorted(), [1, 3, 4, 5, 6, 7, 8])
        XCTAssertNil(plan.slot(2))
        XCTAssertEqual(plan.slot(8)?.profileAccess(in: []), .guest)
    }

    func testDisconnectKeepsThePlanAndOnlyStrongEvidenceRestoresAutomatically() throws {
        var plan = PlayerPlan()
        let saved = RememberedPlayerController(stableID: "hid:one", modelKey: "pad")
        try plan.set(.init(controller: saved), at: 1)
        let unknown = ConnectedPlayerController(id: "unknown", modelKey: "other")
        let wrong = ConnectedPlayerController(id: "replacement", stableID: "hid:two", modelKey: "pad")
        let old = ConnectedPlayerController(id: "old", stableID: "hid:one", modelKey: "pad")
        XCTAssertEqual(plan.resolveControllers([old]).slots[1], .connected("old"))
        let away = plan.resolveControllers([unknown, wrong], confirmed: [1: "old"])
        XCTAssertEqual(away.slots[1], .disconnected)
        XCTAssertEqual(away.unassignedControllerIDs, ["unknown", "replacement"])
        XCTAssertEqual(plan.slot(1)?.controller, saved)
        let returned = ConnectedPlayerController(id: "new", stableID: "hid:one", modelKey: "pad")
        XCTAssertEqual(plan.resolveControllers([unknown, returned]).slots[1], .connected("new"))
    }

    func testIdenticalModelsStaySeparateAndNeedAnExplicitChoice() throws {
        var plan = PlayerPlan()
        try plan.set(.init(controller: .init(modelKey: "pad")), at: 1)
        try plan.set(.init(controller: .init(modelKey: "pad")), at: 2)
        let a = ConnectedPlayerController(id: "one", modelKey: "pad")
        let b = ConnectedPlayerController(id: "two", modelKey: "pad")
        let unresolved = plan.resolveControllers([a, b])
        XCTAssertEqual(unresolved.slots, [1: .needsConfirmation(["one", "two"]), 2: .needsConfirmation(["one", "two"])])
        XCTAssertEqual(unresolved.unassignedControllerIDs, ["one", "two"])
        XCTAssertEqual(plan.resolveControllers([a]).slots[1], .needsConfirmation(["one"]))
        let chosen = plan.resolveControllers([a, b], confirmed: [1: "two"])
        XCTAssertEqual(chosen.slots, [1: .connected("two"), 2: .needsConfirmation(["one"])])
        XCTAssertEqual(chosen.unassignedControllerIDs, ["one"])
        XCTAssertEqual(plan.resolveControllers([a, b], confirmed: [1: "one", 2: "one"]), unresolved)
    }

    func testEvenStrongIdentityMustBeUniqueInTheObservationsAndThePlan() throws {
        var plan = PlayerPlan()
        try plan.set(.init(controller: .init(stableID: "duplicate")), at: 1)
        let a = ConnectedPlayerController(id: "one", stableID: "duplicate")
        let b = ConnectedPlayerController(id: "two", stableID: "duplicate")
        XCTAssertEqual(plan.resolveControllers([a, b]).slots[1], .needsConfirmation(["one", "two"]))
        try plan.set(.init(controller: .init(stableID: "duplicate")), at: 2)
        XCTAssertEqual(plan.resolveControllers([a]).slots, [1: .needsConfirmation(["one"]), 2: .needsConfirmation(["one"])])
        plan.mode = .merge
        XCTAssertEqual(plan.resolveControllers([a]).slots, [1: .needsConfirmation(["one"]), 2: .inactive])
        XCTAssertNotNil(plan.slot(2))
    }

    func testSeatingKeepsTheOrderShownAndTradesTwoPlacesWithTheirPeople() throws {
        let owner = LocalProfile(name: "Owner", look: .init(AppSettings()))
        let pads = ["a", "b", "c"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)", modelKey: "pad") }
        func places(_ plan: PlayerPlan) -> [Int: String?] { plan.slots.mapValues { $0.controller?.stableID } }

        let shown = ControllerPlayerNumbers.assign(pads, plan: nil)
        let kept = PlayerPlan.seating(pads, numbers: shown, in: nil)
        XCTAssertEqual(places(kept), [1: "hid:a", 2: "hid:b", 3: "hid:c"])
        XCTAssertEqual(kept.mode, .inOrder)

        // Nobody was written down as player 1: who uses Oort now goes with their controller, and still reads as such.
        let traded = PlayerPlan.seating(pads, numbers: shown, in: nil, trading: (1, 3), active: owner.id)
        XCTAssertEqual(places(traded), [1: "hid:c", 2: "hid:b", 3: "hid:a"])
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: traded), ["c": 1, "b": 2, "a": 3])
        XCTAssertNil(PlayerPlan.profile(at: 1, in: traded, profiles: [owner], active: owner))
        XCTAssertEqual(PlayerPlan.profile(at: 3, in: traded, profiles: [owner], active: owner), owner)
        XCTAssertEqual(PlayerPlan.profile(at: 1, in: nil, profiles: [owner], active: owner), owner)
        XCTAssertNil(PlayerPlan.profile(at: 2, in: nil, profiles: [owner], active: owner))
        // The same trade, started from the other line.
        let fromTheOther = PlayerPlan.seating(pads, numbers: shown, in: nil, trading: (3, 1), active: owner.id)
        XCTAssertEqual(fromTheOther.slots.mapValues(\.profileID), traded.slots.mapValues(\.profileID))
        XCTAssertEqual(places(fromTheOther), places(traded))

        // The mode, an empty place kept for someone and a controller that is away stay as they were.
        var plan = PlayerPlan(mode: .pressToJoin)
        try plan.set(.init(profileID: owner.id, controller: .init(stableID: "hid:b", modelKey: "old name")), at: 1)
        try plan.set(.init(controller: .init(stableID: "hid:away")), at: 5)
        let numbers = ControllerPlayerNumbers.assign(pads, plan: plan)
        XCTAssertEqual(numbers, ["b": 1, "a": 2, "c": 3])
        let seated = PlayerPlan.seating(pads, numbers: numbers, in: plan)
        XCTAssertEqual(places(seated), [1: "hid:b", 2: "hid:a", 3: "hid:c", 5: "hid:away"])
        XCTAssertEqual(seated.slot(1), plan.slot(1))
        XCTAssertEqual(seated.mode, .pressToJoin)

        // The keyboard on its own is player 1: a controller the plan had there plays elsewhere, and only there.
        let own = ControllerPlayerNumbers.assign(pads, plan: plan, keyboardOwnsPlayerOne: true)
        XCTAssertEqual(places(PlayerPlan.seating(pads, numbers: own, in: plan)), [1: nil, 2: "hid:a", 3: "hid:b", 4: "hid:c", 5: "hid:away"])
    }

    func testASeatHasANumberOnlyWhenTheGameWillKeepIt() throws {
        let pads = ["a", "b", "c"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)") }
        func numbers(_ seating: PlayerSeating) -> [String: Int?] {
            Dictionary(uniqueKeysWithValues: seating.seats.map { ($0.controllerID, $0.number) })
        }
        // Two the game seats itself: it alone knows which comes first. One alone can only take the place left.
        XCTAssertEqual(numbers(PlayerSeating(pads, recognized: ["b"], plan: nil)), ["a": nil, "b": 2, "c": nil])
        let one = PlayerSeating(pads, recognized: ["b", "c"], plan: nil)
        XCTAssertEqual(numbers(one), ["a": 1, "b": 2, "c": 3])
        XCTAssertEqual(one.trading("a", with: "c").map(numbers), ["a": 3, "b": 2, "c": 1])

        // Its place in the plan is not kept, and it cannot be sent past a free one.
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(controller: .init(stableID: "hid:a")), at: 4)
        try plan.set(.init(controller: .init(stableID: "hid:b")), at: 5)
        let far = PlayerSeating(Array(pads.prefix(2)), recognized: ["b"], plan: plan)
        XCTAssertEqual(numbers(far), ["a": 1, "b": 5])
        XCTAssertNil(far.plan?.slot(4)?.controller)
        XCTAssertNil(far.trading("a", with: "b"), "The game would put it at 2")
    }

    func testSeatingNeverReservesAControllerItCannotRecognize() {
        let twins = ["x", "y"].map { ConnectedPlayerController(id: $0, modelKey: "same") }
        let shown = ControllerPlayerNumbers.assign(twins, plan: nil)
        XCTAssertTrue(PlayerPlan.seating(twins, numbers: shown, in: nil).slots.isEmpty)
        let traded = PlayerPlan.seating(twins, numbers: shown, in: nil, trading: (1, 2))
        XCTAssertEqual(ControllerPlayerNumbers.assign(twins, plan: traded), shown, "The trade changes nothing the game would see")
    }

    func testGuestMissingAndPINLockedProfileRemainDistinct() {
        var profile = LocalProfile(name: "Owner", look: .init(AppSettings()))
        let slot = PlayerSlot(profileID: profile.id)
        XCTAssertEqual(PlayerSlot().profileAccess(in: [profile]), .guest)
        XCTAssertEqual(slot.profileAccess(in: []), .missing)
        XCTAssertEqual(slot.profileAccess(in: [profile]), .ready(profile))
        XCTAssertTrue(profile.setPIN("1234"))
        XCTAssertEqual(slot.profileAccess(in: [profile]), .locked)
        XCTAssertEqual(slot.profileAccess(in: [profile], unlockedProfileIDs: [profile.id]), .ready(profile))
    }
}
