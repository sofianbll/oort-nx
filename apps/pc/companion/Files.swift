import Foundation
import OortLibrary

/// The file picker: names, sizes and the places of this computer. No file listed is copied, changed or started. Only two
/// things are read: the shortcuts, when a program is chosen, and the games in a folder of games, as the library counts them.
extension Companion {
    /// Names shown at once. A search looks through all of them.
    static let shownNames = 4000

    private static let networkKinds: Set = ["autofs", "cifs", "smb3", "nfs", "nfs4", "davfs", "fuse.davfs2", "fuse.rclone", "fuse.sshfs"]

    // MARK: - Places

    /// The places at the side of the picker, in order; one that is not there is left out.
    func places() -> CatalogJSON {
        func one(_ kind: String, _ path: String) -> CatalogJSON? {
            path.isEmpty || !isFolder(path) ? nil : ["kind": .string(kind), "path": .string(Paths.real(path))]
        }
        let menus = menus().compactMap { menu in menu.folders.first(where: isFolder).flatMap { one(menu.kind, $0) } }
        let drives: [CatalogJSON] = drives().map { ["kind": "drive", "path": .string($0.path), "name": .string($0.name)] }
        let own = setup.system == "windows"
            ? menus + [one("desktop", setup.desktop), one("downloads", setup.downloads), one("documents", setup.documents)].compactMap(\.self) + drives
            : [one("home", setup.home)].compactMap(\.self) + menus + [one("downloads", setup.downloads)].compactMap(\.self) + drives + [one("computer", "/")].compactMap(\.self)
        return ["places": .array(own)]
    }

    /// Menus of programs: the player's own folder and the one for everybody, shown as one.
    func menus() -> [(kind: String, folders: [String])] {
        if setup.system == "windows" {
            return [("start", [setup.config, setup.shared].filter { !$0.isEmpty }.map { Paths.join($0, "Microsoft/Windows/Start Menu/Programs") })]
        }
        let own = Paths.join(setup.home, ".local/share")
        return [("applications", ([own] + setup.shares).map { Paths.join($0, "applications") }),
                ("flatpak", [Paths.join(own, "flatpak"), setup.flatpak].map { Paths.join($0, "exports/share/applications") })]
    }

    /// The menu `path` is in, where in it, and every folder that makes up this part of it.
    private func menu(at path: String) -> (kind: String, inside: [String], folders: [String])? {
        for menu in menus() {
            let roots = menu.folders.filter(isFolder).map(Paths.real)
            guard let root = roots.first(where: { $0 == path || Paths.isInside(path, $0) }) else { continue }
            let inside = Array(Paths.parts(path).dropFirst(Paths.parts(root).count))
            return (menu.kind, inside, roots.map { inside.reduce($0, Paths.join) }.filter(isFolder))
        }
        return nil
    }

    /// The drives of a Windows computer; on Linux, the ones mounted where a desktop, or the player, puts them.
    private func drives() -> [(name: String, path: String)] {
        #if os(Windows)
        let all = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map { (name: "\($0):", path: "\($0):/") }.filter { isFolder($0.path) }
        #else
        var seen: Set<String> = []
        let all = mounted().compactMap { path, isNetwork -> (name: String, path: String)? in
            // A server that is off can hold whoever looks at its folder: it is listed as it is mounted, and only looked at once opened.
            guard setup.driveFolders.contains(where: { Paths.isInside(path, $0) }), seen.insert(path).inserted, isNetwork || isFolder(path) else { return nil }
            return ((path as NSString).lastPathComponent, path)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        #endif
        knownDrives.formUnion(all.map(\.path))
        return all
    }

    /// Linux: every folder something is mounted on, in the order it was.
    private func mounted() -> [(path: String, isNetwork: Bool)] {
        let table = FileHandle(forReadingAtPath: setup.mounts).flatMap { try? $0.readToEnd() } ?? Data()
        return String(decoding: table, as: UTF8.self).split(separator: "\n").compactMap { line in
            let words = line.split(separator: " ")
            guard words.count > 1 else { return nil }
            // The table writes these four as octal numbers.
            let path = [("\\040", " "), ("\\011", "\t"), ("\\012", "\n"), ("\\134", "\\")].reduce(String(words[1])) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
            return (path, words.count > 2 && Self.networkKinds.contains(String(words[2])))
        }
    }

    /// Linux: says whether a path leads to a network drive, by the mounts and the links on its way. The drive itself is
    /// never asked: one whose server is off can hold whoever does.
    func networkCheck() -> (String) -> Bool {
        // The last thing mounted on a folder is the one that is seen there.
        let network = Set(Dictionary(mounted().map { ($0.path, $0.isNetwork) }) { $1 }.filter(\.value).keys)
        if network.isEmpty { return { _ in false } }
        return { path in
            var at = "/", rest = path.split(separator: "/").map(String.init)[...], links = 0
            while let next = rest.popFirst() {
                if next == "." { continue }
                if next == ".." { at = Paths.parent(at) ?? "/"; continue }
                let here = Paths.join(at, next)
                if network.contains(here) { return true }
                guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: here) else { at = here; continue }
                links += 1
                if links > 40 { return false } // a loop, which starts nothing
                if target.hasPrefix("/") { at = "/" }
                rest = target.split(separator: "/").map(String.init) + rest
            }
            return false
        }
    }

    private func isThere(_ drive: String) -> Bool {
        #if os(Windows)
        return isFolder(drive)
        #else
        // Unmounted, a drive can leave its empty folder behind.
        return drives().contains { $0.path == drive }
        #endif
    }

    // MARK: - A folder

    /// One folder: folders first, then the files asked for. `problem` says why there is nothing to show, and `parent` is
    /// then the nearest folder that is still there.
    func files(_ p: CatalogJSON) -> CatalogJSON {
        let asked = p["path"]?.stringValue ?? ""
        #if os(Windows)
        if asked.isEmpty {
            return ["path": "", "parent": .null, "entries": .array(drives().map { ["name": .string(Paths.native($0.path)), "path": .string($0.path), "folder": true] })]
        }
        #endif
        let path = Paths.real(!asked.isEmpty ? asked : setup.home.isEmpty ? "/" : setup.home)
        var out: [String: CatalogJSON] = ["path": .string(path), "shown": .string(shown(path)), "entries": .array([])]
        func none(_ problem: String, from: String? = nil) -> CatalogJSON {
            var above = Paths.parent(from ?? path)
            while let folder = above, !isFolder(folder) { above = Paths.parent(folder) }
            out["parent"] = parent(above)
            out["problem"] = .string(problem)
            return .object(out)
        }
        if let drive = knownDrives.first(where: { $0 == path || Paths.isInside(path, $0) }), !isThere(drive) { return none("drive-missing", from: drive) }
        guard isFolder(path) else { return none("folder-missing") }
        let menu = menu(at: path)
        let read = (menu?.folders ?? [path]).compactMap { folder in (try? Library.read(folder)).map { (folder, $0) } }
        guard !read.isEmpty else { return none("folder-closed") }

        let search = p["search"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let hidden = p["hidden"]?.boolValue ?? false, onlyFolders = p["folders"]?.boolValue ?? false, programs = p["programs"]?.boolValue ?? false
        let wanted = Set(p["extensions"].strings.map { $0.lowercased() })
        var names: Set<String> = [], folders: [Entry] = [], files: [Entry] = [], steam: Set<UInt32>?
        for (folder, all) in read {
            for name in all {
                var one = Entry(name: name, path: Paths.join(folder, name))
                guard hidden || !one.isHidden, names.insert(name).inserted else { continue }
                let inside = isFolder(one.path)
                if !inside {
                    guard !onlyFolders, wanted.isEmpty || wanted.contains((name as NSString).pathExtension.lowercased()) else { continue }
                    if programs {
                        let shown = describe(one.path, steam: &steam)
                        guard let name = shown.name else { continue }
                        (one.name, one.link) = (name, shown.link)
                    }
                }
                guard search.isEmpty || one.name.localizedStandardContains(search) else { continue }
                if inside { folders.append(one) } else { files.append(one) }
            }
        }
        if read.count > 1 { folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        if read.count > 1 || files.contains(where: { $0.link != .null }) { files.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        // Hidden names come after the others: a home folder on Linux starts with dozens of them.
        if hidden { (folders, files) = (folders.filter { !$0.isHidden } + folders.filter(\.isHidden), files.filter { !$0.isHidden } + files.filter(\.isHidden)) }
        let shown = folders.prefix(Self.shownNames)
        out["entries"] = .array(shown.map { ["name": .string($0.name), "path": .string($0.path), "folder": true, "hidden": .bool($0.isHidden)] }
            + files.prefix(Self.shownNames - shown.count).map { file in
                let size = (try? FileManager.default.attributesOfItem(atPath: Paths.real(file.path)))?[.size] as? NSNumber
                return ["name": .string(file.name), "path": .string(file.path), "folder": false, "hidden": .bool(file.isHidden),
                        "size": size.map { .number($0.doubleValue) } ?? .null, "program": .bool(programs && isProgram(file.path)), "link": file.link]
            })
        out["parent"] = parent(Paths.parent(path))
        out["empty"] = .bool(names.isEmpty)
        if folders.count + files.count > Self.shownNames { out["limit"] = .number(Self.shownNames) }
        if let menu { out["place"] = ["kind": .string(menu.kind), "inside": .list(menu.inside)] }
        if onlyFolders, search.isEmpty { out["games"] = .number(Library.scan(Shelf(folders: [path]), favorites: []).count) }
        return .object(out)
    }

    private struct Entry {
        var name: String, link = CatalogJSON.null
        let path: String, isHidden: Bool

        init(name: String, path: String) {
            (self.name, self.path) = (name, path)
            #if os(Windows)
            isHidden = name.hasPrefix(".") || (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isHiddenKey]))?.isHidden == true
            #else
            isHidden = name.hasPrefix(".")
            #endif
        }
    }

    private func isProgram(_ path: String) -> Bool {
        setup.system == "windows" ? ["exe", "bat", "cmd"].contains((path as NSString).pathExtension.lowercased()) : FileManager.default.isExecutableFile(atPath: path)
    }

    /// Above a drive is the list of drives.
    private func parent(_ path: String?) -> CatalogJSON { path.map(CatalogJSON.string) ?? (setup.system == "windows" ? "" : .null) }

    /// The player's own folder is `~`, as Linux writes it.
    private func shown(_ path: String) -> String {
        guard setup.system != "windows", !setup.home.isEmpty else { return Paths.native(path) }
        let home = Paths.real(setup.home)
        if path == home { return "~" }
        return Paths.isInside(path, home) ? "~/" + Paths.parts(path).dropFirst(Paths.parts(home).count).joined(separator: "/") : path
    }
}
