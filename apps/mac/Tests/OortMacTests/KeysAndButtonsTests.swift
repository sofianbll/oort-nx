import GameController
import SwiftUI
import XCTest
import NxnativeAdapter
import OortLibrary
@testable import OortMac

/// Changing a game's keys and buttons, with fake controllers: no hardware, no window, no sound.
@MainActor final class KeysAndButtonsTests: XCTestCase {
    private final class FakeSource: ControllerSource {
        var onEvent: ((ControllerSourceEvent) -> Void)?
        func start() {}
        func stop() {}
        func select(_ id: ObjectIdentifier?) -> Bool { true }
    }

    private final class Handle {}

    /// What the screen keeps, and the answer of the controller it waits for.
    @MainActor private final class Desk {
        var controls = GameControls()
        var answer: (@MainActor (ControllerButton?) -> Void)?
        var stopped = 0
        var binding: Binding<GameControls> { Binding(get: { self.controls }, set: { self.controls = $0 }) }

        func model(_ pads: [KeysAndButtonsModel.Pad], aboutRows: Int = 0) -> KeysAndButtonsModel {
            KeysAndButtonsModel(pads: pads, controls: binding, iso: true, aboutRows: aboutRows) { _, answer in
                self.answer = answer
                return { self.stopped += 1 }
            }
        }
    }

    private let xbox = KeysAndButtonsModel.Pad(id: "xbox", kind: .xbox)
    private let pro = KeysAndButtonsModel.Pad(id: "pro", kind: .switchPro)
    private let playstation = KeysAndButtonsModel.Pad(id: "playstation", kind: .playstation)
    /// J, K and H by place.
    private let j: UInt16 = 38, k: UInt16 = 40, h: UInt16 = 4

    // MARK: Keyboard

    func testAKeyIsChosenThenChangedThenReset() {
        let desk = Desk(), model = desk.model([])
        XCTAssertEqual(model.device, .keyboard)
        model.select(GameInput.a)
        XCTAssertEqual(model.selectedKey, j)
        model.change()
        XCTAssertTrue(model.waiting)
        XCTAssertTrue(model.keyDown(h, repeated: false))
        XCTAssertFalse(model.waiting)
        XCTAssertEqual(desk.controls.keyMapValue, "A=4")
        XCTAssertEqual(model.selectedKey, h)
        XCTAssertEqual(model.lastKey, h)

        model.reset()
        XCTAssertNil(desk.controls.keyMapValue)
        XCTAssertEqual(model.selectedKey, j)
    }

    func testAKeyAlreadyTakenTradesPlaces() {
        let desk = Desk(), model = desk.model([])
        model.select(GameInput.a)
        model.change()
        XCTAssertTrue(model.keyDown(k, repeated: false))
        XCTAssertEqual(desk.controls.key(for: .a), k)
        XCTAssertEqual(desk.controls.key(for: .b), j)
    }

    func testReturnThatStartsTheWaitIsNotTheNewKey() {
        let desk = Desk(), model = desk.model([])
        model.select(GameInput.a)
        model.confirm()
        XCTAssertTrue(model.keyDown(36, repeated: true))
        XCTAssertTrue(model.waiting)
        XCTAssertFalse(desk.controls.hasOwnKeys)
    }

    func testEscapeGivesUpAndAKeyThatCannotPlayKeepsWaiting() {
        let desk = Desk(), model = desk.model([])
        model.select(GameInput.a)
        model.change()
        // Left Shift only changes other keys, F1 is not drawn.
        XCTAssertTrue(model.keyDown(56, repeated: false))
        XCTAssertTrue(model.keyDown(122, repeated: false))
        XCTAssertTrue(model.waiting)
        XCTAssertTrue(model.keyDown(53, repeated: false))
        XCTAssertFalse(model.waiting)
        XCTAssertFalse(desk.controls.hasOwnKeys)
    }

    func testAKeyThatPlaysLightsTheControllerAndAnotherIsLeftToTheScreen() {
        let model = Desk().model([])
        XCTAssertTrue(model.keyDown(j, repeated: false))
        XCTAssertEqual(model.heldKeys, [j])
        XCTAssertEqual(model.hands.held.count, 1)
        // W, by place: the left stick goes up.
        XCTAssertTrue(model.keyDown(13, repeated: false))
        XCTAssertEqual(model.hands.left.y, 1)
        XCTAssertFalse(model.keyDown(h, repeated: false))
        model.keyUp(j)
        model.keyUp(13)
        XCTAssertTrue(model.heldKeys.isEmpty && model.hands.held.isEmpty)
        XCTAssertEqual(model.hands.left, .zero)
        XCTAssertEqual(model.lastKey, 13)
    }

    func testArrowsReachEveryPlayingKey() {
        for iso in [true, false] {
            let codes = Set(GameInput.allCases.map(\.defaultKey))
            var reached: Set<UInt16> = [j], waiting: [UInt16] = [j]
            while let from = waiting.popLast() {
                for direction in ControllerDirection.allCases {
                    if let next = OortMacKeyboard.next(from: from, direction, among: codes, iso: iso), reached.insert(next).inserted {
                        waiting.append(next)
                    }
                }
            }
            XCTAssertEqual(reached, codes, iso ? "ISO" : "ANSI")
        }
    }

    // MARK: Controllers

    func testAButtonIsChosenThenChangedThenReset() {
        let desk = Desk(), model = desk.model([xbox])
        XCTAssertEqual(model.device, .pad("xbox"))
        XCTAssertEqual(KeysAndButtonsModel.input(of: .a, on: .xbox), .b, "An Xbox pad's A sits where the Switch's B is")
        model.change()
        XCTAssertTrue(model.waiting)
        desk.answer?(.b)
        XCTAssertFalse(model.waiting)
        XCTAssertEqual(desk.controls.sent(by: .a), .b)
        XCTAssertEqual(desk.controls.sent(by: .b), .a)
        XCTAssertEqual(model.button, .b)

        model.reset()
        XCTAssertNil(desk.controls.padMapValue)
    }

    func testAButtonThatNeverCameChangesNothing() {
        let desk = Desk(), model = desk.model([pro])
        model.change()
        desk.answer?(nil)
        XCTAssertFalse(model.waiting)
        XCTAssertFalse(desk.controls.hasOwnButtons)
    }

    func testLeavingTheControllerStopsTheWait() {
        let desk = Desk(), model = desk.model([xbox, pro])
        model.change()
        model.step(1)
        XCTAssertEqual(model.device, .pad("pro"))
        XCTAssertEqual(desk.stopped, 1)
        // Too late: the answer belongs to a wait that ended.
        desk.answer?(.b)
        XCTAssertFalse(desk.controls.hasOwnButtons)

        model.change()
        model.update([xbox])
        XCTAssertEqual(desk.stopped, 2)
        XCTAssertEqual(model.device, .pad("xbox"))
    }

    /// The engine reads Create (`buttonOptions`) as −; the touchpad is View in Oort's own menus only.
    func testAPlayStationsMinusIsCreateAndNeverItsTouchpad() {
        XCTAssertEqual(KeysAndButtonsModel.input(of: .capture, on: .playstation), .minus)
        XCTAssertNil(KeysAndButtonsModel.input(of: .view, on: .playstation))
        XCTAssertEqual(KeysAndButtonsModel.input(of: .view, on: .xbox), .minus)
        XCTAssertNil(KeysAndButtonsModel.input(of: .capture, on: .switchPro))

        let desk = Desk(), model = desk.model([playstation])
        model.select(ControllerButton.b)
        model.select(ControllerButton.view)
        XCTAssertEqual(model.button, .b, "The touchpad cannot be chosen")
        model.change()
        desk.answer?(.capture)
        XCTAssertEqual(desk.controls.padMapValue, "A=Minus,Minus=A")
        XCTAssertEqual(model.button, .capture)
    }

    /// What macOS hands over, on its own simulated pad.
    func testOnlyAPlayStationsOptionsButtonIsReadAsCreate() throws {
        let pad = try XCTUnwrap(GCController.withExtendedGamepad().extendedGamepad)
        let options = try XCTUnwrap(pad.buttonOptions)
        XCTAssertTrue(GCControllerSource.createButton(pad, brand: .playstation) === options)
        for brand in [GamepadBrand.xbox, .nintendoSwitch, .generic] { XCTAssertNil(GCControllerSource.createButton(pad, brand: brand)) }
    }

    func testTheChosenButtonIsAlwaysOneOfTheControllerShown() {
        let model = Desk().model([xbox, playstation])
        model.select(ControllerButton.view)
        model.step(1)
        XCTAssertNotNil(KeysAndButtonsModel.input(of: model.button, on: .playstation))
    }

    func testKeysAndButtonsResetApart() {
        let desk = Desk(), model = desk.model([xbox])
        desk.controls.setKey(h, for: .a)
        desk.controls.move(.a, to: .b)
        model.reset()
        XCTAssertFalse(desk.controls.hasOwnButtons)
        XCTAssertTrue(desk.controls.hasOwnKeys)
        model.show(.keyboard)
        model.reset()
        XCTAssertFalse(desk.controls.hasOwnKeys)
    }

    func testPressingAAndBToSeeThemLightUpChangesNothing() {
        for pads in [[xbox], []] {
            let desk = Desk(), model = desk.model(pads)
            model.confirm()
            XCTAssertFalse(model.waiting)
            XCTAssertNil(desk.answer)
            model.move(.down, columns: [[.a]])
            XCTAssertEqual(model.focus, .drawing)
            model.confirm()
            XCTAssertTrue(model.waiting, "One press on the drawing is enough to change what it shows")
        }
    }

    func testTheFocusGoesFromTheDevicesToTheLastRowAndBack() {
        let model = Desk().model([xbox], aboutRows: 2)
        let columns: [[ControllerButton]] = [[.zl, .l], [.a, .b]]
        model.select(ControllerButton.l)
        model.move(.up, columns: columns)
        XCTAssertEqual(model.button, .zl)
        model.move(.up, columns: columns)
        XCTAssertEqual(model.focus, .devices)
        model.move(.down, columns: columns)
        model.move(.right, columns: columns)
        XCTAssertEqual(model.button, .a)
        model.move(.down, columns: columns)
        model.move(.down, columns: columns)
        XCTAssertEqual(model.focus, .change)
        model.move(.right, columns: columns)
        XCTAssertEqual(model.focus, .reset)
        for _ in 0..<3 { model.move(.down, columns: columns) }
        XCTAssertEqual(model.focus, .about(1))
        for _ in 0..<2 { model.move(.up, columns: columns) }
        XCTAssertEqual(model.focus, .change)
    }

    // MARK: The service

    func testOnlyTheChosenControllerAnswersAndNoMenuMoves() async throws {
        let gc = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: FakeSource())
        let first = Handle(), second = Handle()
        let one = ObjectIdentifier(first), two = ObjectIdentifier(second)
        gc.onEvent?(.connected(ControllerIdentity(id: one, name: "Xbox Wireless Controller", brand: .xbox)))
        gc.onEvent?(.connected(ControllerIdentity(id: two, name: "Pro Controller", brand: .nintendoSwitch)))
        let pads = service.connectedControllers
        var actions: [GamepadAction] = [], answers: [ControllerButton?] = []
        service.onAction = { actions.append($0) }
        let stop = service.waitForButton(on: pads[1].id, among: KeysAndButtonsModel.changeable(on: .switchPro)) { answers.append($0) }
        XCTAssertNotNil(stop)
        XCTAssertNil(service.waitForButton(on: pads[0].id, among: [.a]) { _ in }, "One wait at a time")

        gc.onEvent?(.input(one, .button(.b, true)))
        gc.onEvent?(.input(two, .button(.up, true)))
        gc.onEvent?(.input(two, .button(.b, true)))
        await drained()
        XCTAssertEqual(answers, [.b])
        XCTAssertTrue(actions.isEmpty, "B was the answer, not Back: \(actions)")
        withExtendedLifetime([first, second]) {}
    }

    func testAControllerThatLeavesEndsTheWait() async throws {
        let gc = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: FakeSource())
        let only = Handle()
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(only), name: "Pro Controller", brand: .nintendoSwitch)))
        var answers: [ControllerButton?] = []
        XCTAssertNotNil(service.waitForButton(on: service.connectedControllers[0].id, among: [.a]) { answers.append($0) })
        gc.onEvent?(.disconnected(ObjectIdentifier(only)))
        await drained()
        XCTAssertEqual(answers, [nil])
        withExtendedLifetime(only) {}
    }

    /// The service's own timer, not an answer the test gives: the screen must hear that it gave up.
    func testAWaitThatLastsTooLongEndsOnTheScreenToo() async throws {
        let gc = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: FakeSource())
        let only = Handle()
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(only), name: "Pro Controller", brand: .nintendoSwitch)))
        let id = service.connectedControllers[0].id
        let desk = Desk(), gaveUp = expectation(description: "The screen hears that the wait gave up")
        var answers: [ControllerButton?] = []
        let model = KeysAndButtonsModel(pads: [.init(id: id, kind: .switchPro)], controls: desk.binding, iso: true) { _, answer in
            service.waitForButton(on: id, among: [.a, .b], timeout: 0.05) { button in
                answers.append(button)
                MainActor.assumeIsolated { answer(button) }
                gaveUp.fulfill()
            }
        }
        model.change()
        XCTAssertTrue(model.waiting)
        await fulfillment(of: [gaveUp], timeout: 3)
        XCTAssertEqual(answers, [nil])
        XCTAssertFalse(model.waiting, "The screen would wait for a button nobody listens to")
        XCTAssertFalse(desk.controls.hasOwnButtons)
        withExtendedLifetime(only) {}
    }

    /// Create reaches the screens as a button of its own: it answers a wait, and no menu does anything with it.
    func testCreateAnswersAWaitAndMovesNoMenu() async throws {
        let gc = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: FakeSource())
        let only = Handle()
        let id = ObjectIdentifier(only)
        gc.onEvent?(.connected(ControllerIdentity(id: id, name: "DualSense Wireless Controller", brand: .playstation)))
        var actions: [GamepadAction] = [], answers: [ControllerButton?] = []
        service.onAction = { actions.append($0) }
        for pressed in [true, false] { gc.onEvent?(.input(id, .button(.capture, pressed))) }
        await drained()
        XCTAssertTrue(actions.isEmpty, "\(actions)")
        for layout in GamepadLayout.allCases {
            for browsing in [true, false] { XCTAssertNil(layout.binding(.capture, browsing: browsing)) }
        }

        XCTAssertNotNil(service.waitForButton(on: service.connectedControllers[0].id, among: [.a, .capture]) { answers.append($0) })
        gc.onEvent?(.input(id, .button(.view, true)))
        gc.onEvent?(.input(id, .button(.capture, true)))
        await drained()
        XCTAssertEqual(answers, [.capture])
        XCTAssertTrue(actions.isEmpty, "\(actions)")
        withExtendedLifetime(only) {}
    }

    // MARK: What the rest of Oort says after a change

    private func connected(_ name: String, _ kind: GamepadBrand) -> ConnectedController {
        .init(id: name, name: name, kind: kind, modelKey: name, identity: .sameModelCannotTellApart, status: .init())
    }

    func testTheCardBeforePlayNamesTheButtonThatSendsEachLetter() {
        let pads = [connected("Xbox", .xbox), connected("Pro Controller", .nintendoSwitch), connected("DualSense", .playstation)]
        func holding(_ letter: String, _ tab: GameButtonsModel.Tab) -> String? { tab.matches.first { $0.game == letter }?.held }
        var controls = GameControls()
        var tabs = GameButtonsModel.tabs(pads, pad: .nxnative, controls: controls)
        XCTAssertEqual(tabs.map { holding("A", $0) }, ["B", "A", "○"])
        XCTAssertEqual(tabs.map(\.needsTranslation), [true, false, true])
        XCTAssertEqual(tabs.map(\.rightButton), ["B", "A", "○"])

        controls.move(.a, to: .b)
        tabs = GameButtonsModel.tabs(pads, pad: .nxnative, controls: controls)
        XCTAssertEqual(tabs.map { holding("A", $0) }, ["A", "B", "✕"])
        XCTAssertEqual(tabs.map { holding("B", $0) }, ["B", "A", "○"])
        XCTAssertEqual(tabs.map(\.needsTranslation), [true, true, true], "A Pro Controller's own letters are no longer the game's")
        XCTAssertEqual(tabs.map(\.rightButton), [nil, nil, nil], "A is no longer the right button, nor the places a Switch's")
    }

    func testAStickPressThatTradedPlacesSaysWhatItSends() {
        var controls = GameControls()
        controls.move(.a, to: .leftPress)
        let tab = GameButtonsModel.tabs([connected("Xbox", .xbox)], pad: .nxnative, controls: controls)[0]
        func title(_ button: ControllerButton) -> String? { tab.entries.first { $0.button == button }?.title }
        XCTAssertEqual(title(.l3), "A")
        XCTAssertEqual(title(.b), "L3")
        XCTAssertEqual(title(.r3), L10n.text("Right stick"))
    }

    /// The card before Play and Keys and buttons name the same buttons of each controller.
    func testBothScreensReadTheSameButtons() {
        for (kind, pad) in [(ControllerShape.Kind.xbox, ConnectedPad.xbox), (.playstation, .playstation), (.switchPro, .nintendo)] {
            for match in GamePad.nxnative.matches(on: pad) {
                XCTAssertNotNil(KeysAndButtonsModel.input(of: match.button, on: kind), "\(kind) \(match.held)")
            }
        }
    }

    func testTheKeyboardBandFollowsThePlayersKeys() throws {
        let mac = try XCTUnwrap(MacKeyboardLayout(id: "com.apple.keylayout.French"))
        let french = AppLocale(language: .french, region: nil)
        var controls = GameControls()
        func line() -> String { SettingsControllersSection.keyboardLine(player: "Alex", controls, mac: mac, context: french) }
        func lit() -> Set<String> { Set(SettingsControllersSection.keyRows(controls, mac: mac).joined().filter(\.plays).map(\.name)) }
        XCTAssertEqual(line(), "Joue avec le joueur 1 (Alex). Z Q S D déplacent, J K font A et B.")
        XCTAssertTrue(lit().contains("J") && !lit().contains("H"))

        controls.setKey(h, for: .a)
        XCTAssertEqual(line(), "Joue avec le joueur 1 (Alex). Z Q S D déplacent, H K font A et B.")
        XCTAssertTrue(lit().contains("H") && !lit().contains("J"))

        // Return prints no letter: it is named as on the drawing of Keys and buttons.
        controls.setKey(36, for: .a)
        XCTAssertEqual(line(), "Joue avec le joueur 1 (Alex). Z Q S D déplacent, ↩ K font A et B.")
    }

    /// The engine takes Shift with the D-pad's keys, wherever they are (`front_mac.m`, `on_key`).
    func testTheRightStickFollowsTheKeysOfTheCross() throws {
        let mac = try XCTUnwrap(MacKeyboardLayout(id: "com.apple.keylayout.French"))
        let french = AppLocale(language: .french, region: nil)
        var controls = GameControls()
        controls.setKey(h, for: .a)
        XCTAssertEqual(KeysAndButtonsView.rightStick(controls, mac: mac, context: french), "Maj + touches fléchées · Manette")
        controls.setKey(17, for: .up)
        XCTAssertEqual(KeysAndButtonsView.rightStick(controls, mac: mac, context: french), "⇧ + T ◀ ▼ ▶ · Manette")
    }

    /// The service answers on the main queue: a block queued after it runs after it.
    private func drained() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }
}
