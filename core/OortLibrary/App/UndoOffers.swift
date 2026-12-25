import Foundation
import Observation

/// The last reversible gesture and its way back: a notice shows it, then Activity keeps it until another one
/// replaces it, so nothing that must be read leaves with the notice.
///
/// A gesture can also wait (`offer(_:lasting:…)`): removing a game happens only when its time is up. Until then the
/// notice counts down, Undo cancels it, and anything that ends the offer (the time, another gesture, another profile,
/// quitting) makes it happen. Nothing is done twice and nothing is lost: a crash leaves the game in the library.
@Observable
public final class UndoOffers {
    public struct Offer: Identifiable, Equatable {
        public let id: UUID
        public let message: String
        /// The game the waiting gesture is about (a removal), nil for a gesture already done.
        public let subject: UUID?
        /// The game whose Options it was made in: it shows and answers there too, where every other notice waits.
        public var optionsOf: UUID?
    }

    /// The time left before a waiting gesture happens. It stops while the player is on the notice.
    public struct Countdown: Equatable, Sendable {
        public let total: TimeInterval
        /// While it runs: when the time is up.
        public private(set) var endsAt: Date?
        /// While it is paused: the time that was left.
        public private(set) var pausedLeft: TimeInterval?

        init(total: TimeInterval, now: Date) {
            self.total = total
            endsAt = now.addingTimeInterval(total)
        }

        public var isPaused: Bool { pausedLeft != nil }

        public func left(at now: Date) -> TimeInterval {
            if let pausedLeft { return pausedLeft }
            return max(0, endsAt.map { $0.timeIntervalSince(now) } ?? 0)
        }

        /// The whole seconds shown: 10 until a second has gone, then 9, and 1 in the last second.
        public func seconds(at now: Date) -> Int { Int(left(at: now).rounded(.up)) }

        mutating func pause(at now: Date) {
            guard pausedLeft == nil else { return }
            pausedLeft = left(at: now)
            endsAt = nil
        }

        mutating func resume(at now: Date) {
            guard let pausedLeft else { return }
            endsAt = now.addingTimeInterval(pausedLeft)
            self.pausedLeft = nil
        }
    }

    public private(set) var offer: Offer?
    /// The notice is on screen.
    public private(set) var isShown = false
    /// The waiting gesture's time, nil for a gesture already done.
    public private(set) var countdown: Countdown?
    @ObservationIgnored private var undo: (() -> Void)?
    @ObservationIgnored private var commit: (() -> Void)?
    /// The last other gesture done while a removal waits: its notice comes when the removal is over.
    @ObservationIgnored private var deferred: (offer: Offer, undo: () -> Void)?

    public init() {}

    /// The game a waiting removal is about: its tile stays dimmed and Play is off until the time is up.
    public var pendingSubject: UUID? { countdown == nil ? nil : offer?.subject }

    /// The id of this gesture's offer, which `retract` takes back: the same whether its notice shows now or waits.
    @discardableResult public func offer(_ message: String, optionsOf: UUID? = nil, undo: @escaping () -> Void) -> UUID {
        let next = Offer(id: UUID(), message: message, subject: nil, optionsOf: optionsOf)
        // A removal that waits is final at its time, not before: this gesture's notice waits its turn behind it.
        if commit != nil { deferred = (next, undo) } else { present(next, undo) }
        return next.id
    }

    /// There is a way back to take now: while a game's Options are open (`game`), only one made there.
    public func answers(inOptionsOf game: UUID?) -> Bool { offer.map { game == nil || $0.optionsOf == game } ?? false }

    /// Command Z takes back the last gesture. One made in a game's Options may no longer be the last once its notice
    /// is gone: the Activity center, which names it, still offers it.
    public var answersCommandZ: Bool { offer.map { $0.optionsOf == nil || isShown } ?? false }

    private func present(_ next: Offer, _ undo: @escaping () -> Void) {
        offer = next
        self.undo = undo
        isShown = true
    }

    /// The screen a gesture belonged to is gone: its notice, shown or waiting, goes with it. Only that offer: a
    /// removal that waits, or any other gesture, stays.
    public func retract(_ id: UUID) {
        if deferred?.offer.id == id { deferred = nil }
        else if offer?.id == id, commit == nil { drop() }
    }

    /// The player picked something else for that game: what its Options offered to undo, shown or waiting, goes.
    public func retract(inOptionsOf game: UUID) {
        for made in [deferred?.offer, offer] {
            if let made, made.optionsOf == game { retract(made.id) }
        }
    }

    /// A gesture that happens only when `seconds` have run: `commit` then, or `undo` if the player asks first.
    public func offer(_ message: String, about subject: UUID, lasting seconds: TimeInterval, now: Date = Date(),
                      undo: @escaping () -> Void, commit: @escaping () -> Void) {
        // The notice that waited behind the removal now ending still comes, after this one (PR #61 review).
        let carried = deferred
        finish()
        deferred = carried
        offer = Offer(id: UUID(), message: message, subject: subject)
        countdown = Countdown(total: seconds, now: now)
        self.undo = undo
        self.commit = commit
        isShown = true
    }

    /// Once only: the way back may itself offer another gesture.
    @discardableResult public func perform() -> Bool {
        guard let undo else { return false }
        commit = nil
        clear()
        undo()
        promoteDeferred()
        return true
    }

    /// The notice leaves; a newer one stays. A waiting gesture keeps its notice until its time is up.
    public func hide(_ id: UUID) {
        if offer?.id == id, countdown == nil { isShown = false }
    }

    /// Another profile cannot undo what this one did; a waiting gesture happens first.
    public func drop() {
        finish()
        deferred = nil
        clear()
    }

    /// The player is on the notice (chosen with the controller or keyboard, under the pointer, read by VoiceOver).
    public func pause(at now: Date = Date()) { countdown?.pause(at: now) }

    public func resume(at now: Date = Date()) { countdown?.resume(at: now) }

    /// The time is up: the waiting gesture happens. False while time is left or paused.
    @discardableResult public func finishIfDue(at now: Date = Date()) -> Bool {
        guard let countdown, !countdown.isPaused, countdown.left(at: now) <= 0 else { return false }
        return finish()
    }

    /// The waiting gesture happens now (its time is up, another one replaces it, the app quits); the way back goes.
    @discardableResult public func finish() -> Bool {
        guard let commit else { return false }
        self.commit = nil
        clear()
        commit()
        promoteDeferred()
        return true
    }

    /// The gesture whose notice waited behind a removal gets it now, unless something newer already holds it.
    private func promoteDeferred() {
        guard let waiting = deferred else { return }
        deferred = nil
        guard offer == nil else { return }
        present(waiting.offer, waiting.undo)
    }

    private func clear() {
        offer = nil
        undo = nil
        countdown = nil
        isShown = false
    }
}
