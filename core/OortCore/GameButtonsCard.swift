import Foundation

/// Whether a game's buttons have been shown for each controller model.
public struct GameButtonsCard: Codable, Equatable, Sendable {
    public struct Player: Equatable, Sendable {
        public let number: Int
        public let model: String?
        public let needsTranslation: Bool

        public init(number: Int, model: String?, needsTranslation: Bool) {
            self.number = number
            self.model = model
            self.needsTranslation = needsTranslation
        }
    }

    private var shown: [String: Set<UUID>] = [:]
    private var stopped: Set<String> = []

    public init() {}

    /// Returns the tabs still to be introduced, in the order they appear.
    public func players(toShowIn game: UUID, among players: [Player]) -> [Int] {
        players.compactMap { player in
            guard player.needsTranslation, let model = player.model, !model.isEmpty,
                  !stopped.contains(model), shown[model]?.contains(game) != true else { return nil }
            return player.number
        }
    }

    public mutating func markShown(game: UUID, model: String) { shown[model, default: []].insert(game) }

    /// A model can be opted out for every game without affecting the other models.
    public mutating func stop(model: String) { stopped.insert(model) }
}
