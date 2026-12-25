import SwiftUI
import AppKit
import OortLibrary

/// Selection: appearing, filter and library changes, and keeping the selected game in the row.
extension SpotlightView {
    // MARK: - Selection

    func mutate(_ change: (inout SpotlightState) -> Void) {
        var state = viewModel.spotlight
        change(&state)
        if viewModel.spotlight.focus == .row, state.focus != .row {
            router.integrationBarFocused = false
            profileFocused = false
        }
        if state != viewModel.spotlight { viewModel.spotlight = state }
    }

    func appear() {
        installKeyMonitor()
        router.isSearchPresented = false
        store.preloadCachedStoreMetadata()
        if !viewModel.spotlight.startingTabApplied {
            mutate { $0.startingTabApplied = true }
            viewModel.librarySelection.query.filter = LibraryFilter(startingTab: settings.settings.startingTab)
        }
        openSteamFilter()
        if let platform = router.takeIntegrationLibraryPlatform() {
            if platform == .steam { showSteam() } else {
                platformChoice = platform
                viewModel.librarySelection.query.filter = .all
                viewModel.librarySelection.query.source = nil
            }
        }
        hadGames = !viewModel.visibleCatalogGames.isEmpty
        reconcile()
        selectionChanged()
        consumePendingMove()
        consumePendingSelect()
    }

    /// Selects the item whose Move was requested and lifts it.
    func consumePendingMove() {
        guard let key = router.pendingSpotlightMove else { return }
        router.pendingSpotlightMove = nil
        if key.hasPrefix("game:"), let id = UUID(uuidString: String(key.dropFirst("game:".count))) {
            showPlatformContaining(id)
        }
        if !items.contains(where: { $0.key == key }) {
            viewModel.librarySelection.query.source = nil   // The cards are not in Steam's row.
            if filter != .all { viewModel.librarySelection.query.filter = .all }
        }
        let items = self.items
        guard let item = items.first(where: { $0.key == key }) else { return }
        cardMenu = nil
        mutate { state in
            state.cancelLift()
            state.select(item)
            state.beginLift(in: items)
        }
        SoundEffectService.shared.play(.click)
    }

    func gamesChanged() {
        store.preloadCachedStoreMetadata()
        // The whole library, not the filtered row: a filter change never
        // counts as "the library arrived".
        let hasGames = !viewModel.visibleCatalogGames.isEmpty
        // The library loads after the first frame: a card picked while it was
        // empty gives way to the restored (or first) game.
        if !hadGames, hasGames, case .card = selectedItem {
            mutate { $0.selectedKey = nil }
        }
        hadGames = hasGames
        reconcile()
        if selectedItem == .card(.mods) { openStore() }
    }

    func reconcile() {
        if platformPicker != nil { platformPicker?.reconcile(in: platforms(in: viewModel.visibleCatalogGames)) }
        // The lifted tile vanished (library reload, settings change): put it back.
        if let lifted = viewModel.spotlight.lift?.key, !items.contains(where: { $0.key == lifted }) {
            mutate { $0.cancelLift() }
        }
        // The games are in, or the filter has left: the focus steps back to the row it stood beside.
        if viewModel.spotlight.focus == .steamReading, steamShelf?.isEmpty != true { mutate { $0.focus = .row } }
        let preferred = settings.settings.restoreLastGame ? settings.lastSelectedGameID : nil
        let items = self.items
        mutate { $0.reconcile(with: items, preferredGameID: preferred) }
    }

    func setFilter(_ next: LibraryFilter) {
        guard next != filter else { return }
        viewModel.librarySelection.query.filter = next
        mutate { $0.focus = .row }
        reconcile() // Same frame: the selection is never missing from the row.
        SoundEffectService.shared.play(.tabSwitch)
    }

    func openSort() {
        guard platformPicker == nil, [.row, .steamReading].contains(viewModel.spotlight.focus), !viewModel.spotlight.isLifted,
              cardMenu == nil, viewer == nil, achievementsScreen == nil,
              !router.overlayHasHints(viewModel) else { return }
        router.sortMenu = .sort(settings.settings.librarySort)
    }

    func choose(_ item: LibraryMenuItem) {
        router.sortMenu = item
        switch item {
        case .sort(let sort): settings.settings.librarySort = sort
        case .played:
            viewModel.showGames(item)
            reconcile() // Same frame: the selection is never missing from the row.
        case .steam: showSteam()
        case .steamReading: viewModel.pressSteamReading(steamSource)
        }
        SoundEffectService.shared.play(.tabSwitch)
    }

    /// Steam's games are a filter of All, whatever the tab: on the first one, or on what the reading says.
    private func showSteam() {
        guard viewModel.showsSteamFilter, source != .steam || filter != .all else { return }
        platformChoice = nil
        viewModel.showGames(.steam)
        mutate { $0.selectedKey = nil }
        reconcile()
        focusSteamReading()
    }

    /// The button beside the row, while it stands there.
    @discardableResult
    func focusSteamReading() -> Bool {
        guard steamShelf?.isEmpty == true, selectedItem == .platform, viewModel.spotlight.focus == .row else { return false }
        mutate { $0.focus = .steamReading }
        return true
    }

    /// The Steam filter in force, chosen before another screen or in Collection, opens All; the platform the profile
    /// saved stays saved. A profile saved on the Steam card of an earlier version opens All with the
    /// filter too. Steam off: All, and that saved view waits.
    func openSteamFilter() {
        let chosen = viewModel.librarySelection.query.source == .steam
        guard viewModel.showsSteamFilter, chosen || platformChoice == .steam else { return }
        platformChoice = nil
        if !chosen { viewModel.showGames(.steam) }
    }

    func selectionChanged() {
        if selectedItem == .card(.mods) { openStore() } else { storeHost.close() }
        updateModsBackdrop()
        // A Steam game is a game too: moving to or from it keeps the art until the next arrives, never the wallpaper.
        artRule.select(viewModel.spotlight.selectedKey, isGame: selectedGame != nil || selectedCatalogGame?.integration == .steam)
        reloadMods()
        startModsOnline(viewModel.spotlight.focus)
        let game = selectedGame
        if let id = game?.id ?? selectedCatalogGame?.id { settings.rememberLastSelectedGame(id) }
        loadAchievements()
        if let game { store.loadStoreMetadata(for: game) }
    }
}
