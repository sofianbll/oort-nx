import XCTest
@testable import OortLibrary

final class ControllerWelcomeTests: XCTestCase {
    private let alex = LocalProfile(name: "Alex", look: .init(.init()))
    private let camille = LocalProfile(name: "Camille", look: .init(.init()))
    private let sam = LocalProfile(name: "Sam", look: .init(.init()))
    private let pads = ["a", "b", "c"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)", modelKey: "pad") }

    private func welcome(_ id: String, among connected: [ConnectedPlayerController], plan: PlayerPlan? = nil,
                         keyboard: Bool = false, knowing: [LocalProfile] = []) -> ControllerWelcome {
        .of(id, among: connected, plan: plan, keyboardOwnsPlayerOne: keyboard, profiles: [alex, camille, sam],
            knowing: knowing, active: alex.id)
    }

    private func plan(_ slots: [Int: PlayerSlot], mode: PlayerControllerMode = .inOrder) throws -> PlayerPlan {
        var plan = PlayerPlan(mode: mode)
        for (number, slot) in slots { try plan.set(slot, at: number) }
        return plan
    }

    private func slot(_ profile: LocalProfile?, _ key: String?) -> PlayerSlot {
        .init(profileID: profile?.id, controller: key.map { .init(stableID: $0, modelKey: "pad") })
    }

    private func taking(_ pad: ConnectedPlayerController, by profile: LocalProfile?, among connected: [ConnectedPlayerController],
                        _ plan: PlayerPlan?, keyboard: Bool = false) -> PlayerPlan? {
        .taking(pad, by: profile?.id, among: connected, in: plan, active: alex.id, keyboardOwnsPlayerOne: keyboard)
    }

    /// « a Alex », or « a – » for a controller that is nobody's.
    private func seats(_ connected: [ConnectedPlayerController], _ plan: PlayerPlan?, keyboard: Bool = false) -> [String] {
        ControllerSeat.all(connected, plan: plan, profiles: [alex, camille, sam], active: alex, keyboardOwnsPlayerOne: keyboard).map { seat in
            let name = switch seat.holder {
            case .profile(let profile): profile.name
            case .guest: "guest"
            case .nobody: "nobody"
            }
            return "\(seat.id) \(seat.number.map(String.init) ?? "–") \(name)"
        }
    }

    func testAloneNothingIsAskedAndTheSecondControllerIsAskedAbout() throws {
        XCTAssertEqual(welcome("a", among: [pads[0]]), .nothing)
        // Even known by somebody: alone, nobody has to be told apart, and who uses Oort is player 1.
        XCTAssertEqual(welcome("a", among: [pads[0]], knowing: [camille]), .nothing)
        XCTAssertEqual(seats([pads[0]], try plan([2: slot(camille, "hid:a")])), ["a 1 Alex"])
        XCTAssertEqual(welcome("b", among: Array(pads.prefix(2))), .ask(nil))
        // Player 1 is who uses Oort until the plan says otherwise.
        XCTAssertEqual(welcome("a", among: Array(pads.prefix(2))), .nothing)
    }

    func testAKeyboardOnItsOwnMakesTheFirstControllerPlayerTwo() {
        XCTAssertEqual(welcome("a", among: Array(pads.prefix(2)), keyboard: true), .ask(nil))
    }

    func testMergedControllersAreNeverAskedAbout() throws {
        XCTAssertEqual(welcome("b", among: pads, plan: try plan([1: slot(alex, nil)], mode: .merge)), .nothing)
    }

    func testAControllerThePlanAlreadyGivesToAPlayerIsNotAskedAbout() throws {
        XCTAssertEqual(welcome("b", among: pads, plan: try plan([2: slot(camille, "hid:b")])), .nothing)
        // The place of a player whose own controller is away does not say who holds this one.
        XCTAssertEqual(welcome("b", among: Array(pads.prefix(2)), plan: try plan([2: slot(camille, "hid:z")])), .ask(nil))
        // A place joined in Players without a name still has nobody.
        XCTAssertEqual(welcome("b", among: pads, plan: try plan([2: slot(nil, "hid:b")])), .ask(nil))
        // Its profile was deleted since.
        let gone = LocalProfile(name: "Gone", look: .init(.init()))
        XCTAssertEqual(welcome("b", among: pads, plan: try plan([2: slot(gone, "hid:b")])), .ask(nil))
    }

    func testOnlyOneFreeUnlockedPlayerWhoKnowsItGetsItBack() throws {
        let two = Array(pads.prefix(2))
        XCTAssertEqual(welcome("b", among: two, knowing: [camille]), .returns(camille.id))
        XCTAssertEqual(welcome("b", among: two, knowing: [camille, sam]), .ask(camille.id))
        // Alex already plays with the first controller: Oort asks, and offers Alex.
        XCTAssertEqual(welcome("b", among: two, knowing: [alex]), .ask(alex.id))
        XCTAssertEqual(welcome("b", among: two, knowing: [alex, sam]), .ask(sam.id))
        var locked = camille
        XCTAssertTrue(locked.setPIN("2468"))
        XCTAssertEqual(welcome("b", among: two, knowing: [locked]), .ask(locked.id))
        // Alex plays on the keyboard.
        XCTAssertEqual(welcome("b", among: two, keyboard: true, knowing: [alex]), .ask(alex.id))
        // Camille plays with the third one, before player 1's is on.
        let mine = try plan([1: slot(alex, "hid:a"), 2: slot(camille, "hid:c")])
        XCTAssertEqual(welcome("b", among: Array(pads.suffix(2)), plan: mine, knowing: [camille]), .ask(camille.id))
    }

    func testAControllerThatIsNobodysIsAskedAboutWhenItIsBack() throws {
        let two = Array(pads.prefix(2))
        let swapped = try XCTUnwrap(taking(pads[1], by: alex, among: two, nil))
        XCTAssertEqual(seats(two, swapped), ["b 1 Alex", "a – nobody"])
        XCTAssertEqual(welcome("a", among: [pads[1], pads[0]], plan: swapped, knowing: [alex]), .ask(alex.id))
        // Somebody else took it since, who does not play: theirs again, without a question.
        XCTAssertEqual(welcome("a", among: [pads[1], pads[0]], plan: swapped, knowing: [camille]), .returns(camille.id))
        // Alone with another player's, it plays for Alex and nothing is asked, even behind a code.
        let mine = try XCTUnwrap(taking(pads[2], by: camille, among: pads, swapped))
        XCTAssertEqual(welcome("a", among: [pads[2], pads[0]], plan: mine, knowing: [alex]), .nothing)
    }

    func testAPlayerGoesOnWithTheControllerInTheirHandsUntilTheAnswer() throws {
        let two = Array(pads.prefix(2))
        for (player, plan) in [(alex, nil), (camille, try plan([1: slot(alex, "hid:c"), 2: slot(camille, "hid:a")]))] {
            let all = plan == nil ? two : [pads[2]] + two
            let swapped = try XCTUnwrap(taking(pads[1], by: player, among: all, plan))
            let number = plan == nil ? 1 : 2
            // The next day they play with a, then b lights up. The plan alone would give them b.
            XCTAssertTrue(seats(all, swapped).contains("b \(number) \(player.name)"))
            let kept = try XCTUnwrap(PlayerPlan.goingOn(beside: "b", among: all, in: swapped, active: alex.id))
            XCTAssertTrue(seats(all, kept).contains("a \(number) \(player.name)"))
            XCTAssertEqual(seats(all, kept).last, "b – nobody")
            XCTAssertEqual(welcome("b", among: all, plan: kept, knowing: [player]), .ask(player.id))
            XCTAssertNil(PlayerPlan.goingOn(beside: "b", among: all, in: kept, active: alex.id), "Once is enough")
        }
        XCTAssertNil(PlayerPlan.goingOn(beside: "b", among: two, in: nil, active: alex.id))
        XCTAssertNil(PlayerPlan.goingOn(beside: "b", among: two, in: try plan([2: slot(camille, "hid:b")]), active: alex.id))
    }

    func testAQuestionKeepsItsNumberUnlessThatPlacesOwnControllerIsBack() throws {
        let mine = try plan([2: slot(camille, "hid:c")])
        XCTAssertEqual(PlayerPlan.place(from: 2, for: "b", among: [pads[1]], in: nil), 2, "Player 1's controller is asleep")
        XCTAssertEqual(PlayerPlan.place(from: 2, for: "b", among: Array(pads.prefix(2)), in: mine), 2)
        XCTAssertEqual(PlayerPlan.place(from: 2, for: "b", among: pads, in: mine), 3)
        // Camille's other controller holds her place as well.
        let first = ConnectedPlayerController(id: "z", stableID: "hid:z", modelKey: "pad")
        let swapped = try XCTUnwrap(taking(pads[0], by: camille, among: [first, pads[2], pads[0]],
                                           try plan([1: slot(alex, "hid:z"), 2: slot(camille, "hid:c")])))
        XCTAssertEqual(PlayerPlan.place(from: 2, for: "b", among: [pads[1], pads[2]], in: swapped), 3)
    }

    /// Every answer, one after the other, whatever the controllers are: nobody shares a number.
    func testNoNumberIsGivenTwice() throws {
        let people = [alex, camille, sam] + (4...8).map { LocalProfile(name: "\($0)", look: .init(.init())) }
        let eight = (1...8).map { ConnectedPlayerController(id: "\($0)", stableID: "hid:\($0)", modelKey: "pad") }
        // Two of the same model that macOS cannot tell apart, beside one that it can.
        let twins = [pads[0]] + ["x", "y"].map { ConnectedPlayerController(id: $0, stableID: $0 == "x" ? nil : "", modelKey: "pad") }
        for (connected, keyboard) in [(eight, false), (eight, true), (twins, false), (twins, true)] {
            var plan: PlayerPlan?
            for step in 0..<64 {
                let pad = connected[step * 5 % connected.count], person = step % 9 == 8 ? nil : people[step * 3 % 8]
                let shown = PlayerPlan.number(of: person?.id, taking: pad, among: connected, in: plan, active: alex.id,
                                              keyboardOwnsPlayerOne: keyboard)
                plan = taking(pad, by: person, among: connected, plan, keyboard: keyboard) ?? plan
                let numbers = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboard)
                XCTAssertEqual(Set(numbers.values).count, numbers.count, "Step \(step): \(numbers)")
                // Twins are told apart by nothing: the game, like Oort, seats them in the order they connected.
                if person != nil, connected.count == 8 {
                    XCTAssertEqual(numbers[pad.id], shown, "Step \(step): the number under the name is the one they get")
                }
                XCTAssertFalse(keyboard && numbers.values.contains(1), "The keyboard is player 1")
                let players = (plan ?? PlayerPlan()).slots.values.compactMap(\.profileID)
                XCTAssertEqual(Set(players).count, players.count, "Step \(step): nobody plays twice")
            }
        }
    }

    func testTheKeyboardOnItsOwnChangesPlayer() throws {
        let two = Array(pads.prefix(2))
        XCTAssertNil(PlayerPlan.takingKeyboard(by: alex.id, among: two, in: nil, active: alex.id), "Alex plays on it already")
        let mine = try XCTUnwrap(taking(pads[1], by: camille, among: two, nil, keyboard: true))
        XCTAssertEqual(seats(two, mine, keyboard: true), ["a 2 guest", "b 3 Camille"])
        // Camille leaves her controller for the keyboard: it is nobody's, and is asked about when it is back.
        let next = try XCTUnwrap(PlayerPlan.takingKeyboard(by: camille.id, among: two, in: mine, active: alex.id))
        XCTAssertEqual(PlayerPlan.profile(at: 1, in: next, profiles: [alex, camille], active: alex), camille)
        XCTAssertEqual(seats(two, next, keyboard: true), ["a 2 guest", "b – nobody"])
        XCTAssertEqual(welcome("b", among: two, plan: next, keyboard: true, knowing: [camille]), .ask(camille.id))
        // And takes it back: the keyboard is a guest's.
        let back = try XCTUnwrap(taking(pads[1], by: camille, among: two, next, keyboard: true))
        XCTAssertEqual(seats(two, back, keyboard: true), ["a 2 guest", "b 3 Camille"])
        XCTAssertNil(PlayerPlan.profile(at: 1, in: back, profiles: [alex, camille], active: alex))
        let guest = try XCTUnwrap(PlayerPlan.takingKeyboard(by: nil, among: two, in: nil, active: alex.id))
        XCTAssertNil(PlayerPlan.profile(at: 1, in: guest, profiles: [alex], active: alex))
        XCTAssertNil(PlayerPlan.takingKeyboard(by: nil, among: two, in: guest, active: alex.id))
    }

    func testTheSettingDefaultsToSeveralControllersAndIsKeptAndReset() throws {
        for json in ["{}", #"{"askWhoIsPlaying":"unknown"}"#] {
            XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8)).askWhoIsPlaying, .severalControllers)
        }
        var settings = AppSettings()
        settings.askWhoIsPlaying = .never
        let saved = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(saved.askWhoIsPlaying, .never)
        XCTAssertEqual(SettingsReset.resetShared(.controllers, in: settings).askWhoIsPlaying, .severalControllers)
        XCTAssertEqual(AskWhoIsPlaying.never.stepped(1), .severalControllers)
        XCTAssertEqual(AskWhoIsPlaying.never.stepped(2), .never)
    }
}
