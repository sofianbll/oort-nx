#!/usr/bin/env python3
"""One state per game on whole screens, on the shared Debug app: Spotlight, Details and Collection, tiles included.

While a game builds, installs or waits its turn, an earlier failed upload, a finished download and the last failed build
must change no pixel and leave the cloud button silent for VoiceOver; at rest they must show and be read. Also draws, to be
looked at, a build stopped by a mod and the Activity Center."""
import sys
import tempfile
from pathlib import Path

from audit_probe_host import run_host
from screen_host import ICON, header, package_name

SCENARIO = r'''
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        settings.settings.showClock = false
        let vm = AppViewModel(settingsStore: settings, catalog: .init(), repository: .init(store: .init(directory: data)))
        let cloud = vm.cloudLibrary, fr = AppLocale(language: .french, region: "FR")
        L10n.setContext(fr)
        MoonlightBackdrop.oortProbeStill = true
        MoonlightStill.oortProbeSynchronous = true
        SeleneArtBackground.oortProbeNoArtLayer = true
        AppLocaleDefault.oortProbeLocale.withLock { $0 = fr }
        let backend = RcloneStorageBackend(remote: "fixture", root: "Games") { _, _, _ in
            preconditionFailure("The game state probe must not read cloud storage")
        }
        cloud.oortProbeInstallArchives(CloudGameArchive(backend: backend),
                                       sources: CloudGameSources(backend: backend, root: "Games/GameFiles"))
        cloud.catalogChecked = true

        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        func game(_ name: String, _ title: String) throws -> PortedGame {
            let file = data.appendingPathComponent(name + ".nsp")
            try Data([0]).write(to: file)
            var game = PortedGame(name: name, url: data.appendingPathComponent(name), platform: .macApp, sizeBytes: 1,
                                  modificationDate: .now, titleId: title)
            game.sources = [.init(url: file, name: file.lastPathComponent, sizeBytes: 1, type: .base)]
            game.status = .notBuilt
            return game
        }
        let id = try {
            let games = [try game("Observatoire lunaire", "0100000000001000"), try game("Jardin solaire", "0100000000002000")]
            vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: games, enableSource: true))
            return vm.libraryGames.first { $0.name == "Observatoire lunaire" }!.id
        }()
        cloud.localSourceIDs = Set(vm.libraryGames.map(\.id))
        vm.homeSeen = true
        vm.librarySelection.query.filter = .all
        vm.librarySelection.selectedGameID = id
        vm.spotlight.selectedKey = SpotlightItem.game(id).key
        vm.spotlight.focus = .row // The tile and the game's head are both in view.
        let history = PlaySessionStore(fileURL: data.appendingPathComponent("sessions.json"))
        let art = ArtworkStore(), running = RunningGameMonitor(), mods = ModStoreHost(), router = AppRouter(settings: settings)
        router.setInitialRoute(.library)

        enum Work: String, CaseIterable { case rest, porting, installing, queued }
        let earlierApp = data.appendingPathComponent("Observatoire lunaire.app"), files = data.appendingPathComponent("Observatoire lunaire")
        try FileManager.default.createDirectory(at: earlierApp, withIntermediateDirectories: true)
        /// The catalog as a build leaves it: it says nothing of the build under way.
        func set(_ work: Work, past: Bool, playable: Bool = false, reason: PortingFailureReason = .init(kind: .diskFull)) throws {
            vm.isBuilding = work == .porting || work == .installing
            vm.currentBuildGameID = vm.isBuilding ? id : nil
            vm.buildQueue = work == .queued ? [id] : []
            vm.portingProgress = nil
            if vm.isBuilding {
                var progress = PortingProgress()
                progress.apply(.stage(k: 2, n: 5, name: "extract", step: "Lecture des fichiers"))
                if work == .installing { progress.finish(success: true) }
                vm.portingProgress = progress
            }
            vm.applyCatalog(try vm.catalogRepository.updateNXNative(id: id) {
                $0.url = playable ? earlierApp : files
                $0.status = playable ? .built : past ? .failed : .notBuilt
                $0.portingFailure = past ? .failed : nil
                $0.portingFailureReason = past ? reason : nil
            })
            cloud.states[id] = .init()
            guard past else { return }
            cloud.update(id) {
                $0.issue = (.app, "Ancien envoi interrompu", true)
                $0.completedItem = .sources
            }
        }

        /// Pixels that a person could tell apart.
        func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Int {
            precondition(a.bytesPerPlane == b.bytesPerPlane && a.samplesPerPixel == b.samplesPerPixel)
            let samples = a.samplesPerPixel, row = a.bytesPerRow, left = a.bitmapData!, right = b.bitmapData!
            var count = 0
            // Whole rows first: two screens that must match nearly always do, and this host is not optimised.
            for start in stride(from: 0, to: a.bytesPerPlane, by: row) where memcmp(left + start, right + start, row) != 0 {
                for pixel in stride(from: start, to: start + row, by: samples)
                where (0..<min(3, samples)).contains(where: { abs(Int(left[pixel + $0]) - Int(right[pixel + $0])) > 12 }) {
                    count += 1
                }
            }
            return count
        }

        // SwiftUI builds the tree VoiceOver reads only when an assistive client asks: the probe is that client.
        (NSApplication.shared as NSObject).perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true,
                                                   with: "AXEnhancedUserInterface")
        /// What VoiceOver reads on every button with this name. SwiftUI's nodes answer the selectors without the protocol.
        func spoken(_ name: String, in object: NSObject) -> [String] {
            func value(_ key: String) -> Any? {
                object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
            }
            let isNamed = value("accessibilityRole") as? String == "AXButton"
                && [value("accessibilityLabel") as? String, value("accessibilityTitle") as? String].contains(name)
            let own = isNamed ? [value("accessibilityValue") as? String ?? ""] : []
            return own + (value("accessibilityChildren") as? [NSObject] ?? []).flatMap { spoken(name, in: $0) }
        }
        var cloudButton: [String: [String]] = [:]

        // A window that is never shown: the screens settle as in the app.
        func shot<V: View>(_ name: String, _ view: V) throws -> NSBitmapImageRep {
            let host = NSHostingView(rootView: ZStack { SeleneBackdrop(still: true); view }
                .environment(\.nxAppLocale, fr).environment(\.colorScheme, .dark)
                .environment(\.seleneShowButtonHints, false).environment(\.seleneButtonNames, .xbox)
                .environment(\.seleneReduceMotion, true).seleneCanvasRoot(zoom: 1))
            host.frame.size = .init(width: 1440, height: 810)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            window.layoutIfNeeded()
            func drawn(after seconds: TimeInterval) -> NSBitmapImageRep {
                let end = Date().addingTimeInterval(seconds)
                while Date() < end {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.016))
                    host.layoutSubtreeIfNeeded()
                }
                let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: bitmap)
                return bitmap
            }
            // Past the head's reveal (0.42 s, then a 0.4 s fade), then until nothing moves: a busy Mac is late.
            var bitmap = drawn(after: 1)
            for _ in 0..<20 {
                let next = drawn(after: 0.1), settled = difference(bitmap, next) == 0
                bitmap = next
                if settled { break }
            }
            precondition(!window.isVisible)
            cloudButton[name] = spoken(L10n.text("Cloud library"), in: host)
            try bitmap.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
            return bitmap
        }
        func screens(_ name: String) throws -> [(String, NSBitmapImageRep)] {
            let game = vm.libraryGames.first { $0.id == id }!
            return [
                ("home", try shot("home-" + name, SpotlightView(viewModel: vm, router: router, settings: settings,
                    playSessions: history, runningGames: running, artwork: art, storeHost: mods))),
                ("details", try shot("details-" + name, GameDetailView(viewModel: vm, setup: vm.setup, store: vm.store,
                    router: router, settings: settings, playSessions: history, runningGames: running, artwork: art, game: game))),
                ("collection", try shot("collection-" + name, CollectionView(viewModel: vm, router: router,
                    settings: settings, playSessions: history, artwork: art))),
            ]
        }
        var problems: [String] = []
        for playable in [false, true] {
            for work in Work.allCases {
                let name = work.rawValue + (playable ? "-playable" : "")
                try set(work, past: false, playable: playable)
                let clean = try screens(name)
                try set(work, past: true, playable: playable)
                let after = try screens(name + "-past")
                for (a, b) in zip(clean, after) {
                    let changed = difference(a.1, b.1)
                    print("\(a.0) \(name): \(changed) pixels")
                    if work == .rest, changed < 100 { problems.append("\(a.0) \(name): the past must show at rest") }
                    if work != .rest, changed > 0 { problems.append("\(a.0) \(name): \(changed) pixels tell another state") }
                }
                // The cloud button looks the same in every state: only VoiceOver tells whether it knows of the build.
                for screen in ["home", "details"] {
                    let says = cloudButton["\(screen)-\(name)-past"] ?? []
                    let wanted = work == .rest ? L10n.text("Cloud operation failed") : ""
                    if says.isEmpty || says.contains(where: { $0 != wanted }) { problems.append("\(screen) \(name): the cloud button says \(says), not « \(wanted) »") }
                }
            }
        }

        // A build stopped by a mod that is on this Mac, before a first app and over an earlier one.
        let modSource = data.appendingPathComponent("Lune sans musique")
        try FileManager.default.createDirectory(at: modSource.appendingPathComponent("exefs"), withIntermediateDirectories: true)
        try Data("patch".utf8).write(to: modSource.appendingPathComponent("exefs/version.pchtxt"))
        let store = vm.modStore(for: vm.libraryGames.first { $0.id == id }!)!
        try store.importCodeMod(from: modSource)
        let staged = try store.codeMods(store.enabledCodeMods(), stage: nil)[0]
        let stopped = PortingFailureClassifier.classify(
            log: "[RED] --mods: none of \(staged)'s code patches fit this version of the game (version.pchtxt): it is made for another version",
            keysPath: "", sourcePaths: [], modFolder: { _ in "Lune sans musique" })
        for playable in [false, true] {
            try set(.rest, past: true, playable: playable, reason: stopped)
            cloud.states[id] = .init()
            _ = try screens("mod" + (playable ? "-playable" : ""))
            if vm.libraryGames.first(where: { $0.id == id })?.portingFailureReason != stopped {
                problems.append("a mod still on must keep its failure on the page")
            }
        }
        vm.lastBuildGameID = id
        precondition(vm.porting.restoreLastFailure())
        _ = try shot("wizard-mod", AddGameView(viewModel: vm, router: router))

        // The Activity Center: the game's files came from the cloud, then its build started.
        try set(.porting, past: false)
        func record(_ action: CloudLibraryAction, _ name: String) {
            let request = CloudLibraryModel.Request(id: id, name: name, action: action, storage: cloud.preference.storage,
                scope: .init(title: "0100000000001000", urls: []), importDestination: nil, sourceFiles: nil, onSuccess: nil)
            vm.recordActivity(request.token, job: .cloud(request.entry), name: name, outcome: .succeeded)
        }
        record(.free([.app]), "Jardin solaire")
        record(.upload(.app), "Jardin solaire")
        record(.downloadSources, "Observatoire lunaire")
        // To be looked at; its words are held by ActivityResultTests, since a list that scrolls has no text to read here.
        _ = try shot("activity", ActivityCenterView(viewModel: vm, porting: vm.porting, cloudLibrary: cloud, focus: .init(),
            onFocus: { _ in }, onOpen: { _ in }, onCancel: { _ in }, onBack: {}, onOutside: {}))
        guard problems.isEmpty else {
            FileHandle.standardError.write(Data((problems.joined(separator: "\n") + "\n").utf8))
            exit(1)
        }
    }
'''


def main():
    output = Path(sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp(prefix="game-state-captures-")).resolve()
    output.mkdir(parents=True, exist_ok=True)
    # Without it the top bar names the buttons of the controller or keyboard someone uses on this Mac meanwhile.
    run_host(header() + SCENARIO + "}\n", save_model=True, capture=output, resources=(ICON,), package_name=package_name(),
             environment={"OORT_HEADLESS_INPUT": "1"})


if __name__ == "__main__":
    main()
