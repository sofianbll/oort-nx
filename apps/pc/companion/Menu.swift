import Foundation
import OortLibrary

/// The programs of this computer's menu (the Start menu, or the applications of Linux), offered before the file picker.
/// They are read when the page asks, a part at a time so the core answers the player in between, and forgotten once
/// given: none is kept, logged or sent. Nothing here says which one is a game.
extension Companion {
    struct MenuReading {
        var files: ArraySlice<String>
        var programs: [MenuProgram] = []
        let until: Date
    }

    struct MenuProgram {
        let name: String, path: String, start: Start, link: CatalogJSON
    }

    /// Folders inside folders, seconds one part takes, and shortcuts the host reads at once.
    private static let menuDepth = 5, menuPart = 0.1, menuLinks = 16

    /// `more` while there is something left to read: the page asks again. On Windows `read` names shortcuts, and the host
    /// gives back in `links` what it read in them (src-tauri/src/lib.rs, `found`).
    func menuPrograms(_ p: CatalogJSON) -> CatalogJSON {
        let windows = setup.system == "windows", links = windows ? p["links"] : nil
        if links == nil, p["more"]?.boolValue != true {
            let until = Date.now.addingTimeInterval(menuSeconds)
            menuReading = MenuReading(files: menuFiles(until)[...], until: until)
        }
        guard var reading = menuReading else { return ["programs": []] }
        menuReading = nil
        var toRead: [String] = []
        if links != nil {
            for one in links.items {
                guard let path = one["path"]?.stringValue, let start = try? start(path, link: one["link"]).start else { continue }
                reading.programs.append(MenuProgram(name: start.name ?? "", path: path, start: start,
                                                    link: ["kind": "shortcut", "found": true, "opens": .string(Paths.native(start.program))]))
            }
        } else if windows {
            toRead = Array(reading.files.prefix(Self.menuLinks))
            reading.files = reading.files.dropFirst(Self.menuLinks)
        } else {
            let pause = Date.now.addingTimeInterval(Self.menuPart), languages = languages, folders = programFolders, isAway = networkCheck()
            while Date.now < pause, let path = reading.files.popFirst() {
                guard let entry = DesktopEntry(path, languages: languages, folders: folders, isAway: isAway), entry.isShown, let program = entry.program else { continue }
                reading.programs.append(MenuProgram(name: entry.name ?? ((path as NSString).lastPathComponent as NSString).deletingPathExtension, path: path,
                                                    start: Start(program: program, args: entry.args), link: ["kind": entry.isFlatpak ? "flatpak" : "app", "found": true]))
            }
        }
        // Out of time, what was read is given: the file picker finds the rest.
        if Date.now < reading.until, !reading.files.isEmpty || !toRead.isEmpty {
            menuReading = reading
            return ["more": true, "read": .list(toRead)]
        }
        return ["programs": .array(offered(reading.programs).map { ["name": .string($0.name), "path": .string($0.path), "link": $0.link] })]
    }

    /// The files of the menu, folder by folder. On Linux an entry of the player's own, even one that is put away, stands
    /// for every entry of the same name after it (freedesktop.org Desktop Entry, desktop file ID).
    private func menuFiles(_ until: Date) -> [String] {
        let windows = setup.system == "windows", menus = menus().map(\.folders)
        let roots = windows ? menus.flatMap(\.self) : Array(menus[0].prefix(1)) + menus[1] + Array(menus[0].dropFirst())
        var files: [String] = [], ids: Set<String> = []
        for root in roots {
            var level = [""]
            for _ in 0..<Self.menuDepth {
                var inside: [String] = []
                for folder in level {
                    for name in Library.names(Paths.join(root, folder)) {
                        guard files.count < Self.shownNames, Date.now < until else { return files }
                        let file = folder.isEmpty ? name : folder + "/" + name, path = Paths.join(root, file)
                        if name.lowercased().hasSuffix(windows ? ".lnk" : ".desktop") {
                            if windows || ids.insert(file.replacingOccurrences(of: "/", with: "-")).inserted { files.append(path) }
                        } else if isFolder(path) { inside.append(file) }
                    }
                }
                level = inside
            }
        }
        return files
    }

    /// Each program once, by name: not Oort NX, not what the library has, and nothing that only removes or shows something.
    private func offered(_ all: [MenuProgram]) -> [MenuProgram] {
        func letters(_ path: String) -> String { setup.system == "windows" ? path.lowercased() : path }
        // Not the file a link leads to: several programs can be links to one. The library can have that file itself, for
        // the file picker follows links.
        func opens(_ program: String, _ args: [String]) -> [String] { [letters(program)] + args }
        let known = Set(shelf.programs.map { opens($0.program, $0.args) })
        var seen = known
        let own = setup.app.isEmpty ? nil : letters(Paths.real(setup.app))
        let folders = Set(games.compactMap { game -> String? in if case .program = game.source { nil } else { letters(Paths.real(game.folder)) } })
        func isOfAGame(_ program: String) -> Bool {
            var folder = Paths.parent(program)
            while let one = folder {
                if folders.contains(one) { return true }
                folder = Paths.parent(one)
            }
            return false
        }
        return all.filter { one in
            let real = letters(Paths.real(one.start.program))
            return real != own && !Self.isNoProgram(one) && !isOfAGame(real) && !known.contains(opens(real, one.start.args)) && seen.insert(opens(one.start.program, one.start.args)).inserted
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// An uninstaller, a document, a page of the web, or a game Steam starts (Steam has its own line in Add game).
    private static func isNoProgram(_ one: MenuProgram) -> Bool {
        let file = ((one.start.program as NSString).lastPathComponent as NSString).deletingPathExtension
        let words = ([one.name, file] + one.start.args).map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        // English and Inno Setup's, then the interface's other languages.
        let removes = ["uninst", "unins0", "desinstal", "deinstall", "disinstall", "卸载"]
        // Not "md": a Mega Drive game ends so too.
        let shows: Set = ["txt", "pdf", "htm", "html", "chm", "hlp", "rtf", "doc", "docx", "url"]
        return ["msiexec", "xdg-open"].contains(words[1]) || words.contains { word in removes.contains { word.contains($0) } }
            || zip(words.dropFirst(1), words.dropFirst(2)).contains { before, word in
                // After an option, or in one, a file is what the option needs, not what the program shows.
                word == "-applaunch" || ["http://", "https://", "steam://"].contains { word.contains($0) }
                    || !word.hasPrefix("-") && !before.hasPrefix("-") && shows.contains((word as NSString).pathExtension)
            }
    }
}
