/// The controller a game sees, declared by its engine.
public struct GamePad: Equatable, Sendable {
    public enum Place: CaseIterable, Hashable, Sendable {
        case up, down, left, right
        case north, south, west, east
        case leftShoulder, rightShoulder, leftTrigger, rightTrigger
        case leftStick, rightStick, menu, view
    }

    public struct Button: Hashable, Sendable {
        public let place: Place
        public let letter: String

        public init(_ place: Place, _ letter: String) {
            self.place = place
            self.letter = letter
        }
    }

    public let buttons: [Button]

    public init(buttons: [Button]) { self.buttons = buttons }
}
