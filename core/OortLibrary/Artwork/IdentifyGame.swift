import Foundation
import Observation

/// Identify the game: a source, a title, then results the player checks. Nothing is asked before `start()`, only the
/// chosen source is, and an answer that comes after `cancel()` is dropped. Linking is the player's own gesture.
@MainActor @Observable public final class IdentifyGame {
    public typealias Search = @MainActor (GameMatchSource, String) async throws(GameMatchIssue) -> [GameMatchCandidate]
    public enum State: Equatable, Sendable { case ready, searching, found([GameMatchCandidate]), failed(GameMatchIssue) }
    public enum Row: Hashable, Sendable { case source(GameMatchSource), title, search, stop, result(Int), editTitle, otherSource }

    public private(set) var source: GameMatchSource
    public var title: String { didSet { if title != oldValue { cancel() } } }
    public private(set) var state = State.ready
    public private(set) var focus = Row.search
    @ObservationIgnored private let search: Search
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var current: UUID?

    public init(title: String, source: GameMatchSource = .launchBox, search: @escaping Search) {
        self.title = title
        self.source = source
        self.search = search
    }

    public var rows: [Row] {
        let extra: [Row] = switch state {
        case .ready: []
        case .searching: [.stop]
        case .found(let results): results.indices.map(Row.result)
        // Other words may find it; a source that is out needs another one.
        case .failed(.notFound): [.editTitle]
        case .failed: [.otherSource]
        }
        return GameMatchSource.allCases.map(Row.source) + [.title, .search] + extra
    }

    private var words: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var canSearch: Bool { state != .searching && !words.isEmpty && words.count <= 300 }

    public func choose(_ next: GameMatchSource) {
        focus = .source(next)
        guard next != source else { return }
        source = next
        cancel()
    }

    /// The way out of a source that does not answer: on to one that needs no account, which the player still chooses.
    public func showOtherSource() { focus = .source(source == .launchBox ? .theGamesDB : .launchBox) }

    public func start() {
        guard canSearch else { return }
        cancel()
        let id = UUID(), source = source, words = words
        current = id
        state = .searching
        task = Task { [weak self, search] in
            let answer: State
            do throws(GameMatchIssue) {
                let results = try await search(source, words)
                answer = results.isEmpty ? .failed(.notFound) : .found(results)
            } catch { answer = error == .cancelled ? .ready : .failed(error) }
            self?.finish(id, answer)
        }
    }

    private func finish(_ id: UUID, _ answer: State) {
        guard current == id else { return }
        // Someone who moved on to another row keeps it.
        let waiting = focus == .search || focus == .stop
        current = nil
        state = answer
        if waiting { focus = rows.contains(.result(0)) ? .result(0) : rows.last ?? .search }
    }

    /// Forgets the search and its results; the link and the page do not change.
    public func cancel() {
        task?.cancel()
        task = nil
        current = nil
        state = .ready
        if !rows.contains(focus) { focus = .search }
    }

    public func move(to row: Row) { if rows.contains(row) { focus = row } }

    @discardableResult public func move(by step: Int) -> Bool {
        let index = rows.firstIndex(of: focus) ?? 0
        let next = rows[min(max(index + step, 0), rows.count - 1)]
        defer { focus = next }
        return next != focus
    }
}
