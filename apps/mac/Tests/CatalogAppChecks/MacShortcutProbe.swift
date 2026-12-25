import AppKit
import SwiftUI
import OortLibrary
import NxnativeAdapter
import Vision

extension ProfileScreenProbe {
    /// The file picker answers at once with this app (injected by run_profiles.py).
    nonisolated(unsafe) static var pickMacApp: (() -> URL)?

    @MainActor static func checkMacShortcuts(in out: URL, refs: URL) async throws {
        let data = AppData.supportRoot.appendingPathComponent("MacShortcutProbe", isDirectory: true)
        let fm = FileManager.default
        let original = data.appendingPathComponent("Paper Racer.app", isDirectory: true)
        let contents = original.appendingPathComponent("Contents", isDirectory: true)
        let executable = contents.appendingPathComponent("MacOS/Fixture")
        let icon = contents.appendingPathComponent("Resources/Fixture.icns")
        let marker = out.appendingPathComponent("mac-launch-marker.txt")
        try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: icon.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = data.appendingPathComponent("fixture.c")
        try Data("""
            #include <stdio.h>
            #include <unistd.h>
            int main(void) {
                FILE *f = fopen(FIXTURE_MARKER, "w");
                if (!f) return 1;
                fputs("paper-racer-launch-services\\n", f);
                fclose(f);
                usleep(250000);
                return 0;
            }
            """.utf8).write(to: source)
        func tool(_ path: String, _ args: [String]) throws {
            let child = Process()
            child.executableURL = URL(fileURLWithPath: path)
            child.arguments = args
            try child.run()
            child.waitUntilExit()
            precondition(child.terminationStatus == 0, "Failed: \(path)")
        }
        try tool("/usr/bin/clang", [source.path, "-DFIXTURE_MARKER=\"\(marker.path)\"", "-o", executable.path])
        let png = data.appendingPathComponent("icon.png")
        try save(bitmap(ZStack {
            RoundedRectangle(cornerRadius: 58).fill(.indigo.gradient)
            Image(systemName: "paperplane.fill").font(.system(size: 142, weight: .semibold)).foregroundStyle(.white)
        }.padding(10).frame(width: 256, height: 256)), to: png)
        try tool("/usr/bin/sips", ["-s", "format", "icns", png.path, "--out", icon.path])
        let info: [String: Any] = [
            "CFBundlePackageType": "APPL", "CFBundleExecutable": "Fixture", "CFBundleDisplayName": "Paper Racer",
            "CFBundleIdentifier": "example.oort.paper-racer.\(UUID())", "CFBundleIconFile": "Fixture.icns",
            "CFBundleVersion": "1", "LSBackgroundOnly": true,
        ]
        let plist = contents.appendingPathComponent("Info.plist")
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
        let paths = ["Contents/Info.plist", "Contents/MacOS/Fixture", "Contents/Resources/Fixture.icns"]
        let originalBytes = try paths.map { try Data(contentsOf: original.appendingPathComponent($0)) }

        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        settings.settings.visibleSpotlightCards = [.collection]
        let profiles = LocalProfileStore(directory: data, settings: settings.settings, name: "Player fixture")
        let owner = profiles.active!
        let repo = CatalogRepository(store: .init(directory: data))
        let vm = AppViewModel(settingsStore: settings, catalog: try repo.load(), repository: repo)
        vm.localProfiles = profiles
        let history = PlaySessionStore(fileURL: data.appendingPathComponent("sessions.json"))
        vm.playSessionStore = history
        let art = ArtworkStore(cacheDirectory: data.appendingPathComponent("art"))
        let sources = CatalogSourcesModel(repository: repo, initialConfiguration: .init(integration: .steam)) { _ in }
        vm.homeSeen = true
        vm.spotlight.startingTabApplied = true
        vm.librarySelection.query.filter = .all
        let router = AppRouter()
        router.setInitialRoute(.library)
        vm.router = router

        var sent: [URL] = []
        var complete: (@MainActor (Bool) -> Void)?
        vm.macShortcuts = MacShortcutAdapter(app: vm) { url, done in sent.append(url); complete = done }
        func waitForSubmission(_ number: Int) async throws {
            let end = ContinuousClock.now + .seconds(3)
            while sent.count < number && .now < end { try await Task.sleep(for: .milliseconds(20)) }
            guard sent.count == number else { throw CocoaError(.fileWriteUnknown) }
        }
        func waitForReceipt() async throws {
            let end = ContinuousClock.now + .seconds(3)
            while vm.macShortcuts.isOpening && .now < end { try await Task.sleep(for: .milliseconds(20)) }
            guard !vm.macShortcuts.isOpening else { throw CocoaError(.fileWriteUnknown) }
        }
        precondition(!vm.macShortcuts.acceptDrop([source]))
        let broken = data.appendingPathComponent("Not really an app.app", isDirectory: true)
        try fm.createDirectory(at: broken, withIntermediateDirectories: true)
        expect(!vm.macShortcuts.acceptDrop([broken]) && vm.visibleCatalogGames.isEmpty,
               "A drop rejected by application validation must not report success")
        vm.settingsNotice = nil
        precondition(vm.macShortcuts.acceptDrop([original]))
        let game = vm.visibleCatalogGames.first!
        vm.macShortcuts.add(at: original)
        precondition(vm.visibleCatalogGames.map(\.id) == [game.id])
        let reloaded = try repo.load()
        precondition(reloaded.games == [game])
        vm.spotlight.select(.game(game.id))
        vm.librarySelection.selectedGameID = game.id
        func spotlight() -> SpotlightView {
            SpotlightView(viewModel: vm, router: router, settings: settings, playSessions: history,
                          runningGames: RunningGameMonitor(), artwork: art, storeHost: ModStoreHost())
        }
        func collection() -> CollectionView {
            CollectionView(viewModel: vm, router: router, settings: settings, playSessions: history, artwork: art)
        }
        let row = spotlight()
        precondition(row.selectedPillCount == 2)
        vm.spotlight.setPillLimit(row.selectedPillCount)
        row.handle(.navigateDown)
        row.handle(.navigateRight)
        row.handle(.navigateRight)
        precondition(vm.spotlight.focus == .pills && vm.spotlight.pillIndex == 1, "No third invisible control")
        row.handle(.confirm)
        precondition(vm.optionsGameID == game.id && vm.settingsNotice == nil, "Options must open the shared panel, not a dialog")
        vm.catalogOptionsGame = nil
        row.handle(.navigateUp)
        row.handle(.confirm)
        try await waitForSubmission(1)
        precondition(sent[0].resolvingSymlinksInPath().path == game.macShortcut?.url.resolvingSymlinksInPath().path)
        precondition(vm.play(game) == .refused(.launchInProgress))
        complete?(true); complete = nil
        try await waitForReceipt()
        router.setInitialRoute(.collection)
        collection().handle(.confirm)
        try await waitForSubmission(2)
        complete?(true); complete = nil
        try await waitForReceipt()
        collection().handle(.contextAction)
        precondition(vm.optionsGameID == game.id && vm.settingsNotice == nil, "Options must open the shared panel, not a dialog")
        vm.catalogOptionsGame = nil
        router.setInitialRoute(.library)

        vm.profileOwnsInput = true
        precondition(vm.play(game) == .refused(.profileLocked))
        precondition(!vm.macShortcuts.acceptDrop([original]))
        vm.profileOwnsInput = false
        precondition(profiles.beginGuest(.init(name: "Guest fixture", look: owner.look)))
        precondition(vm.play(game) == .refused(.guestUnsupported) && sent.count == 2)
        precondition(!vm.macShortcuts.acceptDrop([original]))
        vm.openCatalogOptions(game, from: .spotlight)
        precondition(vm.optionsGameID == nil && !vm.macShortcuts.remove(game.id), "A guest has no Options on a Mac app tile")
        precondition(profiles.choose(owner.id))
        vm.settingsNotice = nil
        var events: [PlayEvent] = []
        precondition(vm.play(game) { events.append($0) } == .accepted(.pending))
        try await waitForSubmission(3)
        complete?(false); complete = nil
        try await waitForReceipt()
        precondition(events == [.result(.refused(.handoffRejected))] && vm.settingsNotice?.title == "Could not open the Mac app")
        vm.settingsNotice = nil

        // Without the identity re-check after the reservation, the app swapped while Play waits is opened unverified.
        let beforeSwap = sent.count
        var swapped: [PlayEvent] = []
        precondition(vm.play(game) { swapped.append($0) } == .accepted(.pending), "Play must accept the app that is still linked")
        // No suspension since the admission: the reservation has not resumed, so the replacement lands inside the wait.
        let replacement = executable.deletingLastPathComponent().appendingPathComponent("Replacement")
        try originalBytes[1].write(to: replacement)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: replacement.path)
        try fm.removeItem(at: executable)
        try fm.moveItem(at: replacement, to: executable)
        let swapEnd = ContinuousClock.now + .seconds(3)
        while swapped.isEmpty && sent.count == beforeSwap && .now < swapEnd { try await Task.sleep(for: .milliseconds(20)) }
        if sent.count > beforeSwap { complete?(true); complete = nil }
        try await waitForReceipt()
        precondition(swapped == [.result(.refused(.stale))] && sent.count == beforeSwap,
                     "An app replaced while Play waited must be refused and never handed to macOS")

        let variants: [(String, AppLocale, CGSize, ButtonNameStyle)] = [
            ("en-wide", .init(language: .english, region: "US"), .init(width: 1440, height: 810), .xbox),
            ("fr-wide", .init(language: .french, region: "FR"), .init(width: 1440, height: 810), .xbox),
            ("en-narrow", .init(language: .english, region: "US"), .init(width: 900, height: 780), .automatic),
            ("fr-narrow", .init(language: .french, region: "FR"), .init(width: 900, height: 780), .automatic),
        ]
        func dialog(_ notice: SettingsNotice) -> some View {
            ZStack {
                spotlight().seleneOverlayOwnership(false)
                SeleneOverlay(style: .dialog) {
                    SeleneChoiceDialog(title: notice.title, message: notice.message, answers: notice.answers,
                                       focus: .constant(notice.defaultAnswer), onCancel: {}, onAnswer: { _ in })
                }
            }
        }
        for (label, locale, size, buttons) in variants {
            L10n.setContext(locale)
            func shot(_ name: String, _ view: some View) throws {
                try render("mac-\(name)-\(label)", view.environment(\.nxAppLocale, locale),
                           in: out, refs, "none", names: buttons, size: size)
            }
            try shot("sources", SettingsView(initialSection: .sources, viewModel: vm, settings: settings,
                                             router: AppRouter(), artwork: art).environment(sources))
            try shot("spotlight", spotlight())
            try shot("collection", collection())
            precondition(vm.macShortcuts.remove(game.id) && vm.visibleCatalogGames.isEmpty && vm.settingsNotice == nil)
            let offer = vm.undoOffers.offer!
            try shot("removed", UndoNotice(message: offer.message, onUndo: {}))
            precondition(vm.undoOffers.perform() && vm.visibleCatalogGames.map(\.id) == [game.id])
        }

        let personalImage = data.appendingPathComponent("manual.png")
        try save(bitmap(ZStack {
            LinearGradient(colors: [.pink, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
            Image(systemName: "sparkles").font(.system(size: 94)).foregroundStyle(.white)
        }.frame(width: 360, height: 480)), to: personalImage)
        let picks = ArtworkPicks.shared
        let pick = try picks.save(Data(contentsOf: personalImage), titleID: game.personalizationKey, slot: .cover)
        let picked = await GameArtLoader.decode(at: pick, maxPixelSize: 900)
        precondition(picked != nil)
        // ImageRenderer does not run view tasks; seed the same decoded image read by the real tile on first draw.
        TileArtMemo.store(picked!, for: "mac|\(game.personalizationKey)|\(LibraryArtworkRole.cover.rawValue)|\(picks.revision)" as NSString)
        let (_, locale, size, buttons) = variants.last!
        try render("mac-collection-custom-fr-narrow", collection().environment(\.nxAppLocale, locale),
                   in: out, refs, "none", names: buttons, size: size)

        // The cover above never became the icon or the background.
        let key = game.personalizationKey
        precondition(picks.url(titleID: key, slot: .icon) == nil && picks.url(titleID: key, slot: .background) == nil)
        SpotlightGameInfoView.oortProbeAtRest = true
        CollectionInfoView.oortProbeAtRest = true
        defer {
            SpotlightGameInfoView.oortProbeAtRest = false
            CollectionInfoView.oortProbeAtRest = false
        }
        /// Hosted with real waits: the views' own tasks load the pictures, as in the app (`hostedBitmap` holds the main
        /// actor, so they never run there). `shot` waits, then saves what the page shows.
        func onPage(_ view: some View, _ variant: (String, AppLocale, CGSize, ButtonNameStyle),
                    _ check: (_ shot: (String) async throws -> CGImage) async throws -> Void) async throws {
            let (label, locale, size, buttons) = variant
            L10n.setContext(locale)
            let host = NSHostingView(rootView: view
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                .environment(\.seleneReduceMotion, true)
                .environment(\.seleneButtonNames, buttons)
                .frame(width: size.width, height: size.height))
            host.frame.size = size
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            defer { window.contentView = nil }
            try await check { name in
                for _ in 0..<40 {
                    host.layoutSubtreeIfNeeded()
                    try await Task.sleep(for: .milliseconds(50))
                }
                precondition(!window.isVisible)
                guard let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
                host.cacheDisplay(in: host.bounds, to: image)
                try save(image.cgImage!, to: out.appendingPathComponent("mac-page-\(name)-\(label).png"))
                return image.cgImage!
            }
        }
        /// `state` is bare, filled or moved.
        func pages(_ state: String) async throws {
            for variant in variants {
                for (name, view) in [("spotlight", AnyView(spotlight())), ("collection", AnyView(collection()))] {
                    try await onPage(view, variant) { shot in _ = try await shot("\(state)-\(name)") }
                }
            }
        }
        picks.remove(titleID: key, slot: .cover)
        vm.spotlight.select(.game(game.id))
        try await pages("bare")
        expect(spotlight().screenshotCount == 0, "A bare page has no screenshots")
        func picture(_ symbol: String, _ colors: [Color], _ size: CGSize) throws -> Data {
            let file = data.appendingPathComponent("picture.png")
            try save(bitmap(ZStack {
                LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
                Image(systemName: symbol).font(.system(size: size.height / 3)).foregroundStyle(.white)
            }.frame(width: size.width, height: size.height)), to: file)
            return try Data(contentsOf: file)
        }
        // A wide icon: it must show whole in its square.
        try picks.save(picture("paperplane.fill", [.orange, .red], .init(width: 480, height: 300)), titleID: key, slot: .icon)
        try picks.save(picture("flag.checkered", [.pink, .purple], .init(width: 600, height: 900)), titleID: key, slot: .cover)
        try picks.save(picture("mountain.2.fill", [.teal, .indigo], .init(width: 1600, height: 900)), titleID: key, slot: .background)
        for index in 0..<3 {
            try picture("\(index + 1).circle.fill", [.green, .blue], .init(width: 960, height: 540))
                .write(to: picks.directory.appendingPathComponent("\(key)/screen-\(index).jpg"))
        }
        let details = MetadataPicks.shared
        try details.set("2024-06-14", titleID: key, field: .releaseDate)
        try details.set("Racing, Adventure", titleID: key, field: .genres)
        try details.set("Fold a plane, pick a line and race it over the paper city before the rain comes.",
                        titleID: key, field: .description)
        try await pages("filled")
        // Each place loaded its own picture.
        for role in [LibraryArtworkRole.square, .cover] {
            expect(TileArtMemo.shared.object(forKey: "mac|\(key)|\(role.rawValue)|\(picks.revision)" as NSString) != nil,
                   "The \(role.rawValue) of a Mac app must load from its own file")
        }
        expect(spotlight().screenshotCount == 3, "The screenshots of a Mac app must be reachable")
        let page = spotlight()
        vm.spotlight.setPillLimit(page.selectedPillCount)
        page.handle(.navigateDown)
        page.handle(.navigateDown)
        expect(vm.spotlight.focus == .strip, "Down from the actions reaches the screenshots")
        vm.spotlight.select(.game(game.id))

        let moved = data.appendingPathComponent("Moved Paper Racer.app", isDirectory: true)
        // The app leaves its place and comes back there: the catalog does not change, the button must.
        func words(_ image: CGImage) throws -> String {
            let request = VNRecognizeTextRequest()
            request.recognitionLanguages = ["fr-FR"]
            try VNImageRequestHandler(cgImage: image).perform([request])
            return request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
        }
        for (name, input, view) in [("spotlight", Notification.Name.nxSpotlightGamepadAction, AnyView(spotlight())),
                                    ("collection", .nxCollectionGamepadAction, AnyView(collection()))] {
            router.setInitialRoute(name == "spotlight" ? .library : .collection)
            vm.spotlight.select(.game(game.id))
            try fm.moveItem(at: original, to: moved)
            var asked = 0
            pickMacApp = { asked += 1; try! fm.moveItem(at: moved, to: original); return original }
            defer { pickMacApp = nil }
            try await onPage(view, variants[1]) { shot in
                let left = try words(await shot("left-\(name)"))
                precondition(left.contains("Retrouver"), "An app that left offers to be found: \(left)")
                if name == "spotlight" { NotificationCenter.default.post(name: input, object: GamepadAction.navigateDown) }
                NotificationCenter.default.post(name: input, object: GamepadAction.confirm)
                let found = try words(await shot("found-\(name)"))
                precondition(asked == 1 && vm.settingsNotice == nil && vm.catalogGames.contains(game))
                expect(found.contains("Ouvrir") && !found.contains("Retrouver"),
                       "\(name): an app chosen again at its old place must open again: \(found)")

                // It comes back without a word while the button still offers to find it: A opens it, no picker.
                try fm.moveItem(at: original, to: moved)
                NotificationCenter.default.post(name: NSApplication.didBecomeActiveNotification, object: nil)
                let again = try words(await shot("left-again-\(name)"))
                precondition(again.contains("Retrouver"), again)
                try fm.moveItem(at: moved, to: original)
                pickMacApp = { asked += 1; return original }
                let before = sent.count
                NotificationCenter.default.post(name: input, object: GamepadAction.confirm)
                let back = try words(await shot("back-\(name)"))
                expect(asked == 1 && sent.count == before + 1, "\(name): an app back in its place opens without the file picker")
                expect(back.contains("Ouvrir") && !back.contains("Retrouver"), "\(name): the button of an app back in its place says Open: \(back)")
                complete?(true); complete = nil
                try await waitForReceipt()
            }
        }
        router.setInitialRoute(.library)
        try fm.moveItem(at: original, to: moved)
        for (label, locale, size, buttons) in variants {
            L10n.setContext(locale)
            let before = sent.count
            precondition(vm.play(game) == .refused(.installationMissing) && sent.count == before)
            let locate = vm.settingsNotice!
            precondition(locate.actionTitle == "Locate the app…")
            try render("mac-locate-\(label)", dialog(locate).environment(\.nxAppLocale, locale),
                       in: out, refs, "none", names: buttons, size: size)
            vm.settingsNotice = nil
        }
        expect(vm.macShortcuts.actionTitle(game, link: MacAppLink(game)) == "Locate the app…", "A moved app offers to be found")
        try await pages("moved")
        vm.macShortcuts.relink(game.id, at: moved)
        let sameTile = vm.visibleCatalogGames.first!
        precondition(sameTile.id == game.id && sameTile.personalizationKey == game.personalizationKey)
        expect(vm.macShortcuts.actionTitle(sameTile, link: MacAppLink(sameTile)) == "Open", "A found app opens again")
        let handedOff = await CheckMacHandoff.openOnlyFixture(vm, game: sameTile, marker: marker)
        precondition(handedOff)
        precondition(history.sessions.isEmpty && history.totalDuration(for: game.id) == 0 && history.lastPlayed(for: game.id) == nil)
        precondition(vm.launchOverlay == nil && vm.launchingGameId == nil && vm.runningGameMonitor == nil)
        precondition(vm.macShortcuts.remove(sameTile.id) && vm.visibleCatalogGames.isEmpty && vm.settingsNotice == nil)
        let unchanged = try paths.map { try Data(contentsOf: moved.appendingPathComponent($0)) }
        precondition(unchanged == originalBytes)
        print("Mac shortcut checks passed: selection, controller, profile refusals, relink, local art, real handoff, no session and unchanged bundle")
    }
}

@MainActor private enum CheckMacHandoff {
    static func openOnlyFixture(_ vm: AppViewModel, game: CatalogGame, marker: URL) async -> Bool {
        guard let shortcut = game.macShortcut,
              shortcut.bundleIdentifier.hasPrefix("example.oort.paper-racer."),
              shortcut.url.lastPathComponent == "Moved Paper Racer.app",
              !FileManager.default.fileExists(atPath: marker.path) else { return false }
        vm.engine = PlayEngine([MacShortcutAdapter(app: vm)])
        var events: [PlayEvent] = []
        guard vm.play(game, observe: { events.append($0) }) == .accepted(.pending) else { return false }
        let deadline = ContinuousClock.now + .seconds(8)
        while ContinuousClock.now < deadline {
            if !events.isEmpty,
               (try? String(contentsOf: marker, encoding: .utf8)) == "paper-racer-launch-services\n" {
                return events == [.result(.accepted(.handedOff))]
            }
            try? await Task.sleep(for: .milliseconds(20))
        }
        print("Mac fixture handoff \(events); marker exists: \(FileManager.default.fileExists(atPath: marker.path))")
        return false
    }
}
