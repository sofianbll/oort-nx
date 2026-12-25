import Foundation
import OortLibrary

/// The app's own folder: one JSON file per subject, written whole or not at all.
final class Store {
    let folder: String
    private static let maximumBytes = 64 * 1024 * 1024
    // An observed absence is distinct from an entry this companion has never read or saved.
    private var observed: [String: OortSystem.FileObservation?] = [:]
    /// What did not read since the start, for the window to say.
    private(set) var setAside: [SetAside] = []

    init(folder: String) throws {
        self.folder = folder
        try OortSystem.ensureDirectory(URL(fileURLWithPath: folder, isDirectory: true))
    }

    private func url(_ name: String) -> URL { URL(fileURLWithPath: Paths.join(folder, name + ".json")) }
    private var lock: URL { URL(fileURLWithPath: Paths.join(folder, ".store.lock")) }

    /// Invalid JSON is kept aside; a file we cannot safely read is left in place.
    func read<Value: Codable>(_ name: String, _ empty: Value) throws -> Value {
        try read(name, empty) { _ in nil }
    }

    /// A list where one entry does not read: the others stay, and the whole file as it was is kept aside.
    func readList<Entry: Codable>(_ name: String) throws -> [Entry] {
        try read(name, []) { data in
            (try? Self.decoder.decode([Readable<Entry>].self, from: data))?.compactMap(\.entry)
        }
    }

    func readProfiles() throws -> Profiles {
        try read("profiles", Profiles()) { Profiles(readableIn: $0) }
    }

    private func read<Value: Codable>(_ name: String, _ empty: Value, salvage: (Data) -> Value?) throws -> Value {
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
            let kept = try freeName(for: name)
            guard let value = salvage(file.data) else {
                try file.verifyUnchanged()
                try OortSystem.renameEntry(source, url(kept), mode: .noReplace)
                observed.updateValue(nil, forKey: name)
                setAside.append(SetAside(name: name, file: kept + ".json", isPartial: false))
                return empty
            }
            // The copy is there before the file changes, so a cut in between loses nothing.
            let bytes = try Self.encoder.encode(value)
            try CatalogPublication.writeFile(file.data, at: url(kept))
            try file.verifyUnchanged()
            try CatalogPublication.writeFile(bytes, at: source)
            observed.updateValue(try OortSystem.observeFile(at: source), forKey: name)
            setAside.append(SetAside(name: name, file: kept + ".json", isPartial: true))
            return value
        }
    }

    /// A name no kept file has yet: two starts can fall in the same second.
    private func freeName(for name: String) throws -> String {
        let base = "\(name)-unreadable-\(Int(Date.now.timeIntervalSince1970))"
        var free = base, turn = 1
        while try OortSystem.observeFile(at: url(free)) != nil {
            turn += 1
            free = "\(base)-\(turn)"
        }
        return free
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

/// A data file that did not read. `file` holds it as it was, in the app's folder; `isPartial` when its readable entries stayed.
struct SetAside: Equatable {
    var name: String
    var file: String
    var isPartial: Bool
}

/// One entry of a list, or nothing when it does not read.
private struct Readable<Entry: Decodable>: Decodable {
    let entry: Entry?
    init(from decoder: any Decoder) throws { entry = try? Entry(from: decoder) }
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
    /// Not in `list` when that profile did not read: its play time stays, and no other profile opens in its place.
    var active: UUID?
}

extension Profiles {
    /// What still reads of a file where a profile does not; nothing when no profile reads and the active one cannot stay.
    init?(readableIn data: Data) {
        struct Saved: Decodable { var list: [Readable<LocalProfile>] }
        guard let saved = try? Store.decoder.decode(Saved.self, from: data),
              let raw = try? JSONDecoder().decode(CatalogJSON.self, from: data) else { return nil }
        list = saved.list.compactMap(\.entry)
        active = raw["active"]?.stringValue.flatMap(UUID.init)
        if list.contains(where: { $0.id == active }) { return }
        // The one that was open did not read. Without a code its play time can stay on screen. With one, or when that is not known,
        // a new number shows nothing of it.
        let entry = raw["list"].items.first { $0["id"]?.stringValue.flatMap(UUID.init) == active }
        if active != nil, let entry, [nil, .null].contains(entry["pinDigest"]) { return }
        guard !list.isEmpty else { return nil }
        active = UUID()
    }
}
