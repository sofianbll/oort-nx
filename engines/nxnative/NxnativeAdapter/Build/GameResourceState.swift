import Foundation
import OortLibrary

/// Why nothing on this Mac can play the game: no app, and no game files to build one.
/// A missing app is different from missing inputs: a working app never needs its source files to Play.
public enum GameUnavailableReason: Equatable {
    case appMissing, sourcesMissing

    public var title: String {
        switch self {
        case .appMissing: return L10n.text("App not found")
        case .sourcesMissing: return L10n.text("Game files not found")
        }
    }

    /// The next step: unavailable always says what to do.
    public var detail: String {
        let options = L10n.text("Options"), details = L10n.text("Edit details")
        switch self {
        case .appMissing: return L10n.format("Put the app back in its folder or find your game files in %@ → %@", [options, details])
        case .sourcesMissing: return L10n.format("Find your game files in %@ → %@", [options, details])
        }
    }
}

public enum GameResourceState {
    public static func sourcesAvailable(for game: PortedGame, fileManager: FileManager = .default) -> Bool {
        guard SourceSelection.hasGame(game.sources) else { return false }
        if game.discoveredCloudSourceDirectory != nil { return CloudGameSources.discoveredSourcesAvailable(game.sources) }
        return game.sources.allSatisfy { fileManager.fileExists(atPath: $0.url.path) }
    }

    public static func unavailableReason(for game: PortedGame) -> GameUnavailableReason? {
        if game.isPlayableLocally { return nil }
        if game.cloudImportPending == true && game.sources.isEmpty { return .sourcesMissing }
        // Game files here build the app again: Build stays the next step.
        if game.status == .appMissing { return sourcesAvailable(for: game) ? nil : .appMissing }
        if !game.sources.isEmpty, !sourcesAvailable(for: game) { return .sourcesMissing }
        return nil
    }

    /// Beside Build, why Play became Build: the app is gone, and whether the game files that make it again are here.
    public static func missingAppNote(for game: PortedGame, context: AppLocale = L10n.context) -> String? {
        guard game.status == .appMissing, !game.isPlayableLocally else { return nil }
        let missing = L10n.text("App not found", context: context)
        guard sourcesAvailable(for: game) else { return missing }
        return missing + " · " + L10n.text("Game files on this Mac", context: context)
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

/// What a Switch game's Play does on Spotlight: play it, build it when it is not built yet and its
/// sources are there, or refuse with a sound (the note above the pills says why).
public enum GamePrimaryStep: Equatable, Sendable {
    case play, build, refuse

    public static func decide(unavailable: Bool, playable: Bool, sourcesAvailable: Bool) -> GamePrimaryStep {
        if unavailable { return .refuse }
        if playable { return .play }
        return sourcesAvailable ? .build : .refuse
    }
}
