import Foundation
import OortLibrary

/// Where a Switch game stands, computed in one place from what the catalog records and what the disk and the cloud say.
/// Spotlight, Details and Collection read it: its pills, its main button and what is missing come from here, never from
/// another mix of `PortedGame`'s fields (docs/working-on-it/code-rules.md, rule 1).
///
/// States: Ready to play, To build, Not found, Failed, In progress. Archived (a verified copy elsewhere) and Unreachable
/// (a missing drive) come with the changes that produce them; until then a cloud copy is the screens' download button,
/// as before.
public enum GameLifecycle: Equatable, Sendable {
    /// The app plays. `lastFailure`: the last porting failed or was cancelled, and the app it would have replaced
    /// still plays.
    case ready(lastFailure: PortingFailure?)
    /// No app plays, and the game files are here, or Build brings them from the cloud first.
    case toBuild
    /// Nothing here can make the game playable.
    case notFound(GameAbsence)
    /// The last porting failed or was cancelled, and no app plays. `filesReachable`: Build can start again.
    case failed(PortingFailure, filesReachable: Bool)
    /// Porting now, or waiting in the build queue; `resting` is where the game stands meanwhile.
    indirect case working(GameWork, resting: GameLifecycle)

    /// `filesHere`: the game files are on this Mac (`GameResourceState.sourcesAvailable(for:)`); read only when the
    /// answer depends on it. `fetchesSources`: Build can bring the game files from the cloud first.
    public init(game: PortedGame, filesHere: @autoclosure () -> Bool, fetchesSources: Bool = false, work: GameWork? = nil) {
        // The disk is read at most once, and only when the answer depends on it.
        var known: Bool?
        func files() -> Bool {
            if let known { return known }
            let read = filesHere()
            known = read
            return read
        }
        let resting = Self.resting(game, filesHere: files, fetchesSources: fetchesSources)
        self = work.map { .working($0, resting: resting) } ?? resting
    }

    /// The pills alone, without reading the disk for a game that is porting or queued (they are called from views).
    public static func pills(of game: PortedGame, fetchesSources: Bool = false, work: GameWork? = nil,
                             fileManager: FileManager = .default) -> PortingPills {
        work?.pills ?? observing(game, fetchesSources: fetchesSources, fileManager: fileManager).pills
    }

    /// The same, reading the disk for the game files.
    public static func observing(_ game: PortedGame, fetchesSources: Bool = false, work: GameWork? = nil,
                                 fileManager: FileManager = .default) -> GameLifecycle {
        GameLifecycle(game: game, filesHere: GameResourceState.sourcesAvailable(for: game, fileManager: fileManager),
                      fetchesSources: fetchesSources, work: work)
    }

    private static func resting(_ game: PortedGame, filesHere: () -> Bool, fetchesSources: Bool) -> GameLifecycle {
        let playable = game.isPlayableLocally
        // Without a way to fetch the game files, what is missing comes before a failure: Try again could only fail again.
        if !fetchesSources, !playable, let absence = GameAbsence(game, filesHere: filesHere) { return .notFound(absence) }
        if let failure = game.portingFailure {
            return playable ? .ready(lastFailure: failure) : .failed(failure, filesReachable: fetchesSources || filesHere())
        }
        if playable { return .ready(lastFailure: nil) }
        return fetchesSources || filesHere() ? .toBuild : .notFound(.nothingAttached)
    }

    /// The main button at rest, the same on Spotlight, Details and Collection. Porting and a failure show their own
    /// pills; this is the step they lead back to.
    public var primary: GamePrimaryStep {
        switch self {
        case .ready: return .play
        case .toBuild: return .build
        case .notFound: return .attachSources
        case .failed(_, let filesReachable): return filesReachable ? .build : .attachSources
        case .working(_, let resting): return resting.primary
        }
    }

    /// The pills under the title on Spotlight and Details.
    public var pills: PortingPills {
        switch self {
        case .working(let work, _): return work.pills
        case .notFound(let absence): return absence.unavailableReason.map(PortingPills.unavailable) ?? .normal
        case .failed(let failure, _): return .failed(failure)
        case .ready(let lastFailure): return lastFailure.map(PortingPills.normalAfterFailure) ?? .normal
        case .toBuild: return .normal
        }
    }

    /// What is missing, when nothing can make the game playable and a reason can be named.
    public var unavailableReason: GameUnavailableReason? {
        switch self {
        case .notFound(let absence): return absence.unavailableReason
        case .ready, .toBuild, .failed, .working: return nil
        }
    }
}

/// What keeps a game in Not found.
public enum GameAbsence: Equatable, Sendable {
    /// The app is gone, and the game files that make it again are not here.
    case app
    /// The game files are not here: the recorded ones are gone, or only the cloud knew them.
    case files
    /// No app was ever built and no game files were attached.
    case nothingAttached

    /// Nil when the app plays, or when the game files that build it again are here.
    init?(_ game: PortedGame, filesHere: () -> Bool) {
        if game.cloudImportPending == true && game.sources.isEmpty { self = .files; return }
        // Game files here build the app again: Build stays the next step.
        if game.status == .appMissing { if filesHere() { return nil }; self = .app; return }
        if !game.sources.isEmpty, !filesHere() { self = .files; return }
        return nil
    }

    public var unavailableReason: GameUnavailableReason? {
        switch self {
        case .app: return .appMissing
        case .files: return .sourcesMissing
        case .nothingAttached: return nil
        }
    }
}

/// What a game is doing now.
public enum GameWork: Equatable, Sendable {
    case porting, queued

    /// One "Porting" pill, or Cancel in the main button's place.
    public var pills: PortingPills {
        switch self {
        case .porting: return .porting
        case .queued: return .queued
        }
    }
}
