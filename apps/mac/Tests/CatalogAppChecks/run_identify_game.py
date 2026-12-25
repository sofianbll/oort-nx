#!/usr/bin/env python3
"""Identify a Mac app with the controller only, on the real Options, then correct the match and undo it over Options.
Then its information, icon and background, one by one, its page offline, and the same screens for a Steam game.

A fake service counts what is asked; the sandbox denies the network. Captures go to the folder given, or a new one.
"""
from audit_probe_host import run_host
from run_cloud_screens import capture_destination
from screen_host import package_name

run_host(r'''
import AppKit
import CoreText
import SwiftUI
@testable import OortLibrary
import NxnativeAdapter
@testable import OortMac

@MainActor private struct Stage: View {
    @ObservedObject var model: AppViewModel
    let shell: AppShellView
    let game: CatalogGame
    var body: some View {
        ZStack {
            SeleneBackdrop().still(true)
            CatalogOptionsView(viewModel: model, game: game, origin: .collection, onClose: {}, onMove: {})
            UndoNoticeLayer(offers: model.undoOffers, tips: model.tips, isBlocked: !shell.leavesNoticesRoom,
                            blocksTips: model.isGameOptionsOpen, isBelowCard: false, focus: .constant(.init()),
                            onUndo: shell.undoLastChange, onTurnOffTips: {})
        }
    }
}

@main @MainActor struct IdentifyGameProbe {
    static var failures = 0
    static var asked: [String] = []
    /// What Choose the information read: "source: title", or "source: address" for a linked page.
    static var loads: [String] = []
    static var isDown = false
    static var answer: Result<[GameMatchCandidate], GameMatchIssue> = .success([])

    static func expect(_ condition: Bool, _ message: String) {
        print("\(condition ? "PASS" : "FAIL"): \(message)")
        if !condition { failures += 1 }
    }
    static func press(_ actions: GamepadAction...) async throws {
        for action in actions {
            NotificationCenter.default.post(name: .nxGameOptionsGamepadAction, object: action)
            try await Task.sleep(for: .milliseconds(350))
        }
    }
    static func result(_ id: Int, _ title: String, _ platform: String) -> GameMatchCandidate {
        .init(match: .init(source: .launchBox, page: URL(string: "https://gamesdb.launchbox-app.com/games/details/\(id)")!,
                           title: title, platform: platform), releaseDate: "2024-06-14", studio: "Studio Belvedere")
    }

    static func files(of folder: URL) throws -> [String: Data?] {
        let paths = try FileManager.default.subpathsOfDirectory(atPath: folder.path)
        return Dictionary(uniqueKeysWithValues: paths.map { ($0, FileManager.default.contents(atPath: folder.appendingPathComponent($0).path)) })
    }
    static func picture(_ color: NSColor, _ width: Int, _ height: Int) -> Data {
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return image.representation(using: .png, properties: [:])!
    }

    static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        let home = AppData.supportRoot, fm = FileManager.default
        let captures = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures", isDirectory: true)
        try fm.createDirectory(at: captures, withIntermediateDirectories: true)
        CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: NSHomeDirectory() + "/Selene/Fonts/MaterialIcons-Regular.ttf") as CFURL, .process, nil)
        let settings = AppSettingsStore(fileURL: home.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        settings.settings.refreshLibraryAtLaunch = false
        settings.settings.checkAppUpdatesAtLaunch = false
        settings.settings.checkEngineAtLaunch = false
        settings.settings.profileStartup = .last
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.onboardingFreshProfile)
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.onboardingNewsSeen)

        let app = home.appendingPathComponent("Paper Racer.app/Contents", isDirectory: true)
        try fm.createDirectory(at: app.appendingPathComponent("MacOS"), withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: app.appendingPathComponent("MacOS/Fixture"))
        try PropertyListSerialization.data(fromPropertyList: [
            "CFBundlePackageType": "APPL", "CFBundleExecutable": "Fixture", "CFBundleDisplayName": "Paper Racer",
            "CFBundleIdentifier": "example.oort.paper-racer",
        ], format: .xml, options: 0).write(to: app.appendingPathComponent("Info.plist"))

        let state = AppShellState(settings: settings, catalog: .init(), repository: .init(store: .init(directory: home)))
        let model = state.viewModel, shell = AppShellView(state: state)
        model.router = state.router
        model.showSetupCheck = false
        state.router.setInitialRoute(.collection)
        let added = model.macShortcuts.add(at: app.deletingLastPathComponent())
        precondition(added, "Refused, can edit: \(model.macShortcuts.canEdit), \(model.settingsNotice?.message ?? model.alertMessage ?? "no message")")
        let game = model.visibleCatalogGames[0], key = game.personalizationKey, matches = GameMatches.shared
        model.macShortcuts.searchMatches = { source, title async throws(GameMatchIssue) in
            asked.append("\(source.name): \(title)")
            return try answer.get()
        }
        let picks = MetadataPicks.shared, pictures = ArtworkPicks.shared, bundle = try files(of: app)
        model.macShortcuts.loadDatabase = { database, query, page, _ in
            loads.append("\(database.name): \(page?.absoluteString ?? query.name)")
            if isDown { return .missing(.unavailable) }
            let isLaunchBox = database == .launchBox
            return .init(preview: .init(database: database, name: query.name, platform: isLaunchBox ? "Apple Mac OS" : "Mac OS",
                                        page: URL(string: "https://\(database.host)/")!,
                                        values: isLaunchBox ? [.releaseDate: "2024-06-14", .genres: "Racing", .description: "Race along a paper coast."]
                                            : [.genres: "Adventure, Puzzle"]), issue: nil, isStale: false)
        }

        for (label, locale) in [("en", AppLocale(language: .english, region: "US")), ("fr", .init(language: .french, region: "FR"))] {
            L10n.setContext(locale)
            (asked, loads) = ([], [])
            if let id = model.undoOffers.offer?.id { model.undoOffers.retract(id) }
            try matches.set(nil, key: key)
            model.openCatalogOptions(game, from: .collection)
            precondition(model.optionsGameID == game.id)
            let size = CGSize(width: 1440, height: 810)
            let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            func present(_ view: some View) {
                let host = NSHostingView(rootView: view
                    .environment(\.nxAppLocale, locale)
                    .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                    .environment(\.seleneReduceMotion, true)
                    .environment(\.seleneButtonNames, .xbox)
                    .frame(width: size.width, height: size.height))
                host.frame.size = size
                window.contentView = host
            }
            present(Stage(model: model, shell: shell, game: game))
            func shot(_ name: String) async throws {
                let host = window.contentView!
                for _ in 0..<12 { host.layoutSubtreeIfNeeded(); try await Task.sleep(for: .milliseconds(50)) }
                precondition(!window.isVisible)
                let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: image)
                try image.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent("identify-\(name)-\(label).png"))
            }
            try await shot("0-panel")
            // All settings, Details and artwork, its first row.
            try await press(.jumpToEnd, .confirm, .navigateDown, .confirm)
            try await shot("1-options")
            try await press(.confirm)
            try await shot("2-before")
            expect(asked.isEmpty, "\(label): opening the screen asks nothing")

            answer = .success([result(1, "Paper Racer", "Apple Mac OS"), result(2, "Paper Racer Deluxe", "Windows")])
            try await press(.confirm)
            try await shot("3-results")
            expect(asked == ["LaunchBox: Paper Racer"], "\(label): Search asks the chosen source once: \(asked)")
            expect(matches.match(key) == nil, "\(label): results link nothing")
            try await press(.confirm)
            expect(matches.match(key)?.title == "Paper Racer" && shell.canUndoLastChange, "\(label): Link keeps the first page, and can be undone")

            try await press(.confirm, .confirm, .navigateDown, .confirm)
            expect(matches.match(key)?.title == "Paper Racer Deluxe", "\(label): the match is corrected")
            expect(shell.noticeKeys.count == 1 && shell.canUndoLastChange, "\(label): its Undo answers over Options")
            try await shot("4-corrected")
            shell.chooseNotice()
            expect(model.noticeFocus.isActive, "\(label): X held reaches the notice")
            shell.noticeInput(.confirm)
            expect(matches.match(key)?.title == "Paper Racer", "\(label): Undo restores the match before")

            try matches.link(result(2, "Paper Racer Deluxe", "Windows").match, key: key, game: game.id, offers: model.undoOffers) {}
            shell.undoLastChange()
            expect(matches.match(key)?.title == "Paper Racer", "\(label): so does Command Z")
            try matches.link(result(2, "Paper Racer Deluxe", "Windows").match, key: key, game: game.id, offers: model.undoOffers) {}
            if let id = model.undoOffers.offer?.id { model.undoOffers.hide(id) }
            model.tips.libraryAppeared(games: Tips.longLibrary, enabled: true)
            precondition(label == "fr" || model.tips.shown != nil, "The tip is told once")
            expect(shell.noticeKeys.isEmpty, "\(label): no tip over Options")
            model.undoOffers.offer("Another gesture") {}
            expect(shell.noticeKeys.isEmpty && !shell.canUndoLastChange, "\(label): another notice waits for Options to close")

            answer = .success([])
            try await press(.confirm, .confirm)
            try await shot("5-none")
            // Edit the search, then B ends typing and stays on the screen.
            try await press(.confirm)
            try await shot("6-title")
            answer = .failure(.unavailable)
            try await press(.cancel, .confirm)
            try await shot("7-failed")
            expect(asked.count == 4, "\(label): one question per Search: \(asked.count)")
            try await press(.cancel)
            expect(matches.match(key)?.title == "Paper Racer Deluxe", "\(label): a failed search changes nothing")

            // The next rows of Details and artwork, on an app that is not linked.
            if let id = model.undoOffers.offer?.id { model.undoOffers.retract(id) }
            try matches.set(nil, key: key)
            try await press(.navigateDown, .confirm)
            try await shot("8-information")
            expect(loads.isEmpty, "\(label): opening Choose the information asks nothing")
            try await press(.tabNext, .tabNext, .tabNext, .tabNext, .confirm)
            expect(loads == ["LaunchBox: Paper Racer"] && matches.wasSearched(key), "\(label): a row asks its source once: \(loads)")
            try await shot("9-date")
            model.undoOffers.offer("A link made in these Options", optionsOf: game.id) {}
            expect(shell.canUndoLastChange, "\(label): Command Z takes back the link just made")
            try await press(.confirm)
            expect(!shell.canUndoLastChange, "\(label): not once a date is picked")
            expect(picks.value(titleID: key, field: .releaseDate) == "2024-06-14", "\(label): LaunchBox gives the date")
            isDown = true
            try await press(.tabPrevious, .tabPrevious, .tabPrevious, .navigateDown, .confirm)
            try await shot("10-down")
            isDown = false
            try await press(.confirm)
            expect(loads.count == 3, "\(label): Retry asks the same source again: \(loads)")
            try await press(.confirm)
            expect(picks.value(titleID: key, field: .genres) == "Adventure, Puzzle", "\(label): TheGamesDB gives the genres")
            try picks.set(label == "fr" ? "Mes notes sur la côte." : "My notes on the coast.", titleID: key, field: .description)
            try await shot("11-genres")
            try await press(.cancel, .navigateDown, .confirm)
            try await shot("12-icon")
            model.undoOffers.offer("A link made in these Options", optionsOf: game.id) {}
            try PersonalizationSubject(catalog: game).saveArtwork(picture(.systemIndigo, 512, 512), slot: .icon, source: "LaunchBox", viewModel: model)
            expect(!shell.canUndoLastChange, "\(label): nor once a picture is")
            try await press(.cancel, .navigateDown, .confirm)
            try await shot("13-background")
            try pictures.save(picture(.systemTeal, 1600, 900), titleID: key, slot: .background)
            try await press(.cancel)
            try await shot("14-rows")
            let kept = MacAppChoices(key: key, picks: MetadataPicks(), artwork: ArtworkPicks())
            expect(kept == MacAppChoices(key: key) && kept.information?.split(separator: "\n").count == 3, "\(label): a restart keeps every choice")
            try matches.set(result(1, "Paper Racer", "Apple Mac OS").match, key: key)
            loads = []
            try await press(.navigateUp, .navigateUp, .confirm)
            expect(loads == ["LaunchBox: https://gamesdb.launchbox-app.com/games/details/1"], "\(label): a linked app reads its page alone: \(loads)")
            model.catalogOptionsGame = nil

            MacShortcutInfo.oortProbeOffline = true
            model.librarySelection.selectedGameID = game.id
            model.spotlight.select(.game(game.id))
            present(CollectionView(viewModel: model, router: state.router, settings: settings, playSessions: state.playSessions, artwork: state.artwork))
            try await shot("15-offline-collection")
            present(SpotlightView(viewModel: model, router: state.router, settings: settings, playSessions: state.playSessions,
                                  runningGames: RunningGameMonitor(), artwork: state.artwork, storeHost: state.modStoreHost))
            try await shot("16-offline-spotlight")

            // A Steam game keeps Automatic, and still asks both databases by itself.
            loads = []
            let steam = PersonalizationSubject(catalog: CatalogGame(steam: SteamCatalogGame(appID: 2147483000, name: "Steam Fixture")))
            present(ChangeMetadataView(viewModel: model, subject: steam) {})
            try await shot("17-steam-information")
            expect(Set(loads) == ["LaunchBox: Steam Fixture", "TheGamesDB: Steam Fixture"], "\(label): Steam asks as before: \(loads)")
            present(ChangeArtworkView(viewModel: model, subject: steam) {})
            try await shot("18-steam-artwork")
            window.contentView = nil
            for field in MetadataField.allCases { try picks.remove(titleID: key, field: field) }
            for slot in [ArtworkSlot.icon, .background] { pictures.remove(titleID: key, slot: slot) }
        }
        expect(try files(of: app) == bundle, "the app keeps every byte")
        if failures > 0 { exit(1) }
        print("Identify the game passed: controller, one source, Link, correction and Undo over Options, then each value and picture.")
    }
}
''', save_model=True, capture=capture_destination("identify-game-"), environment={"OORT_HEADLESS_INPUT": "1"},
         package_name=package_name())
