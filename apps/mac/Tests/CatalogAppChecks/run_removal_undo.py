#!/usr/bin/env python3
"""Remove waits for its Undo time (Settings → Library → Games): nothing leaves the disk before, Undo keeps everything.

The real view model on a synthetic library, in the shared probe home with a Trash of its own: no window, no sound, no
network, no game. Needs a debug build of the app (`scripts/check swift`).
"""
from audit_probe_host import run_host
from screen_host import package_name

HOST = r'''
import AppKit
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

var failures = 0
func require(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); failures += 1 }
}

/// The notice as the shell holds it, in a window that is never ordered on screen.
@MainActor final class Layer {
    private let vm: AppViewModel
    private let host = NSHostingView(rootView: AnyView(EmptyView()))
    private let window: NSWindow
    init(_ vm: AppViewModel) {
        self.vm = vm
        host.frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
        window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
    }
    func show(covered: Bool) {
        host.rootView = AnyView(UndoNoticeLayer(offers: vm.undoOffers, tips: vm.tips, isBlocked: covered, isBelowCard: false,
                                                focus: .constant(NoticeFocus()), onUndo: {}, onTurnOffTips: {},
                                                onPause: { [vm] in vm.pauseUndoCountdown($0) })
            .seleneCanvasRoot()
            .environment(\.nxAppLocale, L10n.context))
        for _ in 0..<20 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
        }
        precondition(!window.isVisible)
    }
    func close() { window.contentView = nil }
}

@main struct RemovalUndoProbe {
    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        L10n.setContext(.init(language: .english, region: "US"))
        let root = AppData.supportRoot.appendingPathComponent("removal-undo")
        let files = FileManager.default
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        let vm = AppViewModel(settingsStore: settings, catalog: .init(),
                              repository: .init(store: .init(directory: root)), registerNotifications: false)
        try? await Task.sleep(nanoseconds: 300_000_000)

        var made = 0
        /// A built game: its app, its game file, its entry in the library.
        func game(_ name: String) throws -> (game: PortedGame, app: URL, file: URL) {
            made += 1
            let title = "010000000000C00\(made)"
            let file = root.appendingPathComponent("files/\(title).nsp")
            let app = root.appendingPathComponent("Applications/\(name).app")
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
            try Data([1]).write(to: file)
            try Data("<plist version=\"1.0\"><dict/></plist>".utf8).write(to: app.appendingPathComponent("Contents/Info.plist"))
            var game = PortedGame(name: name, url: app, platform: .macApp, sizeBytes: 1, modificationDate: .now, titleId: title)
            game.status = .built
            game.sources = [.init(url: file, kind: .base, titleId: title, sizeBytes: 1)]
            vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [game], enableSource: true))
            return (vm.libraryGames.first { $0.titleId == title }!, app, file)
        }
        func here(_ game: PortedGame) -> Bool { vm.libraryGames.contains { $0.id == game.id } }
        func exists(_ url: URL) -> Bool { files.fileExists(atPath: url.path) }

        // Undo: nothing has left, and nothing leaves afterwards.
        require(settings.settings.removeUndoDelay == .ten, "ten seconds by default")
        let kept = try game("Kept")
        vm.removeGame(kept.game)
        require(vm.undoOffers.pendingSubject == kept.game.id && vm.undoOffers.countdown?.total == 10, "Remove waits ten seconds")
        require(here(kept.game) && exists(kept.app), "nothing leaves before the time is up")
        require(vm.undoOffers.perform() && vm.undoOffers.pendingSubject == nil, "Undo ends the wait")
        require(!vm.undoOffers.finish() && here(kept.game) && exists(kept.app), "after Undo the game stays")

        // A cloud-only confirmation must never let the countdown remove a local app.
        vm.removeGame(kept.game, catalogOnly: true)
        require(vm.undoOffers.pendingSubject == kept.game.id, "catalog-only removal also waits")
        require(vm.undoOffers.finish() && here(kept.game) && exists(kept.app), "the countdown preserves the catalog-only restriction")
        require(vm.alertMessage?.contains("now has local files") == true, vm.alertMessage ?? "no catalog-only refusal")
        vm.alertMessage = nil

        // The time is up: the game leaves and its app goes to the Trash; its file stays. A second Remove changes nothing.
        let gone = try game("Gone")
        vm.removeGame(gone.game)
        vm.removeGame(gone.game)
        require(here(gone.game) && exists(gone.app), "a second Remove of the same game does not end the wait")
        require(vm.undoOffers.finish(), "the time is up")
        require(vm.alertMessage == nil, "\(vm.alertMessage ?? "")")
        require(!here(gone.game) && !exists(gone.app) && exists(gone.file), "the game leaves, only its app goes to the Trash")

        // While it waits, its files, builds, transfers and other Undo offers leave it as it is.
        let busy = try game("Busy")
        vm.removeGame(busy.game)
        vm.removeSources(for: busy.game)
        require(exists(busy.file) && vm.libraryGames.first { $0.id == busy.game.id }?.sources == busy.game.sources,
                "Delete game files waits too")
        vm.porting.startBuild(for: busy.game)
        require(vm.porting.activeBuildRequest == nil && vm.buildQueue.isEmpty, "no build starts")
        vm.offerHiddenUndo(busy.game.id)
        vm.offerFavoriteUndo(busy.game.id)
        require(vm.undoOffers.pendingSubject == busy.game.id && here(busy.game), "another Undo on the same game keeps the wait")

        // A build that started meanwhile: the game stays, and the message names it.
        vm.isBuilding = true
        require(vm.undoOffers.finish(), "the time is up during a build")
        require(here(busy.game) && exists(busy.app), "a build keeps the game")
        require(vm.alertMessage?.hasPrefix("Busy is still in your library. ") == true, vm.alertMessage ?? "no message")
        vm.alertMessage = nil
        vm.isBuilding = false

        // The entry changed since the confirmation: nothing it did not name goes to the Trash.
        vm.removeGame(busy.game)
        vm.applyCatalog(try vm.catalogRepository.updateNXNative(id: busy.game.id) { $0.sources = [] })
        require(vm.undoOffers.finish() && here(busy.game) && exists(busy.app), "a changed entry is not removed")
        require(vm.alertMessage != nil, "and the player is told")
        vm.alertMessage = nil

        // Another copy took its place at the same path (Add a game adopted one): the new one is not removed.
        let swapped = try game("Swapped")
        vm.removeGame(swapped.game)
        // Replaced in the Finder, the catalog none the wiser (same path, same date): another folder now.
        let stand = root.appendingPathComponent("stand-in.app")
        try files.createDirectory(at: stand.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try files.removeItem(at: swapped.app)
        try files.moveItem(at: stand, to: swapped.app)
        require(vm.undoOffers.finish() && here(swapped.game) && exists(swapped.app), "a replaced copy is not removed")
        require(vm.alertMessage?.contains("It changed while you waited.") == true, vm.alertMessage ?? "no message")
        vm.alertMessage = nil

        // Same folder, scanned again meanwhile (a new date in the catalog): it is still the one confirmed.
        let rescanned = try game("Rescanned")
        vm.removeGame(rescanned.game)
        vm.applyCatalog(try vm.catalogRepository.updateNXNative(id: rescanned.game.id) { $0.modificationDate = .now.addingTimeInterval(60) })
        require(vm.undoOffers.finish() && !here(rescanned.game) && !exists(rescanned.app), "the same folder, rescanned, is removed")

        // None: at once, without a notice.
        settings.settings.removeUndoDelay = .off
        let now = try game("Now")
        vm.removeGame(now.game)
        require(vm.undoOffers.offer == nil && !here(now.game) && !exists(now.app), "None removes at once")

        // The real timer, five seconds: paused it waits, then it runs out by itself.
        settings.settings.removeUndoDelay = .five
        let timed = try game("Timed")
        vm.removeGame(timed.game)
        vm.pauseUndoCountdown(true)
        try? await Task.sleep(nanoseconds: 6_000_000_000)
        require(here(timed.game) && vm.undoOffers.pendingSubject == timed.game.id, "paused, it waits")
        vm.pauseUndoCountdown(false)
        for _ in 0..<80 where here(timed.game) { try? await Task.sleep(nanoseconds: 100_000_000) }
        require(!here(timed.game) && !exists(timed.app), "it runs out by itself")

        // None chosen while another removal waits: that one leaves first, then this one at once.
        settings.settings.removeUndoDelay = .ten
        let first = try game("First")
        vm.removeGame(first.game)
        settings.settings.removeUndoDelay = .off
        let second = try game("Second")
        vm.removeGame(second.game)
        require(!here(first.game) && !here(second.game) && vm.undoOffers.offer == nil, "the first leaves before the second")

        // A screen over the notice (Settings, the menu): the player cannot see the time left, so it waits.
        settings.settings.removeUndoDelay = .ten
        let covered = try game("Covered")
        vm.removeGame(covered.game)
        let layer = Layer(vm)
        layer.show(covered: false)
        require(vm.undoOffers.countdown?.isPaused == false, "in plain sight, the time goes on")
        layer.show(covered: true)
        require(vm.undoOffers.countdown?.isPaused == true, "under a screen, the time waits")
        layer.show(covered: false)
        require(vm.undoOffers.countdown?.isPaused == false, "the screen gone, it goes on")
        require(vm.undoOffers.perform() && here(covered.game), "and Undo still keeps the game")
        layer.close()

        if failures > 0 { exit(1) }
        print("Removal: it waits for its Undo time, Undo keeps everything, nothing leaves the disk before: PASS")
    }
}
'''

run_host(HOST, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
