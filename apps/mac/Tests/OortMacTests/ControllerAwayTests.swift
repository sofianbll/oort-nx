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

    func testAnotherAppInFrontOnlyTheAwayButtonIsHeard() async {
        let gc = FakeSource(), hid = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: hid)
        let handle = Handle(), other = Handle()
        let pad = ObjectIdentifier(handle)
        let second = ObjectIdentifier(other)
        gc.onEvent?(.connected(ControllerIdentity(id: pad, name: "Pro Controller", brand: .nintendoSwitch)))
        gc.onEvent?(.connected(ControllerIdentity(id: second, name: "DualSense", brand: .playstation)))
        let live = service.live(for: service.connectedControllers[0].id)
        var heard: [Bool] = [], actions: [GamepadAction] = [], presses = 0, joins = 0, activities = 0
        service.onAwayMenu = { heard.append($0) }
        service.onAction = { actions.append($0) }
        let counting = service.controllerButtonPresses.sink { _ in presses += 1 }
        let activity = service.controllerActivity.sink { _ in activities += 1 }

        gc.onEvent?(.input(pad, .button(.menu, true)))
        gc.onEvent?(.input(pad, .button(.menu, false)))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertTrue(heard.isEmpty, "In front, the screens hear it")
        XCTAssertEqual(presses, 1)
        XCTAssertEqual(actions, [.menu])
        XCTAssertTrue(live.awake)
        actions.removeAll()
        let beforeActivity = activities

        let stopJoining = service.watchPlayerJoining { _ in joins += 1; return true }
        service.lostFront()
        XCTAssertFalse(live.awake)
        gc.onEvent?(.input(pad, .button(.menu, true)))
        gc.onEvent?(.input(second, .button(.menu, false)))
        XCTAssertEqual(heard, [true])
        gc.onEvent?(.input(pad, .button(.menu, false)))
        gc.onEvent?(.input(pad, .button(.a, true)))
        gc.onEvent?(.input(pad, .leftStick(SIMD2(1, 0))))
        gc.onEvent?(.trigger(pad, .zl, 0.75))
        hid.onEvent?(.buttonPressed(second))
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        XCTAssertEqual(heard, [true, false])
        XCTAssertEqual(presses, 1, "Behind, a press joins no player and wakes no pad")
        XCTAssertEqual(joins, 0)
        XCTAssertEqual(activities, beforeActivity)
        XCTAssertTrue(actions.isEmpty)
        XCTAssertFalse(live.awake, "No live card gets background input")

        gc.onEvent?(.input(pad, .button(.menu, true)))
        gc.onEvent?(.disconnected(second))
        XCTAssertEqual(heard, [true, false, true], "Another pad leaving cannot cancel this hold")
        gc.onEvent?(.disconnected(pad))
        XCTAssertEqual(heard, [true, false, true, false], "A pad that leaves lets go of the button")
        stopJoining()
        withExtendedLifetime((counting, activity, handle, other)) {}
    }

    func testListeningInTheBackgroundIsAskedOfGameControllerOnly() {
        let gc = FakeSource(), hid = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: hid)
        service.listenInBackground(true)
        service.listenInBackground(false)
        XCTAssertEqual(gc.background, [true, false])
        XCTAssertTrue(hid.background.isEmpty)
    }

    func testHIDOnlyPadCanReturnAndSleepCancelsItsHold() {
        let gc = FakeSource(), hid = FakeSource()
        let service = GameControllerService(gcSource: gc, hidSource: hid)
        let handle = Handle()
        let pad = ObjectIdentifier(handle)
        hid.onEvent?(.connected(ControllerIdentity(id: pad, name: "Pro Controller", brand: .nintendoSwitch)))

        var heard: [Bool] = []
        service.onAwayMenu = { heard.append($0) }
        service.lostFront()
        hid.onEvent?(.buttonPressed(pad))
        hid.onEvent?(.input(pad, .button(.menu, true)))
        XCTAssertEqual(heard, [true])
        service.suspendControllers()
        XCTAssertEqual(heard, [true, false])
        withExtendedLifetime(handle) {}
    }
}
