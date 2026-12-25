import Foundation
import OortLibrary

/// The desktop app's logic, one JSON request per line (docs/how-it-works/pc-protocol.md). It keeps no window, starts no process
/// and opens no connection: it answers, and writes in its own folder and in the settings files games declare.
public final class Companion {
    public struct Setup: Sendable {
        public var data: String
        public var system: String
        public var home: String
        public var documents: String
        public var local: String
        public var config: String
        public var languages: [String]
        /// Where the system keeps these, for the file picker; `shared` is Windows' ProgramData.
        public var desktop = "", downloads = "", shared = ""
        /// Oort NX's own program, which is not offered as a game.
        public var app = ""
        /// Linux: the table of what is mounted, and the folders drives are mounted in.
        var mounts = "/proc/self/mounts", driveFolders = ["/media", "/run/media", "/mnt"]
        /// Linux: where the system and Flatpak keep the applications installed for everybody.
        var shares = ["/usr/local/share", "/usr/share"], flatpak = "/var/lib/flatpak"

        public init(data: String, system: String, home: String = "", documents: String = "", local: String = "",
                    config: String = "", languages: [String] = []) {
            (self.data, self.system, self.home) = (data, system, home)
            (self.documents, self.local, self.config, self.languages) = (documents, local, config, languages)
        }
    }

    var setup: Setup
    let store: Store
    private let settingRows: [SettingRow]
    var settings: AppSettings
    var draft: AppSettingsDraft
    var shelf: Shelf
    var profiles: Profiles
    var sessions: [PlaySession]
    var games: [Game] = []
    private var pad = "xbox"
    var choices: Choices
    var found: [String: Found]
    var records: [UUID: OnlineRecord] = [:]
    var steamFolder: String?
    var steamGames: [SteamGame] = []
    var steamCounts = SteamShelf.Found()
    var steamKnown = SteamShelf.Known()
    var lookup: (id: UUID, lookup: OnlineLookup)?
    /// Drives the file picker showed: a folder of one that left is said to be on a drive that is gone.
    var knownDrives: Set<String> = []
    var pickedNow = false
    /// The menu while it is read (Menu.swift), and how long that may take.
    var menuReading: MenuReading?
    var menuSeconds = 3.0
    /// The program whose removal can still be undone, by its key. Only here: nothing is written before `programs.left`, so an
    /// Oort that stops meanwhile still has it.
    private var leaving: String?
    /// The rows about integrations (Companion+Integrations): requests done since the start, wherever the page shows them;
    /// a row shown before the last one done is not done again.
    var integrationTurn = 0
    var wikipediaRest = Date.distantPast
    var triedAt: [UUID: Date] = [:]
    /// Changes with any picture, so the page never shows an old one.
    var artStamp: Int
    var pictures: (stamp: Int, games: [UUID: Library.Art]) = (0, [:])
    /// Programs whose icon is still to read: the first look at a large library is done in parts.
    var unread = 0
    let now: () -> Date

    public init(_ setup: Setup, now: @escaping () -> Date = Date.init) throws {
        self.setup = setup
        self.now = now
        store = try Store(folder: setup.data)
        settings = try store.read("settings", AppSettings())
        let rows = SettingRow.makeAll()
        settingRows = rows
        draft = AppSettingsDraft(settings, fields: rows.map(\.field))
        shelf = try store.read("library", Shelf())
        profiles = try store.read("profiles", Profiles())
        sessions = try store.read("sessions", [PlaySession]())
        choices = try store.read("choices", Choices())
        found = try store.read("found", [String: Found]())
        artStamp = Int(now().timeIntervalSince1970)
        // A session cut short (power, crash) counts until its last sign of life.
        for index in sessions.indices where sessions[index].isActive { sessions[index].endedAt = sessions[index].lastHeartbeatAt }
        // The first profile and its sessions are two files: a cut between them left these without one.
        if profile != nil, let first = profiles.list.first { sessions = Self.sessions(sessions, joining: first.id) }
        // A library from before the first steps existed is not sent back to them.
        if choices == Choices(), shelf != Shelf() || !sessions.isEmpty { choices.guideDone = true }
        records = readRecords()
        scan()
    }

    // MARK: - Requests

    /// One line in, one line out. A line that is not a request is answered too, so the two sides never lose step.
    public func answer(_ line: String) -> String {
        let request = try? JSONDecoder().decode(CatalogJSON.self, from: Data(line.utf8))
        var reply: [String: CatalogJSON] = ["id": request?["id"] ?? .null]
        do {
            guard let method = request?["method"]?.stringValue else { throw Manifest.Failure(code: "request") }
            reply["result"] = try run(method, request?["params"] ?? [:])
        } catch let failure as Manifest.Failure { reply["error"] = .string(failure.code)
        } catch let failure as GameFile.Failure { reply["error"] = .string(failure.code)
        } catch {
            reply["error"] = "disk"
            reply["detail"] = .string(error.localizedDescription)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        return (try? encoder.encode(CatalogJSON.object(reply))).map { String(decoding: $0, as: UTF8.self) } ?? #"{"error":"encoding"}"#
    }

    private func run(_ method: String, _ p: CatalogJSON) throws -> CatalogJSON {
        if let answer = try runOwn(method, p) { return answer }
        if let answer = try runIntegrations(method, p) { return answer }
        switch method {
        case "hello":
            // A page that starts again shows no time left: nothing leaves behind its back.
            leaving = nil
            if setup.languages.isEmpty { setup.languages = p["languages"].strings }
            return hello()
        case "view": return view()
        case "library": return library(p)
        case "library.rescan": scan(); return library(p)
        case "folders": return folders()
        case "folders.add": return try addFolder(try text(p, "path"))
        case "folders.remove":
            shelf.folders.removeAll { $0 == p["path"]?.stringValue }
            return try keepShelf()
        case "programs.add": return try addProgram(p)
        case "programs.remove": return try removeProgram(p["key"]?.stringValue)
        case "programs.leave": return try leave(try text(p, "key"))
        case "programs.stay":
            leaving = nil
            return .null
        case "programs.left": return try endLeaving()
        case "programs.relink": return try relinkProgram(p)
        case "programs.found": return menuPrograms(p)
        case "game": return try details(try game(p))
        case "game.favorite": return try setFavorite(try game(p), p["on"]?.boolValue ?? false)
        case "game.input": return try setInput(p)
        case "game.setting": return try setGameSetting(p)
        case "game.option": return try setOption(p)
        case "game.art":
            return .text(art(try game(p)).path(p["kind"]?.stringValue ?? "").map(Paths.native))
        case "game.folder": return .string(Paths.native(try folder(try game(p), p["name"]?.stringValue)))
        case "game.link":
            let url = p["url"]?.stringValue ?? ""
            return .bool(url.hasPrefix("https://") && (view()["reportTranslation"]?.stringValue == url || records.values.contains { $0.page == url }
                || games.contains { $0.manifest?.repo.map { "https://github.com/" + $0 } == url }
                || games.contains { $0.manifest?.prepare?.options.contains { $0.license?.url == url } == true }))
        case "pad":
            pad = p["kind"]?.stringValue == "playstation" ? "playstation" : "xbox"
            return .null
        case "launch.plan":
            if case .steam(let steam) = try game(p).source { return try steamPlan(steam) }
            return try launcher(try game(p)).plan(mode: p["mode"]?.stringValue == "desktop" ? "desktop" : "bigpicture").json
        case "prepare.plan": return try launcher(try game(p)).preparePlan().json
        case "prepare.line":
            guard let progress = Launcher.progress(p["line"]?.stringValue ?? "") else { return .null }
            return ["value": .number(progress.value), "text": .string(progress.text)]
        case "prepare.end": return try endPrepare(p)
        case "session.start": return try startSession(try game(p))
        case "session.beat": return try beat(p)
        case "session.end": return try endSession(p)
        case "session.ending":
            // How a game ended, without its time: asked when `session.end` could not save it.
            let game = try game(p), end = ending(game, code: p["code"]?.int, closed: p["closed"]?.boolValue ?? false)
            return ["name": .text(game.name), "crashed": .bool(end.crashed), "message": .text(end.message)]
        case "settings": return settingsPage()
        case "settings.set": return try setSetting(p)
        case "settings.save": return try saveSettings(p)
        case "settings.discard":
            restartDraft()
            return settingsPage()
        case "settings.reset": return try resetSection(p)
        case "settings.remember": return try remember(p)
        case "profiles": return profileList()
        case "profiles.add": return try addProfile(try text(p, "name"))
        case "profiles.select": return try selectProfile(p)
        case "profiles.rename": return try renameProfile(p)
        case "profiles.pin": return try setPIN(p)
        case "files": return files(p)
        case "files.places": return places()
        case "sound": return try sound(p)
        case "prompts": return prompts()
        default: throw Manifest.Failure(code: "method")
        }
    }

    func text(_ p: CatalogJSON, _ key: String) throws -> String {
        guard let value = p[key]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { throw Manifest.Failure(code: "param-" + key) }
        return value
    }

    func game(_ p: CatalogJSON) throws -> Game {
        guard let id = p["id"]?.stringValue.flatMap(UUID.init), let game = games.first(where: { $0.id == id }) else { throw Manifest.Failure(code: "game-missing") }
        return game
    }

    // MARK: - What the window needs at once

    private func hello() -> CatalogJSON {
        ["version": .string(Companion.version), "system": .string(setup.system), "view": view(), "games": .number(games.count),
         "tabs": .list(SettingRow.tabs.map(\.rawValue)), "lastGame": .text(settings.lastSelectedGameID?.uuidString), "guide": guide(),
         "onlineQuestion": onlineQuestion(), "gameSources": gameSourcesJSON(),
         "lastHome": .string(settings.startOn == .last ? settings.lastHome.rawValue : settings.startOn.rawValue)]
    }

    public static let version = "0.6.4" // Generated from VERSION by scripts/generate.

    /// The settings the window applies, with what is being tried and not saved yet.
    private func view() -> CatalogJSON {
        let s = draft.displayed(over: settings, previewsOnly: true)
        func resolved(_ language: AppLanguage) -> AppLanguage {
            AppLocale(language: language, region: nil, preferredLanguages: setup.languages).language
        }
        let shown = resolved(s.appLanguage), played = SettingRow.played(startingOn: s.startingTab)
        return ["language": .string(shown.rawValue), "automaticLanguage": .string(resolved(.automatic).rawValue),
                "reportTranslation": .text(TranslationReview.reportPage(for: shown)?.absoluteString), "palette": .string(s.colorThemeID), "zoom": .number(s.interfaceZoom),
                "reduceMotion": .bool(s.reduceMotion), "animated": .bool(s.animatedBackground), "keepCloud": .bool(s.keepWallpaperOnGames),
                "clock": .bool(s.showClock), "sounds": .bool(s.interfaceSounds), "volume": .number(s.soundVolume), "pack": .string(s.soundPackID),
                "figure": .string(s.noteFigure.rawValue), "octave": .number(s.noteOctave), "hints": .bool(s.showButtonHints),
                "buttonNames": .string(s.buttonNames.rawValue), "viewSwitches": .bool(s.viewButtonSwitches),
                "fullscreen": .bool(s.startInFullscreen), "startingTab": .string(played == nil ? s.startingTab : LibraryFilter.all.rawValue),
                "played": .string((played ?? .any).rawValue), "sort": .string(s.librarySort.rawValue),
                "sessionCard": .bool(s.showsSessionCard), "restore": .bool(s.restoreLastGame)]
    }

    // MARK: - Library

    var profile: LocalProfile? { profiles.list.first { $0.id == profiles.active } }
    var history: History { History(sessions, profile: profiles.active) }

    func scan() {
        // A cover put in a game's folder shows at the next look.
        pictures.games = [:]
        if choices.steam == true, let root = SteamShelf.root(named: steamFolder, home: setup.home, system: setup.system) {
            steamCounts = SteamShelf(root: root).scan(&steamKnown)
            steamGames = steamCounts.games
        } else { (steamGames, steamCounts) = ([], SteamShelf.Found()) }
        func look() { games = Library.scan(shelf, favorites: profile?.favorites ?? [], steam: steamGames, names: found.compactMapValues(\.name)) }
        look()
        if readPrograms() { look() }
    }

    private func library(_ p: CatalogJSON) -> CatalogJSON {
        let history = history
        let sort = p["sort"]?.stringValue.flatMap(LibrarySort.init) ?? settings.librarySort
        let query = LibraryQuery(filter: LibraryFilter(startingTab: p["tab"]?.stringValue ?? ""), searchText: p["search"]?.stringValue ?? "", sort: sort,
                                 played: p["played"]?.stringValue.flatMap(LibraryPlayed.init) ?? .any)
        // Installed is what can be played now, as elsewhere in Oort: a game that waits for a file or its setup is not.
        var shown = query.filter == .installed ? games.filter { state($0) == "ready" } : games
        if p["source"]?.stringValue == "steam" {
            shown = shown.filter { if case .steam = $0.source { true } else { false } }
        }
        // A folder that is not there (a drive unplugged) gives no games: the page says which, rather than an empty library.
        let missing = shelf.folders.filter { !FileManager.default.fileExists(atPath: $0) }.map(Paths.native)
        return ["games": .array(query.applyRecords(shown, history: history).map { summary($0, history) }), "total": .number(games.count),
                "folders": .number(shelf.folders.count), "missing": .list(missing), "more": .bool(unread > 0), "online": .bool(choices.online == true)]
    }

    func summary(_ game: Game, _ history: History) -> CatalogJSON {
        let art = art(game)
        var out: [String: CatalogJSON] = [
            "id": .string(game.id.uuidString), "name": .string(game.name), "favorite": .bool(game.isFavorite),
            "seconds": .number(history.totalDuration(for: game.id).rounded()),
            "last": history.lastPlayed(for: game.id).map { .number($0.timeIntervalSince1970.rounded()) } ?? .null,
            "cover": .bool(art.path("cover") != nil), "icon": .bool(art.path("icon") != nil),
            "hero": .bool(art.path("hero") != nil), "logo": .bool(art.path("logo") != nil), "mark": .bool(art.path("mark") != nil),
            "art": .number(artStamp), "look": .bool(wantsLook(game)),
            "year": .text(records[game.id]?.year), "genres": .list(records[game.id]?.genres ?? []),
        ]
        let state = state(game)
        out["state"] = .string(state)
        switch game.source {
        case .recompilation(let m, _):
            out["kind"] = "recompilation"
            out["project"] = .text(m.name ?? m.repo)
            if state == "unsupported" { out["reason"] = .text(launcher(game).unsupported.first) }
        case .program(let p):
            out["kind"] = "program"
            out["key"] = .string(p.key)
        case .steam: out["kind"] = "steam"
        case .broken(let code):
            out["kind"] = "recompilation"
            out["reason"] = .string(code)
        }
        return .object(out)
    }

    /// Where a game stands: what its button does.
    private func state(_ game: Game) -> String {
        switch game.source {
        case .steam: return "ready"
        // Moved or uninstalled: chosen again, it stays the same game.
        case .program(let p): return FileManager.default.isReadableFile(atPath: p.program) ? "ready" : "missing"
        case .broken: return "broken"
        case .recompilation:
            let launcher = launcher(game)
            if !launcher.unsupported.isEmpty { return "unsupported" }
            return !launcher.missing.isEmpty ? "inputs" : launcher.needsPrepare ? "prepare" : "ready"
        }
    }

    func launcher(_ game: Game) -> Launcher {
        let base = Places(install: game.folder, documents: setup.documents, local: setup.local, config: setup.config, home: setup.home, pad: pad)
        return Launcher(game: game, state: shelf.games[game.key] ?? GameState(), shared: shelf.shared, base: base, system: setup.system)
    }

    func details(_ game: Game) throws -> CatalogJSON {
        guard case .object(var out) = summary(game, history) else { return .null }
        out["folder"] = .string(Paths.native(game.folder))
        out["sessions"] = .number(sessions.filter { $0.gameID == game.id && $0.profileID == profiles.active }.count)
        facts(game, &out)
        if case .program(let p) = game.source {
            out["program"] = ["key": .string(p.key), "path": .string(Paths.native(p.program)), "args": .list(p.args)]
        }
        // A program or a Steam game has no manifest to declare mods in.
        if game.manifest == nil, out["state"] != "broken" { out["mods"] = false }
        if let m = game.manifest {
            let launcher = launcher(game)
            out["repo"] = .text(m.repo)
            out["unsupported"] = .list(launcher.unsupported)
            // ignored: a folder not known yet, or outside the game; without `mods`, the page says nothing of them
            if let mods = try? folder(game, "mods") {
                out["mods"] = ["folder": .string(Paths.native(mods)), "found": .bool(isFolder(mods))]
            } else if !m.declaresMods { out["mods"] = false }
            out["inputs"] = .array(launcher.inputs.map { input in
                var row: [String: CatalogJSON] = [
                    "id": .string(input.id), "label": .string(input.label), "role": .string(input.role), "optional": .bool(input.optional),
                    "shared": .text(input.shared), "path": .text(launcher.picked(input).map(Paths.native)), "unchecked": .bool(input.unchecked),
                    "folder": .bool(input.formats.contains { $0.isFolder }), "file": .bool(input.shared != nil || input.formats.contains { !$0.isFolder }),
                    "extensions": .list(Array(Set(input.formats.flatMap(\.extensions))).sorted())]
                // Copied by the player: where, what the manifest names, and whether it is there now.
                if input.placed, let place = launcher.placement(input) {
                    row["place"] = ["folder": .string(Paths.native(place.folder)), "names": .list(place.names), "found": .bool(launcher.isPlaced(input))]
                }
                return .object(row)
            })
            // One unreadable settings file leaves the rest of the page.
            out["settings"] = .array(m.settings.compactMap { try? launcher.shown($0) })
            out["actions"] = .array(m.actions.filter { $0.open != nil }.map {
                ["id": .string($0.id), "label": .string($0.label), "help": .text($0.help), "open": .text($0.open)]
            })
            if let prepare = m.prepare {
                out["prepare"] = ["label": .text(prepare.label), "needed": .bool(launcher.needsPrepare), "options": .array(launcher.options.map { o in
                    ["id": .string(o.id), "label": .string(o.label), "note": .text(o.note), "on": .bool(launcher.isOn(o)), "required": .bool(o.required),
                     "license": o.license.map { ["name": .string($0.name), "url": .string($0.url)] } ?? .null]
                })]
            }
        }
        return .object(out)
    }

    func folders() -> CatalogJSON {
        ["folders": .array(shelf.folders.map { folder in
            ["path": .string(Paths.native(folder)), "key": .string(folder), "found": .bool(FileManager.default.fileExists(atPath: folder)),
             "games": .number(games.filter { Paths.isInside($0.folder, folder) || $0.folder == folder }.count)]
        }), "programs": .array(shelf.programs.map { p in
            let game = games.first { $0.key == "program:" + p.key }
            return ["key": .string(p.key), "name": .string(game?.name ?? p.name), "path": .string(Paths.native(p.program)),
                    "id": .text(game?.id.uuidString), "found": .bool(FileManager.default.isReadableFile(atPath: p.program))]
        })]
    }

    /// The same program found elsewhere: the game keeps its key, so its play time, favorite and pictures stay.
    private func relinkProgram(_ p: CatalogJSON) throws -> CatalogJSON {
        let path = try text(p, "program"), (start, steam) = try start(path, link: p["link"])
        guard let start else { return added(steam?.id, folders()) }
        guard let index = shelf.programs.firstIndex(where: { $0.key == p["key"]?.stringValue }) else { throw Manifest.Failure(code: "program-missing") }
        var program = shelf.programs[index]
        func file(_ path: String) -> String { (path as NSString).lastPathComponent.lowercased() }
        // The same program at its new place, not through a shortcut, keeps every option. Else the options of the old
        // shortcut leave with it, and the player's own stay, the game's file last, whether its drive is there or not.
        if Paths.real(path) != start.program || file(start.program) != file(program.program) {
            let old = program.fromShortcut ?? start.args
            program.args = start.args + (program.args.starts(with: old) ? Array(program.args.dropFirst(old.count)) : program.args)
            program.fromShortcut = start.args
        }
        (program.program, program.directory) = (start.program, start.directory)
        shelf.programs[index] = program
        return try keepShelf()
    }

    private func added(_ id: UUID?, _ out: CatalogJSON) -> CatalogJSON {
        guard case .object(var out) = out else { return .null }
        out["added"] = .text(id?.uuidString)
        return .object(out)
    }

    private func addFolder(_ path: String) throws -> CatalogJSON {
        let path = Paths.real(path)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue else { throw Manifest.Failure(code: "folder-missing") }
        if !shelf.folders.contains(path) { shelf.folders.append(path) }
        return try keepShelf()
    }

    private func addProgram(_ p: CatalogJSON) throws -> CatalogJSON {
        let (start, steam) = try start(try text(p, "program"), link: p["link"])
        guard let start else { return added(steam?.id, folders()) }
        // The page shows a shortcut's own options, to be changed or taken away: what it sends is all of them.
        var args = p["args"]?.stringValue.map(Arguments.split) ?? start.args
        // The game's file goes last, as one argument whatever its name holds.
        let target = p["target"]?.stringValue.map(Paths.real)
        if let target {
            guard FileManager.default.fileExists(atPath: target) else { throw Manifest.Failure(code: "file-missing") }
            args.append(Paths.native(target))
        }
        let base = ((target ?? start.program) as NSString).lastPathComponent
        let name = p["name"]?.stringValue?.trimmingCharacters(in: .whitespaces).nonEmpty ?? (target == nil ? start.name : nil) ?? ""
        let key = Paths.uuid(([start.program] + args).joined(separator: "\u{0}")).uuidString.lowercased()
        guard !shelf.programs.contains(where: { $0.key == key }) else { throw Manifest.Failure(code: "program-known") }
        shelf.programs.append(Program(key: key, name: name.isEmpty ? (base as NSString).deletingPathExtension : name, program: start.program, args: args, directory: start.directory, fromShortcut: start.args))
        return added(Paths.uuid("program:" + key), try keepShelf())
    }

    /// Removed once the time to undo it is up, which the page counts; at once when the setting is None. The one before ends first.
    private func leave(_ key: String) throws -> CatalogJSON {
        guard shelf.programs.contains(where: { $0.key == key }) else { throw Manifest.Failure(code: "program-missing") }
        if leaving != key { _ = try endLeaving() }
        leaving = key
        let seconds = settings.removeUndoDelay.rawValue
        if seconds == 0 { _ = try endLeaving() }
        return ["seconds": .number(seconds)]
    }

    /// Once: refused by the disk, it is not tried again unless the player asks.
    private func endLeaving() throws -> CatalogJSON {
        guard let key = leaving else { return .null }
        leaving = nil
        return try removeProgram(key)
    }

    /// The program and the game's file stay where they are. Not written, the program is still in the library.
    private func removeProgram(_ key: String?) throws -> CatalogJSON {
        let before = shelf
        shelf.programs.removeAll { $0.key == key }
        do { return try keepShelf() } catch {
            shelf = before
            throw error
        }
    }

    func keepShelf() throws -> CatalogJSON {
        try store.write("library", shelf)
        scan()
        return folders()
    }

    private func keep(_ game: Game, _ change: (inout GameState) -> Void) throws -> CatalogJSON {
        change(&shelf.games[game.key, default: GameState()])
        try store.write("library", shelf)
        return try details(game)
    }

    private func setInput(_ p: CatalogJSON) throws -> CatalogJSON {
        let game = try game(p), id = try text(p, "input")
        guard let input = game.manifest?.inputs.first(where: { $0.id == id }) else { throw Manifest.Failure(code: "unknown-input") }
        let path = p["path"]?.stringValue.map(Paths.real)
        if let path {
            if input.shared == nil {
                guard input.format(of: path) != nil else { throw Manifest.Failure(code: "input-kind") }
                if let check = input.checkFile, isFolder(path) {
                    guard FileManager.default.fileExists(atPath: Paths.join(path, check)) else { throw Manifest.Failure(code: "input-check") }
                }
                let others = shelf.games[game.key]?.inputs.filter { $0.key != id } ?? [:]
                guard !others.values.contains(path) else { throw Manifest.Failure(code: "input-twice") }
            } else if isFolder(path) || !FileManager.default.fileExists(atPath: path) { throw Manifest.Failure(code: "input-kind") }
        }
        if let shared = input.shared {
            shelf.shared[shared] = path
            return try keep(game) { _ in }
        }
        // Another copy prepares again.
        return try keep(game) { $0.inputs[id] = path; $0.preparedFor = nil }
    }

    func isFolder(_ path: String) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    private func setGameSetting(_ p: CatalogJSON) throws -> CatalogJSON {
        let game = try game(p), id = try text(p, "setting")
        guard let setting = game.manifest?.settings.first(where: { $0.id == id }), !setting.isBindings, let value = p["value"]?.double,
              value.isFinite else { throw Manifest.Failure(code: "value") }
        if setting.within == "args" {
            let valid = setting.slider.map { ($0.min...max($0.min, $0.max)).contains(value) } ?? setting.choices.indices.contains(Int(value))
            guard valid else { throw Manifest.Failure(code: "value") }
            return try keep(game) { $0.args[id] = value }
        }
        try launcher(game).write(setting, value)
        return try details(game)
    }

    private func setOption(_ p: CatalogJSON) throws -> CatalogJSON {
        let game = try game(p), id = try text(p, "option")
        guard game.manifest?.prepare?.options.contains(where: { $0.id == id }) == true else { throw Manifest.Failure(code: "value") }
        return try keep(game) { $0.options[id] = p["on"]?.boolValue ?? false; $0.preparedFor = nil }
    }

    private func setFavorite(_ game: Game, _ on: Bool) throws -> CatalogJSON {
        var me = try activeProfile()
        me.setFavorite(game.id, on: on)
        try keepProfile(me)
        guard let index = games.firstIndex(where: { $0.id == game.id }) else { return .null }
        games[index].isFavorite = on
        return summary(games[index], history)
    }

    private func folder(_ game: Game, _ name: String?) throws -> String {
        guard let name, name != "install" else { return game.folder }
        // Where the player copies an input: the nearest folder that is there, inside the game's own.
        if name.hasPrefix("input:") {
            let id = String(name.dropFirst(6)), launcher = launcher(game)
            guard let input = game.manifest?.inputs.first(where: { $0.id == id }), var path = launcher.placement(input)?.folder else {
                throw Manifest.Failure(code: "folder-missing")
            }
            while !isFolder(path), path != game.folder, let up = Paths.parent(path) { path = up }
            return path
        }
        guard let places = game.manifest?.folders[name], let path = try launcher(game).places.folder(places) else { throw Manifest.Failure(code: "folder-missing") }
        return path
    }

    // MARK: - Sessions

    private func startSession(_ game: Game) throws -> CatalogJSON {
        let date = now()
        let session = PlaySession(gameID: game.id, titleID: game.key, bundleID: nil, startedAt: date, lastHeartbeatAt: date, profileID: profiles.active)
        // Kept only once saved: a session the file does not have would never end.
        let updated = sessions + [session]
        try store.write("sessions", updated)
        sessions = updated
        return .string(session.id.uuidString)
    }

    private func index(of p: CatalogJSON) throws -> Int {
        guard let id = p["session"]?.stringValue.flatMap(UUID.init), let index = sessions.lastIndex(where: { $0.id == id && $0.isActive }) else { throw Manifest.Failure(code: "session") }
        return index
    }

    private func beat(_ p: CatalogJSON) throws -> CatalogJSON {
        sessions[try index(of: p)].lastHeartbeatAt = now()
        try store.write("sessions", sessions)
        return .null
    }

    private func endSession(_ p: CatalogJSON) throws -> CatalogJSON {
        // `idle`: how long ago the game was last seen, when its end is only known later.
        let index = try index(of: p)
        let date = max(sessions[index].startedAt, now().addingTimeInterval(-max(0, p["idle"]?.double ?? 0)))
        sessions[index].lastHeartbeatAt = date
        sessions[index].endedAt = date
        try store.write("sessions", sessions)
        let session = sessions[index]
        let game = games.first { $0.id == session.gameID }
        let end = ending(game, code: p["code"]?.int, closed: p["closed"]?.boolValue ?? false)
        return ["id": .string(session.gameID.uuidString), "name": .text(game?.name), "seconds": .number((session.duration ?? 0).rounded()),
                "total": .number(history.totalDuration(for: session.gameID).rounded()), "crashed": .bool(end.crashed), "message": .text(end.message)]
    }

    /// How a game ended, in its own words when its manifest has some for that code.
    private func ending(_ game: Game?, code: Int?, closed: Bool) -> (crashed: Bool, message: String?) {
        if closed || code == 0 { return (false, nil) }
        if let code, let message = game?.manifest?.exitCodes[String(code)] ?? game?.manifest?.exitCodes[String(UInt32(truncatingIfNeeded: code))] {
            return message == "ok" ? (false, nil) : (true, message)
        }
        return (true, nil)
    }

    private func endPrepare(_ p: CatalogJSON) throws -> CatalogJSON {
        let game = try game(p), launcher = launcher(game), code = p["code"]?.int
        try? FileManager.default.removeItem(atPath: launcher.scratch)
        guard code == 0 else {
            return ["done": false, "message": .text(ending(game, code: code, closed: false).message), "code": code.map { .number($0) } ?? .null]
        }
        let stamp = launcher.stamp
        _ = try keep(game) { $0.preparedFor = stamp }
        let after = self.launcher(game)
        // Ended well, but what it says it leaves is not there: the page names it rather than a code 0.
        let missing = (game.manifest?.prepare?.done ?? []).compactMap { text -> String? in
            guard let path = (try? after.places.fill(text)) ?? nil else { return text }
            return FileManager.default.fileExists(atPath: path) ? nil : Paths.parts(path).last ?? path
        }
        return ["done": .bool(!after.needsPrepare), "message": .null, "code": 0, "missing": .list(after.needsPrepare ? missing : [])]
    }

    // MARK: - Settings

    func settingsPage() -> CatalogJSON {
        let values = draft.values
        return ["categories": .array(SettingsCategory.groups.flatMap { group in
            group.categories.filter(SettingRow.categories.contains).map { category -> CatalogJSON in
                let rows = settingRows.filter { SettingsCategory(section: $0.section) == category }
                func level(_ sections: [SettingsSection]) -> CatalogJSON { .array(rows.filter { sections.contains($0.section) }.map { $0.json(values, saved: settings) }) }
                return ["id": .string(category.rawValue), "group": .text(group.heading), "icon": .string(category.sections.first?.icon.rawValue ?? ""),
                        "rows": level(category.inlineSections),
                        "subjects": .array(category.subjects.filter { s in rows.contains { $0.section == s } }.map { section in
                            ["id": .string(section.rawValue), "title": .string(section == .look ? "Advanced" : section.titleKey), "rows": level([section])]
                        })]
            }
        }), "changes": .array(draft.changes.map { ["id": .string($0.id), "before": .string($0.before), "after": .string($0.after)] }),
            "pending": .bool(draft.hasChanges), "view": view()]
    }

    private func setSetting(_ p: CatalogJSON) throws -> CatalogJSON {
        let id = try text(p, "id")
        guard let row = settingRows.first(where: { $0.id == id }), row.set(&draft.values, p["value"] ?? .null) else { throw Manifest.Failure(code: "value") }
        return settingsPage()
    }

    private func restartDraft(trying values: AppSettings? = nil) {
        draft = AppSettingsDraft(settings, fields: settingRows.map(\.field))
        if let values { draft.values = values }
    }

    /// With an `id`, saves that setting alone (the guide opened from Settings): the others stay tried, not saved.
    private func saveSettings(_ p: CatalogJSON) throws -> CatalogJSON {
        let tried = draft.displayed(over: settings, previewsOnly: false)
        var next = tried
        if let id = p["id"]?.stringValue {
            next = settings
            guard let row = settingRows.first(where: { $0.id == id }), row.set(&next, row.get(tried)) else { throw Manifest.Failure(code: "value") }
        }
        try store.write("settings", next)
        settings = next
        restartDraft(trying: tried)
        return settingsPage()
    }

    private func resetSection(_ p: CatalogJSON) throws -> CatalogJSON {
        guard let section = p["section"]?.stringValue.flatMap(SettingsSection.init), SettingsReset.canReset(section) else { throw Manifest.Failure(code: "value") }
        draft.values = SettingsReset.resetShared(section, in: draft.values)
        return settingsPage()
    }

    /// Where the player is, kept without going through Settings.
    private func remember(_ p: CatalogJSON) throws -> CatalogJSON {
        if let home = p["home"]?.stringValue.flatMap(StartScreen.init) { settings.lastHome = home }
        if let id = p["game"]?.stringValue.flatMap(UUID.init) { settings.lastSelectedGameID = id }
        if let sort = p["sort"]?.stringValue.flatMap(LibrarySort.init) { settings.librarySort = sort }
        try store.write("settings", settings)
        // The draft follows, with what is being tried on top.
        restartDraft(trying: draft.displayed(over: settings, previewsOnly: false))
        return .null
    }

    // MARK: - Profiles

    private func activeProfile() throws -> LocalProfile {
        if let profile { return profile }
        let first = LocalProfile(name: "Oort", look: .init(settings))
        var updated = profiles
        updated.list.append(first)
        let reassigned = Self.sessions(sessions, joining: first.id)
        updated.active = first.id
        try store.write(("profiles", updated), ("sessions", reassigned))
        (profiles, sessions) = (updated, reassigned)
        return first
    }

    /// What was played before anyone had a profile belongs to the first one.
    private static func sessions(_ sessions: [PlaySession], joining first: UUID) -> [PlaySession] {
        sessions.map { s in
            s.profileID != nil ? s : PlaySession(id: s.id, gameID: s.gameID, titleID: s.titleID, bundleID: s.bundleID, startedAt: s.startedAt,
                                                 endedAt: s.endedAt, lastHeartbeatAt: s.lastHeartbeatAt, profileID: first)
        }
    }

    private func keepProfile(_ profile: LocalProfile) throws {
        guard let index = profiles.list.firstIndex(where: { $0.id == profile.id }) else { throw Manifest.Failure(code: "profile-missing") }
        profiles.list[index] = profile
        try store.write("profiles", profiles)
    }

    private func profileList() -> CatalogJSON {
        ["active": .text(profiles.active?.uuidString), "list": .array(profiles.list.map { p in
            ["id": .string(p.id.uuidString), "name": .string(p.name), "locked": .bool(p.isLocked), "favorites": .number(p.favorites.count)]
        })]
    }

    private func addProfile(_ name: String) throws -> CatalogJSON {
        _ = try activeProfile()
        guard name.count <= 40 else { throw Manifest.Failure(code: "param-name") }
        profiles.list.append(LocalProfile(name: name, look: .init(AppSettings())))
        try store.write("profiles", profiles)
        return profileList()
    }

    private func selectProfile(_ p: CatalogJSON) throws -> CatalogJSON {
        guard let id = p["profile"]?.stringValue.flatMap(UUID.init), let next = profiles.list.first(where: { $0.id == id }) else { throw Manifest.Failure(code: "profile-missing") }
        if next.isLocked, !next.matchesPIN(p["pin"]?.stringValue ?? "") { throw Manifest.Failure(code: "pin") }
        var updatedProfiles = profiles
        var updatedSettings = settings
        if let current = updatedProfiles.list.firstIndex(where: { $0.id == profiles.active }) {
            updatedProfiles.list[current].look = .init(settings)
        }
        updatedProfiles.active = id
        next.look.apply(to: &updatedSettings)
        try store.write(("profiles", updatedProfiles), ("settings", updatedSettings))
        (profiles, settings) = (updatedProfiles, updatedSettings)
        restartDraft()
        scan()
        return profileList()
    }

    private func renameProfile(_ p: CatalogJSON) throws -> CatalogJSON {
        let name = try text(p, "name")
        guard name.count <= 40, var one = profiles.list.first(where: { $0.id.uuidString == p["profile"]?.stringValue }) else { throw Manifest.Failure(code: "param-name") }
        one.rename(to: name)
        try keepProfile(one)
        return profileList()
    }

    private func setPIN(_ p: CatalogJSON) throws -> CatalogJSON {
        var me = try activeProfile()
        if me.isLocked, !me.matchesPIN(p["old"]?.stringValue ?? "") { throw Manifest.Failure(code: "pin") }
        guard me.setPIN(p["pin"]?.stringValue) else { throw Manifest.Failure(code: "pin-shape") }
        try keepProfile(me)
        return profileList()
    }

    // MARK: - Sounds, prompts

    /// A 16-bit WAV, as text. Silent events have none.
    private func sound(_ p: CatalogJSON) throws -> CatalogJSON {
        let figure = p["figure"]?.stringValue.flatMap(OortSynth.Figure.init) ?? .rise
        guard let event = p["event"]?.stringValue.flatMap(SoundPackEvent.init), let synth = OortSynth(pack: p["pack"]?.stringValue ?? "oort") else { throw Manifest.Failure(code: "sound") }
        return .text(synth.wav(event, step: p["step"]?.int ?? 0, notes: figure.notes, octave: p["octave"]?.int ?? 0)?.base64EncodedString())
    }

    /// The names of the buttons, for every way to name them, and the keys of a keyboard.
    private func prompts() -> CatalogJSON {
        func table(_ style: ButtonNameStyle, _ pad: ConnectedPad) -> CatalogJSON {
            .object(Dictionary(uniqueKeysWithValues: PromptButton.allCases.map { ($0.rawValue, .string(ButtonPrompts.label($0, style: style, connected: pad))) }))
        }
        // On a Mac, View is a PlayStation controller's touchpad. Here it is its Create button (the touchpad works too).
        var playstation = table(.playstation, .playstation)
        if case .object(var names) = playstation {
            names["view"] = "Create"
            playstation = .object(names)
        }
        return ["nintendo": table(.nintendo, .nintendo), "xbox": table(.xbox, .xbox), "playstation": playstation]
    }
}

private extension SettingsSection {
    /// The title before translation, which the window does.
    var titleKey: String { rawValue == "look" ? "Advanced" : title }
}
