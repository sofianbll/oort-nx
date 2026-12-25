import Foundation

/// The All settings sections every game has. A Switch game adds its own around them.
public enum CatalogOptionsSection: CaseIterable, Equatable, Sendable {
    case general, details, app
}

/// Options of a game nxnative does not build: a Steam game or an app of this Mac. The panel, the sections and
/// the input are a Switch game's; only the actions follow the source. What a source can do is fixed by its
/// record's payload: `CatalogRepository` and `CatalogGame` refuse an nxnative change on it (`wrongIntegration`).
public struct CatalogOptionsPresentation: Equatable, Sendable {
    public enum Source: Equatable, Sendable { case steam, macApp }

    public let source: Source
    /// Steam: one available, recognized installation in an enabled source. Mac app: still where its tile says.
    public let canPlay: Bool
    /// The app was found, so Finder has something to reveal.
    public let hasApp: Bool
    /// Mac app: the page the player linked, and whether its title was ever sent to a source.
    public let match: GameMatch?
    public let wasSearched: Bool
    /// Mac app: what its page holds and where each part came from.
    public let choices: MacAppChoices?

    public init(source: Source, canPlay: Bool, hasApp: Bool, match: GameMatch? = nil, wasSearched: Bool = false,
                choices: MacAppChoices? = nil) {
        self.source = source
        self.choices = choices
        self.canPlay = canPlay
        self.hasApp = hasApp
        self.match = match
        self.wasSearched = wasSearched
    }

    /// The short panel. All settings closes it, as for a Switch game.
    public func quickRows(origin: GameOptionsOrigin) -> [GameOptionsRow] {
        switch source {
        case .steam: return origin == .spotlight ? [.play, .move, .favorite, .hidden] : [.play, .favorite, .hidden]
        // An app that moved cannot open: finding it again takes the first place.
        case .macApp: return [hasApp ? .play : .locateApp, .favorite, .hidden]
        }
    }

    public func rows(_ section: CatalogOptionsSection, origin: GameOptionsOrigin) -> [GameOptionsRow] {
        let steam = source == .steam
        switch section {
        case .general: return steam ? quickRows(origin: origin) : [.play, .favorite, .hidden]
        case .details: return steam ? [.changeArtwork, .changeMetadata, .storePage]
            : [.identifyGame, .changeMetadata, .changeArtwork, .changeBackground]
        case .app: return steam ? [.showInFinder] : hasApp ? [.locateApp, .showInFinder, .removeTile] : [.locateApp, .removeTile]
        }
    }

    public func title(_ row: GameOptionsRow) -> String {
        switch (source, row) {
        case (.macApp, .play): return L10n.text("Open")
        case (.macApp, .changeMetadata): return L10n.text("Choose the information…")
        case (.macApp, .changeArtwork): return L10n.text("Choose the icon…")
        case (_, .identifyGame) where match != nil: return L10n.text("Correct the match")
        default: return row.title
        }
    }

    /// Dim rows still take focus; their action explains a refusal or leads to the fix.
    public func isDimmed(_ row: GameOptionsRow) -> Bool {
        switch row {
        case .play: return !canPlay
        case .showInFinder: return !hasApp
        default: return false
        }
    }

    public func about(_ row: GameOptionsRow) -> String? {
        switch (source, row) {
        case (.macApp, .play) where canPlay: return L10n.text("Open the app on this Mac.")
        case (.macApp, .play), (.macApp, .locateApp) where !hasApp:
            return L10n.text("The app was moved. Choose it at its new location.")
        case (.macApp, .changeMetadata) where choices?.information != nil: return choices?.information
        case (.macApp, .changeArtwork) where choices != nil: return choices?.icon
        case (.macApp, .changeBackground) where choices != nil: return choices?.background
        case (_, .identifyGame):
            if let match { return [match.title, match.isWindows ? "Windows" : L10n.text("Mac"), match.source.name].joined(separator: " · ") }
            return L10n.text(wasSearched ? "Not identified yet. You can open the app without it."
                : "Not identified yet. You can open the app without it. No title was sent.")
        case (.steam, .play): return L10n.text("Start the game through Steam.")
        case (.steam, .changeArtwork): return L10n.text("Cover, background, icon and logo, from Steam, online sources or a file.")
        case (.steam, .storePage): return L10n.text("Open the game’s Steam store page.")
        default:
            return GameOptionsPresentation(supportsRenderScale: false, isPlayable: false, sourcesDetached: false).about(row)
        }
    }
}
