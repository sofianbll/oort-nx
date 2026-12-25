import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OortLibrary
import NxnativeAdapter

/// What this Play gesture already asked: resuming it does not ask again.
struct LaunchAnswers {
    var acceptsLocalFallback = false
    var codeModsSeen = false
    /// Why this Play is offline, when Nextendo was already checked for the code mods question.
    var nextendoProblem: NextendoError?
    var playersSeen = false
    var buttonsSeen = false
    /// The order shown before Play: the plan for the game, the lines for the buttons card.
    var plan: PlayerPlan?
    var lines: [PlayersBeforePlayModel.Line]?
}

/// Launching a Switch game: the launch screen, its checks and watching the launch.
extension AppViewModel {
    @MainActor func preparePortedPlay(_ target: PlayTarget, profile: PlayProfile, gesture: PlayGesture,
                                      timing: LaunchTiming, answers: LaunchAnswers = .init()) -> PlayResult {
        // One launch at a time: the launch screen covers the library, and input reaching it changes nothing.
        guard !profile.blocksPlay else { return .refused(.profileLocked) }
        guard launchingGameId == nil, launchOverlay == nil else { return .refused(.launchInProgress) }
        guard target.installationAvailability != .unavailable(.sourceDisabled) else { return .refused(.sourceDisabled) }
        guard let requested = target.game.nxnativeGame else { return .refused(.invalidGame) }
        // Resume the same request after preparation, or report its refusal without trying to launch.
        @MainActor func resume(_ answers: LaunchAnswers) -> (PlayRefusal?) -> Void {
            { [weak self] refusal in
                if let refusal {
                    timing.record(.launchRefused)
                    gesture.emit(.result(.refused(refusal)))
                    return
                }
                guard let self else { return }
                guard self.playProfile == profile else {
                    timing.record(.launchRefused)
                    gesture.emit(.result(.refused(.profileLocked)))
                    return
                }
                guard let current = self.libraryGames.first(where: { $0.id == requested.id }) else {
                    timing.record(.launchRefused)
                    gesture.emit(.result(.refused(.missingTarget)))
                    return
                }
                let result = self.preparePortedPlay(self.playTarget(for: .init(nxnative: current)), profile: profile,
                                                     gesture: gesture, timing: timing, answers: answers)
                if case .refused(let reason) = result, reason != .confirmationRequired { timing.record(.launchRefused) }
                if result != .accepted(.pending) { gesture.emit(.result(result)) }
            }
        }
        if !target.resumeOnly, let title = requested.titleId, cloudLibrary.appInstall?.title == title.uppercased() {
            guard cloudLibrary.playAfterAppInstall == nil else { return .refused(.launchInProgress) }
            cloudLibrary.playAfterAppInstall = resume(answers)
            timing.record(.waitingForInstallation)
            return .accepted(.pending)
        }
        // A running game is brought forward, never started a second time.
        if let running = NativePlayTarget(requested.url)?.running().first {
            let known = gameSaveLaunches.values.first {
                $0.pid == running.processIdentifier && $0.date == running.launchDate
            }
            if let known, known.profile != secondarySaveProfile {
                alertMessage = L10n.text("Close the game before managing its saves. Keep it closed until this operation finishes.")
                return .refused(.savesUnavailable)
            }
            gesture.acceptResume(run: known?.run)
            if let runningGameMonitor { runningGameMonitor.resume(requested, application: running) }
            else { RunningGameMonitor.activate(running) }
            timing.record(.alreadyOpen)
            return .accepted(.gameOpened)
        }
        if target.resumeOnly { return .refused(.notStarted) }
        timing.record(.engineSaveCheckBegan)
        switch observeEngineSave(for: requested) {
        case .notBlocking:
            timing.record(.engineSaveCheckPassed)
        case .cloudSend:
            timing.record(.engineSaveCloudSendObserved)
        case .inUse:
            timing.record(.engineSaveConcurrentRefused)
            afterLaunchNotice = { [weak self] in
                self?.showSettingsNotice(title: L10n.format("%@ did not start", [requested.name]),
                                         message: L10n.text("Another program is using its save. Close it, then try again. Nothing was changed."),
                                         actionTitle: "Try again", primaryFirst: true,
                                         retry: { [weak self] in
                                             guard let self, self.playProfile == profile,
                                                   let game = self.libraryGames.first(where: { $0.id == requested.id })
                                             else { return }
                                             self.launchGame(game)
                                         })
            }
            presentAfterLaunchNotice()
            return .refused(.savesUnavailable)
        }
        guard savesPermitPlay(requested) else {
            timing.record(.saveGateBlocked)
            return .refused(.savesUnavailable)
        }
        // Installing a waiting build can itself start an icon update: check after installation too.
        let game = installingPendingBuild(of: requested)
        // The app is being signed again with a new icon: starting it now could read a half-written bundle.
        guard !appIcon.appIconsInFlight.contains(game.id) else {
            appIcon.waitForAppIconBeforeLaunching(game, play: resume(answers))
            timing.record(.waitingForIcon)
            return .accepted(.pending)
        }
        if !FileManager.default.fileExists(atPath: game.url.path),
           game.isPlayableLocally || game.status == .appMissing {
            lastError = GameResourceState.missingAppAlert(for: game)
            alertMessage = lastError
            updateStoredStatus(.appMissing, for: game)
            SoundEffectService.shared.play(.error)
            return .refused(.installationMissing)
        }
        guard game.isPlayableLocally else {
            let reason = GameResourceState.unavailableReason(for: game)
            let message = reason.map { $0.title + ". " + $0.detail }
                ?? L10n.text("This game is not built yet. Build it first.")
            lastError = message
            alertMessage = message
            SoundEffectService.shared.play(.error)
            logs.append(LogEntry(level: .error, message: message))
            return .refused(.installationMissing)
        }
        guard let titleId = game.titleId, !titleId.isEmpty else {
            lastError = NXLibraryError.missingTitleId.localizedDescription
            alertMessage = lastError
            SoundEffectService.shared.play(.error)
            logs.append(LogEntry(level: .error, message: lastError!))
            return .refused(.invalidGame)
        }
        guard let native = NativePlayTarget(game.url), !gesture.hasUnsettledHandoff(native.scope)
        else { return .refused(.outcomeUnknown) }

        let gameSettings = runtimeSettings.gameSettings(for: game)
        let appSettings = settingsStore?.settings ?? AppSettings()
        let isGuest = profile.isGuest
        let multiplayer = isGuest ? nil : gameSettings?.multiplayerLaunch(settings: appSettings, adapters: .current())
        if multiplayer?.warning != nil && !answers.acceptsLocalFallback {
            var accepted = answers
            accepted.acceptsLocalFallback = true
            let playLocally = resume(accepted)
            timing.record(.waitingForConfirmation)
            showMultiplayerVPNFallback { playLocally(nil) }
            return .refused(.confirmationRequired)
        }
        let network = isGuest ? NextendoLaunch.guestEnvironment() : multiplayer?.environment ?? [:]
        let setting = gameSettings.flatMap { NextendoLaunch.networkSetting(in: $0.settings) }
        let mode = network[NextendoLaunch.networkKey] ?? gameSettings?.effectiveLaunchValue(NextendoLaunch.networkKey)
        let tokenStore = NextendoLaunch.tokenStore(profileID: profile.id, originalID: localProfiles?.originalID)
        let clientID = settingsStore?.settings.nextendoClientID ?? NextendoLaunch.buildClientID
        let goesOnline = NextendoLaunch.requiresSignIn(setting: setting, mode: mode)
        let (localProfile, scoped) = (localProfiles?.active, !usesSharedNextendo)
        let checkNextendo = { [nextendoOAuth] () async -> Result<(environment: [String: String], account: String?), NextendoError> in
            if let problem = answers.nextendoProblem { return .failure(problem) }
            return await NextendoLaunch.check(profile: localProfile, app: game.url, scoped: scoped, setting: setting, mode: mode,
                                              clientID: clientID, tokenStore: tokenStore, oauth: nextendoOAuth)
        }
        if !answers.codeModsSeen, let gameSettings,
           let off = modStore(for: game)?.codeModsOffOnline(app: game.url, build: game.lastBuild),
           off.asks(isGuest: isGuest, goesOnline: goesOnline, answered: gameSettings.codeModsAnswer) {
            launchingGameId = game.id
            timing.record(.nextendoBegan)
            Task { @MainActor [weak self] in
                // Without Nextendo the game starts offline with its mods: nothing to ask, and no second wait for it.
                let checked = await checkNextendo()
                guard let self else { return }
                launchingGameId = nil
                var seen = answers
                seen.codeModsSeen = true
                if case .failure(let problem) = checked { seen.nextendoProblem = problem }
                let play = resume(seen)
                if seen.nextendoProblem != nil || playProfile != profile {
                    play(nil)
                } else {
                    timing.record(.nextendoOnline)
                    timing.record(.waitingForConfirmation)
                    gesture.emit(.result(.refused(.confirmationRequired)))
                    afterLaunchNotice = { [weak self] in
                        self?.showCodeModsOff(off, before: game, settings: gameSettings) { play(nil) }
                    }
                }
                if launchingGameId == nil { presentAfterLaunchNotice() }
            }
            return .accepted(.pending)
        }
        if !answers.playersSeen, showsPlayers(before: game, launch: { refusal, plan, lines in
            var seated = answers
            seated.playersSeen = true
            seated.plan = plan
            seated.lines = lines
            resume(seated)(refusal)
        }) {
            timing.record(.waitingForConfirmation)
            return .accepted(.pending)
        }
        var read = answers
        read.buttonsSeen = true
        if !answers.buttonsSeen, showsGameButtons(before: .init(nxnative: game), seated: answers.lines, launch: resume(read)) {
            timing.record(.waitingForConfirmation)
            return .accepted(.pending)
        }
        guard let saveLaunchToken = saveGate.begin(titleID: titleId, recoveryLocation: try? defaultSaveLocation(for: game)) else {
            timing.record(.saveGateBlocked)
            alertMessage = SaveFailure.busy.localizedDescription
            return .refused(.savesUnavailable)
        }
        timing.record(.saveGateAcquired)
        let saveEnvironment: [String: String]
        do {
            if let profileID = secondarySaveProfile {
                saveEnvironment = try profileSaveLocation(for: game, profileID: profileID)
                    .profileLaunchEnvironment(shared: legacySaveLocation(for: game))
            } else { saveEnvironment = [:] }
        } catch {
            saveGate.end(titleID: titleId, token: saveLaunchToken)
            alertMessage = error.localizedDescription
            return .refused(.savesUnavailable)
        }
        var overlayData = gameOverlayData()
        if let profile = overlayData.snapshot.profile,
           let pack = localAchievementPack(for: game, profile: profile.id),
           let progress = localAchievementStore.progress(for: pack, profile: profile.id) {
            overlayData.snapshot.achievements = pack.summary(progress, language: L10n.context.language)
        }
        launchingGameId = game.id
        playSessionStore?.expectStart(gameID: game.id)
        let multiplayerEnvironment = network.merging(saveEnvironment) { _, save in save }
        if goesOnline {
            if answers.nextendoProblem == nil { timing.record(.nextendoBegan) }
            Task { @MainActor [weak self] in
                // Nextendo is never needed to play: a failed or late check starts the game offline, with one line in Activity.
                let checked = await checkNextendo()
                guard let self else { return }
                var checkedOverlay = overlayData
                let network: [String: String]
                switch checked {
                case .success(let online):
                    timing.record(.nextendoOnline)
                    network = online.environment
                    if let username = online.account, checkedOverlay.snapshot.nextendoName != username {
                        checkedOverlay.snapshot.nextendoName = username
                        checkedOverlay.snapshot.presence = nil
                        checkedOverlay.snapshot.friends = nil
                    }
                case .failure(let problem):
                    timing.record(.nextendoOffline)
                    network = NextendoLaunch.offlineEnvironment
                    checkedOverlay.snapshot.presence = nil
                    self.logs.append(LogEntry(level: .warning, message: L10n.format("Nextendo unavailable: playing offline. %@",
                                                                                    [problem.localizedDescription])))
                }
                let result = self.startGame(game, native: native, profile: profile,
                                            titleId: titleId, token: saveLaunchToken, gameSettings: gameSettings,
                                            overlayData: checkedOverlay,
                                            environment: multiplayerEnvironment.merging(network) { _, checked in checked },
                                            shown: answers.plan, gesture: gesture, timing: timing)
                if case .refused = result {
                    timing.record(.launchRefused)
                    gesture.emit(.result(result))
                }
            }
            return .accepted(.pending)
        }
        timing.record(.nextendoSkipped)
        return startGame(game, native: native, profile: profile, titleId: titleId, token: saveLaunchToken,
                          gameSettings: gameSettings, overlayData: overlayData, environment: multiplayerEnvironment,
                          shown: answers.plan, gesture: gesture, timing: timing)
    }

    @MainActor private func observeEngineSave(for game: PortedGame) -> SaveStoreLock.Observation {
        guard let titleID = game.titleId, localProfiles?.failed != true else { return .notBlocking }
        do {
            let profile = try secondarySaveProfile.map { try profileSaveLocation(for: game, profileID: $0) }
            return SaveStoreLock.observe(titleID: titleID, app: game.url, profile: profile)
        } catch { return .notBlocking }
    }

    /// The cloud saves folder could not be set for this launch: the cause, that the game still starts with this Mac's
    /// save, and the settings that repair it.
    func showCloudSavesNotUpdated(_ error: Error) {
        guard launchOverlay == nil else {
            afterLaunchNotice = { [weak self] in self?.showCloudSavesNotUpdated(error) }
            return
        }
        showSettingsNotice(title: L10n.text("Cloud saves not updated"),
                           message: error.localizedDescription + " " + L10n.text("The game starts with the save on this Mac."),
                           actionTitle: "Open Saves settings", primaryFirst: true,
                           retry: { [weak self] in self?.router?.openSettings(.cloudSaves) })
    }

    /// The launch can use local saves only once the old folder preference is gone.
    func prepareCloudSaves(for game: PortedGame, domain: String, environment: [String: String]) -> Bool {
        guard environment["DM_SAVE"] == nil, let choice = settingsStore?.settings.cloudSaves else { return true }
        do {
            try cloudSavesPreferences.applyBeforeLaunch(choice, domain: domain)
        } catch {
            let message = L10n.format("Cloud saves: %@", [error.localizedDescription])
            logs.append(LogEntry(level: .warning, message: message))
            if error as? CloudSavesPreferences.Failure == .preferencesUnavailable {
                afterLaunchNotice = { [weak self] in
                    self?.showSettingsNotice(title: L10n.format("%@ did not start", [game.name]), message: message,
                                             actionTitle: "Open Saves settings", primaryFirst: true,
                                             retry: { [weak self] in self?.router?.openSettings(.cloudSaves) })
                }
                return false
            }
            showCloudSavesNotUpdated(error)
        }
        return true
    }

    /// The launch's notice, once the launch screen has gone. A notice already open is answered first: the shell asks
    /// again when it closes (`presentLegacyNotice`).
    func presentAfterLaunchNotice() {
        guard launchOverlay == nil, launchCard == nil, settingsNotice == nil, let notice = afterLaunchNotice else { return }
        afterLaunchNotice = nil
        notice()
    }

    func showMultiplayerVPNFallback(_ proceed: @escaping () -> Void) {
        showSettingsNotice(title: "VPN unavailable",
                           message: L10n.text("This game can start on your local network instead. Players on the VPN will not be reachable."),
                           actionTitle: "Play on the local network", cancelTitle: "Cancel", primaryFirst: true, retry: proceed)
    }

    @MainActor private func startGame(_ game: PortedGame, native: NativePlayTarget, profile: PlayProfile,
                                      titleId: String, token saveLaunchToken: UUID,
                                      gameSettings: NXNativeGameSettings?,
                                      overlayData: (snapshot: GameOverlaySnapshot, total: String?), environment: [String: String],
                                      shown: PlayerPlan?, gesture: PlayGesture, timing: LaunchTiming) -> PlayResult {
        guard playProfile == profile else {
            resetPlay(game, titleId: titleId, token: saveLaunchToken)
            return .refused(.profileLocked)
        }
        launchOverlay = LaunchOverlayState(game: .nxnative(game))
        SoundEffectService.shared.play(.launch)

        // A saved-choices build reads the game's own store; only an older build takes env.txt and the environment.
        let config = GameRuntimeConfig.load(for: game)
        do {
            if let gameSettings {
                try gameSettings.migrate()
            } else {
                try launchService.writeEnvironment(settings: config, titleId: titleId)
            }
        } catch {
            resetPlay(game, titleId: titleId, token: saveLaunchToken)
            lastError = error.localizedDescription
            alertMessage = lastError
            SoundEffectService.shared.play(.error)
            logs.append(LogEntry(level: .error,
                                 message: L10n.format("Could not write the runtime environment: %@", [String(describing: error.localizedDescription)])))
            return .refused(.preparationFailed)
        }

        guard prepareCloudSaves(for: game, domain: native.bundleID, environment: environment) else {
            let refusal = afterLaunchNotice
            resetPlay(game, titleId: titleId, token: saveLaunchToken)
            afterLaunchNotice = refusal
            presentAfterLaunchNotice()
            return .refused(.savesUnavailable)
        }

        // Play can come straight from the row. Reconcile removed mod folders before the game reads its overlay.
        let store = modStore(for: game)
        if let store { _ = performModChange { try store.sync() } }

        Task { @MainActor in
            let appURL = game.url
            let supported = await InstalledEngineCapabilities.shared.supportsHomeMenu(in: appURL, engineFolder: setup.nxnativePath)
            let homeMenu = HomeMenu.environment(supported: supported, launcherBundleID: Bundle.main.bundleIdentifier)
            let online = environment[NextendoLaunch.clientIDKey] != nil
            let codeMods = await Task.detached(priority: .userInitiated) {
                store?.codeModsLaunchEnvironment(app: appURL, build: game.lastBuild, online: online) ?? [:]
            }.value
            let overlay = await InstalledEngineCapabilities.shared.gameOverlay(in: appURL)
            var cover: URL?
            if overlay.supportsCover {
                let key = personalizations.nxnativeKey(for: game)
                cover = ArtworkPicks.shared.url(titleID: key, slot: .cover)
                    ?? ArtworkStore().cachedURL(titleID: key, kind: .boxart)
            }
            var overrides = (gameSettings == nil ? config.toEnvironmentDict() : [:])
                .merging(environment) { _, prepared in prepared }
                .merging(homeMenu) { _, launcher in launcher }
                .merging(codeMods) { _, mods in mods }
                .merging(overlay.environment(palette: ThemeStore.shared.palette,
                                             playtime: playSessionStore?.totalDuration(for: game.id),
                                             cover: cover, profilePlaytime: overlayData.total)) { _, session in session }
            if await InstalledEngineCapabilities.shared.supportsGameDisplay(in: appURL),
               GameDisplay.fileOverride(for: game) == nil {
                let settings = settingsStore?.settings
                let choice = settings?.gameDisplayOverrides[titleId.uppercased()] ?? settings?.gameDisplay ?? ""
                let connected = NSScreen.screens.compactMap(GameDisplay.init(screen:))
                let arcane = (LibraryWindow.mainWindow?.screen ?? NSScreen.main).flatMap(GameDisplay.init(screen:))?.id
                overrides[GameDisplay.key] = GameDisplay.resolve(choice, connected: connected, arcane: arcane).id?.uuidString
            } else {
                overrides[GameDisplay.key] = nil
            }
            // The choice in the game's own settings, if any, stays; the player's wins over the game's env.txt.
            if overrides[KeyboardPlays.engineKey] == nil {
                overrides[KeyboardPlays.engineKey] = settingsStore?.settings.keyboardPlays.engineValue
            }
            let players = await preparePlayers(for: game, titleID: titleId, environment: overrides, shown: shown)
            timing.record(.preparationEnded)
            await openGame(game, native: native, profile: profile, titleId: titleId, token: saveLaunchToken, environment: overrides,
                           players: players, overlay: overlay, snapshot: overlayData.snapshot, gesture: gesture, timing: timing)
        }
        return .accepted(.pending)
    }

    @MainActor private func gameOverlayData() -> (snapshot: GameOverlaySnapshot, total: String?) {
        var snapshot = GameOverlaySnapshot()
        guard let profile = localProfiles?.active, localProfiles?.failed == false else { return (snapshot, nil) }
        snapshot.profile = profile
        snapshot.color = SelenePaletteCatalog.resolve(profile.look.theme, in: ThemeStore.shared.palettes).glyph
        if let nextendo = profileNextendo, !nextendo.isSigningOut {
            snapshot.nextendoName = nextendo.overlayUsername
            if profile.sharesPresence, nextendo.presenceShared == true { snapshot.presence = .online }
            snapshot.friends = nextendo.overlayFriends
            snapshot.friendGameTitles = nextendo.knownGameTitles
            for friend in nextendo.overlayFriends ?? [] where friend.game == nil {
                guard let id = friend.gameID?.uppercased(), snapshot.friendGameTitles[id] == nil else { continue }
                snapshot.friendGameTitles[id] = libraryGames.first(where: { $0.titleId?.uppercased() == id })?.name
            }
        }
        guard let history = playSessionStore, history.loadError == nil,
              history.profileID == (usesSharedNextendo ? nil : profile.id) else { return (snapshot, nil) }
        let sessions = history.sessions
        // shortcut: folded sessions are included in the lifetime total, but lack dates for a weekly breakdown.
        let week = Activity.summary(sessions: sessions, now: .now, calendar: .current).thisWeek
        if Int(exactly: (week / 60).rounded(.down)) != nil { snapshot.week = LibraryPresentation.duration(week) }
        let gameIDs = Set(sessions.map(\.gameID)).union(history.carried.keys).union(history.external.keys)
        let total = gameIDs.reduce(0.0) { $0 + history.totalDuration(for: $1) }
        return (snapshot, Int(exactly: (total / 60).rounded(.down)) == nil ? nil : LibraryPresentation.duration(total))
    }

    @MainActor private func openGame(_ game: PortedGame, native: NativePlayTarget, profile: PlayProfile,
                                     titleId: String, token saveLaunchToken: UUID,
                                     environment: [String: String], players: PlayersLaunch,
                                     overlay: GameOverlayLaunch, snapshot: GameOverlaySnapshot,
                                      gesture: PlayGesture, timing: LaunchTiming) async {
        let reserved = await gesture.reserve(native.scope)
        let refusal: PlayRefusal? = if let reserved { reserved }
            else if playProfile != profile { .profileLocked }
            else if NativePlayTarget(game.url)?.artifact != native.artifact { .stale }
            else { nil }
        if let refusal {
            timing.record(.launchRefused)
            players.discardPortraits()
            resetPlay(game, titleId: titleId, token: saveLaunchToken)
            gesture.finish(.refused(refusal))
            return
        }
        let evaluate = snapshot.profile.flatMap { localAchievementExit(for: game, profile: $0.id, environment: environment) }
        let run = RunRef(UUID())
        let onExit: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async { [weak self] in
                timing.record(.appExited)
                let finished = { [weak self] in
                    if self?.gameSaveLaunches[game.id]?.run == run { self?.gameSaveLaunches[game.id] = nil }
                    evaluate?()
                    gesture.emit(.exited)
                }
                if let self, let current = self.gameSaveLaunches[game.id], current.run == run {
                    if let monitor = self.runningGameMonitor {
                        monitor.endAttributedPlay(game, pid: current.pid, date: current.date,
                                                  store: self.playSessionStore, onExit: finished)
                        return
                    }
                    self.playSessionStore?.end(gameID: game.id)
                }
                finished()
            }
        }
        let spoken = LaunchService.spoken(environment, for: game)
        timing.record(.opening)
        launchService.launch(appURL: native.url, environment: spoken, beganAt: gesture.startedAt,
                             expectedArtifact: native.artifact,
                             homeButton: settingsStore.map { store in
                                 GamepadLayout(store.settings).gameHome(store.settings.inGameHomeButton)
                             } ?? .auto,
                             overlay: overlay, snapshot: snapshot,
                             players: players, onExit: onExit) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .started: timing.record(.appOpened)
                case .joined: timing.record(.alreadyOpen)
                case .handedOff: timing.record(.handedOff)
                case .failed: timing.record(.openFailed)
                }
                guard let self else {
                    gesture.finish(result.accepted ? .accepted(.gameOpened) : .refused(.openFailed))
                    return
                }
                switch result {
                case .started(let running):
                    self.saveGate.end(titleID: titleId, token: saveLaunchToken)
                    let profileID = snapshot.profile.flatMap { $0.id == self.localProfiles?.originalID ? nil : $0.id }
                    self.gameSaveLaunches[game.id] = (running.processIdentifier, running.launchDate, profileID, run)
                    self.lastError = nil
                    if self.playSessionStore?.start(for: game) == true {
                        self.runningGameMonitor?.trackAttributedPlay(running, game: game.id)
                    }
                    self.logs.append(LogEntry(level: .success, message: L10n.format("Launched game: %@", [String(describing: game.name)])))
                    self.watchLaunch(of: game, native: native, gesture: gesture, timing: timing)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                        if self.launchingGameId == game.id { self.launchingGameId = nil }
                    }
                    gesture.finish(.accepted(.gameOpened), run: run)
                case .joined, .handedOff:
                    self.resetPlay(game, titleId: titleId, token: saveLaunchToken)
                    self.lastError = nil
                    gesture.finish(.accepted(.gameOpened))
                case .failed(let error):
                    self.resetPlay(game, titleId: titleId, token: saveLaunchToken)
                    let message = error ?? NXLibraryError.launchFailed(game.name).localizedDescription
                    self.lastError = message
                    self.alertMessage = message
                    SoundEffectService.shared.play(.error)
                    self.logs.append(LogEntry(level: .error, message: message))
                    gesture.finish(.refused(.openFailed))
                }
            }
        }
    }

    /// This press started nothing: refused, failed, or the game was already open, started elsewhere. No notice may then
    /// say that the game starts with this Mac's save.
    @MainActor private func resetPlay(_ game: PortedGame, titleId: String, token: UUID) {
        afterLaunchNotice = nil
        saveGate.end(titleID: titleId, token: token)
        playSessionStore?.abandonStart(gameID: game.id)
        launchingGameId = nil
        launchOverlay = nil
    }

    func localAchievementSummary(for game: PortedGame, profile: UUID) -> AchievementSummary? {
        guard let pack = localAchievementPack(for: game, profile: profile) else { return nil }
        return pack.summary(localAchievementStore.progress(for: pack, profile: profile), language: L10n.context.language)
    }

    private func localAchievementPack(for game: PortedGame, profile: UUID) -> LocalAchievementPack? {
        guard let pack = LocalAchievementPack.linksAwakening,
              pack.matches(titleID: game.titleId, gameVersion: game.versionString),
              localProfiles?.failed == false,
              localProfiles?.profiles.contains(where: { $0.id == profile }) == true else { return nil }
        return pack
    }

    private func localAchievementExit(for game: PortedGame, profile: UUID,
                                      environment: [String: String]) -> (@Sendable () -> Void)? {
        guard !AppData.profile.isDevelopment, let pack = localAchievementPack(for: game, profile: profile),
              pack.matches(titleID: game.titleId, gameVersion: BuildOutputInstaller.version(of: game.url)),
              environment["HOME"] == nil,
              let location = try? saveContext(for: game, launchProfileID: profile).location else { return nil }
        let usesLegacySave = profile == localProfiles?.originalID
        let launchedAccount = environment["DM_SAVE"]
        guard usesLegacySave ? launchedAccount == nil : location.matchesLaunchAccount(launchedAccount) else { return nil }
        return { [weak self] in
            // LaunchService can observe an instant exit before its successful open callback releases the lease.
            DispatchQueue.main.async { [weak self] in
                self?.evaluateLocalAchievements(for: game, pack: pack, profile: profile, location: location)
            }
        }
    }

    private func evaluateLocalAchievements(for game: PortedGame, pack: LocalAchievementPack,
                                           profile: UUID, location: SaveLocation) {
        guard localAchievementPack(for: game, profile: profile) != nil,
              let token = saveGate.begin(titleID: location.titleID, recoveryLocation: location) else { return }
        let date = Date.now
        saveQueue.async { [weak self, saveGate] in
            let counts: [LocalAchievementPack.Metric: Int]?
            if !SaveTransaction.needsRecovery(location: location),
               RunningGameMonitor.runningApplication(for: game) == nil {
                switch pack.reader {
                case .linksAwakening: counts = LinksAwakeningAchievements.readPrimary(from: location)
                }
            } else {
                counts = nil
            }
            DispatchQueue.main.async {
                defer { saveGate.end(titleID: location.titleID, token: token) }
                guard let self, let counts, self.localAchievementPack(for: game, profile: profile) != nil else { return }
                let ids = self.localAchievementStore.record(counts, in: pack, profile: profile, at: date)
                self.localAchievementRevision &+= 1
                let names = pack.summary(self.localAchievementStore.progress(for: pack, profile: profile),
                                         language: L10n.context.language).rows(.unlocked)
                    .filter { ids.contains($0.id) }.map(\.name)
                if !names.isEmpty { self.localAchievementUnlocks.send((profile, names)) }
            }
        }
    }

    /// Marks the launch screen ready once the game shows a window, or after the probe times out.
    @MainActor private func watchLaunch(of game: PortedGame, native: NativePlayTarget, gesture: PlayGesture, timing: LaunchTiming) {
        launchProbeTask?.cancel()
        launchProbeTask = Task { [weak self] in
            let visible = await LaunchReadinessProbe().waitUntilVisible(target: native)
            timing.record(Task.isCancelled ? .windowObservationCancelled : visible ? .windowObserved : .windowTimedOut)
            guard !Task.isCancelled, let self else { return }
            await MainActor.run {
                guard self.launchOverlay?.game.id == game.id else { return }
                if visible {
                    SoundEffectService.shared.play(.gameReady)
                } else {
                    self.logs.append(LogEntry(level: .warning,
                                              message: L10n.format("%@ showed no window within 60 s; launch screen closed.", [String(describing: game.name)])))
                }
                self.launchOverlay?.isReady = true
                gesture.emit(visible ? .ready : .readinessTimedOut)
            }
        }
    }

    /// Called by the launch screen after its fade out.
    func dismissLaunchOverlay() {
        launchProbeTask?.cancel()
        launchProbeTask = nil
        launchOverlay = nil
    }
}
