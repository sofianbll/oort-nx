import Combine
import OortLibrary
import SwiftUI

/// What Keys and buttons shows and changes: the device, what is chosen on its drawing, and the wait for a new key
/// or button. The screen draws it; a test drives it without a window or a controller.
@MainActor final class KeysAndButtonsModel: ObservableObject {
    enum Device: Hashable { case pad(String), keyboard }
    enum Focus: Hashable { case devices, drawing, change, reset, about(Int) }

    /// A connected controller, as this screen needs it.
    struct Pad: Equatable {
        let id: String
        let kind: ControllerShape.Kind
    }

    /// Reads the next button of one controller; the answer is nil when it gave up. Returns how to stop, or nil when it cannot.
    typealias ButtonWait = (_ pad: Pad, _ answer: @escaping @MainActor (ControllerButton?) -> Void) -> (() -> Void)?

    @Published private(set) var pads: [Pad]
    @Published private(set) var device: Device
    /// Not on the drawing at first: A then B, pressed only to see them light up, would trade places.
    @Published var focus: Focus = .devices
    /// The button chosen on the controller's drawing.
    @Published private(set) var button: ControllerButton = .a
    /// What the key chosen on the keyboard does; none until one is chosen.
    @Published private(set) var input: GameInput?
    @Published private(set) var waiting = false
    @Published private(set) var heldKeys: Set<UInt16> = []
    /// The last key pressed that plays, for its line under the keyboard.
    @Published private(set) var lastKey: UInt16?
    /// What the held keys do, for the small controller beside the keyboard.
    let hands = ControllerLive()

    private let controls: Binding<GameControls>
    private let iso: Bool
    private let wait: ButtonWait
    private var stop: (() -> Void)?
    let aboutRows: Int

    init(pads: [Pad], device: Device? = nil, controls: Binding<GameControls>, iso: Bool, aboutRows: Int = 0,
         wait: @escaping ButtonWait) {
        self.pads = pads
        self.device = device ?? pads.first.map { .pad($0.id) } ?? .keyboard
        self.controls = controls
        self.iso = iso
        self.aboutRows = aboutRows
        self.wait = wait
    }

    var devices: [Device] { pads.map { .pad($0.id) } + [.keyboard] }
    var pad: Pad? { if case let .pad(id) = device { pads.first { $0.id == id } } else { nil } }
    var values: GameControls { controls.wrappedValue }
    var selectedKey: UInt16? { input.map(values.key(for:)) }
    var playingKeys: Set<UInt16> { Set(GameInput.allCases.map(values.key(for:))) }

    /// What a controller's button sends before any change: the engine reads a Nintendo pad by its names, any other by its places.
    static func input(of button: ControllerButton, on kind: ControllerShape.Kind) -> GameInput? {
        switch ControllerShape.of(kind).switchName(button) {
        case .a: .a
        case .b: .b
        case .x: .x
        case .y: .y
        case .l: .l
        case .r: .r
        case .zl: .zl
        case .zr: .zr
        case .l3: .leftPress
        case .r3: .rightPress
        case .menu: .plus
        // On a PlayStation controller the game reads Create; the touchpad is only Oort's View.
        case .view where kind != .playstation, .capture where kind == .playstation: .minus
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .home, .capture, .view: nil
        }
    }

    /// The buttons the drawing lets a player change: the cross is one thing there, so its four directions stay.
    static func changeable(on kind: ControllerShape.Kind) -> Set<ControllerButton> {
        Set(ControllerButton.allCases.filter { input(of: $0, on: kind) != nil }).subtracting([.up, .down, .left, .right])
    }

    /// Where a function sits on a Switch controller.
    static func button(of input: GameInput) -> ControllerButton? {
        ControllerButton.allCases.first { Self.input(of: $0, on: .switchPro) == input }
    }

    // MARK: Devices

    func show(_ device: Device) {
        guard device != self.device, devices.contains(device) else { return }
        cancel()
        releaseKeys()
        self.device = device
        keepButton()
    }

    func update(_ pads: [Pad]) {
        guard pads != self.pads else { return }
        self.pads = pads
        guard !devices.contains(device) else { return }
        cancel()
        device = devices[0]
        keepButton()
    }

    /// − is Create on a PlayStation controller and View on the others: the choice follows it.
    private func keepButton() {
        guard let pad, Self.input(of: button, on: pad.kind) == nil else { return }
        button = pad.kind == .playstation ? .capture : .view
    }

    func step(_ step: Int) {
        let all = devices, index = all.firstIndex(of: device) ?? 0
        show(all[(index + step + all.count) % all.count])
    }

    // MARK: Choosing

    func select(_ button: ControllerButton) {
        guard !waiting, let pad, Self.changeable(on: pad.kind).contains(button) else { return }
        self.button = button
        focus = .drawing
    }

    func select(key code: UInt16) {
        guard let input = values.input(onKey: code) else { return }
        select(input)
    }

    func select(_ input: GameInput) {
        guard !waiting else { return }
        self.input = input
        focus = .drawing
    }

    // MARK: Changing

    func change() {
        guard !waiting else { return }
        guard let pad else {
            // Nothing chosen yet: the first button takes the choice, and Change is one press further.
            guard input != nil else { return select(GameInput.a) }
            waiting = true
            return
        }
        waiting = true
        stop = wait(pad) { [weak self] pressed in self?.took(pressed, on: pad) }
        if stop == nil { waiting = false }
    }

    private func took(_ pressed: ControllerButton?, on pad: Pad) {
        guard waiting, device == .pad(pad.id) else { return }
        waiting = false
        stop = nil
        guard let pressed, let old = Self.input(of: button, on: pad.kind), let new = Self.input(of: pressed, on: pad.kind) else { return }
        controls.wrappedValue.move(old, to: new)
        button = pressed
    }

    func cancel() {
        stop?()
        stop = nil
        waiting = false
    }

    func reset() {
        cancel()
        if device == .keyboard { controls.wrappedValue.resetKeys() } else { controls.wrappedValue.resetButtons() }
    }

    // MARK: Keyboard

    /// True when the key was taken here: a new key for a function, or the end of the wait.
    func keyDown(_ code: UInt16, repeated: Bool) -> Bool {
        if waiting {
            // The Return that started the wait may still repeat.
            guard !repeated else { return true }
            if code == 53 { cancel() } else if device == .keyboard, let input, OortMacKeyboard.canPlay(code, iso: iso) {
                controls.wrappedValue.setKey(code, for: input)
                waiting = false
                press(code)
            }
            return true
        }
        guard device == .keyboard, playingKeys.contains(code) else { return false }
        if !repeated { press(code) }
        return true
    }

    private func press(_ code: UInt16) {
        heldKeys.insert(code)
        lastKey = code
        if let button = values.input(onKey: code).flatMap(Self.button(of:)) { hands.receive(.button(button, true)) }
        lean()
    }

    func keyUp(_ code: UInt16) {
        guard heldKeys.remove(code) != nil else { return }
        if let button = values.input(onKey: code).flatMap(Self.button(of:)) { hands.receive(.button(button, false)) }
        lean()
    }

    /// Oort may miss the end of a press when another app comes forward.
    func releaseKeys() {
        heldKeys = []
        hands.reset()
    }

    private func lean() {
        func held(_ input: GameInput) -> Float { heldKeys.contains(values.key(for: input)) ? 1 : 0 }
        hands.receive(.leftStick(SIMD2(held(.stickRight) - held(.stickLeft), held(.stickUp) - held(.stickDown))))
    }

    // MARK: Controller and arrows

    /// `columns` is the drawing's labels, left then right, top to bottom.
    func move(_ direction: ControllerDirection, columns: [[ControllerButton]]) {
        guard !waiting else { return }
        switch (focus, direction) {
        case (.devices, .left): step(-1)
        case (.devices, .right): step(1)
        case (.devices, .down): if device == .keyboard, input == nil { select(GameInput.a) } else { focus = .drawing }
        case (.devices, .up): break
        case (.drawing, _): device == .keyboard ? moveOnKeyboard(direction) : moveOnPad(direction, columns)
        case (.change, .right): focus = .reset
        case (.reset, .left): focus = .change
        case (.change, .up), (.reset, .up): focus = .drawing
        case (.change, .down), (.reset, .down): if aboutRows > 0 { focus = .about(0) }
        case (.change, .left), (.reset, .right): break
        case let (.about(row), .up): focus = row == 0 ? .change : .about(row - 1)
        case let (.about(row), .down): focus = .about(min(row + 1, aboutRows - 1))
        case (.about, _): break
        }
    }

    private func moveOnKeyboard(_ direction: ControllerDirection) {
        guard let from = selectedKey else { return select(GameInput.a) }
        if let next = OortMacKeyboard.next(from: from, direction, among: playingKeys, iso: iso) { return select(key: next) }
        leave(direction)
    }

    private func moveOnPad(_ direction: ControllerDirection, _ columns: [[ControllerButton]]) {
        guard let column = columns.firstIndex(where: { $0.contains(button) }),
              let row = columns[column].firstIndex(of: button) else {
            if let first = columns.joined().first { select(first) }
            return
        }
        switch direction {
        case .up where row > 0: select(columns[column][row - 1])
        case .down where row + 1 < columns[column].count: select(columns[column][row + 1])
        case .left where column > 0, .right where column + 1 < columns.count:
            let other = columns[direction == .left ? column - 1 : column + 1]
            if !other.isEmpty { select(other[min(row, other.count - 1)]) }
        default: leave(direction)
        }
    }

    private func leave(_ direction: ControllerDirection) {
        if direction == .up { focus = .devices } else if direction == .down { focus = .change }
    }

    func confirm() {
        switch focus {
        case .drawing, .change: change()
        case .reset: reset()
        case .devices, .about: break
        }
    }
}
