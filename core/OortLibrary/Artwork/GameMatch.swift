import Foundation
import Observation

/// Where a player can look for the page of an app of this Mac. A search names one, and only that one is asked.
public enum GameMatchSource: String, CaseIterable, Codable, Sendable {
    case launchBox, theGamesDB, igdb

    public var database: MetadataDatabase? {
        switch self {
        case .launchBox: return .launchBox
        case .theGamesDB: return .theGamesDB
        case .igdb: return nil
        }
    }
    public var name: String { database?.name ?? "IGDB" }
}

/// The page the player linked to a tile. It holds none of the page's text or pictures.
public struct GameMatch: Codable, Equatable, Sendable {
    public let source: GameMatchSource
    public let page: URL
    public let title: String
    /// As the source writes it: "Apple Mac OS", "Windows".
    public let platform: String

    public init(source: GameMatchSource, page: URL, title: String, platform: String) {
        self.source = source
        self.page = page
        self.title = title
        self.platform = platform
    }
    public var isWindows: Bool { MetadataDatabase.windows.contains(platform) }
}

/// A result to check before linking it. A Windows page never gives its date.
public struct GameMatchCandidate: Equatable, Sendable {
    static let limit = 5
    public let match: GameMatch
    public let releaseDate: String?
    public let studio: String?

    public init(match: GameMatch, releaseDate: String?, studio: String?) {
        self.match = match
        self.releaseDate = match.isWindows ? nil : releaseDate
        self.studio = studio
    }

    /// "Mac · 14 June 2024 · Studio"; a Windows page says so where the date would be.
    public func summary(context: AppLocale = L10n.context) -> String {
        let date = releaseDate.map { MacAppPage.day($0, locale: context.formatLocale) ?? $0 }
        return (match.isWindows ? [L10n.text("Windows edition, its date is left out", context: context), studio]
            : [L10n.text("Mac", context: context), date, studio]).compactMap { $0 }.joined(separator: " · ")
    }
}

public enum GameMatchIssue: Error, Equatable, Sendable {
    case notFound, unavailable, limited, cancelled

    init(_ error: any Error) {
        if error is CancellationError || (error as? URLError)?.code == .cancelled { self = .cancelled }
        else { self = error as? IGDBError == .rateLimited ? .limited : .unavailable }
    }
}

/// The links, per personal key, in `game-matches.json`, with the tiles whose title was once sent to a source.
@MainActor @Observable public final class GameMatches {
    public static let shared = GameMatches()
    private struct Table: Codable {
        var version = 1
        var matches: [String: GameMatch] = [:]
        var searched: Set<String> = []
    }
    @ObservationIgnored private let file: URL
    @ObservationIgnored private var isUnreadable = false
    private var table = Table()

    public init(directory: URL = AppData.supportRoot) {
        file = directory.appendingPathComponent("game-matches.json")
        guard FileManager.default.fileExists(atPath: file.path) else { return }
        do {
            let saved = try JSONDecoder().decode(Table.self, from: Data(contentsOf: file))
            isUnreadable = saved.version != 1
            if !isUnreadable { table = saved }
        } catch { isUnreadable = true }
        try? setAside() // ignored: tried again before the next write, which it stops
    }

    public func match(_ key: String) -> GameMatch? { table.matches[key] }
    public func wasSearched(_ key: String) -> Bool { table.searched.contains(key) }

    public func set(_ match: GameMatch?, key: String) throws {
        var next = table
        next.matches[key] = match
        try save(next)
    }

    public func noteSearch(_ key: String) throws {
        guard !wasSearched(key) else { return }
        var next = table
        next.searched.insert(key)
        try save(next)
    }

    /// Keeps the player's answer. It can be undone, also while the Options of that `game` are open.
    public func link(_ match: GameMatch, key: String, game: UUID, offers: UndoOffers, undoFailed: @escaping @MainActor () -> Void) throws {
        let previous = self.match(key)
        guard previous != match else { return }
        try set(match, key: key)
        let message = previous == nil ? "Game linked. Your text and pictures are kept." : "Match corrected. Your text and pictures are kept."
        offers.offer(L10n.text(message), optionsOf: game) { [weak self] in
            do { try self?.set(previous, key: key) } catch { undoFailed() }
        }
    }

    private func save(_ next: Table) throws {
        try setAside()
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        table = next
    }

    /// A file this version cannot read is kept beside the new one, never written over.
    private func setAside() throws {
        guard isUnreadable else { return }
        let kept = file.deletingLastPathComponent().appendingPathComponent("game-matches.unreadable-\(UUID()).json")
        try FileManager.default.moveItem(at: file, to: kept)
        isUnreadable = false
    }
}
