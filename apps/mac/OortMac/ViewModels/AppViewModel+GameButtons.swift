import Foundation
import OortLibrary

extension AppViewModel {
    /// Opens the help before taking a launch lock. The answer resumes the same Play gesture. `seated` is the order just
    /// shown: the tabs follow it and carry its names; a controller the game seats itself keeps only its own.
    @MainActor func showsGameButtons(before game: CatalogGame, seated: [PlayersBeforePlayModel.Line]? = nil,
                                     launch: @escaping (PlayRefusal?) -> Void) -> Bool {
        guard let pad = engine.gamePad(for: game.integration) else { return false }
        let places = Dictionary((seated ?? []).enumerated().map { ($1.id, $0) }) { first, _ in first }
        let connected = connectedControllers()
        let controllers = seated == nil ? connected : connected.sorted { places[$0.id] ?? .max < places[$1.id] ?? .max }
        let tabs = GameButtonsModel.tabs(controllers, pad: pad)
        let store = GameButtonsCardStore(defaults: AppData.preferences)
        let unseen = store.card.players(toShowIn: game.id, among: tabs.enumerated().map { index, tab in
            .init(number: index, model: tab.model, needsTranslation: tab.needsTranslation)
        })
        guard !unseen.isEmpty else { return false }
        let card = GameButtonsModel(gameName: game.name, tabs: tabs, unseen: unseen.map { tabs[$0].id },
                                    stop: { store.stop(model: $0) }) { [weak self] answer in
            guard let self, self.launchCard != nil else { return }
            self.launchCard = nil
            self.launchingGameId = nil
            if answer == .play {
                for model in Set(unseen.compactMap({ tabs[$0].model })) { store.markShown(game: game.id, model: model) }
            }
            launch(answer == .play ? nil : .notStarted)
            if self.launchingGameId == nil { self.presentAfterLaunchNotice() }
        }
        launchingGameId = game.id
        launchCard = card
        if let seated {
            let numbered = seated.filter { $0.number != nil }
            card.name(Dictionary(numbered.map { ($0.id, $0.profile?.name ?? L10n.text("Guest")) }) { first, _ in first })
            return true
        }
        Task { [weak self, weak card] in
            // ignored: if the saved plan can't be read, the tabs keep their controller names
            guard let self, let card, let plan = try? await self.readPlayerPlan(), self.launchCard === card else { return }
            let resolved = plan.resolveControllers(controllers.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) })
            var names: [String: String] = [:]
            for (number, status) in resolved.slots {
                guard case .connected(let id) = status, let slot = plan.slot(number) else { continue }
                names[id] = slot.profileID.map { profile in
                    self.localProfiles?.profiles.first { $0.id == profile }?.name ?? L10n.format("Player %lld", [number])
                } ?? L10n.text("Guest")
            }
            card.name(names)
        }
        return true
    }
}
