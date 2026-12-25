#!/usr/bin/env python3
"""Long builds are protected: adding a game while one runs joins the queue and leaves the running build alone, and
quitting, closing the window or cancelling asks first.

The real view models and app delegate, a synthetic library, a synthetic engine folder and `/bin/sleep` as the engine
process, in the shared probe home: no window on screen, no sound, no network, no game. Needs a debug build of the app
(`scripts/check swift`).
"""
import os
from pathlib import Path

from audit_probe_host import ROOT, run_host
from screen_host import package_name

# Shared with the capture scripts: a library with one game being built and a second one chosen in Add game.
FIXTURE = r'''
@MainActor func makeModel(_ fixture: String = "protected-builds") throws -> (AppViewModel, AppSettingsStore, URL) {
    let root = AppData.supportRoot.appendingPathComponent(fixture)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
    settings.settings.interfaceSounds = false
    // The probe has no notification center to send to.
    settings.settings.notifyPortingEnds = false
    let vm = AppViewModel(settingsStore: settings, catalog: .init(),
                          repository: .init(store: .init(directory: root)), registerNotifications: false)
    return (vm, settings, root)
}

/// An engine folder that reads extracted games (so no keys are needed), checked and certified.
@MainActor func readyEngine(_ vm: AppViewModel, _ root: URL) throws {
    let repo = root.appendingPathComponent("engine")
    try FileManager.default.createDirectory(at: repo.appendingPathComponent("scripts"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: repo.appendingPathComponent("dm"), withIntermediateDirectories: true)
    try Data("'--title-id'\nimport pack_dump\n".utf8).write(to: repo.appendingPathComponent("scripts/build_ipa_from_nsp.py"))
    vm.setup.nxnativePath = repo.path
    let apps = root.appendingPathComponent("Applications")
    try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
    vm.libraryFolder = apps
    vm.setup.isNxnativeValid = true
    vm.setup.environmentStatus = EnvironmentStatus(repoURL: repo, pythonURL: nil, developerDir: nil,
        metalVersion: "32023.1", xcodeVersion: "Xcode 27.2", tools: [], issues: [])
    vm.setup.compatibilityReport = CompatibilityReport(ok: true, checks: [], metal: .same)
}

func dump(_ name: String, _ title: String, _ root: URL) throws -> SelectableGame {
    let folder = root.appendingPathComponent("files/\(name)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return SelectableGame(id: title, name: name, titleId: title, files: [
        GameFileItem(url: folder, kind: .base, titleId: title, sizeBytes: 1_000, sourceLayout: .extracted)])
}

/// The running build, as `beginBuild` and the engine's events leave it.
@MainActor func startFirstBuild(_ vm: AppViewModel, _ root: URL) throws -> PortedGame {
    var first = PortedGame(name: "Lunar Observatory", url: root.appendingPathComponent("first"), platform: .macApp,
                           sizeBytes: 1_000, modificationDate: .now, titleId: "0100000000001000")
    first.status = .notBuilt
    vm.applyCatalog(try vm.catalogRepository.mergeNXNative(scanned: [first], enableSource: true))
    let stored = vm.libraryGames.first { $0.titleId == first.titleId }!
    let porting = vm.porting
    porting.hasRestoredBuildQueue = true
    porting.activeBuildRequest = BuildRequest(gameID: stored.id, name: stored.name, arguments: [],
                                              withoutCache: false, rebuild: false)
    vm.isBuilding = true
    vm.currentBuildGameID = stored.id
    vm.lastBuildGameID = stored.id
    porting.buildState = .running
    porting.buildWizardStep = 3
    porting.currentStageName = "extract"
    porting.currentStepName = "reading"
    porting.stageIndex = 2
    porting.totalStages = 8
    porting.progressFraction = 0.4
    porting.buildStages = [BuildStageItem(id: 2, name: "extract", step: "reading", isRunning: true)]
    return stored
}

@MainActor func settle(_ seconds: Double = 0.3) async {
    try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
}
'''

HOST = r'''
import AppKit
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// Never shown: the delegate brings the shell forward before it asks.
final class HiddenShell: NSWindow {
    override var isKeyWindow: Bool { true }
    override func makeKeyAndOrderFront(_ sender: Any?) {}
}

/// Records what the app answers and always stays alive.
final class QuitRecorder: NSObject, NSApplicationDelegate {
    var replies: [NSApplication.TerminateReply] = []
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        replies.append(AppDelegate().applicationShouldTerminate(sender))
        return .terminateCancel
    }
}

var failures = 0
func require(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); failures += 1 }
}

@main struct ProtectedBuildsProbe {
    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        L10n.setContext(.init(language: .english, region: "US"))
        try await buildHeldBySavesDoesNotSayGameIsOpen(running: false)
        try await buildHeldBySavesDoesNotSayGameIsOpen(running: true)
        if CommandLine.arguments.contains("--held") {
            if failures > 0 { exit(1) }
            print("Held builds: PASS")
            return
        }
        try await secondGameDuringABuild()
        try await addGameDuringABuildKeepsItsPlace()
        try await cancellingAsks()
        try await quittingAsks()
        if failures > 0 { exit(1) }
        print("Protected builds: PASS")
    }

    @MainActor static func buildHeldBySavesDoesNotSayGameIsOpen(running: Bool) async throws {
        let (vm, settings, root) = try makeModel("held-\(running)")
        let fm = FileManager.default
        let apps = root.appendingPathComponent("Applications")
        vm.libraryFolder = apps
        let finalApp = apps.appendingPathComponent("Still Harbor.bundle")
        let output = root.appendingPathComponent("EngineOutput.bundle")
        let tempDir = root.appendingPathComponent("stage")
        let tempApp = tempDir.appendingPathComponent(finalApp.lastPathComponent)
        let title = "0100000000004100"
        let bundleID = "org.example.oort.save-hold.\(UUID().uuidString)"
        for (fixture, version) in [(finalApp, "1.0"), (output, "2.0")] {
            let contents = fixture.appendingPathComponent("Contents")
            try fm.createDirectory(at: contents, withIntermediateDirectories: true)
            let plist = try PropertyListSerialization.data(fromPropertyList: [
                "CFBundleIdentifier": bundleID, "CFBundleShortVersionString": version
            ], format: .xml, options: 0)
            try plist.write(to: contents.appendingPathComponent("Info.plist"))
        }
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        var fixture = PortedGame(name: "Still Harbor", url: finalApp, platform: .macApp,
                                 sizeBytes: 1_000, modificationDate: .now, bundleId: bundleID, titleId: title)
        fixture.status = .built
        let game = fixture
        vm.applyCatalog(try vm.catalogRepository.updateNXNativeGames { $0 = [game] })
        guard RunningGameMonitor.runningApplication(for: game) == nil,
              let lease = vm.saveGate.begin(titleID: title) else {
            require(false, "no real process may match the fixture, and its save lease must be available")
            return
        }
        defer { vm.saveGate.end(titleID: title, token: lease) }

        let service = BuildService()
        let porting = vm.porting
        porting.buildService = service
        vm.isBuilding = true
        let result: BuildResult = await withCheckedContinuation { done in
            service.start(command: .init(executable: URL(fileURLWithPath: "/bin/cp"),
                                         arguments: ["-R", output.path, tempApp.path],
                                         environment: [:], workingDirectory: root),
                          logURL: root.appendingPathComponent("fake.log"), tempApp: tempApp, finalApp: finalApp,
                          holdInstall: { running },
                          acquireInstall: {
                              precondition(!running, "a running game must not reach the installation lease")
                              return try vm.requireSaveInstallLease(for: game)
                          },
                          eventHandler: { _ in }, completion: { done.resume(returning: $0) })
        }
        guard result.success, result.heldApp == tempApp else {
            require(false, "the synthetic build must succeed and stay in staging: \(result)")
            return
        }
        await porting.finishBuild(result, gameID: game.id, finalApp: finalApp, tempDir: tempDir,
                                  nextendoRequested: false, stagedCodeMods: nil)

        let pending = try vm.catalogRepository.load().nxnativeGames.first { $0.id == game.id }?.pendingInstall
        require(pending?.tempApp == tempApp && pending?.finalApp == finalApp, "the build is saved for later installation")
        require(BuildOutputInstaller.version(of: tempApp) == "2.0", "the new build stays in staging")
        require(BuildOutputInstaller.version(of: finalApp) == "1.0", "the installed build is untouched")
        require((porting.currentStageName == PendingInstall.stageName) == running,
                "only a running game should show the quit-game stage: \(porting.currentStageName)")
        require(vm.logs.contains { $0.message.contains("\(game.name) is open") } == running,
                "only a running game should be named as open in the log")
        require(result.heldForSave == !running, "the service must return the actual reason it held the build")
        let notice = PortingNotice.text(game: game.name, success: true, reason: nil, held: true,
                                       heldForSave: result.heldForSave)
        require(notice.body == (running ? "It installs when you quit the game." : "Installs after the save operation"),
                "the optional notification must use the same reason")
        require(vm.logs.contains { $0.message.contains("Installs after the save operation") } == !running,
                "the log must say when the build can install")
        if CommandLine.arguments.contains("--capture") {
            for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
                L10n.setContext(locale)
                let size = CGSize(width: 1070, height: 520)
                let view = AddGameStepThreeView(viewModel: vm, porting: porting, router: AppRouter(settings: settings),
                                                onActions: { _ in })
                    .environment(\.nxAppLocale, locale)
                    .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                    .frame(width: size.width, height: size.height).background(Color.black)
                    .environment(\.colorScheme, .dark)
                let image = ImageRenderer(content: view).cgImage!
                let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
                let captures = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures")
                try fm.createDirectory(at: captures, withIntermediateDirectories: true)
                try png.write(to: captures.appendingPathComponent("held-\(running)-\(locale.language.rawValue).png"))
            }
            L10n.setContext(.init(language: .english, region: "US"))
            if !running {
                let size = CGSize(width: 1070, height: 660)
                let view = ConsoleView(viewModel: vm, router: AppRouter(settings: settings), showsHints: false)
                    .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: size.width, height: size.height)))
                    .frame(width: size.width, height: size.height).background(Color.black)
                    .environment(\.colorScheme, .dark)
                let host = NSHostingView(rootView: view)
                host.frame.size = size
                let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
                window.contentView = host
                defer { window.contentView = nil }
                window.layoutIfNeeded()
                await settle()
                precondition(!window.isVisible)
                let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let captures = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("captures")
                try bitmap.representation(using: .png, properties: [:])!.write(to: captures.appendingPathComponent("console-en.png"))
            }
        }
    }

    /// Screen 12, the risk of the lot: Add game shares its state with the running build.
    @MainActor static func secondGameDuringABuild() async throws {
        let (vm, _, root) = try makeModel()
        await settle()
        let first = try startFirstBuild(vm, root)
        try readyEngine(vm, root)
        let porting = vm.porting

        func live() -> [String] {
            ["\(porting.buildState)", porting.currentStageName, porting.currentStepName, "\(porting.stageIndex)",
             "\(porting.totalStages)", "\(porting.progressFraction)", "\(porting.buildStages)",
             "\(vm.isBuilding)", "\(String(describing: vm.currentBuildGameID))",
             "\(String(describing: porting.activeBuildRequest?.gameID))"]
        }
        let before = live()

        porting.startNewAddGame()
        require(porting.buildWizardStep == 1, "a new draft opens on Choose while a build runs")
        porting.selectedGame = try dump("Solar Garden", "0100000000002000", root)
        require(porting.canAddSelectedGame, "Continue is available while a build runs")
        porting.goToWizardStep(2)
        require(porting.canStartBuild, "Add and port is available while a build runs")
        porting.addSelectedGame(buildNow: true)
        let second = vm.libraryGames.first { $0.titleId == "0100000000002000" }
        require(second != nil, "the second game is in the library")
        require(second.map { vm.buildQueue == [$0.id] } == true, "the second game joins the queue")
        require(second.map { vm.portingPills($0) == .queued } == true, "the library marks it Queued")
        require(live() == before, "queueing leaves the running build's progress as it was: \(live())")

        porting.startNewAddGame()
        porting.selectedGame = try dump("Tidal Atlas", "0100000000003000", root)
        porting.goToWizardStep(2)
        porting.addSelectedGame(buildNow: false)
        require(vm.libraryGames.contains { $0.titleId == "0100000000003000" }, "Add to library only works during a build")
        require(live() == before, "adding to the library leaves the running build's progress as it was: \(live())")

        // The first build ends: the queue takes the second one.
        porting.activeBuildRequest = nil
        vm.isBuilding = false
        vm.currentBuildGameID = nil
        porting.scheduleNextBuild()
        await settle()
        require(vm.buildQueue.isEmpty && second.map { id in
            vm.activityResults.entries.contains { entry in
                if case .build(let request) = entry.job { request.gameID == id.id } else { false }
            } || vm.currentBuildGameID == id.id
        } == true, "the queued game is built after the first one")
        require(first.id != second?.id, "two different games")
    }

    /// Where Add game lands during a build, and what a draft keeps.
    @MainActor static func addGameDuringABuildKeepsItsPlace() async throws {
        let (vm, _, root) = try makeModel()
        await settle()
        let first = try startFirstBuild(vm, root)
        try readyEngine(vm, root)
        let porting = vm.porting
        let defaults = GameRuntimeConfig()

        porting.addGameDidBecomeVisible(defaults: defaults, returningFromBack: false)
        require(porting.buildWizardStep == 3, "the game's own Porting pill and Activity show the running build")
        porting.opensNewDraft = true
        porting.addGameDidBecomeVisible(defaults: defaults, returningFromBack: false)
        require(porting.buildWizardStep == 1 && porting.selectedGame == nil, "Add a game opens a new draft")
        porting.selectedGame = try dump("Solar Garden", "0100000000002000", root)
        porting.goToWizardStep(2)
        porting.addGameDidBecomeVisible(defaults: defaults, returningFromBack: true)
        require(porting.buildWizardStep == 2, "back from Settings, the draft is as it was")
        require(porting.keepsDraft(against: "0100000000001000"), "a queued build does not take a draft's screen")
        require(!porting.keepsDraft(against: "0100000000002000"), "the draft's own build shows its progress")
        porting.showRunningBuild()
        require(porting.buildWizardStep == 3, "Activity shows the build over the draft")

        porting.startNewAddGame()
        porting.selectedGame = try dump("Lunar Observatory", first.titleId!, root)
        porting.goToWizardStep(2)
        require(porting.addBlocker == "This game is being built. Wait for it to finish." && !porting.canStartBuild,
                "the game being built cannot be added again")
        require(porting.addSelectedGame(buildNow: false) == .stays, "and nothing is saved over it")

        porting.startNewAddGame()
        porting.selectedGame = try dump("Tidal Atlas", "0100000000003000", root)
        porting.goToWizardStep(2)
        porting.presentBuildError(NXLibraryError.missingSources)
        require(porting.buildError == nil && porting.buildState == .running, "a refused draft leaves the build running")
        vm.settingsNotice = nil
        vm.alertMessage = nil

        // The first build fails while the draft is on Review: its error is not the draft's.
        await porting.finishBuild(.init(success: false, exitCode: 1, cancelled: false,
                                        logURL: root.appendingPathComponent("first.log")),
                                  gameID: first.id, finalApp: root.appendingPathComponent("first.app"),
                                  tempDir: root.appendingPathComponent("temp"), adoptingCache: nil,
                                  relocatedCache: false, nextendoRequested: false, stagedCodeMods: nil,
                                  releaseCloudBuild: nil)
        require(porting.buildError != nil && porting.buildWizardStep == 2, "the draft stays on Review")
        let rows = AddGameView(viewModel: vm, router: AppRouter()).rows(for: 2)
        require(!rows.contains { $0.id == "buildError" }, "another game's error is not shown on this review")

        // Its cloud preparation fails: the same rule, although no build runs.
        porting.checkingCloudBuild = (first.id, CloudWorkScope(title: first.titleId!, urls: []))
        porting.presentBuildError(NXLibraryError.missingSources)
        porting.checkingCloudBuild = nil
        vm.settingsNotice = nil
        require(!AddGameView(viewModel: vm, router: AppRouter()).rows(for: 2).contains { $0.id == "buildError" },
                "another game's cloud error is not shown on this review")
    }

    /// A process that stands for the engine, so that a cancellation has something to stop.
    @MainActor static func startFakeEngine(_ vm: AppViewModel, _ root: URL) -> BuildService {
        let service = BuildService()
        service.start(command: .init(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: ["30"],
                                     environment: [:], workingDirectory: root),
                      logURL: root.appendingPathComponent("fake.log"), tempApp: root.appendingPathComponent("temp.app"),
                      finalApp: root.appendingPathComponent("final.app"), eventHandler: { _ in }, completion: { _ in })
        vm.porting.buildService = service
        return service
    }

    @MainActor static func cancellingAsks() async throws {
        let (vm, _, root) = try makeModel()
        await settle()
        let first = try startFirstBuild(vm, root)
        let porting = vm.porting
        let service = startFakeEngine(vm, root)
        await settle()
        require(service.isRunning, "the fake engine runs")

        porting.askToCancelBuild()
        let notice = vm.settingsNotice
        require(notice?.title == "Cancel the build of Lunar Observatory?", "the question names the game")
        require(notice?.answers.map(\.title) == ["Continue", "Cancel build"], "Continue, then Cancel build")
        require(vm.settingsNoticeAnswer == .back, "Continue is preselected")
        // Return and A run the preselected answer.
        notice?.runAnswer(vm.settingsNoticeAnswer)
        vm.settingsNotice = nil
        require(service.isRunning && !porting.isCancellingBuild, "Return on Continue keeps the build")

        porting.isInstallingBuild = true
        porting.askToCancelBuild()
        require(vm.settingsNotice == nil, "an installation cannot be cancelled")
        porting.isInstallingBuild = false

        porting.askToCancelBuild()
        let confirmed = vm.settingsNotice
        vm.settingsNotice = nil
        confirmed?.runAnswer(.retry)
        require(porting.isCancellingBuild, "Cancel build cancels")
        await settle(1)
        require(!service.isRunning, "the engine process stops")

        porting.isCancellingBuild = false
        porting.askToCancelBuild()
        require(vm.settingsNotice != nil, "a second question")
        await porting.finishBuild(.init(success: false, exitCode: 1, cancelled: false,
                                        logURL: root.appendingPathComponent("fake.log")),
                                  gameID: first.id, finalApp: root.appendingPathComponent("first.app"),
                                  tempDir: root.appendingPathComponent("temp"), adoptingCache: nil,
                                  relocatedCache: false, nextendoRequested: false, stagedCodeMods: nil,
                                  releaseCloudBuild: nil)
        require(vm.settingsNotice == nil, "the question goes away when the build ends on its own")
    }

    @MainActor static func quittingAsks() async throws {
        let (vm, _, root) = try makeModel()
        await settle()
        let first = try startFirstBuild(vm, root)
        let porting = vm.porting
        let service = startFakeEngine(vm, root)
        let recorder = QuitRecorder()
        NSApplication.shared.delegate = recorder
        let window = HiddenShell(contentRect: .init(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled],
                                 backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let observer = StartupWindowObserver(fullscreen: false, onSettled: {})
        window.contentView?.addSubview(observer)
        AppDelegate.cloudLibrary = vm.cloudLibrary
        AppDelegate.activityOwner = vm
        // As `AppShellState` wires it.
        AppDelegate.showCloudQuit = { [weak vm] in vm?.porting.askToQuit() }
        require(AppDelegate.shellWindow === window, "the shell window is guarded")

        NSApplication.shared.terminate(nil)
        require(recorder.replies == [.terminateCancel] && vm.cloudQuitRequested, "Quit asks during a build")
        let copy = porting.quitDialogCopy(cloudWorking: false, movingLibrary: false)
        require(copy.title == "A game is being built", copy.title)
        require(copy.message == "Quitting stops the build of Lunar Observatory. You will have to start it again. "
                + "Game files and any installed app stay.", copy.message)
        require(porting.quitDialogCopy(cloudWorking: true, movingLibrary: false).message
            .hasSuffix(" The cloud transfer also stops."), "a transfer is named too")
        require(service.isRunning, "asking stops nothing")
        vm.cloudQuitRequested = false

        require(window.delegate?.windowShouldClose?(window) == false, "closing the last window does not close it")
        require(recorder.replies.count == 2 && vm.cloudQuitRequested, "closing the last window asks")
        require(service.isRunning, "closing stops nothing")

        // The build ends while the question is open: it closes, and the app does not quit.
        await porting.finishBuild(.init(success: false, exitCode: 1, cancelled: false,
                                        logURL: root.appendingPathComponent("fake.log")),
                                  gameID: first.id, finalApp: root.appendingPathComponent("first.app"),
                                  tempDir: root.appendingPathComponent("temp"), adoptingCache: nil,
                                  relocatedCache: false, nextendoRequested: false, stagedCodeMods: nil,
                                  releaseCloudBuild: nil)
        require(!vm.cloudQuitRequested && !vm.cloudLibrary.isQuitting && recorder.replies.count == 2,
                "the question closes and nothing quits")
        require(window.delegate?.windowShouldClose?(window) != false, "without a build the window closes")
        _ = service.cancel()
    }
}
'''

def check_every_cancel_asks():
    """Add game's Cancel row and Activity's X (key, pad and pointer) both go through the question."""
    app = ROOT / "apps/mac/OortMac"
    direct = [path.name for path in app.rglob("*.swift") if "porting.cancelBuild()" in path.read_text()]
    assert not direct, f"a screen cancels a build without asking: {direct}"
    for screen in ("Views/AddGame/AddGameStepThreeView.swift", "Views/Shell/AppShellView+Input.swift"):
        assert "porting.askToCancelBuild()" in (app / screen).read_text(), screen


if __name__ == "__main__":
    check_every_cancel_asks()
    captures = os.environ.get("OORT_HELD_BUILD_CAPTURES")
    run_host(HOST + FIXTURE, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name(),
             capture=Path(captures) if captures else None, arguments=("--held", "--capture") if captures else ())
