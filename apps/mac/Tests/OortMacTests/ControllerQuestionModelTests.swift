import XCTest
import OortLibrary
@testable import OortMac

/// The question from a controller that connects to the cards after the answer. Invented people and controllers.
@MainActor final class ControllerQuestionModelTests: XCTestCase {
    private var root: URL!
    private var profiles: LocalProfileStore!
    private var saved: PlayerPlan?
    private var asks = true
    private let model = ControllerQuestionModel()
    private let pro = pad("pro"), xbox = pad("xbox"), dual = pad("dual")

    private static func pad(_ id: String) -> ConnectedController {
        .init(id: id, name: id, kind: .xbox, modelKey: id, identity: .hardware(id), status: .init())
    }

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        profiles = LocalProfileStore(directory: root, settings: AppSettings(), name: "Alex")
        XCTAssertTrue(profiles.update(LocalProfile(name: "Camille", look: .init(.init()))))
        model.source = .init(read: { self.saved }, write: { self.saved = $0 }, unlock: { _, _, _ in false },
                             profiles: { self.profiles }, asks: { self.asks }, keyboardOwnsPlayerOne: { false })
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    private func names(_ pads: [ConnectedController]) -> [String] {
        PlayerCard.all(pads, plan: saved, profiles: profiles.profiles, active: profiles.active, keyboardOwnsPlayerOne: false)
            .map { "\($0.id) \($0.number.map(String.init) ?? "–") \($0.name(.init(language: .english, region: "US")))" }
    }

    private func connect(_ pads: [ConnectedController]) async -> Bool {
        model.update(pads)
        return await model.openNext(room: { true })
    }

    private func answer(_ choice: ControllerQuestionModel.Choice) async {
        model.choose(choice)
        for _ in 0..<200 where model.asked != nil || model.saving { await Task.yield() }
        XCTAssertNil(model.asked)
    }

    func testPlayerOnesControllerIsBackAndTheGuestKeepsTheirs() async {
        var asked = await connect([pro, xbox])
        XCTAssertTrue(asked)
        await answer(.guest)
        _ = await connect([xbox])
        asked = await connect([xbox, pro])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([xbox, pro]), ["pro 1 Alex", "xbox 2 Guest"])
    }

    func testWithoutTheQuestionAControllerDoesNotTakeThePlaceOfTheOneInHand() async {
        _ = await connect([pro, xbox])
        await answer(.profile(profiles.profiles[0].id))
        XCTAssertEqual(names([pro, xbox]), ["xbox 1 Alex", "pro – Nobody"])
        asks = false
        _ = await connect([pro])
        let asked = await connect([pro, xbox])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Alex", "xbox – Nobody"])
    }

    private var alex: ControllerQuestionModel.Choice { .profile(profiles.profiles[0].id) }
    private var camille: ControllerQuestionModel.Choice { .profile(profiles.profiles[1].id) }

    /// The names the game gets, with their place.
    private func sent(_ pads: [ConnectedController]) -> [String] {
        PlayerPlan.forGame(with: pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }, plan: saved,
                           profiles: profiles.profiles, active: profiles.active).slots.sorted { $0.key < $1.key }
            .compactMap { slot in profiles.profiles.first { $0.id == slot.value.profileID }.map { "\(slot.key) \($0.name)" } }
    }

    func testAGuestStaysAGuestWhenPlayerOnesControllerGoesOff() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        _ = await connect([pro, xbox, dual])
        await answer(.guest)
        XCTAssertEqual(names([pro, xbox, dual]), ["pro 1 Alex", "xbox 2 Camille", "dual 3 Guest"])
        _ = await connect([xbox, dual])
        XCTAssertEqual(names([xbox, dual]), ["xbox 1 Camille", "dual 2 Guest"], "Alex has no controller: nobody carries his name")
        XCTAssertEqual(sent([xbox, dual]), ["1 Camille"])
        let asked = await connect([xbox, dual, pro])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([xbox, dual, pro]), ["pro 1 Alex", "xbox 2 Camille", "dual 3 Guest"])
    }

    /// Answered « guest », left for later, or never asked: the card said « Guest », and still does.
    func testTwoGuestsStayGuestsHoweverTheyBecameSo() async {
        for how in ["guest", "later", "never"] {
            _ = await connect([])
            (saved, asks) = (nil, how != "never")
            for pads in [[pro], [pro, xbox], [pro, xbox, dual]] {
                let asked = await connect(pads)
                XCTAssertEqual(asked, pads.count > 1 && asks, how)
                if how == "guest", asked { await answer(.guest) } else { model.close() }
            }
            _ = await connect([xbox, dual])
            XCTAssertEqual(names([xbox, dual]), ["xbox 1 Guest", "dual 2 Guest"], how)
            XCTAssertEqual(sent([xbox, dual]), [], how)
            let asked = await connect([xbox, dual, pro])
            XCTAssertFalse(asked, how)
            XCTAssertEqual(names([xbox, dual, pro]), ["pro 1 Alex", "xbox 2 Guest", "dual 3 Guest"], how)
        }
    }

    /// Left for later or never asked: a guest who arrives while player 1's controller is off does not carry his name.
    func testAGuestWhoArrivesWhilePlayerOnesControllerIsOffStaysAGuest() async {
        for how in ["later", "never", "me"] {
            _ = await connect([])
            (saved, asks) = (nil, true)
            _ = await connect([pro])
            _ = await connect([pro, xbox])
            await answer(camille)
            _ = await connect([xbox])
            asks = how != "never"
            var asked = await connect([xbox, dual])
            XCTAssertEqual(asked, asks, how)
            if how == "me" {
                XCTAssertEqual(model.choices.map { model.number(of: $0) }, [1, 1, 2, 2])
                await answer(alex)
                XCTAssertEqual(names([xbox, dual]), ["dual 1 Alex", "xbox 2 Camille"])
                continue
            }
            model.close()
            XCTAssertEqual(names([xbox, dual]), ["xbox 1 Camille", "dual 2 Guest"], how)
            XCTAssertEqual(sent([xbox, dual]), ["1 Camille"], how)
            asked = await connect([xbox, dual, pro])
            XCTAssertFalse(asked, how)
            XCTAssertEqual(names([xbox, dual, pro]), ["pro 1 Alex", "xbox 2 Camille", "dual 3 Guest"], how)
        }
    }

    /// Oort cannot tell who holds the first controller: it is for who uses Oort, even one that Alex played with. « Never »
    /// leaves it so, and the one Camille turns on next is nobody's.
    func testWithoutTheQuestionTheFirstControllerIsWhoUsesOort() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        XCTAssertTrue(profiles.choose(profiles.profiles[1].id))
        asks = false
        _ = await connect([])
        _ = await connect([pro])
        let asked = await connect([pro, xbox])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Camille", "xbox – Nobody"])
    }

    func testTheGuestsControllerOfTheDayBeforeIsPlayerOnesAgain() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(.guest)
        _ = await connect([])
        _ = await connect([xbox])
        XCTAssertEqual(names([xbox]), ["xbox 1 Alex"])
        let asked = await connect([xbox, pro])
        XCTAssertTrue(asked)
        XCTAssertEqual(names([xbox, pro]), ["xbox 1 Alex", "pro – Nobody"], "He goes on with the one in his hands")
    }

    func testEachKeepsTheirNameWhenPlayerTwoOpensTheirProfile() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        XCTAssertTrue(profiles.choose(profiles.profiles[1].id))
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Alex", "xbox 2 Camille"], "Alex was never asked")
        XCTAssertEqual(sent([pro, xbox]), ["1 Alex", "2 Camille"])
        // Hers is off for a moment, then back.
        _ = await connect([pro])
        let asked = await connect([pro, xbox])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Alex", "xbox 2 Camille"])
    }

    func testAPlayerWhoPlaysAlreadyIsAskedAboutTheirOwnController() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        XCTAssertTrue(profiles.choose(profiles.profiles[1].id))
        _ = await connect([])
        _ = await connect([pro])
        XCTAssertEqual(names([pro]), ["pro 1 Camille"])
        let asked = await connect([pro, xbox])
        XCTAssertTrue(asked)
        XCTAssertEqual(model.focus, camille)
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Camille", "xbox – Nobody"], "The one in her hands stays hers until the answer")
        await answer(camille)
        XCTAssertEqual(names([pro, xbox]), ["xbox 1 Camille", "pro – Nobody"])
    }

    /// Player 2's controller first, then player 1's: each goes back to its player.
    func testTwoKnownControllersGoBackToTheirPlayersInAnyOrder() async {
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        _ = await connect([])
        _ = await connect([xbox])
        let asked = await connect([xbox, pro])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([xbox, pro]), ["pro 1 Alex", "xbox 2 Camille"])
    }

    /// macOS gives no identity to player 1's controller: it comes back to them without a question, as the others do.
    func testAControllerWithoutAnIdentityComesBackToPlayerOne() async {
        let blank = ConnectedController(id: "blank", name: "blank", kind: .xbox, modelKey: "blank", identity: .sameModelCannotTellApart,
                                        status: .init())
        _ = await connect([blank])
        _ = await connect([blank, xbox])
        await answer(camille)
        _ = await connect([blank, xbox, dual])
        await answer(.guest)
        _ = await connect([xbox, dual])
        XCTAssertEqual(names([xbox, dual]), ["xbox 1 Camille", "dual 2 Guest"])
        let asked = await connect([xbox, dual, blank])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([xbox, dual, blank]), ["blank 1 Alex", "xbox 2 Camille", "dual 3 Guest"])
    }

    /// A friend's controller that macOS cannot tell apart stood in for player 1, whose own one comes on last.
    func testAFriendsControllerIsNotTheOnePlayerOneGoesOnWith() async {
        let blank = ConnectedController(id: "blank", name: "blank", kind: .xbox, modelKey: "blank", identity: .sameModelCannotTellApart,
                                        status: .init())
        _ = await connect([pro])
        _ = await connect([pro, xbox])
        await answer(camille)
        _ = await connect([])
        _ = await connect([xbox])
        _ = await connect([xbox, blank])
        model.close()
        let asked = await connect([xbox, blank, pro])
        XCTAssertFalse(asked)
        XCTAssertEqual(names([xbox, blank, pro]), ["pro 1 Alex", "xbox 2 Camille", "blank 3 Guest"])
    }

    func testAGuestWhoStandsInForPlayerOneHasNoNameInTheGame() async {
        for pads in [[pro], [pro, xbox], [pro, xbox, dual]] {
            if await connect(pads) { await answer(pads.count == 2 ? camille : .guest) }
        }
        _ = await connect([xbox, dual])
        let opened = await model.ask(about: "xbox")
        XCTAssertTrue(opened)
        await answer(.guest)
        XCTAssertEqual(names([xbox, dual]), ["xbox 1 Guest", "dual 2 Guest"])
        XCTAssertEqual(sent([xbox, dual]), [])
    }

    func testAnAnswerLeftInSettingsWithoutSaveIsForgotten() async {
        model.update([pro, xbox])
        var draft: PlayerPlan?, source = model.source!
        source.read = { draft }
        source.write = { draft = $0 }
        source.remembers = false
        let opened = await model.ask(about: "xbox", from: source)
        XCTAssertTrue(opened)
        await answer(.profile(profiles.profiles[1].id))
        XCTAssertEqual(draft?.slot(2)?.profileID, profiles.profiles[1].id)
        _ = await connect([pro])
        let asked = await connect([pro, xbox])
        XCTAssertTrue(asked, "Nothing was saved: the controller is asked about")
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Alex", "xbox 2 Guest"])
    }

    func testTheNumberUnderEachNameIsTheOneOnTheCardWithEveryControllerOnPlayerOne() async {
        saved = PlayerPlan(mode: .merge)
        model.update([pro, xbox])
        let opened = await model.ask(about: "xbox")
        XCTAssertTrue(opened)
        XCTAssertEqual(model.choices.map { model.number(of: $0) }, [1, 1, 1, 1])
        await answer(.profile(profiles.profiles[1].id))
        XCTAssertEqual(names([pro, xbox]), ["pro 1 Camille", "xbox 1 Camille"])
    }
}
