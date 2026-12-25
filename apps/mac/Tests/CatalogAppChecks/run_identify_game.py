#!/usr/bin/env python3
"""Identify a Mac app with the controller only, on the real Options, then correct the match and undo it over Options.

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

        for (label, locale) in [("en", AppLocale(language: .english, region: "US")), ("fr", .init(language: .french, region: "FR"))] {
            L10n.setContext(locale)
            asked = []
            if let id = model.undoOffers.offer?.id { model.undoOffers.retract(id) }
            try matches.set(nil, key: key)
            model.openCatalogOptions(game, from: .collection)
            precondition(model.optionsGameID == game.id)
            let size = CGSize(width: 1440, height: 810)
            let host = NSHostingView(rootView: Stage(model: model, shell: shell, game: game)
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                .environment(\.seleneReduceMotion, true)
                .environment(\.seleneButtonNames, .xbox)
                .frame(width: size.width, height: size.height))
            host.frame.size = size
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            func shot(_ name: String) async throws {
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
            expect(matches.match(key)?.title == "Paper Racer" && model.undoOffers.offer == nil, "\(label): Link keeps the first page")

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
            window.contentView = nil
            model.catalogOptionsGame = nil
        }
        if failures > 0 { exit(1) }
        print("Identify the game passed: controller, one source, Link, correction and Undo over Options.")
    }
}
''', save_model=True, capture=capture_destination("identify-game-"), environment={"OORT_HEADLESS_INPUT": "1"},
         package_name=package_name())
