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

        // Installed after the library was read.
        try put("Steam/steamapps/appmanifest_900700.acf", #""AppState" { "appid" "900700" "name" "Drift" "StateFlags" "4" "installdir" "Drift" }"#)
        try put("Steam/steamapps/common/Drift/drift.exe")
        try url("Drift.url", "steam://rungameid/900700")
        let added = try ask(c, "programs.add", ["program": path("Drift.url")])["added"]
        XCTAssertEqual(try ask(c, "game", ["id": added!])["name"], "Drift")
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
        // Without options of its own, the entry leaves the game's; with some, they replace them. The game's file stays last.
        for (more, args) in [("\nPath=\(root)/travail", ["--old", rom]), (" --new", ["--new", rom])] as [(String, [CatalogJSON])] {
            try put("emu.desktop", "[Desktop Entry]\nExec=\(root)/new/emu\(more)\n")
            _ = try ask(c, "programs.relink", ["key": key, "program": path("emu.desktop")])
            let starts = try plan(c, added)
            XCTAssertEqual([starts["program"], starts["args"], starts["directory"]], [path("new/emu"), .array(args), path(more.hasPrefix(" ") ? "new" : "travail")])
        }
        XCTAssertEqual(try ask(c, "library")["total"], 1, "the same game")
    }

    // Every Flatpak application has the same program: the icon is the one of the entry that was added.
    func testAFlatpakApplicationHasItsOwnIcon() throws {
        try put("home/.local/bin/flatpak", runs: true)
        for name in ["aaa", "bbb"] {
            try put("home/.local/share/applications/\(name).desktop", "[Desktop Entry]\nName=\(name)\nExec=flatpak run \(name)\nIcon=\(name)\n")
            let icon = root + "/home/.local/share/icons/hicolor/64x64/apps/\(name).png"
            try FileManager.default.createDirectory(atPath: (icon as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Picture.png(64, 64, [UInt8](repeating: 9, count: 64 * 64 * 4)).write(to: URL(fileURLWithPath: icon))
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
