import Foundation

/// The controllers connected before a game, each at the place the game will give it, and the plan that says so.
///
/// A game keeps a place for a controller it recognizes (`DM_PAD_ORDER`, `pad_slots.h`) and seats the others itself, at
/// the lowest free places. One of those alone can only take the lowest; two or more go there in an order nobody outside
/// the game knows, so they have no number here.
public struct PlayerSeating: Equatable, Sendable {
    public struct Seat: Equatable, Sendable {
        public let controllerID: String
        /// nil: the game chooses.
        public let number: Int?
    }

    /// The numbered seats first, then the ones the game chooses. Past eight players, a controller has no seat.
    public let seats: [Seat]
    /// The plan to start the game with, nil when there is nothing to keep.
    public let plan: PlayerPlan?
    /// The plan these places come from: the saved one or, after a trade, the one the trade made.
    public let source: PlayerPlan?
    /// `source` as the game follows it with these controllers, for the names: somebody is always player 1
    /// (`PlayerPlan.inEffect`).
    public let followed: PlayerPlan?
    private let connected: [ConnectedPlayerController]
    private let recognized: Set<String>
    private let keyboardOwnsPlayerOne: Bool

    /// `recognized` holds the ids of the controllers the game can tell apart when it opens.
    public init(_ connected: [ConnectedPlayerController], recognized: Set<String>, plan source: PlayerPlan?,
                keyboardOwnsPlayerOne: Bool = false) {
        let known = Set(connected.filter { $0.stableID != nil && recognized.contains($0.id) }.map(\.id))
        let told = connected.map { known.contains($0.id) ? $0 : .init(id: $0.id, modelKey: $0.modelKey) }
        let followed = source?.inEffect(for: told, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let places = ControllerPlayerNumbers.assign(told, plan: followed, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let gameSeats = connected.filter { !known.contains($0.id) && places[$0.id] != nil }.map(\.id)
        let chosenByTheGame = gameSeats.count > 1 ? gameSeats : []
        seats = places.filter { !chosenByTheGame.contains($0.key) }.sorted { $0.value < $1.value }
            .map { Seat(controllerID: $0.key, number: $0.value) }
            + chosenByTheGame.map { Seat(controllerID: $0, number: nil) }
        let seated = PlayerPlan.seating(connected, recognized: known, numbers: places, in: followed)
        plan = source == nil && seated.slots.isEmpty ? nil : seated
        self.source = source
        self.followed = followed
        self.connected = connected
        self.recognized = known
        self.keyboardOwnsPlayerOne = keyboardOwnsPlayerOne
    }

    /// Two controllers trade places, each person with theirs. nil when the game would not play with that order.
    /// `active` is who uses Oort now, player 1 when the plan names nobody there.
    public func trading(_ one: String, with other: String, active: UUID? = nil) -> PlayerSeating? {
        var wanted = Dictionary(uniqueKeysWithValues: seats.map { ($0.controllerID, $0.number) })
        let numbers = wanted.compactMapValues { $0 }
        guard one != other, let first = numbers[one], let second = numbers[other] else { return nil }
        wanted[one] = second
        wanted[other] = first
        let next = PlayerSeating(
            connected, recognized: recognized,
            plan: .seating(connected, recognized: recognized, numbers: numbers, in: followed, trading: (first, second), active: active),
            keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return Dictionary(uniqueKeysWithValues: next.seats.map { ($0.controllerID, $0.number) }) == wanted ? next : nil
    }
}
