import XCTest
@testable import OortLibrary

final class ControllerSeatTests: XCTestCase {
    private let alex = LocalProfile(name: "Alex", look: .init(.init()))
    private let camille = LocalProfile(name: "Camille", look: .init(.init()))
    private let sam = LocalProfile(name: "Sam", look: .init(.init()))
    private let pro = ConnectedPlayerController(id: "pro", stableID: "hid:pro", modelKey: "pro")
    private let xbox = ConnectedPlayerController(id: "xbox", stableID: "hid:xbox", modelKey: "xbox")
    private let third = ConnectedPlayerController(id: "third", stableID: "hid:third", modelKey: "xbox")

    /// « 1 Alex », « 2 guest » or « – nobody » for each controller, in order.
    private func seats(_ connected: [ConnectedPlayerController], _ plan: PlayerPlan?, keyboard: Bool = false) -> [String] {
        ControllerSeat.all(connected, plan: plan, profiles: [alex, camille, sam], active: alex,
                           keyboardOwnsPlayerOne: keyboard).map { seat in
            let name = switch seat.holder {
            case .profile(let profile): profile.name
            case .guest: "guest"
            case .nobody: "nobody"
            }
            return "\(seat.id) \(seat.number.map(String.init) ?? "–") \(name)"
        }
    }

    private func taking(_ pad: ConnectedPlayerController, by profile: LocalProfile?, place: Int? = nil,
                        among connected: [ConnectedPlayerController], _ plan: PlayerPlan?, keyboard: Bool = false) -> PlayerPlan? {
        PlayerPlan.taking(pad, by: profile?.id, place: place, among: connected, in: plan, active: alex.id,
                          keyboardOwnsPlayerOne: keyboard)
    }

    func testWithoutAPlanTheFirstControllerIsWhoUsesOortAndTheOthersAreGuests() {
        XCTAssertEqual(seats([], nil), [])
        XCTAssertEqual(seats([pro, xbox], nil), ["pro 1 Alex", "xbox 2 guest"])
        XCTAssertEqual(seats([pro, xbox], nil, keyboard: true), ["pro 2 guest", "xbox 3 guest"])
    }

    func testTakingAnotherControllerKeepsTheNumberAndLeavesTheOldOneToNobody() throws {
        let both = [pro, xbox]
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: both, nil))
        XCTAssertEqual(seats(both, plan), ["xbox 1 Alex", "pro – nobody"])
        XCTAssertEqual(ControllerPlayerNumbers.assign(both, plan: plan), ["xbox": 1], "The lights and the launch read this")
        XCTAssertNil(taking(xbox, by: alex, among: both, plan), "The same answer saves nothing")
        // The other one falls asleep: the one that was put down plays for Alex, with no question about it.
        XCTAssertEqual(seats([pro], plan), ["pro 1 Alex"])
        XCTAssertEqual(seats([pro, third], plan), ["pro 1 Alex", "third 2 guest"])
        // And back again.
        XCTAssertEqual(seats(both, taking(pro, by: alex, among: both, plan)), ["pro 1 Alex", "xbox – nobody"])
    }

    func testAnotherPlayerTakesTheControllerThatWasNobodys() throws {
        let all = [pro, xbox, third]
        let two = try XCTUnwrap(taking(third, by: camille, place: 2, among: [pro, third], nil))
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: all, two))
        XCTAssertEqual(seats(all, plan), ["xbox 1 Alex", "third 2 Camille", "pro – nobody"])
        XCTAssertEqual(PlayerPlan.number(of: sam.id, taking: pro, among: all, in: plan, active: alex.id), 3)
        XCTAssertEqual(seats(all, taking(pro, by: sam, among: all, plan)), ["xbox 1 Alex", "third 2 Camille", "pro 3 Sam"])
        XCTAssertEqual(seats(all, taking(pro, by: nil, among: all, plan)), ["xbox 1 Alex", "third 2 Camille", "pro 3 guest"])
        // Camille prefers it: she stays player 2.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: pro, among: all, in: plan, active: alex.id), 2)
        XCTAssertEqual(seats(all, taking(pro, by: camille, among: all, plan)), ["xbox 1 Alex", "pro 2 Camille", "third – nobody"])
    }

    func testTakingSomebodysControllerEndsTheirPlace() throws {
        let both = [pro, xbox]
        let plan = try XCTUnwrap(taking(xbox, by: camille, among: both, nil))
        XCTAssertEqual(seats(both, plan), ["pro 1 Alex", "xbox 2 Camille"])
        let next = try XCTUnwrap(taking(xbox, by: alex, among: both, plan))
        XCTAssertEqual(seats(both, next), ["xbox 1 Alex", "pro – nobody"])
        XCTAssertEqual(seats([pro, xbox, third], next), ["xbox 1 Alex", "third 2 guest", "pro – nobody"],
                       "Nobody else carries Camille's name")
        // Player 2 takes player 1's only controller: somebody is still player 1, and it is who holds it.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: pro, among: both, in: plan, active: alex.id), 1)
        XCTAssertEqual(seats(both, taking(pro, by: camille, among: both, plan)), ["pro 1 Camille", "xbox – nobody"])
    }

    func testAnAnswerFollowsThePlaceTheQuestionShowed() throws {
        // Alex's controller fell asleep while the question was open.
        XCTAssertEqual(PlayerPlan.number(of: camille.id, taking: xbox, place: 2, among: [xbox], in: nil, active: alex.id), 2)
        XCTAssertEqual(seats([pro, xbox], taking(xbox, by: camille, place: 2, among: [xbox], nil)), ["pro 1 Alex", "xbox 2 Camille"])
        XCTAssertEqual(seats([xbox], taking(xbox, by: alex, place: 2, among: [xbox], nil)), ["xbox 1 Alex"])
    }

    func testAGuestAtPlaceOneIsWritten() throws {
        XCTAssertEqual(seats([pro, xbox], taking(pro, by: nil, among: [pro, xbox], nil)), ["pro 1 guest", "xbox 2 guest"])
        XCTAssertNil(taking(xbox, by: nil, among: [pro, xbox], nil))
    }

    func testWhoLeavesTheKeyboardForAControllerIsNotTwoPlayers() throws {
        let plan = try XCTUnwrap(taking(pro, by: alex, among: [pro], nil, keyboard: true))
        XCTAssertEqual(seats([pro], plan, keyboard: true), ["pro 2 Alex"])
        XCTAssertNil(PlayerPlan.profile(at: 1, in: plan, profiles: [alex], active: alex), "The keyboard is a guest's")
    }

    func testAControllerWithoutAnIdentityTakesThePlaceAndTheKnownOneComesBack() throws {
        let blank = ConnectedPlayerController(id: "blank", modelKey: "same")
        let plan = try XCTUnwrap(taking(blank, by: alex, among: [pro, blank], nil))
        XCTAssertEqual(seats([pro, blank], plan), ["blank 1 Alex", "pro – nobody"])
        XCTAssertEqual(seats([pro], plan), ["pro 1 Alex"])
    }

    func testEightPlayersAndAProfileThatIsGone() throws {
        let pads = (1...9).map { ConnectedPlayerController(id: "\($0)", stableID: "hid:\($0)") }
        XCTAssertEqual(seats(pads, nil).suffix(2), ["8 8 guest", "9 – nobody"])
        XCTAssertNil(taking(pads[8], by: camille, among: pads, nil), "No ninth player")
        // Player 1 may take the ninth controller: theirs is then nobody's.
        let plan = try XCTUnwrap(taking(pads[8], by: alex, among: pads, nil))
        XCTAssertEqual(seats(pads, plan).first, "9 1 Alex")
        XCTAssertEqual(seats(pads, plan).last, "1 – nobody")
        let gone = LocalProfile(name: "Gone", look: .init(.init()))
        XCTAssertEqual(seats([pro, xbox], taking(xbox, by: gone, among: [pro, xbox], nil)), ["pro 1 Alex", "xbox 2 guest"])
    }

    func testAllControllersOnPlayerOneKeepsThePlayers() throws {
        XCTAssertNil(PlayerPlan.everyControllerIsPlayerOne(false, in: nil), "Off at the start: nothing to save")
        let first = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: nil))
        XCTAssertEqual(seats([pro, xbox], first), ["pro 1 Alex", "xbox 1 Alex"])

        let plan = try XCTUnwrap(taking(xbox, by: camille, among: [pro, xbox], nil))
        XCTAssertNil(PlayerPlan.everyControllerIsPlayerOne(false, in: plan), "An old order of controllers is not rewritten")
        let on = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: plan))
        XCTAssertTrue(on.everyControllerIsPlayerOne)
        XCTAssertEqual(on.slots, plan.slots)
        XCTAssertEqual(seats([pro, xbox], on), ["pro 1 Alex", "xbox 1 Alex"])
        let off = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(false, in: on))
        XCTAssertEqual(seats([pro, xbox], off), ["pro 1 Alex", "xbox 2 Camille"])
    }

    func testWhatWasPutDownIsSavedAndAnOldPlanStaysAsItWas() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString)/players.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) } // ignored: a test's own folder
        let plan = try XCTUnwrap(taking(xbox, by: alex, among: [pro, xbox], nil))
        try PlayerPlanStore(url: url).save(plan)
        XCTAssertEqual(try PlayerPlanStore(url: url).load(), plan)
        XCTAssertEqual(try JSONDecoder().decode(PlayerPlan.self, from: JSONEncoder().encode(plan)), plan, "In the settings too")
        let back = try XCTUnwrap(taking(pro, by: camille, among: [pro, xbox], plan))
        try PlayerPlanStore(url: url).save(back)
        XCTAssertEqual(try PlayerPlanStore(url: url).load(), back)
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains("setAside"))
    }
}
