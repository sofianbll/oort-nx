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
    var covered: ModFingerprint { online ? content.filesOnly : content }

    /// The same question asked again: the new answer replaces this one.
    func hasSameConditions(as other: ModTrial) -> Bool {
        folderName == other.folderName && content == other.content && online == other.online
            && gameVersion == other.gameVersion && Self.sameEngine(engine, other.engine)
    }

    /// Commits, one of which may be shortened: apps carry a short stamp, build records the whole one.
    static func sameEngine(_ first: String?, _ second: String?) -> Bool {
        guard let first = first?.lowercased(), let second = second?.lowercased() else { return first == second }
        return first == second || min(first.count, second.count) >= 7 && (first.hasPrefix(second) || second.hasPrefix(first))
    }
}

/// What is known of a mod for the installed game, with the trial that says so.
public enum ModTrialState: Equatable, Sendable {
    case verified(ModTrial, otherModsChanged: Bool)
    /// Tried before, whatever the answer was; the game, now at `gameVersion`, or the mod changed since.
    case needsRecheck(ModTrial, Set<Change>, gameVersion: String, otherModsChanged: Bool)
    case notWorking(ModTrial, otherModsChanged: Bool)
    case untried(Reason)

    public enum Change: Hashable, Sendable { case gameVersion, content, engine }

    /// The trial the state comes from.
    public var trial: ModTrial? {
        switch self {
        case .verified(let trial, _), .notWorking(let trial, _), .needsRecheck(let trial, _, _, _), .untried(.filesOnly(let trial)): trial
        case .untried: nil
        }
    }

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
        known(of: folderName, in: store, app: app, build: build).state
    }

    private func known(of folderName: String, in store: ModStore, app: URL, build: BuildRecord?) -> (state: ModTrialState, answeredOnline: Bool) {
        do throws(Obstacle) {
            let trials = try load(for: store)
            let subject = try subject(folderName, in: store, app: app, build: build)
            return (subject.state(from: trials), subject.answeredOnline(in: trials))
        } catch { return (.untried(error.reason), false) }
    }

    /// GameBanana mods the player tried, then removed, by mod id. Their folder is gone, so each is told from its last
    /// trial on this version of the game, or its last one: `ModTrialState.against(updated:)` compares it with the page.
    public func removedMods(in store: ModStore, app: URL, build: BuildRecord?) -> [Int: ModTrialState] {
        do throws(Obstacle) {
            let trials = try load(for: store), installed = store.gameBananaRecords()
            let removed = Dictionary(grouping: trials.filter { $0.gameBananaModID != nil }) { $0.gameBananaModID ?? 0 }
                .filter { installed[$0.key] == nil }
            guard !removed.isEmpty else { return [:] }
            let version = try gameVersion(of: app), engine = engine(of: app, build: build), on = store.mods().filter(\.isOn)
            return removed.compactMapValues { kept in
                guard let trial = kept.last(where: { $0.gameVersion == version }) ?? kept.last else { return nil }
                return Subject(folderName: trial.folderName, gameBananaModID: trial.gameBananaModID, content: trial.content,
                               gameVersion: version, engine: engine, others: on).state(from: kept)
            }
        } catch { return [:] }
    }

    /// Everything the Mods band and Options › Mods show of a game's trials; nil once the caller is gone.
    public func read(_ store: ModStore, app: URL, build: BuildRecord?) -> ModsBandTrials? {
        var found = ModsBandTrials()
        for mod in store.mods() where mod.isMod {
            guard !Task.isCancelled else { return nil }
            let known = known(of: mod.folderName, in: store, app: app, build: build)
            found.installed[mod.folderName] = known.state
            if known.answeredOnline { found.answeredOnline.insert(mod.folderName) }
        }
        found.removed = removedMods(in: store, app: app, build: build)
        found.isRead = true
        return Task.isCancelled ? nil : found
    }

    /// Keeps the player's answer about the mod as it is now, on the installed game as it is now.
    @discardableResult
    public func record(works: Bool, folderName: String, in store: ModStore, app: URL, build: BuildRecord?,
                       online: Bool, date: Date = Date()) throws(ModTrialError) -> ModTrialState {
        var trials: [ModTrial]
        let subject: Subject
        do throws(Obstacle) {
            trials = try load(for: store)
            subject = try self.subject(folderName, in: store, app: app, build: build)
        } catch { throw error.refusal }
        let trial = subject.trial(works: works, online: online, date: date)
        guard trial.covered != ModFingerprint(files: nil, code: nil) else { throw .codeIsOffOnline }
        trials.removeAll { $0.hasSameConditions(as: trial) }
        trials.append(trial)
        do { try write(trials, for: store) } catch { throw .writeFailed(error.localizedDescription) }
        return subject.state(from: trials)
    }

    // MARK: - Internals

    /// Why nothing can be said, or kept, about a mod.
    private enum Obstacle: Error {
        case gameVersion, mod, trials

        var reason: ModTrialState.Reason {
            switch self {
            case .gameVersion: .unknownGameVersion
            case .mod: .unreadableMod
            case .trials: .unreadableTrials
            }
        }

        var refusal: ModTrialError {
            switch self {
            case .gameVersion: .unknownGameVersion
            case .mod: .unreadableMod
            case .trials: .unreadableTrials
            }
        }
    }

    /// A field added to a trial needs a new number: an older Oort NX would drop it when it writes.
    private struct TrialsFile: Codable {
        static let currentFormat = 1
        let format: Int
        let titleID: String
        /// Oldest first. The place in the list decides, not the date: a clock can go back.
        let trials: [ModTrial]
    }

    private struct FileFormat: Decodable { let format: Int }

    private func load(for store: ModStore) throws(Obstacle) -> [ModTrial] {
        do {
            let data = try Data(contentsOf: Self.file(for: store))
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            guard try decoder.decode(FileFormat.self, from: data).format == TrialsFile.currentFormat else { throw Obstacle.trials }
            let file = try decoder.decode(TrialsFile.self, from: data)
            guard file.titleID == store.titleID else { throw Obstacle.trials }
            return file.trials
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        } catch { throw .trials }
    }

    private func write(_ trials: [ModTrial], for store: ModStore) throws {
        let url = Self.file(for: store)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let file = TrialsFile(format: TrialsFile.currentFormat, titleID: store.titleID, trials: trials)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoder.encode(file).write(to: url, options: .atomic)
    }

    private func subject(_ folderName: String, in store: ModStore, app: URL, build: BuildRecord?) throws(Obstacle) -> Subject {
        let version = try gameVersion(of: app)
        let mods = store.mods()
        guard let mod = mods.first(where: { $0.folderName == folderName }) else { throw .mod }
        let content: ModFingerprint
        do { content = try fingerprints.fingerprint(of: mod) } catch { throw .mod }
        return Subject(folderName: folderName,
                       gameBananaModID: store.gameBananaRecords().first { $0.value.folderName == folderName }?.key,
                       content: content, gameVersion: version,
                       engine: engine(of: app, build: build), others: mods.filter { $0.isOn && $0.folderName != folderName })
    }

    private func gameVersion(of app: URL) throws(Obstacle) -> String {
        guard let version = Self.gameVersion(of: app) else { throw .gameVersion }
        return version
    }

    /// The app itself, not the library, which can still name the version before an update.
    public static func gameVersion(of app: URL) -> String? {
        let version = BuildOutputInstaller.version(of: app)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return version.isEmpty ? nil : version
    }

    private func engine(of app: URL, build: BuildRecord?) -> String? {
        MacNXNative.embeddedStamp(in: app) ?? (build?.outputPath == app.path ? build?.engineCommit : nil)
    }

    /// A mod and the installed game, as they are now.
    private struct Subject {
        let folderName: String
        let gameBananaModID: Int?
        let content: ModFingerprint
        let gameVersion: String
        let engine: String?
        let others: [LocalMod]

        func trial(works: Bool, online: Bool, date: Date) -> ModTrial {
            ModTrial(folderName: folderName, gameBananaModID: gameBananaModID, content: content, gameVersion: gameVersion,
                     engine: online || content.code == nil ? nil : engine, otherMods: otherMods(online: online),
                     // Whole seconds, as the file keeps them.
                     date: Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)), works: works, online: online)
        }

        func state(from trials: [ModTrial]) -> ModTrialState {
            let related = trials.filter { $0.covered == content || isSameMod(as: $0) }
            let whole = related.filter { !coversFilesOnly($0) }
            if let trial = whole.last(where: { changes(since: $0).isEmpty }) {
                let changed = otherModsChanged(since: trial)
                return trial.works ? .verified(trial, otherModsChanged: changed) : .notWorking(trial, otherModsChanged: changed)
            }
            // A trial of the content that is there says more than a later one of another content.
            if let trial = whole.last(where: { $0.covered == content }) ?? whole.last {
                return .needsRecheck(trial, changes(since: trial), gameVersion: gameVersion, otherModsChanged: otherModsChanged(since: trial))
            }
            let files = related.last(where: isForFiles)
            return .untried(files.map { .filesOnly($0) } ?? .never)
        }

        /// The last answer was given online, for the files of this mod as they are, and its state comes from an older one.
        func answeredOnline(in trials: [ModTrial]) -> Bool {
            let related = trials.filter { $0.covered == content || isSameMod(as: $0) }
            guard let last = related.last, isForFiles(last) else { return false }
            return related.contains { !coversFilesOnly($0) }
        }

        /// The answer holds for this version of the game and these files, not for the code.
        private func isForFiles(_ trial: ModTrial) -> Bool {
            coversFilesOnly(trial) && trial.gameVersion == gameVersion && trial.covered == content.filesOnly
        }

        /// GameBanana's number tells two mods apart; without one on both sides, the folder's name does.
        private func isSameMod(as trial: ModTrial) -> Bool {
            if let gameBananaModID, let other = trial.gameBananaModID { return gameBananaModID == other }
            return folderName == trial.folderName
        }

        private func coversFilesOnly(_ trial: ModTrial) -> Bool {
            trial.online && trial.content.code != nil && content.code != nil
        }

        private func changes(since trial: ModTrial) -> Set<ModTrialState.Change> {
            var found: Set<ModTrialState.Change> = []
            if trial.gameVersion != gameVersion { found.insert(.gameVersion) }
            if trial.covered != content { found.insert(.content) }
            if trial.covered.code != nil, content.code != nil, !ModTrial.sameEngine(trial.engine, engine) { found.insert(.engine) }
            return found
        }

        private func otherModsChanged(since trial: ModTrial) -> Bool {
            Set(trial.otherMods) != Set(otherMods(online: trial.online))
        }

        private func otherMods(online: Bool) -> [String] {
            others.filter { !online || $0.romfs != nil }.map(\.folderName).sorted()
        }
    }
}
