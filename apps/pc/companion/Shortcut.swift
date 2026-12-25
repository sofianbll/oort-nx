import Foundation
import OortLibrary

/// What starts when the player picks a program, or something that stands for one: a Windows shortcut, an entry of the
/// Linux menu.
struct Start {
    var program: String
    var args: [String] = []
    var directory: String?
    var name: String?
}

/// A link Steam puts on the desktop: `steam://rungameid/` and a game's number, nothing else.
enum SteamLink {
    static func game(_ path: String) -> UInt32? {
        guard let bytes = SmallFile.bytes(path, limit: 1 << 16) else { return nil }
        // Windows writes it in its old letters: only the address matters, and it has none.
        let text = String(decoding: bytes, as: UTF8.self)
        var inside = false
        for line in text.split(whereSeparator: \.isNewline) {
            let lower = line.trimmingCharacters(in: .whitespaces).lowercased()
            if lower.hasPrefix("[") { inside = lower == "[internetshortcut]"; continue }
            guard inside, lower.hasPrefix("url=") else { continue }
            return number(String(lower.dropFirst(4)))
        }
        return nil
    }

    static func number(_ address: String) -> UInt32? {
        let start = "steam://rungameid/", number = address.dropFirst(start.count)
        guard address.lowercased().hasPrefix(start), number.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return UInt32(number).flatMap { $0 > 0 ? $0 : nil }
    }
}

/// A shortcut is a small text file. Anything else (a pipe, a device, a huge file) is not opened.
enum SmallFile {
    static func bytes(_ path: String, limit: Int) -> [UInt8]? {
        guard (try? FileManager.default.attributesOfItem(atPath: Paths.real(path)))?[.type] as? FileAttributeType == .typeRegular,
              let file = Window(path), file.size <= limit else { return nil }
        return file.bytes(0, file.size)?.all
    }
}

extension Companion {
    private static func ending(_ path: String) -> String { (path as NSString).pathExtension.lowercased() }
    private static func stem(_ path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    /// What `path` starts, or the game of Steam's it leads to. `link` is what the host read in a Windows shortcut
    /// (src-tauri/src/shortcut.rs).
    func start(_ path: String, link: CatalogJSON?) throws -> (start: Start?, steam: Game?) {
        let path = Paths.real(path), missing = Manifest.Failure(code: "program-missing")
        var start = Start(program: path)
        switch Self.ending(path) {
        case "url": return (nil, try steamGame(SteamLink.game(path)))
        case "desktop":
            guard let entry = DesktopEntry(path, languages: languages, folders: programFolders) else { throw missing }
            if let id = entry.steam { return (nil, try steamGame(id)) }
            guard let program = entry.program else { throw missing }
            start = Start(program: program, args: entry.args, directory: entry.directory, name: entry.name)
        case "lnk" where setup.system == "windows":
            guard let link, let program = link["program"]?.stringValue else { throw missing }
            start = Start(program: Paths.real(program), args: link["args"].strings, directory: link["directory"]?.stringValue.map(Paths.real), name: Self.stem(path))
        default: break
        }
        guard FileManager.default.isReadableFile(atPath: start.program), !isFolder(start.program) else { throw missing }
        return (start, nil)
    }

    /// The library's own entry of a game Steam installed: a link never makes a second one, nor turns Steam on.
    private func steamGame(_ id: UInt32?) throws -> Game {
        func found() -> Game? { games.first { if case .steam(let s) = $0.source { s.appID == id } else { false } } }
        guard let id, steamInstalled().contains(id) else { throw Manifest.Failure(code: "steam-link") }
        guard choices.steam == true else { throw Manifest.Failure(code: "steam-off") }
        // Installed since the last look.
        if found() == nil { scan() }
        guard let game = found() else { throw Manifest.Failure(code: "steam-link") }
        return game
    }

    /// The games Steam has on this computer now: some come and go after the library was read.
    private func steamInstalled() -> Set<UInt32> {
        guard let root = SteamShelf.root(named: steamFolder, home: setup.home, system: setup.system) else { return [] }
        return Set(SteamShelf(root: root).scan(&steamKnown).games.map(\.appID))
    }

    /// What a program would be called and what it opens, before it is added. `args` are the options on the page and `given`
    /// the ones the program chosen before gave: `mine` is what stays of them.
    func programAbout(_ p: CatalogJSON) throws -> CatalogJSON {
        guard let path = p["path"]?.stringValue else { return .null }
        let words = { Arguments.split(p[$0]?.stringValue ?? "") }, mine = Arguments.own(words("args"), without: words("given"))
        func about(_ file: ProgramFile?, name: String?, link: CatalogJSON, args: [String]? = nil) -> CatalogJSON {
            ["name": .text(name ?? file?.name), "publisher": .text(file?.publisher), "version": .text(file?.version), "link": link,
             "args": .text(args.map(Arguments.join)), "mine": .string(Arguments.join(mine))]
        }
        var games: Set<UInt32>?
        let shown = describe(path, steam: &games)
        guard shown.link != .null || Self.ending(path) == "url" else { return about(ProgramFile(path), name: nil, link: .null) }
        let (start, steam) = try start(path, link: p["link"])
        var link = shown.link
        if let start, Self.ending(path) == "lnk" {
            link = ["kind": "shortcut", "found": true, "opens": .string([Paths.native(start.program), Arguments.join(start.args)].filter { !$0.isEmpty }.joined(separator: " "))]
        }
        return about(start.flatMap { ProgramFile($0.program) }, name: start?.name ?? steam?.name, link: link, args: start?.args)
    }

    /// How the file picker shows a shortcut: its name, its kind and whether what it opens is there. A link to anything but
    /// a game of Steam's has no kind and no name. The host completes the ones of Windows.
    /// `steam` is filled once with the games Steam installed, for a whole folder of links.
    func describe(_ path: String, steam: inout Set<UInt32>?) -> (name: String?, link: CatalogJSON) {
        let file = (path as NSString).lastPathComponent
        func game(_ id: UInt32) -> CatalogJSON {
            let installed = steam ?? steamInstalled()
            steam = installed
            return ["kind": "shortcut", "found": .bool(installed.contains(id)), "opens": "Steam"]
        }
        switch Self.ending(path) {
        case "lnk" where setup.system == "windows": return (Self.stem(path), ["kind": "shortcut", "found": false])
        case "url":
            return SteamLink.game(path).map { (Self.stem(path), game($0)) } ?? (nil, .null)
        case "desktop":
            guard let entry = DesktopEntry(path, languages: languages, folders: programFolders) else { return (file, ["kind": "app", "found": false]) }
            if let id = entry.steam { return (entry.name ?? file, game(id)) }
            guard entry.program != nil else { return (entry.name ?? file, ["kind": "shortcut", "found": false, "opens": .string(entry.command)]) }
            return (entry.name ?? file, ["kind": entry.isFlatpak ? "flatpak" : "app", "found": true])
        default: return (file, .null)
        }
    }
}
