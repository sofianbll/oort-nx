import Foundation
import XCTest
import OortLibrary
@testable import OortCompanion

final class ManifestTests: XCTestCase {
    func testTheSDKShapesRead() throws {
        // Shapes of the SDK's examples (MIT), shortened, with a key newer than the schema.
        let m = try Manifest(Data(#"""
        {"format":1,"repo":"a/b","inputs":[{"id":"disc1","label":"Disc 1","role":"disc","formats":[{"type":"file","extensions":["ISO"]}],"check":{"ids":["SLUS-1"]}},
        {"id":"dlc1","label":"DLC","role":"dlc","optional":true,"formats":[{"type":"file"}]}],
        "prepare":{"program":["p.exe"],"args":["--d={input:disc1}"],"timeout":10800,"options":[{"id":"l","label":"L","args":["-a"],"license":{"name":"N","url":"https://x"},"default":true}]},
        "start":{"program":["bin/g.exe","g"],"args":["--iso","{input:disc1}"]},
        "config":[{"format":"toml","file":[{"path":"{install}/a.toml","if":"{install}/portable.txt"},{"path":"{documents}/a.toml"}],"ensure":{"a":"\"b\""}}],
        "settings":[{"id":"s","label":"S","in":"args","choices":[{"label":"x","args":[]},{"label":"y","args":["--y"]}]}],"exit_codes":{"1":"ok"}}
        """#.utf8))
        XCTAssertEqual(m.inputs.map(\.id), ["disc1", "dlc1"])
        XCTAssertEqual(m.inputs[0].formats[0].extensions, ["iso"])
        XCTAssertTrue(m.inputs[0].unchecked)
        XCTAssertEqual(m.configs[0].id, "main")
        XCTAssertEqual(m.settings[0].within, "args")
        XCTAssertEqual(m.prepare?.options.first?.startsOn, false, "only the player accepts a licence")
        XCTAssertFalse(m.inputs.contains(where: \.placed))
    }

    func testTheOldGameFieldReadsAsInputs() throws {
        let m = try Manifest(Data(#"{"format":1,"game":{"kind":"iso_or_folder","label":"L","check":{"file":"a"},"update":{"into":"u","label":"U","optional":true}}}"#.utf8))
        XCTAssertEqual(m.inputs.map(\.id), ["game", "update"])
        XCTAssertEqual(m.inputs[0].formats.map(\.isFolder), [false, true])
        XCTAssertEqual(m.inputs[0].checkFile, "a")
        XCTAssertEqual(m.inputs[1].into, "u")
        XCTAssertTrue(m.inputs[1].placed && m.inputs[1].optional, "an optional file that is not placed does not stop the game")
    }

    func testOtherFormatsAndBrokenFilesAreRefused() {
        func code(_ text: String) -> String? {
            do { _ = try Manifest(Data(text.utf8)); return nil } catch { return (error as? Manifest.Failure)?.code }
        }
        XCTAssertEqual(code(#"{"format":2}"#), "manifest-format")
        XCTAssertEqual(code("{"), "manifest-json")
        XCTAssertEqual(code("[]"), "manifest-json")
        XCTAssertNil(code("\u{feff}{\"format\":1}"))
    }

    func testAGameOfASeriesAsksForItsOwnFilesAndTheSharedOnes() throws {
        let m = try Manifest(Data(#"{"format":1,"inputs":[{"id":"d1","label":""},{"id":"d2","label":""},{"id":"all","label":""}],"games":[{"id":"a","name":"A","inputs":["d1"]},{"id":"b","name":"B","inputs":["d2"]}]}"#.utf8))
        XCTAssertEqual(m.inputs(for: "a", picked: [:]).map(\.id), ["d1", "all"])
        XCTAssertEqual(m.inputs(for: "b", picked: [:]).map(\.id), ["d2", "all"])
    }

    func testAKeyIsAskedForOnlyWithTheFormatThatNeedsIt() throws {
        let folder = scratch("key")
        let file = folder + "/a.nsp"
        FileManager.default.createFile(atPath: file, contents: Data())
        let m = try Manifest(Data(#"{"format":1,"inputs":[{"id":"game","label":"","formats":[{"type":"folder"},{"type":"file","extensions":["nsp"],"requires":["keys"]}]},{"id":"keys","label":"","role":"key","shared":"switch.prod-keys"}]}"#.utf8))
        XCTAssertEqual(m.inputs(for: nil, picked: [:]).map(\.id), ["game"])
        XCTAssertEqual(m.inputs(for: nil, picked: ["game": folder]).map(\.id), ["game"])
        XCTAssertEqual(m.inputs(for: nil, picked: ["game": file]).map(\.id), ["game", "keys"])
    }
}

final class PlacesTests: XCTestCase {
    #if os(Windows)
    func testConfigRootsDoNotAuthorizeDistinctDirectorySpellings() {
        let chosen = Places(install: "C:/Games/Café")
        XCTAssertTrue(chosen.mayWrite("c:/Games/Café/a.toml"))
        XCTAssertFalse(chosen.mayWrite("C:/Games/CAFÉ/a.toml"))
        XCTAssertFalse(chosen.mayWrite("C:/Games/Cafe\u{301}/a.toml"))
    }
    #endif

    private func places(_ install: String = "/g") -> Places {
        var p = Places(install: install, documents: "/d", local: "/l", config: "/c", home: "/h")
        p.inputs = ["game", "dlc"]
        p.picked = ["game": "/copies/a {home}.iso"]
        return p
    }

    func testPlaceholdersFillOnceAndDropWhatWasNotPicked() throws {
        let p = places()
        XCTAssertEqual(try p.fill("--iso={input:game}"), "--iso=/copies/a {home}.iso")
        XCTAssertEqual(try p.fill("{game}"), "/copies/a {home}.iso")
        XCTAssertEqual(try p.fill("{data}/x {other} {"), "/g/recompdata/x {other} {")
        XCTAssertNil(try p.fill("--dlc={input:dlc}"))
        XCTAssertThrowsError(try p.fill("{input:nope}"))
        XCTAssertEqual(try p.fill(["a", "--dlc={input:dlc}"]), ["a"])
    }

    func testWritingStaysInTheFormatsPlaces() {
        let p = places("/games/one")
        XCTAssertTrue(p.mayWrite("/games/one/a.toml"))
        XCTAssertTrue(p.mayWrite("/d/Game/a.ini"))
        XCTAssertFalse(p.mayWrite("/games/two/a.toml"))
        XCTAssertFalse(p.mayWrite("/games/one-more/a.toml"))
        XCTAssertFalse(p.mayWrite("/games/one/../two/a.toml"))
        XCTAssertFalse(p.mayWrite("a.toml"))
        XCTAssertFalse(Places(install: "/games/one", home: "/").mayWrite("/etc/hosts"))
    }

    func testAProgramIsAFileInsideTheGame() throws {
        let folder = scratch("program"), game = folder + "/game"
        try FileManager.default.createDirectory(atPath: game + "/bin", withIntermediateDirectories: true)
        for path in [game + "/bin/run", folder + "/outside"] { FileManager.default.createFile(atPath: path, contents: Data("x".utf8)) }
        let p = places(game)
        XCTAssertNotNil(p.program(["missing", "bin/run"]))
        XCTAssertNotNil(p.program(["bin\\run"]), "a manifest may write Windows separators")
        for bad in ["bin", "missing", "../outside", "/bin/sh", "C:\\Windows\\System32\\cmd.exe", "C:run"] { XCTAssertNil(p.program([bad]), bad) }
        #if !os(Windows)
        try FileManager.default.createSymbolicLink(atPath: game + "/link", withDestinationPath: folder + "/outside")
        XCTAssertNil(p.program(["link"]), "a link out of the folder is not the game's program")
        #endif
    }

    func testConfigCanCreateAFileButNotThroughALinkOutsideTheGame() throws {
        let root = scratch("config"), game = root + "/game", outside = root + "/outside"
        for path in [game, outside] {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        }
        let places = Places(install: game)
        XCTAssertEqual(try places.configURL(game + "/new/a.toml").lastPathComponent, "a.toml")
        #if !os(Windows)
        try FileManager.default.createSymbolicLink(atPath: game + "/linked", withDestinationPath: outside)
        XCTAssertThrowsError(try places.configURL(game + "/linked/new/a.toml"))
        #endif
    }

    func testTheFolderAboveStopsAtTheTop() {
        XCTAssertEqual(Paths.parent("C:/Games/One"), "C:/Games")
        XCTAssertEqual(Paths.parent("C:/Games"), "C:/")
        XCTAssertNil(Paths.parent("C:/"))
        XCTAssertNil(Paths.parent("C:"))
        XCTAssertEqual(Paths.parent("/a/b"), "/a")
        XCTAssertEqual(Paths.parent("/a"), "/")
        XCTAssertNil(Paths.parent("/"))
        XCTAssertEqual(Paths.rooted("d:"), "d:/")
        XCTAssertEqual(Paths.rooted("/d:"), "/d:")
        XCTAssertEqual(["C:", "C:/", "C:\\"].map(Paths.real), ["C:/", "C:/", "C:/"])
    }

    func testSystemVariablesAreNeverSet() {
        for name in ["MYRECOMP_DATA", "SDL_VIDEODRIVER", "_x"] { XCTAssertTrue(Places.mayName(name), name) }
        for name in ["PATH", "Path", "LD_PRELOAD", "DYLD_INSERT_LIBRARIES", "RECOMPLAUNCHER_DATA", "1A", "A-B", "", "TEMP", "É"] {
            XCTAssertFalse(Places.mayName(name), name)
        }
    }
}

final class GameFileTests: XCTestCase {
    private let toml = "# mine\nscale = 1 # keep\nname = \"a # b\"\n\n[video]\nfullscreen = false\n\n[other]\nx = 1\n"

    func testTOMLKeepsCommentsOrderAndOtherKeys() throws {
        var f = GameFile(kind: .toml, text: toml)
        XCTAssertEqual(f.value("scale"), "1")
        XCTAssertEqual(f.value("name"), "\"a # b\"")
        XCTAssertEqual(f.value("video/fullscreen"), "false")
        XCTAssertNil(f.value("fullscreen"))
        try f.set("scale", "2")
        XCTAssertEqual(f.text, toml.replacingOccurrences(of: "scale = 1", with: "scale = 2"))
        try f.set("video/vsync", "true")
        XCTAssertTrue(f.text.contains("fullscreen = false\nvsync = true\n\n[other]"))
        try f.set("new/key", "3")
        XCTAssertTrue(f.text.hasSuffix("x = 1\n\n[new]\nkey = 3\n"))
        XCTAssertThrowsError(try f.set("scale", "1\nevil = 2"))
        var empty = GameFile(kind: .toml, text: "")
        try empty.set("a", "1")
        XCTAssertEqual(empty.text, "a = 1\n")
    }

    func testINIKeepsWindowsLineEnds() throws {
        var f = GameFile(kind: .ini, text: "; c\r\n[Audio]\r\nVolume=5\r\n")
        try f.set("Audio/Volume", "7")
        XCTAssertEqual(f.text, "; c\r\n[Audio]\r\nVolume=7\r\n")
        try f.set("Audio/Mute", "0")
        XCTAssertEqual(f.text, "; c\r\n[Audio]\r\nVolume=7\r\nMute=0\r\n")
    }

    func testJSONNestsAndRefusesABrokenFile() throws {
        var f = GameFile(kind: .json, text: #"{"z":1,"a":{"b":true}}"#)
        try f.set("a/b", "false")
        XCTAssertEqual(f.value("a/b"), "false")
        XCTAssertEqual(f.value("z"), "1")
        try f.set("disc", GameFile.quoted(#"C:\a "b".iso"#, .json))
        XCTAssertEqual(f.value("disc"), #""C:\\a \"b\".iso""#)
        var broken = GameFile(kind: .json, text: "{broken")
        XCTAssertThrowsError(try broken.set("a", "1"), "a file that does not read is never replaced")
        XCTAssertEqual(broken.text, "{broken")
    }

    func testValuesCompareAndNumbersPrint() {
        let f = GameFile(kind: .toml, text: "")
        XCTAssertTrue(f.same("\"xenos\"", "xenos") && f.same("True", "true") && f.same("1.0", "1"))
        XCTAssertFalse(f.same("1", "2"))
        XCTAssertEqual(GameFile.number("%.2f", 1.5), "1.50")
        XCTAssertEqual(GameFile.number("%.2f", -0.05), "-0.05")
        XCTAssertEqual(GameFile.number("%d", 2.6), "3")
        XCTAssertEqual(GameFile.number("%g", 0.15000000000000002), "0.15")
        XCTAssertEqual(GameFile.number("%.1f px", 2), "2.0 px")
    }
}

final class CompanionTests: XCTestCase {
    private var root = ""
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() { root = scratch("companion") }
    override func tearDown() { try? FileManager.default.removeItem(atPath: root) } // ignored: best-effort fixture cleanup

    func testSecondWriterCannotReplaceSettingsItReadBeforeAnotherSave() throws {
        let first = try Store(folder: root), stale = try Store(folder: root)
        XCTAssertEqual(try stale.read("settings", 0), 0)
        try first.write("settings", 42)
        XCTAssertThrowsError(try stale.write("settings", 23))
        XCTAssertEqual(try stale.read("settings", 0), 42)
        try stale.write("settings", 23)
        XCTAssertThrowsError(try first.write("settings", 10))
        XCTAssertEqual(try first.read("settings", 0), 23)
    }

    func testStaleProfileSwitchLeavesTheActiveProfileAndSettingsUntouched() throws {
        let first = try companion()
        let profiles = try ask(first, "profiles.add", ["name": "Second"])
        let active = try XCTUnwrap(profiles["active"])
        let second = try XCTUnwrap(profiles["list"].items.last?["id"])
        let stale = try companion()
        _ = try ask(first, "settings.set", ["id": "appLanguage", "value": "en"])
        _ = try ask(first, "settings.save")
        XCTAssertEqual(code(stale, "profiles.select", ["profile": second]), "disk")
        XCTAssertEqual(try ask(stale, "profiles")["active"], active)
        let reopened = try companion()
        XCTAssertEqual(try ask(reopened, "profiles")["active"], active)
        XCTAssertEqual(try ask(reopened, "hello")["view"]?["language"], "en")
    }

    func testStoreKeepsInvalidJSONAndRefusesToReplaceADirectory() throws {
        let store = try Store(folder: root)
        let invalid = Data("not JSON".utf8)
        let path = URL(fileURLWithPath: root).appendingPathComponent("settings.json")
        try invalid.write(to: path)
        XCTAssertEqual(try store.read("settings", 0), 0)
        let kept = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: root).first { $0.hasPrefix("settings-unreadable-") })
        XCTAssertEqual(try Data(contentsOf: path.deletingLastPathComponent().appendingPathComponent(kept)), invalid)
        try store.write("settings", 42)
        XCTAssertEqual(try store.read("settings", 0), 42)
        let blocked = path.deletingLastPathComponent().appendingPathComponent("profiles.json", isDirectory: true)
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: false)
        XCTAssertThrowsError(try store.read("profiles", 0))
        XCTAssertThrowsError(try store.write("profiles", 23))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: blocked.path), [])
    }

    // The player must see a startup failure, not an apparently empty library they might try to replace.
    func testAnUnreadableLibraryDoesNotOpenAsEmpty() throws {
        let blocked = URL(fileURLWithPath: root + "/data/library.json", isDirectory: true)
        try FileManager.default.createDirectory(at: blocked, withIntermediateDirectories: true)
        let marker = blocked.appendingPathComponent("keep")
        let original = Data("synthetic catalog".utf8)
        try original.write(to: marker)

        XCTAssertThrowsError(try companion())
        XCTAssertEqual(try Data(contentsOf: marker), original)
    }

    #if !os(Windows)
    // Saving the library must not overwrite a different file that the catalog entry links to.
    func testStoreDoesNotWriteThroughACatalogLink() throws {
        let store = try Store(folder: root + "/data")
        let target = URL(fileURLWithPath: root + "/untouched.json")
        let original = Data("42".utf8)
        try original.write(to: target)
        let link = URL(fileURLWithPath: root + "/data/library.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        XCTAssertThrowsError(try store.write("library", Shelf()))
        XCTAssertEqual(try Data(contentsOf: target), original)
    }

    // A save that cannot stage its new file must leave the saved file as it was, not cut to nothing.
    func testStoreKeepsTheSavedFileWhenTheNewOneCannotBeStaged() throws {
        let folder = root + "/data"
        let store = try Store(folder: folder)
        try store.write("settings", 42)
        let path = URL(fileURLWithPath: folder + "/settings.json")
        let saved = try Data(contentsOf: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) } // ignored: lets tearDown remove the fixture
        try XCTSkipIf(FileManager.default.isWritableFile(atPath: folder), "folder permissions do not bind this user")

        XCTAssertThrowsError(try store.write("settings", 23))
        XCTAssertEqual(try Data(contentsOf: path), saved)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        XCTAssertEqual(try store.read("settings", 0), 42)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder).filter { $0.hasPrefix(".catalog-stage-") }, [])
    }
    #endif

    private func companion() throws -> Companion {
        try Companion(.init(data: root + "/data", system: "linux", home: root + "/home", documents: root + "/docs",
                            local: root + "/local", config: root + "/config", languages: ["fr-FR"]), now: { [unowned self] in clock })
    }

    private func ask(_ c: Companion, _ method: String, _ params: CatalogJSON = [:]) throws -> CatalogJSON {
        let line = String(decoding: try JSONEncoder().encode(["id": 7, "method": .string(method), "params": params] as CatalogJSON), as: UTF8.self)
        let reply = try JSONDecoder().decode(CatalogJSON.self, from: Data(c.answer(line).utf8))
        XCTAssertEqual(reply["id"]?.int, 7)
        if let error = reply["error"]?.stringValue { throw Manifest.Failure(code: error) }
        return reply["result"] ?? .null
    }

    private func code(_ c: Companion, _ method: String, _ params: CatalogJSON = [:]) -> String? {
        do { _ = try ask(c, method, params); return nil } catch { return (error as? Manifest.Failure)?.code }
    }

    /// A game as a player unzips one, with a program that is only a file.
    @discardableResult
    private func install(_ name: String, _ manifest: String, programs: [String] = ["run"]) throws -> String {
        let folder = root + "/games/" + name
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try Data(manifest.utf8).write(to: URL(fileURLWithPath: folder + "/recomplauncher.json"))
        for p in programs { FileManager.default.createFile(atPath: folder + "/" + p, contents: Data("x".utf8)) }
        return folder
    }

    private func only(_ c: Companion) throws -> CatalogJSON {
        let list = try ask(c, "library.rescan")["games"].items
        XCTAssertEqual(list.count, 1)
        return ["id": list[0]["id"] ?? .null]
    }

    func testGameLinksDoNotNeedTheProjectList() throws {
        try install("Made up game", #"{"format":1,"repo":"example/invented-game","start":{"program":["run"]}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        XCTAssertEqual(code(c, "catalog"), "method")
        XCTAssertEqual(try ask(c, "game.link", ["url": "https://github.com/example/invented-game"]), true)
        XCTAssertEqual(try ask(c, "game.link", ["url": "https://github.com/other/unlisted"]), false)
    }

    // Sort and filter replaced two tabs: whoever opened on one of them still finds the same games, from All games.
    func testAFormerStartingTabOpensAllGamesWithItsHistory() throws {
        for (saved, tab, played) in [("Recently played", "All games", "Already played"), ("Not played yet", "All games", "Not played yet"),
                                     ("Favorites", "Favorites", "All games"), ("Cloud", "Cloud", "All games")] {
            try FileManager.default.createDirectory(atPath: root + "/data", withIntermediateDirectories: true)
            try Data(#"{"startingTab":"\#(saved)"}"#.utf8).write(to: URL(fileURLWithPath: root + "/data/settings.json"))
            let c = try companion()
            let view = try ask(c, "hello")["view"]
            XCTAssertEqual([view?["startingTab"], view?["played"]], [.string(tab), .string(played)], saved)
            // Settings names the choice kept, and nothing is rewritten before the player changes it.
            func row() throws -> CatalogJSON? {
                try ask(c, "settings")["categories"].items.flatMap { $0["rows"].items + $0["subjects"].items.flatMap { $0["rows"].items } }.first { $0["id"] == "startingTab" }
            }
            let offered = ["All games", "Installed", "Favorites"], former = tab == "All games"
            XCTAssertEqual(try row()?["options"].items.compactMap { $0["label"]?.stringValue }, offered + (former ? [played] : []), saved)
            XCTAssertEqual(try row()?["pending"], false)
            _ = try ask(c, "settings.set", ["id": "startingTab", "value": "Installed"])
            let after = try ask(c, "settings.save")["view"]
            XCTAssertEqual([after?["startingTab"], after?["played"]], ["Installed", "All games"])
            XCTAssertEqual(try row()?["options"].items.compactMap { $0["value"]?.stringValue }, offered, "a former tab is not offered again")
        }
    }

    func testGamesShownNarrowsAnyTabByHistory() throws {
        for name in ["Amber", "Birch", "Cedar"] { try install(name, #"{"format":1,"start":{"program":["run"]}}"#) }
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        func names(_ p: CatalogJSON) throws -> [String] { try ask(c, "library", p)["games"].items.compactMap { $0["name"]?.stringValue } }
        let games = try ask(c, "library", ["sort": "name"])["games"].items
        for game in games.prefix(2) { _ = try ask(c, "game.favorite", ["id": game["id"] ?? .null, "on": true]) }
        _ = try ask(c, "session.end", ["session": try ask(c, "session.start", ["id": games[0]["id"] ?? .null]), "code": 0])
        XCTAssertEqual(try names(["sort": "name", "played": "All games"]), ["Amber", "Birch", "Cedar"])
        XCTAssertEqual(try names(["sort": "name", "played": "Already played"]), ["Amber"])
        XCTAssertEqual(try names(["sort": "name", "played": "Not played yet"]), ["Birch", "Cedar"])
        XCTAssertEqual(try names(["tab": "Favorites", "sort": "name", "played": "Not played yet"]), ["Birch"])
        XCTAssertEqual(try names(["tab": "Recently played", "sort": "recent"]), ["Amber"], "Activity still asks for the last games")
    }

    // The page offers the mods folder a game declares, says when it is not there yet, and says nothing of one it does not declare.
    func testTheModsFolderIsTheOneTheGameDeclares() throws {
        let folder = try install("Quiet Harbour", #"""
        {"format":1,"start":{"program":["run"]},
         "folders":{"mods":[{"path":"{install}/portable","if":"{install}/portable.txt"},{"path":"{data}/mods"}],"logs":[{"path":"{install}"}]}}
        """#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c), named = merged(id, ["name": "mods"]), mods = folder + "/recompdata/mods"
        XCTAssertEqual(try ask(c, "game", id)["mods"], ["folder": .string(system(mods)), "found": false])
        try FileManager.default.createDirectory(atPath: mods, withIntermediateDirectories: true)
        XCTAssertEqual(try ask(c, "game", id)["mods"], ["folder": .string(system(mods)), "found": true])
        XCTAssertEqual(try ask(c, "game.folder", named).stringValue, system(mods))
        FileManager.default.createFile(atPath: folder + "/portable.txt", contents: Data())
        XCTAssertEqual(try ask(c, "game", id)["mods"], ["folder": .string(system(folder + "/portable")), "found": false], "the condition is read each time")
        XCTAssertEqual(try ask(c, "game.folder", merged(id, ["name": "logs"])).stringValue, system(folder), "the game's own folder is inside it")
    }

    func testAGameWithoutAModsFolderDeclaresNone() throws {
        try install("Quiet Harbour", #"{"format":1,"start":{"program":["run"]}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertEqual(try ask(c, "game", id)["mods"], false)
        XCTAssertEqual(code(c, "game.folder", merged(id, ["name": "mods"])), "folder-missing")
        // Nor does a program, which has no manifest.
        let program = root + "/lamp"
        FileManager.default.createFile(atPath: program, contents: Data())
        let other = try companion()
        let added = try ask(other, "programs.add", ["program": .string(program), "name": "Lamp"])
        XCTAssertEqual(try ask(other, "game", ["id": added["added"] ?? .null])["mods"], false)
    }

    // "No mods" is only said of a manifest that says so: one that cannot be read, or that declares mods whose folder is not known, says nothing.
    func testAGameWhoseModsAreNotKnownSaysNothingOfThem() throws {
        try install("Quiet Harbour", "{}")
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        for manifest in ["{ not json", #"{"format":2}"#, #"{"format":1,"start":{"program":["run"]},"mods":{"loader":"any"}}"#,
                         #"{"format":1,"start":{"program":["run"]},"folders":{"mods":[{"path":"{install}/a","if":"{install}/not-there"}]}}"#] {
            try install("Quiet Harbour", manifest)
            XCTAssertNil(try ask(c, "game", only(c))["mods"], manifest)
        }
    }

    // A manifest comes from the internet: a named folder never opens a place outside the game, nor a server's.
    func testANamedFolderStaysInTheGame() throws {
        for path in ["/outside/mods", "/games"] { try FileManager.default.createDirectory(atPath: root + path, withIntermediateDirectories: true) }
        let places = ["{install}/../../outside/mods", "{home}/mods", root + "/outside/mods", root + "/games/Quiet Harbour 2", #"\\\\server\\share"#, "mods", "{install}/link/mods", "{nowhere}/mods"]
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        for place in places {
            let folder = try install("Quiet Harbour", #"{"format":1,"start":{"program":["run"]},"folders":{"mods":[{"path":""# + place + #""}]}}"#)
            // ignored: made once, and refused on a Windows that keeps links for administrators
            try? FileManager.default.createSymbolicLink(atPath: folder + "/link", withDestinationPath: root + "/outside")
            #if os(Windows)
            if place.contains("link"), !FileManager.default.fileExists(atPath: folder + "/link/mods") { continue }
            #endif
            let id = try only(c)
            XCTAssertNil(try ask(c, "game", id)["mods"], place)
            XCTAssertEqual(code(c, "game.folder", merged(id, ["name": "mods"])), "folder-missing", place)
        }
        // Nothing outside is even looked for to choose between two places.
        try install("Quiet Harbour", #"{"format":1,"folders":{"mods":[{"path":"{install}/a","if":"{install}/../../outside"},{"path":"{install}/b"}]}}"#)
        XCTAssertEqual(try ask(c, "game", only(c))["mods"]?["folder"]?.stringValue, system(root + "/games/Quiet Harbour/b"))
    }

    // A listed licence must not open a local file or an unencrypted page on the player's computer.
    func testDeclaredLicenseMustBeHTTPS() throws {
        try install("Licences", #"""
        {"format":1,"prepare":{"options":[
          {"id":"local","license":{"name":"Local","url":"file:///fixture/license.txt"}},
          {"id":"http","license":{"name":"HTTP","url":"http://example.test/license"}},
          {"id":"https","license":{"name":"HTTPS","url":"https://example.test/license"}}
        ]}}
        """#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        XCTAssertEqual(try ask(c, "game.link", ["url": "file:///fixture/license.txt"]), false)
        XCTAssertEqual(try ask(c, "game.link", ["url": "http://example.test/license"]), false)
        XCTAssertEqual(try ask(c, "game.link", ["url": "https://example.test/license"]), true)
    }

    private func merged(_ a: CatalogJSON, _ b: CatalogJSON) -> CatalogJSON {
        guard case .object(let x) = a, case .object(let y) = b else { return a }
        return .object(x.merging(y) { $1 })
    }

    func testEveryLineGetsOneLine() throws {
        let c = try companion()
        for line in ["nonsense", "{}", "[]", #"{"id":1,"method":"nope"}"#, "\u{0}"] {
            let reply = c.answer(line)
            XCTAssertFalse(reply.contains("\n"))
            XCTAssertNotNil(try? JSONDecoder().decode(CatalogJSON.self, from: Data(reply.utf8)))
        }
    }

    func testAGameIsFoundPlannedAndItsSettingsFileWritten() throws {
        let folder = try install("One", #"""
        {"format":1,"name":"One Recomp","repo":"a/one","inputs":[{"id":"game","label":"copy","formats":[{"type":"file","extensions":["iso"]}]},{"id":"dlc","label":"dlc","optional":true,"formats":[{"type":"file"}]}],
        "start":{"program":["run.exe","run"],"args":["--iso","{input:game}","--dlc={input:dlc}"],"env":{"ONE_DATA":"{data}","PATH":"/evil"}},
        "config":[{"format":"toml","file":[{"path":"{install}/one.toml"}],"game_path":"disc","ensure":{"vsync":"true"},"always":{"mode":"\"oort\""},"new":{"scale":"2"}}],
        "settings":[{"id":"scale","label":"Scale","choices":[{"label":"1x","set":{"scale":"1"}},{"label":"2x","set":{"scale":"2"}}],"defaults":{"scale":"1"}},
        {"id":"intro","label":"Intro","in":"args","choices":[{"label":"Play","args":[]},{"label":"Skip","args":["--no-intro"]}]},
        {"id":"sens","label":"Sens","in":"args","slider":{"min":0,"max":2,"step":0.5,"format":"%.1f","args":["--sens","{value}"]}}],
        "exit_codes":{"3":"Wrong copy."}}
        """#)
        let c = try companion()
        XCTAssertEqual(code(c, "folders.add", ["path": .string(root + "/nowhere")]), "folder-missing")
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertEqual(try ask(c, "game", id)["state"], "inputs")
        XCTAssertEqual(code(c, "launch.plan", id), "inputs-missing")

        let copy = root + "/my copy.iso"
        FileManager.default.createFile(atPath: copy, contents: Data())
        XCTAssertEqual(code(c, "game.input", merged(id, ["input": "game", "path": .string(folder)])), "input-kind")
        _ = try ask(c, "game.input", merged(id, ["input": "game", "path": .string(copy)]))
        XCTAssertEqual(code(c, "game.input", merged(id, ["input": "dlc", "path": .string(copy)])), "input-twice")

        let plan = try ask(c, "launch.plan", id)
        let real = system(Paths.real(copy))
        XCTAssertEqual(plan["args"].strings, ["--iso", real], "the file that was not picked is left out whole")
        XCTAssertTrue(plan["program"]?.stringValue?.hasSuffix(system("/One/run")) == true)
        XCTAssertEqual(plan["env"]?["ONE_DATA"]?.stringValue, system(folder + "/recompdata"))
        XCTAssertNil(plan["env"]?["PATH"])
        XCTAssertEqual(plan["env"]?["RECOMPLAUNCHER"], "1")
        let written = try String(contentsOfFile: folder + "/one.toml", encoding: .utf8)
        for line in ["scale = 2", "vsync = true", "mode = \"oort\"", "disc = \"\(real.replacingOccurrences(of: "\\", with: "\\\\"))\""] { XCTAssertTrue(written.contains(line), line) }

        // Changes: one in the file, two on the command line.
        var page = try ask(c, "game.setting", merged(id, ["setting": "scale", "value": 0]))
        XCTAssertEqual(page["settings"].items[0]["value"]?.int, 0)
        XCTAssertTrue(try String(contentsOfFile: folder + "/one.toml", encoding: .utf8).contains("scale = 1"))
        _ = try ask(c, "game.setting", merged(id, ["setting": "intro", "value": 1]))
        page = try ask(c, "game.setting", merged(id, ["setting": "sens", "value": .number(1.5)]))
        XCTAssertEqual(page["settings"].items[2]["text"], "1.5")
        XCTAssertEqual(code(c, "game.setting", merged(id, ["setting": "sens", "value": 9])), "value")
        XCTAssertEqual(code(c, "game.setting", merged(id, ["setting": "intro", "value": 5])), "value")
        XCTAssertEqual(try ask(c, "launch.plan", id)["args"].strings, ["--iso", real, "--no-intro", "--sens", "1.5"])

        // A file the game wrote and that does not read stops the launch, and stays as it is.
        try Data([0xff, 0xfe, 0x00]).write(to: URL(fileURLWithPath: folder + "/one.toml"))
        XCTAssertEqual(code(c, "launch.plan", id), "config-unreadable")
        XCTAssertEqual(try Data(contentsOf: URL(fileURLWithPath: folder + "/one.toml")).count, 3)
    }

    func testAConfigOutsideItsPlacesIsNeverWritten() throws {
        try install("Bad", #"{"format":1,"start":{"program":["run"]},"config":[{"format":"ini","file":[{"path":"/etc/oort.ini"}],"always":{"a":"1"}}]}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        XCTAssertEqual(code(c, "launch.plan", try only(c)), "config-place")
    }

    // A manifest must not give the game environment variables reserved for Oort itself.
    func testTheLaunchPlanDoesNotPassReservedOortVariables() throws {
        try install("Environment", #"""
        {"format":1,"start":{"program":["run"],"env":{"OORT_DATA":"{install}/elsewhere","GAME_MODE":"solo"}}}
        """#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let env = try XCTUnwrap(try ask(c, "launch.plan", only(c))["env"])
        XCTAssertNil(env["OORT_DATA"])
        XCTAssertEqual(env["GAME_MODE"], "solo")
    }

    #if !os(Windows)
    func testLinkedConfigInsideTheGameIsReadButSavingOnlyReplacesTheAlias() throws {
        let folder = try install("Linked", #"""
        {"format":1,"start":{"program":["run"]},
         "config":[{"format":"toml","file":[{"path":"{install}/game.toml"}],"always":{"mode":"2"}}]}
        """#)
        let source = URL(fileURLWithPath: folder + "/original.toml")
        let alias = URL(fileURLWithPath: folder + "/game.toml")
        let original = Data("mode = 1\nkeep = true\n".utf8)
        try original.write(to: source)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: source)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        _ = try ask(c, "launch.plan", only(c))
        XCTAssertEqual(try Data(contentsOf: source), original)
        let changed = try String(contentsOf: alias, encoding: .utf8)
        XCTAssertTrue(changed.contains("mode = 2"))
        XCTAssertTrue(changed.contains("keep = true"))
    }
    #endif

    func testTheSetupStepRunsOnceForAReleaseAndAgainForTheNext() throws {
        let folder = try install("Prep", #"""
        {"format":1,"prepare":{"program":["prep"],"args":["--out","{data}/built"],"done":["{data}/built"],"options":[{"id":"sdk","label":"SDK","args":["--sdk"],"license":{"name":"L","url":"https://x"},"required":true},{"id":"win","label":"W","args":["--win"],"os":["windows"]}]},"start":{"program":["run"]}}
        """#, programs: ["run", "prep"])
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertEqual(code(c, "launch.plan", id), "prepare-first")
        XCTAssertEqual(code(c, "prepare.plan", id), "option-required", "a licence is never accepted for the player")
        _ = try ask(c, "game.option", merged(id, ["option": "sdk", "on": true]))
        let plan = try ask(c, "prepare.plan", id)
        XCTAssertEqual(plan["args"].strings.last, "--sdk")
        XCTAssertFalse(plan["args"].strings.contains("--win"), "another system's option is neither shown nor passed")
        let tmp = try XCTUnwrap(plan["env"]?["TMPDIR"]?.stringValue)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmp))
        XCTAssertEqual(try ask(c, "prepare.line", ["line": "progress 0.4 Unpacking art"]), ["value": .number(0.4), "text": "Unpacking art"])
        XCTAssertEqual(try ask(c, "prepare.line", ["line": "progress nan x"]), .null)
        XCTAssertEqual(try ask(c, "prepare.line", ["line": "hello"]), .null)

        XCTAssertEqual(try ask(c, "prepare.end", merged(id, ["code": 2]))["done"], false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: tmp))
        let short = try ask(c, "prepare.end", merged(id, ["code": 0]))
        XCTAssertEqual([short["done"], short["missing"]], [false, ["built"]], "what it says it leaves is not there, by name")
        FileManager.default.createFile(atPath: folder + "/recompdata/built", contents: Data())
        let done = try ask(c, "prepare.end", merged(id, ["code": 0]))
        XCTAssertEqual([done["done"], done["missing"]], [true, []])
        XCTAssertNotNil(try ask(c, "launch.plan", id)["program"])
        try Data("a longer program".utf8).write(to: URL(fileURLWithPath: folder + "/prep"))
        XCTAssertEqual(code(c, "launch.plan", id), "prepare-first")
    }

    func testWhatIsNotDoneIsSaid() throws {
        try install("Placed", #"{"format":1,"inputs":[{"id":"game","label":"","formats":[{"type":"file"}],"into":"game"}],"start":{"program":["run"]}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertEqual(try ask(c, "game", id)["state"], "unsupported")
        XCTAssertEqual(code(c, "launch.plan", id), "unsupported-placing")
    }

    func testFilesThePlayerCopiedIntoTheFolderMakeTheGameReady() throws {
        let folder = try install("Copied", #"""
        {"format":1,"inputs":[{"id":"game","label":"Disc","formats":[{"type":"folder"}],"into":"game","contains":["data.pak","Media"]},
        {"id":"keys","label":"Keys","role":"key","formats":[{"type":"file"}],"destination":"keys/prod.keys"},
        {"id":"tu","label":"Update","role":"update","optional":true,"formats":[{"type":"file"}],"into":"game/Content","name":"tu1.bin"}],
        "start":{"program":["run"],"args":["--root={input:game}"]}}
        """#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        var game = try ask(c, "game", id)
        XCTAssertEqual(game["state"], "unsupported")
        XCTAssertEqual(try ask(c, "library")["games"].items[0]["reason"], "placing")
        let disc = try XCTUnwrap(game["inputs"].items.first { $0["id"] == "game" })
        XCTAssertEqual(disc["place"]?["folder"], .string(system(folder + "/game")))
        XCTAssertEqual(disc["place"]?["names"], ["data.pak", "Media"])
        XCTAssertEqual(disc["place"]?["found"], false)
        XCTAssertEqual(try ask(c, "game.folder", merged(id, ["name": "input:game"])).stringValue, system(folder), "the nearest folder that is there")
        XCTAssertEqual(code(c, "game.folder", merged(id, ["name": "input:nope"])), "folder-missing")

        // Copied by hand, part by part: the disk is read each time, and only all of it counts.
        try FileManager.default.createDirectory(atPath: folder + "/game/Media", withIntermediateDirectories: true)
        XCTAssertEqual(code(c, "launch.plan", id), "unsupported-placing", "one name of two is not enough")
        FileManager.default.createFile(atPath: folder + "/game/data.pak", contents: Data())
        XCTAssertEqual(try ask(c, "game.folder", merged(id, ["name": "input:game"])).stringValue, system(folder + "/game"))
        XCTAssertEqual(code(c, "launch.plan", id), "unsupported-placing", "the keys are still to copy")
        try FileManager.default.createDirectory(atPath: folder + "/keys", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder + "/keys/prod.keys", contents: Data())
        game = try ask(c, "game", id)
        XCTAssertEqual(game["state"], "ready", "an optional file not copied does not stop the game")
        XCTAssertEqual(game["unsupported"], [])
        XCTAssertEqual(try ask(c, "launch.plan", id)["args"].strings, ["--root=" + system(folder + "/game")], "the copy stands for the file")
    }

    func testAPlaceWithoutNamesCountsWhenItHoldsSomethingAndNeverOutside() throws {
        let folder = try install("Loose", #"""
        {"format":1,"inputs":[{"id":"game","label":"Disc","formats":[{"type":"file"}],"into":"game","extract":"iso9660"},
        {"id":"out","label":"Out","formats":[{"type":"file"}],"destination":"../outside.bin"}],"start":{"program":["run"]}}
        """#)
        FileManager.default.createFile(atPath: root + "/games/outside.bin", contents: Data())
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        try FileManager.default.createDirectory(atPath: folder + "/game", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: folder + "/game/.hidden", contents: Data())
        XCTAssertEqual(try ask(c, "game", id)["inputs"].items[0]["place"]?["found"], false, "an empty folder holds nothing")
        FileManager.default.createFile(atPath: folder + "/game/SYSTEM.CNF", contents: Data())
        let game = try ask(c, "game", id)
        XCTAssertEqual(game["inputs"].items[0]["place"]?["found"], true)
        XCTAssertNil(game["inputs"].items[1]["place"], "a place outside the game's folder is never read")
        XCTAssertEqual(game["state"], "unsupported")
    }

    // The game folder itself must not make a required input look present by looking in its parent.
    func testTheGameRootIsNotAnInputDestination() throws {
        try install("Root destination", #"""
        {"format":1,"inputs":[{"id":"game","destination":"."}],
         "start":{"program":["run"],"args":["{input:game}"]}}
        """#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertNil(try ask(c, "game", id)["inputs"].items.first?["place"])
        XCTAssertEqual(code(c, "launch.plan", id), "unsupported-placing")
    }

    func testAMovedProgramIsChosenAgainAndStaysTheSameGame() throws {
        let program = root + "/old/lamp", moved = root + "/new/lamp"
        for path in [program, moved] {
            try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: path, contents: Data())
        }
        let c = try companion()
        _ = try ask(c, "programs.add", ["program": .string(program), "name": "Lamp"])
        let id = try only(c)
        _ = try ask(c, "game.favorite", merged(id, ["on": true]))
        try FileManager.default.removeItem(atPath: program)
        _ = try ask(c, "library.rescan")
        let game = try ask(c, "game", id)
        XCTAssertEqual(game["state"], "missing")
        let key = try XCTUnwrap(game["key"])
        XCTAssertEqual(try ask(c, "folders")["programs"].items[0]["found"], false)
        XCTAssertEqual(code(c, "launch.plan", id), "program-missing")
        XCTAssertEqual(code(c, "programs.relink", ["key": key, "program": .string(root + "/nowhere")]), "program-missing")
        XCTAssertEqual(code(c, "programs.relink", ["key": "unknown", "program": .string(moved)]), "program-missing")
        _ = try ask(c, "programs.relink", ["key": key, "program": .string(moved)])
        let back = try ask(c, "game", id)
        XCTAssertEqual([back["state"], back["name"], back["favorite"]], ["ready", "Lamp", true], "the same game, its name and favorite kept")
        XCTAssertEqual(try ask(c, "launch.plan", id)["program"], .string(system(Paths.real(moved))))
        XCTAssertEqual(try ask(c, "folders")["programs"].items[0]["id"], id["id"])
    }

    /// Two programs, the first one played and a favorite: what a removal could lose.
    private func twoPrograms(_ c: Companion) throws -> [CatalogJSON] {
        for name in ["lamp", "kite"] {
            FileManager.default.createFile(atPath: root + "/" + name, contents: Data("x".utf8))
            _ = try ask(c, "programs.add", ["program": .string(root + "/" + name)])
        }
        let programs = try ask(c, "folders")["programs"].items
        _ = try ask(c, "game.favorite", ["id": programs[0]["id"] ?? .null, "on": true])
        return programs
    }

    private func kept(_ c: Companion) throws -> [String] { try ask(c, "folders")["programs"].items.compactMap { $0["name"]?.stringValue } }

    private func libraryFile() throws -> Data { try Data(contentsOf: URL(fileURLWithPath: root + "/data/library.json")) }

    func testAProgramLeavesOnlyWhenItsTimeIsUp() throws {
        let c = try companion(), programs = try twoPrograms(c), key = try XCTUnwrap(programs[0]["key"]), before = try libraryFile()
        XCTAssertEqual(try ask(c, "programs.leave", ["key": key])["seconds"], 10, "ten seconds unless the player says otherwise")
        XCTAssertEqual(try libraryFile(), before, "nothing is written while it can be undone")
        XCTAssertEqual(try kept(c), ["lamp", "kite"])
        // Stopped at that moment (power, crash): the next start still has it, whole.
        let restarted = try companion()
        XCTAssertEqual(try ask(restarted, "library")["total"], 2)
        XCTAssertEqual(try ask(restarted, "game", ["id": programs[0]["id"] ?? .null])["favorite"], true)
        XCTAssertEqual(try ask(restarted, "programs.left"), .null, "a stop does not finish it later")
        // Undone: the time that runs out afterwards removes nothing.
        _ = try ask(c, "programs.stay")
        XCTAssertEqual(try ask(c, "programs.left"), .null)
        XCTAssertEqual(try libraryFile(), before)
        // Its time is up: once.
        _ = try ask(c, "programs.leave", ["key": key])
        XCTAssertEqual(try ask(c, "programs.left")["programs"].items.count, 1)
        _ = try ask(c, "programs.add", ["program": .string(root + "/lamp")])
        XCTAssertEqual(try ask(c, "programs.left"), .null, "one added again stays")
        XCTAssertEqual(try kept(c), ["kite", "lamp"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: root + "/lamp"), "the program itself is not touched")
        XCTAssertEqual(code(c, "programs.leave", ["key": "unknown"]), "program-missing")
    }

    func testTheNextRemovalFinishesTheOneBeforeAndAWindowThatStartsAgainForgetsIt() throws {
        let c = try companion(), keys = try twoPrograms(c).compactMap { $0["key"] }
        _ = try ask(c, "programs.leave", ["key": keys[0]])
        _ = try ask(c, "programs.leave", ["key": keys[1]])
        XCTAssertEqual(try kept(c), ["kite"], "the first one left, the second one waits")
        _ = try ask(c, "hello")
        XCTAssertEqual(try ask(c, "programs.left"), .null, "a page that starts again shows no time: nothing leaves behind its back")
        XCTAssertEqual(try kept(c), ["kite"])
    }

    func testTheTimeToUndoIsTheSettingAndNoneRemovesAtOnce() throws {
        let c = try companion(), keys = try twoPrograms(c).compactMap { $0["key"] }
        let page = try ask(c, "settings"), rows = page["categories"].items.first { $0["id"] == "library" }.map { $0["rows"].items + $0["subjects"].items.flatMap { $0["rows"].items } }
        let row = try XCTUnwrap(rows?.first { $0["id"] == "removeUndoDelay" })
        XCTAssertEqual(row["value"], "10")
        XCTAssertEqual(row["options"].items.map { $0["value"] }, ["0", "5", "10", "20", "30", "60"])
        _ = try ask(c, "settings.set", ["id": "removeUndoDelay", "value": "60"])
        XCTAssertEqual(try ask(c, "programs.leave", ["key": keys[0]])["seconds"], 10, "one tried and not saved is not the setting yet")
        _ = try ask(c, "programs.stay")
        _ = try ask(c, "settings.save")
        XCTAssertEqual(try ask(c, "programs.leave", ["key": keys[0]])["seconds"], 60)
        _ = try ask(c, "programs.stay")
        _ = try ask(c, "settings.set", ["id": "removeUndoDelay", "value": "0"])
        _ = try ask(c, "settings.save")
        XCTAssertEqual(try ask(c, "programs.leave", ["key": keys[0]])["seconds"], 0)
        XCTAssertEqual(try kept(c), ["kite"], "None: gone at once")
        XCTAssertEqual(code(c, "settings.set", ["id": "removeUndoDelay", "value": "7"]), "value")
    }

    func testARemovalThatCannotBeWrittenKeepsTheProgram() throws {
        let c = try companion(), programs = try twoPrograms(c), key = try XCTUnwrap(programs[0]["key"])
        for method in ["programs.left", "programs.remove"] {
            if method == "programs.left" { _ = try ask(c, "programs.leave", ["key": key]) }
            // Changed by something else since it was read: the store refuses to write over it.
            let other = try libraryFile() + Data("\n".utf8)
            try other.write(to: URL(fileURLWithPath: root + "/data/library.json"))
            XCTAssertEqual(code(c, method, ["key": key]), "disk", method)
            XCTAssertEqual(try kept(c), ["lamp", "kite"], method + ": still in the library")
            XCTAssertEqual(try ask(c, "game", ["id": programs[0]["id"] ?? .null])["favorite"], true)
            XCTAssertEqual(try libraryFile(), other, method + ": what was there is as it was")
            XCTAssertEqual(try ask(c, "programs.left"), .null, "not tried again behind the player's back")
        }
    }

    func testAFolderThatIsNotThereIsNamed() throws {
        try install("Here", #"{"format":1,"start":{"program":["run"]}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        XCTAssertEqual(try ask(c, "library")["missing"], [])
        try FileManager.default.moveItem(atPath: root + "/games", toPath: root + "/unplugged")
        let library = try ask(c, "library.rescan")
        XCTAssertEqual(library["games"].items.count, 0)
        XCTAssertEqual(library["missing"], [.string(system(root + "/games"))])
    }

    func testABrokenManifestIsShownAndSeriesSplit() throws {
        try install("Broken", "{")
        try install("Deep/v1", #"{"format":1,"repo":"a/series","start":{"program":["run"]},"games":[{"id":"a","name":"First","args":["--a"]},{"id":"b","name":"Second","args":["--b"]}]}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let games = try ask(c, "library", ["sort": "name"])["games"].items
        XCTAssertEqual(games.compactMap { $0["name"]?.stringValue }, ["Broken", "First", "Second"])
        XCTAssertEqual(games[0]["state"], "broken")
        XCTAssertEqual(try ask(c, "launch.plan", ["id": games[2]["id"] ?? .null])["args"].strings, ["--b"])
        XCTAssertEqual(code(c, "launch.plan", ["id": games[0]["id"] ?? .null]), "manifest-json")
    }

    // An oversized manifest must be reported as unreadable rather than being loaded and used to start a game.
    func testAnOversizedManifestCannotSupplyALaunchPlan() throws {
        let manifest = #"{"format":1,"start":{"program":["run"]}}"#
        let atLimit = manifest + String(repeating: " ", count: 1_048_576 - manifest.utf8.count)
        let folder = try install("Large manifest", atLimit)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        XCTAssertNotNil(try ask(c, "launch.plan", id)["program"])

        try Data((atLimit + " ").utf8).write(to: URL(fileURLWithPath: folder + "/recomplauncher.json"))
        let broken = try only(c)
        XCTAssertEqual(broken, id)
        XCTAssertEqual(try ask(c, "game", broken)["state"], "broken")
        XCTAssertEqual(code(c, "launch.plan", broken), "manifest-unreadable")
    }

    func testAProgramWithArguments() throws {
        let program = root + "/emulator", rom = root + "/A game.bin"
        for path in [program, rom] { FileManager.default.createFile(atPath: path, contents: Data()) }
        let c = try companion()
        XCTAssertEqual(code(c, "programs.add", ["program": .string(root)]), "program-missing")
        _ = try ask(c, "programs.add", ["program": .string(program), "args": #"--fullscreen --name "two words" ''"#, "target": .string(rom)])
        XCTAssertEqual(code(c, "programs.add", ["program": .string(program), "args": #"--fullscreen --name "two words" ''"#, "target": .string(rom)]), "program-known")
        let id = try only(c)
        XCTAssertEqual(try ask(c, "game", id)["name"], "A game")
        XCTAssertEqual(try ask(c, "launch.plan", id)["args"].strings, ["--fullscreen", "--name", "two words", "", system(Paths.real(rom))])
        XCTAssertNil(try ask(c, "launch.plan", id)["env"]?["RECOMPLAUNCHER"], "an ordinary program gets nothing of the format")
    }

    func testPlayTimeIsKeptThroughACutAndPerProfile() throws {
        try install("Timed", #"{"format":1,"start":{"program":["run"]},"exit_codes":{"3":"Wrong copy.","4294967295":"ok"}}"#)
        var c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        var session = try ask(c, "session.start", id)
        clock += 60
        _ = try ask(c, "session.beat", ["session": session])
        clock += 30
        var end = try ask(c, "session.end", ["session": session, "code": 3])
        XCTAssertEqual(end["seconds"]?.int, 90)
        XCTAssertEqual(end["message"], "Wrong copy.")
        XCTAssertEqual(code(c, "session.end", ["session": session]), "session", "a session ends once")

        session = try ask(c, "session.start", id)
        clock += 120
        _ = try ask(c, "session.beat", ["session": session])
        clock += 500
        c = try companion()
        XCTAssertEqual(try ask(c, "game", id)["seconds"]?.int, 210, "a cut session counts to its last beat")

        session = try ask(c, "session.start", id)
        end = try ask(c, "session.end", ["session": session, "code": -1])
        XCTAssertEqual(end["crashed"], false, "4294967295 is how Windows writes -1")
        end = try ask(c, "session.end", ["session": try ask(c, "session.start", id), "code": 9])
        XCTAssertEqual(end["crashed"], true)
        end = try ask(c, "session.end", ["session": try ask(c, "session.start", id), "code": 9, "closed": true])
        XCTAssertEqual(end["crashed"], false)

        // The first profile takes what was played before; the next starts at nothing.
        let list = try ask(c, "profiles.add", ["name": "Ana"])
        XCTAssertEqual(list["list"].items.count, 2)
        XCTAssertEqual(try ask(c, "game", id)["seconds"]?.int, 210)
        _ = try ask(c, "profiles.select", ["profile": list["list"].items[1]["id"] ?? .null])
        XCTAssertEqual(try ask(c, "game", id)["seconds"]?.int, 0)
        _ = try ask(c, "game.favorite", merged(id, ["on": true]))
        XCTAssertEqual(try ask(c, "library", ["tab": "Favorites"])["games"].items.count, 1)
        _ = try ask(c, "profiles.pin", ["pin": "1234"])
        _ = try ask(c, "profiles.select", ["profile": list["list"].items[0]["id"] ?? .null])
        XCTAssertEqual(try ask(c, "library", ["tab": "Favorites"])["games"].items.count, 0)
        XCTAssertEqual(code(c, "profiles.select", ["profile": list["list"].items[1]["id"] ?? .null, "pin": "0000"]), "pin")
        XCTAssertNil(code(c, "profiles.select", ["profile": list["list"].items[1]["id"] ?? .null, "pin": "1234"]))
        XCTAssertFalse(try String(contentsOfFile: root + "/data/profiles.json", encoding: .utf8).contains("1234"))
    }

    // A late heartbeat after a restart must not add time to a game that ended when Oort was cut off.
    func testARecoveredSessionCannotTakeAnotherHeartbeat() throws {
        try install("Interrupted", #"{"format":1,"start":{"program":["run"]}}"#)
        var c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        let session = try ask(c, "session.start", id)
        clock += 30
        _ = try ask(c, "session.beat", ["session": session])
        clock += 600

        c = try companion()
        XCTAssertEqual(code(c, "session.beat", ["session": session]), "session")
        XCTAssertEqual(try ask(c, "game", id)["seconds"], 30)
    }

    // A power cut between the first profile and its sessions must not lose what was played before it.
    func testSessionsLeftWithoutAProfileJoinTheFirstOneAtTheNextStart() throws {
        try install("Before profiles", #"{"format":1,"start":{"program":["run"]}}"#)
        var c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        func play(_ c: Companion, _ seconds: TimeInterval) throws {
            let session = try ask(c, "session.start", id)
            clock += seconds
            _ = try ask(c, "session.end", ["session": session, "code": 0])
        }
        try play(c, 60)
        let path = URL(fileURLWithPath: root + "/data/sessions.json")
        let before = try Data(contentsOf: path)
        let second = try ask(c, "profiles.add", ["name": "Ana"])["list"].items[1]["id"] ?? .null
        // As the cut leaves it: the profiles are saved, the sessions are the file from before.
        try before.write(to: path)

        c = try companion()
        XCTAssertEqual(try ask(c, "game", id)["seconds"], 60)
        XCTAssertEqual(try Data(contentsOf: path), before, "opening alone writes nothing")
        _ = try ask(c, "profiles.select", ["profile": second])
        XCTAssertEqual(try ask(c, "game", id)["seconds"], 0, "the first profile's, not the active one's")
        c = try companion()
        XCTAssertEqual(try ask(c, "game", id)["seconds"], 0, "the same at a start with another profile active")

        // The next save keeps them where they are.
        try play(c, 30)
        let saved = try JSONDecoder().decode(CatalogJSON?.self, from: Data(contentsOf: path)).items
        XCTAssertEqual(saved.compactMap { $0["profileID"]?.stringValue }.count, 2)
        XCTAssertEqual(try ask(try companion(), "game", id)["seconds"], 30)
    }

    // The window must learn that this game is not being counted, and no session may stay that the file does not have.
    func testAStartThatCannotBeSavedIsACodeAndLeavesNoSession() throws {
        try install("Uncounted", #"{"format":1,"start":{"program":["run"]},"exit_codes":{"3":"ok","4":"No disc."}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        let session = try ask(c, "session.start", id)
        clock += 60
        _ = try ask(c, "session.end", ["session": session, "code": 0])
        let path = URL(fileURLWithPath: root + "/data/sessions.json")
        let changed = try Data(contentsOf: path) + Data("\n".utf8)
        try changed.write(to: path)

        XCTAssertEqual(code(c, "session.start", id), "disk")
        XCTAssertEqual(try Data(contentsOf: path), changed, "another program's change stays")
        let game = try ask(c, "game", id)
        XCTAssertEqual(game["sessions"], 1)
        XCTAssertEqual(game["seconds"], 60)
        // How the game ended is known all the same, in its own words, and writes nothing.
        let how = { (code: Int, closed: Bool) in try self.ask(c, "session.ending", ["id": id["id"] ?? .null, "code": .number(Double(code)), "closed": .bool(closed)]) }
        XCTAssertEqual(try how(9, false), ["name": "Uncounted", "crashed": true, "message": .null])
        XCTAssertEqual(try how(4, false)["message"], "No disc.")
        XCTAssertEqual(try [how(0, false), how(3, false), how(9, true)].map { $0["crashed"] }, [false, false, false])
        XCTAssertEqual(try Data(contentsOf: path), changed)
        // Opened again, Oort counts again.
        let next = try companion()
        XCTAssertNil(code(next, "session.start", id))
        XCTAssertEqual(try ask(next, "game", id)["sessions"], 2)
    }

    // A negative idle report must not credit time the player has not played yet.
    func testNegativeIdleDoesNotAddPlayTime() throws {
        try install("Short session", #"{"format":1,"start":{"program":["run"]}}"#)
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let id = try only(c)
        let session = try ask(c, "session.start", id)
        clock += 12

        let end = try ask(c, "session.end", ["session": session, "code": 0, "idle": -30])
        XCTAssertEqual(end["seconds"], 12)
        XCTAssertEqual(try ask(try companion(), "game", id)["seconds"], 12)
    }

    func testSettingsAreTriedThenSaved() throws {
        var c = try companion()
        XCTAssertEqual(try ask(c, "hello")["view"]?["language"], "fr", "Automatic follows the system")
        var page = try ask(c, "settings")
        XCTAssertEqual(page["categories"].items.compactMap { $0["id"]?.stringValue },
                       ["general", "appearance", "sound", "controllers", "account", "home", "library", "integrations", "about"])
        let appearance = page["categories"].items[1]
        XCTAssertEqual(appearance["subjects"].items.first?["title"], "Advanced", "two levels")
        XCTAssertEqual(appearance["rows"].items.compactMap { $0["id"]?.stringValue }, ["colorThemeID", "interfaceZoom"])

        page = try ask(c, "settings.set", ["id": "interfaceZoom", "value": .number(1.1)])
        XCTAssertEqual(page["view"]?["zoom"]?.double, 1.1, "tried at once")
        XCTAssertEqual(page["pending"], true)
        XCTAssertEqual(page["changes"].items.first?["before"], "1")
        page = try ask(c, "settings.set", ["id": "interfaceZoom", "value": 9])
        XCTAssertEqual(page["view"]?["zoom"]?.double, 1.25)
        XCTAssertEqual(code(c, "settings.set", ["id": "interfaceZoom", "value": "big"]), "value")
        XCTAssertEqual(code(c, "settings.set", ["id": "soundPack", "value": "nope"]), "value")
        page = try ask(c, "settings.discard")
        XCTAssertEqual(page["view"]?["zoom"]?.double, 1)
        _ = try ask(c, "settings.set", ["id": "appLanguage", "value": "en"])
        _ = try ask(c, "settings.remember", ["home": "collection"])
        XCTAssertEqual(try ask(c, "settings")["pending"], true, "what is remembered leaves the draft alone")
        _ = try ask(c, "settings.save")
        c = try companion()
        XCTAssertEqual(try ask(c, "hello")["view"]?["language"], "en")
        page = try ask(c, "settings.reset", ["section": "startUp"])
        XCTAssertEqual(page["view"]?["language"], "fr")
    }

    func testTheLanguageSettingOffersTheSevenLanguagesInTheirOwnNames() throws {
        let c = try companion()
        let rows = try ask(c, "settings")["categories"].items.flatMap { $0["rows"].items }
        let options = try XCTUnwrap(rows.first { $0["id"] == "appLanguage" })["options"].items
        XCTAssertEqual(options.map { $0["value"]?.stringValue }, ["auto", "en", "fr", "de", "es", "it", "pt-BR", "zh-Hans"])
        XCTAssertEqual(options.map { $0["label"]?.stringValue },
                       ["Automatic", "English", "Français", "Deutsch", "Español", "Italiano", "Português (Brasil)", "简体中文"])
        for option in options.dropFirst() {
            let page = try ask(c, "settings.set", ["id": "appLanguage", "value": option["value"] ?? .null])
            XCTAssertEqual(page["view"]?["language"], option["value"], "tried at once")
            XCTAssertEqual(page["pending"], true, "and kept only once saved")
        }
        XCTAssertEqual(try ask(c, "settings.discard")["view"]?["language"], "fr")
        XCTAssertEqual(code(c, "settings.set", ["id": "appLanguage", "value": "pt"]), "value")
    }

    /// The file of the repository says which languages a person has read: the note follows it, Automatic included.
    func testALanguageTranslatedByAISaysSoAndCanBeReported() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("core/OortLibrary/Resources/TranslationReview.json")
        let states = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        let c = try companion()
        XCTAssertEqual(try ask(c, "view")["reportTranslation"], .null, "Automatic, in French")
        for language in ["en", "fr", "de", "es", "it", "pt-BR", "zh-Hans"] {
            let page = try ask(c, "settings.set", ["id": "appLanguage", "value": .string(language)])
            let report = page["view"]?["reportTranslation"]?.stringValue
            XCTAssertEqual(report == nil, states[language] == "reviewed", language)
            guard let report else { continue }
            XCTAssertTrue(report.hasSuffix(language), "names the language")
            XCTAssertEqual(try ask(c, "game.link", ["url": .string(report)]), true)
            for other in [report + "&body=x", report.replacingOccurrences(of: "sofianbll", with: "other"),
                          "https://github.com/sofianbll/oort-nx/issues/new"] {
                XCTAssertEqual(try ask(c, "game.link", ["url": .string(other)]), false, other)
            }
        }
        let german = try Companion(.init(data: "\(self.root)/german", system: "windows", home: self.root + "/home"))
        let automatic = try ask(german, "hello", ["languages": ["de-AT"]])["view"]?["reportTranslation"]?.stringValue
        XCTAssertEqual(automatic == nil, states["de"] == "reviewed", "Automatic, in German")
    }

    func testTheGuideSavesItsOwnSettingAndLeavesTheOthersToSave() throws {
        let c = try companion()
        _ = try ask(c, "settings.set", ["id": "interfaceZoom", "value": .number(1.1)])
        _ = try ask(c, "settings.set", ["id": "appLanguage", "value": "de"])
        let page = try ask(c, "settings.save", ["id": "appLanguage"])
        XCTAssertEqual(page["changes"].items.compactMap { $0["id"]?.stringValue }, ["interfaceZoom"], "still to save")
        XCTAssertEqual(page["view"]?["zoom"]?.double, 1.1, "still tried")
        let next = try ask(try companion(), "hello")["view"]
        XCTAssertEqual(next?["language"], "de")
        XCTAssertEqual(next?["zoom"]?.double, 1)
        XCTAssertEqual(code(c, "settings.save", ["id": "nope"]), "value")
    }

    func testAutomaticTakesTheFirstLanguageOfThePlayerThatOortKnows() throws {
        // apps/pc/tests/nav.test.mjs reads the same cases for the page that says Oort could not start.
        struct Case: Decodable { let preferred: [String], language: String }
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("languages.json")
        for (index, one) in try JSONDecoder().decode([Case].self, from: Data(contentsOf: file)).enumerated() {
            let c = try Companion(.init(data: "\(root)/language-\(index)", system: "windows", home: root + "/home"))
            let hello = try ask(c, "hello", ["languages": .array(one.preferred.map(CatalogJSON.string))])
            XCTAssertEqual(hello["view"]?["language"]?.stringValue, one.language, "\(one.preferred)")
            _ = try ask(c, "settings.set", ["id": "appLanguage", "value": "it"])
            XCTAssertEqual(try ask(c, "view")["language"], "it")
            XCTAssertEqual(try ask(c, "view")["automaticLanguage"]?.stringValue, one.language, "still named beside Automatic")
        }
    }

    func testAFileThatDoesNotReadIsSetAside() throws {
        _ = try ask(try companion(), "settings.remember", ["home": "collection"])
        try Data("{".utf8).write(to: URL(fileURLWithPath: root + "/data/settings.json"))
        _ = try ask(try companion(), "settings.remember", ["home": "spotlight"])
        let kept = try FileManager.default.contentsOfDirectory(atPath: root + "/data").filter { $0.contains("unreadable") }
        XCTAssertEqual(kept.count, 1)
    }

    func testFilesShowNamesOnly() throws {
        let c = try companion()
        try install("One", #"{"format":1}"#)
        FileManager.default.createFile(atPath: root + "/games/a.ISO", contents: Data())
        FileManager.default.createFile(atPath: root + "/games/.hidden", contents: Data())
        let page = try ask(c, "files", ["path": .string(root + "/games"), "extensions": ["iso"]])
        XCTAssertEqual(page["entries"].items.compactMap { $0["name"]?.stringValue }, ["One", "a.ISO"])
        XCTAssertNil(page["games"], "games are only read for the choice of their folder")
        let folder = try ask(c, "files", ["path": .string(root + "/games"), "folders": true])
        XCTAssertEqual([folder["entries"].items.count, folder["games"]?.int], [1, 1])
    }

    /// What the file picker shows of a folder.
    private func files(_ c: Companion, _ path: String, _ more: [String: CatalogJSON] = [:]) throws -> (page: CatalogJSON, names: [String]) {
        let page = try ask(c, "files", .object(more.merging(["path": .string(path)]) { $1 }))
        return (page, page["entries"].items.compactMap { $0["name"]?.stringValue })
    }

    private func make(_ folders: String...) throws {
        for folder in folders { try FileManager.default.createDirectory(atPath: root + "/" + folder, withIntermediateDirectories: true) }
    }

    func testHiddenNamesShowOnRequestAndSayWhatTheyAre() throws {
        let c = try companion()
        try make("pick/.kept/inside", "pick/Games")
        FileManager.default.createFile(atPath: root + "/pick/.rc", contents: Data("ab".utf8))
        FileManager.default.createFile(atPath: root + "/pick/a.iso", contents: Data("abc".utf8))
        XCTAssertEqual(try files(c, root + "/pick").names, ["Games", "a.iso"], "folders first, nothing hidden")
        let all = try files(c, root + "/pick", ["hidden": true])
        XCTAssertEqual(all.names, ["Games", ".kept", "a.iso", ".rc"], "the hidden ones after the others")
        XCTAssertEqual(all.page["entries"].items.map { $0["hidden"] }, [false, true, false, true])
        XCTAssertEqual(all.page["entries"].items.last?["size"]?.int, 2)
        XCTAssertEqual(try files(c, root + "/pick/.kept").names, ["inside"], "a hidden folder opens like another")
    }

    func testAFolderSaysWhyItShowsNothing() throws {
        let c = try companion()
        try make("pick/empty", "pick/other")
        FileManager.default.createFile(atPath: root + "/pick/other/a.txt", contents: Data())
        let empty = try files(c, root + "/pick/empty").page
        XCTAssertEqual([empty["empty"], empty["problem"], empty["parent"]], [true, nil, .string(root + "/pick")])
        XCTAssertEqual(try files(c, root + "/pick/other", ["extensions": ["iso"]]).page["empty"], false, "it has files, of another kind")
        let gone = try files(c, root + "/pick/gone/deeper").page
        XCTAssertEqual([gone["problem"], gone["parent"]], ["folder-missing", .string(root + "/pick")], "the way out is a folder that is there")
        XCTAssertEqual(try files(c, root + "/pick/other/a.txt").page["problem"], "folder-missing", "a file is not a folder")
    }

    #if !os(Windows)
    func testARefusedFolderIsSaidRefused() throws {
        let folder = root + "/pick/closed"
        try make("pick/closed")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) } // ignored: lets tearDown remove the fixture
        try XCTSkipIf(FileManager.default.isReadableFile(atPath: folder), "folder permissions do not bind this user")
        let page = try files(try companion(), folder).page
        XCTAssertEqual([page["problem"], page["parent"]], ["folder-closed", .string(root + "/pick")])
    }
    #endif

    func testASearchTakesNoAccentOrCaseAndStaysInTheFolder() throws {
        let c = try companion()
        try make("pick/Récolte/Récolte cachée", "pick/Phare", "pick/.recolte")
        FileManager.default.createFile(atPath: root + "/pick/La RÉCOLTE.iso", contents: Data())
        XCTAssertEqual(try files(c, root + "/pick", ["search": " recolte "]).names, ["Récolte", "La RÉCOLTE.iso"])
        XCTAssertEqual(try files(c, root + "/pick", ["search": "PHARÉ"]).names, ["Phare"])
        XCTAssertEqual(try files(c, root + "/pick", ["search": "nothing"]).page["empty"], false)
    }

    func testPastFourThousandNamesFoldersStayAndASearchFindsTheLast() throws {
        let c = try companion()
        try make("pick/zz last folder")
        for n in 1...4000 { FileManager.default.createFile(atPath: root + "/pick/" + String(format: "%04d.iso", n), contents: nil) }
        let (page, names) = try files(c, root + "/pick")
        XCTAssertEqual([names.count, page["limit"]?.int], [4000, 4000])
        XCTAssertEqual([names.first, names.last], ["zz last folder", "3999.iso"])
        let last = try files(c, root + "/pick", ["search": "4000"])
        XCTAssertEqual([last.names, last.page["limit"].map { _ in ["limit"] } ?? []], [["4000.iso"], []])
        XCTAssertNil(try files(c, root + "/pick", ["folders": true]).page["limit"], "one folder is not too many")
    }

    /// Places come from the system; one that is not on this computer is not offered.
    func testPlacesAreTheOnesOfThisComputer() throws {
        var setup = Companion.Setup(data: root + "/data", system: "linux", home: root + "/home", documents: root + "/home/Documents")
        (setup.downloads, setup.mounts, setup.driveFolders) = (root + "/home/Téléchargements", root + "/mounts", [root + "/media"])
        try make("home")
        // Windows always lists the drives of the machine, never this table: testADriveThatLeavesWindowsIsSaidGone.
        #if os(Windows)
        let table: [String] = []
        func kinds(_ c: Companion) throws -> [String] {
            let places = try ask(c, "files.places")["places"].items, drives = places.filter { $0["kind"] == "drive" }.compactMap { $0["path"]?.stringValue }
            XCTAssertFalse(drives.isEmpty)
            XCTAssertTrue(drives.allSatisfy { FileManager.default.fileExists(atPath: $0) }, "drives of this machine: \(drives)")
            return places.compactMap { $0["kind"]?.stringValue }.filter { $0 != "drive" }
        }
        #else
        let table = ["drive"]
        func kinds(_ c: Companion) throws -> [String] { try ask(c, "files.places")["places"].items.compactMap { $0["kind"]?.stringValue } }
        #endif
        XCTAssertEqual(try kinds(try Companion(setup)).filter { !["applications", "flatpak"].contains($0) }, ["home", "computer"])

        try make("home/Téléchargements", "home/.local/share/applications", "home/.local/share/flatpak/exports/share/applications", "media/My games", "media/empty")
        try Data("/dev/a / ext4 rw 0 0\n/dev/b \(root)/media/My\\040games exfat rw 0 0\n/dev/c \(root)/media/gone ext4 rw 0 0\n".utf8).write(to: URL(fileURLWithPath: root + "/mounts"))
        let c = try Companion(setup)
        XCTAssertEqual(try kinds(c), ["home", "applications", "flatpak", "downloads"] + table + ["computer"])

        #if !os(Windows)
        let drive = try ask(c, "files.places")["places"].items[4]
        XCTAssertEqual([drive["name"], drive["path"]], ["My games", .string(root + "/media/My games")])
        // Unplugged: its folder may stay, empty.
        XCTAssertNil(try files(c, root + "/media/My games").page["problem"])
        try Data().write(to: URL(fileURLWithPath: root + "/mounts"))
        let left = try files(c, root + "/media/My games").page
        XCTAssertEqual([left["problem"], left["parent"]], ["drive-missing", .string(root + "/media")])
        #endif
    }

    #if !os(Windows)
    /// Looking at the folder of a server that is off can wait for minutes, and every question with it. One that is not there stands for it.
    func testANetworkDriveIsListedWithoutLookingAtIt() throws {
        var setup = Companion.Setup(data: root + "/data", system: "linux", home: root + "/home")
        (setup.mounts, setup.driveFolders) = (root + "/mounts", [root + "/media"])
        try make("home")
        try Data("nas:/games \(root)/media/nas nfs4 rw 0 0\n//box/share \(root)/media/box cifs rw 0 0\n/dev/c \(root)/media/gone ext4 rw 0 0\n".utf8).write(to: URL(fileURLWithPath: root + "/mounts"))
        let drives = try ask(try Companion(setup), "files.places")["places"].items.filter { $0["kind"] == "drive" }
        XCTAssertEqual(drives.compactMap { $0["name"]?.stringValue }, ["box", "nas"])
    }
    #endif

    #if os(Linux)
    func testTheTableOfDrivesOfThisComputerReads() throws {
        var setup = Companion.Setup(data: root + "/data", system: "linux", home: root + "/home")
        setup.driveFolders = ["/"]
        let drives = try ask(try Companion(setup), "files.places")["places"].items.filter { $0["kind"] == "drive" }
        XCTAssertTrue(drives.contains { $0["path"] == "/proc" }, "/proc is mounted everywhere: \(drives)")
    }
    #endif

    /// The Start menu is two folders, the player's and everybody's: both show, a folder in both shows once with what each holds.
    func testAMenuOfProgramsIsOneListWhateverFolderHoldsIt() throws {
        var setup = Companion.Setup(data: root + "/data", system: "windows", home: root + "/home", documents: root + "/docs", config: root + "/own")
        (setup.shared, setup.desktop) = (root + "/all", root + "/desk")
        let own = "own/Microsoft/Windows/Start Menu/Programs", all = "all/Microsoft/Windows/Start Menu/Programs"
        try make(own + "/Tools", all + "/Tools", all + "/Games", "desk")
        for file in [own + "/Tools/b.exe", all + "/Tools/a.exe", all + "/z.exe"] { FileManager.default.createFile(atPath: root + "/" + file, contents: Data()) }
        let c = try Companion(setup), places = try ask(c, "files.places")["places"].items
        XCTAssertEqual(places.prefix(2).compactMap { $0["kind"]?.stringValue }, ["start", "desktop"])
        XCTAssertFalse(places.contains { $0["kind"] == "documents" || $0["kind"] == "downloads" }, "not there")
        let menu = try files(c, try XCTUnwrap(places[0]["path"]?.stringValue), ["extensions": ["exe"], "programs": true])
        XCTAssertEqual(menu.names, ["Games", "Tools", "z.exe"])
        XCTAssertEqual(menu.page["place"], ["kind": "start", "inside": []])
        XCTAssertEqual(menu.page["entries"].items.last?["program"], true)
        let tools = try files(c, try XCTUnwrap(menu.page["entries"].items[1]["path"]?.stringValue))
        XCTAssertEqual(tools.names, ["a.exe", "b.exe"])
        XCTAssertEqual(tools.page["place"], ["kind": "start", "inside": ["Tools"]])
        XCTAssertEqual(tools.page["parent"], menu.page["path"])
    }

    func testPicturesAreTheGamesOwn() throws {
        let folder = try install("Art", #"{"format":1,"start":{"program":["run"]}}"#)
        try FileManager.default.createDirectory(atPath: folder + "/art", withIntermediateDirectories: true)
        for name in ["boxart.jpg", "art/hero.webp", "icon.txt"] { FileManager.default.createFile(atPath: folder + "/" + name, contents: Data()) }
        let c = try companion()
        _ = try ask(c, "folders.add", ["path": .string(root + "/games")])
        let game = try ask(c, "library")["games"].items[0]
        XCTAssertEqual([game["cover"], game["icon"], game["hero"], game["logo"]], [true, false, true, false])
        let id: CatalogJSON = ["id": game["id"] ?? .null, "kind": "cover"]
        XCTAssertEqual(try ask(c, "game.art", id).stringValue, system(folder + "/boxart.jpg"))
        XCTAssertEqual(try ask(c, "game.art", ["id": game["id"] ?? .null, "kind": "../x"]), .null)
        #if !os(Windows)
        FileManager.default.createFile(atPath: root + "/outside.png", contents: Data())
        try FileManager.default.createSymbolicLink(atPath: folder + "/logo.png", withDestinationPath: root + "/outside.png")
        XCTAssertEqual(try ask(c, "game.art", ["id": game["id"] ?? .null, "kind": "logo"]), .null, "a link out of the folder is not the game's picture")
        #endif
    }

    #if os(Windows)
    func testTheFilePickerGoesFromDrivesToFoldersAndBack() throws {
        let c = try Companion(.init(data: root + "/data", system: "windows"))
        let drives = try ask(c, "files")
        XCTAssertEqual(drives["parent"], .null)
        let drive = try XCTUnwrap(drives["entries"].items.first { $0["path"]?.stringValue?.lowercased() == String(root.prefix(3)).lowercased() })
        let top = try ask(c, "files", ["path": drive["path"] ?? .null])
        XCTAssertEqual(top["parent"], "", "above a drive, the drives")
        let name = try XCTUnwrap(Paths.parts(root).dropFirst().first)
        let folder = try XCTUnwrap(top["entries"].items.first { $0["name"]?.stringValue?.lowercased() == name.lowercased() })
        XCTAssertEqual(try ask(c, "files", ["path": folder["path"] ?? .null])["parent"], top["path"])
    }

    /// A drive made of a folder, then taken away as a USB key is.
    func testADriveThatLeavesWindowsIsSaidGone() throws {
        func subst(_ arguments: String...) throws {
            let run = Process()
            run.executableURL = URL(fileURLWithPath: "C:/Windows/System32/subst.exe")
            run.arguments = arguments
            try run.run()
            run.waitUntilExit()
            XCTAssertEqual(run.terminationStatus, 0, "subst \(arguments)")
        }
        try make("usb/Games")
        let letter = try XCTUnwrap("ZYXWVUTSRQPONMLKJIHGFE".first { !FileManager.default.fileExists(atPath: "\($0):/") }), drive = "\(letter):/"
        let c = try Companion(.init(data: root + "/data", system: "windows"))
        func drives() throws -> [String] { try ask(c, "files.places")["places"].items.filter { $0["kind"] == "drive" }.compactMap { $0["path"]?.stringValue } }
        try subst("\(letter):", system(root + "/usb"))
        var plugged = true
        defer { if plugged { try? subst("\(letter):", "/D") } } // ignored: only frees the letter when a check above it threw
        XCTAssertTrue(try drives().contains(drive))
        XCTAssertEqual(try files(c, drive).names, ["Games"])

        try subst("\(letter):", "/D")
        plugged = false
        XCTAssertFalse(try drives().contains(drive))
        let left = try files(c, drive).page
        XCTAssertEqual([left["problem"], left["parent"]], ["drive-missing", ""], "the way out is the list of drives")
    }

    func testAFolderWindowsHidesShowsOnRequest() throws {
        let c = try companion()
        try make("pick/ProgramStuff", "pick/Seen")
        let hide = Process()
        hide.executableURL = URL(fileURLWithPath: "C:/Windows/System32/attrib.exe")
        hide.arguments = ["+h", system(root + "/pick/ProgramStuff")]
        try hide.run()
        hide.waitUntilExit()
        XCTAssertEqual(try files(c, root + "/pick").names, ["Seen"])
        XCTAssertEqual(try files(c, root + "/pick", ["hidden": true]).names, ["Seen", "ProgramStuff"])
    }
    #endif

    func testSoundsAreMadeHere() throws {
        let c = try companion()
        let wav = try XCTUnwrap(try ask(c, "sound", ["event": "move", "step": 3, "figure": "major"]).stringValue.flatMap { Data(base64Encoded: $0) })
        XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertGreaterThan(wav.count, 4_000)
        XCTAssertEqual(try ask(c, "sound", ["event": "ambience"]), .null)
        XCTAssertEqual(code(c, "sound", ["event": "move", "pack": "nope"]), "sound")
        XCTAssertEqual(try ask(c, "prompts")["nintendo"]?["menu"], "+")
    }
}

/// A path as a program on this system is given one.
private func system(_ path: String) -> String {
    #if os(Windows)
    return path.replacingOccurrences(of: "/", with: "\\")
    #else
    return path
    #endif
}

private func scratch(_ name: String) -> String {
    let path = FileManager.default.temporaryDirectory.path + "/oort-companion-\(name)-\(UUID().uuidString)"
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return Paths.real(path)
}
