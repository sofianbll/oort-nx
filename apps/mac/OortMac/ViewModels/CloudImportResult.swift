import Foundation
import OortLibrary

struct CloudImportResult: Equatable {
    typealias CatalogEntry = (title: String, id: UUID, name: String)
    enum State: Int, Hashable {
        case added, existing, unreadableRecord, ambiguousFiles, unreadableFiles, unrecognizedFormat

        var titleKey: String {
            switch self {
            case .added: "Added"
            case .existing: "Already in your library"
            case .unreadableRecord: "Cloud record unreadable"
            case .ambiguousFiles: "Ambiguous files"
            case .unreadableFiles: "Unreadable files"
            case .unrecognizedFormat: "Unrecognized format"
            }
        }

        var checked: Bool { self == .added || self == .existing }
        /// Reading a format Oort does not open again would say the same: nothing is left to review.
        var needsReview: Bool { !checked && self != .unrecognizedFormat }
    }

    struct Row: Identifiable, Equatable {
        enum ID: Hashable { case title(String), folder(String) }
        let id: ID
        let name: String
        let state: State
        let inLibrary: Bool

        var canRefresh: Bool { state == .unreadableRecord }

        var detailKey: String {
            switch state {
            case .added: "The game is now in your library."
            case .existing: "Cloud copy checked."
            case .unreadableRecord where inLibrary: "The game is still in your library."
            case .unreadableRecord, .unreadableFiles: "Oort NX could not check this cloud copy."
            case .ambiguousFiles: "Several files matched. None was selected."
            case .unrecognizedFormat: "Oort NX cannot open this copy. It is still in your Drive."
            }
        }
    }

    let rows: [Row]

    init(rows: [Row] = []) {
        var best: [Row.ID: Row] = [:]
        for row in rows where (best[row.id]?.state.rawValue ?? .max) > row.state.rawValue {
            best[row.id] = row
        }
        self.rows = rows.compactMap { row in
            guard best[row.id] == row else { return nil }
            return best.removeValue(forKey: row.id)
        }
    }

    init(checked: [String], invalidRecords: [String], invalidSources: [String],
         ambiguousFolders: [String], unreadableFolders: [String], unrecognizedFolders: [String],
         previous: Set<UUID>, catalog: [CatalogEntry]) {
        let byTitle = Dictionary(catalog.map { ($0.title, $0) },
                                 uniquingKeysWith: { first, _ in first })
        let verified = Set(checked).sorted().compactMap { title -> Row? in
            guard let game = byTitle[title] else { return nil }
            return .init(id: .title(title), name: game.name,
                         state: previous.contains(game.id) ? .existing : .added, inLibrary: true)
        }
        func titled(_ titles: [String], state: State) -> [Row] {
            titles.map { .init(id: .title($0), name: byTitle[$0]?.name ?? $0, state: state, inLibrary: byTitle[$0] != nil) }
        }
        func folders(_ names: [String], state: State) -> [Row] {
            names.compactMap { raw in
                let name = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.prefix(120))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return nil }
                return .init(id: .folder(raw), name: name, state: state, inLibrary: false)
            }
        }
        self.init(rows: verified + titled(invalidRecords, state: .unreadableRecord)
            + folders(ambiguousFolders, state: .ambiguousFiles)
            + titled(invalidSources, state: .unreadableFiles)
            + folders(unreadableFolders, state: .unreadableFiles)
            + folders(unrecognizedFolders, state: .unrecognizedFormat))
    }

    func summary(context: AppLocale = L10n.context) -> String {
        let checked = rows.filter { $0.state.checked }.count
        let review = rows.filter { $0.state.needsReview }.count
        if checked == 0, !rows.isEmpty { return L10n.text("No copies checked. No games added.", context: context) }
        if review > 0 {
            return L10n.count("%lld copies checked.", checked, context: context) + " "
                + L10n.count("%lld copies need review.", review, context: context)
        }
        let added = rows.filter { $0.state == .added }.count
        let existing = checked - added
        return [
            added > 0 ? L10n.count("%lld games added.", added, context: context) : nil,
            existing > 0 ? L10n.count("%lld games were already in your library.", existing, context: context) : nil,
        ].compactMap { $0 }.joined(separator: " ")
    }
}
