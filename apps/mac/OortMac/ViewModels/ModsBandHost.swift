import SwiftUI
import Combine
import OortLibrary
import NxnativeAdapter

/// One game page's Mods band (Spotlight's page and Details share it, so they behave the same): the installed mods,
/// the GameBanana part, and the mod detail and Find the game panels over the page. The installed mods are read when
/// the game is shown; GameBanana is asked only once the page itself is open (`startOnline`).
@MainActor
final class ModsBandHost: ObservableObject {
    /// The game's mods; nil without a title ID (no Mods band).
    @Published private(set) var localMods: [LocalMod]?
    /// GameBanana records of the installed mods, by GameBanana mod id.
    @Published private(set) var records: [Int: ModRecord] = [:]
    /// The open mod detail panel; another mod starts at the top of its description.
    @Published var detail: AvailableMod? {
        didSet {
            guard detail?.id != oldValue?.id else { return }
            detailScroll.reset()
            detailScroll.rows = []
        }
    }
    @Published var detailFocus = 0
    /// Read more; Show less goes back to the top.
    @Published var detailExpanded = false {
        didSet { if !detailExpanded { detailScroll.reset() } }
    }
    /// The panel column's scroll. Its own object, so a scroll redraws the panel only, not the page under it.
    let detailScroll = DetailScroll()

    let gameBanana = GameBananaBandModel.shared()
    let find = GameBananaFindModel()
    private(set) var game: PortedGame?
    private var forwards: Set<AnyCancellable> = []
    /// What the player's trials say of these mods, and the band's filter.
    @Published private(set) var trials = ModsBandTrials()
    private var trialsRead: Task<Void, Never>?

    init() {
        // The band's tile count (focus, scrolling) follows the mods found and the status tiles; download progress
        // is drawn by the band itself and is not forwarded.
        let changed = { [weak self] in self?.objectWillChange.send() }
        gameBanana.$available.sink { _ in changed() }.store(in: &forwards)
        gameBanana.$phase.sink { _ in changed() }.store(in: &forwards)
        gameBanana.$match.sink { _ in changed() }.store(in: &forwards)
        gameBanana.$searchPanel.sink { _ in changed() }.store(in: &forwards)
        gameBanana.$searchResults.sink { _ in changed() }.store(in: &forwards)
        gameBanana.$moreState.sink { _ in changed() }.store(in: &forwards)
        find.$isOpen.sink { _ in changed() }.store(in: &forwards)
    }

    var isPanelOpen: Bool { detail != nil || find.isOpen || gameBanana.searchPanel != nil }

    /// Installed mods, Manage mods, the GameBanana mods and the status tiles, left to right.
    var tiles: [ModsBandTile] {
        localMods.map { DetailsModsBand.tiles(mods: $0, records: records, gameBanana: gameBanana, trials: trials) } ?? []
    }

    // MARK: - Lifecycle

    /// Re-reads the mods folder; a mod deleted in Finder also leaves the overlay (the store does nothing while the
    /// game runs, and a refusal here shows in the Mods panel instead). Another game stops the previous one's band.
    func reload(_ game: PortedGame, viewModel: AppViewModel) {
        if self.game?.id != game.id {
            stop()
            trials = ModsBandTrials()
        }
        self.game = game
        let store = viewModel.modStore(for: game)
        if let store { _ = viewModel.performModChange { try store.sync() } }
        localMods = store?.mods()
        records = store?.gameBananaRecords() ?? [:]
        readTrials(store)
    }

    /// Reads the trials off the main thread. Until then a mod has no badge. The same game's last reading stays up
    /// while it is read again, but not for long: a mod replaced in the Finder must not keep the badge of the old one.
    private func readTrials(_ store: ModStore?) {
        trialsRead?.cancel()
        guard let game, let store else { return }
        trialsRead = Task { [weak self] in
            let late = Task { [weak self] in
                guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return } // ignored: read in time
                self?.show(ModsBandTrials())
            }
            let read = await ModTrials.shared.read(store, app: game.url, build: game.lastBuild)
            late.cancel()
            if let read, !Task.isCancelled { self?.show(read) }
        }
    }

    private func show(_ read: ModsBandTrials) {
        var next = read
        next.verifiedOnly = trials.verifiedOnly
        if next != trials { trials = next }
    }

    /// GameBanana's mods for this game, by its name and its official store name.
    func startOnline(_ game: PortedGame, viewModel: AppViewModel) {
        if self.game?.id != game.id { reload(game, viewModel: viewModel) }
        gameBanana.onInstalled = { [weak self, weak viewModel] in
            guard let self, let viewModel, let game = self.game else { return }
            self.reload(game, viewModel: viewModel)
        }
        let names = [game.name, viewModel.store.storeMetadata[game.id]?.name].compactMap { $0 }
        gameBanana.start(names: names, store: viewModel.modStore(for: game))
    }

    /// Leaving the page: requests and downloads stop, the panels close.
    func stop() {
        trialsRead?.cancel()
        gameBanana.stop()
        find.close()
        detail = nil
    }

    /// Drops the previous game's band while Spotlight browses the row. Opening a page loads its own band.
    func clearGame() {
        guard game != nil else { return }
        stop()
        game = nil
        localMods = nil
        records = [:]
        trials = ModsBandTrials()
    }

    // MARK: - Trials

    /// "All" and "Verified for your version", once there is a mod to sort.
    var canFilter: Bool { localMods?.isEmpty == false || !gameBanana.displayedMods.isEmpty }

    func showVerifiedOnly(_ on: Bool) {
        guard canFilter, trials.verifiedOnly != on else { return }
        SoundEffectService.shared.play(.click)
        trials.verifiedOnly = on
    }

    /// X on the band: the other side of the filter.
    var filterHint: HintItem? {
        guard canFilter else { return nil }
        return HintItem(.x, L10n.text(trials.verifiedOnly ? "All mods" : "Verified for your version")) { [weak self] in
            guard let self else { return }
            self.showVerifiedOnly(!self.trials.verifiedOnly)
        }
    }

    /// The state on a mod's page: "Not tried" is said there, once the trials are read. A copy just installed waits.
    func pageState(of mod: AvailableMod) -> ModTrialState? {
        guard trials.isRead else { return nil }
        return trials.state(of: mod, record: records[mod.id]) ?? (records[mod.id] == nil ? .untried(.never) : nil)
    }

    // MARK: - Tiles and panels

    /// A tile: installed mods and Manage open Game options → Mods (`openMods`); a GameBanana mod opens its detail;
    /// a status tile does what it says.
    func activate(_ index: Int, viewModel: AppViewModel, openMods: () -> Void) {
        let tiles = self.tiles
        guard let game, tiles.indices.contains(index) else { return }
        switch tiles[index] {
        case .installed, .manage:
            openMods()
        case .available(let id):
            guard let mod = gameBanana.displayedMods.first(where: { $0.id == id }) else { return }
            SoundEffectService.shared.play(.click)
            detailFocus = ModDetailPanel.rows(for: mod).firstIndex { if case .file = $0 { return true } else { return false } } ?? 0
            detailExpanded = false
            detail = mod
        case .status(let action):
            SoundEffectService.shared.play(.click)
            switch action {
            case .retry: gameBanana.retry()
            case .openPage(let url): viewModel.openURL(url)
            case .candidate(let id): if let match = gameBanana.candidate(id) { gameBanana.confirm(match) }
            case .noneOfThese: gameBanana.noneOfThese()
            case .findGame, .wrongGame: find.open(name: game.name, using: gameBanana)
            case .searchMods: gameBanana.openModSearch()
            case .clearModSearch: gameBanana.clearModSearch()
            case .moreMods: gameBanana.loadMoreMods()
            case .allMods: showVerifiedOnly(false)
            }
        }
    }

    /// The store's mod panel for one of your games: installs go into that game's folder.
    func openStoreDetail(_ mod: AvailableMod, game: PortedGame, viewModel: AppViewModel) {
        guard let store = viewModel.modStore(for: game) else {
            SoundEffectService.shared.play(.error)
            return
        }
        SoundEffectService.shared.play(.click)
        if self.game?.id != game.id { trials = ModsBandTrials() }
        self.game = game
        records = store.gameBananaRecords()
        readTrials(store)
        gameBanana.attach(store: store)
        detailFocus = ModDetailPanel.rows(for: mod).firstIndex { if case .file = $0 { return true } else { return false } } ?? 0
        detailExpanded = false
        detail = mod
    }

    /// After an install from the store, the game's records (Installed, Update) are read again.
    func reloadRecords(viewModel: AppViewModel) {
        guard let game else { return }
        let store = viewModel.modStore(for: game)
        records = store?.gameBananaRecords() ?? [:]
        readTrials(store)
    }

    func closeDetail() {
        SoundEffectService.shared.play(.focus)
        detail = nil
    }

    /// An open panel owns the controller: Up/Down move, A activates, B (or Menu) closes.
    func handlePanel(_ action: GamepadAction) {
        if let mod = detail {
            let rows = ModDetailPanel.rows(for: mod)
            switch action {
            case .navigateUp, .navigateDown:
                // What lies before the next row is read first, then the focus moves and the column shows the row.
                if case .focus(let next) = detailScroll.step(down: action == .navigateDown, focus: detailFocus,
                                                             count: rows.count) {
                    detailFocus = next
                    SoundEffectService.shared.play(.focus)
                }
            case .confirm:
                guard rows.indices.contains(detailFocus) else { return }
                let expanded = Binding(get: { self.detailExpanded }, set: { self.detailExpanded = $0 })
                ModDetailPanel.activate(rows[detailFocus], mod: mod, installed: records[mod.id], model: gameBanana,
                                        expanded: expanded)
            case .cancel:
                closeDetail()
            default: break
            }
        } else if gameBanana.searchPanel != nil {
            switch action {
            case .confirm:
                guard gameBanana.canSubmitModSearch else { return }
                SoundEffectService.shared.play(.click)
                gameBanana.submitModSearch()
            case .cancel:
                SoundEffectService.shared.play(.focus)
                gameBanana.closeModSearch()
            default: break
            }
        } else if find.isOpen {
            switch action {
            case .navigateUp: if find.move(by: -1) { SoundEffectService.shared.play(.focus) }
            case .navigateDown: if find.move(by: 1) { SoundEffectService.shared.play(.focus) }
            case .confirm:
                SoundEffectService.shared.play(.click)
                find.confirm(using: gameBanana)
            case .cancel:
                SoundEffectService.shared.play(.focus)
                find.close()
            default: break
            }
        }
    }

    /// The wheel or trackpad over an open panel: it scrolls the mod's column when it is taller than the panel.
    /// `step` is the content's movement (`scrollingDeltaY`, a mouse wheel's in points); the fingers move the column
    /// with them, a mouse wheel glides it.
    func scrollDetail(by step: CGFloat, precise: Bool) {
        guard detail != nil else { return }
        detailScroll.scroll(by: -step, animated: !precise)
    }

    /// The keys an open panel takes (arrows, Return/Space, Esc); nil for keys it leaves to the app.
    static func panelAction(keyCode: UInt16) -> GamepadAction? {
        switch keyCode {
        case 125: return .navigateDown
        case 126: return .navigateUp
        case 36, 76, 49: return .confirm
        case 53: return .cancel
        default: return nil
        }
    }
}

/// A mod panel's column scrolled in the panel (`TextScroll`): the panel reports the column's and the window's
/// heights and where its rows are, the wheel and the controller move it.
@MainActor
final class DetailScroll: ObservableObject {
    @Published private(set) var state = TextScroll()
    /// Each row's span in the column, in `ModDetailPanel.rows` order.
    var rows: [ClosedRange<CGFloat>] = []

    /// A mouse wheel notch or a controller step: critically damped, so quick notches carry on without a bounce.
    static let glide = Animation.spring(response: 0.3, dampingFraction: 1)

    func setLayout(content: CGFloat, visible: CGFloat) {
        var next = state
        next.setLayout(content: content, visible: visible)
        if next != state { state = next }
    }

    @discardableResult
    func scroll(by delta: CGFloat, animated: Bool) -> Bool {
        var next = state
        guard next.scroll(by: delta) else { return false }
        if animated { withAnimation(Self.glide) { state = next } } else { state = next }
        return true
    }

    /// Up or Down with the focus on row `focus` of `count` (`TextScroll.step`). Before the panel has reported
    /// where its rows are, the focus just moves.
    func step(down: Bool, focus: Int, count: Int) -> TextScroll.Step {
        guard rows.count == count else {
            let next = focus + (down ? 1 : -1)
            return (0..<count).contains(next) ? .focus(next) : .none
        }
        var next = state
        let step = next.step(down: down, focus: focus, rows: rows)
        if next != state { withAnimation(Self.glide) { state = next } }
        return step
    }

    func reset() {
        guard state.offset != 0 else { return }
        var next = state
        next.reset()
        state = next
    }
}

/// The mod detail or GameBanana search panel over a game page.
struct ModsBandOverlay: View {
    @ObservedObject var host: ModsBandHost
    @ObservedObject var find: GameBananaFindModel
    let game: PortedGame

    var body: some View {
        Group {
            if let mod = host.detail {
                ModDetailPanel(model: host.gameBanana, mod: mod, game: game, installed: host.records[mod.id],
                               trial: host.pageState(of: mod),
                               focus: $host.detailFocus, expanded: $host.detailExpanded, scroll: host.detailScroll,
                               onClose: host.closeDetail)
                    .transition(.opacity)
            } else if find.isOpen {
                GameBananaFindPanel(model: find, band: host.gameBanana, gameName: game.name)
                    .transition(.opacity)
            } else if host.gameBanana.searchPanel != nil {
                GameBananaModSearchPanel(band: host.gameBanana)
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: find.isOpen)
        .animation(.easeOut(duration: 0.2), value: host.gameBanana.searchPanel != nil)
        .animation(.easeOut(duration: 0.2), value: host.detail?.id)
    }
}
