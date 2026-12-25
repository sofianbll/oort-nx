import OortCore

extension GamePad {
    public struct Match: Equatable, Sendable {
        public let place: Place
        public let button: ControllerButton
        public let held: String
        public let game: String
        /// The player gave this button something else to send: its letter is no longer at a Switch's place.
        public let moved: Bool
    }

    /// The mark on the PlayStation button a game reads as −.
    public static let create = "Create"

    /// Finds the physical button at each place, and the letter of what it sends with the player's own buttons.
    public func matches(on pad: ConnectedPad, controls: GameControls = .init()) -> [Match] {
        guard !ButtonPrompts.usesKeyboard(pad) else { return [] }
        let letters = Dictionary(buttons.map { (Self.input(at: $0.place), $0.letter) }) { first, _ in first }
        return buttons.compactMap { item in
            let (button, name) = Self.printed(at: item.place, on: pad)
            let input = Self.input(at: item.place), sent = controls.sent(by: input)
            return letters[sent].map { Match(place: item.place, button: button, held: name, game: $0, moved: sent != input) }
        }
    }

    /// What the button at this place sends before any change.
    private static func input(at place: Place) -> GameInput {
        switch place {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .north: .x
        case .south: .b
        case .west: .y
        case .east: .a
        case .leftShoulder: .l
        case .rightShoulder: .r
        case .leftTrigger: .zl
        case .rightTrigger: .zr
        case .leftStick: .leftPress
        case .rightStick: .rightPress
        case .menu: .plus
        case .view: .minus
        }
    }

    private static func printed(at place: Place, on pad: ConnectedPad) -> (ControllerButton, String) {
        func named(_ button: ControllerButton, _ prompt: PromptButton) -> (ControllerButton, String) {
            (button, ButtonPrompts.label(prompt, style: .automatic, connected: pad))
        }
        let nintendo = pad == .nintendo
        switch place {
        case .up: return (.up, "↑")
        case .down: return (.down, "↓")
        case .left: return (.left, "←")
        case .right: return (.right, "→")
        case .north: return nintendo ? named(.x, .x) : named(.y, .y)
        case .south: return nintendo ? named(.b, .b) : named(.a, .a)
        case .west: return nintendo ? named(.y, .y) : named(.x, .x)
        case .east: return nintendo ? named(.a, .a) : named(.b, .b)
        case .leftShoulder: return named(.l, .lb)
        case .rightShoulder: return named(.r, .rb)
        case .leftTrigger: return named(.zl, .lt)
        case .rightTrigger: return named(.zr, .rt)
        case .leftStick: return named(.l3, .ls)
        case .rightStick: return named(.r3, .rs)
        case .menu: return named(.menu, .menu)
        // The game reads Create; Oort's View shortcut uses the DualSense touchpad.
        case .view: return pad == .playstation ? (.capture, create) : named(.view, .view)
        }
    }
}
