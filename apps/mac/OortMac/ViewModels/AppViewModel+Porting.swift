import AppKit
import OortLibrary
import NxnativeAdapter

/// What the home shows of the porting: the tile look, the pills and the time line.
extension AppViewModel {
    /// The game being ported now, if any.
    var portingGameID: UUID? { isBuilding ? currentBuildGameID : nil }

    /// The build of this game was accepted, and its checks run before it starts.
    func isCheckingBuild(of game: PortedGame) -> Bool {
        isCheckingCloudBuild && porting.checkingCloudBuild?.id == game.id
    }

    func portingTileLook(_ game: PortedGame) -> PortingTileLook {
        let checking = !isBuilding && isCheckingBuild(of: game)
        return PortingTileLook.make(game: game, portingGameID: checking ? game.id : portingGameID,
                                    progress: checking ? PortingProgress() : portingProgress,
                                    resting: restingTileLook(game))
    }

    /// The Porting pill and its tile show the porting. While its checks run there is nothing to show there yet.
    func showPorting(_ game: PortedGame) {
        guard !isCheckingBuild(of: game) else { return }
        router?.openAddGame()
    }

    private func restingTileLook(_ game: PortedGame) -> PortingTileLook {
        let state = cloudLibrary.states[game.id]
        func inCloud(_ item: CloudLibraryItem) -> Bool? {
            guard cloudLibrary.archive != nil else { return false }
            guard !cloudLibrary.hasCloudReadFailure else { return nil }
            switch state?.copy(item) {
            case .cloudOnly: return true
            case .notInCloud: return false
            default: return cloudLibrary.catalogChecked ? false : nil
            }
        }
        let older = installedVersions[game.id]?.isOlder == true
        let playable = game.isPlayableLocally
        let pending = cloudLibrary.downloadItem(for: game)
        let filesInCloud: Bool? = playable ? older && engineUpdateFilesInCloud(for: game)
            : pending == .sources ? true : inCloud(.sources)
        return .resting(playable: playable, appInCloud: pending == .app ? true : inCloud(.app),
                        filesHere: gamesWithFilesHere.contains(game.id),
                        filesInCloud: filesInCloud, engineIsOlder: older)
    }

    var cloudOnlyGameIDs: Set<UUID> {
        Set(libraryGames.lazy.filter { !self.gamesWithFilesHere.contains($0.id) &&
            self.cloudLibrary.downloadItem(for: $0) != nil }.map(\.id))
    }

    func queryLibrary(_ query: LibraryQuery, history: PlayHistory) -> [CatalogGame] {
        query.applyCatalog(to: visibleCatalogGames, history: history,
                           cloudOnly: query.filter == .cloud ? cloudOnlyGameIDs : [])
    }

    func engineDetail(for game: PortedGame) -> String {
        let version = installedVersions[game.id] ?? .unknown
        return version.detail(filesAvailable: gamesWithFilesHere.contains(game.id) || engineUpdateFilesInCloud(for: game))
    }

    private func engineUpdateFilesInCloud(for game: PortedGame) -> Bool {
        guard cloudLibrary.archive != nil, let state = cloudLibrary.states[game.id] else { return false }
        if state.referenceSources != nil { return true } // The reference lookup verifies every required file.
        guard let sources = state.sources ?? state.sourceAvailability, !sources.files.isEmpty,
              Set(sources.files.map(\.url)) == Set(game.sources.map(\.url)) else { return false }
        // Availability can be mixed: files already here need not also have a remote copy.
        return sources.files.allSatisfy { file in
            file.state != .newerOnThisMac && (file.localBytes != nil || file.state == .cloudOnly)
        }
    }

    /// A refused build as a notice: the cause in the title, the one button that repairs it, and Back. A notice already
    /// open keeps the screen; the refusal waits as the generic alert.
    func showBuildRefusal(_ refusal: BuildRefusal) {
        guard settingsNotice == nil else { alertMessage = refusal.message; return }
        let action = refusal.action
        guard let title = action.title, action != .none else {
            showSettingsNotice(title: refusal.title, message: refusal.message)
            return
        }
        showSettingsNotice(title: refusal.title, message: refusal.message, actionTitle: title, primaryFirst: true) { [weak self] in
            guard let self, let router = self.router else { return }
            self.porting.performFailureAction(action, router: router)
        }
    }

    /// Where the game stands: the one computation its pills and its main button come from.
    func lifecycle(for game: PortedGame) -> GameLifecycle {
        // Build can fetch the game files from the cloud first, whether the app or only the files are missing.
        GameLifecycle.observing(game, fetchesSources: canCheckCloudSources(for: game), work: work(for: game))
    }

    private func work(for game: PortedGame) -> GameWork? {
        game.id == portingGameID || isCheckingBuild(of: game) ? .porting : buildQueue.contains(game.id) ? .queued : nil
    }

    /// The lifecycle's pills; a game that is porting or queued does not read the disk for them.
    func portingPills(_ game: PortedGame) -> PortingPills {
        GameLifecycle.pills(of: game, fetchesSources: canCheckCloudSources(for: game), work: work(for: game))
    }

    /// What the main button does at rest, the same on Spotlight, Details and Collection.
    func primaryStep(for game: PortedGame) -> GamePrimaryStep { lifecycle(for: game).primary }

    /// The Metal gate refuses new builds: known only once the compatibility report is there.
    var buildsBlockedByToolchain: Bool { setup.compatibilityReport != nil && !setup.canPassToolchainGate }

    /// The main button's Build, or its Attach sources: one answer from every screen. A build the Metal gate refuses
    /// opens Settings → Engine, where the reason and the fix are, instead of a technical alert.
    @MainActor func runPrimaryRepair(_ game: PortedGame, onBuildStarted: @escaping () -> Void) {
        SoundEffectService.shared.play(.click)
        switch primaryStep(for: game) {
        case .attachSources: locateSources(for: game)
        case .build where buildsBlockedByToolchain: router?.openSettings(.engine)
        case .build: porting.startBuild(for: game, onStarted: onBuildStarted)
        case .play: break
        }
    }

    /// "About 8 min left" under the Porting pill; nil before the shaders.
    var portingETAText: String? {
        guard isBuilding, let portingProgress else { return nil }
        return PortingETA.text(portingProgress, lastFinishingSeconds: porting.lastPortingFinishSeconds)
    }
}
