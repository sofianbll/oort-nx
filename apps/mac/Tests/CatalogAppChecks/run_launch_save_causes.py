#!/usr/bin/env python3
"""Play, the controller's Home button and the saves say their cause and offer the action that works (0.6.3, L6).

The real view model on a synthetic library, in the shared probe home: no window, no sound, no network, no game. A
launch lock left by an unknown start, a save journal that cannot be recovered and a full disk are written by the probe.
Needs a debug build of the app (`scripts/check swift`).
"""
import os
from pathlib import Path

from audit_probe_host import run_host
from run_protected_builds import FIXTURE
from screen_host import package_name

HOST = r'''
import AppKit
import Combine
import Darwin
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

var failures = 0
func require(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); failures += 1 }
}

/// The notice on screen, as the player reads it: title, message, the answers in order and the focused one.
@MainActor func shown(_ vm: AppViewModel) -> (title: String, message: String, answers: [String], focus: String)? {
    guard let notice = vm.settingsNotice else { return nil }
    let answers = notice.answers.map { L10n.text($0.title) }
    return (notice.title, notice.message, answers, answers[notice.initialFocus])
}

@MainActor func capture(_ notice: SettingsNotice, locale: AppLocale, name: String) throws {
    let output = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures")
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    for (width, scheme) in [(780.0, ColorScheme.dark), (1070.0, ColorScheme.light)] {
        let size = CGSize(width: width, height: 660)
        let view = SeleneChoiceDialog(title: notice.title, message: notice.message,
                                      answers: notice.answers, focus: .constant(notice.defaultAnswer), onAnswer: { _ in })
            .environment(\.nxAppLocale, locale)
            .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
            .frame(width: size.width, height: size.height)
            .background(scheme == .dark ? Color.black : Color.white)
            .environment(\.colorScheme, scheme)
        guard let image = ImageRenderer(content: view).cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output.appendingPathComponent("\(name)-\(locale.language.rawValue)-\(Int(width)).png"))
    }
}

/// The recovery ends on the main queue: wait by leaving the main actor free, never in a nested run loop.
@MainActor func wait(_ done: () -> Bool) async {
    var turns = 0
    while !done() && turns < 400 { try? await Task.sleep(nanoseconds: 25_000_000); turns += 1 }
}

/// Keeps what the game would have received, and opens nothing.
final class RecordingLauncher: AppLaunching, @unchecked Sendable {
    private(set) var environment: [String: String]?

    func open(_ url: URL, environment: [String: String], suppressInheritedPlayerMode: Bool,
              begin: Date, expectedArtifact: String?, onExit: (@Sendable () -> Void)?,
              completion: @escaping @Sendable (AppOpenResult) -> Void) {
        self.environment = environment
        completion(.failed(nil))
    }
}

/// Git for two invented engine commits: only `new` has what keeps an order.
struct EngineHistory: CommandRunning {
    static let new = "123abcd", old = "123abce"

    func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
             currentDirectory: URL?) throws -> CommandResult {
        .init(status: arguments.last == Self.new ? 0 : 1, stdout: "", stderr: "")
    }
}

/// Two controllers the game tells apart trade places before Play: that game gets the trade, the saved plan stays as it
/// was and the next card starts from it. Alone after Play, a controller is not left at the place the trade gave it. A
/// game that keeps no order shows no number and offers no trade.
@MainActor func checkTrade(_ vm: AppViewModel, _ game: PortedGame) async throws {
    let hashes = ["one": String(repeating: "a", count: 64), "two": String(repeating: "b", count: 64)]
    let roster = CurrentValueSubject<[ConnectedController], Never>([])
    let (padsBefore, controllersBefore) = (AppViewModel.playerPads, vm.connectedControllers)
    defer { (AppViewModel.playerPads, vm.connectedControllers) = (padsBefore, controllersBefore) }
    AppViewModel.playerPads = PlayerLaunchPadCache { hashes }
    AppViewModel.playerPads.watch(roster)
    vm.connectedControllers = { roster.value }
    func connect(_ kind: GamepadBrand) async {
        roster.send(["one", "two"].map {
            .init(id: $0, name: "Fixture pad", kind: kind, modelKey: "\(kind)", identity: .hardware($0), status: .init())
        })
        await wait { AppViewModel.playerPads.recognized(roster.value).count == 2 }
    }

    let engine = vm.setup.nxnativePath
    AppViewModel.playerEngineProofs[engine] = EngineAncestry(runner: EngineHistory(), engineFolder: URL(fileURLWithPath: engine))
    let plist = game.url.appendingPathComponent("Contents/Info.plist")
    func engineCommit(_ commit: String) async throws {
        let info = try NSMutableDictionary(contentsOf: plist, error: ())
        info["DMCommit"] = commit
        try info.write(to: plist)
        await AppViewModel.warmPlayerEngines([game.url], path: engine)
    }

    var saved = PlayerPlan(mode: .inOrder)
    try saved.set(.init(controller: .init(stableID: "one")), at: 1)
    try saved.set(.init(controller: .init(stableID: "two")), at: 2)
    try await vm.savePlayerPlan(saved)
    let file = AppData.supportRoot.appendingPathComponent("players.json")
    let bytes = try Data(contentsOf: file)

    /// Play, up to the card on who plays.
    func open(_ scenario: String) async -> (card: PlayersBeforePlayModel, game: RecordingLauncher)? {
        let recorder = RecordingLauncher()
        vm.launchService = LaunchService(launcher: recorder)
        require(vm.play(CatalogGame(nxnative: game)) == .accepted(.pending), "\(scenario): Play must wait for the card")
        await wait { vm.launchCard is PlayersBeforePlayModel }
        guard let card = vm.launchCard as? PlayersBeforePlayModel else {
            require(false, "\(scenario): no card")
            return nil
        }
        return (card, recorder)
    }
    func shown(_ card: PlayersBeforePlayModel) -> [String] { card.lines.map { "\($0.number.map(String.init) ?? "-") \($0.id)" } }
    /// The places the game received.
    func received(_ recorder: RecordingLauncher) async -> String {
        await wait { recorder.environment != nil && vm.launchOverlay == nil }
        guard let environment = recorder.environment else { return "the game did not open" }
        return hashes.reduce(environment["DM_PAD_ORDER"] ?? "no order") { $0.replacingOccurrences(of: $1.value, with: $1.key) }
    }
    func requireSavedPlan(_ scenario: String) async throws {
        let plan = try await vm.readPlayerPlan()
        let now = try Data(contentsOf: file)
        require(plan == saved && now == bytes, "\(scenario): the saved plan changed")
    }

    try await engineCommit(EngineHistory.new)
    for staysOn in [true, false] {
        let scenario = staysOn ? "Trade" : "Trade, then one controller"
        // Only a controller whose buttons are not the game's own opens Your buttons after this card.
        await connect(staysOn ? .nintendoSwitch : .xbox)
        guard let (card, recorder) = await open(scenario) else { return }
        require(shown(card) == ["1 one", "2 two"], "\(scenario): the card starts from the saved plan, got \(shown(card))")
        for action in [GamepadAction.confirm, .navigateDown, .confirm] { card.handle(action) }
        require(shown(card) == ["1 two", "2 one"], "\(scenario): the places did not change on the card: \(shown(card))")
        card.handle(.menu)
        if !staysOn {
            await wait { vm.launchCard is GameButtonsModel }
            require(vm.launchCard is GameButtonsModel, "\(scenario): Your buttons did not open")
            roster.send(roster.value.filter { $0.id == "one" })
            vm.launchCard?.handle(.confirm)
        }
        let order = await received(recorder)
        require(order == (staysOn ? "1:two,2:one" : "1:one"), "\(scenario): the game received \(order)")
        try await requireSavedPlan(scenario)
    }

    await connect(.nintendoSwitch)
    try await engineCommit(EngineHistory.old)
    guard let (card, recorder) = await open("Older game") else { return }
    require(shown(card) == ["- one", "- two"] && !card.canChange, "Older game: a place was promised: \(shown(card))")
    card.handle(.menu)
    let order = await received(recorder)
    require(order == "no order", "Older game: the game received \(order)")
    try await requireSavedPlan("Older game")
}

/// Import in the real Saves panel offers Settings only for the library's choice.
@MainActor func checkSavesSettings(locale: AppLocale, advanced: Bool) async throws {
    let name = "saves-\(locale.language.rawValue)-\(advanced)"
    let (vm, settings, root) = try makeModel(name)
    let url = root.appendingPathComponent("Harbor.bundle")
    let contents = url.appendingPathComponent("Contents")
    try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try (["DMTitleID": "0100000000004000"] as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
    let game = PortedGame(name: "Still Harbor", url: url,
                          platform: .macApp, sizeBytes: 1_000, modificationDate: .now,
                          titleId: "0100000000004000")
    let router = AppRouter(settings: settings)
    vm.router = router
    vm.gameForSettingsSheet = game
    settings.settings.cloudSaves = .folder(root.path)
    if advanced {
        let location = try vm.defaultSaveLocation(for: game)
        try FileManager.default.createDirectory(at: location.root, withIntermediateDirectories: true)
        try Data("DM_SAVE_SYNC=1\n".utf8).write(to: location.root.appendingPathComponent("env.txt"))
    }
    let reason = try vm.saveContext(for: game).cloudReason
    guard reason == (advanced ? "the game's env.txt" : "Settings → Saves") else {
        require(false, "Import fixture: unexpected cloud source \(reason ?? "none")")
        return
    }

    let size = CGSize(width: 1070, height: 720)
    let host = NSHostingView(rootView: SavesPanel(viewModel: vm, game: game, onClose: {})
        .environment(\.nxAppLocale, locale)
        .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
        .environment(\.colorScheme, .dark).background(Color.black))
    host.frame.size = size
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    window.layoutIfNeeded()
    await settle()
    await wait { !vm.saveGate.hasActiveOperations }
    func send(_ action: GamepadAction) {
        NotificationCenter.default.post(name: .nxGameOptionsGamepadAction, object: action)
    }
    for _ in 0..<3 { send(.navigateDown); await settle(0.05) }
    send(.confirm)
    await settle()
    if CommandLine.arguments.contains("--capture") {
        precondition(!window.isVisible)
        let output = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: output.appendingPathComponent("\(name).png"))
    }
    if advanced {
        // Never open Finder in the probe. Cancel must leave the panel and route alone.
        let route = router.route
        send(.cancel)
        require(router.route == route && vm.gameForSettingsSheet?.id == game.id,
                "Cancel on a file override keeps the Saves panel open")
    } else {
        send(.confirm)
        require(router.route == .settings(.cloudSaves) && vm.gameForSettingsSheet == nil,
                "The primary action in Import save must open Saves settings, got \(router.route)")
        if router.route == .settings(.cloudSaves), CommandLine.arguments.contains("--capture") {
            let settingsView = SettingsView(initialSection: .cloudSaves, viewModel: vm, settings: settings,
                                            router: router, artwork: ArtworkStore())
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                .environment(\.colorScheme, .dark).background(Color.black)
            let destination = NSHostingView(rootView: settingsView)
            destination.frame.size = size
            window.contentView = destination
            window.layoutIfNeeded()
            await settle()
            precondition(!window.isVisible)
            let bitmap = destination.bitmapImageRepForCachingDisplay(in: destination.bounds)!
            destination.cacheDisplay(in: destination.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: NSHomeDirectory())
                    .appendingPathComponent("captures/settings-\(locale.language.rawValue).png"))
        }
    }
}

/// Returns a synthetic open result without opening anything.
struct FixtureAppLauncher: AppLaunching {
    let result: AppOpenResult

    func open(_ url: URL, environment: [String: String], suppressInheritedPlayerMode: Bool,
              begin: Date, expectedArtifact: String?, onExit: (@Sendable () -> Void)?,
              completion: @escaping @Sendable (AppOpenResult) -> Void) {
        completion(result)
    }
}

@MainActor func checkCloudFallback(locale: AppLocale, choice: CloudSaves) throws {
    let scenario = choice == .iCloudDrive ? "icloud-off" : "folder-unavailable"
    let (vm, settings, root) = try makeModel("\(scenario)-\(locale.language.rawValue)")
    let fm = FileManager.default
    let title = "0100000000004200"
    let domain = "org.example.oort.cloud-fallback"
    let game = PortedGame(name: "Still Harbor", url: root.appendingPathComponent("Harbor.bundle"),
                          platform: .macApp, sizeBytes: 0, modificationDate: .now, bundleId: domain, titleId: title)
    let home = root.appendingPathComponent("home")
    let local = try SaveLocation.defaultLocation(titleID: title, home: home).directory(.account)
    try fm.createDirectory(at: local, withIntermediateDirectories: true)
    let localFile = local.appendingPathComponent("progress")
    let localBytes = Data("current local progress".utf8)
    try localBytes.write(to: localFile)
    let oldFolder = root.appendingPathComponent("old-cloud")
    try fm.createDirectory(at: oldFolder, withIntermediateDirectories: true)
    let oldFile = oldFolder.appendingPathComponent("progress")
    let oldBytes = Data("older cloud progress".utf8)
    try oldBytes.write(to: oldFile)
    let blocked = root.appendingPathComponent("file")
    try Data("fixture".utf8).write(to: blocked)
    settings.settings.cloudSaves = choice == .iCloudDrive ? .iCloudDrive : .folder(blocked.appendingPathComponent("Saves").path)
    let selected = settings.settings.cloudSaves
    let router = AppRouter(settings: settings)
    vm.router = router
    // Absolute fixture domains stay in the sandbox, away from the account's preferences.
    let preference = home.appendingPathComponent("save-preferences").path
    let unrelated = home.appendingPathComponent("other-game-preferences").path
    func storedFolder(_ fixture: String) -> String? {
        CFPreferencesCopyAppValue(CloudSaves.preferenceKey as CFString, fixture as CFString) as? String
    }
    try CloudSavesPreferences.systemWrite(oldFolder.path, preference)
    try CloudSavesPreferences.systemWrite(oldFolder.path, unrelated)
    require(storedFolder(preference) == oldFolder.path, "\(scenario): the fixture must start with a stored old folder")
    vm.cloudSavesPreferences = .init(write: { path, target in
        precondition(target == domain)
        try CloudSavesPreferences.systemWrite(path, preference)
    }, home: home)

    vm.launchOverlay = LaunchOverlayState(game: .nxnative(game))
    require(vm.prepareCloudSaves(for: game, domain: domain, environment: [:]), "\(scenario): local saves still allow launch")
    // The pinned launcher falls back to this key when no explicit DM_SAVE_SYNC is present.
    let context = try SaveLocation.inspect(titleID: title, appURL: game.url, home: home, environment: [:],
                                           gameCloudFolder: storedFolder(preference), libraryCloudFolder: nil)
    require(context.cloudReason == nil && context.location.directory(.account).path == local.path,
            "\(scenario): the old cloud folder must be absent before handoff; found \(context.cloudReason ?? "local")")
    require(storedFolder(unrelated) == oldFolder.path && settings.settings.cloudSaves == selected,
            "\(scenario): another game's domain or the library choice changed")
    let override = try SaveLocation.inspect(titleID: title, appURL: game.url, home: home,
                                           environment: ["DM_SAVE_SYNC": "1"], gameCloudFolder: storedFolder(preference),
                                           libraryCloudFolder: nil)
    require(override.cloudReason == "the launch environment", "\(scenario): explicit overrides retain precedence")

    require(vm.settingsNotice == nil, "\(scenario): no notice under the launch screen")
    vm.showSettingsNotice(title: "Open question", message: "Fixture")
    vm.launchOverlay = nil
    vm.presentAfterLaunchNotice()
    require(vm.settingsNotice?.title == "Open question", "\(scenario): the open notice must keep its place")
    vm.settingsNotice = nil
    vm.presentAfterLaunchNotice()
    if let notice = vm.settingsNotice {
        if CommandLine.arguments.contains("--capture") { try capture(notice, locale: locale, name: scenario) }
        require(notice.defaultAnswer == .retry, "\(scenario): Saves settings is the first focus")
        notice.runAnswer(.retry)
        require(router.route == .settings(.cloudSaves), "\(scenario): the action opens Saves settings")
    } else {
        require(false, "\(scenario): the notice was not presented")
    }
    vm.settingsNotice = nil
    vm.presentAfterLaunchNotice()
    require(vm.settingsNotice == nil, "\(scenario): the notice must not repeat")

    if choice == .iCloudDrive {
        try fm.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home), withIntermediateDirectories: true)
        require(vm.prepareCloudSaves(for: game, domain: domain, environment: [:]), "Play can retry when the folder becomes available")
        require(storedFolder(preference) == selected.folderURL(home: home)?.path, "the next Play takes the recovered folder")
        require(vm.settingsNotice == nil && vm.afterLaunchNotice == nil, "no warning when the folder is available")
    }
    try CloudSavesPreferences.systemWrite(oldFolder.path, preference)
    require(vm.prepareCloudSaves(for: game, domain: domain, environment: ["DM_SAVE": local.path])
            && storedFolder(preference) == oldFolder.path,
            "a separately scoped save must not change the game's shared preference")
    // A write failure must not hand the old preference to the launcher or claim a local start.
    vm.cloudSavesPreferences.write = { _, _ in throw CloudSavesPreferences.Failure.preferencesUnavailable }
    vm.showSettingsNotice(title: "Open question", message: "Fixture")
    require(!vm.prepareCloudSaves(for: game, domain: domain, environment: [:]),
            "\(scenario): an unconfirmed preference change must refuse launch")
    vm.presentAfterLaunchNotice()
    require(vm.settingsNotice?.title == "Open question", "\(scenario): the refusal must not displace an open notice")
    vm.settingsNotice = nil
    vm.presentAfterLaunchNotice()
    require(vm.settingsNotice?.title == L10n.format("%@ did not start", [game.name]) && vm.afterLaunchNotice == nil,
            "\(scenario): only the refusal is shown")
    if choice == .iCloudDrive, let notice = vm.settingsNotice, CommandLine.arguments.contains("--capture") {
        try capture(notice, locale: locale, name: "preferences-unavailable")
    }
    let readLocal = try Data(contentsOf: localFile)
    let readCloud = try Data(contentsOf: oldFile)
    require(readLocal == localBytes && readCloud == oldBytes, "\(scenario): saves changed")
}

@MainActor func checkCloudFallback() throws {
    try checkCloudPreferenceBatch()
    for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
        L10n.setContext(locale)
        try checkCloudFallback(locale: locale, choice: .iCloudDrive)
        try checkCloudFallback(locale: locale, choice: .folder("unavailable"))
    }
}

@MainActor func checkCloudPreferenceBatch() throws {
    enum FixtureFailure: Error { case write }
    let home = AppData.supportRoot.appendingPathComponent("cloud-preference-batch")
    let folder = home.appendingPathComponent("saves")
    let targets = ["game.one", "game.two", "game.three", "game.one"]
    var attempts: [String] = []
    var stored: [String: String] = [:]
    var fail = true
    let preferences = CloudSavesPreferences(write: { value, domain in
        attempts.append(domain)
        if fail && attempts.count == 2 { throw FixtureFailure.write }
        stored[domain] = value
    }, home: home)

    do {
        try preferences.apply(.folder(folder.path), to: targets)
        require(false, "A failed domain write must not report that the batch succeeded")
    } catch FixtureFailure.write {
        require(attempts.count == 2 && stored.count == 1 && stored[attempts[0]] == folder.path,
                "The first write stays applied; no more domains are attempted after the failure")
    }

    fail = false
    attempts.removeAll()
    try preferences.apply(.folder(folder.path), to: targets)
    require(attempts.count == 3 && Set(attempts) == Set(targets) && stored.values.allSatisfy { $0 == folder.path },
            "Retry writes the chosen folder to each distinct domain once")
    try preferences.apply(.off, to: targets)
    require(stored.isEmpty, "Off clears each game's preference")
}

@main struct LaunchSaveCausesProbe {
    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        if CommandLine.arguments.contains("--cloud-fallback") {
            try checkCloudFallback()
            if failures > 0 { exit(1) }
            print("Cloud saves fallback: PASS")
            return
        }
        let (vm, settings, root) = try makeModel()
        try readyEngine(vm, root)
        try? await Task.sleep(nanoseconds: 300_000_000)

        for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
            L10n.setContext(locale)
            try await checkSavesSettings(locale: locale, advanced: false)
        }
        try await checkSavesSettings(locale: .init(language: .french, region: "FR"), advanced: true)
        if CommandLine.arguments.contains("--saves-panel") {
            if failures > 0 { exit(1) }
            print("Saves settings action: PASS")
            return
        }

        // A built game: its app is on disk, so Play reaches the launch lock.
        let app = root.appendingPathComponent("Applications/Lunar Observatory.app")
        let executable = app.appendingPathComponent("Contents/MacOS/Lunar")
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (["CFBundleIdentifier": "org.nxnative.0100000000001000", "CFBundleName": "Lunar Observatory",
              "CFBundleExecutable": "Lunar", "CFBundleShortVersionString": "1.0",
              "DMTitleID": "0100000000001000"] as NSDictionary)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        var built = PortedGame(name: "Lunar Observatory", url: app, platform: .macApp, sizeBytes: 1_000,
                               modificationDate: .now, titleId: "0100000000001000")
        built.status = .built
        var saved = PortedGame(name: "Solar Garden", url: root.appendingPathComponent("Applications/Solar Garden.app"),
                               platform: .macApp, sizeBytes: 1_000, modificationDate: .now, titleId: "0100000000002000")
        saved.status = .built
        vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [built, saved], enableSource: true))
        built = vm.libraryGames.first { $0.titleId == built.titleId }!
        saved = vm.libraryGames.first { $0.titleId == saved.titleId }!

        for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
            L10n.setContext(locale)
            let french = locale.language == .french
            func P(_ en: String, _ fr: String) -> String { french ? fr : en }

            // E01 · M2: a start whose outcome is unknown (its lock is still on disk) refuses Play with a notice.
            let scope = NativePlayTarget(built.url)!.scope
            let locks = AppData.supportRoot.appendingPathComponent("PlayRequests")
            try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
            try Data(UUID().uuidString.utf8).write(to: locks.appendingPathComponent(scope + ".held"))
            vm.settingsNotice = nil
            vm.alertMessage = nil
            vm.pressPlay(CatalogGame(nxnative: built))
            let uncertain = shown(vm)
            require(uncertain?.title == P("Lunar Observatory did not start", "Lunar Observatory n’a pas démarré"),
                    "E01 title: \(uncertain?.title ?? "no notice")")
            require(uncertain?.message == P("Oort NX cannot tell whether the last start of this game finished. Check that the game is closed, then try again.",
                                            "Oort NX ne sait pas si le dernier lancement de ce jeu s’est terminé. Vérifie que le jeu est fermé, puis réessaie."),
                    "E01 message: \(uncertain?.message ?? "-")")
            require(uncertain?.answers == [P("Back", "Retour"), P("Try again", "Réessayer")] && uncertain?.focus == P("Try again", "Réessayer"),
                     "E01 answers: \(uncertain?.answers ?? []) focus \(uncertain?.focus ?? "-")")
            if CommandLine.arguments.contains("--capture"), let notice = vm.settingsNotice {
                try capture(notice, locale: locale, name: "existing-launch-notice")
            }
            require(vm.launchingGameId == nil && vm.launchOverlay == nil, "E01: nothing starts")
            try FileManager.default.removeItem(at: locks.appendingPathComponent(scope + ".held"))

            // Another program holds the engine's save lock, not Oort's PlayRequests receipt lock.
            let builtSave = try vm.defaultSaveLocation(for: built)
            let engineLock = builtSave.root.appendingPathComponent("save.lock")
            try FileManager.default.createDirectory(at: builtSave.root, withIntermediateDirectories: true)
            try Data("engine mark".utf8).write(to: engineLock)
            let fd = open(engineLock.path, O_RDWR | O_CLOEXEC)
            guard fd >= 0 else { throw POSIXError(.EIO) }
            defer { close(fd) }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { throw POSIXError(.EAGAIN) }
            let appBytes = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            let envFile = builtSave.root.appendingPathComponent("env.txt")
            let envBytes = FileManager.default.contents(atPath: envFile.path)
            vm.launchService = LaunchService(launcher: FixtureAppLauncher(result: .joined(.current)))
            vm.showSettingsNotice(title: "Open question", message: "Fixture")
            let beforeRefusal = vm.logs.count
            let refused = vm.play(CatalogGame(nxnative: built))
            require(refused == .refused(.savesUnavailable), "Engine save lock: Play returned \(refused)")
            let lockStages = vm.logs.dropFirst(beforeRefusal).map(\.message)
                .filter { $0.hasPrefix("Launch timing ") }.compactMap { $0.split(separator: " ").last.map(String.init) }
            require(lockStages == ["play", "preparation-began", "engine-save-check-began", "engine-save-concurrent-refused", "launch-refused"],
                    "Engine save lock: journal must time the refusal before preparation advances: \(lockStages)")
            require(vm.settingsNotice?.title == "Open question", "Engine save lock replaced an open notice")
            require(vm.launchingGameId == nil && vm.launchOverlay == nil && !vm.saveGate.hasActiveOperations,
                    "Engine save lock started preparing the launch")
            vm.settingsNotice = nil
            vm.presentAfterLaunchNotice()
            let busy = shown(vm)
            require(busy?.title == P("Lunar Observatory did not start", "Lunar Observatory n’a pas démarré"),
                    "Engine save lock title: \(busy?.title ?? "-")")
            require(busy?.message == P("Another program is using its save. Close it, then try again. Nothing was changed.",
                                        "Un autre programme utilise sa sauvegarde. Ferme-le, puis réessaie. Rien n’a été modifié."),
                    "Engine save lock message: \(busy?.message ?? "-")")
            require(busy?.answers == [P("Back", "Retour"), P("Try again", "Réessayer")] && busy?.focus == P("Try again", "Réessayer"),
                    "Engine save lock answers: \(busy?.answers ?? [])")
            if CommandLine.arguments.contains("--capture"), let notice = vm.settingsNotice {
                try capture(notice, locale: locale, name: "engine-save-in-use")
            }
            let lockBytes = try Data(contentsOf: engineLock)
            require(lockBytes == Data("engine mark".utf8), "Engine save lock mark changed")
            let currentAppBytes = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            require(currentAppBytes == appBytes, "Engine save lock rewrote the app")
            require(FileManager.default.contents(atPath: envFile.path) == envBytes, "Engine save lock wrote launch settings")
            let retry = vm.settingsNotice
            vm.settingsNotice = nil
            require(flock(fd, LOCK_UN) == 0, "Engine save lock fixture could not release the lock")
            if refused == .refused(.savesUnavailable) {
                retry?.runAnswer(.retry)
            }
            await wait { vm.launchingGameId == nil && vm.launchOverlay == nil }
            require(vm.afterLaunchNotice == nil && vm.settingsNotice == nil, "Released engine save lock still blocks Play")

            // E02 · M3: the Home button notice names the path; without System Settings, only OK.
            vm.settingsNotice = nil
            vm.showHomeButtonNotice(canOpenSettings: true, openSettings: {})
            let home = shown(vm)
            require(home?.message == P("To use the Home button in Oort NX, open System Settings › Game Controllers, choose your controller, then add Oort NX to Home Button Overrides. You will need a mouse or a keyboard there.",
                                       "Pour utiliser le bouton Home dans Oort NX, ouvre Réglages Système › Manettes de jeu, choisis ta manette, puis ajoute Oort NX aux substitutions du bouton principal. Il faudra une souris ou un clavier."),
                    "E02 message: \(home?.message ?? "no notice")")
            require(home?.answers == [P("Keep Apple’s action", "Garder l’action d’Apple"), P("Open System Settings", "Ouvrir Réglages Système")]
                    && home?.focus == P("Keep Apple’s action", "Garder l’action d’Apple"),
                    "E02 answers: \(home?.answers ?? []) focus \(home?.focus ?? "-")")
            vm.settingsNotice = nil
            vm.showHomeButtonNotice(canOpenSettings: false, openSettings: {})
            require(shown(vm)?.answers == ["OK"], "E02 without System Settings: \(shown(vm)?.answers ?? [])")

            // E03 · N2: a recovery that fails says so at the next Play, with its four answers.
            let location = try vm.defaultSaveLocation(for: saved)
            try FileManager.default.createDirectory(at: location.root, withIntermediateDirectories: true)
            try Data("not a journal".utf8).write(to: location.root.appendingPathComponent(".nxlibrary-save-transaction.json"))
            vm.settingsNotice = nil
            vm.alertMessage = nil
            require(!vm.savesPermitPlay(saved), "E03: Play waits for the recovery")
            require(vm.alertMessage?.hasPrefix(P("This game’s save needs recovery.", "La sauvegarde de ce jeu doit être récupérée.")) == true,
                    "E03: during the recovery the message stays: \(vm.alertMessage ?? "-")")
            vm.alertMessage = nil
            await wait { vm.failedSaveRecoveries.contains(location.root.path) && !vm.saveGate.isBusy(titleID: "0100000000002000") }
            require(!vm.savesPermitPlay(saved), "E03: Play stays off")
            let failed = shown(vm)
            require(failed?.title == P("The save of Solar Garden could not be recovered", "La sauvegarde de Solar Garden n’a pas pu être récupérée"),
                    "E03 title: \(failed?.title ?? "no notice")")
            require(failed?.message == P("Play stays off until the save is recovered. Oort NX kept copies of the save from before the problem.",
                                         "« Jouer » reste désactivé tant que la sauvegarde n’est pas récupérée. Oort NX a gardé des copies de la sauvegarde d’avant le problème."),
                    "E03 message: \(failed?.message ?? "-")")
            require(failed?.answers == [P("Try again", "Réessayer"), P("Open copies", "Ouvrir les copies"), P("Open log", "Ouvrir le journal"), P("Back", "Retour")]
                    && failed?.focus == P("Try again", "Réessayer"),
                    "E03 answers: \(failed?.answers ?? []) focus \(failed?.focus ?? "-")")
            require(vm.alertMessage == nil, "E03: no second message")
            // Try again runs the recovery again; meanwhile Play asks to wait, as the first time.
            vm.settingsNotice?.runAnswer(.retry)
            vm.settingsNotice = nil
            require(vm.alertMessage?.hasPrefix(P("This game’s save needs recovery.", "La sauvegarde de ce jeu doit être récupérée.")) == true,
                    "E03 Try again: \(vm.alertMessage ?? "-")")
            vm.alertMessage = nil
            await wait { vm.failedSaveRecoveries.contains(location.root.path) && !vm.saveGate.isBusy(titleID: "0100000000002000") }
            try FileManager.default.removeItem(at: location.root.appendingPathComponent(".nxlibrary-save-transaction.json"))
            vm.failedSaveRecoveries = []

            // E04 · N4: cloud saves at launch name their cause and open the Saves settings, once the launch screen
            // that would hide the notice has gone.
            vm.settingsNotice = nil
            vm.launchOverlay = LaunchOverlayState(game: .nxnative(built))
            vm.showCloudSavesNotUpdated(CloudSavesPreferences.Failure.iCloudDriveOff)
            require(vm.settingsNotice == nil, "E04: nothing under the launch screen")
            vm.launchOverlay = nil
            let cloud = shown(vm)
            require(cloud?.title == P("Cloud saves not updated", "Sauvegardes cloud non mises à jour"), "E04 title: \(cloud?.title ?? "no notice")")
            require(cloud?.message == P("iCloud Drive is not on for this Mac. Turn it on in System Settings › Apple Account › iCloud, or choose a folder. The game starts with the save on this Mac.",
                                        "iCloud Drive n’est pas activé sur ce Mac. Active-le dans Réglages Système › Compte Apple › iCloud, ou choisis un dossier. Le jeu démarre avec la sauvegarde de ce Mac."),
                    "E04 message: \(cloud?.message ?? "-")")
            require(cloud?.answers == [P("Back", "Retour"), P("Open Saves settings", "Ouvrir les réglages Sauvegardes")]
                    && cloud?.focus == P("Open Saves settings", "Ouvrir les réglages Sauvegardes"),
                    "E04 answers: \(cloud?.answers ?? []) focus \(cloud?.focus ?? "-")")
            vm.settingsNotice = nil

            // A notice already open when the launch screen goes keeps its place: the launch's notice waits for its answer.
            vm.launchOverlay = LaunchOverlayState(game: .nxnative(built))
            vm.showCloudSavesNotUpdated(CloudSavesPreferences.Failure.iCloudDriveOff)
            vm.showSettingsNotice(title: "Open question", message: "Fixture")
            vm.launchOverlay = nil
            require(vm.settingsNotice?.title == "Open question", "E04: an open notice was replaced by \(vm.settingsNotice?.title ?? "nothing")")
            vm.settingsNotice = nil
            vm.presentAfterLaunchNotice()
            require(vm.settingsNotice?.title == P("Cloud saves not updated", "Sauvegardes cloud non mises à jour"),
                    "E04: the launch's notice after the open one: \(vm.settingsNotice?.title ?? "nothing")")
            vm.settingsNotice = nil
            vm.presentAfterLaunchNotice()
            require(vm.settingsNotice == nil, "E04: the launch's notice comes once")

            // E05 · N10: a save copy refused for space says so in the player's language; another failure quotes macOS.
            require(SaveFailure.copy(errno: ENOSPC) == .noSpace, "E05: ENOSPC is a full disk")
            require(SaveFailure.noSpace.localizedDescription == P("There is not enough space on this Mac to copy the save. Free some space, then try again.",
                                                                    "Il n’y a pas assez d’espace sur ce Mac pour copier la sauvegarde. Libère de l’espace, puis réessaie."),
                    "E05 message: \(SaveFailure.noSpace.localizedDescription)")
            require(L10n.text(SavePanelModel.Activity.backup.failureTitle) == P("Backup failed", "Échec de la copie de sauvegarde"),
                    "E05 title: \(L10n.text(SavePanelModel.Activity.backup.failureTitle))")
            let other = SaveFailure.copy(errno: EACCES).localizedDescription
            require(other.hasPrefix(P("The save could not be copied. macOS says: ", "La sauvegarde n’a pas pu être copiée. macOS indique : "))
                    && other.count > 45, "E05 other failure: \(other)")
        }

        settings.settings.cloudSaves = .iCloudDrive
        vm.cloudSavesPreferences.write = { _, _ in }
        let title = built.titleId!
        @MainActor func launchResult(_ scenario: String, afterPress: () throws -> Void = {}) async throws -> PlayResult? {
            vm.settingsNotice = nil
            vm.alertMessage = nil
            let (results, result) = AsyncStream<PlayResult>.makeStream()
            let pressed = vm.play(CatalogGame(nxnative: built)) {
                if case .result(let outcome) = $0 {
                    result.yield(outcome)
                    result.finish()
                }
            }
            require(pressed == .accepted(.pending) && vm.launchOverlay != nil && vm.afterLaunchNotice != nil,
                    "\(scenario): prepared without cloud saves first, got \(pressed)")
            guard pressed == .accepted(.pending) else { return pressed }
            require(vm.saveGate.isBusy(titleID: title), "\(scenario): preparation holds the save lease")
            try afterPress()
            let timeout = DispatchWorkItem { result.finish() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: timeout)
            defer { timeout.cancel() }
            var iterator = results.makeAsyncIterator()
            return await iterator.next()
        }

        // A late refusal must release the save lease so the player can retry without restarting.
        vm.launchService = LaunchService(launcher: FixtureAppLauncher(result: .failed(nil)))
        let answer = try await launchResult("Refused launch") { try FileManager.default.removeItem(at: executable) }
        require(answer == .refused(.stale) && vm.launchOverlay == nil, "Refused launch: \(answer.map { "\($0)" } ?? "no answer")")
        require(!vm.saveGate.isBusy(titleID: title), "Refused launch: the save lease was released")
        require(vm.settingsNotice == nil && vm.afterLaunchNotice == nil,
                "Refused launch: a game that did not start says \(vm.settingsNotice?.message ?? "nothing yet, but later")")

        // A refusal from the opener on that retry must also release the save lease.
        try Data("#!/bin/sh\n".utf8).write(to: executable)
        let openError = "Fixture opener refused"
        vm.launchService = LaunchService(launcher: FixtureAppLauncher(result: .failed(openError)))
        let retried = try await launchResult("Opener refused")
        require(retried == .refused(.openFailed) && vm.alertMessage == openError && vm.launchOverlay == nil,
                "Opener refused: retry reached the fake opener, got \(retried.map { "\($0)" } ?? "no answer")")
        require(!vm.saveGate.isBusy(titleID: title), "Opener refused: the save lease was released")

        // Two controllers: Play asks who plays, then the game gets the order on that card, not the plan saved since.
        try Data("\0DM_PAD_PRESS_TO_JOIN\0".utf8).write(to: HomeMenu.hostExecutable(in: app))
        let recorder = RecordingLauncher()
        vm.launchService = LaunchService(launcher: recorder)
        vm.connectedControllers = {
            ["one", "two"].map { .init(id: $0, name: "Pro Controller", kind: .nintendoSwitch, modelKey: "pro controller",
                                       identity: .hardware($0), status: .init()) }
        }
        try await vm.savePlayerPlan(PlayerPlan(mode: .pressToJoin))
        require(vm.play(CatalogGame(nxnative: built)) == .accepted(.pending) && vm.launchOverlay == nil, "Who plays: Play waits for the card")
        await wait { vm.launchCard is PlayersBeforePlayModel }
        try await vm.savePlayerPlan(PlayerPlan(mode: .inOrder))
        vm.launchCard?.handle(.menu)
        await wait { recorder.environment != nil && vm.launchOverlay == nil }
        require(recorder.environment?["DM_PAD_PRESS_TO_JOIN"] == "1",
                "Who plays: the order shown did not reach the game: \(recorder.environment?.keys.sorted() ?? [])")
        let kept = try await vm.readPlayerPlan()
        require(kept == PlayerPlan(mode: .inOrder), "Who plays: the card wrote the saved plan")
        try await checkTrade(vm, built)
        vm.connectedControllers = { [] }

        // A game opened elsewhere did not start with the local save either.
        vm.launchService = LaunchService(launcher: FixtureAppLauncher(result: .joined(.current)))
        let saveRoot = try vm.defaultSaveLocation(for: built).root
        let owner = open(saveRoot.appendingPathComponent("save.lock").path, O_RDWR | O_CLOEXEC)
        let send = open(saveRoot.appendingPathComponent("save.send.lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        defer { if owner >= 0 { close(owner) }; if send >= 0 { close(send) } }
        guard owner >= 0, send >= 0, flock(owner, LOCK_EX | LOCK_NB) == 0, flock(send, LOCK_EX | LOCK_NB) == 0
        else { throw POSIXError(.EIO) }
        let beforeLaunch = Date()
        let joined = try await launchResult("Open elsewhere")
        require(flock(owner, LOCK_UN) == 0 && flock(send, LOCK_UN) == 0, "Previous cloud send: release fixture locks")
        require(joined == .accepted(.gameOpened) && vm.launchOverlay == nil, "Open elsewhere: \(joined.map { "\($0)" } ?? "no answer")")
        require(vm.settingsNotice == nil && vm.afterLaunchNotice == nil,
                "Open elsewhere: a game this press did not start says \(vm.settingsNotice?.message ?? "nothing yet, but later")")
        let timing = vm.logs.filter { $0.message.hasPrefix("Launch timing ") }
        let fields = timing.map { $0.message.split(separator: " ") }
        let stages = fields.compactMap { $0.count == 6 ? String($0[5]) : nil }
        let expectedStages = ["play", "preparation-began", "engine-save-check-began", "engine-save-cloud-send-observed",
                              "save-gate-acquired", "nextendo-skipped", "preparation-ended", "opening", "already-open"]
        require(stages.suffix(expectedStages.count) == expectedStages,
                "Launch timing in Settings logs: previous cloud send should be marked without blocking Play; got \(stages.suffix(expectedStages.count))")
        let latestFields = fields.suffix(expectedStages.count)
        let durations = latestFields.compactMap { $0.count == 6 ? Int($0[3].dropFirst()) : nil }
        require(Set(latestFields.compactMap { $0.count == 6 ? UUID(uuidString: String($0[2])) : nil }).count == 1
                && durations.count == expectedStages.count && durations.first == 0 && durations == durations.sorted()
                && timing.suffix(expectedStages.count).allSatisfy { $0.timestamp >= beforeLaunch },
                "Launch timing keeps one attempt, timestamps and nondecreasing elapsed milliseconds")
        require(timing.allSatisfy { entry in
            !entry.message.contains(built.name) && !entry.message.contains(title)
            && !entry.message.contains(root.path)
        }, "Launch timing excludes the title, its ID and the synthetic home path")
        try checkCloudFallback()
        if failures > 0 { exit(1) }
        print("Launch and save causes: every refusal says its cause and offers the action that works: PASS")
    }
}
'''

capture_folder = os.environ.get("OORT_SAVE_LOCK_CAPTURES")
focus = os.environ.get("OORT_SAVE_PROBE")
run_host(HOST + FIXTURE, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name(),
         capture=Path(capture_folder) if capture_folder else None,
         arguments=(*(("--capture",) if capture_folder else ()), *((focus,) if focus else ())))
