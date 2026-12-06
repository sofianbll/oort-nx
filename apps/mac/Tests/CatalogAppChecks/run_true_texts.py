#!/usr/bin/env python3
"""Delete a game in each of the four cases, and one never built, and compare what the confirmation said with what left the disk.

The real view model on a synthetic library, in the shared probe home with a Trash of its own: no window, no sound, no
network, no game. Needs a debug build of the app (`scripts/check swift`).
"""
from audit_probe_host import run_host
from screen_host import package_name

HOST = r'''
import AppKit
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

var failures = 0
func require(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); failures += 1 }
}

@main struct TrueTextsProbe {
    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        L10n.setContext(.init(language: .english, region: "US"))
        let root = AppData.supportRoot.appendingPathComponent("true-texts")
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        let vm = AppViewModel(settingsStore: settings, catalog: .init(),
                              repository: .init(store: .init(directory: root)), registerNotifications: false)
        try? await Task.sleep(nanoseconds: 300_000_000)

        // `appURL`: the library entry points at an app, present or not. A game never built points at its own work folder,
        // which then stays on disk.
        let cases: [(app: Bool, cache: Bool, appURL: Bool, title: String, button: String, message: String)] = [
            (true, true, true, "Delete %@?", "Delete",
             "%@ and its build cache go to the Trash. Your game files and saves stay."),
            (true, false, true, "Delete %@?", "Delete", "%@ goes to the Trash. Your game files and saves stay."),
            (false, true, true, "Delete %@?", "Delete",
             "The game leaves the library and its build cache goes to the Trash. Your game files and saves stay."),
            (false, false, true, "Remove %@?", "Remove", "The game leaves the library. Nothing is deleted from this Mac."),
            (false, true, false, "Remove %@?", "Remove", "The game leaves the library. Nothing is deleted from this Mac."),
        ]
        for (index, expected) in cases.enumerated() {
            let name = "Case \(index)"
            let title = "010000000000A00\(index)"
            let source = root.appendingPathComponent("files/\(title).nsp")
            try files.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: source)
            let app = root.appendingPathComponent("Applications/\(name).app")
            if expected.app {
                try files.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
                try Data("<plist version=\"1.0\"><dict/></plist>".utf8)
                    .write(to: app.appendingPathComponent("Contents/Info.plist"))
            }
            let workspace = vm.core.appendingPathComponent("workspaces/\(title)")
            if expected.cache {
                try files.createDirectory(at: workspace.appendingPathComponent("\(title)_build"),
                                          withIntermediateDirectories: true)
            }
            var game = PortedGame(name: name, url: expected.appURL ? app : workspace, platform: .macApp, sizeBytes: 1,
                                  modificationDate: .now, titleId: title)
            game.status = expected.app ? .built : .notBuilt
            game.sources = [.init(url: source, kind: .base, titleId: title, sizeBytes: 1)]
            game.workspacePath = workspace.path
            game.buildCachePath = workspace.appendingPathComponent("\(title)_build").path
            vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [game], enableSource: true))
            let stored = vm.libraryGames.first { $0.titleId == title }!

            let copy = GameRemovalCopy(gameName: stored.name, plan: vm.removalPlan(for: stored))
            require(copy.title == String(format: expected.title, name), "\(name): title \(copy.title)")
            require(copy.confirmTitle == expected.button, "\(name): button \(copy.confirmTitle)")
            let message = expected.message.replacingOccurrences(of: "%@", with: name)
            require(copy.message == message, "\(name): message \(copy.message)")
            vm.deletePortedGame(stored)
            require(vm.alertMessage == nil, "\(name): \(vm.alertMessage ?? "")")
            require(!vm.libraryGames.contains { $0.titleId == title }, "\(name): leaves the library")
            require(files.fileExists(atPath: app.path) == false, "\(name): no app is left")
            require(files.fileExists(atPath: workspace.path) == (expected.cache && !expected.appURL),
                    "\(name): the build cache goes only when the confirmation says so")
            require(files.fileExists(atPath: source.path), "\(name): the game file stays")
        }
        if failures > 0 { exit(1) }
        print("True texts: the removal confirmations match what goes to the Trash: PASS")
    }
}
'''

run_host(HOST, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
