import Foundation
import OortLibrary
import NxnativeAdapter

extension AppViewModel {
    @MainActor func playersScreen(in editor: SettingsEditor? = nil, input: Notification.Name,
                                  canHandleInput: @escaping () -> Bool, onClose: @escaping () -> Void) -> PlayersScreenHost {
        let source = playersSource(in: editor)
        return PlayersScreenHost(model: PlayersScreenModel(source: source,
                                                           askWhoPlays: { [weak self] in self?.changePlayer(of: $0, in: editor) }),
                          controller: GameControllerService.shared, input: input,
                          canHandleInput: canHandleInput, onClose: onClose)
    }

    /// « Change player », from Players and from a card of Settings.
    @MainActor func changePlayer(of card: String, in editor: SettingsEditor?) {
        askWhoPlays?(card, playersSource(in: editor))
    }

    /// Where the players are read and written: the saved plan or, from Settings, the draft that Save keeps.
    @MainActor func playersSource(in editor: SettingsEditor?) -> ControllerQuestionModel.Source {
        var source = controllerQuestionSource
        guard let editor else { return source }
        source.read = { [weak self] in
            if !editor.hasReadPlayers {
                editor.originalPlayers = try await self?.readPlayerPlan()
                editor.hasReadPlayers = true
            }
            return editor.settings.launcherChoices.players ?? editor.originalPlayers
        }
        source.write = { plan in
            guard editor.store.draft != nil else { throw CancellationError() }
            editor.playerGrants = []
            editor.settings.launcherChoices.players = plan == (editor.originalPlayers ?? PlayerPlan())
                ? editor.store.settings.launcherChoices.players : plan
        }
        source.unlock = { [weak self] id, pin, plan in
            guard let store = self?.localProfiles, !store.failed, let profile = store.profiles.first(where: { $0.id == id }),
                  let grant = PlayerPlanLibrary.DraftAuthorization(profile: profile, pin: pin, plan: plan) else { return false }
            editor.playerGrants.append(grant)
            return true
        }
        source.keyboardOwnsPlayerOne = { editor.settings.keyboardPlays == .ownPlayer }
        source.remembers = false // Save does it (`acceptPlayerDraftGrants`): leaving Settings without it forgets the answer.
        return source
    }

    /// The switch « All controllers on player 1 ».
    @MainActor func setEveryControllerIsPlayerOne(_ on: Bool, in editor: SettingsEditor) {
        changePlayers(in: editor) { plan in
            guard var next = PlayerPlan.everyControllerIsPlayerOne(on, in: plan) else { return nil }
            // On then off before Save changes nothing: an old order of controllers comes back with it.
            if !on, let saved = editor.originalPlayers, !saved.everyControllerIsPlayerOne { next.mode = saved.mode }
            return next
        }
    }

    @MainActor func askToResetPlayers(in editor: SettingsEditor) {
        confirmSetting(L10n.text("Reset players?"),
                       message: L10n.text("Oort will forget who plays with which controller. Your profiles are kept."),
                       action: "Reset", destructive: true) { [weak self] in
            self?.changePlayers(in: editor) { _ in
                editor.forgetsControllers = true
                return PlayerPlan()
            }
        }
    }

    /// A plan that cannot be read is said, never replaced.
    @MainActor private func changePlayers(in editor: SettingsEditor, _ change: @escaping (PlayerPlan?) -> PlayerPlan?) {
        let source = playersSource(in: editor)
        Task { @MainActor in
            do {
                if let next = change(try await source.read()) { try await source.write(next) }
            } catch {
                alertMessage = L10n.text("The player setup could not be read. Nothing was changed.")
            }
        }
    }
}
