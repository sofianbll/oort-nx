import SwiftUI
import AppKit
import OortLibrary

/// Options › Details and artwork › Identify the game, for an app of this Mac. `IdentifyGame` decides what is asked and
/// when; this view draws its rows and keeps the page the player links.
///
/// Input: Up/Down move, A or a click activates, B (or Esc) returns to Options. In the title, Return or Esc ends typing.
struct IdentifyGameView: View {
    @ObservedObject var viewModel: AppViewModel
    let game: CatalogGame
    let onClose: () -> Void

    @ObservedObject private var igdb = IGDBSettings.shared
    @State private var model: IdentifyGame
    @State private var typing = false
    @State private var keyMonitor: Any?
    @FocusState private var fieldFocused: Bool

    init(viewModel: AppViewModel, game: CatalogGame, onClose: @escaping () -> Void) {
        self.viewModel = viewModel
        self.game = game
        self.onClose = onClose
        let source = GameMatches.shared.match(game.personalizationKey)?.source ?? .launchBox
        _model = State(initialValue: IdentifyGame(title: game.name, source: source, search: viewModel.macShortcuts.searchMatches))
    }

    var body: some View {
        OortPage(title: L10n.text("Identify the game"), preset: .legacyBackdrop, scrollFocus: model.focus, initialFocus: .search,
                 back: HintItem(.b, "Back", action: close), confirm: hint) {
            OortReadout(text: "\(game.name) · \(L10n.text("Options")) › \(L10n.text("Details and artwork"))", preset: .quiet)
            section(L10n.text("Where to search"), GameMatchSource.allCases.map(IdentifyGame.Row.source))
            section(L10n.text("What to search for"), [.title, .search])
            if case .found(let results) = model.state {
                section(L10n.count("%lld results to check, nothing is linked yet", results.count), results.indices.map(IdentifyGame.Row.result))
            } else if let message = model.rows.last, message != .search {
                OortSettingsGroup { row(message) }
            }
        }
        .onAppear(perform: installKeyMonitor)
        .onDisappear {
            model.cancel()
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
            keyMonitor = nil
        }
        .onChange(of: fieldFocused) { _, focused in if !focused { endTyping() } }
        .onReceive(NotificationCenter.default.publisher(for: .nxGameOptionsGamepadAction)) { note in
            if let action = note.object as? GamepadAction { handle(action) }
        }
    }

    // MARK: - Rows

    private func section(_ title: String, _ rows: [IdentifyGame.Row]) -> some View {
        OortSection(title: title) {
            OortSettingsGroup { ForEach(rows, id: \.self) { row($0) } }
        }
    }

    private func row(_ row: IdentifyGame.Row) -> some View {
        let text = describe(row)
        return SeleneOptionRow(icon: nil, title: text.title, about: text.about, focused: model.focus == row, enabled: isEnabled(row),
                               aboutIsHelp: false, detail: row == .title && typing ? AnyView(field) : nil) {
            if row == .source(model.source) {
                MaterialIconView(.check, size: SeleneTokens.Space.large).foregroundColor(SeleneTheme.focus)
            } else if let action = text.action {
                SeleneValueChip(text: L10n.text(action))
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.move(to: row)
            press(row)
        }
        .containerValue(\.oortSettingsRow, true)
        .id(row)
        .accessibilityElement(children: row == .title && typing ? .contain : .ignore)
        .accessibilityLabel([text.title, text.about].compactMap { $0 }.joined(separator: ". "))
        .accessibilityValue(text.action.map { L10n.text($0) } ?? "")
        .accessibilityAddTraits(row == .source(model.source) ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { press(row) }
    }

    private var field: some View {
        OortSearchField(query: $model.title, lit: true, preset: .list) {
            TextField(L10n.text("What to search for"), text: $model.title).focused($fieldFocused).onSubmit(endTyping)
        }
        .onAppear { fieldFocused = true }
    }

    /// `action` is what A does there, as a catalog key.
    private func describe(_ row: IdentifyGame.Row) -> (title: String, about: String?, action: String?) {
        let source = model.source.name
        switch row {
        case .source(.igdb) where !igdb.isConfigured:
            return ("IGDB", L10n.text("IGDB is optional · connect it in Settings → Online services."), nil)
        case .source(let one):
            return (one.name, L10n.text(one == model.source ? "Chosen for this search." : "Select this row to search here."), nil)
        case .title:
            return ("\(model.title) · \(L10n.text("Mac"))", L10n.format("Nothing is sent to %@ before you start the search.", [source]), typing ? nil : "Edit")
        case .search: return (L10n.text("Search"), nil, nil)
        case .stop:
            return (L10n.text("Searching"), L10n.format("%@ is looking for “%@” on Mac. Your page does not change.", [source, model.title]), "Cancel the search")
        case .result(let index):
            guard case .found(let results) = model.state, results.indices.contains(index) else { return ("", nil, nil) }
            return (results[index].match.title, results[index].summary(), "Match: Link")
        case .editTitle: return (L10n.text("No result on Mac"), L10n.text("Refine the title or try another source."), "Edit the search")
        case .otherSource where model.state == .failed(.limited):
            return (L10n.text("IGDB limit reached"), L10n.text("When it starts again is unknown. Use another source or keep your page."), "Choose a source")
        case .otherSource:
            return (L10n.format("%@ does not answer", [source]),
                    L10n.text("Your page has not changed. Check the connection or try another source."), "Choose a source")
        }
    }

    private func isEnabled(_ row: IdentifyGame.Row) -> Bool {
        switch row {
        case .source(.igdb): return igdb.isConfigured
        case .search: return model.canSearch
        default: return true
        }
    }

    private var hint: HintItem? {
        if typing { return HintItem(.a, "Done", action: endTyping) }
        guard isEnabled(model.focus) else { return nil }
        return HintItem(.a, describe(model.focus).action ?? (model.focus == .search ? "Search" : "Select")) { press(model.focus) }
    }

    // MARK: - Actions

    private func press(_ row: IdentifyGame.Row) {
        SoundEffectService.shared.play(isEnabled(row) ? .click : .error)
        guard isEnabled(row) else { return }
        switch row {
        case .source(let source): model.choose(source)
        case .title, .editTitle:
            model.move(to: .title)
            typing = true
        case .search: search()
        case .stop: model.cancel()
        case .result(let index): link(index)
        case .otherSource: model.showOtherSource()
        }
    }

    private func search() {
        do { try GameMatches.shared.noteSearch(game.personalizationKey) } catch { return saveFailed() }
        model.start()
    }

    /// The link alone: the player's text and pictures stay as they are.
    private func link(_ index: Int) {
        guard case .found(let results) = model.state, results.indices.contains(index) else { return }
        do {
            try GameMatches.shared.link(results[index].match, key: game.personalizationKey, game: game.id,
                                        offers: viewModel.undoOffers, undoFailed: saveFailed)
            close()
        } catch { saveFailed() }
    }

    private func saveFailed() {
        viewModel.showSettingsNotice(title: "Identify the game", message: L10n.text("Your changes could not be saved. Try again."))
    }

    private func endTyping() {
        guard typing else { return }
        typing = false
        if model.title.allSatisfy(\.isWhitespace) { model.title = game.name }
        model.move(to: .search)
    }

    /// Next turn of the run loop: Options behind must not take this same press.
    private func close() { RunLoop.main.perform { MainActor.assumeIsolated { onClose() } } }

    // MARK: - Input

    private var ownsInput: Bool {
        viewModel.optionsGameID == game.id && !viewModel.shellDialogOwnsInput && !viewModel.isWelcomeOpen
            && viewModel.settingsNotice == nil
    }

    private func handle(_ action: GamepadAction) {
        guard ownsInput else { return }
        if typing {
            if action == .confirm || action == .cancel { endTyping() }
            return
        }
        switch action {
        case .navigateUp, .navigateDown:
            if model.move(by: action == .navigateUp ? -1 : 1) { SoundEffectService.shared.play(.focus) }
        case .confirm: press(model.focus)
        case .cancel: close()
        default: break
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard ownsInput, !NativeMenuCommands.shared.isTracking, let window = event.window, !window.isSheet,
                  window.attachedSheet == nil, NSApp.modalWindow == nil,
                  event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  // The field keeps its keys, except Esc.
                  !(window.firstResponder is NSText) || event.keyCode == 53,
                  let action = ScreenView.keyAction(event.keyCode) else { return event }
            if !event.isARepeat || action != .confirm { handle(action) }
            return nil
        }
    }
}
