import Foundation

/// What a key or a controller button does in a game, under the engine's own names (nxnative `input_map.h`, `im_names`).
/// The right stick is left out: the engine gives it no key of its own, only Shift with the D-pad's keys.
public enum GameInput: String, CaseIterable, Sendable {
    case a = "A", b = "B", x = "X", y = "Y", leftPress = "LS", rightPress = "RS"
    case l = "L", r = "R", zl = "ZL", zr = "ZR", plus = "Plus", minus = "Minus"
    case left = "Left", up = "Up", right = "Right", down = "Down"
    case stickUp = "LUp", stickDown = "LDown", stickLeft = "LLeft", stickRight = "LRight"
    case shake = "Shake"

    /// A controller sends only these; the sticks and the shake are not buttons.
    public static let buttons: [Self] = [.a, .b, .x, .y, .leftPress, .rightPress, .l, .r, .zl, .zr, .plus, .minus,
                                         .left, .up, .right, .down]

    /// The key the engine reads it from, by place (`key_map_default`).
    public var defaultKey: UInt16 {
        switch self {
        case .a: GameKeys.a
        case .b: GameKeys.b
        case .x: GameKeys.x
        case .y: GameKeys.y
        case .leftPress: GameKeys.leftPress
        case .rightPress: GameKeys.rightPress
        case .l: GameKeys.l
        case .r: GameKeys.r
        case .zl: GameKeys.zl
        case .zr: GameKeys.zr
        case .plus: 36
        case .minus: 48
        case .left: 123
        case .up: 126
        case .right: 124
        case .down: 125
        case .stickUp: GameKeys.leftStick[0]
        case .stickLeft: GameKeys.leftStick[1]
        case .stickDown: GameKeys.leftStick[2]
        case .stickRight: GameKeys.leftStick[3]
        case .shake: 49
        }
    }
}

/// The player's own keys and buttons in games. Only what differs from the engine is kept, so going back to the
/// defaults leaves nothing to send. A key or a button already taken trades places: nothing is ever left without one.
public struct GameControls: Codable, Equatable, Sendable {
    private var keys: [String: UInt16] = [:]
    private var buttons: [String: String] = [:]

    public init() {}

    // MARK: Keyboard

    public func key(for input: GameInput) -> UInt16 { keys[input.rawValue] ?? input.defaultKey }

    public func input(onKey code: UInt16) -> GameInput? { GameInput.allCases.first { key(for: $0) == code } }

    public mutating func setKey(_ code: UInt16, for input: GameInput) {
        let old = key(for: input)
        if let other = self.input(onKey: code), other != input { keep(old, for: other) }
        keep(code, for: input)
    }

    public mutating func resetKeys() { keys = [:] }
    public var hasOwnKeys: Bool { !keys.isEmpty }

    private mutating func keep(_ code: UInt16, for input: GameInput) {
        keys[input.rawValue] = code == input.defaultKey ? nil : code
    }

    // MARK: Controllers

    /// What the button that sends `button` by default sends now. The engine applies it to every controller.
    public func sent(by button: GameInput) -> GameInput {
        buttons[button.rawValue].flatMap(GameInput.init(rawValue:)) ?? button
    }

    /// `new` takes over what `button` sends, and `button` what `new` sent.
    public mutating func move(_ button: GameInput, to new: GameInput) {
        guard GameInput.buttons.contains(button), GameInput.buttons.contains(new) else { return }
        let (first, second) = (sent(by: button), sent(by: new))
        buttons[button.rawValue] = second == button ? nil : second.rawValue
        buttons[new.rawValue] = first == new ? nil : first.rawValue
    }

    public mutating func resetButtons() { buttons = [:] }
    public var hasOwnButtons: Bool { !buttons.isEmpty }

    // MARK: Engine

    public static let keyMapKey = "DM_KEYMAP", padMapKey = "DM_PAD_MAP"

    /// `A=40,B=38`: each function that moved and its key code. Nil when every key is the engine's.
    public var keyMapValue: String? {
        Self.list(GameInput.allCases.compactMap { input in keys[input.rawValue].map { "\(input.rawValue)=\($0)" } })
    }

    /// `A=B,B=A`: each button that changed and what it sends. Nil when every button sends its own.
    public var padMapValue: String? {
        Self.list(GameInput.buttons.compactMap { input in buttons[input.rawValue].map { "\(input.rawValue)=\($0)" } })
    }

    private static func list(_ entries: [String]) -> String? { entries.isEmpty ? nil : entries.joined(separator: ",") }

    // MARK: Saved choices

    private enum CodingKeys: String, CodingKey { case keys, buttons }

    /// Unknown names, codes the engine cannot hold and two functions on one key read as the defaults.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // ignored: a damaged list reads as the engine's own keys or buttons, never fails the whole file.
        let savedKeys = (try? container.decode([String: UInt16].self, forKey: .keys)) ?? [:]
        for (name, code) in savedKeys where code < 128 {
            if let input = GameInput(rawValue: name) { keep(code, for: input) }
        }
        if Set(GameInput.allCases.map(key(for:))).count != GameInput.allCases.count { keys = [:] }
        // ignored: as above.
        let savedButtons = (try? container.decode([String: String].self, forKey: .buttons)) ?? [:]
        let known = Set(GameInput.buttons.map(\.rawValue))
        buttons = savedButtons.filter { known.contains($0.key) && known.contains($0.value) && $0.key != $0.value }
        if Set(GameInput.buttons.map(sent(by:))).count != GameInput.buttons.count { buttons = [:] }
    }
}
