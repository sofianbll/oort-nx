import SwiftUI
import AppKit
import OortLibrary

/// Options of a game nxnative does not build (a Steam game, an app of this Mac), in Game options' look and input:
/// the short side panel, then All settings on `GameSettingsScreen`. Rows and copy come from
/// `CatalogOptionsPresentation`; this view only draws them and runs the actions. Every row acts on the record it was
/// opened for, re-read from the catalog, and nothing is written into the installed app.
///
/// Input: Up/Down move (clamped), A or a click activates, B (or Esc) or a click outside closes.
struct CatalogOptionsView: View {
    @ObservedObject var viewModel: AppViewModel
    let game: CatalogGame
    let origin: GameOptionsOrigin
    let onClose: () -> Void
    let onMove: () -> Void

    @ObservedObject private var player = SteamPlayCoordinator.shared
    @StateObject private var link: MacAppLink
    @State private var pickedRow: GameOptionsRow?
    @State private var artworkOpen = false
    @State private var artworkSlot = ArtworkSlot.cover
    @State private var metadataOpen = false
    @State private var identifyOpen = false
    @State private var fullSettingsOpen = false
    @State private var keyMonitor: Any?
    @State private var hover = SeleneHoverFocus()

    @Environment(\.seleneReduceMotion) private var reduceMotion

    init(viewModel: AppViewModel, game: CatalogGame, origin: GameOptionsOrigin,
         onClose: @escaping () -> Void, onMove: @escaping () -> Void) {
        self.viewModel = viewModel
        self.game = game
        self.origin = origin
        self.onClose = onClose
        self.onMove = onMove
        // The autoclosure runs only when Options opens, not on the shell's later redraws.
        _link = StateObject(wrappedValue: MacAppLink(game))
    }

    /// The record as the catalog holds it now: Favorite, Hidden and Locate the app change it while open.
    private var current: CatalogGame {
        viewModel.catalogGames.first { $0.id == game.id } ?? game
    }

    private var isMacApp: Bool { game.macShortcut != nil }

    private var appURL: URL? {
        isMacApp ? link.url : current.steamGame?.firstAvailableInstallation?.primaryApplication?.url
    }

    private var presentation: CatalogOptionsPresentation {
        .init(source: isMacApp ? .macApp : .steam, canPlay: isMacApp ? link.url != nil : player.canPlay(current),
              hasApp: appURL != nil, match: GameMatches.shared.match(game.personalizationKey),
              wasSearched: GameMatches.shared.wasSearched(game.personalizationKey),
              choices: isMacApp ? MacAppChoices(key: game.personalizationKey) : nil)
    }

    private var rows: [GameOptionsRow] { presentation.quickRows(origin: origin) + [.allSettings] }

    private var focusedRow: GameOptionsRow? {
        let rows = self.rows
        return GameOptionsFocus(row: pickedRow, in: rows).row(in: rows)
    }

    private var editorOpen: Bool { artworkOpen || metadataOpen || identifyOpen }

    /// Nothing over the whole app has the input.
    private var ownsInput: Bool {
        !editorOpen && !viewModel.shellDialogOwnsInput && !viewModel.isWelcomeOpen && !viewModel.showSetupCheck
            && viewModel.gameToClose == nil && viewModel.gameWithInstallFailure == nil
            && viewModel.alertMessage == nil && viewModel.settingsNotice == nil
    }

    var body: some View {
        SeleneOverlay(style: fullSettingsOpen ? .page : .options, onOutside: back) {
            ZStack(alignment: .bottom) {
                quickPanel
                SeleneHintsBar(left: [HintItem(.b, L10n.text("Back"))], right: [HintItem(.a, L10n.text("Select"))],
                               bottom: SeleneBottomScrim.hintsBottom, leftInset: 18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(fullSettingsOpen ? 0 : 1)
            .seleneOverlayOwnership(!fullSettingsOpen)

            if fullSettingsOpen {
                GameSettingsScreen(gameName: current.name, items: fullSettingsItems, canHandleInput: { ownsInput }, onClose: {
                    pickedRow = .allSettings
                    fullSettingsOpen = false
                }) { _ in EmptyView() }
                .opacity(editorOpen ? 0 : 1)
                .seleneOverlayOwnership(!editorOpen)
            }
            if artworkOpen {
                ChangeArtworkView(viewModel: viewModel, subject: PersonalizationSubject(catalog: current), slot: artworkSlot) { artworkOpen = false }
                    .transition(.opacity)
                    .zIndex(2)
            }
            if metadataOpen {
                ChangeMetadataView(viewModel: viewModel, subject: PersonalizationSubject(catalog: current)) { metadataOpen = false }
                    .transition(.opacity)
                    .zIndex(2)
            }
            if identifyOpen {
                IdentifyGameView(viewModel: viewModel, game: current) { identifyOpen = false }
                    .transition(.opacity)
                    .zIndex(2)
            }
        }
        .animation(Motion.overlay(reduceMotion), value: fullSettingsOpen)
        .animation(Motion.overlay(reduceMotion), value: editorOpen)
        .onAppear(perform: installKeyMonitor)
        .onDisappear(perform: removeKeyMonitor)
        .onReceive(NotificationCenter.default.publisher(for: .nxGameOptionsGamepadAction)) { note in
            guard let action = note.object as? GamepadAction else { return }
            handleGamepad(action)
        }
        // The app may have been moved, or put back, in the Finder meanwhile.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in link.read(current) }
        .onChange(of: current.macShortcut?.url) { link.read(current) }
        .task(id: game.id) {
            // Change metadata's Automatic is the store's text; ask for it before the panel opens.
            if !isMacApp { await SteamGameFacts.shared.load(current, language: L10n.context.language) }
        }
    }

    private var quickPanel: some View {
        let p = presentation, focused = focusedRow
        return HStack(spacing: 0) {
            Spacer(minLength: 0)
            OortSidePanel(title: current.name) {
                ForEach(rows, id: \.self) { rowView($0, p, focused: focused) }
            }
        }
    }

    private func rowView(_ row: GameOptionsRow, _ p: CatalogOptionsPresentation, focused: GameOptionsRow?) -> some View {
        SeleneOptionRow(icon: row.icon, title: p.title(row), about: p.about(row), focused: focused == row,
                        enabled: !p.isDimmed(row)) {
            if row.isToggle {
                // The row takes the click; the switch only shows the state.
                SeleneSwitch(isOn: .constant(isOn(row))).allowsHitTesting(false)
            } else if row.opensSubmenu {
                MaterialIconView(.chevron, size: 24).foregroundColor(SeleneTheme.ink60)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { activate(row) }
        .onHover { if row != focusedRow, hover.moved($0) { pickedRow = row } }
        .containerValue(\.oortSettingsRow, true)
        .id(row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(p.title(row))
        .accessibilityHint(p.about(row) ?? "")
        .accessibilityValue(value(row) ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { activate(row) }
    }

    private func isOn(_ row: GameOptionsRow) -> Bool { row == .favorite ? current.isFavorite : current.isHidden }

    private func value(_ row: GameOptionsRow) -> String? {
        row.isToggle ? L10n.text(isOn(row) ? "On" : "Off") : nil
    }

    /// The picture an app's row changes, as its tile or its page shows it; none while no background was chosen.
    private func picture(_ row: GameOptionsRow) -> AnyView? {
        let role: LibraryArtworkRole
        // Its own icon fills the preview: on a tile, it stands in a wide margin.
        if row == .changeArtwork, ArtworkPicks.shared.url(titleID: game.personalizationKey, slot: .icon) == nil,
           let icon = current.macShortcut.flatMap(MacAppIcon.image) {
            return AnyView(Image(nsImage: icon).resizable().aspectRatio(1, contentMode: .fit))
        }
        switch row {
        case .changeArtwork where isMacApp: role = .square
        case .changeBackground where ArtworkPicks.shared.url(titleID: game.personalizationKey, slot: .background) != nil: role = .hero
        default: return nil
        }
        return AnyView(CatalogNativeArtwork(game: current, role: role).aspectRatio(role == .square ? 1 : 16 / 9, contentMode: .fit))
    }

    private var fullSettingsItems: [GameSettingsCategory: [GameSettingsItem]] {
        let p = presentation
        func items(_ section: CatalogOptionsSection) -> [GameSettingsItem] {
            p.rows(section, origin: origin).map { row in
                .init(id: row.rawValue, title: p.title(row), about: p.about(row), value: value(row),
                      dimmed: p.isDimmed(row), aboutIsState: isMacApp && section == .details, picture: picture(row), activate: { perform(row) })
            }
        }
        return [.general: items(.general), .details: items(.details), .app: items(.app)]
    }

    // MARK: - Actions

    private func activate(_ row: GameOptionsRow) {
        pickedRow = row
        perform(row)
    }

    private func perform(_ row: GameOptionsRow) {
        let game = current
        let refused = presentation.isDimmed(row) && !(isMacApp && row == .play)
        SoundEffectService.shared.play(refused ? .error : .click)
        guard !refused else { return }
        switch row {
        case .play:
            // Open on an app that moved leads to the fix.
            guard presentation.canPlay else { return viewModel.macShortcuts.chooseApp(relinking: game.macShortcut) }
            onClose()
            viewModel.pressPlay(game)
        case .locateApp:
            viewModel.macShortcuts.chooseApp(relinking: game.macShortcut)
        case .removeTile:
            // The tile comes back with Undo and the app never moves: no question first.
            if viewModel.macShortcuts.remove(game.id) { onClose() }
        case .allSettings:
            fullSettingsOpen = true
        case .move:
            onMove()
        case .favorite:
            viewModel.setCatalogFavorite(game)
        case .hidden:
            let hiding = !game.isHidden
            // Close only once the hidden flag is saved: a failed save leaves the game listed.
            if viewModel.setCatalogHidden(hiding, game: game), hiding { onClose() }
        case .showInFinder:
            if let appURL { viewModel.revealInFinder(url: appURL) }
        case .changeArtwork, .changeBackground:
            artworkSlot = row == .changeBackground ? .background : isMacApp ? .icon : .cover
            artworkOpen = true
        case .changeMetadata:
            metadataOpen = true
        case .identifyGame:
            identifyOpen = true
        case .storePage:
            if let appID = game.steamGame?.appID, let url = URL(string: "https://store.steampowered.com/app/\(appID)/") {
                viewModel.openURL(url)
            }
        default:
            break
        }
    }

    // MARK: - Input

    private func moveFocus(by delta: Int) {
        let rows = self.rows
        let previous = focusedRow
        var focus = GameOptionsFocus(row: pickedRow, in: rows)
        focus.move(by: delta, count: rows.count)
        pickedRow = focus.row(in: rows)
        if focusedRow != previous { SoundEffectService.shared.play(.focus) }
    }

    private func back() {
        if !fullSettingsOpen { onClose() }
    }

    private func handleGamepad(_ action: GamepadAction) {
        // All settings, Change artwork and Change metadata read the same notifications while open.
        guard !fullSettingsOpen else { return }
        switch action {
        case .navigateUp: moveFocus(by: -1)
        case .navigateDown: moveFocus(by: 1)
        case .jumpToStart: moveFocus(by: -10_000)
        case .jumpToEnd: moveFocus(by: 10_000)
        case .confirm: if let row = focusedRow { perform(row) }
        case .cancel: back()
        default: break
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard viewModel.optionsGameID == game.id, ownsInput, !fullSettingsOpen,
                  !NativeMenuCommands.shared.isTracking,
                  let window = event.window, !window.isSheet, window.attachedSheet == nil,
                  NSApp.modalWindow == nil, !(window.firstResponder is NSText) else { return event }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            switch event.keyCode {
            case 126: moveFocus(by: -1)
            case 125: moveFocus(by: 1)
            case 36, 76, 49: if let row = focusedRow { perform(row) }
            case 53: back()
            default: return event
            }
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }
}
