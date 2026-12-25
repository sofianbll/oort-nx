import SwiftUI
import AppKit
import OortLibrary

extension Notification.Name {
    static let nxControlsGamepadAction = Notification.Name("NXControlsGamepadAction")
}

/// Library navigation is a guide; what plays in a game is Keys and buttons, where it can be changed.
struct ControlsView: View {
    var layout: GamepadLayout = .arcane
    let onClose: () -> Void
    let canHandleInput: () -> Bool
    @ObservedObject private var controller = GameControllerService.shared
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @State private var inGame: Bool
    @State private var focus = 0
    /// The kind shown: the connected one until another is picked.
    @State private var picked: ControllerShape.Family?
    @State private var keyMonitor: Any?
    /// Opened on the game's keys: Back leaves, instead of returning to the library's guide.
    private let openedInGame: Bool
    private let onKeyboard: Bool
    @Binding private var controls: GameControls
    private let pads: [KeysAndButtonsView.Pad]

    init(layout: GamepadLayout = .arcane, inGame: Bool = false, onKeyboard: Bool = false,
         controls: Binding<GameControls> = .constant(.init()), pads: [KeysAndButtonsView.Pad] = [],
         canHandleInput: @escaping () -> Bool, onClose: @escaping () -> Void) {
        self.layout = layout
        _inGame = State(initialValue: inGame)
        openedInGame = inGame
        self.onKeyboard = onKeyboard
        _controls = controls
        self.pads = pads
        self.canHandleInput = canHandleInput
        self.onClose = onClose
    }

    private var connectedKind: ControllerShape.Kind {
        .init(brand: controller.activeBrand, name: controller.activeControllerName)
    }

    private var shownKind: ControllerShape.Kind { picked?.kind(connected: connectedKind) ?? connectedKind }

    /// What each button of the shown controller does, by its place on it.
    private var entries: [OortControllerMap.Entry] {
        Self.libraryEntries(layout, kind: shownKind, hasHome: controller.homeAccess.hasHome || !controller.isGamepadConnected)
    }

    static func libraryEntries(_ layout: GamepadLayout, kind: ControllerShape.Kind, hasHome: Bool) -> [OortControllerMap.Entry] {
        [.init(button: .up, name: "✚", title: L10n.text("Move"))] + layout.guide(hasHome: hasHome).map { binding in
            .init(button: binding.button, name: ButtonPrompts.label(binding.prompt, style: kind.names, connected: .other),
                  title: L10n.text(binding.tap.guideTitle),
                  hold: binding.hold.map { L10n.format("Hold: %@", [L10n.text($0.guideTitle)]) })
        }
    }

    private func nextKind() {
        let all = ControllerShape.Family.allCases
        picked = all[(all.firstIndex(of: .init(shownKind))! + 1) % all.count]
    }

    private var rows: [(String, String)] {
        let pad = ConnectedPad(connected: controller.isGamepadConnected, brand: controller.activeBrand)
        return [
            ("Move", L10n.text("Arrows · D-pad or left stick")),
        ] + layout.guide(hasHome: controller.homeAccess.hasHome)
            .map { (L10n.text($0.tap.guideTitle), $0.summary(style: .automatic, pad: pad)) } + [
            (L10n.text("Search everywhere"), PaletteAction.paletteShortcut),
            (L10n.text("Menu"), "⇧⌘K"),
            (L10n.text("Settings"), "⌘,"),
            (L10n.text("Search"), "⌘F"),
            (L10n.text("Profiles"), "⇧⌘P"),
            (L10n.text("Move a tile"), L10n.text("Options of the card, then Move"))
        ]
    }

    var body: some View {
        if inGame {
            KeysAndButtonsView(pads: pads, onKeyboard: onKeyboard, controls: $controls, canHandleInput: canHandleInput) {
                if openedInGame { onClose() } else { inGame = false }
            }
        } else {
            libraryGuide
        }
    }

    private var libraryGuide: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.small)) {
                        Text(L10n.text("Controls"))
                            .seleneFont(.screen)
                            .foregroundColor(SeleneTheme.ink)
                        Text(L10n.text("Navigate Oort."))
                            .seleneFont(.text)
                            .foregroundColor(SeleneTheme.ink60)
                            .padding(.bottom, canvas.u(SeleneTokens.Space.control))
                        SeleneSegmented(selection: $inGame, options: [(false, L10n.text("Library")), (true, L10n.text("In game"))])
                            .padding(.bottom, canvas.u(SeleneTokens.Space.control))
                        SeleneSegmented(selection: Binding(get: { .init(shownKind) }, set: { picked = $0 }),
                                        options: ControllerShape.Family.allCases.map { ($0, $0.kind(connected: connectedKind).title) })
                        OortControllerMap(kind: shownKind, entries: entries)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, canvas.u(SeleneTokens.Space.section))
                        SeleneOptionRow(icon: .gamepad, title: L10n.text("Controller"),
                            about: controller.isGamepadConnected ? controller.activeControllerName : L10n.text("Not connected"),
                            focused: focus == 0) {
                            Button(L10n.text("Detect")) { controller.refreshControllers() }
                                .buttonStyle(OortPressStyle())
                                .seleneFont(.text, .semibold)
                                .foregroundColor(SeleneTheme.glyph)
                        }
                        .id(0)
                        ForEach(rows.indices, id: \.self) { index in
                            SeleneOptionRow(icon: nil, title: rows[index].0,
                                about: rows[index].1, focused: focus == index + 1) { EmptyView() }
                                .id(index + 1)
                        }
                    }
                    .padding(.horizontal, canvas.u(SeleneTokens.Space.section))
                    .padding(.top, canvas.u(SeleneTokens.Space.pageTopCompact))
                    .padding(.bottom, canvas.u(SeleneTokens.Space.dialogInset))
                    .frame(maxWidth: max(700, canvas.u(1120)), alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
                .scrollIndicators(.hidden)
                .onChange(of: focus) { _, value in
                    withAnimation(reduceMotion ? nil : SeleneTheme.quick) { proxy.scrollTo(value, anchor: .center) }
                }
            }
            SeleneHintsBar(left: [HintItem(.b, L10n.text("Back"), action: onClose)],
                right: [HintItem(.rb, L10n.text("In game")) { inGame = true },
                        HintItem(.x, L10n.text("Other controller"), action: nextKind)])
        }
        .background(SeleneBackdrop())
        .environment(\.seleneMinimumFont, 12)
        .onAppear(perform: installKeyMonitor)
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: .nxControlsGamepadAction)) { note in
            if let action = note.object as? GamepadAction { handle(action) }
        }
    }

    private func handle(_ action: GamepadAction) {
        guard canHandleInput() else { return }
        switch action {
        case .cancel: onClose()
        case .tabNext, .navigateRight: inGame = true
        case .navigateUp: focus = max(0, focus - 1)
        case .navigateDown: focus = min(rows.count, focus + 1)
        case .secondaryAction: nextKind()
        case .confirm: if focus == 0 { controller.refreshControllers() }
        default: break
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard canHandleInput(), let window = event.window, !window.isSheet,
                  window.attachedSheet == nil, NSApp.modalWindow == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            switch event.keyCode {
            case 53: handle(.cancel)
            case 126: handle(.navigateUp)
            case 125: handle(.navigateDown)
            case 124, 14: handle(.tabNext)
            case 36, 76, 49: handle(.confirm)
            case 7: handle(.secondaryAction)
            default: return event
            }
            return nil
        }
    }
}
