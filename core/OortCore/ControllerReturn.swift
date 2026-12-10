import Foundation

/// When a controller may bring Oort NX back to the front: only after Oort NX itself sent the player elsewhere, only
/// from that place, and only by holding one button. The time and the app in front come from the caller, so the rule
/// stays deterministic.
public struct ControllerReturn {
    /// Twice a hold inside Oort NX: a press meant for the other app never brings it back.
    public static let holdTime: TimeInterval = 1
    /// How long the place Oort NX opened may take to come forward. Later, something else took the front.
    public static let openingTime: TimeInterval = 15

    private enum Trip { case home, leaving(since: TimeInterval), away }
    private var trip = Trip.home
    private var place: String?
    private var hold = HoldDetector(threshold: Self.holdTime)

    public init() {}

    /// True from the exit to the return: the controller is heard in the background only then.
    public var listens: Bool {
        if case .home = trip { return false }
        return true
    }

    /// Oort NX opened a page, a folder or an app.
    public mutating func sentOut(at time: TimeInterval) {
        cameBack()
        trip = .leaving(since: time)
    }

    /// Another app came to the front. The first one is where the player was sent.
    public mutating func cameForward(_ app: String) {
        if listens, place == nil { place = app }
    }

    public mutating func lostFront(at time: TimeInterval) {
        guard case .leaving(let since) = trip else { return }
        if time - since <= Self.openingTime { trip = .away } else { cameBack() }
    }

    /// Oort NX is in front again, however it got there.
    public mutating func cameBack() {
        trip = .home
        place = nil
        hold.reset()
    }

    /// The player is still where Oort NX sent them.
    public func isAway(in app: String?) -> Bool {
        guard case .away = trip, let place else { return false }
        return app == place
    }

    public mutating func press(at time: TimeInterval) {
        if case .away = trip { hold.press(at: time) }
    }

    public mutating func release() { hold.reset() }

    /// True once, when the button was held long enough and the player is still there.
    public mutating func returns(at time: TimeInterval, from app: String?) -> Bool {
        hold.tick(at: time) == .hold && isAway(in: app)
    }
}
