import AppKit
import Combine
import OortLibrary

/// Each controller shows its player number on its lights while Oort is in front, as a console does: the committed
/// player plan first, then the order the controllers connected (`ControllerPlayerNumbers`). In a game, the engine
/// lights them itself.
@MainActor final class ControllerPlayerLights {
    static let shared = ControllerPlayerLights()

    /// The saved plan, not a Settings draft: the lights say what the next game will do.
    var plan: PlayerPlan? {
        didSet { if plan != oldValue { apply() } }
    }
    /// Settings › Controllers › The keyboard plays: on its own, it is player 1 and the controllers start at 2.
    var keyboardOwnsPlayerOne = false {
        didSet { if keyboardOwnsPlayerOne != oldValue { apply() } }
    }
    /// While a game runs, the engine owns the lights, even when Oort comes back in front.
    var gameRunning: () -> Bool = { false }
    private var watches: [AnyCancellable] = []
    private weak var controller: GameControllerService?

    func watch(_ controller: GameControllerService) {
        guard watches.isEmpty else { return }
        self.controller = controller
        // Both publish before the service has the new value; the next turn of the main loop reads it.
        watches = [
            controller.$connectedControllers.removeDuplicates().sink { [weak self] _ in
                DispatchQueue.main.async { self?.apply() }
            },
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification).sink { [weak self] _ in
                DispatchQueue.main.async { self?.apply() }
            },
        ]
        apply()
    }

    func numbers(_ controllers: [ConnectedController], plan: PlayerPlan?) -> [String: Int] {
        ControllerPlayerNumbers.assign(controllers.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) },
                                       plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    private func apply() {
        guard let controller, !gameRunning() else { return }
        controller.showPlayerNumbers(numbers(controller.connectedControllers, plan: plan))
    }
}
