import SwiftUI
import XCTest
import OortLibrary
import NxnativeAdapter
@testable import OortMac

/// Players: one card per connected controller. Then what Settings › Controllers changes, which waits for Save.
/// Invented people and controllers.
@MainActor final class PlayersScreenTests: XCTestCase {
    private let pads = (1...8).map { number in
        ConnectedController(id: "pad-\(number)", name: "Pad \(number)", kind: .xbox, modelKey: "xbox",
                            identity: .hardware("hid:\(number)"), status: .init())
    }
    private var root: URL!
    private var profiles: LocalProfileStore!
    private var saved: PlayerPlan?
    private var keyboardAlone = false
    private var unreadable = false
    private var writes = 0
    private var asked: [String] = []

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        profiles = LocalProfileStore(directory: root, settings: AppSettings(), name: "Alex")
        XCTAssertTrue(profiles.update(LocalProfile(name: "Camille", look: .init(.init()))))
    }

    override func tearDown() async throws { try FileManager.default.removeItem(at: root) }

    private var alex: UUID { profiles.profiles[0].id }
    private var camille: UUID { profiles.profiles[1].id }

    private func screen(_ connected: Int) async -> PlayersScreenModel {
        let model = PlayersScreenModel(source: .init(read: {
            if self.unreadable { throw CocoaError(.fileReadCorruptFile) }
            return self.saved
        }, write: { self.saved = $0; self.writes += 1 }, unlock: { _, _, _ in false }, profiles: { self.profiles }, asks: { true },
           keyboardOwnsPlayerOne: { self.keyboardAlone }), askWhoPlays: { self.asked.append($0) })
        model.update(Array(pads.prefix(connected)))
        await model.load()
        return model
    }

    private func names(_ model: PlayersScreenModel) -> [String] {
        model.cards.map { "\($0.number.map(String.init) ?? "–") \($0.name(.init(language: .english, region: "US")))" }
    }

    func testOnlyThePoweredControllersHaveACard() async throws {
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: alex, controller: .init(stableID: "hid:1")), at: 1)
        try plan.set(.init(profileID: camille, controller: .init(stableID: "hid:2")), at: 2)
        try plan.set(.init(profileID: camille), at: 5)
        saved = plan
        let model = await screen(2)
        XCTAssertEqual(names(model), ["1 Alex", "2 Camille"], "The empty places of the plan have no card")
        model.changePlayer("pad-2")
        model.update([pads[0]])
        XCTAssertEqual(names(model), ["1 Alex"])
        XCTAssertEqual(model.focus, "pad-1", "The choice comes back to a card that is there")
        let eight = await screen(8)
        XCTAssertEqual(eight.cards.count, 8)
    }

    func testTheKeyboardHasACardAloneOrWithoutAController() async throws {
        let none = await screen(0)
        XCTAssertEqual(names(none), ["1 Alex"])
        XCTAssertEqual(none.focus, ControllerQuestionModel.keyboardID)
        let one = await screen(1)
        XCTAssertNil(one.cards.first { $0.pad == nil }, "With player 1's controller, the keyboard is not another player")
        keyboardAlone = true
        let apart = await screen(1)
        XCTAssertEqual(names(apart), ["1 Alex", "2 Guest"])
        XCTAssertNil(apart.cards[0].pad)
    }

    func testAControllerPutDownIsNobodys() async throws {
        let two = pads.prefix(2).map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        saved = PlayerPlan.taking(two[1], by: alex, among: two, in: nil, active: alex)
        let model = await screen(2)
        XCTAssertEqual(names(model), ["1 Alex", "– Nobody"])
        XCTAssertEqual(model.cards.map(\.id), ["pad-2", "pad-1"])
    }

    func testChangePlayerAsksAboutTheChosenCard() async {
        let model = await screen(8)
        XCTAssertEqual(model.size.columns, 4)
        for (action, index) in [(GamepadAction.navigateLeft, 0), (.navigateRight, 1), (.navigateDown, 5), (.navigateDown, 5),
                                (.navigateRight, 6), (.navigateRight, 7), (.navigateRight, 7), (.navigateUp, 3), (.navigateRight, 3)] {
            model.move(action)
            XCTAssertEqual(model.focus, model.cards[index].id)
        }
        PlayersScreen(model: model, onClose: { XCTFail("A does not close Players") }).handleController(.confirm)
        XCTAssertEqual(asked, [model.cards[3].id])
        XCTAssertEqual(writes, 0, "The question writes, not this screen")
    }

    func testPlayersSaysThatEveryControllerIsPlayerOne() async {
        saved = PlayerPlan(mode: .merge)
        let model = await screen(2)
        XCTAssertEqual(names(model), ["1 Alex", "1 Alex"])
        XCTAssertEqual(model.sentence(.init(language: .english, region: "US")), "All controllers on player 1")
    }

    func testAPlanThatCannotBeReadIsSaidAndKept() async {
        unreadable = true
        let model = await screen(2)
        let english = AppLocale(language: .english, region: "US")
        XCTAssertEqual(model.sentence(english), "The player setup could not be read. Nothing was changed.")
        XCTAssertTrue(model.cards.isEmpty)
        model.changePlayer("pad-1")
        XCTAssertTrue(asked.isEmpty)
        XCTAssertEqual(writes, 0)
        unreadable = false
        await model.load()
        XCTAssertEqual(model.cards.count, 2)
        XCTAssertEqual(model.sentence(english), "Turn on a controller to add a player.")
    }

    func testEightControllersLeaveNoRoomForAnother() async {
        let english = AppLocale(language: .english, region: "US")
        let seven = await screen(7), eight = await screen(8)
        XCTAssertEqual(seven.sentence(english), "Turn on a controller to add a player.")
        XCTAssertEqual(eight.sentence(english), "8 controllers · maximum")

        // Beside a keyboard that plays on its own, players are counted: the controller Alex put down is nobody's.
        keyboardAlone = true
        let full = await screen(7)
        XCTAssertEqual(full.sentence(english), "8 players")
        let connected = pads.prefix(7).map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        for pad in connected.prefix(2) {
            saved = PlayerPlan.taking(pad, by: camille, among: connected, in: saved, active: alex, keyboardOwnsPlayerOne: true) ?? saved
        }
        let down = await screen(7)
        XCTAssertEqual(down.cards.filter { $0.number == nil }.count, 1)
        XCTAssertEqual(down.sentence(english), "7 players")
    }

    // MARK: Settings › Controllers

    /// The Settings editor over a saved plan, and the app that turns its rows.
    private func settings(_ plan: PlayerPlan?) throws -> (AppViewModel, SettingsEditor) {
        let store = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        let repository = CatalogRepository(store: .init(directory: root))
        let app = AppViewModel(settingsStore: store, catalog: try repository.load(), repository: repository,
                               localProfiles: profiles, registerNotifications: false)
        app.connectedControllers = { [] } // Not the ones of this Mac.
        let editor = SettingsEditor(store)
        editor.originalPlayers = plan
        editor.hasReadPlayers = true
        store.beginDraft(fields: SettingsDraftFields.fields(profiles: profiles, languages: [], cloudEnabled: false, editor: editor))
        return (app, editor)
    }

    /// The rows read the plan first, off this turn of the main actor.
    private func turn(_ app: AppViewModel, _ editor: SettingsEditor, _ on: Bool) async {
        app.setEveryControllerIsPlayerOne(on, in: editor)
        await settle()
    }

    private func settle() async { for _ in 0..<20 { await Task.yield() } }

    private func friends(_ mode: PlayerControllerMode) throws -> PlayerPlan {
        var plan = PlayerPlan(mode: mode)
        try plan.set(.init(profileID: alex, controller: .init(stableID: "hid:1")), at: 1)
        try plan.set(.init(profileID: camille, controller: .init(stableID: "hid:2")), at: 2)
        return plan
    }

    func testTheSwitchWaitsForSaveAndKeepsThePlayers() async throws {
        let plan = try friends(.inOrder)
        let (app, editor) = try settings(plan)
        await turn(app, editor, false)
        XCTAssertEqual(editor.store.draft?.hasChanges, false, "Off by default")
        await turn(app, editor, true)
        let on = try XCTUnwrap(editor.settings.launcherChoices.players)
        XCTAssertTrue(on.everyControllerIsPlayerOne)
        XCTAssertEqual(on.slots, plan.slots)
        XCTAssertNil(editor.store.settings.launcherChoices.players, "Save writes it, not the switch")
        await turn(app, editor, false)
        XCTAssertEqual(editor.store.draft?.hasChanges, false, "On then off changes nothing, even an old order of controllers")
    }

    func testTheSwitchIsOnForAnOldPlanAndGoesOff() async throws {
        let plan = try friends(.merge)
        let (app, editor) = try settings(plan)
        await turn(app, editor, true)
        XCTAssertEqual(editor.store.draft?.hasChanges, false, "It is on already: nothing to save")
        await turn(app, editor, false)
        let off = try XCTUnwrap(editor.settings.launcherChoices.players)
        XCTAssertFalse(off.everyControllerIsPlayerOne)
        XCTAssertEqual(off.slots, plan.slots)
    }

    func testSaveTellsALockedProfileItsControllerOnlyAfterItsCode() async throws {
        var locked = profiles.profiles[1]
        XCTAssertTrue(locked.setPIN("1234"))
        XCTAssertTrue(profiles.update(locked))
        let plan = try friends(.inOrder), (app, editor) = try settings(nil)
        let source = app.playersSource(in: editor)
        try await source.write(plan)
        try editor.store.commitDraft()
        await app.acceptPlayerDraftGrants([], plan: plan)
        XCTAssertNil(profiles.profiles[1].knownControllers, "No code was given")
        let unlocked = try await source.unlock(camille, "1234", plan)
        XCTAssertTrue(unlocked)
        await app.acceptPlayerDraftGrants(editor.playerGrants, plan: plan)
        XCTAssertEqual(profiles.profiles[1].knownControllers?.map(\.stableID), ["hid:2"])
    }

    func testSaveTellsTheProfilesTheirControllers() async throws {
        let plan = try friends(.inOrder), (app, editor) = try settings(nil)
        let source = app.playersSource(in: editor)
        try await source.write(plan)
        XCTAssertFalse(source.remembers)
        await app.acceptPlayerDraftGrants([], plan: plan)
        XCTAssertNil(profiles.profiles[1].knownControllers, "Not saved yet")
        try editor.store.commitDraft()
        await app.acceptPlayerDraftGrants([], plan: plan)
        XCTAssertEqual(profiles.profiles[1].knownControllers?.map(\.stableID), ["hid:2"])
    }

    func testResetAsksThenForgetsThePlayersAndTheirControllers() async throws {
        let (app, editor) = try settings(try friends(.merge))
        XCTAssertTrue(profiles.rememberController(.init(id: "2", stableID: "hid:2"), for: alex))
        XCTAssertTrue(profiles.rememberController(.init(id: "1", stableID: "hid:1"), for: camille))
        var locked = profiles.profiles[1]
        XCTAssertTrue(locked.setPIN("1234"))
        XCTAssertTrue(profiles.update(locked))
        app.askToResetPlayers(in: editor)
        await settle()
        XCTAssertFalse(editor.forgetsControllers)
        XCTAssertEqual(editor.store.draft?.hasChanges, false, "Nothing before the answer")
        let notice = try XCTUnwrap(app.settingsNotice)
        XCTAssertEqual(notice.title, L10n.text("Reset players?"))
        XCTAssertEqual(notice.message, L10n.text("Oort will forget who plays with which controller. Your profiles are kept."))
        try XCTUnwrap(notice.alternatives.first { $0.title == "Reset" }).run()
        await settle()
        XCTAssertEqual(editor.settings.launcherChoices.players, PlayerPlan())
        XCTAssertEqual(profiles.profiles.map(\.name), ["Alex", "Camille"], "The profiles themselves stay")
        XCTAssertEqual(profiles.profiles.compactMap(\.knownControllers).count, 2, "Nothing before Save")
        // An answer given since is kept.
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: alex, controller: .init(stableID: "hid:3")), at: 1)
        try await app.playersSource(in: editor).write(plan)
        try editor.store.commitDraft()
        await app.acceptPlayerDraftGrants([], plan: plan, forgetting: editor.forgetsControllers)
        XCTAssertEqual(profiles.profiles.map { $0.knownControllers?.map(\.stableID) }, [["hid:3"], nil], "A locked one forgets too")
        app.askToResetPlayers(in: editor)
        await settle()
        try XCTUnwrap(app.settingsNotice?.alternatives.first { $0.title == "Reset" }).run()
        await settle()
        editor.resetPlayers()
        XCTAssertFalse(editor.forgetsControllers, "Settings left without Save")
    }

    /// The controllers stay on: after the reset, they are guests' as if they had just connected.
    func testAfterAResetAGuestDoesNotTakePlayerOnesNameWhenTheirsGoesOff() async throws {
        let (app, editor) = try settings(try friends(.inOrder)), on = Array(pads.prefix(3))
        app.connectedControllers = { on }
        app.askToResetPlayers(in: editor)
        try XCTUnwrap(app.settingsNotice?.alternatives.first { $0.title == "Reset" }).run()
        await settle()
        try editor.store.commitDraft()
        let plan = await app.acceptPlayerDraftGrants([], plan: PlayerPlan(), forgetting: editor.forgetsControllers)
        XCTAssertEqual(editor.store.settings.launcherChoices.players, plan)
        func names(_ pads: [ConnectedController]) -> [String] {
            PlayerCard.all(pads, plan: plan, profiles: profiles.profiles, active: profiles.active, keyboardOwnsPlayerOne: false)
                .map { "\($0.number.map(String.init) ?? "–") \($0.name(.init(language: .english, region: "US")))" }
        }
        XCTAssertEqual(names(on), ["1 Alex", "2 Guest", "3 Guest"])
        XCTAssertEqual(names(Array(on.dropFirst())), ["1 Guest", "2 Guest"])
    }

    func testTheSummaryBeforeSaveSaysTheSwitchThenThePlayers() throws {
        L10n.setContext(.init(language: .english, region: "US"))
        let (_, editor) = try settings(nil)
        editor.settings.launcherChoices.players = try friends(.merge)
        let line = try XCTUnwrap(editor.store.draft?.changes.first).after
        XCTAssertEqual(line, "All controllers on player 1 · On / Player 1 · Alex · Gamepad / Player 2 · Camille · Gamepad")
    }

    /// « Nobody », on the player's line, is enough.
    func testANobodysCardHasNoSecondNameInItsCorner() {
        let card = OortControllerCard(size: .large, number: nil, power: .unknown, model: "Pad 1", player: "Nobody",
                                      action: "Change player", tool: "Identify", onAction: {}, onTool: {}) { EmptyView() }
        XCTAssertNil(card.title)
    }
}
