import Combine
import XCTest
import OortLibrary
@testable import OortMac

/// "Who plays…?" before a game: Play sends the players the card shows. `PlayersLaunchTests` then follows the engine's own
/// rule. Invented people and controllers.
@MainActor final class PlayersBeforePlayModelTests: XCTestCase {
    private let alex = LocalProfile(name: "Alex", look: .init(.init()))
    private let camille = LocalProfile(name: "Camille", look: .init(.init()))
    private let pro = pad("pro"), xbox = pad("xbox"), third = pad("third")

    private static func pad(_ id: String) -> ConnectedController {
        .init(id: id, name: id, kind: .xbox, modelKey: id, identity: .hardware(id), status: .init())
    }

    private var answers: [PlayersBeforePlayModel.Answer] = []

    private func card(_ pads: [ConnectedController], plan: PlayerPlan? = nil, active: LocalProfile?? = .none,
                      keyboardOwn: Bool = false) -> PlayersBeforePlayModel {
        answers = []
        return PlayersBeforePlayModel(
            gameName: "Solar Garden", plan: plan, keyboardOwnsPlayerOne: keyboardOwn, profiles: [alex, camille],
            active: active ?? alex, pads: pads, answer: { self.answers.append($0) })
    }

    /// Alex is 1 with the Pro Controller, Camille 2 with the Xbox one.
    private func friends() throws -> PlayerPlan {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: alex.id, controller: .init(stableID: pro.stableID)), at: 1)
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: xbox.stableID)), at: 2)
        return plan
    }

    private func shown(_ card: PlayersBeforePlayModel) -> [String] {
        card.lines.map { "\($0.number) \($0.profile?.name ?? "Guest") \($0.id)" }
    }

    /// Plays, and reads the name the game gets for each number.
    private func sent(_ card: PlayersBeforePlayModel) -> [Int: String]? {
        answers = []
        card.handle(.confirm)
        guard case .play(let plan, let lines)? = answers.first, answers.count == 1 else { XCTFail("Play must answer once"); return nil }
        XCTAssertEqual(lines, card.lines)
        XCTAssertEqual(plan.mode, .pressToJoin)
        XCTAssertTrue(plan.slots.values.allSatisfy { $0.controller == nil }, "A place kept for a controller would beat the first press")
        return plan.slots.compactMapValues { slot in [alex, camille].first { $0.id == slot.profileID }?.name }
    }

    func testTheGameGetsTheSamePlayersInTheSameOrderAsTheCard() throws {
        let model = card([xbox, pro], plan: try friends())
        XCTAssertEqual(shown(model), ["1 Alex pro", "2 Camille xbox"], "By number, not as they connected")
        XCTAssertEqual(sent(model), [1: "Alex", 2: "Camille"])

        // Nothing saved yet: who uses Oort is player 1, on the card and in the game.
        let first = card([pro, xbox])
        XCTAssertEqual(shown(first), ["1 Alex pro", "2 Guest xbox"])
        XCTAssertEqual(sent(first), [1: "Alex"])
    }

    private let english = AppLocale(language: .english, region: "US"), french = AppLocale(language: .french, region: "FR")

    func testPlayerOneIsToldToPressFirst() throws {
        let model = card([xbox, pro], plan: try friends())
        XCTAssertEqual(model.guidance(in: french), "Alex, appuie en premier dans le jeu : tu seras joueur 1.")
        XCTAssertEqual(model.guidance(in: english), "Alex, press a button first in the game to be player 1.")
    }

    func testNobodyIsToldToPressFirstWhenTheKeyboardIsPlayerOne() throws {
        let model = card([xbox, pro], plan: try friends(), keyboardOwn: true)
        XCTAssertEqual(shown(model).first, "2 Camille xbox")
        XCTAssertNil(model.guidance(in: english), "Camille would not be player 1")
    }

    func testTheKeyboardOnItsOwnKeepsItsPlayersName() {
        let model = card([pro, xbox], keyboardOwn: true)
        XCTAssertEqual(model.lines.map(\.number), [2, 3])
        XCTAssertEqual(sent(model), [1: "Alex"])
    }

    func testAGuestWhoIsPlayerOneIsToldToPressFirstWithoutAName() throws {
        var plan = try friends()
        try plan.set(.init(controller: .init(stableID: pro.stableID)), at: 1)
        let model = card([xbox, pro], plan: plan)
        XCTAssertEqual(shown(model), ["1 Guest pro", "2 Camille xbox"])
        XCTAssertEqual(model.guidance(in: french), "Appuie en premier dans le jeu : tu seras joueur 1.")
        XCTAssertEqual(model.guidance(in: english), "Press a button first in the game to be player 1.")
    }

    func testAControllerThatLeavesIsRemovedAndPlayStillWorks() throws {
        let roster = CurrentValueSubject<[ConnectedController], Never>([pro, xbox, third])
        let model = card(roster.value, plan: try friends())
        model.follow(roster)
        XCTAssertEqual(shown(model), ["1 Alex pro", "2 Camille xbox", "3 Guest third"])
        roster.send([pro, xbox])
        XCTAssertEqual(shown(model), ["1 Alex pro", "2 Camille xbox"])
        roster.send([pro])
        XCTAssertEqual(shown(model), ["1 Alex pro"])
        roster.send([])
        XCTAssertNil(model.guidance(in: english), "Nobody is left to press")
        roster.send([pro])
        XCTAssertEqual(sent(model), [1: "Alex"])
    }

    func testAControllerSomebodyPutDownHasNoLine() throws {
        // Alex plays with the Pro Controller, then takes the third one.
        let pads = [pro, xbox, third].map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        let plan = PlayerPlan.taking(pads[2], by: alex.id, among: pads, in: try friends(), active: alex.id)
        XCTAssertEqual(shown(card([pro, xbox, third], plan: plan)), ["1 Alex third", "2 Camille xbox"])
    }

    func testNobodyIsToldToPressFirstInAGameThatDoesNotWaitForIt() {
        let model = PlayersBeforePlayModel(gameName: "Solar Garden", plan: nil, keyboardOwnsPlayerOne: false, profiles: [alex],
                                           active: alex, waitsForPress: false, pads: [pro, xbox], answer: { _ in })
        XCTAssertEqual(shown(model), ["1 Alex pro", "2 Guest xbox"])
        XCTAssertNil(model.guidance(in: english))
    }

    func testBackAnswersOnceAndAStalePlayCannotLaunch() {
        let model = card([pro, xbox])
        model.handle(.cancel)
        model.handle(.confirm)
        XCTAssertEqual(answers, [.back])
    }

    func testTheOnlyPlayerLeftIsNotToldToPressFirst() throws {
        let model = card([pro, xbox], plan: try friends())
        XCTAssertNotNil(model.guidance(in: english))
        model.update([pro])
        XCTAssertEqual(shown(model), ["1 Alex pro"])
        XCTAssertNil(model.guidance(in: english), "Alone, Alex is player 1 without pressing first")
    }

    func testEightPlayersEachHaveTheirLine() {
        let model = card((1...9).map { Self.pad("pad-\($0)") })
        XCTAssertEqual(model.lines.map(\.number), Array(1...8), "A ninth controller has no number, so no line")
    }
}
