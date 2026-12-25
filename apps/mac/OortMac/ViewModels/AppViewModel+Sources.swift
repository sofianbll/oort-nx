import AppKit
import OortLibrary

extension AppViewModel {
    var visibleCatalogGames: [CatalogGame] {
        CatalogLibraryProjection.visible(games: catalogGames, sources: catalogSourceConfigurations)
    }
    /// Steam's source is on: Sort and filter offers it, with or without a game.
    var showsSteamFilter: Bool { catalogSourceConfigurations.contains { $0.integration == .steam && $0.isEnabled } }

    /// What the library narrowed to Steam says; nil without that filter.
    @MainActor func steamShelf(_ sources: CatalogSourcesModel?) -> SteamShelf? {
        guard librarySelection.query.source == .steam, let sources else { return nil }
        return SteamShelf(sources.status, listed: visibleCatalogGames.count { $0.integration == .steam },
                          hasHidden: catalogGames.contains { $0.integration == .steam && $0.isHidden })
    }

    /// A choice of Games shown. Leaving Steam also replaces the Steam view a profile was saved on, or it would come
    /// back at each visit; while Steam is off that saved view is left alone.
    @MainActor func showGames(_ item: LibraryMenuItem) {
        guard showsSteamFilter || item != .steam else { return }
        librarySelection.query.show(item)
        if item != .steam, showsSteamFilter, localProfiles?.active?.spotlightPlatform == .steam {
            localProfiles?.rememberSpotlightPlatform(nil, for: playProfile)
        }
    }

    /// The empty shelf's button.
    @MainActor func pressSteamShelf(_ sources: CatalogSourcesModel?) {
        guard let shelf = steamShelf(sources) else { return }
        SoundEffectService.shared.play(.click)
        if shelf.opensSettings { router?.openSettings(.sources) } else { pressSteamReading(sources) }
    }

    /// Refresh Steam or Cancel, as the reading stands when it is pressed.
    @MainActor func pressSteamReading(_ sources: CatalogSourcesModel?) {
        if steamShelf(sources)?.request == .cancelSteamRefresh { sources?.cancel() } else { sources?.refresh() }
    }

    func setCatalogFavorite(_ game: CatalogGame) {
        if toggleLocalFavorite(game.id) { return }
        let removing = catalogGames.first { $0.id == game.id }?.isFavorite == true
        do {
            applyCatalog(try catalogRepository.toggleFavorite(for: game.id))
            if removing { offerFavoriteUndo(game.id) }
        } catch { reportCatalogFailure(error) }
    }
    @discardableResult
    func setCatalogHidden(_ hidden: Bool, game: CatalogGame) -> Bool {
        let hiding = hidden && catalogGames.first { $0.id == game.id }?.isHidden == false
        do {
            applyCatalog(try catalogRepository.setHidden(hidden, for: game.id))
            if hiding { offerHiddenUndo(game.id) }
            return true
        } catch { reportCatalogFailure(error); return false }
    }
    var currentFocusedCatalogGame: CatalogGame? {
        let id: UUID?
        switch router?.route {
        case .detail(let value): id = value
        case .library: id = spotlight.selectedGameID
        case .collection, .profileCollection: id = librarySelection.selectedGameID
        default: id = nil
        }
        guard let id else { return nil }
        return visibleCatalogGames.first { $0.id == id }
    }
}
