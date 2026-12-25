import Foundation

/// The platform choices come from the visible catalog, not from the current top filter.
public struct SpotlightPlatforms: Equatable {
    public struct Card: Equatable {
        /// nil is All. `.macShortcut` is the Mac platform: the key profiles already hold.
        public let integration: CatalogIntegration?
        public let count: Int
    }

    public let cards: [Card]

    /// `listedGames` is the projection of the active sources, before applying the library query.
    /// Records unknown to this reader are preserved by CatalogDocument, outside that projection.
    public init(listedGames: [CatalogGame], preferredOrder: [CatalogIntegration]) {
        var counts: [CatalogIntegration: Int] = [:]
        var total = 0
        for game in listedGames where !game.isHidden {
            total += 1
            if let platform = Self.platform(of: game) { counts[platform, default: 0] += 1 }
        }
        var ordered = preferredOrder.compactMap { integration in
            counts.removeValue(forKey: integration).map { Card(integration: integration, count: $0) }
        }
        ordered += counts.keys.sorted { $0.rawValue < $1.rawValue }.map { Card(integration: $0, count: counts[$0]!) }
        cards = [Card(integration: nil, count: total)] + ordered
    }

    /// The card that holds a game. A Steam game is a Mac game only when an installation on record has its Mac app, on a
    /// connected disk or not: the AppID names the game, not its system. Without that proof it has no card (nil).
    private static func platform(of game: CatalogGame) -> CatalogIntegration? {
        guard let steam = game.steamGame else { return game.integration }
        return steam.installations.contains { $0.primaryApplication != nil } ? .macShortcut : nil
    }

    /// An absent platform, such as a Steam choice saved by an earlier version, reads as All.
    public func card(for requested: CatalogIntegration?) -> Card {
        cards.first { $0.integration == requested } ?? cards[0]
    }

    /// Scope an already-filtered and sorted result without disturbing its order.
    public func games(_ queried: [CatalogGame], on requested: CatalogIntegration?) -> [CatalogGame] {
        guard let integration = card(for: requested).integration else { return queried }
        return queried.filter { Self.platform(of: $0) == integration }
    }

    public func adjacent(to requested: CatalogIntegration?, by direction: Int) -> Card {
        let index = cards.firstIndex { $0.integration == requested } ?? 0
        return cards[min(max(index + direction.signum(), 0), cards.count - 1)]
    }
}

/// The cursor moves immediately; the row's artwork still belongs to the last settled choice.
public struct SpotlightPlatformPicker: Equatable {
    public private(set) var cursor: CatalogIntegration?
    public private(set) var settled: CatalogIntegration?
    private var initial: CatalogIntegration?

    public var wantsCommit: Bool { cursor != initial }

    public init(_ saved: CatalogIntegration?, in platforms: SpotlightPlatforms) {
        cursor = platforms.card(for: saved).integration
        settled = cursor
        initial = cursor
    }

    @discardableResult
    public mutating func move(by direction: Int, in platforms: SpotlightPlatforms) -> Bool {
        let next = platforms.adjacent(to: cursor, by: direction).integration
        guard next != cursor else { return false }
        cursor = next
        return true
    }

    /// A click on a card.
    public mutating func move(to integration: CatalogIntegration?, in platforms: SpotlightPlatforms) {
        cursor = platforms.card(for: integration).integration
    }

    public mutating func reconcile(in platforms: SpotlightPlatforms) {
        cursor = platforms.card(for: cursor).integration
        settled = platforms.card(for: settled).integration
        initial = platforms.card(for: initial).integration
    }

    public mutating func settle() { settled = cursor }
}
