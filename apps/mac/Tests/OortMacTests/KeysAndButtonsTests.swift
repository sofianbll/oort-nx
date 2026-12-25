import SwiftUI
import XCTest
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
        let stop = service.waitForButton(on: pads[1].id, among: KeysAndButtonsModel.changeable) { answers.append($0) }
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

    /// The service answers on the main queue: a block queued after it runs after it.
    private func drained() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }
}
