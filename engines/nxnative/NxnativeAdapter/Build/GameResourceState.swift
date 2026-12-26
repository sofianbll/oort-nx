import Foundation
import OortLibrary

/// Why nothing on this Mac can play the game: no app, and no game files to build one.
/// A missing app is different from missing inputs: a working app never needs its source files to Play.
public enum GameUnavailableReason: Equatable {
    case appMissing, sourcesMissing

    /// What is missing. A missing app with its game files here is not unavailable: Build makes it again.
    public var title: String { title(in: L10n.context) }

    public func title(in context: AppLocale) -> String {
        switch self {
        case .appMissing: return L10n.text("App and game files not found", context: context)
        case .sourcesMissing: return L10n.text("Game files not found", context: context)
        }
    }

    /// The next step: the page's main button attaches the sources (`GamePrimaryStep.attachSources`).
    public var detail: String { detail(in: L10n.context) }

    public func detail(in context: AppLocale) -> String {
        switch self {
        case .appMissing: return L10n.text("Put the app back in its folder, or attach its sources to build it again.", context: context)
        case .sourcesMissing: return L10n.text("Attach its sources to build it.", context: context)
        }
    }
}

public enum GameResourceState {
    public static func sourcesAvailable(for game: PortedGame, fileManager: FileManager = .default) -> Bool {
        guard SourceSelection.hasGame(game.sources) else { return false }
        if game.discoveredCloudSourceDirectory != nil { return CloudGameSources.discoveredSourcesAvailable(game.sources) }
        return game.sources.allSatisfy { fileManager.fileExists(atPath: $0.url.path) }
    }

    /// What is missing when nothing on this Mac can make the game playable (`GameLifecycle.notFound`).
    public static func unavailableReason(for game: PortedGame) -> GameUnavailableReason? {
        GameLifecycle.observing(game).unavailableReason
    }

    /// Beside Build, why Play became Build: the app is gone, and whether the game files that make it again are here.
    public static func missingAppNote(for game: PortedGame, context: AppLocale = L10n.context) -> String? {
        guard game.status == .appMissing, !game.isPlayableLocally else { return nil }
        let missing = L10n.text("App not found", context: context)
        guard sourcesAvailable(for: game) else { return missing }
        return missing + " · " + L10n.text("Game files on this Mac", context: context)
    }

    /// The alert when Play finds the app gone: Build again when the game files are here, otherwise what to do.
    public static func missingAppAlert(for game: PortedGame) -> String {
        guard sourcesAvailable(for: game) else {
            return GameUnavailableReason.appMissing.title + ". " + GameUnavailableReason.appMissing.detail
        }
        return L10n.text("App not found") + ". " + L10n.text("Build it again from the game files on this Mac.")
    }

    /// Refresh disk observations while preserving unfinished builds and first-port failures.
    public static func reconciledStatus(for game: PortedGame, appExists: Bool,
                                        sourcesAvailable: Bool) -> GameStatus {
        guard game.status != .building else { return game.status }
        if game.cloudImportPending == true { return game.isCloudSourcePlaceholder ? game.status : .appMissing }
        guard game.url.pathExtension.lowercased() == "app" else {
            // Older scans could label an unbuilt workspace as a missing app.
            guard game.status == .appMissing else { return game.status }
            switch game.portingFailure {
            case .failed: return .failed
            case .cancelled: return .cancelled
            case nil: return .notBuilt
            }
        }
        guard appExists else { return game.status == .notBuilt ? .notBuilt : .appMissing }
        guard game.status != .notBuilt else { return .notBuilt }
        if !sourcesAvailable { return .builtSourcesMissing }
        if [.builtSourcesMissing, .needsRebuild, .appMissing].contains(game.status) { return .built }
        return game.status
    }
}

extension PortedGame {
    /// What stopped the last build no longer holds: the game stands where its app and files put it, as after a scan.
    public mutating func forgetFailure(fileManager: FileManager = .default) {
        portingFailure = nil
        portingFailureReason = nil
        guard status == .failed else { return } // A scan already placed it.
        status = url.pathExtension.lowercased() == "app" ? .built : .notBuilt
        status = GameResourceState.reconciledStatus(
            for: self, appExists: fileManager.fileExists(atPath: url.path),
            sourcesAvailable: GameResourceState.sourcesAvailable(for: self, fileManager: fileManager))
    }
}

/// What a Switch game's main button does at rest, the same on Spotlight, Details and Collection: play it, build it
/// when its game files are here or can come from the cloud, or attach its sources when nothing else can make it playable.
/// `GameLifecycle.primary` decides it.
public enum GamePrimaryStep: Equatable, Sendable {
    case play, build, attachSources
}
