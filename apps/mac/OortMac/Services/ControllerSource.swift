import Foundation
import OortLibrary

struct ControllerIdentity: Equatable {
    let id: ObjectIdentifier
    let name: String?
    let brand: GamepadBrand
    var symbols: [PromptButton: String] = [:]
    var stableID: String? = nil
    var supportsNavigation = true
    /// HID says it; GameController does not (its twin in HID does, when the roster can pair them).
    var transport: ControllerTransport? = nil

    var modelKey: String? {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return nil }
        return name.lowercased()
    }
}

enum ControllerTransport: Equatable {
    case usb, bluetooth

    /// `kIOHIDTransportKey`: "USB", "Bluetooth", "Bluetooth Low Energy"; anything else is not said.
    init?(hid value: String?) {
        guard let value = value?.lowercased() else { return nil }
        if value.hasPrefix("bluetooth") { self = .bluetooth } else if value == "usb" { self = .usb } else { return nil }
    }
}

struct ControllerStatus: Equatable {
    var batteryLevel: Float?
    var isCharging: Bool?
    var canIdentifyWithLights = false
    var canIdentifyWithRumble = false
}

struct ConnectedController: Identifiable, Equatable {
    let id: String
    let name: String?
    let kind: GamepadBrand
    let modelKey: String?
    let identity: Identity
    let status: ControllerStatus
    var transport: ControllerTransport? = nil

    enum Identity: Equatable {
        case hardware(String)
        case sameModelCannotTellApart
    }

    var stableID: String? {
        if case let .hardware(id) = identity { return id }
        return nil
    }
}

enum ControllerSourceEvent {
    case connected(ControllerIdentity, claimedByGC: Bool = false)
    case disconnected(ObjectIdentifier)
    case input(ObjectIdentifier, ControllerInputChange)
    case buttonPressed(ObjectIdentifier)
    /// How far a trigger is pulled, from 0 to 1, for the drawing only: navigation reads the press.
    case trigger(ObjectIdentifier, ControllerButton, Float)
}

/// Sources are started and stopped on the main thread and deliver events there.
protocol ControllerSource: AnyObject {
    var onEvent: ((ControllerSourceEvent) -> Void)? { get set }
    func start()
    func stop()
    func refresh()
    var preferredID: ObjectIdentifier? { get }
    /// Pads the source reads at once: the one that takes over, and only that, is announced here.
    func prefer(_ id: ObjectIdentifier)
    @discardableResult func select(_ id: ObjectIdentifier?) -> Bool
    func observe(_ ids: Set<ObjectIdentifier>)
    func status(_ id: ObjectIdentifier) -> ControllerStatus
    func identify(_ id: ObjectIdentifier) -> Bool
    /// The player number on the controller's lights; nil turns them off. Only players 1 to 4 have lights.
    func showPlayer(_ id: ObjectIdentifier, _ number: Int?)
    /// Whether the presses made while another app is in front are delivered.
    func listenInBackground(_ on: Bool)
}

extension ControllerSource {
    func refresh() {}
    var preferredID: ObjectIdentifier? { nil }
    func prefer(_ id: ObjectIdentifier) {}
    func select(_ id: ObjectIdentifier?) -> Bool { false }
    func observe(_ ids: Set<ObjectIdentifier>) {}
    func status(_ id: ObjectIdentifier) -> ControllerStatus { .init() }
    func identify(_ id: ObjectIdentifier) -> Bool { false }
    func showPlayer(_ id: ObjectIdentifier, _ number: Int?) {}
    func listenInBackground(_ on: Bool) {}
}
