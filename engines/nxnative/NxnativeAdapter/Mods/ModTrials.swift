import Foundation
import OortLibrary

/// What the player saw a mod do, once, in one version of the game. It never names a player.
public struct ModTrial: Codable, Equatable, Sendable {
    public let folderName: String
    public let gameBananaModID: Int?
    public let content: ModFingerprint
    public let gameVersion: String
    /// The engine the game was built with; nil when no code of the mod ran, or when the app does not say.
    public let engine: String?
    /// The other mods that were on, by folder name.
    public let otherMods: [String]
    public let date: Date
    public let works: Bool
    public let online: Bool

    /// Code mods are off online, so a trial online answers for the files only.
    var covered: ModFingerprint { online ? ModFingerprint(files: content.files, code: nil) : content }
}

/// What is known of a mod for the installed game, with the trial that says so.
public enum ModTrialState: Equatable, Sendable {
    case verified(ModTrial, otherModsChanged: Bool)
    /// Tried before, whatever the answer was; the game or the mod changed since.
    case needsRecheck(ModTrial, Set<Change>, otherModsChanged: Bool)
    case notWorking(ModTrial, otherModsChanged: Bool)
    case untried(Reason)

    public enum Change: Hashable, Sendable { case gameVersion, content, engine }

    public enum Reason: Equatable, Sendable {
        case never
        case unknownGameVersion
        /// The mod is gone, empty, or could not be read to its end.
        case unreadableMod
        /// The file of trials is damaged, or a newer Oort NX wrote it.
        case unreadableTrials
        /// A mod with files and code, tried online only: the trial answers for its files.
        case filesOnly(ModTrial)
    }
}

public enum ModTrialError: Error, Equatable {
    case unknownGameVersion
    case unreadableMod
    /// The file of trials is damaged or from a newer Oort NX: it stays as it is.
    case unreadableTrials
    /// Code mods are off online: the player saw nothing of this one.
    case codeIsOffOnline
    case writeFailed(String)
}

/// The only reader and writer of a game's trials, in a file next to its `ModStore` records. It never writes the
/// records, `env.txt` or a mod's folder, so it also works while the game runs. One actor for the whole app: two
/// answers cannot overwrite each other, and the reading of large mods stays off the main thread.
public actor ModTrials {
    public static let shared = ModTrials()

    private var fingerprints = ModFingerprintCache()
    var fingerprintReads: Int { fingerprints.reads }

    public static func file(for store: ModStore) -> URL {
        store.recordsFile.deletingPathExtension().appendingPathExtension("trials.json")
    }

    public func state(of folderName: String, in store: ModStore, app: URL, build: BuildRecord?) -> ModTrialState {
        .untried(.never)
    }

    /// Keeps the player's answer about the mod as it is now, on the installed game as it is now.
    @discardableResult
    public func record(works: Bool, folderName: String, in store: ModStore, app: URL, build: BuildRecord?,
                       online: Bool, date: Date = Date()) throws(ModTrialError) -> ModTrialState {
        .untried(.never)
    }
}
