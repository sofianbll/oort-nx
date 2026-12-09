import XCTest
import OortLibrary
@testable import OortMac

/// Fake controllers: no hardware, no window, no sound.
@MainActor final class ControllerLiveTests: XCTestCase {
    private final class FakeSource: ControllerSource {
        var onEvent: ((ControllerSourceEvent) -> Void)?
        var lights: [ObjectIdentifier: Int?] = [:]
        func start() {}
        func stop() {}
        func select(_ id: ObjectIdentifier?) -> Bool { true }
        func showPlayer(_ id: ObjectIdentifier, _ number: Int?) { lights[id] = number }
    }

    private final class Handle {}

    private func makeService() -> (GameControllerService, FakeSource, FakeSource) {
        let gc = FakeSource(), hid = FakeSource()
        return (GameControllerService(gcSource: gc, hidSource: hid), gc, hid)
    }

    func testEachControllerDrawsItsOwnHands() {
        let (service, gc, _) = makeService()
        let first = Handle(), second = Handle()
        let one = ObjectIdentifier(first), two = ObjectIdentifier(second)
        gc.onEvent?(.connected(ControllerIdentity(id: one, name: "Xbox Wireless Controller", brand: .xbox)))
        gc.onEvent?(.connected(ControllerIdentity(id: two, name: "Pro Controller", brand: .nintendoSwitch)))
        let pads = service.connectedControllers
        XCTAssertEqual(pads.count, 2)
        let liveOne = service.live(for: pads[0].id), liveTwo = service.live(for: pads[1].id)
        XCTAssertTrue(liveOne === service.live(for: pads[0].id))

        // Whichever pad navigates, each one lights its own drawing only.
        gc.onEvent?(.input(two, .button(.a, true)))
        gc.onEvent?(.input(two, .leftStick(SIMD2(0.5, 0))))
        gc.onEvent?(.trigger(two, .zr, 0.4))
        XCTAssertEqual(liveTwo.held, [.a])
        XCTAssertEqual(liveTwo.left, SIMD2(0.5, 0))
        XCTAssertEqual(liveTwo.triggers[.zr], 0.4)
        XCTAssertTrue(liveOne.held.isEmpty)
        XCTAssertNil(liveOne.triggers[.zr])

        gc.onEvent?(.trigger(two, .zr, 0))
        XCTAssertNil(liveTwo.triggers[.zr])

        // A pad that leaves takes its drawing with it.
        gc.onEvent?(.disconnected(two))
        XCTAssertEqual(service.connectedControllers.map(\.id), [pads[0].id])
        XCTAssertFalse(liveTwo === service.live(for: pads[1].id))
    }

    func testPlayerNumbersReachTheLightsOfGameControllerPads() {
        let (service, gc, hid) = makeService()
        let first = Handle(), second = Handle(), raw = Handle()
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(first), name: "DualSense Wireless Controller", brand: .playstation)))
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(second), name: "Xbox Wireless Controller", brand: .xbox)))
        hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(raw), name: "Lic Pro Controller", brand: .nintendoSwitch,
                                                   transport: .usb)))
        let pads = service.connectedControllers
        XCTAssertEqual(pads.map(\.transport), [nil, nil, .usb])

        let numbers = ControllerPlayerNumbers.assign(pads.map { .init(id: $0.id) }, plan: nil, keyboardOwnsPlayerOne: true)
        service.showPlayerNumbers(numbers)
        XCTAssertEqual(gc.lights[ObjectIdentifier(first)], .some(2))
        XCTAssertEqual(gc.lights[ObjectIdentifier(second)], .some(3))
        // A pad read only through HID gets no output from the launcher.
        XCTAssertTrue(hid.lights.isEmpty)

        service.showPlayerNumbers([:])
        XCTAssertEqual(gc.lights[ObjectIdentifier(first)], .some(nil))
    }

    func testTheHIDViewOfAGameControllerPadGivesItsLink() {
        var roster = ControllerRoster()
        let pad = Handle(), view = Handle()
        roster.connect(ControllerIdentity(id: ObjectIdentifier(pad), name: "Xbox Wireless Controller", brand: .xbox),
                       isHID: false, claimedByGC: false)
        roster.connect(ControllerIdentity(id: ObjectIdentifier(view), name: "Xbox Wireless Controller", brand: .xbox,
                                          transport: .bluetooth), isHID: true, claimedByGC: true)
        let visible = roster.visible
        XCTAssertEqual(visible.count, 1)
        XCTAssertEqual(roster.snapshot(visible) { _ in .init() }.first?.transport, .bluetooth)
        XCTAssertEqual(ControllerTransport(hid: "Bluetooth Low Energy"), .bluetooth)
        XCTAssertEqual(ControllerTransport(hid: "USB"), .usb)
        XCTAssertNil(ControllerTransport(hid: "Virtual"))
    }
}
