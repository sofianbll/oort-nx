import Foundation
import OortLibrary
import NxnativeAdapter

extension AppViewModel {
    @MainActor var playProfile: PlayProfile {
        .init(id: localProfiles?.active?.id, isGuest: localProfiles?.guest != nil, blocksPlay: profileOwnsInput)
    }

    @MainActor func playTarget(for game: CatalogGame, resumeOnly: Bool = false) -> PlayTarget {
        let enabled = catalogSourceConfigurations.first { $0.integration == game.integration }?.isEnabled
        return PlayTarget(game: game, sourceEnabled: enabled ?? (game.integration == .nxnative), resumeOnly: resumeOnly)
    }

    @MainActor @discardableResult
    func play(_ game: CatalogGame, request: RequestID = RequestID(UUID()), resumeOnly: Bool = false,
              observe: PlayObserver? = nil) -> PlayResult {
        // A game waiting to leave the library does not start: Undo brings Play back.
        if undoOffers.pendingSubject == game.id {
            SoundEffectService.shared.play(.error)
            return .refused(.missingTarget)
        }
        let result = engine.play(playTarget(for: game, resumeOnly: resumeOnly), profile: playProfile, request: request) {
            [weak self] fact in
            if fact.event == .result(.refused(.outcomeUnknown)) { self?.reportUncertainPlay(game) }
            else if fact.event == .receiptUnavailable { self?.logUncertainReceipt() }
            observe?(fact.event)
        }.admission
        if result == .refused(.outcomeUnknown) { reportUncertainPlay(game) }
        return result
    }

    /// Play was refused because the last start of this game may still be running: the player sees why and tries
    /// again once the game is closed. Oort never repeats an uncertain request by itself.
    @MainActor func reportUncertainPlay(_ game: CatalogGame) {
        logUncertainReceipt()
        showSettingsNotice(title: L10n.format("%@ did not start", [game.name]),
                           message: L10n.text("Oort NX cannot tell whether the last start of this game finished. Check that the game is closed, then try again."),
                           actionTitle: "Try again", primaryFirst: true,
                           retry: { [weak self] in self?.pressPlay(game) })
    }

    /// A receipt that could not be written after the game opened: the game may be running, so only the log says it.
    private func logUncertainReceipt() {
        logs.append(LogEntry(level: .warning,
                             message: L10n.text("Play receipt unavailable. Oort will not repeat an uncertain request. Check the app in the Finder.")))
    }

    @MainActor func pressPlay(_ game: CatalogGame) {
        if game.integration == .steam, SteamPlayCoordinator.shared.handleNonPlayPress(game) { return }
        play(game)
    }

    @MainActor func launchGame(_ game: PortedGame, resumeOnly: Bool = false) {
        play(CatalogGame(nxnative: game), resumeOnly: resumeOnly)
    }
}

@MainActor struct NXNativePlayAdapter: PlayAdapter {
    unowned let app: AppViewModel
    let source = CatalogIntegration.nxnative
    let gamePad: GamePad? = .nxnative

    func availability(of target: PlayTarget) -> PlayAvailability {
        guard case .available = target.installationAvailability, let installation = target.installation else {
            return target.installationAvailability
        }
        return FileManager.default.fileExists(atPath: installation.contentURL.path) ? .available : .unavailable(.installationMissing)
    }

    func artifact(of target: PlayTarget) -> String? {
        target.game.nxnativeGame.flatMap { NativePlayTarget($0.url)?.artifact }
    }

    func admit(_ target: PlayTarget, profile: PlayProfile, gesture: PlayGesture) -> PlayResult {
        let timing = LaunchTiming { [weak app] entry in app?.logs.append(entry) }
        timing.record(.preparationBegan)
        let result = app.preparePortedPlay(target, profile: profile, gesture: gesture, timing: timing)
        if case .refused(let reason) = result, reason != .confirmationRequired { timing.record(.launchRefused) }
        return result
    }
}
