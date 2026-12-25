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

    public init(source: Source, canPlay: Bool, hasApp: Bool) {
        self.source = source
        self.canPlay = canPlay
        self.hasApp = hasApp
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
        case .details: return steam ? [.changeArtwork, .changeMetadata, .storePage] : [.changeArtwork]
        case .app: return steam ? [.showInFinder] : hasApp ? [.locateApp, .showInFinder, .removeTile] : [.locateApp, .removeTile]
        }
    }

    /// The picture **Choose image…** changes on an app of this Mac: the one of the screen Options was opened from.
    public static func macAppImage(from origin: GameOptionsOrigin) -> ArtworkSlot {
        origin == .spotlight ? .icon : .cover
    }

    public func title(_ row: GameOptionsRow) -> String {
        switch (source, row) {
        case (.macApp, .play): return L10n.text("Open")
        case (.macApp, .changeArtwork): return L10n.text("Choose image…")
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
        case (.macApp, .play): return L10n.text("The app was moved. Choose it at its new location.")
        case (.macApp, .locateApp) where !hasApp: return L10n.text("The app was moved. Choose it at its new location.")
        case (.macApp, .changeArtwork): return L10n.text("Your own picture.")
        case (.steam, .play) where canPlay: return L10n.text("Start the game through Steam.")
        // The words of the game's page for the same refusal.
        case (.steam, .play): return L10n.text("Refresh the Steam source or check the installation in Steam.")
        case (.steam, .showInFinder) where !hasApp: return L10n.text("Refresh the Steam source or check the installation in Steam.")
        case (.steam, .changeArtwork): return L10n.text("Cover, background, icon and logo, from Steam, online sources or a file.")
        case (.steam, .storePage): return L10n.text("Open the game’s Steam store page.")
        default:
            return GameOptionsPresentation(supportsRenderScale: false, isPlayable: false, sourcesDetached: false).about(row)
        }
    }
}
