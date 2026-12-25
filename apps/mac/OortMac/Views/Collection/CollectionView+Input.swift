import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter

/// Collection's controller, keyboard and pointer input.
extension CollectionView {
    func handle(_ action: GamepadAction) {
        if router.sortMenu != nil {
            var next = router.sortMenu
            LibrarySortMenu.handle(action, in: LibraryMenuItem.all(steam: viewModel.showsSteamFilter, in: sortedQuery),
                                   focused: &next, choose: choose)
            router.sortMenu = next
            return
        }
        if integrationBar != nil, profileCard == nil,
           router.handleIntegrationBar(action, profileFocused: &profileFocused, hasProfile: profile != nil) { return }
        if profileFocused {
            switch action {
            case .confirm: SpotlightTopBar.openProfile(); return
            case .navigateDown, .cancel: profileFocused = false; return
            default: profileFocused = false
            }
        }
        var moved = false
        switch action {
        case .navigateLeft, .navigateRight, .tabPrevious, .tabNext:
            if showsEmptyActions, action == .navigateLeft || action == .navigateRight {
                let next = action == .navigateRight
                moved = importFocused != next
                importFocused = next
                break
            }
            let step = action == .navigateLeft || action == .tabPrevious ? -1 : 1
            if profileCard == nil, action == .tabPrevious || action == .tabNext {
                setFilter(filter.shifted(by: step, in: settings.settings.libraryTabs))
                return
            }
            let before = viewModel.librarySelection.selectedGameID
            let ids = games.map(\.id)
            moved = viewModel.librarySelection.moveIDs(ids, by: step) != before
        case .navigateUp:
            if profile != nil, profileCard == nil {
                profileFocused = true
                SoundEffectService.shared.play(.focus)
            }
        case .navigateDown: break
        case .jumpToStart, .jumpToEnd:
            let before = viewModel.librarySelection.selectedGameID
            let ids = games.map(\.id)
            moved = viewModel.librarySelection.jumpIDs(ids, toEnd: action == .jumpToEnd) != before
        case .rightStickPress:
            if profileCard == nil { openSort() }
        case .confirm:
            if let record = selectedCatalogGame {
                activateCatalog(record)
            } else if showsSteamShelf {
                viewModel.pressSteamShelf(steamSource)
            } else if showsEmptyActions {
                SoundEffectService.shared.play(.click)
                if importFocused { viewModel.importExistingBuilds() }
                else { router.openAddGame() }
            }
        case .secondaryAction:
            // A Steam game's details are its Spotlight page; Collection has no Details screen for it.
            if let game = selectedGame, game.isPlayableLocally || cloud.downloadItem(for: game) != nil
                || game.isCloudSourcePlaceholder && viewModel.gamesWithFilesHere.contains(game.id) {
                router.showDetail(game.id)
            }
        case .contextAction:
            if let record = selectedCatalogGame, record.macShortcut != nil {
                viewModel.macShortcuts.showTileOptions(record)
                return
            }
            if let steam = selectedCatalogGame, steam.integration == .steam {
                SoundEffectService.shared.play(.click)
                viewModel.openSteamOptions(steam, from: .collection)
                return
            }
            if let game = selectedGame { viewModel.openGameOptions(game, from: .collection) }
        case .cancel:
            router.back()
        case .view:
            if profileCard == nil, settings.settings.viewButtonSwitches { router.setInitialRoute(.library) }
        case .search, .browseSearch:
            if profileCard == nil { router.isSearchPresented = true }
        case .menu:
            router.isMenuPresented = true
        case .menuHold:
            router.openSettings(.startUp)
        case .profiles, .controlCenter, .fullMenu, .notice:
            break // The shell owns the picker.
        }
        if moved { SoundEffectService.shared.play(.focus) }
    }

    func activateCatalog(_ record: CatalogGame) {
        router.integrationBarFocused = false
        if let native = record.nxnativeGame { play(native) }
        else if viewModel.engine.supports(record.integration) { SoundEffectService.shared.play(.click); viewModel.pressPlay(record) }
        else { SoundEffectService.shared.play(.click); router.showDetail(record.id) }
    }

    /// A on a cover: the main button's step, as on Spotlight and Details (download, play, build or attach sources).
    func play(_ game: PortedGame) {
        // Its removal waits for the Undo time: the dimmed cover does nothing, without a click.
        guard viewModel.undoOffers.pendingSubject != game.id else { return }
        if cloud.downloadItem(for: game) != nil {
            SoundEffectService.shared.play(.click)
            viewModel.downloadCloudGame(game)
        } else if viewModel.primaryStep(for: game) == .play {
            SoundEffectService.shared.play(.click)
            viewModel.launchGame(game)
        } else {
            viewModel.runPrimaryRepair(game) { router.openAddGame() }
        }
    }

    // MARK: - Keyboard

    func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel]) { event in
            // An alert or sheet owns Return and Esc; consuming them here would
            // replay the action that raised the alert.
            guard !router.isMenuPresented,
                  !NativeMenuCommands.shared.isTracking,
                  !router.isSearchPresented,
                  router.route.isCollection,
                  viewModel.cloudLibraryGameID == nil,
                  viewModel.alertMessage == nil, viewModel.settingsNotice == nil,
                  !viewModel.isGameOptionsOpen,
                  viewModel.gameToClose == nil,
                  viewModel.gameToRemove == nil,
                  !viewModel.shellDialogOwnsInput,
                  !viewModel.isWelcomeOpen,
                  !viewModel.showSetupCheck,
                  !router.isScreenshotViewerOpen,
                  let window = event.window,
                  !window.isSheet,
                  window.attachedSheet == nil,
                  NSApp.modalWindow == nil,
                  !(window.firstResponder is NSText) else { return event }
            if event.type == .scrollWheel { return scrollRail(with: event) ? nil : event }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option])
            guard modifiers.isEmpty else { return event }
            let action: GamepadAction
            switch event.keyCode {
            case 123: action = .navigateLeft
            case 124: action = .navigateRight
            case 125 where router.sortMenu != nil || profileFocused || router.integrationBarFocused: action = .navigateDown
            case 126: action = .navigateUp
            case 36, 49, 76: action = .confirm
            case 53: action = .cancel
            case 7: action = .secondaryAction   // X
            case 16: action = .contextAction    // Y
            case 12: action = .tabPrevious      // Q
            case 14: action = .tabNext          // E
            case 1, 99: action = .rightStickPress  // S, or F3 where Mission Control leaves it
            default: return event
            }
            handle(action)
            return nil
        }
    }

    /// Nothing else scrolls here, so the wheel moves the row like the fingers do.
    private func scrollRail(with event: NSEvent) -> Bool {
        guard router.sortMenu == nil, !profileFocused, !router.integrationBarFocused, !games.isEmpty,
              let delta = RailScroll.delta(x: event.scrollingDeltaX, y: event.scrollingDeltaY, verticalToo: true) else { return false }
        let steps = rail.steps(delta, precise: event.hasPreciseScrollingDeltas, began: event.phase == .began,
                               pitch: canvas.u(CollectionRow.pitch), at: event.timestamp)
        for _ in 0..<abs(steps) { handle(steps < 0 ? .navigateLeft : .navigateRight) }
        return true
    }

    func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}
