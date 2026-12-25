import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter

/// Game options → Edit details → Change metadata: field by field (description,
/// genres, developer, publisher, release date), Automatic (the store's value, as
/// Arcane reads it), platform-appropriate public databases and optional IGDB, or the player's
/// own text. A choice is kept in `MetadataPicks` and laid over the store's data.
/// A Steam game's Automatic is the Steam store's text; it has no Switch databases to offer,
/// and its choices go to the Steam personal store.
/// An app of this Mac has no Automatic: opening reads the page the player linked, if any, and
/// another source is asked when they choose its row (`MacAppLookup`).
///
/// Input: Up/Down move, L/R (Q/E, or Left/Right) change the field, A chooses,
/// B (or Esc) returns to Game options. A click chooses.
struct ChangeMetadataView: View {
    @ObservedObject var viewModel: AppViewModel
    /// The Nintendo store's data (`StoreMetadataModel`): Automatic follows it when it arrives.
    @ObservedObject private var storeData: StoreMetadataModel
    let subject: PersonalizationSubject
    let onClose: () -> Void

    private var picks = MetadataPicks.shared
    private var steamPicks = SteamPersonalizations.shared.metadata
    @ObservedObject private var steamFacts = SteamGameFacts.shared
    @ObservedObject private var igdb = IGDBSettings.shared
    @State private var igdbResult: IGDBMetadataResult?
    @State private var igdbSearching = false
    @State private var igdbAttempt = 0
    @State private var databaseResults: [MetadataDatabase: DatabaseMetadataResult] = [:]
    @State private var databaseSearching: Set<MetadataDatabase> = []
    @State private var databaseAttempts: [MetadataDatabase: Int] = [:]
    @State private var failure: String?
    @State private var field: MetadataField = .description
    @State private var focus = 0
    @State private var readingPosition = ScrollPosition(edge: .top)
    @State private var readingOffset: CGFloat = 0
    @State private var titleDB: TitleDBInfo?
    @State private var gameTDB: [GameTDBEntry] = []
    @State private var searching: Bool
    @State private var keyMonitor: Any?
    @State private var editing = false
    @State private var draft = ""
    @State private var editorFocus: SeleneConfirmButton = .cancel
    @FocusState private var editorHasFocus: Bool

    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion

    enum Row: Equatable {
        case automatic
        case yourPick(String)
        case source(Source, Int)
        case retry(Source)
        case write
    }
    enum Source: CaseIterable, Hashable {
        case titleDB, gameTDB, igdb, launchBox, theGamesDB
        var name: String {
            switch self {
            case .titleDB: return "Title DB"
            case .gameTDB: return "GameTDB"
            case .igdb: return "IGDB"
            case .launchBox: return "LaunchBox"
            case .theGamesDB: return "TheGamesDB"
            }
        }
        var database: MetadataDatabase? { match?.database }
        /// The source as an app of this Mac links it.
        var match: GameMatchSource? {
            switch self {
            case .igdb: return .igdb
            case .launchBox: return .launchBox
            case .theGamesDB: return .theGamesDB
            case .titleDB, .gameTDB: return nil
            }
        }
    }
    private struct IGDBLookup: Hashable {
        let query: CriticRatingQuery
        let revision: UUID
        let attempt: Int
    }
    private struct DatabaseLookup: Hashable { let query: CriticRatingQuery; let attempt: Int }

    init(viewModel: AppViewModel, subject: PersonalizationSubject, onClose: @escaping () -> Void) {
        self.viewModel = viewModel
        _storeData = ObservedObject(wrappedValue: viewModel.store)
        self.subject = subject
        self.onClose = onClose
        // Steam games have no Switch databases to search.
        _searching = State(initialValue: subject.ported != nil)
        lookup = subject.macApp.map { MacAppLookup(title: $0.name, match: GameMatches.shared.match(subject.key)) }
    }

    /// Set for an app of this Mac: what may be asked about it.
    private let lookup: MacAppLookup?
    /// Other games ask every source on opening.
    private func asks(_ source: Source) -> Bool {
        guard let lookup, let match = source.match else { return true }
        return lookup.asks(match, choices: attempts(source))
    }
    /// The row's first choice asks the source; for other games, and the linked page, a choice is always another try.
    private func isRetried(_ source: Source) -> Bool {
        attempts(source) > (source.match.map { lookup?.asks($0, choices: 0) == false } == true ? 1 : 0)
    }
    private func canAsk(_ source: Source) -> Bool { !asks(source) && (source != .igdb || igdb.isConfigured) }

    private var pick: String? {
        _ = picks.revision; _ = steamPicks.revision
        return subject.metadataPick(field)
    }
    private var store: NintendoStoreMetadata? { subject.ported.flatMap(storeData.storeMetadataAsFetched) }
    private var igdbQuery: CriticRatingQuery {
        if let lookup { return lookup.query }
        if let game = subject.ported { return CriticRatingQuery(game: game, name: store?.name) }
        return CriticRatingQuery(name: subject.steam?.steamGame?.name ?? subject.name, platform: .mac, steamAppID: subject.steamAppID)
    }
    private var databaseQuery: CriticRatingQuery {
        let query = igdbQuery
        // One source's answer never sends a new question to another about an app of this Mac.
        if lookup != nil { return query }
        return CriticRatingQuery(name: igdbResult?.metadata?.name ?? query.name, platform: query.platform, steamAppID: query.steamAppID)
    }
    private var sources: [Source] {
        // An app of this Mac lists them as Identify the game does.
        if lookup != nil { return [.launchBox, .theGamesDB, .igdb] }
        return igdbQuery.platform == .mac ? [.igdb, .launchBox, .theGamesDB] : Source.allCases
    }

    /// What Automatic shows: the Nintendo or Steam store's value.
    private var automaticValue: String? {
        if let steam = subject.steam { return steamFacts.metadata(for: steam)?.value(field) }
        return MetadataOptions.list(for: field, store: store, titleDB: nil, gameTDB: []).first?.value
    }

    private func options(_ source: Source) -> [MetadataOption] {
        switch source {
        case .titleDB: return MetadataOptions.list(for: field, store: nil, titleDB: titleDB, gameTDB: [])
        case .gameTDB: return MetadataOptions.list(for: field, store: nil, titleDB: nil, gameTDB: gameTDB)
        case .igdb: return igdbResult?.metadata?.option(for: field).map { [$0] } ?? []
        case .launchBox, .theGamesDB:
            guard let database = source.database else { return [] }
            return databaseResults[database]?.preview?.option(for: field).map { [$0] } ?? []
        }
    }
    private func option(_ row: Row) -> MetadataOption? {
        guard case .source(let source, let index) = row else { return nil }
        let values = options(source)
        return values.indices.contains(index) ? values[index] : nil
    }

    private var rows: [Row] {
        var rows: [Row] = lookup == nil ? [.automatic] : []
        if let pick { rows.append(.yourPick(pick)) }
        for source in sources {
            rows += (0..<max(1, options(source).count)).map { .source(source, $0) }
            if (canRetry(source) && !options(source).isEmpty) || (isSearching(source) && isRetried(source)) { rows.append(.retry(source)) }
        }
        return rows + [.write]
    }

    // MARK: - Body

    var body: some View {
        let rows = self.rows
        return ZStack {
            VStack(spacing: 0) {
                OortSettingsShell(title: field.title, onBack: nil) {
                    OortSettingsSidebar(sections: [.init(title: nil, items: MetadataField.allCases.map {
                        .init(id: $0, title: $0.title, icon: fieldIcon($0))
                    })], selected: field, focused: false, onSelect: select) {
                        OortReadout(text: subject.name)
                    }
                } detail: {
                    HStack(alignment: .top, spacing: canvas.u(SeleneTokens.Space.large)) {
                        list(rows)
                            .frame(maxWidth: field == .description ? canvas.u(SeleneTokens.Space.metadataList) : .infinity)
                        if field == .description { reading }
                    }
                }
                SeleneHintsBar(left: [HintItem(.b, L10n.text("Back"), action: close)],
                               right: rightHints,
                               bottom: SeleneBottomScrim.hintsBottom, leftInset: 18)
            }
            .background(SeleneBackdrop(still: true))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .seleneOverlayOwnership(!editing)
            if editing { editor }
        }
        .onAppear(perform: installKeyMonitor)
        .onDisappear(perform: removeKeyMonitor)
        .onReceive(NotificationCenter.default.publisher(for: .nxGameOptionsGamepadAction)) { note in
            guard let action = note.object as? GamepadAction else { return }
            handleGamepad(action)
        }
        .task { await search() }
        .task(id: IGDBLookup(query: igdbQuery, revision: igdb.revision, attempt: igdbAttempt)) { await searchIGDB() }
        .task(id: DatabaseLookup(query: databaseQuery, attempt: databaseAttempts[.launchBox, default: 0])) { await searchDatabase(.launchBox) }
        .task(id: DatabaseLookup(query: databaseQuery, attempt: databaseAttempts[.theGamesDB, default: 0])) { await searchDatabase(.theGamesDB) }
    }

    private var rightHints: [HintItem] {
        var hints = [HintItem(.lb, L10n.text("Previous")), HintItem(.rb, L10n.text("Next"))]
        if field == .description { hints.append(HintItem(.rt, L10n.text("Read more"))) }
        if rows.indices.contains(focus), enabled(rows[focus]) {
            let row = rows[focus]
            let action: String
            switch row {
            case .retry: action = "Retry"
            case .source(let source, _) where option(row) == nil: action = canAsk(source) ? "Search" : canRetry(source) ? "Retry" : "Choose"
            case .automatic, .yourPick, .source, .write: action = "Choose"
            }
            hints.append(HintItem(.a, L10n.text(action)))
        }
        return hints
    }

    /// The whole text of the row in focus, at reading size; the list beside it stays short.
    private var reading: some View {
        let text = rows.indices.contains(focus) ? fullText(rows[focus]) : nil
        return ScrollView {
            Text(verbatim: text ?? failure ?? sourceStatus)
                .seleneFont(.row)
                .foregroundStyle(text == nil ? SeleneTheme.ink75 : SeleneTheme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(canvas.u(SeleneTokens.Space.large))
        }
        .scrollPosition($readingPosition)
        .scrollIndicators(.hidden)
        .oortPanel(radius: canvas.u(SeleneTokens.Radius.card))
        .onChange(of: focus) { readingPosition.scrollTo(edge: .top) }
        .onChange(of: field) { readingPosition.scrollTo(edge: .top) }
        .accessibilityElement(children: .combine)
    }

    private func scrollReading(_ direction: CGFloat) {
        readingOffset = max(0, (readingPosition.y ?? readingOffset) + direction * canvas.u(420))
        withAnimation(reduceMotion ? nil : SeleneTheme.quick) { readingPosition.scrollTo(y: readingOffset) }
    }

    private func fullText(_ row: Row) -> String? {
        switch row {
        case .automatic: automaticValue.map(displayValue)
        case .yourPick(let value): displayValue(value)
        case .source: option(row).map { displayValue($0.value) } ?? describe(row).value
        case .retry, .write: nil
        }
    }

    private func fieldIcon(_ field: MetadataField) -> MaterialIcon {
        switch field {
        case .description: .edit
        case .genres: .tune
        case .developer: .build
        case .publisher: .store
        case .releaseDate: .schedule
        }
    }

    private func list(_ rows: [Row]) -> some View {
        OortSettingsRows(focus: focus) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                rowView(row, focused: index == focus)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        focus = index
                        choose(row)
                    }
                    .containerValue(\.oortSettingsRow, true)
                    .id(index)
            }
        }
        .id(field)
    }

    private func rowView(_ row: Row, focused: Bool) -> some View {
        let text = describe(row)
        // A description is read beside the list; a short value belongs on its row.
        return SeleneOptionRow(icon: icon(row), title: text.title, about: field == .description ? nil : text.value,
                               focused: focused, enabled: enabled(row), aboutIsHelp: false) {
            if isCurrent(row) {
                MaterialIconView(.check, size: SeleneTokens.Space.large).foregroundColor(SeleneTheme.focus)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(text.title). \(text.value ?? "")")
        .accessibilityAddTraits(isCurrent(row) ? [.isButton, .isSelected] : .isButton)
    }

    private func icon(_ row: Row) -> MaterialIcon? {
        switch row {
        case .automatic, .retry: return .restore
        case .yourPick, .write: return .edit
        case .source: return .info
        }
    }

    private func describe(_ row: Row) -> (title: String, value: String?) {
        switch row {
        case .automatic:
            let source = subject.steam != nil ? "Steam" : store?.origin(for: field).rawValue ?? "Nintendo store"
            return (L10n.text("Automatic"), automaticValue.map { L10n.text(source) + " · " + displayValue($0) }
                ?? L10n.text("Nothing from the store yet."))
        case .yourPick(let value):
            let title = L10n.text("Your choice")
            guard lookup != nil else { return (title, displayValue(value)) }
            let source = MetadataPicks.shared.source(titleID: subject.key, field: field)
            return (title + " · " + MacAppChoices.name(ofSource: source), displayValue(value))
        case .source(let source, _):
            if let option = option(row) {
                let same = automaticValue?.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(option.value) == .orderedSame
                var value = same ? L10n.text("Same as Automatic") : displayValue(option.value)
                if isStale(source) { value = L10n.text("Saved copy") + " · " + value }
                return (lookup == nil ? option.source : MacAppChoices.name(ofSource: option.source), value)
            }
            let platform = source.database.flatMap { databaseResults[$0]?.preview?.platform }
            let title = platform.map { "\(source.name) · \($0)" } ?? source.name
            guard lookup != nil else { return (title, sourceMessage(source)) }
            let leftOut = field == .releaseDate && platform.map(MetadataDatabase.windows.contains) == true
            return (MacAppChoices.name(ofSource: title), leftOut ? L10n.text("Windows edition, its date is left out") : sourceMessage(source))
        case .retry(let source):
            return (L10n.format("Retry %@", [source.name]), L10n.text("Other sources and your saved choices remain available."))
        case .write:
            return (L10n.text("Write your own…"), L10n.format("Type the %@ yourself.", [String(describing: field.title.lowercased())]))
        }
    }

    private func displayValue(_ value: String) -> String {
        if lookup != nil { return MacAppChoices.shown(value, field: field) }
        return field == .genres ? GameGenre.list(value.components(separatedBy: ",")).joined(separator: ", ") : value
    }

    private func isCurrent(_ row: Row) -> Bool {
        switch row {
        case .automatic: return pick == nil
        case .yourPick: return true
        case .source: return false // The stored value is shown once in Your choice; sources are alternatives.
        case .write, .retry: return false
        }
    }

    // MARK: - Loading

    private func search() async {
        guard subject.ported != nil else { return }
        defer { searching = false }
        if let titleId = subject.titleId {
            let result = await TitleDBInfo.fetch(titleID: titleId)
            guard !Task.isCancelled else { return }
            preservingFocus { titleDB = result }
        }
        let names = [subject.name, store?.name, titleDB?.name].compactMap { $0 }
        // Only exact titles: a look-alike game's synopsis would be the wrong game's.
        let all = await viewModel.boxArt.pickerEntries(names: names)
        guard !Task.isCancelled else { return }
        preservingFocus {
            gameTDB = all.filter { entry in names.contains { GameTDB.normalize($0) == GameTDB.normalize(entry.title) } }
        }
    }

    private var sourceStatus: String {
        if searching || igdbSearching || !databaseSearching.isEmpty { return L10n.text("Looking for metadata…") }
        return field == .description ? L10n.text("Descriptions are shown in the source’s original language.")
            : L10n.text("Choose a source for each field.")
    }
    private func isSearching(_ source: Source) -> Bool {
        if let database = source.database { return databaseSearching.contains(database) }
        return source == .igdb ? igdbSearching : searching
    }
    private func isStale(_ source: Source) -> Bool {
        if let database = source.database { return databaseResults[database]?.isStale == true }
        return source == .igdb && igdbResult?.isStale == true
    }
    private func attempts(_ source: Source) -> Int {
        source.database.map { databaseAttempts[$0, default: 0] } ?? (source == .igdb ? igdbAttempt : 0)
    }
    private func canRetry(_ source: Source) -> Bool {
        guard !isSearching(source) else { return false }
        if let database = source.database { return databaseResults[database]?.issue == .unavailable }
        return source == .igdb && igdbResult?.issue == .unavailable
    }
    private func enabled(_ row: Row) -> Bool {
        switch row {
        case .source(let source, _): return option(row) != nil || canRetry(source) || canAsk(source)
        case .retry(let source): return !isSearching(source)
        default: return true
        }
    }
    private func sourceMessage(_ source: Source) -> String {
        if isSearching(source) { return L10n.text("Looking for metadata…") }
        if canAsk(source) { return L10n.text("Select this row to search here.") }
        if canRetry(source) { return L10n.text("Unavailable · choose this row to retry.") }
        if let database = source.database {
            guard let result = databaseResults[database] else { return L10n.text("Loading…") }
            if result.issue == .ambiguous { return L10n.text("No unique match for this edition.") }
            if result.issue == .notFound { return L10n.text("No matching game for this platform.") }
        } else if source == .igdb {
            if !igdb.isConfigured { return L10n.text("IGDB is optional · connect it in Settings → Online services.") }
            if igdbResult == nil { return L10n.text("Loading…") }
            if igdbResult?.issue == .ambiguous { return L10n.text("No unique match for this edition.") }
            if igdbResult?.issue == .notFound { return L10n.text("No matching game for this platform.") }
        }
        return L10n.text("No data for this field.")
    }
    private func searchDatabase(_ database: MetadataDatabase) async {
        let source: Source = database == .launchBox ? .launchBox : .theGamesDB
        guard asks(source) else { return }
        let query = databaseQuery
        preservingFocus { databaseResults[database] = nil; databaseSearching.insert(database) }
        let result = await viewModel.macShortcuts.loadDatabase(database, query, source.match.flatMap { lookup?.page($0) }, isRetried(source))
        guard !Task.isCancelled, query == databaseQuery else { return }
        preservingFocus { databaseResults[database] = result; databaseSearching.remove(database) }
    }

    private func searchIGDB() async {
        guard asks(.igdb) else { return }
        let query = igdbQuery, revision = igdb.revision
        let credentials = igdb.credentials
        preservingFocus { igdbResult = nil; igdbSearching = credentials != nil }
        guard let credentials else { return }
        let result = await IGDBMetadataService.shared.load(query, page: lookup?.page(.igdb), credentials: credentials)
        guard !Task.isCancelled, revision == igdb.revision, query == igdbQuery else { return }
        preservingFocus { igdbResult = result; igdbSearching = false }
    }

    /// Source results must not move the user's selection to a different action.
    private func preservingFocus(_ update: () throws -> Void) rethrows {
        let before = rows
        let selected = before.indices.contains(focus) ? before[focus] : nil
        try update()
        let after = rows
        if let selected, let index = after.firstIndex(of: selected) { focus = index }
        else if case .yourPick(let value) = selected,
                let index = after.firstIndex(where: { option($0)?.value == value }) {
            focus = index
        } else if case .retry(let source) = selected,
                  let index = after.firstIndex(of: .source(source, 0)) {
            focus = index
        } else { focus = 0 }
    }

    // MARK: - Choosing

    private func choose(_ row: Row) {
        switch row {
        case .automatic:
            guard pick != nil else { return }
            save(nil)
        case .yourPick:
            break
        case .source(let source, _):
            if let option = option(row) { save(option.value, source: option.source) }
            else if canAsk(source) { ask(source) }
            else if canRetry(source) { retry(source) }
            else { return }
        case .retry(let source):
            guard !isSearching(source) else { return }
            retry(source)
        case .write:
            draft = pick ?? automaticValue ?? ""
            editorFocus = .cancel
            editing = true
        }
        SoundEffectService.shared.play(.click)
    }

    /// The first question to a source about an app of this Mac: its title leaves now, and Options remembers it.
    private func ask(_ source: Source) {
        do { try subject.titleLeaves() } catch { return saveFailed(error) }
        retry(source)
    }

    private func retry(_ source: Source) {
        if let database = source.database {
            databaseSearching.insert(database); databaseAttempts[database, default: 0] += 1
        } else if source == .igdb { igdbSearching = true; igdbAttempt += 1 }
    }

    /// Keeps the value (nil: the store's), reporting a save that failed instead of showing it as chosen.
    private func save(_ value: String?, source: String? = nil) {
        do {
            try preservingFocus { try subject.pickMetadata(value, field: field, source: source, viewModel: viewModel) }
            failure = nil
        } catch { saveFailed(error) }
    }

    private func saveFailed(_ error: any Error) {
        failure = subject.steam != nil ? error.localizedDescription : L10n.text("Your changes could not be saved. Try again.")
        SoundEffectService.shared.play(.error)
    }

    private var editor: some View {
        ZStack {
            SeleneTheme.scrim45.ignoresSafeArea().contentShape(Rectangle())
                .onTapGesture { editing = false }
            SeleneConfirmDialog(title: field.title, message: subject.name, confirmTitle: L10n.text("Save"),
                focus: $editorFocus, onCancel: { editing = false }, onConfirm: saveDraft) {
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.small)) {
                    if field == .description {
                        TextEditor(text: $draft)
                            .scrollContentBackground(.hidden)
                            .frame(height: max(120, canvas.u(200)))
                            .focused($editorHasFocus)
                    } else {
                        TextField(field.title, text: $draft)
                            .textFieldStyle(.plain)
                            .focused($editorHasFocus)
                            .onSubmit(saveDraft)
                    }
                    Text(field == .genres ? L10n.text("Separate with commas.")
                        : field == .releaseDate ? L10n.text("YYYY-MM-DD")
                        : field == .description ? L10n.text(lookup == nil ? "⌘Return to save · Empty for Automatic" : "⌘Return to save · Empty to remove it")
                        : L10n.text(lookup == nil ? "Empty for Automatic" : "Empty to remove it"))
                        .seleneFont(.text)
                        .foregroundColor(SeleneTheme.ink60)
                }
                .seleneFont(.text)
                .foregroundColor(SeleneTheme.ink)
                .padding(canvas.u(SeleneTokens.Space.medium))
                .oortWell(radius: canvas.u(SeleneTokens.Radius.content))
                .padding(.top, canvas.u(SeleneTokens.Space.large))
                .onAppear { editorHasFocus = true }
            }
        }
    }

    private func saveDraft() {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        save(text.isEmpty ? nil : text)
        editing = false
        SoundEffectService.shared.play(.click)
    }

    // MARK: - Input

    private func select(_ tab: MetadataField) {
        guard tab != field else { return }
        field = tab
        focus = 0
        SoundEffectService.shared.play(.focus)
    }

    private func shiftField(by delta: Int) {
        let all = MetadataField.allCases
        let index = all.firstIndex(of: field) ?? 0
        select(all[min(max(index + delta, 0), all.count - 1)])
    }

    private func move(by delta: Int) {
        let next = min(max(focus + delta, 0), rows.count - 1)
        guard next != focus else { return }
        focus = next
        SoundEffectService.shared.play(.focus)
    }

    private func chooseFocused() {
        let rows = self.rows
        guard rows.indices.contains(focus) else { return }
        choose(rows[focus])
    }

    private func close() {
        if editing { editing = false; return }
        SoundEffectService.shared.play(.focus)
        onClose()
    }

    private func handleGamepad(_ action: GamepadAction) {
        if editing {
            switch action {
            case .navigateUp: editorHasFocus = true
            case .navigateLeft: editorFocus = .left
            case .navigateRight: editorFocus = .right
            case .confirm: if editorFocus == .confirm { saveDraft() } else { editing = false }
            case .cancel: editing = false
            default: break
            }
            return
        }
        switch action {
        case .navigateUp: move(by: -1)
        case .navigateDown: move(by: 1)
        case .navigateLeft, .tabPrevious: shiftField(by: -1)
        case .navigateRight, .tabNext: shiftField(by: 1)
        case .jumpToStart: scrollReading(-1)
        case .jumpToEnd: scrollReading(1)
        case .confirm: chooseFocused()
        case .cancel: close()
        default: break
        }
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard viewModel.optionsGameID == subject.id, viewModel.settingsNotice == nil,
                  !viewModel.cloudQuitRequested, !viewModel.noticeFocus.isActive,
                  let window = event.window, !window.isSheet, window.attachedSheet == nil,
                  NSApp.modalWindow == nil else { return event }
            if editing {
                if event.keyCode == 53 { editing = false; return nil }
                if [36, 76].contains(event.keyCode), event.modifierFlags.contains(.command) { saveDraft(); return nil }
                return event
            }
            guard !(window.firstResponder is NSText) else { return event }
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
            switch event.keyCode {
            case 126: move(by: -1)
            case 125: move(by: 1)
            case 123, 12: shiftField(by: -1)
            case 124, 14: shiftField(by: 1)
            // Held from Options, it would search or replace a value before the player reads the screen.
            case 36, 76, 49: if !event.isARepeat { chooseFocused() }
            case 53: close()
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
