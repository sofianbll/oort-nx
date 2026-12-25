import Foundation
import XCTest
import OortLibrary
@testable import OortCompanion

/// Shortcuts, menu entries and links of Steam: what they start is kept, and nothing they hold is run or opened.
final class ShortcutTests: XCTestCase {
    private var root = ""

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.path + "/oort-shortcut-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        root = Paths.real(path)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(atPath: root) }

    private func put(_ path: String, _ text: String = "x", runs: Bool = false) throws {
        let path = root + "/" + path
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
        #if !os(Windows)
        if runs { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path) }
        #endif
    }

    private func companion(_ system: String = "windows") throws -> Companion {
        try Companion(.init(data: root + "/data", system: system, home: root + "/home", languages: ["fr-FR"]))
    }

    private func ask(_ c: Companion, _ method: String, _ params: CatalogJSON = [:]) throws -> CatalogJSON {
        let line = String(decoding: try JSONEncoder().encode(["id": 7, "method": .string(method), "params": params] as CatalogJSON), as: UTF8.self)
        let reply = try JSONDecoder().decode(CatalogJSON.self, from: Data(c.answer(line).utf8))
        if let error = reply["error"]?.stringValue { throw Manifest.Failure(code: error) }
        return reply["result"] ?? .null
    }

    private func code(_ c: Companion, _ method: String, _ params: CatalogJSON = [:]) -> String? {
        do { _ = try ask(c, method, params); return nil } catch { return (error as? Manifest.Failure)?.code }
    }

    /// A Windows shortcut as the host reads it (src-tauri/src/shortcut.rs).
    private func link(_ program: String, _ args: [String] = [], in directory: String? = nil) -> CatalogJSON {
        ["program": .string(Paths.native(root + "/" + program)), "args": .list(args), "directory": .text(directory.map { Paths.native(root + "/" + $0) })]
    }

    private func picture(_ name: String) throws {
        try put(name)
        try Picture.png(64, 64, [UInt8](repeating: 9, count: 64 * 64 * 4)).write(to: URL(fileURLWithPath: root + "/" + name))
    }

    private func path(_ name: String) -> CatalogJSON { .string(root + "/" + name) }

    private func plan(_ c: Companion, _ added: CatalogJSON) throws -> CatalogJSON { try ask(c, "launch.plan", ["id": added["added"] ?? .null]) }

    // MARK: - Windows shortcuts

    func testAWindowsShortcutGivesItsProgramItsOptionsAndItsFolder() throws {
        try put("menu/Course solaire.lnk")
        try put("jeu/course.exe")
        try put("travail/notes.txt")
        let c = try companion()
        let added = try ask(c, "programs.add", ["program": path("menu/Course solaire.lnk"), "args": #"-w "deux mots" "" --extra"#,
                                                "link": link("jeu/course.exe", ["-w", "deux mots", ""], in: "travail")])
        XCTAssertEqual(try ask(c, "game", ["id": added["added"]!])["name"], "Course solaire", "the name the player reads in the menu")
        var starts = try plan(c, added)
        XCTAssertEqual(starts["program"], .string(Paths.native(root + "/jeu/course.exe")))
        XCTAssertEqual(starts["args"].strings, ["-w", "deux mots", "", "--extra"])
        XCTAssertEqual(starts["directory"], .string(Paths.native(root + "/travail")))
        XCTAssertEqual(starts["folder"], .string(Paths.native(root + "/jeu")), "the game is still followed in its own folder")

        starts = try plan(try companion(), added)
        XCTAssertEqual(starts["directory"], .string(Paths.native(root + "/travail")), "kept for the next start")
        try FileManager.default.removeItem(atPath: root + "/travail")
        XCTAssertEqual(try plan(c, added)["directory"], .string(Paths.native(root + "/jeu")), "a folder that left: the program's own")
    }

    func testAShortcutThatDoesNotReadOrOpensNothingIsRefused() throws {
        try put("a.lnk")
        try put("jeu/readme.txt")
        let c = try companion()
        XCTAssertEqual(code(c, "programs.add", ["program": path("a.lnk")]), "program-missing", "never started as if it were a program")
        XCTAssertEqual(code(c, "programs.add", ["program": path("a.lnk"), "link": link("jeu/gone.exe")]), "program-missing")
        XCTAssertEqual(code(c, "programs.add", ["program": path("a.lnk"), "link": link("jeu")]), "program-missing", "a folder")
        XCTAssertEqual(code(c, "programs.about", ["path": path("a.lnk")]), "program-missing", "said as soon as it is chosen")
        XCTAssertEqual(try ask(c, "folders")["programs"], [])
    }

    func testWhatAShortcutOpensIsToldBeforeItIsAdded() throws {
        try put("Course.lnk")
        try put("jeu/course.exe")
        let about = try ask(try companion(), "programs.about", ["path": path("Course.lnk"), "link": link("jeu/course.exe", ["-w", "deux mots"])])
        XCTAssertEqual(about["name"], "Course")
        XCTAssertEqual(about["link"], ["kind": "shortcut", "found": true, "opens": .string(Paths.native(root + "/jeu/course.exe") + #" -w "deux mots""#)])
    }

    // Here `\\private\…` opens as `/private/…`: a cover would mean that a file of `\\server` was opened. Windows would ask the server.
    func testAFileOnAServerNamedByAShortcutIsNeverOpened() throws {
        for file in ["Course.lnk", "jeu/emu.exe", "copies/a.iso"] { try put(file) }
        try picture("copies/a.png")
        func server(_ file: String) -> String { #"\"# + (root + "/" + file).replacingOccurrences(of: "/", with: #"\"#) }
        let c = try companion(), shortcut = link("jeu/emu.exe", ["-w", server("copies/a.iso")])
        let added = try ask(c, "programs.add", ["program": path("Course.lnk"), "link": shortcut])
        func game(_ of: CatalogJSON) throws -> CatalogJSON { try ask(c, "game", ["id": of["added"]!]) }
        XCTAssertEqual(try game(added)["cover"], false)
        XCTAssertEqual(try plan(c, added)["args"].strings, ["-w", server("copies/a.iso")], "the program still gets it")

        // Chosen again: the player's own file stays, wherever it is, and nothing asks whether it is there.
        let mine = try ask(c, "programs.add", ["program": path("jeu/emu.exe"), "args": .string("'" + server("copies/gone.iso") + "'")])
        for _ in 0..<2 {
            _ = try ask(c, "programs.relink", ["key": try game(mine)["key"]!, "program": path("Course.lnk"), "link": shortcut])
            XCTAssertEqual(try plan(try companion(), mine)["args"].strings, ["-w", server("copies/a.iso"), server("copies/gone.iso")])
        }
        _ = try ask(c, "programs.relink", ["key": try game(added)["key"]!, "program": path("Course.lnk"), "link": shortcut])
        XCTAssertEqual(try game(added)["cover"], false, "chosen again")
    }

    /// Two shortcuts, the first with a file of `\\server` that has a picture beside it, and what that would show.
    private func twoShortcuts() throws -> (c: Companion, a: CatalogJSON, b: CatalogJSON, server: String) {
        for file in ["A.lnk", "B.lnk", "jeu/a.exe", "jeu/b.exe", "copies/a.iso"] { try put(file) }
        try picture("copies/a.png")
        let server = #"\"# + (root + "/copies/a.iso").replacingOccurrences(of: "/", with: #"\"#)
        return (try companion(), link("jeu/a.exe", ["-w", server]), link("jeu/b.exe", ["-x"]), server)
    }

    // The player changes the options of a shortcut on the page, adds the game, then chooses another shortcut for it.
    func testOptionsChangedOnThePageLeaveWithTheirShortcut() throws {
        let (c, a, b, server) = try twoShortcuts()
        let own = try XCTUnwrap(try ask(c, "programs.about", ["path": path("A.lnk"), "link": a])["args"]?.stringValue)
        for (typed, after) in [("--mine \(own)", ["-x", "--mine"]), ("--mine \(own) --last", ["-x", "--mine", "--last"]), ("-w 1920", ["-x", "-w", "1920"]), ("--mine", ["-x", "--mine"]), ("", ["-x"])] {
            let added = try ask(c, "programs.add", ["program": path("A.lnk"), "link": a, "args": .string(typed)])
            func game() throws -> CatalogJSON { try ask(c, "game", ["id": added["added"]!]) }
            XCTAssertEqual(try game()["cover"], false, "added: " + typed)
            let key = try XCTUnwrap(try game()["key"])
            _ = try ask(c, "programs.relink", ["key": key, "program": path("B.lnk"), "link": b])
            XCTAssertEqual(try plan(try companion(), added)["args"].strings, after, typed)
            XCTAssertEqual(try game()["cover"], false, "chosen again: " + typed)
            _ = try ask(c, "programs.remove", ["key": key])
        }
    }

    // The same, before the game is added: what the page asks when another program is chosen on it.
    func testAnotherShortcutChosenOnThePageTakesThePlaceOfTheFirst() throws {
        let (c, a, b, server) = try twoShortcuts()
        let first = try ask(c, "programs.about", ["path": path("A.lnk"), "link": a, "args": "", "given": ""]), given = try XCTUnwrap(first["args"]?.stringValue)
        XCTAssertEqual(first["mine"], "")
        let second = try ask(c, "programs.about", ["path": path("B.lnk"), "link": b, "args": .string("--mine \(given) 'two words'"), "given": .string(given)])
        XCTAssertEqual([second["args"], second["mine"]], ["-x", #"--mine "two words""#])
        let plain = try ask(c, "programs.about", ["path": path("jeu/b.exe"), "args": .string("--mine " + given), "given": .string(given)])
        XCTAssertEqual([plain["args"], plain["mine"]], [.null, "--mine"], "a program chosen itself gives no option")

        // Whatever is sent, a file named in the options is not looked at.
        let added = try ask(c, "programs.add", ["program": path("B.lnk"), "link": b, "args": .string("-x --mine -w '\(server)'")])
        XCTAssertEqual(try plan(c, added)["args"].strings, ["-x", "--mine", "-w", server])
        XCTAssertEqual(try ask(c, "game", ["id": added["added"]!])["cover"], false)
    }

    // The file the player chose is theirs, even when the old shortcut names the same one.
    func testTheGamesFileStaysWithItsPictureWhateverTheOldShortcutNamed() throws {
        for file in ["A.lnk", "B.lnk", "jeu/a.exe", "jeu/b.exe", "copies/a.rom"] { try put(file) }
        try picture("copies/a.png")
        let c = try companion(), rom = Paths.native(root + "/copies/a.rom")
        let added = try ask(c, "programs.add", ["program": path("A.lnk"), "link": link("jeu/a.exe", ["-w", rom]), "args": "--mine", "target": path("copies/a.rom")])
        for (file, more) in [("B", ["-x"]), ("A", ["-w", rom]), ("B", ["-x"])] {
            _ = try ask(c, "programs.relink", ["key": try ask(c, "game", ["id": added["added"]!])["key"]!, "program": path(file + ".lnk"), "link": link("jeu/\(file.lowercased()).exe", more)])
            XCTAssertEqual(try plan(try companion(), added)["args"].strings, more + ["--mine", rom])
            XCTAssertEqual(try ask(c, "game.art", ["id": added["added"]!, "kind": "cover"]), .string(Paths.native(root + "/copies/a.png")))
        }
    }

    func testTheOptionsOfAShortcutAreTakenOutOfThePlayers() {
        for (words, given, own) in [("--mine -w 1", "-w 1", "--mine"), ("--speed 1 --mine -w 1", "-w 1", "--speed 1 --mine"), ("--speed 1", "-w 1", "--speed 1"), ("-w 1920", "-w 1280", "-w 1920"),
                                    ("-w 2 --speed 1", "-w 1", "-w 2 --speed 1"), ("--speed 1 -w 2", "-w 1", "--speed 1 -w 2"), ("/w 1920", "/w 1280", "/w 1920"), ("-a -c --mine", "-a -b -c", "--mine"),
                                    ("-w 1920 -h 720", "-w 1280 -h 720 -full", "-w 1920"), ("run org.example.Sail --mine", "run --branch=stable org.example.Sail", "--mine"), ("--mine", "-w 1", "--mine"), ("-w 1", "-w 1", ""), ("-w 1", "", "-w 1"), ("", "-w", "")] {
            XCTAssertEqual(Arguments.own(Arguments.split(words), without: Arguments.split(given)), Arguments.split(own), "\(words) without \(given)")
        }
    }

    // 0.6.4 did not say which file the player chose: the picture it showed stays once the game is chosen again.
    func testAGameFrom064ChosenAgainKeepsItsPicture() throws {
        for file in ["B.lnk", "jeu/b.exe", "copies/a.rom"] { try put(file) }
        try picture("copies/a.png")
        let rom = root + "/copies/a.rom"
        try put("data/library.json", #"{"folders":[],"games":{},"shared":{},"programs":[{"key":"k1","name":"Sail","program":"\#(root)/gone/emu.exe","args":["\#(rom)"]}]}"#)
        let c = try companion(), game = try XCTUnwrap(try ask(c, "library")["games"].items.first?["id"])
        for _ in 0..<2 {
            XCTAssertEqual(try ask(c, "game.art", ["id": game, "kind": "cover"]), .string(Paths.native(root + "/copies/a.png")))
            _ = try ask(c, "programs.relink", ["key": "k1", "program": path("B.lnk"), "link": link("jeu/b.exe", ["-x"])])
            XCTAssertEqual(try ask(c, "launch.plan", ["id": game])["args"].strings, ["-x", rom])
        }
        XCTAssertEqual(try ask(c, "game.art", ["id": game, "kind": "cover"]), .string(Paths.native(root + "/copies/a.png")))
    }

    // A library of 0.6.4 has no working folder: it reads, starts and is written as it was.
    func testALibraryFromBeforeIsReadAndWrittenAsItWas() throws {
        try put("jeu/course.exe")
        let before = """
        {
          "folders" : [

          ],
          "games" : {

          },
          "programs" : [
            {
              "args" : [
                "--wide"
              ],
              "key" : "k1",
              "name" : "My own name",
              "program" : "\(root.replacingOccurrences(of: "/", with: "\\/"))\\/jeu\\/course.exe"
            }
          ],
          "shared" : {

          }
        }
        """
        try put("data/library.json", before)
        let c = try companion()
        let game = try XCTUnwrap(try ask(c, "library")["games"].items.first)
        XCTAssertEqual(game["name"], "My own name")
        let starts = try ask(c, "launch.plan", ["id": game["id"]!])
        XCTAssertEqual([starts["args"], starts["directory"]], [["--wide"], .string(Paths.native(root + "/jeu"))])
        _ = try ask(c, "folders.remove", ["path": "nowhere"])
        XCTAssertEqual(try String(contentsOfFile: root + "/data/library.json", encoding: .utf8), before)
    }

    // MARK: - Links of Steam

    private func steam(_ c: Companion) throws {
        try put("Steam/steamapps/appmanifest_900600.acf", #""AppState" { "appid" "900600" "name" "Fathom" "StateFlags" "4" "installdir" "Fathom" }"#)
        try put("Steam/steamapps/common/Fathom/fathom.exe")
        _ = try ask(c, "steam.where", ["path": .string(Paths.native(root + "/Steam"))])
    }

    private func url(_ name: String, _ address: String) throws { try put(name, "[{000214A0-0000-0000-C000-000000000046}]\r\nProp3=19,0\r\n[InternetShortcut]\r\nIDList=\r\nURL=\(address)\r\nIconFile=C:\\steam.ico\r\n") }

    func testALinkOfAnInstalledSteamGameLeadsToThatGame() throws {
        let c = try companion()
        try steam(c)
        try url("Fathom.url", "steam://rungameid/900600")
        XCTAssertEqual(code(c, "programs.add", ["program": path("Fathom.url")]), "steam-off", "Steam's games come in only when the player says so")
        _ = try ask(c, "steam.set", ["on": true])
        let game = try XCTUnwrap(try ask(c, "library")["games"].items.first)
        for method in ["programs.add", "programs.relink"] {
            XCTAssertEqual(try ask(c, method, ["program": path("Fathom.url")])["added"], game["id"], method)
        }
        XCTAssertEqual(try ask(c, "library")["total"], 1, "no second Fathom")
        XCTAssertEqual(try ask(c, "folders")["programs"], [])

        // Steam writes it in Windows' old letters: an accent in its icon's path is no reason to refuse it.
        try (Data("[InternetShortcut]\r\nIconFile=C:\\Jeux d".utf8) + Data([0xe9]) + Data("t\\a.ico\r\nURL=steam://rungameid/900600\r\n".utf8)).write(to: URL(fileURLWithPath: root + "/old.url"))
        XCTAssertEqual(try ask(c, "programs.add", ["program": path("old.url")])["added"], game["id"])

        // Installed after the library was read: the picker knows it too.
        try put("Steam/steamapps/appmanifest_900700.acf", #""AppState" { "appid" "900700" "name" "Drift" "StateFlags" "4" "installdir" "Drift" }"#)
        try put("Steam/steamapps/common/Drift/drift.exe")
        try url("menu/Drift.url", "steam://rungameid/900700")
        func listed() throws -> [CatalogJSON?] { try ask(c, "files", ["path": path("menu"), "programs": true, "extensions": ["url"]])["entries"].items.map { $0["link"]?["found"] } }
        XCTAssertEqual(try listed(), [true])
        let added = try ask(c, "programs.add", ["program": path("menu/Drift.url")])["added"]
        XCTAssertEqual(try ask(c, "game", ["id": added!])["name"], "Drift")

        // Uninstalled since.
        try FileManager.default.removeItem(atPath: root + "/Steam/steamapps/appmanifest_900700.acf")
        XCTAssertEqual(try listed(), [false])
        XCTAssertEqual(code(c, "programs.add", ["program": path("menu/Drift.url")]), "steam-link")
    }

    func testEveryOtherLinkIsRefused() throws {
        let c = try companion()
        try steam(c)
        _ = try ask(c, "steam.set", ["on": true])
        for address in ["https://example.com/", "steam://rungameid/900601", "steam://rungameid/900600/../x", "steam://rungameid/+900600", "steam://rungameid/",
                        "steam://run/900600", "steam://uninstall/900600", "file:///C:/Windows/System32/calc.exe", "steam://rungameid/99999999999999999999", ""] {
            try url("a.url", address)
            XCTAssertEqual(code(c, "programs.add", ["program": path("a.url")]), "steam-link", address)
        }
        try put("b.url", "URL=steam://rungameid/900600\n")
        XCTAssertEqual(code(c, "programs.add", ["program": path("b.url")]), "steam-link", "outside its section")
        try put("c.url", "[InternetShortcut]\nURL=steam://rungameid/900600\n" + String(repeating: ";", count: 1 << 17))
        XCTAssertEqual(code(c, "programs.add", ["program": path("c.url")]), "steam-link", "a link is small")
        XCTAssertEqual(try ask(c, "folders")["programs"], [])
    }

    // MARK: - Menu entries

    #if !os(Windows)
    func testAnInstalledApplicationStartsAsItsEntrySays() throws {
        try put("home/.local/bin/flatpak", runs: true)
        try put("home/.local/bin/sail", runs: true)
        try put("travail/x")
        try put("sail.desktop", """
        [Desktop Entry]
        Type=Application
        Name=Sail
        Path=\(root)/travail
        Exec=sail --title "two \\\\"words\\\\"" --cost "5\\\\$" --part 100%% 'one word' --file=%f %U
        """)
        let c = try companion("linux")
        var starts = try plan(c, try ask(c, "programs.add", ["program": path("sail.desktop")]))
        XCTAssertEqual(starts["args"].strings, ["--title", #"two "words""#, "--cost", "5$", "--part", "100%", "one word", "--file="])
        XCTAssertEqual([starts["directory"], starts["folder"]], [path("travail"), path("home/.local/bin")], "where the entry says; still followed in its own folder")
        let sail = try XCTUnwrap(try ask(c, "library")["games"].items.first?["id"])
        XCTAssertEqual(try ask(try companion("linux"), "launch.plan", ["id": sail])["directory"], path("travail"), "kept for the next start")
        try FileManager.default.removeItem(atPath: root + "/travail")
        XCTAssertEqual(try ask(c, "launch.plan", ["id": sail])["directory"], path("home/.local/bin"), "a folder that left: the program's own")

        try put("org.example.Fathom.desktop", "[Desktop Entry]\nType=Application\nName=Fathom\nExec=flatpak run --branch=stable --command=fathom --file-forwarding org.example.Fathom @@u %U @@\nX-Flatpak=org.example.Fathom\n")
        let added = try ask(c, "programs.add", ["program": path("org.example.Fathom.desktop")])
        starts = try plan(c, added)
        XCTAssertEqual(starts["program"], path("home/.local/bin/flatpak"))
        XCTAssertEqual(starts["args"].strings, ["run", "--branch=stable", "--command=fathom", "--file-forwarding", "org.example.Fathom", "@@u", "@@"])
        XCTAssertEqual(try ask(c, "game", ["id": added["added"]!])["name"], "Fathom")
    }

    func testAMovedGameChosenAgainThroughAnEntry() throws {
        for program in ["old/emu", "new/emu"] { try put(program, runs: true) }
        for file in ["copies/a.rom", "travail/x"] { try put(file) }
        let c = try companion("linux"), rom = CatalogJSON.string(root + "/copies/a.rom")
        let added = try ask(c, "programs.add", ["program": path("old/emu"), "args": "--old", "target": path("copies/a.rom")])
        let key = try XCTUnwrap(try ask(c, "game", ["id": added["added"]!])["key"])
        // The entry's options come first and leave with it. The player's own and the game's file stay, last.
        for (more, args) in [("\nPath=\(root)/travail", ["--old", rom]), (" --new /opt/a.ini", ["--new", "/opt/a.ini", "--old", rom]), (" --other", ["--other", "--old", rom]), ("", ["--old", rom])] as [(String, [CatalogJSON])] {
            try put("emu.desktop", "[Desktop Entry]\nExec=\(root)/new/emu\(more)\n")
            _ = try ask(c, "programs.relink", ["key": key, "program": path("emu.desktop")])
            // Read again from the disk.
            let starts = try plan(try companion("linux"), added)
            XCTAssertEqual([starts["program"], starts["args"], starts["directory"]], [path("new/emu"), .array(args), path(more.hasPrefix("\n") ? "travail" : "new")])
            // The drive of the games unplugged, from the second time on.
            try? FileManager.default.removeItem(atPath: root + "/copies")
        }
        XCTAssertEqual(try ask(c, "library")["total"], 1, "the same game")
    }

    func testAnApplicationThatReplacesAFlatpakOneLeavesFlatpaksOptions() throws {
        for program in ["flatpak", "sail", "new/sail"] { try put("home/.local/bin/" + program, runs: true) }
        try put("flat.desktop", "[Desktop Entry]\nName=Sail\nExec=flatpak run --branch=stable org.example.Sail\n")
        try put("native.desktop", "[Desktop Entry]\nName=Sail\nExec=sail --wide\n")
        let c = try companion("linux")
        let added = try ask(c, "programs.add", ["program": path("flat.desktop"), "args": "--mine"])
        let key = try XCTUnwrap(try ask(c, "game", ["id": added["added"]!])["key"])
        for (choice, args) in [("home/.local/bin/sail", ["--mine"]), ("flat.desktop", ["run", "--branch=stable", "org.example.Sail", "--mine"]), ("native.desktop", ["--wide", "--mine"]),
                               // The same program, moved: chosen itself, it is no other shortcut and keeps them all.
                               ("home/.local/bin/new/sail", ["--wide", "--mine"])] {
            _ = try ask(c, "programs.relink", ["key": key, "program": path(choice)])
            XCTAssertEqual(try plan(try companion("linux"), added)["args"].strings, args, choice)
        }
    }

    // 0.6.4 kept an entry's options without saying whose they were: none is lost, none comes twice.
    func testAGameFrom064ChosenAgainKeepsItsOptionsOnce() throws {
        try put("home/.local/bin/flatpak", runs: true)
        try put("flat.desktop", "[Desktop Entry]\nName=Sail\nExec=flatpak run org.example.Sail\n")
        try put("data/library.json", #"{"folders":[],"games":{},"shared":{},"programs":[{"key":"k1","name":"Sail","program":"\#(root)/gone/flatpak","args":["run","org.example.Sail","--mine"]}]}"#)
        let c = try companion("linux")
        let game = try XCTUnwrap(try ask(c, "library")["games"].items.first?["id"])
        for _ in 0..<2 {
            _ = try ask(c, "programs.relink", ["key": "k1", "program": path("flat.desktop")])
            XCTAssertEqual(try ask(c, "launch.plan", ["id": game])["args"].strings, ["run", "org.example.Sail", "--mine"])
        }
    }

    // A shortcut can name a file anywhere, on a server too: only the file the player chose is looked at.
    func testAPictureIsLookedForBesideTheFileThePlayerChoseOnly() throws {
        try put("emu", runs: true)
        for file in ["copies/a.rom", "copies/b.rom"] { try put(file) }
        for file in ["copies/a.png", "copies/b.png"] { try picture(file) }
        try put("emu.desktop", "[Desktop Entry]\nName=Emu\nExec=\(root)/emu \(root)/copies/a.rom\n")
        let c = try companion("linux")
        let added = try ask(c, "programs.add", ["program": path("emu.desktop")])
        func cover() throws -> CatalogJSON? { try ask(c, "game", ["id": added["added"]!])["cover"] }
        XCTAssertEqual(try cover(), false)
        _ = try ask(c, "programs.relink", ["key": try ask(c, "game", ["id": added["added"]!])["key"]!, "program": path("emu.desktop")])
        XCTAssertEqual(try cover(), false, "chosen again")
        let chosen = try ask(c, "programs.add", ["program": path("emu.desktop"), "target": path("copies/b.rom")])
        XCTAssertEqual(try ask(c, "game.art", ["id": chosen["added"]!, "kind": "cover"]), path("copies/b.png"))
    }

    // On Linux, Steam puts a menu entry on the desktop, not a link.
    func testAMenuEntryOfSteamsLeadsToThatGame() throws {
        try put("home/.local/bin/steam", runs: true)
        let c = try companion("linux")
        try steam(c)
        func entry(_ name: String, _ exec: String) throws { try put("menu/" + name, "[Desktop Entry]\nName=\(name)\nExec=\(exec)\nType=Application\n") }
        try entry("a.desktop", "steam steam://rungameid/900600")
        try entry("b.desktop", "steam steam://rungameid/900601")
        try entry("c.desktop", "flatpak run com.valvesoftware.Steam steam://rungameid/900600")
        try entry("d.desktop", "steam steam://open/bigpicture")
        XCTAssertEqual(try ask(c, "files", ["path": path("menu"), "programs": true])["entries"].items.map { $0["link"] ?? .null },
                       [["kind": "shortcut", "found": true, "opens": "Steam"], ["kind": "shortcut", "found": false, "opens": "Steam"], ["kind": "shortcut", "found": true, "opens": "Steam"], ["kind": "app", "found": true]])
        XCTAssertEqual(code(c, "programs.add", ["program": path("menu/a.desktop")]), "steam-off")
        _ = try ask(c, "steam.set", ["on": true])
        let game = try XCTUnwrap(try ask(c, "library")["games"].items.first?["id"])
        for name in ["a", "c"] { XCTAssertEqual(try ask(c, "programs.add", ["program": path("menu/\(name).desktop")])["added"], game, name) }
        XCTAssertEqual(code(c, "programs.add", ["program": path("menu/b.desktop")]), "steam-link")
        XCTAssertEqual(try ask(c, "library")["total"], 1, "no second Fathom")
        XCTAssertEqual(try ask(c, "programs.about", ["path": path("menu/a.desktop")])["name"], "Fathom")
        _ = try ask(c, "programs.add", ["program": path("menu/d.desktop")])
        XCTAssertEqual(try ask(c, "library")["total"], 2, "Steam itself is an application")
    }

    // `env` starts many entries, as `flatpak` does.
    func testAnEntryStartedThroughAnotherProgramDoesNotTakeAnotherOnesIcon() throws {
        for program in ["env", "one", "two"] { try put("home/.local/bin/" + program, runs: true) }
        try put("home/.local/share/applications/one.desktop", "[Desktop Entry]\nName=One\nExec=env A=1 one\nIcon=one\n")
        try picture("home/.local/share/icons/hicolor/64x64/apps/one.png")
        try put("two.desktop", "[Desktop Entry]\nName=Two\nExec=env B=2 two\nIcon=two\n")
        let c = try companion("linux")
        let added = try ask(c, "programs.add", ["program": path("two.desktop")])
        XCTAssertEqual(try ask(c, "game.art", ["id": added["added"]!, "kind": "mark"]), .null)
    }

    // Every Flatpak application has the same program: the icon is the one of the entry that was added.
    func testAFlatpakApplicationHasItsOwnIcon() throws {
        try put("home/.local/bin/flatpak", runs: true)
        for name in ["aaa", "bbb"] {
            try put("home/.local/share/applications/\(name).desktop", "[Desktop Entry]\nName=\(name)\nExec=flatpak run \(name)\nIcon=\(name)\n")
            try picture("home/.local/share/icons/hicolor/64x64/apps/\(name).png")
        }
        let c = try companion("linux")
        let added = try ask(c, "programs.add", ["program": path("home/.local/share/applications/bbb.desktop")])
        XCTAssertEqual(try ask(c, "game.art", ["id": added["added"]!, "kind": "mark"]), path("home/.local/share/icons/hicolor/64x64/apps/bbb.png"))
    }

    func testAnEntryThatDoesNotReadIsRefused() throws {
        try put("home/.local/bin/sail", runs: true)
        let c = try companion("linux")
        for (what, text) in [("no command", "Name=A"), ("a link", "Type=Link\nURL=https://example.com"), ("a program that left", "Exec=/nowhere/sail"), ("an open quote", "Exec=sail \"two words"),
                             ("an unknown code", "Exec=sail %z"), ("deleted", "Hidden=true\nExec=sail"), ("nothing", "Exec=")] {
            try put("a.desktop", "[Desktop Entry]\n" + text + "\n")
            XCTAssertEqual(code(c, "programs.add", ["program": path("a.desktop")]), "program-missing", what)
        }
        try (Data("[Desktop Entry]\nExec=sail ".utf8) + Data([0xff, 0xfe, 0x0a])).write(to: URL(fileURLWithPath: root + "/a.desktop"))
        XCTAssertEqual(code(c, "programs.add", ["program": path("a.desktop")]), "program-missing", "not text")
        try put("a.desktop", "[Desktop Entry]\nExec=sail\n#" + String(repeating: "x", count: 1 << 18))
        XCTAssertEqual(code(c, "programs.add", ["program": path("a.desktop")]), "program-missing", "too large")
        // The entry's name is put in its command as often as it asks: small on the disk, it could fill the memory.
        for (times, no) in [(1, nil), (2, "program-missing")] as [(Int, String?)] {
            try put("a.desktop", "[Desktop Entry]\nName=" + String(repeating: "x", count: 20_000) + "\nExec=sail" + String(repeating: " %c", count: times) + "\n")
            XCTAssertEqual(code(c, "programs.add", ["program": path("a.desktop")]), no, "\(times)")
        }
    }

    func testThePickerNamesApplicationsAndGreysTheOnesThatDoNotRead() throws {
        for program in ["flatpak", "sail"] { try put("home/.local/bin/" + program, runs: true) }
        try put("menu/z.desktop", "[Desktop Entry]\nName=Amber\nExec=sail\n")
        try put("menu/b.desktop", "[Desktop Entry]\nName=Récolte\nExec=flatpak run org.example.b\n")
        try put("menu/c.desktop", "[Desktop Entry]\nName=Phare\nExec=/nowhere/phare\n")
        try put("menu/d.desktop", "{")
        try put("menu/e", runs: true)
        let c = try companion("linux")
        func menu(_ more: [String: CatalogJSON] = ["programs": true]) throws -> [CatalogJSON] {
            try ask(c, "files", .object(more.merging(["path": path("menu")]) { $1 }))["entries"].items
        }
        let all = try menu()
        XCTAssertEqual(all.compactMap { $0["name"]?.stringValue }, ["Amber", "d.desktop", "e", "Phare", "Récolte"], "in the order of the names shown")
        XCTAssertEqual(all.map { $0["link"] ?? .null }, [["kind": "app", "found": true], ["kind": "app", "found": false], .null, ["kind": "shortcut", "found": false, "opens": "/nowhere/phare"], ["kind": "flatpak", "found": true]])
        XCTAssertEqual(try menu(["programs": true, "search": "recolte"]).map { $0["path"] }, [path("menu/b.desktop")])
        XCTAssertEqual(try menu([:]).compactMap { $0["name"]?.stringValue }, ["b.desktop", "c.desktop", "d.desktop", "e", "z.desktop"], "a game's file is chosen by its file's name")
        XCTAssertTrue(try menu([:]).allSatisfy { ($0["link"] ?? .null) == .null })
    }
    #endif

    func testThePickerShowsOnlySteamsLinks() throws {
        let c = try companion()
        try steam(c)
        for file in ["menu/Course.lnk", "menu/lire.txt", "menu/z.exe"] { try put(file) }
        try url("menu/Fathom.url", "steam://rungameid/900600")
        try url("menu/Parti.url", "steam://rungameid/900601")
        try url("menu/Site.url", "https://example.com/")
        let entries = try ask(c, "files", ["path": path("menu"), "programs": true, "extensions": ["exe", "bat", "cmd", "lnk", "url"]])["entries"].items
        XCTAssertEqual(entries.compactMap { $0["name"]?.stringValue }, ["Course", "Fathom", "Parti", "z.exe"])
        XCTAssertEqual(entries.map { $0["link"] ?? .null }, [["kind": "shortcut", "found": false], ["kind": "shortcut", "found": true, "opens": "Steam"], ["kind": "shortcut", "found": false, "opens": "Steam"], .null],
                       "the host says what a .lnk opens")
    }
}
