#!/usr/bin/env python3
"""Exercise pause, and cancel then quit on an exFAT disk image, through the real view model; render the French Selene rows.
On the shared Debug app, with the pinned local rclone (OORT_PROBE_RCLONE)."""
import subprocess
import tempfile
from pathlib import Path

from audit_probe_host import run_host
from run_cloud_screens import capture_destination
from screen_host import ICON, header, package_name, rclone, render

SCENARIO = r'''
        let fm = FileManager.default
        ActivityCenterView.oortProbeRendersFlat = true
        // The cloud library the player chose, saved as the app saves it.
        AppData.preferences.set("fixture:Games", forKey: CloudLibraryPreference.storageKey)
        AppData.preferences.set(true, forKey: CloudLibraryPreference.enabledKey)
        let remote = data.appendingPathComponent("remote")
        let destination = data.appendingPathComponent("destination")
        for dir in [remote, destination] { try fm.createDirectory(at: dir, withIntermediateDirectories: true) }
        let repository = CatalogRepository(store: .init(directory: data))
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        let ids = ["A000000000000001", "A000000000000002"]
        let games = zip(ids, ["Observatoire lunaire", "Jardin orbital"]).map { title, name in
            var game = PortedGame(name: name, url: destination.appendingPathComponent("\(title).app"),
                                  platform: .macApp, sizeBytes: 0, modificationDate: .now,
                                  bundleId: "local.arcane.pause.\(title)", titleId: title)
            game.status = .appMissing
            return game
        }
        _ = try repository.mergeNXNative(scanned: games, enableSource: true)
        let rclone = try require(RcloneStorageBackend.findExecutable(
            preferred: ProcessInfo.processInfo.environment["OORT_PROBE_RCLONE"].map {
                $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent($0)
            }),
            "Local rclone fixture unavailable")
        let config = data.appendingPathComponent("rclone.conf")
        try Data().write(to: config)
        let scope = CloudDriveScope(remote: "fixture", account: "account-a", library: .init(path: "Games", id: "folder-a"))
        let transport = OSAllocatedUnfairLock(initialState: (hold: false, offline: false, copies: 0))
        let backend = RcloneStorageBackend(remote: ":local:", root: remote.path, executable: rclone, config: config) {
            tool, args, _ in
            func canonical(_ path: String) -> String {
                let path = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
                // macOS APIs disagree on whether temporary paths include /private.
                return path.hasPrefix("/private/tmp/") || path.hasPrefix("/private/var/")
                    ? String(path.dropFirst("/private".count)) : path
            }
            let remotes = args.filter { $0.contains(":") && !$0.hasPrefix("--") }
            precondition(!remotes.isEmpty && remotes.allSatisfy {
                let prefix = $0.hasPrefix(":local,links=true:") ? ":local,links=true:" : ":local:"
                guard $0.hasPrefix(prefix + "/") else { return false }
                let path = canonical(String($0.dropFirst(prefix.count)))
                return [data.path, ProcessInfo.processInfo.environment["OORT_PROBE_DISK"]!].contains { path.hasPrefix(canonical($0) + "/") }
            }, "Probe refused a command outside its local fixture: \(remotes)")
            if args.first == "copy" {
                transport.withLock { $0.copies += 1 }
                while transport.withLock({ $0.hold }) { try await Task.sleep(for: .milliseconds(20)) }
                if transport.withLock({ $0.offline }) {
                    return .init(status: 1, stdout: "", stderr: "connection reset")
                }
            }
            var localArgs = args
            if let index = localArgs.firstIndex(of: "--password-command") { localArgs.removeSubrange(index...index + 1) }
            return try await SystemCommandRunner().runCancellable(tool, localArgs, environment: [:])
        }
        for game in games {
            let app = data.appendingPathComponent("fixture-\(game.titleId!).app")
            let exec = app.appendingPathComponent("Contents/MacOS/Fixture")
            try fm.createDirectory(at: exec.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: exec)
            let plist = ["CFBundleIdentifier": game.bundleId!, "CFBundleExecutable": "Fixture",
                         "CFBundlePackageType": "APPL", "DMTitleID": game.titleId!]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: app.appendingPathComponent("Contents/Info.plist"))
            let sign = Process()
            sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            sign.arguments = ["--force", "--sign", "-", app.path]
            try sign.run()
            sign.waitUntilExit()
            precondition(sign.terminationStatus == 0)
            _ = try await CloudGameArchive(backend: backend).upload(
                .init(titleID: game.titleId!, locations: [.app: app]), kinds: [.app], progress: nil)
        }
        func reopen() async throws -> AppViewModel {
            let catalog = try repository.load()
            let vm = AppViewModel(settingsStore: settings, catalog: catalog, repository: repository)
            vm.applyCatalog(catalog)
            // What the copied app's patches imposed: the chosen library, the Drive tool still to choose.
            precondition(vm.cloudLibrary.preference.storage == "fixture:Games" && vm.cloudLibrary.needsDriveToolChoice)
            try vm.cloudLibrary.oortProbeInstallScope(backend, scope: scope)
            await vm.restoreActivity()
            vm.restoreCloudQueue()
            try await until("Restoring the queue") { vm.cloudLibrary.hasRestoredQueue && !vm.cloudLibrary.isRestoringQueue }
            return vm
        }
        let fr = AppLocale(language: .french, region: "FR")
        L10n.setContext(fr)
        func activity(_ name: String, _ vm: AppViewModel, _ row: ActivityCenterFocus.Row, command: String?) throws {
            var focus = ActivityCenterFocus()
            focus.selected = row
            let view = ActivityCenterView(viewModel: vm, porting: vm.porting, cloudLibrary: vm.cloudLibrary, focus: focus,
                onFocus: { _ in }, onOpen: { vm.activateCloudActivityRow($0) }, onCancel: { _ in }, onBack: {}, onOutside: {})
            precondition(view.oortProbeConfirmCommand(row) == command)
            try render(name, output, view.environment(\.nxAppLocale, fr), size: .init(width: 1440, height: 820))
        }
        var vm = try await reopen()
        var model = vm.cloudLibrary
        let ordered = vm.libraryGames.sorted { $0.titleId! < $1.titleId! }
        let a = ordered[0], b = ordered[1]
        let initialCopies = transport.withLock { $0.hold = true; return $0.copies }
        vm.performCloudLibrary(.restore(.app), for: a)
        vm.performCloudLibrary(.restore(.app), for: b)
        let head = try require(model.active?.request.token, "A was not started")
        let next = try require(model.queue.first?.token, "B was not queued")
        try await until("A downloading", diagnostic: {
            "active=\(String(describing: model.active?.request.name)) phase=\(String(describing: model.states[a.id]?.progress?.phase)) copies=\(transport.withLock { $0.copies }) issue=\(String(describing: model.states[a.id]?.issue)) results=\(vm.activityResults.entries.map(\.outcome))"
        }) { model.canPause(head) && transport.withLock { $0.copies > initialCopies } }
        let livePanel = CloudLibraryPanel(viewModel: vm, model: model, game: a)
        precondition(livePanel.oortProbePrimaryCommand() == "Pause", livePanel.oortProbeDiagnostic())
        try activity("activite-telechargement-fr", vm, .cloud(head), command: "Pause")
        try render("fiche-telechargement-fr", output, livePanel.environment(\.nxAppLocale, fr),
                   size: .init(width: 1440, height: 920))
        livePanel.oortProbeConfirm()
        try await until("A paused") { model.active == nil && model.queue.first?.isUserPaused == true }
        let firstSnapshot = transport.withLock { $0.copies }
        let saved = model.queue.first!.entry
        precondition(saved.approvedDestination == [a.url.resolvingSymlinksInPath().standardizedFileURL.path] &&
                     model.queue.map(\.token) == [head, next])
        precondition(!vm.activityResults.entries.contains { $0.id == head }, "Pause is not cancellation")
        await model.stopForQuit()?.value

        vm = try await reopen()
        model = vm.cloudLibrary
        transport.withLock { $0.hold = false }
        precondition(model.active == nil && model.queue.map(\.token) == [head, next])
        vm.retryCloudCheck()
        precondition(model.active == nil && model.queue.first?.entry == saved &&
                     transport.withLock { $0.copies } == firstSnapshot,
                     "A restored network must not resume a user-paused download")
        let pausedPanel = CloudLibraryPanel(viewModel: vm, model: model, game: a)
        precondition(pausedPanel.oortProbePrimaryCommand() == "Resume", pausedPanel.oortProbeDiagnostic())
        try render("fiche-en-pause-fr", output, pausedPanel.environment(\.nxAppLocale, fr),
                   size: .init(width: 1440, height: 920))
        try activity("activite-en-pause-fr", vm, .queuedCloud(head), command: "Resume")
        let tileState = try require(model.states[a.id], "No paused tile state")
        precondition(tileState.coverLook(.toDownload) == .toDownload)
        try render("tuile-en-pause-fr", output,
            CollectionCoverRow(games: [.init(nxnative: a)], selectedID: a.id,
                artwork: ArtworkStore(), boxArt: vm.boxArt, boxArtIndexVersion: 0, officialName: { _ in nil },
                needsMetadata: { _ in }, tileLook: { _ in .toDownload }, cloud: model, showsCloudBadges: true,
                onSelect: { _ in }, onActivate: { _ in })
            .environment(\.nxAppLocale, fr), size: .init(width: 1440, height: 810),
            crop: CGRect(x: 24, y: 242, width: 212, height: 326))

        let unapproved = RcloneStorageBackend(remote: ":local:", root: remote.path,
            executable: URL(fileURLWithPath: "/usr/bin/true")) { _, _, _ in preconditionFailure("Used unapproved tool") }
        try model.oortProbeInstallScope(unapproved, scope: scope)
        vm.resumeCloudTransfer(head)
        precondition(vm.settingsNotice != nil && model.active == nil && model.queue.first?.entry == saved)
        vm.settingsNotice = nil
        let changedScope = CloudDriveScope(remote: "fixture", account: "account-b", library: scope.library)
        try model.oortProbeInstallScope(backend, scope: changedScope)
        vm.resumeCloudTransfer(head)
        precondition(vm.settingsNotice != nil && model.active == nil && model.queue.first?.entry == saved)
        vm.settingsNotice = nil
        try model.oortProbeInstallScope(backend, scope: scope)

        // Simulate a Finder launch without launching a game or writing any game preferences.
        RunningGameMonitor.oortProbeRunning.withLock { $0 = a.bundleId }
        vm.activateCloudActivityRow(.queuedCloud(head))
        try await until("A waiting to install") { model.states[a.id]?.progress?.phase == .readyToInstall }
        vm.pauseCloudTransfer(head)
        precondition(model.active?.request.isUserPaused == false && model.queue.map(\.token) == [next])
        try activity("activite-installation-fr", vm, .cloud(head), command: nil)
        RunningGameMonitor.oortProbeRunning.withLock { $0 = nil }
        model.appInstallWake?.yield()
        try await until("Finish A then B") { model.active == nil && model.queue.isEmpty }
        precondition(fm.fileExists(atPath: a.url.path) && fm.fileExists(atPath: b.url.path))
        precondition(vm.activityResults.entries.filter { $0.id == head || $0.id == next }.map(\.id) == [next, head])
        precondition(vm.activityResults.entries.filter { $0.id == head || $0.id == next }.allSatisfy { $0.outcome == .succeeded })

        try fm.removeItem(at: a.url)
        try fm.removeItem(at: b.url)
        let changed = destination.appendingPathComponent("changed.app")
        _ = try repository.updateNXNative(id: a.id) { $0.url = changed; $0.status = .appMissing }
        // Recreate the paused request from before A completed.
        vm.clearActivity(head)
        await vm.activityStore.flush()
        var old = saved
        old.approvedDestination = nil
        let queued = CloudTransferQueue.Entry(id: b.id, action: .restore(.app), token: UUID(),
            storage: saved.storage, driveScope: saved.driveScope, toolIdentity: saved.toolIdentity)
        model.queueStore.save([old, queued])
        await model.stopForQuit()?.value
        vm = try await reopen()
        model = vm.cloudLibrary
        vm.resumeCloudTransfer(head)
        precondition(vm.settingsNotice?.retry != nil && model.active == nil && model.queue.first?.token == head,
                     "A legacy pause must ask for the current destination before starting")
        vm.settingsNotice = nil
        model.queueStore.save([saved, queued])
        await model.stopForQuit()?.value
        vm = try await reopen()
        model = vm.cloudLibrary
        vm.resumeCloudTransfer(head)
        try await until("Reject the changed destination") { model.active == nil && vm.settingsNotice != nil }
        precondition(model.queue.first?.entry == saved && !fm.fileExists(atPath: changed.path) && !fm.fileExists(atPath: b.url.path))

        vm.settingsNotice = nil
        transport.withLock { $0.offline = true }
        vm.cancelQueuedCloudLibrary(head)
        try await until("B is interrupted by network, not user") { model.queuePause != nil }
        try await until("B returned to the queue") { model.active == nil }
        precondition(model.queue.first?.token == queued.token && model.queue.first?.isUserPaused == false)
        try activity("activite-hors-ligne-fr", vm, .queuedCloud(queued.token!), command: "Resume")
        transport.withLock { $0.offline = false }
        vm.resumeCloudTransfer(queued.token!)
        try await until("B succeeds after cancelling A") { model.active == nil && model.queue.isEmpty }
        precondition(fm.fileExists(atPath: b.url.path) && !fm.fileExists(atPath: changed.path))
        await model.stopForQuit()?.value

        // A disk without exclusive renames (exFAT), which can leave. Cancelled stays cancelled after a quit,
        // the rest resumes, and a replacement cut in the middle gives the old app back.
        let disk = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OORT_PROBE_DISK"]!)
        let device = ProcessInfo.processInfo.environment["OORT_PROBE_DISK_DEVICE"]!
        func run(_ tool: String, _ arguments: [String]) throws {
            let process = try Process.run(URL(fileURLWithPath: tool), arguments: arguments)
            process.waitUntilExit()
            precondition(process.terminationStatus == 0, "\(tool) \(arguments)")
        }
        func plug() throws { try run("/usr/sbin/diskutil", ["quiet", "mount", "nobrowse", "-mountPoint", disk.path, device]) }
        func unplug() throws { try run("/sbin/umount", [disk.path]) }
        func quit() async { // As AppDelegate.finishCloudQuit does.
            await model.stopForQuit()?.value
            await vm.restoreActivity()
            await vm.activityStore.flush()
        }
        func download(_ game: PortedGame) throws -> UUID {
            vm.performCloudLibrary(.restore(.app), for: try require(vm.libraryGames.first { $0.id == game.id }, "No game"))
            return try require(([model.active?.request] + model.queue).compactMap { $0 }.first { $0.id == game.id }?.token,
                               "Download refused: \(String(describing: model.states[game.id]?.issue))")
        }
        func outcomes(_ token: UUID) -> [ActivityHistory.Outcome] {
            vm.activityResults.entries.filter { $0.id == token }.map(\.outcome)
        }
        let folder = disk.appendingPathComponent("Games")
        let outside = folder.appendingPathComponent(a.url.lastPathComponent)
        let original = data.appendingPathComponent("fixture-\(a.titleId!).app")
        try plug()
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        try fm.removeItem(at: b.url)
        for (game, url) in [(a, outside), (b, b.url)] {
            _ = try repository.updateNXNative(id: game.id) { $0.url = url; $0.status = .appMissing }
        }
        vm = try await reopen()
        model = vm.cloudLibrary
        var copies = transport.withLock { $0.hold = true; return $0.copies }
        let cancelled = try download(a), behind = try download(b)
        try await until("Copying to the disk") { model.canPause(cancelled) && transport.withLock { $0.copies } > copies }
        let cancelledEntry = model.active!.request.entry
        vm.cancelCloudLibrary(a)
        await quit()
        try unplug()
        vm = try await reopen()
        model = vm.cloudLibrary
        precondition(model.active?.request.token == behind && model.queue.isEmpty, "A cancelled download started again")
        transport.withLock { $0.hold = false }
        try await until("The game behind it arrives") { model.active == nil && model.queue.isEmpty }
        precondition(fm.fileExists(atPath: b.url.path) && outcomes(cancelled) == [.cancelled])

        try plug()
        precondition(!fm.fileExists(atPath: outside.path))
        vm = try await reopen()
        model = vm.cloudLibrary
        copies = transport.withLock { $0.hold = true; return $0.copies }
        let wanted = try download(a)
        try await until("Copying to the disk again") { model.canPause(wanted) && transport.withLock { $0.copies } > copies }
        await quit()
        vm = try await reopen()
        model = vm.cloudLibrary
        precondition(model.active?.request.token == wanted, "A download nobody cancelled did not resume")
        transport.withLock { $0.hold = false }
        try await until("The app arrives on the disk") { model.active == nil && model.queue.isEmpty }
        func assertWhole(_ message: String) throws {
            let names = try fm.contentsOfDirectory(atPath: folder.path).filter { !$0.hasPrefix("._") }
            precondition(names == [outside.lastPathComponent] && fm.contentsEqual(atPath: original.path, andPath: outside.path),
                         "\(message): \(names) \(String(describing: model.states[a.id]?.issue))")
        }
        try assertWhole("The app is not whole on the disk")
        precondition(outcomes(wanted) == [.succeeded])

        // Power lost between the two renames, before the queue forgot the cancelled request.
        let stage = folder.appendingPathComponent(".arcane-cloud-\(UUID().uuidString)")
        let incoming = stage.appendingPathComponent(outside.lastPathComponent)
        try fm.createDirectory(at: incoming, withIntermediateDirectories: true)
        CloudPublication.oortProbeBetweenRenames.withLock { $0 = { _ in throw CancellationError() } }
        do {
            _ = try CloudPublication.publish(incoming, at: outside, replacing: true, stage: stage)
            preconditionFailure("The replacement was not cut")
        } catch is CancellationError {}
        CloudPublication.oortProbeBetweenRenames.withLock { $0 = nil }
        precondition(!fm.fileExists(atPath: outside.path))
        try fm.removeItem(at: incoming)
        model.queueStore.save([cancelledEntry])
        await quit()
        copies = transport.withLock { $0.copies }
        CloudGameArchive.recoverInterruptedReplacements(in: [folder]) // The launch does it before the scan.
        vm = try await reopen()
        model = vm.cloudLibrary
        precondition(model.active == nil && model.queue.isEmpty && transport.withLock { $0.copies } == copies)
        try assertWhole("The old app did not come back")
        await quit()
        try unplug()

        // Two games only in the cloud wait for the network while the player picks another game apps folder.
        try fm.removeItem(at: b.url)
        for game in [a, b] {
            _ = try repository.updateNXNative(id: game.id) {
                $0.url = game.url; $0.status = .appMissing; $0.cloudImportPending = true
            }
        }
        AppData.preferences.set(destination.path, forKey: AppViewModel.StorageKeys.savedLibraryFolder)
        let otherFolder = data.appendingPathComponent("other")
        try fm.createDirectory(at: otherFolder, withIntermediateDirectories: true)
        vm = try await reopen()
        model = vm.cloudLibrary
        transport.withLock { $0.offline = true }
        let waiting = try [a, b].map { game in try require(vm.libraryGames.first { $0.id == game.id }, "No cloud-only game") }
        for game in waiting { vm.performCloudLibrary(.restore(.app), for: game) }
        try await until("Both wait for the network") { model.active == nil && model.queuePause != nil && model.queue.count == 2 }
        AppData.preferences.set(otherFolder.path, forKey: AppViewModel.StorageKeys.savedLibraryFolder)
        vm.useGameAppsPath(otherFolder.path)
        transport.withLock { $0.offline = false }
        vm.resumeCloudTransfer(model.queue[0].token)
        try await until("Both leave the queue") { model.active == nil && model.queue.isEmpty && !vm.isScanningLibrary }
        CloudLibraryPanel.oortProbeSkipsRead = true // Drawing the panel would read the cloud again and hide its buttons.
        let destinationChanged = L10n.text("The download destination has changed. Review it in Cloud library.")
        for game in waiting {
            precondition(model.states[game.id]?.issue?.message == destinationChanged,
                         "Wrong reason: \(String(describing: model.states[game.id]?.issue))")
            await vm.refreshCloudLibrary(game)
            // Scans and finished transfers start readings of their own; nothing below lets one in before the press.
            try await until("The cloud readings end") {
                model.states[game.id]?.refreshing != true && model.reads.isEmpty && model.catalogCheck == nil
                    && vm.canChangeCloudLibrary(.restore(.app), for: game)
            }
            let panel = CloudLibraryPanel(viewModel: vm, model: model, game: game)
            let offered = panel.oortProbeDiagnostic()
            try render("fiche-dossier-change-\(game.titleId!)-fr", output, panel.environment(\.nxAppLocale, fr),
                       size: .init(width: 1440, height: 920))
            // The first button shown downloads to the new folder; a Retry would fail once more on the old one.
            precondition(offered.contains("Control.download("), "The panel does not offer Download: \(offered)")
            panel.oortProbeConfirm()
            try await until("The shown button settles") { model.active == nil && model.queue.isEmpty && !vm.isScanningLibrary }
            precondition(fm.fileExists(atPath: otherFolder.appendingPathComponent(game.url.lastPathComponent).path),
                         "The shown button did not download: \(String(describing: model.states[game.id]?.issue)); \(offered)")
        }
        await model.stopForQuit()?.value
        print("Pause persistence, FIFO, legacy consent, changed destination and folder, cancellation, cancel then quit on an exFAT disk, installation guard and offline checked.")
    }

    static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: message]) }
        return value
    }

    @MainActor static func until(_ message: String, diagnostic: () -> String = { "" }, _ condition: () -> Bool) async throws {
        for _ in 0..<1_000 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: message + " " + diagnostic()])
    }
'''


def main():
    output = capture_destination("cloud-pause-captures-")
    output.mkdir(parents=True, exist_ok=True)
    renderer = render().replace("SeleneCanvas(size: .init(width: 1920, height: 1080))", "SeleneCanvas(size: .init(size))")
    renderer = renderer.replace("height: 1000)) throws", "height: 1000), crop: CGRect? = nil) throws")
    renderer = renderer.replace("guard let image = renderer.cgImage,", "guard let frame = renderer.cgImage,\n"
                                "              let image = crop.map({ frame.cropping(to: $0) }) ?? frame,")
    resources, environment = rclone()
    with tempfile.TemporaryDirectory(prefix="cloud-pause-disk-") as folder:
        image, disk = Path(folder).resolve() / "disk.dmg", Path(folder).resolve() / "disk"
        disk.mkdir(0o555)  # Without the disk, nobody can write in its place.
        subprocess.run(["/usr/bin/hdiutil", "create", "-quiet", "-size", "64m", "-fs", "ExFAT", "-layout", "NONE",
                        "-volname", "OortPause", str(image)], check=True)
        device = subprocess.check_output(["/usr/bin/hdiutil", "attach", "-nomount", str(image)], text=True).split()[0]
        try:
            run_host(header().replace("import SwiftUI", "import SwiftUI\nimport os") + SCENARIO + renderer, save_model=True,
                     capture=output, resources=(ICON, *resources), package_name=package_name(),
                     environment={**environment, "OORT_PROBE_DISK": str(disk), "OORT_PROBE_DISK_DEVICE": device})
        finally:
            subprocess.run(["/usr/bin/hdiutil", "detach", "-quiet", "-force", device], check=True)


if __name__ == "__main__":
    main()
