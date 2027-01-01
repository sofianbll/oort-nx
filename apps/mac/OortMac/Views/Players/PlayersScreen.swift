import AppKit
import SwiftUI
import OortLibrary

/// Players, from Settings › Controllers and from a game's options: one card per connected controller, with its player.
struct PlayersScreen: View {
    @ObservedObject var model: PlayersScreenModel
    let onClose: () -> Void
    var live: (String) -> ControllerLive = { GameControllerService.shared.live(for: $0) }

    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @State private var hover = SeleneHoverFocus()

    var body: some View {
        SeleneOverlay(style: .page, onOutside: onClose) {
            VStack(spacing: 0) {
                stage
                SeleneHintsBar(left: [HintItem(.b, "Back", action: onClose)], right: commandHints)
            }
        }
        .environment(\.seleneMinimumFont, 12)
    }

    private var commandHints: [HintItem] {
        if model.loading { return [] }
        if !model.readable { return [HintItem(.a, "Retry", action: confirm)] }
        return model.focus == nil ? [] : [HintItem(.a, "Change player", action: confirm)]
    }

    private var stage: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.section)) {
            Text(verbatim: L10n.text("Players", context: localization))
                .seleneFont(.screen, .semibold)
                .foregroundStyle(SeleneTheme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: model.sentence(localization))
                .seleneFont(.row)
                .foregroundStyle(SeleneTheme.ink75)
                .fixedSize(horizontal: false, vertical: true)
            if model.readable {
                grid
            } else if !model.loading {
                SelenePillButton(title: "Retry", focused: true, scalesOnFocus: false, action: confirm)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, canvas.u(SeleneTokens.Space.chromeGutter))
        .padding(.top, canvas.u(SeleneTokens.Space.stageHeader))
        .contentShape(Rectangle())
        .onTapGesture {}
    }

    private var grid: some View {
        let cards = model.cards, focus = model.focus, size = model.size
        let gap = canvas.u(SeleneTokens.Space.large)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: size.columns), spacing: gap) {
                    ForEach(cards) { card in
                        playerCard(card, size: size, focused: card.id == focus).id(card.id)
                    }
                }
                // Room for the ring of the cards at the edges.
                .padding(canvas.u(SeleneTokens.Space.tight))
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: focus) { _, id in proxy.scrollTo(id) }
        }
        .padding(-canvas.u(SeleneTokens.Space.tight))
    }

    private func playerCard(_ card: PlayerCard, size: OortControllerCardSize, focused: Bool) -> some View {
        OortPlayerCard(size: size, number: card.number, name: card.name(localization), profile: card.profile,
                       isNobody: card.holder == .nobody, model: card.model(localization), power: card.power, focused: focused,
                       action: { model.changePlayer(card.id) }) {
            if let pad = card.pad {
                OortControllerView(live: live(pad.id), kind: .init(brand: pad.kind, name: pad.name ?? ""), width: size.playerDrawing)
            } else {
                OortMacKeyboardDrawing(rows: OortMacKeyboardDrawing.gameKeys, width: size.playerDrawing)
            }
        }
        .onHover { if hover.moved($0) { model.point(at: card.id) } }
    }

    private func confirm() {
        if model.readable, let id = model.focus { model.changePlayer(id) }
        else if !model.readable, !model.loading { Task { await model.load() } }
    }

    func handleController(_ action: GamepadAction) {
        let previous = model.focus
        switch action {
        case .navigateUp, .navigateDown, .navigateLeft, .navigateRight: model.move(action)
        case .confirm: confirm()
        case .cancel: onClose()
        default: break
        }
        if previous != model.focus { SoundEffectService.shared.play(.focus) }
    }

    func handleKey(_ event: NSEvent) -> NSEvent? {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
        let action: GamepadAction
        switch event.keyCode {
        case 48:
            model.step(event.modifierFlags.contains(.shift) ? -1 : 1)
            return nil
        case 126: action = .navigateUp
        case 125: action = .navigateDown
        case 123: action = .navigateLeft
        case 124: action = .navigateRight
        case 36, 49, 76: action = .confirm
        case 53: action = .cancel
        default: return event
        }
        if !event.isARepeat || (action != .confirm && action != .cancel) { handleController(action) }
        return nil
    }
}
