import OortCore

extension GamePad {
    public struct Match: Equatable, Sendable {
        public let place: Place
        public let button: ControllerButton
        public let held: String
        public let game: String
    }

    /// Finds the physical button at each place, without changing what the game receives.
    public func matches(on pad: ConnectedPad) -> [Match] {
        guard !ButtonPrompts.usesKeyboard(pad) else { return [] }
        return buttons.map { item in
            let (button, name) = Self.printed(at: item.place, on: pad)
            return Match(place: item.place, button: button, held: name, game: item.letter)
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
        case .view: return pad == .playstation ? (.capture, "Create") : named(.view, .view)
        }
    }
}
