import Foundation
import OortLibrary

/// The app's own folder: one JSON file per subject, written whole or not at all.
final class Store {
    let folder: String
    private static let maximumBytes = 64 * 1024 * 1024
    // An observed absence is distinct from an entry this companion has never read or saved.
    private var observed: [String: OortSystem.FileObservation?] = [:]

    init(folder: String) throws {
        self.folder = folder
        try OortSystem.ensureDirectory(URL(fileURLWithPath: folder, isDirectory: true))
    }

    private func url(_ name: String) -> URL { URL(fileURLWithPath: Paths.join(folder, name + ".json")) }
    private var lock: URL { URL(fileURLWithPath: Paths.join(folder, ".store.lock")) }

    /// Invalid JSON is kept aside; a file we cannot safely read is left in place.
    func read<Value: Decodable>(_ name: String, _ empty: Value) throws -> Value {
        try OortSystem.withFileLock(at: lock) {
            let source = url(name)
            let before = try OortSystem.observeFile(at: source)
            guard let before else {
                observed.updateValue(nil, forKey: name)
                return empty
            }
            let file = try InstallationFileSnapshot.read(at: source, maximumBytes: Self.maximumBytes)
            guard try OortSystem.observeFile(at: source) == before else { throw POSIXError(.EAGAIN) }
            if let value = try? Self.decoder.decode(Value.self, from: file.data) {
                observed.updateValue(before, forKey: name)
                return value
            }
            let aside = url("\(name)-unreadable-\(Int(Date.now.timeIntervalSince1970))")
            try file.verifyUnchanged()
            try OortSystem.renameEntry(source, aside, mode: .noReplace)
            observed.updateValue(nil, forKey: name)
            return empty
        }
    }

    func write(_ name: String, _ value: some Encodable) throws {
        try write((name, value))
    }

    /// Refuse a stale member before writing any file in the operation.
    func write(_ values: (name: String, value: any Encodable)...) throws {
        let entries = try values.map { entry in
            let bytes = try Self.encoder.encode(entry.value)
            guard bytes.count <= Self.maximumBytes else { throw POSIXError(.EFBIG) }
            return (entry.name, url(entry.name), bytes)
        }
        try OortSystem.withFileLock(at: lock) {
            for (name, destination, _) in entries {
                if let expected = observed[name], try OortSystem.observeFile(at: destination) != expected {
                    throw POSIXError(.EAGAIN)
                }
            }
            for (name, destination, bytes) in entries {
                try CatalogPublication.writeFile(bytes, at: destination)
                observed.updateValue(try OortSystem.observeFile(at: destination), forKey: name)
            }
        }
    }

    static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
    static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

/// Where the games are. Everything the Mac app already stores elsewhere (settings, profiles, sessions) has its own file.
struct Shelf: Codable, Equatable {
    var folders: [String] = []
    var programs: [Program] = []
    /// A file several games ask for, by its shared name. Only its path is kept; it is never read or copied.
    var shared: [String: String] = [:]
    var games: [String: GameState] = [:]
}

/// Any program with arguments: an emulator with a game, a game without a manifest.
struct Program: Codable, Equatable {
    var key: String
    var name: String
    var program: String
    var args: [String]
    /// Where it starts, when a shortcut says so; else its own folder.
    var directory: String?
    /// The options a shortcut or a menu entry gave, as it gave them; the others in `args` are the player's. Nil in a
    /// library of 0.6.4, which did not say.
    var fromShortcut: [String]?
    /// The game's file the player chose, the last of `args`: the only one a picture is looked for beside.
    var file: String?

    /// What it is called before anyone knows better: its file's name.
    var stem: String { ((program as NSString).lastPathComponent as NSString).deletingPathExtension }
}

/// What a program's own file says, read again when the file changes.
struct Found: Codable, Equatable {
    var stamp: String
    var name: String?
    var publisher: String?
    var version: String?
    /// The picture of its icon: one the app took out of the program, or the system's own file.
    var icon: String?
}

/// What the player said about where games and their information come from, and where the first steps stopped. A choice
/// not made is nil: nothing of it is done.
struct Choices: Codable, Equatable {
    var steam: Bool?
    var online: Bool?
    var guide: String?
    var guideDone: Bool?
    /// The version whose short word about what is new was shown.
    var newsFor: String?
}

struct GameState: Codable, Equatable {
    var inputs: [String: String] = [:]
    /// Settings passed on the command line: the choice's place, or the slider's number.
    var args: [String: Double] = [:]
    var options: [String: Bool] = [:]
    /// What was installed when the setup step last finished.
    var preparedFor: String?
}

struct Profiles: Codable {
    var list: [LocalProfile] = []
    var active: UUID?
}
