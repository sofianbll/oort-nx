import Combine
import XCTest
import OortLibrary
@testable import OortMac

/// "Who plays…?" before a game: Play sends what the card shows. `PlayersLaunchTests` then follows the engine's own rule.
/// Invented people and controllers.
@MainActor final class PlayersBeforePlayModelTests: XCTestCase {
    private let alex = LocalProfile(name: "Alex", look: .init(.init()))
    private let camille = LocalProfile(name: "Camille", look: .init(.init()))

    /// The game tells the first three apart, not the last two.
    private let nano = pad("nano"), second = pad("second"), third = pad("third"), xbox = pad("xbox"), dualSense = pad("dualsense")

    private static func pad(_ id: String) -> ConnectedController {
        .init(id: id, name: id, kind: .xbox, modelKey: id, identity: .hardware(id), status: .init())
    }

    /// The saved plan, and the controllers a scan has found recognizable.
    private var saved: PlayerPlan?
    private var known: Set<String> = ["nano", "second", "third"]
    private var answers: [PlayersBeforePlayModel.Answer] = []

    private func card(_ pads: [ConnectedController], recognized: (([ConnectedController]) -> Set<String>)? = nil) -> PlayersBeforePlayModel {
        PlayersBeforePlayModel(
            gameName: "Solar Garden", plan: saved, keyboardOwnsPlayerOne: false, profiles: [alex, camille], active: alex, pads: pads,
            recognized: recognized ?? { self.known.intersection($0.map(\.id)) }, answer: { self.answers.append($0) })
    }

    /// Alex is 1, Camille 2, and the third controller has place 5.
    private func friends() throws -> PlayerPlan {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: alex.id, controller: .init(stableID: nano.stableID)), at: 1)
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: second.stableID)), at: 2)
        try plan.set(.init(controller: .init(stableID: third.stableID)), at: 5)
        return plan
    }

    private func trade(_ card: PlayersBeforePlayModel, _ one: ConnectedController, _ other: ConnectedController) {
        card.perform(.line(one.id))
        card.perform(.line(other.id))
    }

    private func shown(_ card: PlayersBeforePlayModel) -> [String] {
        card.lines.map { line in
            "\(line.number.map(String.init) ?? "–") \(line.number == nil ? "?" : line.profile?.name ?? "Guest") \(line.id)"
        }
    }

    /// Plays, and reads the person and the controller of each place sent to the game.
    private func sent(_ card: PlayersBeforePlayModel) -> [Int: String]? {
        answers = []
        card.handle(.menu)
        guard case .play(let plan, _)? = answers.first, answers.count == 1 else { XCTFail("Play must answer once"); return nil }
        return plan?.slots.mapValues { slot in
            "\([alex, camille].first { $0.id == slot.profileID }?.name ?? "–") \(slot.controller?.stableID ?? "–")"
        }
    }

    func testATradeIsForThisGameAndTheNextCardStartsFromTheSavedPlan() {
        let evening = card([nano, xbox])
        trade(evening, nano, xbox)
        XCTAssertEqual(shown(evening), ["1 Guest xbox", "2 Alex nano"])
        XCTAssertEqual(sent(evening), [1: "– –", 2: "Alex nano"])
        XCTAssertEqual(shown(card([nano, xbox])), ["1 Alex nano", "2 Guest xbox"])
    }

    func testTwoTradesThatCancelOutSendWhatNoTradeSends() {
        let back = card([nano, second])
        trade(back, nano, second)
        trade(back, nano, second)
        XCTAssertEqual(shown(back), ["1 Alex nano", "2 Guest second"])
        XCTAssertEqual(sent(back), [1: "– nano", 2: "– second"], "Player 1 gets no name the game would not have had")
        XCTAssertEqual(sent(card([nano, second])), [1: "– nano", 2: "– second"])
    }

    func testTheControllerLeftAloneByATradeIsPlayerOne() {
        let model = card([nano, second])
        trade(model, nano, second)
        model.update([nano])
        XCTAssertEqual(shown(model), ["1 Alex nano"], "Nobody holds player 1 once the other controller has left")
        XCTAssertEqual(sent(model), [1: "– nano"])
    }

    /// The saved plan keeps places 2 and 3, and player 1's controller is off: as at launch, both take the first places
    /// and leave their names, until that controller is back.
    func testWithoutPlayerOneTheOthersTakeTheFirstPlacesWithoutTheirNames() throws {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: second.stableID)), at: 2)
        try plan.set(.init(controller: .init(stableID: third.stableID)), at: 3)
        saved = plan
        XCTAssertEqual(shown(card([second, third])), ["1 Alex second", "2 Guest third"], "Camille's name is not for the third controller")
        XCTAssertEqual(sent(card([second, third])), [1: "– second", 2: "– third"])

        try plan.set(.init(profileID: alex.id, controller: .init(stableID: nano.stableID)), at: 1)
        saved = plan
        XCTAssertEqual(sent(card([second, third])), [1: "Alex second", 2: "– third"])
        let model = card([second, third])
        model.update([second, third, nano])
        XCTAssertEqual(shown(model), ["1 Alex nano", "2 Camille second", "3 Guest third"])
        XCTAssertEqual(sent(model), [1: "Alex nano", 2: "Camille second", 3: "– third"])
    }

    /// A third controller joins and the scan starts again: Play before it ends sends the places on screen, not the ones
    /// the scan has just found.
    func testPlaySendsTheOrderOnScreenWhenTheScanEndsBehindIt() throws {
        saved = try friends()
        let all = known
        for (scanned, lines, places) in [
            ([], ["– ? second", "– ? nano", "– ? third"], [1: "Alex –", 2: "Camille –", 5: "– –"]),
            (["nano", "second"], ["1 Alex nano", "2 Camille second", "3 Guest third"], [1: "Alex nano", 2: "Camille second", 5: "– –"]),
        ] as [(Set<String>, [String], [Int: String])] {
            known = all
            let model = card([second, nano])
            XCTAssertEqual(shown(model), ["1 Alex nano", "2 Camille second"])
            known = scanned
            model.update([second, nano, third])
            XCTAssertEqual(shown(model), lines)
            known = all
            XCTAssertEqual(sent(model), places)
        }
    }

    /// The scan the app runs when a controller comes or goes, held here until the test lets it end.
    @MainActor private final class HeldScan {
        private var end: CheckedContinuation<[String: String], Never>?
        func run() async -> [String: String] { await withCheckedContinuation { end = $0 } }
        func finish(_ pads: [ConnectedController]) async {
            while end == nil { await Task.yield() }
            end?.resume(returning: Dictionary(uniqueKeysWithValues: pads.map { ($0.stableID!, "hash of \($0.id)") }))
            end = nil
        }
    }

    func testTheCardFollowsTheScanAndTheControllersAlreadyThereKeepTheirPlaces() async throws {
        saved = try friends()
        let roster = CurrentValueSubject<[ConnectedController], Never>([second, nano])
        let scan = HeldScan()
        let cache = PlayerLaunchPadCache(scan: scan.run)
        cache.watch(roster)
        let model = card(roster.value, recognized: { cache.recognized($0) })
        var lights: [PlayerPlan?] = []
        model.follow(roster, scans: cache.scanned) { lights.append($0) }
        func shows(_ lines: [String]) async {
            for _ in 0..<1000 where shown(model) != lines { await Task.yield() }
            XCTAssertEqual(shown(model), lines)
        }
        await shows(["– ? second", "– ? nano"])
        await scan.finish([second, nano])
        await shows(["1 Alex nano", "2 Camille second"])

        roster.send([second, nano, third])
        XCTAssertEqual(shown(model), ["1 Alex nano", "2 Camille second", "3 Guest third"], "Only the new one waits for the scan")
        await scan.finish([second, nano, third])
        await shows(["1 Alex nano", "2 Camille second", "5 Guest third"])

        trade(model, nano, second)
        XCTAssertEqual(lights.count, 2, "The controllers' lights follow the trade")
        XCTAssertEqual(lights.last??.slot(1)?.controller?.stableID, second.stableID)
    }

    func testControllersTheGameSeatsItselfHaveNoNumberAndNoTrade() {
        XCTAssertEqual(shown(card([xbox, nano, dualSense])), ["2 Guest nano", "– ? xbox", "– ? dualsense"])
        let model = card([xbox, dualSense])
        XCTAssertEqual(shown(model), ["– ? xbox", "– ? dualsense"])
        model.perform(.change)
        XCTAssertNil(model.picked, "Nothing to move")
        model.perform(.line(xbox.id))
        XCTAssertNil(model.picked, "Nothing to move")
        XCTAssertNil(sent(model))
    }
}
