import Combine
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

    func testAPadSeenByBothSourcesDrawsWhatGameControllerReads() {
        let (service, gc, hid) = makeService()
        let pad = Handle(), view = Handle()
        let name = "DualSense Wireless Controller"
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: name, brand: .playstation)))
        // Its hardware identity keeps the HID view, which only knows that some button was pressed.
        hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(view), name: name, brand: .playstation,
                                                   stableID: "hid:one", supportsNavigation: false), claimedByGC: true))
        let pads = service.connectedControllers
        XCTAssertEqual(pads.map(\.stableID), ["hid:one"])
        let live = service.live(for: pads[0].id)

        gc.onEvent?(.input(ObjectIdentifier(pad), .button(.a, true)))
        gc.onEvent?(.input(ObjectIdentifier(pad), .leftStick(SIMD2(0, 1))))
        gc.onEvent?(.trigger(ObjectIdentifier(pad), .zl, 0.5))
        XCTAssertEqual(live.held, [.a])
        XCTAssertEqual(live.triggers[.zl], 0.5)
        // One source at a time: the other calibration never moves the same stick.
        hid.onEvent?(.input(ObjectIdentifier(view), .leftStick(SIMD2(1, 0))))
        XCTAssertEqual(live.left, SIMD2(0, 1))
    }

    /// Two Xbox pads over Bluetooth: each has a hardware identity, and nothing says which view is which.
    func testTwoPadsOfTheSameModelDrawOnceAPressPairsTheirViews() {
        let (service, gc, hid) = makeService()
        let pads = [Handle(), Handle()], views = [Handle(), Handle()]
        let name = "Xbox Wireless Controller"
        for pad in pads {
            gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: name, brand: .xbox)))
        }
        for (index, view) in views.enumerated() {
            hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(view), name: name, brand: .xbox,
                                                       stableID: "hid:\(index)", supportsNavigation: false), claimedByGC: true))
        }
        let cards = service.connectedControllers
        XCTAssertEqual(cards.map(\.stableID), ["hid:0", "hid:1"])
        let one = service.live(for: cards[0].id), two = service.live(for: cards[1].id)

        // Crossed on purpose: the order of connection proves nothing.
        gc.onEvent?(.input(ObjectIdentifier(pads[0]), .button(.a, true)))
        XCTAssertTrue(one.held.isEmpty && two.held.isEmpty, "Nothing is guessed")
        hid.onEvent?(.buttonPressed(ObjectIdentifier(views[1])))
        gc.onEvent?(.input(ObjectIdentifier(pads[0]), .leftStick(SIMD2(0, 1))))
        XCTAssertEqual(two.left, SIMD2(0, 1))
        XCTAssertEqual(one.left, .zero)

        hid.onEvent?(.buttonPressed(ObjectIdentifier(views[0])))
        gc.onEvent?(.input(ObjectIdentifier(pads[1]), .button(.b, true)))
        XCTAssertEqual(one.held, [.b])
        XCTAssertTrue(two.held.isEmpty)
    }

    func testAPadGameControllerCannotReadDrawsFromHID() {
        let (service, gc, hid) = makeService()
        let pad = Handle(), view = Handle()
        let name = "Joy-Con (L)"
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: name, brand: .nintendoSwitch,
                                                  supportsNavigation: false)))
        hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(view), name: name, brand: .nintendoSwitch,
                                                   stableID: "hid:two"), claimedByGC: true))
        let pads = service.connectedControllers
        XCTAssertEqual(pads.map(\.stableID), ["hid:two"])
        let live = service.live(for: pads[0].id)
        hid.onEvent?(.input(ObjectIdentifier(view), .button(.up, true)))
        XCTAssertEqual(live.held, [.up])
    }

    func testADrawingRestsOnceItsHandsAreGone() {
        let live = ControllerLive()
        live.receive(.button(.a, true))
        XCTAssertTrue(live.awake)
        // As when Oort leaves the front: the release never comes.
        live.reset()
        XCTAssertFalse(live.awake)
    }

    func testAPadLosingOneOfItsTwoViewsLetsGo() {
        let (service, gc, hid) = makeService()
        let pad = Handle(), view = Handle()
        let name = "DualSense Wireless Controller"
        gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: name, brand: .playstation)))
        hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(view), name: name, brand: .playstation,
                                                   stableID: "hid:one", supportsNavigation: false), claimedByGC: true))
        let card = service.connectedControllers[0].id
        let live = service.live(for: card)
        gc.onEvent?(.input(ObjectIdentifier(pad), .button(.a, true)))
        XCTAssertEqual(live.held, [.a])
        gc.onEvent?(.disconnected(ObjectIdentifier(pad)))
        XCTAssertEqual(service.connectedControllers.map(\.id), [card])
        XCTAssertTrue(live.held.isEmpty)
    }

    func testASecondPadOfTheSameModelLeavesNoButtonNorNumberLit() {
        let (service, gc, hid) = makeService()
        let pads = [Handle(), Handle()], views = [Handle(), Handle()]
        let name = "Xbox Wireless Controller"
        func connect(_ index: Int) {
            gc.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pads[index]), name: name, brand: .xbox)))
            hid.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(views[index]), name: name, brand: .xbox,
                                                       stableID: "hid:\(index)", supportsNavigation: false), claimedByGC: true))
        }
        connect(0)
        let card = service.connectedControllers[0].id
        let live = service.live(for: card)
        gc.onEvent?(.input(ObjectIdentifier(pads[0]), .button(.a, true)))
        XCTAssertEqual(live.held, [.a])
        service.showPlayerNumbers([card: 1])
        XCTAssertEqual(gc.lights[ObjectIdentifier(pads[0])], .some(1))
        // Its GameController view cannot be told from the new one's: the release will not reach its card.
        connect(1)
        XCTAssertTrue(live.held.isEmpty)
        service.showPlayerNumbers([card: 1])
        XCTAssertEqual(gc.lights[ObjectIdentifier(pads[0])], .some(nil))
    }

    func testTheLightsComeBackWhenTheLastGameCloses() async throws {
        let (service, gc, _) = makeService()
        let pad = Handle()
        let id = ObjectIdentifier(pad)
        gc.onEvent?(.connected(ControllerIdentity(id: id, name: "DualSense Wireless Controller", brand: .playstation)))
        // Oort opens while a game already runs.
        let games = CurrentValueSubject<Int, Never>(1)
        let lights = ControllerPlayerLights()
        lights.watch(service, games: games)
        lights.keyboardOwnsPlayerOne = true
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(gc.lights.isEmpty, "The engine has the lights while a game runs")
        games.send(0)
        XCTAssertEqual(gc.lights[id], .some(2))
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
