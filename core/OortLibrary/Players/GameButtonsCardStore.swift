import Foundation
import OortCore

/// Remembers the card on this Mac, shared across local profiles.
@MainActor public struct GameButtonsCardStore {
    static let storageKey = "NXLibrary_GameButtonsCard"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults) { self.defaults = defaults }

    public var card: GameButtonsCard {
        guard let data = defaults.data(forKey: Self.storageKey) else { return GameButtonsCard() }
        return (try? JSONDecoder().decode(GameButtonsCard.self, from: data)) ?? GameButtonsCard() // ignored: a bad hint preference only shows the card again
    }

    public func markShown(game: UUID, model: String) { update { $0.markShown(game: game, model: model) } }

    public func stop(model: String) { update { $0.stop(model: model) } }

    private func update(_ change: (inout GameButtonsCard) -> Void) {
        var next = card
        change(&next)
        guard let data = try? JSONEncoder().encode(next) else { return } // ignored: a hint that couldn't be recorded can be shown again
        defaults.set(data, forKey: Self.storageKey)
    }
}
