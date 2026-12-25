import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OortLibrary
import NxnativeAdapter

/// What a game's page and Game options ask of the library: options, Favorite, Hidden, cloud saves, Close Game and removal.
extension AppViewModel {
    /// Opens Game options for a game, remembering the screen it was opened from.
    func openGameOptions(_ game: PortedGame, from origin: GameOptionsOrigin, opensMods: Bool = false) {
        gameOptionsOrigin = origin
        gameOptionsOpensMods = opensMods
        catalogOptionsGame = nil
        gameForSettingsSheet = game
    }

    /// Opens the Options of a Steam game or of an app of this Mac, remembering the screen it was opened from. A profile
    /// that cannot change Mac app tiles has no Options on them: false, and nothing opens.
    @discardableResult @MainActor func openCatalogOptions(_ game: CatalogGame, from origin: GameOptionsOrigin) -> Bool {
        guard game.integration == .steam || game.macShortcut != nil && macShortcuts.canEdit else { return false }
        gameOptionsOrigin = origin
        gameForSettingsSheet = nil
        catalogOptionsGame = game
        return true
    }

    /// Flips the favorite heart and saves the library.
    func toggleFavorite(_ game: PortedGame) {
        if toggleLocalFavorite(game.id) { return }
        let removing = libraryGames.first { $0.id == game.id }?.isFavorite == true
        guard updateStoredGame(game, { $0.isFavorite.toggle() }), removing else { return }
        offerFavoriteUndo(game.id)
    }

    /// Leaving a favorites list is easy to do by mistake; adding shows itself on the heart.
    func offerFavoriteUndo(_ id: UUID) {
        // On a game waiting to leave, its removal keeps the one Undo: another offer would end that wait at once.
        guard undoOffers.pendingSubject != id, let game = catalogGames.first(where: { $0.id == id }) else { return }
        let profile = localProfiles?.active?.id
        undoOffers.offer(L10n.format("%@ left your favorites", [game.name])) { [weak self] in
            guard let self, self.localProfiles?.active?.id == profile,
                  let game = self.catalogGames.first(where: { $0.id == id }), !game.isFavorite else { return }
            self.setCatalogFavorite(game)
        }
    }

    func offerHiddenUndo(_ id: UUID) {
        guard undoOffers.pendingSubject != id, let game = catalogGames.first(where: { $0.id == id }) else { return }
        undoOffers.offer(L10n.format("%@ is hidden", [game.name])) { [weak self] in
            guard let self, let game = self.catalogGames.first(where: { $0.id == id }), game.isHidden else { return }
            self.setCatalogHidden(false, game: game)
        }
    }

    func toggleLocalFavorite(_ id: UUID) -> Bool {
        guard let profiles = localProfiles, let active = profiles.active, active.id != profiles.originalID else { return false }
        let removing = profiles.active?.favorites.contains(id) == true
        if profiles.toggleFavorite(id) {
            refreshProfileFavorites()
            if removing { offerFavoriteUndo(id) }
        } else {
            showSettingsNotice(title: L10n.text("Profiles could not be saved."),
                               message: L10n.text("Your changes could not be saved. Try again."))
        }
        return true
    }

    /// Flips the hidden flag and saves the library. Hidden games leave Spotlight,
    /// Collection and Surprise me; the screens reconcile their selection on the change.
    func toggleHidden(_ game: PortedGame) {
        let hiding = libraryGames.first { $0.id == game.id }?.isHidden == false
        if updateStoredGame(game, { $0.isHidden.toggle() }), hiding { offerHiddenUndo(game.id) }
    }

    /// Applies one change to the stored game and saves the library, the same way for every flag.
    @discardableResult private func updateStoredGame(_ game: PortedGame, _ change: (inout PortedGame) -> Void) -> Bool {
        do { applyCatalog(try catalogRepository.updateNXNative(id: game.id, change)); return true }
        catch { reportCatalogFailure(error); return false }
    }

    /// Opens the Close Game confirmation for a running game (Spotlight and Details).
    func askCloseGame(_ game: PortedGame) {
        closeGameFocus = .cancel
        gameToClose = game
    }

    func dismissCloseGame() {
        gameToClose = nil
        closeGameFocus = .cancel
    }

    /// Spotlight's Delete on a failed porting: the same confirmation as Game options' removal.
    func askRemoveGame(_ game: PortedGame) {
        removeGameFocus = .cancel
        gameToRemove = game
    }

    func dismissRemoveGame() {
        gameToRemove = nil
        removeGameFocus = .cancel
    }

    func confirmRemoveGame() {
        guard let game = gameToRemove else { return }
        dismissRemoveGame()
        removeGame(game)
    }

    /// Remove, once confirmed: the game waits Settings → Library → Games → Time to undo a removal before it leaves,
    /// its tile dimmed and Play off, while the Undo notice counts down. Its files go to the Trash only then
    /// (`deletePortedGame`). The time, another gesture, another profile or quitting finish it (`UndoOffers.finish`);
    /// a crash leaves the game in the library. None, or a moment when nothing can be removed, acts at once as before.
    func removeGame(_ game: PortedGame, catalogOnly: Bool = false) {
        // Already waiting: a second Remove of the same game must not end the first at once.
        guard undoOffers.pendingSubject != game.id else { return }
        // One removal at a time, in the order confirmed: another game still waiting leaves first, even if this one
        // goes at once (Time to undo set to None meanwhile).
        undoOffers.finish()
        let delay = settingsStore?.settings.removeUndoDelay ?? .ten
        // What would refuse the removal at the end refuses it now, while the player is still there (game open, build).
        guard delay != RemovalUndoDelay.off, removalBlocker == nil,
              RunningGameMonitor.runningApplication(for: game) == nil else {
            return deletePortedGame(game, catalogOnly: catalogOnly)
        }
        let confirmed = Self.fileIdentity(at: game.url)
        undoOffers.offer(L10n.format("%@ leaves your library", [game.name]), about: game.id, lasting: delay.seconds,
                         undo: { [weak self] in self?.armUndoCountdown() },
                         commit: { [weak self] in self?.finishRemoval(game, appIdentity: confirmed, catalogOnly: catalogOnly) })
        armUndoCountdown()
    }

    /// Which folder is at `url` now: its volume and inode, nil when nothing is there. Two copies of one game at the same
    /// path differ here, whatever the catalog says.
    private static func fileIdentity(at url: URL) -> String? {
        var info = stat()
        guard stat(url.path, &info) == 0 else { return nil }
        return "\(info.st_dev):\(info.st_ino)"
    }

    /// The time is up: the removal happens, or says which game stayed and why when something started meanwhile. The
    /// entry confirmed is the one removed: `deletePortedGame` refuses one whose app, sources or work folder changed
    /// since, so nothing the confirmation did not name goes to the Trash.
    private func finishRemoval(_ game: PortedGame, appIdentity: String?, catalogOnly: Bool) {
        guard let current = libraryGames.first(where: { $0.id == game.id }) else { return }
        // Another copy took its place meanwhile (Add a game adopted one, or the Finder replaced it at the same path):
        // not the one confirmed. The folder itself is compared (volume and inode), read now, not the catalog's date.
        guard Self.fileIdentity(at: current.url) == appIdentity else {
            alertMessage = L10n.format("%@ is still in your library. %@",
                                       [game.name, L10n.text("It changed while you waited. Remove it again if you still want to.")])
            return
        }
        if let removalBlocker {
            alertMessage = L10n.format("%@ is still in your library. %@", [game.name, removalBlocker])
            return
        }
        deletePortedGame(game, catalogOnly: catalogOnly)
    }

    /// Sleeps until the waiting removal's time is up; paused, nothing wakes until `pauseUndoCountdown(false)`.
    func armUndoCountdown() {
        undoCountdownTask?.cancel()
        undoCountdownTask = nil
        guard let ends = undoOffers.countdown?.endsAt else { return }
        undoCountdownTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, ends.timeIntervalSinceNow) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            if !undoOffers.finishIfDue() { armUndoCountdown() }
        }
    }

    /// The player is on the notice (chosen, under the pointer, read by VoiceOver): the time stops, then goes on.
    func pauseUndoCountdown(_ paused: Bool) {
        if paused { undoOffers.pause() } else { undoOffers.resume() }
        armUndoCountdown()
    }

    /// A library that could not be written: what the player sees would be gone at the next start, so say so once
    /// (in the log every time) instead of losing it in silence.
    func reportLibrarySaveFailure(_ error: Error) {
        let message = L10n.text("Arcane could not save your library, so recent changes may be lost when it quits: ")
            + error.localizedDescription
        logs.append(LogEntry(level: .error, message: message))
        if alertMessage == nil { alertMessage = message }
    }

    func updateStoredStatus(_ status: GameStatus, for game: PortedGame) {
        updateStoredGame(game) { $0.status = status }
    }

    func revealInFinder(url: URL) {
        OutsideOort.reveal([url])
    }
}
