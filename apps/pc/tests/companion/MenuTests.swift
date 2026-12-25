import Foundation
import XCTest
import OortLibrary
@testable import OortCompanion

/// The programs of an invented menu, offered before the file picker: which ones, in what order, and nothing kept of them.
final class MenuTests: XCTestCase {
    private var root = ""
    /// Seconds the longest part of the last menu took.
    private var longest = 0.0

    override func setUpWithError() throws {
        let path = FileManager.default.temporaryDirectory.path + "/oort-menu-\(UUID().uuidString)"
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

    private func companion(_ system: String) throws -> Companion {
        var setup = Companion.Setup(data: root + "/data", system: system, home: root + "/home", config: root + "/player", languages: ["fr-FR"])
        (setup.shared, setup.app) = (root + "/everybody", Paths.native(root + "/oort/Oort NX.exe"))
        (setup.shares, setup.flatpak, setup.mounts) = ([root + "/local", root + "/usr"], root + "/flatpak", root + "/mounts")
        return try Companion(setup)
    }

    private func ask(_ c: Companion, _ method: String, _ params: CatalogJSON = [:]) throws -> CatalogJSON {
        let line = String(decoding: try JSONEncoder().encode(["id": 7, "method": .string(method), "params": params] as CatalogJSON), as: UTF8.self)
        let reply = try JSONDecoder().decode(CatalogJSON.self, from: Data(c.answer(line).utf8))
        if let error = reply["error"]?.stringValue { throw Manifest.Failure(code: error) }
        return reply["result"] ?? .null
    }

    /// What the page and the host do: ask until it is all read. `links` is what the host reads in each shortcut; one it
    /// cannot read, or that opens the network, is not given back (src-tauri/src/lib.rs).
    private func found(_ c: Companion, _ links: [String: CatalogJSON] = [:], between: () throws -> Void = {}) throws -> [CatalogJSON] {
        var page = CatalogJSON.null, asked: CatalogJSON = [:]
        longest = 0
        repeat {
            let from = Date.now
            page = try ask(c, "programs.found", asked)
            longest = max(longest, Date.now.timeIntervalSince(from))
            try between()
            let read = page["read"].strings
            asked = read.isEmpty ? ["more": true] : ["links": .array(read.compactMap { path in
                links[(path as NSString).lastPathComponent].map { ["path": .string(path), "link": $0] }
            })]
        } while page["more"]?.boolValue == true
        return page["programs"].items
    }

    private func names(_ all: [CatalogJSON]) -> [String] { all.compactMap { $0["name"]?.stringValue } }

    private func link(_ program: String, _ args: [String] = []) -> CatalogJSON {
        ["program": .string(Paths.native(root + "/" + program)), "args": .list(args), "directory": .null]
    }

    /// Everything on the disk below `folder`, with what it holds.
    private func disk(_ folder: String) -> [String: Data] {
        let folder = root + "/" + folder
        return Dictionary(uniqueKeysWithValues: (FileManager.default.enumerator(atPath: folder)?.allObjects as? [String] ?? []).map {
            ($0, FileManager.default.contents(atPath: folder + "/" + $0) ?? Data())
        })
    }

    // MARK: - Windows

    func testTheStartMenuGivesEachProgramOnceByName() throws {
        let own = "player/Microsoft/Windows/Start Menu/Programs/", all = "everybody/Microsoft/Windows/Start Menu/Programs/"
        for file in [own + "Récolte du matin.lnk", own + "Jeux/Course solaire.lnk", all + "Jeux/Studio/Jardins stellaires.lnk", all + "Course.lnk", all + "Course (fenêtre).lnk",
                     all + "Jeux/Désinstaller Course solaire.lnk", all + "Jeux/Retirer.lnk", all + "Lire.lnk", all + "Site.lnk", all + "Phare.lnk", all + "Serveur.lnk", all + "Oort NX.lnk",
                     all + "Ancien.lnk", all + "Port.lnk", all + "Steam.lnk", all + "Aide.url", all + "notes.txt"] { try put(file) }
        for program in ["jeux/course.exe", "jeux/jardins.exe", "jeux/recolte.exe", "jeux/unins000.exe", "jeux/lire.exe", "jeux/ancien.exe", "ports/port/port.exe", "oort/Oort NX.exe"] { try put(program) }
        try put("ports/port/recomplauncher.json", "{ not json")
        let c = try companion("windows")
        _ = try ask(c, "programs.add", ["program": .string(root + "/jeux/ancien.exe")])
        _ = try ask(c, "folders.add", ["path": .string(root + "/ports")])
        let all17 = try found(c, [
            "Récolte du matin.lnk": link("jeux/recolte.exe"), "Course solaire.lnk": link("jeux/course.exe"), "Jardins stellaires.lnk": link("jeux/jardins.exe", ["-w", "deux mots"]),
            "Course.lnk": link("jeux/course.exe"), "Course (fenêtre).lnk": link("jeux/course.exe", ["-w"]), "Désinstaller Course solaire.lnk": link("jeux/lire.exe"),
            "Retirer.lnk": link("jeux/unins000.exe"), "Lire.lnk": link("jeux/lire.exe", ["C:\\jeux\\Lisez-moi.TXT"]), "Site.lnk": link("jeux/lire.exe", ["--app=https://example.com/"]),
            "Phare.lnk": link("jeux/parti.exe"), "Oort NX.lnk": link("oort/Oort NX.exe"), "Ancien.lnk": link("jeux/ancien.exe"), "Port.lnk": link("ports/port/port.exe"),
            "Steam.lnk": link("jeux/lire.exe", ["steam://rungameid/900600"]),
        ])
        XCTAssertEqual(names(all17), ["Course (fenêtre)", "Course solaire", "Jardins stellaires", "Récolte du matin"], "other options are another entry; the player's own name comes first")
        XCTAssertEqual(all17.map { $0["link"]?["opens"] }, ["course", "course", "jardins", "recolte"].map { .string(Paths.native(root + "/jeux/\($0).exe")) }, "the program, as the page shows it")
        XCTAssertEqual(all17[2]["path"], .string(root + "/" + all + "Jeux/Studio/Jardins stellaires.lnk"), "what choosing the line opens")
    }

    #if os(Windows)
    func testTheSameProgramWrittenInOtherLettersIsOneProgram() throws {
        let menu = "player/Microsoft/Windows/Start Menu/Programs/"
        for file in ["a.lnk", "b.lnk"] { try put(menu + file) }
        try put("jeux/course.exe")
        XCTAssertEqual(names(try found(try companion("windows"), ["a.lnk": link("jeux/course.exe"), "b.lnk": link("JEUX/Course.EXE")])), ["a"])
    }
    #endif

    // MARK: - Linux

    #if !os(Windows)
    private func entry(_ path: String, _ name: String, _ exec: String, _ more: String = "") throws {
        try put(path + ".desktop", "[Desktop Entry]\nType=Application\nName=\(name)\nExec=\(exec)\n\(more)\n")
    }

    func testTheApplicationsOfThePlayerTheSystemAndFlatpakGiveEachProgramOnce() throws {
        for program in ["sail", "lamp", "flatpak", "xdg-open"] { try put("home/.local/bin/" + program, runs: true) }
        let own = "home/.local/share/applications/", system = "usr/applications/", flatpak = "flatpak/exports/share/applications/"
        try entry(own + "sail", "Voile", "sail %U")
        try entry(system + "sail", "Sail", "sail --system")
        try entry(system + "kde/twin", "Twin", "\(root)/home/.local/bin/sail")
        try entry("local/applications/lamp", "Lampe", "lamp")
        try entry(flatpak + "org.example.Fathom", "Abysse", "flatpak run org.example.Fathom @@u %U @@")
        try entry("home/.local/share/flatpak/exports/share/applications/org.example.Reef", "Récif", "flatpak run org.example.Reef")
        // Put away by the player: the system's entry of the same name does not come back.
        try entry(own + "away", "Away", "lamp --away", "NoDisplay=true")
        try entry(system + "away", "Away", "lamp --away")
        try entry(own + "gone", "Gone", "lamp --gone", "Hidden=true")
        try entry(system + "gone", "Gone", "lamp --gone")
        try entry(system + "left", "Parti", "/nowhere/left")
        try entry(system + "remove", "Remove Sail", "sail --uninstall")
        try entry(system + "manual", "Manuel", "xdg-open /usr/share/doc/sail/manual.html")
        try entry(system + "site", "Site", "xdg-open https://example.com")
        try entry(system + "steam-game", "Fathom", "lamp steam://rungameid/900600")
        try put(system + "damaged.desktop", "{")
        let c = try companion("linux"), all = try found(c)
        XCTAssertEqual(names(all), ["Abysse", "Lampe", "Récif", "Voile"])
        XCTAssertEqual(all.map { $0["link"] }, [["kind": "flatpak", "found": true], ["kind": "app", "found": true], ["kind": "flatpak", "found": true], ["kind": "app", "found": true]])
        _ = try ask(c, "programs.add", ["program": try XCTUnwrap(all[0]["path"])])
        XCTAssertEqual(names(try found(c)), ["Lampe", "Récif", "Voile"], "one in the library is not offered again")
    }

    // Small on the disk, an entry that asks for its own name 20,000 times held the core for a minute.
    func testAnEntryThatAsksForItsNameWithoutEndDoesNotHoldTheMenu() throws {
        try put("home/.local/bin/sail", runs: true)
        try entry("usr/applications/a", String(repeating: "x", count: 20_000), "sail " + String(repeating: "%c", count: 20_000))
        try entry("usr/applications/b", "Voile", "sail")
        XCTAssertEqual(names(try found(try companion("linux"))), ["Voile"])
        XCTAssertLessThan(longest, 2)
    }

    func testAnEmulatorsGameIsNoDocument() throws {
        for program in ["emu", "xdg-open"] { try put("home/.local/bin/" + program, runs: true) }
        for (name, exec) in [("Mega Drive", "emu /copies/a.md"), ("Réglé", "emu --config /copies/a.txt"), ("Réglé aussi", "emu --config=/copies/a.txt /copies/a.iso"),
                             ("Notice", "emu /copies/a.txt"), ("Notes", "xdg-open /copies/a.md")] { try entry("usr/applications/" + name, name, exec) }
        XCTAssertEqual(names(try found(try companion("linux"))), ["Mega Drive", "Réglé", "Réglé aussi"])
    }

    // A server that is off can hold whoever asks. The folder stands for it: a program in it is not offered, so not asked for.
    func testAProgramOnANetworkDriveIsLeftOut() throws {
        for program in ["nas/box/sail", "nas/box/deep/lamp", "disk/sail", "over/sail", "home/.local/bin/here"] { try put(program, runs: true) }
        for (link, to) in [("home/.local/bin/linked", root + "/nas/box/sail"), ("away", "nas/box"), ("home/.local/bin/near", "../../../disk/sail"), ("home/loop", "loop")] {
            try FileManager.default.createSymbolicLink(atPath: root + "/" + link, withDestinationPath: to)
        }
        for (name, exec) in [("Serveur", "\(root)/nas/box/deep/lamp"), ("Lien", "linked"), ("Dossier lié", "\(root)/away/sail"), ("Détour", "\(root)/disk/../nas/box/sail"), ("Boucle", "\(root)/home/loop/sail"),
                             ("Disque", "\(root)/disk/sail"), ("Lien proche", "near"), ("Dessus", "\(root)/over/sail"), ("Ici", "here")] { try entry("usr/applications/" + name, name, exec) }
        try entry("usr/applications/essai", "Essai", "here --try", "TryExec=\(root)/nas/box/sail")
        // A disk mounted over an automatic mount is the one that is seen.
        // The table has no link in its paths; a Mac's temporary folder is behind one.
        let real = try XCTUnwrap(realpath(root, nil).map { String(cString: $0) })
        try put("mounts", "/dev/a / ext4 rw 0 0\nnas:/box \(real)/nas/box nfs4 rw 0 0\nauto \(real)/over autofs rw 0 0\n/dev/b \(real)/over ext4 rw 0 0\n")
        XCTAssertEqual(names(try found(try companion("linux"))), ["Dessus", "Disque", "Ici", "Lien proche"])
        try put("mounts", "/dev/a / ext4 rw 0 0\n")
        XCTAssertEqual(try found(try companion("linux")).count, 9, "all but the loop, without that drive")
    }

    // The file picker follows links: what it added is the file itself.
    func testAProgramAddedByTheFilePickerThroughALinkIsNotOfferedAgain() throws {
        try put("opt/course/course", runs: true)
        for name in ["course", "autre"] { try FileManager.default.createDirectory(atPath: root + "/home/.local/bin", withIntermediateDirectories: true)
            try FileManager.default.createSymbolicLink(atPath: root + "/home/.local/bin/" + name, withDestinationPath: root + "/opt/course/course") }
        try entry("usr/applications/course", "Course", "course")
        try entry("usr/applications/fenetre", "Fenêtre", "course -w")
        try entry("usr/applications/zautre", "Un autre nom", "autre -w")
        let c = try companion("linux")
        XCTAssertEqual(names(try found(c)), ["Course", "Fenêtre", "Un autre nom"], "links to one file can be several programs")
        _ = try ask(c, "programs.add", ["program": .string(root + "/home/.local/bin/course")])
        XCTAssertEqual(names(try found(c)), ["Fenêtre", "Un autre nom"], "with other options, it is another")
    }

    // The core answers the player in between, and stops at its time however long the menu is.
    func testALongMenuIsReadInPartsAndNoneOfItIsKept() throws {
        try put("home/.local/bin/sail", runs: true)
        for i in 0..<2000 { try entry("usr/applications/\(i % 20)/app\(i)", "App \(i)", "sail --number=\(i)") }
        let c = try companion("linux")
        c.menuSeconds = 60
        _ = try ask(c, "folders")
        let before = disk("data"), from = Date.now
        var parts = 0
        let all = try found(c, between: {
            XCTAssertNotNil(try ask(c, "files", ["path": .string(root + "/home")])["entries"])
            parts += 1
        })
        print("menu of 2000: \(Date.now.timeIntervalSince(from)) s in \(parts) parts, the longest \(longest) s")
        XCTAssertEqual(all.count, 2000)
        XCTAssertEqual(Array(names(all).prefix(3)), ["App 0", "App 1", "App 2"], "numbers in their order")
        XCTAssertGreaterThan(parts, 1, "never in one go")
        XCTAssertEqual(disk("data"), before, "no list, no name, no log")
        XCTAssertNil(c.menuReading, "nor in memory once given")

        c.menuSeconds = 0
        XCTAssertEqual(try found(c).count, 0, "out of time: what was read, and no error")
    }
    #endif

    func testAMenuThatIsNotThereOrIsEmptyGivesNothing() throws {
        for system in ["windows", "linux"] {
            XCTAssertEqual(try found(try companion(system)), [], system)
            try FileManager.default.removeItem(atPath: root + "/data")
        }
        XCTAssertEqual(try ask(try companion("linux"), "programs.found", ["more": true])["programs"], [], "asked for more of nothing")
    }

    // MARK: - The page to add one

    func testTheOptionsOfAShortcutAreShownAndCanBeChanged() throws {
        try put("Course.lnk")
        try put("jeu/course.exe")
        let c = try companion("windows"), path = CatalogJSON.string(root + "/Course.lnk")
        let words = ["-w", "deux mots", "", #"dit "oui""#, "l'eau", #"C:\a b\"#], link = link("jeu/course.exe", words)
        let about = try ask(c, "programs.about", ["path": path, "link": link])
        XCTAssertEqual(Arguments.split(about["args"]?.stringValue ?? ""), words, "written so that they read back as they were")
        for (args, kept) in [(about["args"], words), ("--seul", ["--seul"]), ("", []), (nil, words)] as [(CatalogJSON?, [String])] {
            var ask1: [String: CatalogJSON] = ["program": path, "link": link]
            ask1["args"] = args
            let id = try XCTUnwrap(try ask(c, "programs.add", .object(ask1))["added"])
            XCTAssertEqual(try ask(c, "launch.plan", ["id": id])["args"].strings, kept)
            _ = try ask(c, "programs.remove", ["key": try XCTUnwrap(try ask(c, "folders")["programs"].items.first?["key"])])
        }
    }
}
