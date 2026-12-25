#!/usr/bin/env python3
"""Play asks once before Nextendo turns a game's code mods off (0.7.0, lot C).

The real Play on a synthetic game with invented mods: a fake opener, a fake Nextendo and choices kept in memory. No
window, no sound, no network, no game. Needs a debug build of the app.
"""
from audit_probe_host import run_host
from run_protected_builds import FIXTURE
from screen_host import package_name

HOST = r'''
import AppKit
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

@MainActor var failures = 0
@MainActor func require(_ condition: Bool, _ message: @autoclosure () -> String) {
    if !condition { print("FAIL: " + message()); failures += 1 }
}

/// Keeps what the opener receives and opens nothing.
final class Opener: AppLaunching, @unchecked Sendable {
    private(set) var opened: [[String: String]] = []
    func open(_ url: URL, environment: [String: String], suppressInheritedPlayerMode: Bool,
              begin: Date, expectedArtifact: String?, onExit: (@Sendable () -> Void)?,
              completion: @escaping @Sendable (AppOpenResult) -> Void) {
        opened.append(environment)
        completion(.failed("Fixture opener"))
    }
}

final class Service: @unchecked Sendable {
    var isUp = true
    private(set) var checks = 0
    func send(_ request: URLRequest) -> (Data, URLResponse) {
        let account = request.url!.path == "/api/oauth/userinfo"
        if !account { checks += 1 }
        let body = account ? #"{"username":"Test player"}"# : #"{"access_token":"memory-only","refresh_token":"rotated"}"#
        return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: isUp ? 200 : 503, httpVersion: nil, headerFields: nil)!)
    }
}

final class Choices: SavedChoicesStore {
    let memory = MemorySavedChoices()
    var refuses = false
    func value(_ env: String, domain: String) -> String? { memory.value(env, domain: domain) }
    func set(_ value: String?, _ env: String, domain: String) throws {
        if refuses { throw SavedChoicesError.notSaved(domain) }
        try memory.set(value, env, domain: domain)
    }
}

@main struct CodeModsOnlineProbe {
    static let title = "0100000000001000", domain = "org.nxnative.0100000000001000"
    static let mode = "arcaneMultiplayerMode"

    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        let fm = FileManager.default
        let (vm, settings, root) = try makeModel("code-mods-online")
        try readyEngine(vm, root)
        let app = root.appendingPathComponent("Applications/Lunar Observatory.app")
        let binaries = app.appendingPathComponent("Contents/MacOS"), data = app.appendingPathComponent("Contents/Resources/dm")
        for folder in [binaries, data] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }
        try (["CFBundleIdentifier": domain, "CFBundleName": "Lunar Observatory", "CFBundleExecutable": "Lunar",
              "CFBundleShortVersionString": "1.0", "DMTitleID": title, "DMSettings": [Any]()] as NSDictionary)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try Data("#!/bin/sh\n".utf8).write(to: binaries.appendingPathComponent("Lunar"))
        try Data("DM_NEXTENDO_PRESENCE\0DM_NEXTENDO_LOGIN_DIR\0".utf8).write(to: binaries.appendingPathComponent("dmhost"))
        try Data("""
                 {"game":"\(title)","settings":[{"env":"DM_NETWORK","kind":"choice","section":"Game","label":"Network",
                  "default":"offline","options":[["offline","Offline"],["ldn","Local communication"],["nextendo","Online"]]}]}
                 """.utf8).write(to: data.appendingPathComponent("launcher.json"))
        var fixture = PortedGame(name: "Lunar Observatory", url: app, platform: .macApp, sizeBytes: 1_000,
                                 modificationDate: .now, titleId: title)
        fixture.status = .built
        vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [fixture], enableSource: true))
        let game = vm.libraryGames.first { $0.titleId == title }!

        let opener = Opener(), service = Service(), choices = Choices()
        settings.settings.nextendoClientID = "sample-client"
        vm.launchService = LaunchService(launcher: opener)
        vm.cloudSavesPreferences.write = { _, _ in }
        vm.nextendoOAuth = NextendoOAuth(store: NextendoTokenStore()) { service.send($0) }
        vm.runtimeSettings.savedChoices = choices
        vm.connectedControllers = { [] }
        _ = try await NextendoTokenStore().withLock { try $0.write("fixture") }
        try choices.set("online", mode, domain: domain)

        let store = vm.modStore(for: game)!
        func patch(_ name: String) throws {
            let file = store.codeModsFolder.appendingPathComponent("\(name)/exefs/version.pchtxt")
            try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(name.utf8).write(to: file)
            try store.setOn(true, folderName: name)
        }
        /// The marks the engine leaves in the app for each code mod it built in.
        func build() throws {
            let mods = data.appendingPathComponent("mods")
            if fm.fileExists(atPath: mods.path) { try fm.removeItem(at: mods) }
            for name in try store.codeMods(store.enabledCodeMods(), stage: nil) {
                try fm.createDirectory(at: mods.appendingPathComponent(name), withIntermediateDirectories: true)
                try Data().write(to: mods.appendingPathComponent("\(name)/dm_code.tsv"))
            }
        }
        func wait(_ what: String, _ done: () -> Bool) async {
            for _ in 0..<800 where !done() { try? await Task.sleep(for: .milliseconds(10)) } // ignored: only cancellation
            require(done(), "\(what): nothing happened")
        }
        func isIdle() -> Bool { vm.launchingGameId == nil && vm.launchOverlay == nil && !vm.saveGate.hasActiveOperations }
        /// As the shell does (`finishSettingsNotice`).
        func answer(_ id: SettingsNotice.AnswerID) {
            let notice = vm.settingsNotice
            vm.settingsNotice = nil
            notice?.onDismiss?()
            notice?.runAnswer(id)
            vm.presentAfterLaunchNotice()
        }
        func press() { vm.alertMessage = nil; vm.launchGame(game) }
        func asks(_ what: String) async {
            let before = opener.opened.count
            press()
            await wait(what) { vm.settingsNotice != nil }
            require(opener.opened.count == before && isIdle(), "\(what): the question holds a launch or the save")
        }
        /// One launch, without a question; the environment the game gets.
        func opens(_ what: String, _ act: () -> Void) async -> [String: String] {
            let before = opener.opened.count
            act()
            await wait(what) { opener.opened.count > before && isIdle() }
            require(opener.opened.count == before + 1 && vm.settingsNotice == nil, "\(what): one launch and no question")
            return opener.opened.last ?? [:]
        }
        func isOffline(_ env: [String: String]) -> Bool { env["DM_NETWORK"] == "offline" && env["DM_NEXTENDO_CLIENT_ID"] == nil }

        // File mods alone change nothing online.
        try fm.createDirectory(at: store.modsFolder.appendingPathComponent("Colors/romfs"), withIntermediateDirectories: true)
        try store.setOn(true, folderName: "Colors")
        var env = await opens("File mods only", press)
        require(env["DM_NEXTENDO_CLIENT_ID"] == "sample-client" && env["DM_MODS_OFF"] == nil, "File mods only: online, nothing off: \(env)")

        try patch("Faster")
        try build()
        // Without Nextendo the game plays offline with its mods: no question, and one wait only.
        service.isUp = false
        let checks = service.checks
        env = await opens("Nextendo down", press)
        require(isOffline(env) && env["DM_MODS_OFF"] == "" && service.checks == checks + 1,
                "Nextendo down: offline with the mods after one check: \(env), \(service.checks - checks) checks")
        service.isUp = true

        for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
            L10n.setContext(locale)
            let french = locale.language == .french
            func P(_ en: String, _ fr: String) -> String { french ? fr : en }
            func shows(_ what: String, _ line: String) {
                guard let notice = vm.settingsNotice else { return }
                require(notice.title == P("Your code mods are off online", "Tes mods de code sont coupés en ligne"), "\(what): \(notice.title)")
                let expected = [line, P("Your other mods stay on.", "Tes autres mods restent actifs.")].map(SettingsNotice.Block.paragraph)
                require(notice.blocks == expected, "\(what): \(notice.blocks)")
                let titles = notice.answers.map { L10n.text($0.title) }
                require(titles == [P("Cancel", "Annuler"), P("Play offline with my mods", "Jouer hors ligne avec mes mods"),
                                   P("Play online", "Jouer en ligne")] && titles[notice.initialFocus] == P("Play online", "Jouer en ligne"),
                        "\(what): \(titles), focus \(titles[notice.initialFocus])")
            }
            try choices.memory.set(nil, "arcaneOnlineWithoutCodeMods", domain: domain)
            let kept = choices.memory.values

            press()
            let second = vm.play(CatalogGame(nxnative: game))
            require(second == .refused(.launchInProgress), "A second Play during the check: \(second)")
            await wait("The question") { vm.settingsNotice != nil }
            shows("one", P("“Faster” does not work with Nextendo.", "« Faster » ne marche pas avec Nextendo."))
            var opened = opener.opened.count
            answer(.back)
            try? await Task.sleep(for: .milliseconds(300)) // ignored: only cancellation
            require(opener.opened.count == opened && isIdle() && choices.memory.values == kept, "Cancel starts or writes something")

            await asks("Offline not saved")
            choices.refuses = true
            opened = opener.opened.count
            answer(.alternative(0))
            choices.refuses = false
            require(vm.settingsNotice?.title == P("Lunar Observatory did not start", "Lunar Observatory n’a pas démarré")
                    && opener.opened.count == opened && isIdle() && choices.memory.values == kept,
                    "Offline not saved: \(vm.settingsNotice?.title ?? "no notice")")
            answer(.back)

            await asks("Offline")
            env = await opens("Offline") { answer(.alternative(0)) }
            require(isOffline(env) && env["DM_MODS_OFF"] == "" && choices.value(mode, domain: domain) == "offline",
                    "Offline keeps the mods and the choice: \(env)")
            try choices.set("online", mode, domain: domain)

            await asks("Online")
            env = await opens("Online") { answer(.retry) }
            require(env["DM_NEXTENDO_CLIENT_ID"] != nil && env["DM_MODS_OFF"]?.hasSuffix("-Faster") == true, "Online, mods off: \(env)")
            env = await opens("Online again", press)
            require(env["DM_MODS_OFF"]?.hasSuffix("-Faster") == true, "Online again: \(env)")

            // Another set of code mods is another question.
            try patch("Camera")
            try build()
            await asks("Two mods")
            shows("several", P("2 code mods do not work with Nextendo.", "2 mods de code ne marchent pas avec Nextendo."))
            answer(.back)
            try store.setOn(false, folderName: "Camera")
            try build()
        }

        // The question comes first, then the players, then the buttons: each once, and a single launch.
        try choices.memory.set(nil, "arcaneOnlineWithoutCodeMods", domain: domain)
        vm.connectedControllers = { [
            .init(id: "a", name: "Pro Controller", kind: .nintendoSwitch, modelKey: "pro controller", identity: .hardware("a"), status: .init()),
            .init(id: "b", name: "Xbox Wireless Controller", kind: .xbox, modelKey: "xbox wireless controller", identity: .hardware("b"), status: .init()),
        ] }
        let entries = vm.logs.count
        await asks("Order")
        require(vm.launchCard == nil, "Order: a card is under the question")
        answer(.retry)
        await wait("Order, players") { vm.launchCard is PlayersBeforePlayModel }
        vm.launchCard?.handle(.menu)
        await wait("Order, buttons") { vm.launchCard is GameButtonsModel }
        require(vm.settingsNotice == nil, "Order: the question came back")
        _ = await opens("Order") { (vm.launchCard as? GameButtonsModel)?.perform(.play) }
        let stages = vm.logs.dropFirst(entries).map(\.message).filter { $0.hasPrefix("Launch timing ") }
            .compactMap { $0.split(separator: " ").last.map(String.init) }
        require(stages.filter { ["play", "nextendo-began", "nextendo-online", "save-gate-acquired", "opening"].contains($0) }
                == ["play", "nextendo-began", "nextendo-online", "save-gate-acquired", "nextendo-began", "nextendo-online", "opening"],
                "Order: the log follows one Play: \(stages)")
        vm.connectedControllers = { [] }

        // A save operation that began under the question still holds the launch.
        try choices.memory.set(nil, "arcaneOnlineWithoutCodeMods", domain: domain)
        await asks("Busy save")
        let token = vm.saveGate.begin(titleID: title)!
        let opened = opener.opened.count
        answer(.retry)
        await wait("Busy save") { vm.alertMessage != nil }
        require(opener.opened.count == opened && vm.launchingGameId == nil, "Busy save: the game started")
        vm.saveGate.end(titleID: title, token: token)

        // env.txt can hold the game online: the question does not offer what the file would undo.
        try choices.memory.set(nil, "arcaneOnlineWithoutCodeMods", domain: domain)
        try fm.createDirectory(at: store.supportFolder, withIntermediateDirectories: true)
        try EnvFileEditor.set("DM_NETWORK", to: "nextendo", in: store.supportFolder.appendingPathComponent("env.txt"))
        await asks("Fixed online")
        require(vm.settingsNotice?.answers.map(\.title) == ["Cancel", "Play online"], "Fixed online: \(vm.settingsNotice?.choices ?? [])")
        if failures > 0 { exit(1) }
        print("Code mods online: asked once per set, before the players, and only when Nextendo answers: PASS")
    }
}
'''

run_host(HOST + FIXTURE, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
