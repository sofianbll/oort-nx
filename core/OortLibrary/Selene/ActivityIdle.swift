import Foundation

/// The Activity center when nothing runs: one sentence and one action (`ActivityCenterFocus.Row.idle`). With a game
/// played on this profile, its name and when, and Resume; on the first day, what shows here, and Add a game.
public struct ActivityIdle: Equatable {
    public struct LastGame: Equatable {
        public let id: UUID
        public let name: String
        public let playedAt: Date
    }

    public let lastGame: LastGame?
    /// The saves line shows only with the cloud connected and nothing waiting.
    public let savesUpToDate: Bool

    /// `games` are the visible ones; `lastPlayed` reads the active profile's history (`PlaySessionStore.lastPlayed`).
    public init(games: [(id: UUID, name: String)], lastPlayed: (UUID) -> Date?, savesUpToDate: Bool) {
        lastGame = games.compactMap { game in lastPlayed(game.id).map { LastGame(id: game.id, name: game.name, playedAt: $0) } }
            .max { $0.playedAt < $1.playedAt }
        self.savesUpToDate = savesUpToDate
    }

    public var title: String { L10n.text("Nothing running.") }

    public func detail(now: Date) -> String {
        guard let lastGame else { return L10n.text("Builds, downloads and cloud copies show here.") }
        // « Just now » opens a sentence in the list's own words; in the middle of this one it starts in lowercase.
        let when = LibraryPresentation.relative(lastGame.playedAt, now: now)
        let inSentence = when == L10n.text("Just now") ? when.lowercased() : when
        return L10n.format("Your last game: %@, %@.", [lastGame.name, inSentence])
    }

    /// The button's key and its arguments: the game's name is never translated (`OortButton.arguments`).
    public var actionKey: String { lastGame == nil ? "Add a game" : "Resume %@" }
    public var actionArguments: [String] { lastGame.map { [$0.name] } ?? [] }

    /// The same action as one text, for the A hint.
    public var action: String {
        actionArguments.isEmpty ? L10n.text(actionKey) : L10n.format(actionKey, actionArguments)
    }

    public var footer: String? {
        lastGame != nil && savesUpToDate ? L10n.text("Saves up to date. No build waiting.") : nil
    }
}
