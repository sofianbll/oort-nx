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

    func testAloneNothingIsAskedAndTheSecondControllerIsAskedAbout() {
        XCTAssertEqual(welcome("a", among: [pads[0]]), .nothing)
        // Even known by somebody: alone, nobody has to be told apart.
        XCTAssertEqual(welcome("a", among: [pads[0]], knowing: [camille]), .nothing)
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

    func testAnAnswerWithoutPlayerOneNeverTakesAnotherPlayersPlace() throws {
        // Players 2 and 3 without player 1: a game would number them from 1, the plan still keeps 2 and 3.
        let two = Array(pads.suffix(2))
        let mine = try plan([1: slot(alex, "hid:a"), 2: slot(camille, "hid:b"), 3: slot(nil, "hid:c")])
        XCTAssertEqual(welcome("b", among: two, plan: mine), .nothing)
        XCTAssertEqual(welcome("c", among: two, plan: mine), .ask(nil))
        XCTAssertEqual(PlayerPlan.seated(beside: "c", among: two, plan: mine, keyboardOwnsPlayerOne: false, active: alex.id),
                       [camille.id: 2])
    }

    func testOnlyOneFreeUnlockedPlayerWhoKnowsItGetsItBack() throws {
        let two = Array(pads.prefix(2))
        XCTAssertEqual(welcome("b", among: two, knowing: [camille]), .returns(camille.id))
        XCTAssertEqual(welcome("b", among: two, knowing: [camille, sam]), .ask(camille.id))
        // Alex already plays with the first controller.
        XCTAssertEqual(welcome("b", among: two, knowing: [alex]), .ask(nil))
        XCTAssertEqual(welcome("b", among: two, knowing: [alex, sam]), .ask(sam.id))
        var locked = camille
        XCTAssertTrue(locked.setPIN("2468"))
        XCTAssertEqual(welcome("b", among: two, knowing: [locked]), .ask(locked.id))
    }

    func testTheOthersPlayersAreTakenWithTheirNumbers() throws {
        let mine = try plan([3: slot(sam, "hid:c")])
        XCTAssertEqual(PlayerPlan.seated(beside: "b", among: pads, plan: mine, keyboardOwnsPlayerOne: false, active: alex.id),
                       [alex.id: 1, sam.id: 3])
        // Sam's controller left: his place holds nobody.
        XCTAssertEqual(PlayerPlan.seated(beside: "b", among: Array(pads.prefix(2)), plan: mine, keyboardOwnsPlayerOne: false,
                                         active: alex.id), [alex.id: 1])
        XCTAssertEqual(PlayerPlan.seated(beside: "a", among: [pads[0]], plan: nil, keyboardOwnsPlayerOne: true, active: alex.id),
                       [alex.id: 1])
    }

    func testAnAnswerKeepsEveryNumberAndMovesThePlayerAndTheController() throws {
        let first = try XCTUnwrap(PlayerPlan.giving(pads[1], to: camille.id, at: 2, in: nil))
        XCTAssertEqual(first.mode, .inOrder)
        XCTAssertEqual(first.slots.keys.sorted(), [2])
        XCTAssertEqual(first.slot(2)?.profileID, camille.id)
        XCTAssertEqual(first.slot(2)?.controller?.stableID, "hid:b")
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: first), ["a": 1, "b": 2, "c": 3])
        XCTAssertNil(try PlayerPlan.giving(pads[1], to: camille.id, at: 2, in: first), "The same answer saves nothing")

        // Camille takes another controller: she leaves her old place, whose controller stays there.
        let moved = try XCTUnwrap(PlayerPlan.giving(pads[2], to: camille.id, at: 3, in: first))
        XCTAssertNil(moved.slot(2)?.profileID)
        XCTAssertEqual(moved.slot(2)?.controller, first.slot(2)?.controller)
        XCTAssertEqual(moved.slot(3)?.profileID, camille.id)
        XCTAssertEqual(ControllerPlayerNumbers.assign(pads, plan: moved), ["a": 1, "b": 2, "c": 3])
    }

    func testAControllerWithoutAnIdentityGivesThePlaceOnly() throws {
        let twin = ConnectedPlayerController(id: "x", modelKey: "same")
        let given = try XCTUnwrap(PlayerPlan.giving(twin, to: sam.id, at: 2, in: nil))
        XCTAssertEqual(given.slot(2), PlayerSlot(profileID: sam.id))
        // An empty identity is no identity.
        let blank = ConnectedPlayerController(id: "y", stableID: "", modelKey: "same")
        XCTAssertEqual(try PlayerPlan.giving(blank, to: sam.id, at: 2, in: nil)?.slot(2), PlayerSlot(profileID: sam.id))
    }

    func testAGuestIsNeverTiedToAController() throws {
        XCTAssertNil(try PlayerPlan.giving(pads[1], to: nil, at: 2, in: nil))
        XCTAssertNil(try PlayerPlan.giving(pads[1], to: nil, at: 2, in: try plan([1: slot(alex, "hid:a")])))
        // The place named somebody else: the guest takes it, without the controller.
        let next = try PlayerPlan.giving(pads[1], to: nil, at: 2, in: try plan([1: slot(alex, "hid:a"), 2: slot(sam, "hid:z")]))
        XCTAssertEqual(next?.slot(2), PlayerSlot())
        XCTAssertEqual(next?.slot(1)?.profileID, alex.id)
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
