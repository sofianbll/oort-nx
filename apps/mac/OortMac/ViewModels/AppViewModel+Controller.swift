import Foundation
import OortLibrary
import NxnativeAdapter

extension AppViewModel {
    /// The game the menu-bar Play / Details / Options commands act on. On
    /// Spotlight that is the selected tile, and nothing while a card is
    /// selected; on Collection, the selected cover (nothing when the filter is empty).
    var currentFocusedGame: PortedGame? {
        if case .detail(let id) = router?.route { return libraryGames.first { $0.id == id } }
        if router?.route == .library {
            guard let id = spotlight.selectedGameID else { return nil }
            return libraryGames.first { $0.id == id && !$0.isHidden }
        }
        if case .profileCollection = router?.route { return currentFocusedCatalogGame?.nxnativeGame }
        guard router?.route == .collection else { return nil }
        let games = queryLibrary(librarySelection.query, history: playSessionStore ?? NoPlayHistory())
        guard !games.isEmpty else { return nil }
        let selected = games.first { $0.id == librarySelection.selectedGameID } ?? games.first
        return selected?.nxnativeGame
    }

    /// The first press of a controller whose Home button macOS keeps. The override is set in System Settings, where a
    /// controller does nothing: the notice says the path and that a mouse or a keyboard is needed there. Without a way
    /// to open System Settings, it only says the path.
    func showHomeButtonNotice(canOpenSettings: Bool, openSettings: @escaping () -> Void) {
        showSettingsNotice(title: L10n.text("Home opens the Apple overlay"),
                           message: L10n.text("To use the Home button in Oort NX, open System Settings › Game Controllers, choose your controller, then add Oort NX to Home Button Overrides. You will need a mouse or a keyboard there."),
                           actionTitle: "Open System Settings", cancelTitle: canOpenSettings ? "Keep Apple’s action" : "OK",
                           retry: canOpenSettings ? openSettings : nil)
    }
}
