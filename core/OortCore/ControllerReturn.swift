import Foundation

/// When a controller may bring Oort NX back to the front: only after Oort NX itself sent the player to an app it names,
/// only from that app, and only by holding one button. The time and the app in front come from the caller, so the rule
/// stays deterministic. A game is never named, so no game is ever left.
public struct ControllerReturn {
    /// Twice a hold inside Oort NX: a press meant for the other app does not bring it back.
    public static let holdTime: TimeInterval = 1
    /// How long the app Oort NX opened may take to come forward. Later, something else took the front.
    public static let openingTime: TimeInterval = 15

    private enum Trip { case home, sent(to: String, at: TimeInterval), away(in: String) }
    private var trip = Trip.home
    private var hold = HoldDetector(threshold: Self.holdTime)

    public init() {}

    /// The app the player was sent to, once Oort NX is behind: the controller is heard in the background only then.
    public var place: String? {
        if case .away(let app) = trip { return app }
        return nil
    }

    public var hasDestination: Bool {
        if case .home = trip { return false }
        return true
    }

    public mutating func sentOut(to app: String, at time: TimeInterval) {
        cameBack()
        trip = .sent(to: app, at: time)
    }

    public mutating func frontChanged(to app: String?, at time: TimeInterval) {
        switch trip {
        case .sent(let destination, let since):
            guard app == destination, (0...Self.openingTime).contains(time - since) else { cameBack(); return }
            trip = .away(in: destination)
        case .away(let destination) where app != destination:
            cameBack()
        default: break
        }
    }

    /// Oort NX is in front again, however it got there.
    public mutating func cameBack() {
        trip = .home
        hold.reset()
    }

    public mutating func press(at time: TimeInterval) {
        if place != nil { hold.press(at: time) }
    }

    /// Let go, unplugged, or another app came forward: the hold starts over.
    public mutating func release() { hold.reset() }

    /// True once, when the button was held long enough and the player is where Oort NX sent them.
    public mutating func returns(at time: TimeInterval, from app: String?) -> Bool {
        hold.tick(at: time) == .hold && isAway(in: app)
    }

    public func returnsAfterSignIn(succeeded: Bool, browser: String, front: String?) -> Bool {
        succeeded && front == browser && isAway(in: front)
    }

    func isAway(in app: String?) -> Bool {
        guard let place else { return false }
        return app == place
    }
}
