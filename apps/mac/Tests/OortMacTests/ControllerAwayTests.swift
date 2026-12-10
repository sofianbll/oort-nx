import Combine
import XCTest
import OortLibrary
@testable import OortMac

/// Fake controllers: no hardware, no window, no sound.
@MainActor final class ControllerAwayTests: XCTestCase {
    private final class FakeSource: ControllerSource {
        var onEvent: ((ControllerSourceEvent) -> Void)?
        var background: [Bool] = []
        func start() {}
        func stop() {}
        func select(_ id: ObjectIdentifier?) -> Bool { true }
        func listenInBackground(_ on: Bool) { background.append(on) }
    }

    private final class Handle {}

    func testAnotherAppInFrontOnlyTheAwayButtonIsHeard() {
        let gc = FakeSource(), hid = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: hid)
        let handle = Handle()
        let pad = ObjectIdentifier(handle)
        gc.onEvent?(.connected(ControllerIdentity(id: pad, name: "Pro Controller", brand: .nintendoSwitch)))
        var heard: [ControllerButton: Bool] = [:], actions: [GamepadAction] = [], presses = 0
        service.onAwayButton = { heard[$0] = $1 }
        service.onAction = { actions.append($0) }
        let counting = service.controllerButtonPresses.sink { _ in presses += 1 }

        gc.onEvent?(.input(pad, .button(.menu, true)))
        gc.onEvent?(.input(pad, .button(.menu, false)))
        XCTAssertTrue(heard.isEmpty, "In front, the screens hear it")
        XCTAssertEqual(presses, 1)

        service.lostFront()
        gc.onEvent?(.input(pad, .button(.menu, true)))
        XCTAssertEqual(heard, [.menu: true])
        gc.onEvent?(.input(pad, .button(.menu, false)))
        gc.onEvent?(.input(pad, .button(.a, true)))
        gc.onEvent?(.input(pad, .leftStick(SIMD2(1, 0))))
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(heard, [.menu: false, .a: true])
        XCTAssertEqual(presses, 1, "Behind, a press joins no player and wakes no pad")
        XCTAssertTrue(actions.isEmpty)

        gc.onEvent?(.input(pad, .button(.menu, true)))
        gc.onEvent?(.disconnected(pad))
        XCTAssertEqual(heard[.menu], false, "A pad that leaves lets go of the button")
        withExtendedLifetime((counting, handle)) {}
    }

    func testListeningInTheBackgroundIsAskedOfGameControllerOnly() {
        let gc = FakeSource(), hid = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: hid)
        service.listenInBackground(true)
        service.listenInBackground(false)
        XCTAssertEqual(gc.background, [true, false])
        XCTAssertTrue(hid.background.isEmpty)
    }
}
