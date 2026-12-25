import AppKit
import OortLibrary
import SwiftUI

/// Settings › Controllers › Keys and buttons: a connected controller or the Mac's keyboard, drawn large with what each
/// button or key does in a game, lit as it is pressed. Change gives a function another button or key; Reset goes back
/// to the engine's own.
struct KeysAndButtonsView: View {
    /// A connected controller as the player knows it: its name, its place, who holds it.
    struct Pad: Equatable {
        let id: String
        let kind: ControllerShape.Kind
        let name: String
        let number: Int?
        let owner: String?
    }

    @ObservedObject private var controller: GameControllerService
    @StateObject private var model: KeysAndButtonsModel
    @Binding private var controls: GameControls
    private let pads: [Pad]
    private let mac: MacKeyboardLayout
    private let iso: Bool
    private let canHandleInput: () -> Bool
    private let onClose: () -> Void
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @Environment(\.nxAppLocale) private var localization
    @State private var keyMonitor: Any?

    init(pads: [Pad], onKeyboard: Bool = false, controls: Binding<GameControls>, mac: MacKeyboardLayout = .current,
         iso: Bool = MacKeyboardLayout.isISO, controller: GameControllerService = .shared,
         canHandleInput: @escaping () -> Bool, onClose: @escaping () -> Void) {
        self.pads = pads
        self.mac = mac
        self.iso = iso
        self.canHandleInput = canHandleInput
        self.onClose = onClose
        _controller = ObservedObject(wrappedValue: controller)
        _controls = controls
        _model = StateObject(wrappedValue: KeysAndButtonsModel(
            pads: pads.map { .init(id: $0.id, kind: $0.kind) }, device: onKeyboard ? .keyboard : nil, controls: controls,
            iso: iso, aboutRows: Self.about(controls.wrappedValue, mac: mac, context: L10n.context).count) { pad, answer in
                controller.waitForButton(on: pad.id, among: KeysAndButtonsModel.changeable(on: pad.kind)) { button in
                    MainActor.assumeIsolated { answer(button) }
                }
            })
    }

    private func text(_ key: String) -> String { L10n.text(key, context: localization) }
    private func format(_ key: String, _ arguments: [CVarArg]) -> String { L10n.format(key, arguments, context: localization) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.control)) {
                        Text(text("Keys and buttons")).seleneFont(.screen).foregroundStyle(SeleneTheme.ink)
                        ScrollView(.horizontal) {
                            OortSegmented(selection: Binding(get: { model.device }, set: model.show), options: tabs,
                                          focused: model.focus == .devices ? model.device : nil)
                        }
                        .scrollIndicators(.hidden)
                        .id(KeysAndButtonsModel.Focus.devices)
                        if let pad { padPage(pad) } else { keyboardPage }
                        footer
                        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
                            let rows = Self.about(controls, mac: mac, context: localization)
                            ForEach(rows.indices, id: \.self) { index in
                                SeleneOptionRow(icon: nil, title: rows[index].0, about: rows[index].1,
                                                focused: model.focus == .about(index)) { EmptyView() }
                                    .id(KeysAndButtonsModel.Focus.about(index))
                            }
                        }
                        .padding(.top, canvas.u(SeleneTokens.Space.group))
                    }
                    .frame(maxWidth: canvas.u(SeleneTokens.Space.pageMeasure), alignment: .leading)
                    .padding(.horizontal, canvas.u(SeleneTokens.Space.section))
                    .padding(.top, canvas.u(SeleneTokens.Space.pageTopCompact))
                    .padding(.bottom, canvas.u(SeleneTokens.Space.dialogInset))
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .onChange(of: model.focus) { _, focus in
                    withAnimation(Motion.focus(reduceMotion)) { proxy.scrollTo(focus) }
                }
            }
            hints
        }
        .background(SeleneBackdrop())
        .environment(\.seleneMinimumFont, SeleneTokens.Space.textFloorPoints)
        .animation(Motion.focus(reduceMotion), value: model.waiting)
        .onChange(of: pads) { _, pads in model.update(pads.map { .init(id: $0.id, kind: $0.kind) }) }
        .onAppear(perform: installKeyMonitor)
        .onDisappear {
            model.cancel()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            model.cancel()
            model.releaseKeys()
        }
        .onReceive(NotificationCenter.default.publisher(for: .nxControlsGamepadAction)) { note in
            if let action = note.object as? GamepadAction { handle(action) }
        }
    }

    // MARK: Devices

    private var pad: Pad? { model.pad.flatMap { shown in pads.first { $0.id == shown.id } } }

    private var tabs: [(KeysAndButtonsModel.Device, String)] {
        model.pads.compactMap { shown in pads.first { $0.id == shown.id } }.map { pad in
            (.pad(pad.id), pad.number.map { "\(pad.name) · " + format("P%lld", [$0]) } ?? pad.name)
        } + [(.keyboard, text("Keyboard"))]
    }

    // MARK: A controller

    @ViewBuilder private func padPage(_ pad: Pad) -> some View {
        sentence(pad.owner.map {
            format("What each button of %1$@’s %2$@ controller sends to the game. Press one: it lights up on the drawing and in its label.",
                   [$0, pad.name])
        } ?? text("What each button of this controller sends to the game. Press one: it lights up on the drawing and in its label."))
        OortControllerMap(kind: pad.kind, entries: entries(pad.kind), live: controller.live(for: pad.id),
                          selected: model.button, onSelect: model.select)
            .frame(maxWidth: .infinity)
            .id(KeysAndButtonsModel.Focus.drawing)
    }

    private func entries(_ kind: ControllerShape.Kind) -> [OortControllerMap.Entry] {
        let buttons: [ControllerButton] = [.a, .b, .x, .y, .l, .r, .zl, .zr, .l3, .r3, .menu, .view, .capture]
        return [.init(button: .up, name: "✚", title: text("Controls: D-pad"))] + buttons.compactMap { button in
            guard let input = KeysAndButtonsModel.input(of: button, on: kind) else { return nil }
            return .init(button: button, name: Self.printed(button, on: kind), title: sent(controls.sent(by: input), by: button))
        }
    }

    /// The mark on the button itself, as the drawing has it.
    static func printed(_ button: ControllerButton, on kind: ControllerShape.Kind) -> String {
        for part in ControllerShape.of(kind).parts where part.button == button {
            switch part.figure {
            case .face(let name) where !name.isEmpty, .small(let name) where !name.isEmpty: return name
            default: break
            }
        }
        let prompts: [ControllerButton: PromptButton] = [.l: .lb, .r: .rb, .zl: .lt, .zr: .rt, .menu: .menu, .view: .view]
        if let prompt = prompts[button] { return ButtonPrompts.label(prompt, style: kind.names, connected: .other) }
        return button == .l3 ? "L3" : button == .r3 ? "R3" : button == .capture ? GamePad.create : ""
    }

    private func sent(_ input: GameInput, by button: ControllerButton) -> String {
        switch input {
        case .a, .b, .x, .y: format("Switch %@", [input.rawValue])
        case .leftPress where button == .l3: text("Left stick")
        case .rightPress where button == .r3: text("Right stick")
        default: mark(input)
        }
    }

    // MARK: The keyboard

    @ViewBuilder private var keyboardPage: some View {
        sentence(format("Keys as printed on this Mac (%@). Each key that plays shows the button it presses.", [mac.family.title]))
        HStack(alignment: .center, spacing: canvas.u(SeleneTokens.Space.large)) {
            OortMacKeyboard(iso: iso, name: keyName, play: { code in
                controls.input(onKey: code).map { .init(mark: markOnKey($0, code), spoken: spoken($0)) }
                // From this view's own binding: while drawing, SwiftUI gives the model's the value it first had.
            }, held: model.heldKeys, selected: model.input.map(controls.key(for:)), onSelect: { model.select(key: $0) })
            // The functions are a Switch controller's: its drawing names them whatever is connected.
            OortControllerPicker(kind: .switchPro, live: model.hands, selected: model.input.flatMap(KeysAndButtonsModel.button(of:)),
                                 width: SeleneTokens.Space.controllerDrawingMedium) { button in
                if let input = KeysAndButtonsModel.input(of: button, on: .switchPro) { model.select(input) }
            }
        }
        .frame(maxWidth: .infinity)
        .id(KeysAndButtonsModel.Focus.drawing)
        HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
            if let code = model.lastKey, let input = controls.input(onKey: code) {
                OortTag(text: format("%1$@ pressed → %2$@", [keyName(code), mark(input)]), icon: .keyboard, tone: SeleneTheme.glyph)
            }
            OortTag(text: format("%@ → left stick", [keyNames([.stickUp, .stickLeft, .stickDown, .stickRight])]), icon: .openWith)
            OortTag(text: keyNames([.a, .b, .x, .y]) + " → A B X Y", icon: .apps)
        }
    }

    private func keyName(_ code: UInt16) -> String { Self.keyName(code, mac: mac, context: localization) }

    /// A key as the drawing names it: its mark when it prints no letter.
    static func keyName(_ code: UInt16, mac: MacKeyboardLayout, context: AppLocale) -> String {
        code == OortMacKeyboard.space ? L10n.text("Key: Space", context: context)
            : OortMacKeyboard.rows(iso: true).joined().first { $0.code == code }?.mark ?? mac.printed(code)
    }

    private func keyNames(_ inputs: [GameInput]) -> String { inputs.map { keyName(controls.key(for: $0)) }.joined(separator: " ") }

    /// An arrow key already points its way: the cross alone says the D-pad.
    private func markOnKey(_ input: GameInput, _ code: UInt16) -> String {
        [.left, .up, .right, .down].contains(input) && code == input.defaultKey ? "✚" : mark(input)
    }

    private func mark(_ input: GameInput) -> String {
        switch input {
        case .a, .b, .x, .y, .l, .r, .zl, .zr: input.rawValue
        case .leftPress: "L3"
        case .rightPress: "R3"
        case .plus: "+"
        case .minus: "−"
        case .left: "◀"
        case .up: "▲"
        case .right: "▶"
        case .down: "▼"
        case .stickUp: "↑"
        case .stickDown: "↓"
        case .stickLeft: "←"
        case .stickRight: "→"
        case .shake: text("Shake")
        }
    }

    private func spoken(_ input: GameInput) -> String {
        switch input {
        case .left, .up, .right, .down: text("D-pad") + " " + mark(input)
        case .stickUp, .stickDown, .stickLeft, .stickRight: text("Left stick") + " " + mark(input)
        default: mark(input)
        }
    }

    // MARK: Change and Reset

    private var chosen: String? {
        if let pad { return Self.printed(model.button, on: pad.kind) }
        return model.input.map(mark)
    }

    private var footer: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            sentence(model.waiting && model.device == .keyboard
                     ? format("Change %@: press the new key…", [chosen ?? ""])
                     : text(model.device == .keyboard
                            ? "To change a key: choose a button on the controller drawing, then press the new key."
                            : "To change a button: choose it on the drawing, then press the new one."))
                .accessibilityAddTraits(model.waiting ? .updatesFrequently : [])
            Spacer(minLength: 0)
            OortButton(title: chosen == nil ? "Controls: Change" : "Controls: Change %@", arguments: chosen.map { [$0] } ?? [],
                       focused: model.focus == .change || model.waiting, state: model.waiting ? .busy : .ready, preset: .compact,
                       action: model.change)
            OortButton(title: "Controls: Reset", focused: model.focus == .reset, preset: .compact, action: model.reset)
        }
        .id(KeysAndButtonsModel.Focus.change)
    }

    private func sentence(_ words: String) -> some View {
        Text(verbatim: words).seleneFont(.text).foregroundStyle(SeleneTheme.ink75).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: What no drawing says

    /// The engine takes Shift with the D-pad's keys, wherever the player put them.
    static func rightStick(_ controls: GameControls, mac: MacKeyboardLayout, context: AppLocale) -> String {
        let cross: [GameInput] = [.up, .left, .down, .right]
        guard cross.contains(where: { controls.key(for: $0) != $0.defaultKey }) else {
            return L10n.text("Shift + Arrow keys · Controller", context: context)
        }
        return "⇧ + " + cross.map { keyName(controls.key(for: $0), mac: mac, context: context) }.joined(separator: " ")
            + " · " + L10n.text("Controller", context: context)
    }

    /// nxnative dm/host/front_mac.m (on_key, push) and 48888df5 (home_quit.h).
    private static func about(_ controls: GameControls, mac: MacKeyboardLayout, context: AppLocale) -> [(String, String)] {
        [(L10n.text("Right stick", context: context), rightStick(controls, mac: mac, context: context))] + [
            ("Touchscreen", "Click and drag · Handheld mode"),
            ("Rumble", "Depends on the game, build and controller"),
            ("Quit the game", "⌘Q · Hold Home for 2 s, then A, in games built with the current engine"),
        ].map { (L10n.text($0.0, context: context), L10n.text($0.1, context: context)) }
    }

    // MARK: Input

    private var hints: some View {
        SeleneHintsBar(left: [
            // Every button of the controller can be the new one, B too: only the pointer and Esc can give up.
            !model.waiting ? HintItem(.b, "Back", action: onClose)
                : model.device == .keyboard ? HintItem(.b, "Cancel", action: model.cancel)
                : HintItem(nil, "Cancel", glyph: .close, action: model.cancel),
        ], right: model.waiting || model.devices.count < 2 ? []
            : [HintItem(.rb, "Other controller") { model.step(1) }])
    }

    private func handle(_ action: GamepadAction) {
        guard canHandleInput() else { return }
        if model.waiting {
            if action == .cancel { model.cancel() }
            return
        }
        switch action {
        case .cancel: onClose()
        case .tabPrevious: model.step(-1)
        case .tabNext: model.step(1)
        case .navigateUp: move(.up)
        case .navigateDown: move(.down)
        case .navigateLeft: move(.left)
        case .navigateRight: move(.right)
        case .confirm: model.confirm()
        default: break
        }
    }

    private func move(_ direction: ControllerDirection) {
        // From the model: the key monitor keeps the view it was installed by, with the controllers of that moment.
        model.move(direction, columns: model.pad.map { OortControllerMap.columns(entries($0.kind), $0.kind) } ?? [])
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
            guard canHandleInput(), let window = event.window, !window.isSheet,
                  window.attachedSheet == nil, NSApp.modalWindow == nil else { return event }
            if event.type == .keyUp {
                model.keyUp(event.keyCode)
                return event
            }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            let waited = model.waiting
            let played = model.keyDown(event.keyCode, repeated: event.isARepeat)
            guard !waited else { return nil }
            // Return and the arrows play too: they light up and still move the focus.
            switch event.keyCode {
            case 53: handle(.cancel)
            case 126: handle(.navigateUp)
            case 125: handle(.navigateDown)
            case 123: handle(.navigateLeft)
            case 124: handle(.navigateRight)
            case 36, 76: if !event.isARepeat { handle(.confirm) }
            case 12 where !played: handle(.tabPrevious)
            case 14 where !played: handle(.tabNext)
            default: return played ? nil : event
            }
            return nil
        }
    }
}

extension KeysAndButtonsView.Pad {
    /// Every connected controller in the players' order. The product's short name, as its own drawing's.
    static func connected(_ controllers: [ConnectedController], plan: PlayerPlan?, keyboardOwnsPlayerOne: Bool,
                          owner: (Int?) -> String?) -> [Self] {
        let numbers = ControllerPlayerNumbers.assign(controllers.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) },
                                                     plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return controllers.map { pad in
            let kind = ControllerShape.Kind(brand: pad.kind, name: pad.name ?? "")
            return Self(id: pad.id, kind: kind, name: shortName(pad, kind), number: numbers[pad.id], owner: owner(numbers[pad.id]))
        }
        .sorted { ($0.number ?? .max) < ($1.number ?? .max) }
    }

    private static func shortName(_ pad: ConnectedController, _ kind: ControllerShape.Kind) -> String {
        if let name = pad.name, name.hasPrefix("PowerA") { return "PowerA" }
        // A controller of no known family is only drawn as an Xbox one.
        if pad.kind == .generic { return pad.name ?? L10n.text("Gamepad") }
        return kind == .switchPro ? "Pro Controller" : kind.title
    }
}
