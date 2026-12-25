#!/usr/bin/env python3
"""Render and exercise the real personal-update flow, using two profiles and local-only storage. On the shared Debug app, with the pinned local rclone (OORT_PROBE_RCLONE)."""
from audit_probe_host import run_host
from run_cloud_screens import capture_destination
from screen_host import ICON, header, package_name, rclone, render

SCENARIO = r'''
        let fm = FileManager.default
        // ImageRenderer runs onAppear and tasks: no cloud read from the panel, no reveal of the header.
        CloudLibraryPanel.oortProbeSkipsRead = true
        SpotlightGameInfoView.oortProbeAtRest = true
        // The cloud library the player chose, saved as the app saves it.
        AppData.preferences.set("fixture:Games", forKey: CloudLibraryPreference.storageKey)
        AppData.preferences.set(true, forKey: CloudLibraryPreference.enabledKey)
        let remote = data.appendingPathComponent("personal-storage")
        try fm.createDirectory(at: remote, withIntermediateDirectories: true)
        let config = data.appendingPathComponent("empty-rclone.conf")
        try Data().write(to: config)
        let title = "FEDCBA9876543210", bundleID = "local.oort.personal-update-fixture"
        guard let rclone = RcloneStorageBackend.findExecutable(
            preferred: ProcessInfo.processInfo.environment["OORT_PROBE_RCLONE"].map {
                $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent($0)
            }) else {
            throw CocoaError(.fileNoSuchFile, userInfo: [NSDebugDescriptionErrorKey: "rclone fixture tool is not available"])
        }
        let offline = OSAllocatedUnfairLock(initialState: false)
        let backend = RcloneStorageBackend(remote: ":local:", root: remote.path, executable: rclone, config: config) { tool, args, _ in
            // No named remote, OAuth, reference commands or writes outside the fixture.
            let remotes = args.filter { $0.contains(":") && !$0.hasPrefix("--") }
            func canonical(_ path: String) -> String {
                let resolved = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
                // Foundation may retain or strip /private while resolving different children of /tmp.
                return resolved.hasPrefix("/private/tmp/") ? String(resolved.dropFirst("/private".count)) : resolved
            }
            precondition(!remotes.isEmpty && remotes.allSatisfy {
                let bundle = ":local,links=true:", personal = ":local:"
                let prefix = $0.hasPrefix(bundle) ? bundle : personal
                guard $0.hasPrefix(prefix + "/") else { return false }
                let root = canonical((prefix == bundle ? data : remote).path)
                let path = canonical(String($0.dropFirst(prefix.count)))
                return path == root || path.hasPrefix(root + "/")
            }, "Probe rejected fixture command \(args.first ?? "?"): \(remotes)")
            if args.first == "copy", offline.withLock({ $0 }) {
                return .init(status: 1, stdout: "", stderr: "connection reset")
            }
            var localArgs = args
            if let password = localArgs.firstIndex(of: "--password-command") {
                localArgs.removeSubrange(password...password + 1)
            }
            return try await SystemCommandRunner().runCancellable(tool, localArgs, environment: [:])
        }
        let scope = CloudDriveScope(remote: "fixture", account: "account-fixture",
                                    library: .init(path: "Games", id: "folder-fixture"))
        let fr = AppLocale(language: .french, region: "FR")
        L10n.setContext(fr)

        func require(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
            guard try value() else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: message])
            }
        }
        func until(_ predicate: () -> Bool) async throws {
            for _ in 0..<1000 {
                if predicate() { return }
                try await Task.sleep(for: .milliseconds(20))
            }
            try require(false, "Timed out waiting for the cloud transfer")
        }
        func version(_ app: URL) throws -> String? {
            let data = try Data(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
            return (try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])?["CFBundleShortVersionString"]
        }
        func sign(_ app: URL, version: String) throws {
            let metadata = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "Fixture", "CFBundleName": "Observatoire lunaire",
                            "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version, "DMTitleID": title]
            try PropertyListSerialization.data(fromPropertyList: metadata, format: .xml, options: 0)
                .write(to: app.appendingPathComponent("Contents/Info.plist"))
            let sign = Process()
            sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
            sign.arguments = ["--force", "--sign", "-", app.path]
            try sign.run()
            sign.waitUntilExit()
            try require(sign.terminationStatus == 0, "Could not sign the synthetic bundle")
        }
        func profile(_ name: String, installed: Bool) throws -> (AppViewModel, URL) {
            let root = data.appendingPathComponent(name)
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let app = root.appendingPathComponent("Observatoire lunaire.app", isDirectory: true)
            if installed {
                try fm.createDirectory(at: app.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
                try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: app.appendingPathComponent("Contents/MacOS/Fixture"))
                try sign(app, version: "1.0")
            }
            var game = PortedGame(name: "Observatoire lunaire", url: app, platform: .macApp, sizeBytes: 0,
                                  modificationDate: .now, bundleId: bundleID, titleId: title)
            game.status = installed ? .builtSourcesMissing : .appMissing
            let repository = CatalogRepository(store: .init(directory: root))
            let catalog = try repository.mergeNXNative(scanned: [game], enableSource: true)
            let vm = AppViewModel(settingsStore: .init(fileURL: root.appendingPathComponent("settings.json")),
                                  catalog: catalog, repository: repository)
            // What the copied app's patches imposed: the chosen library, the Drive tool still to choose.
            precondition(vm.cloudLibrary.preference.storage == "fixture:Games" && vm.cloudLibrary.needsDriveToolChoice)
            try vm.cloudLibrary.oortProbeInstallPersonal(backend, scope: scope, profile: root)
            return (vm, app)
        }
        func finish(_ vm: AppViewModel) async throws {
            let model = vm.cloudLibrary
            try require(model.active != nil, "Expected a transfer: \(model.states.values.first?.issue?.message ?? "no reason")")
            await model.active?.task.value
            await model.queueStore.flush()
        }
        func snapshot(_ vm: AppViewModel) async -> PortedGame {
            let game = vm.libraryGames.first!
            await vm.refreshCloudLibrary(game)
            return game
        }

        let (publisher, publishedApp) = try profile("publisher", installed: true)
        publisher.restoreCloudQueue()
        try await until { publisher.cloudLibrary.hasRestoredQueue }
        publisher.performCloudLibrary(.upload(.app), for: await snapshot(publisher))
        try await finish(publisher)
        let firstReceipt = publisher.cloudLibrary.personalAppReceipts.receipt(titleID: title, scope: scope)
        try require(firstReceipt != nil, "No witness after personal publication")

        let (receiver, app) = try profile("receiver", installed: false)
        let model = receiver.cloudLibrary
        try require(model.personalAppReceipts.receipt(titleID: title, scope: scope) == nil, "Profiles are sharing a witness")
        receiver.restoreCloudQueue()
        try await until { model.hasRestoredQueue }
        receiver.performCloudLibrary(.restore(.app), for: await snapshot(receiver))
        try await finish(receiver)
        try require(try version(app) == "1.0", model.states.values.first?.issue?.message ?? "Version A was not restored")
        let restoredReceipt = model.personalAppReceipts.receipt(titleID: title, scope: scope)
        try require(restoredReceipt?.inventorySHA256 == firstReceipt?.inventorySHA256, "No witness for the restored app")
        let save = try receiver.defaultSaveLocation(for: receiver.libraryGames.first!).directory(.account)
        try fm.createDirectory(at: save, withIntermediateDirectories: true)
        let sentinel = save.appendingPathComponent("sentinel")
        let originalSave = Data("synthetic save".utf8)
        try originalSave.write(to: sentinel)

        try await Task.sleep(for: .seconds(1.1)) // Publications have whole-second display dates.
        try sign(publishedApp, version: "2.0")
        publisher.performCloudLibrary(.upload(.app), for: await snapshot(publisher))
        try await finish(publisher)
        let game = await snapshot(receiver)
        guard case .update(let offer) = model.states[game.id]?.personalAppComparison else {
            throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: "No offer for a verified A → B"])
        }
        try require(offer.downloadBytes > 0, "Expected a priced offer")
        let panel = CloudLibraryPanel(viewModel: receiver, model: model, game: game)
        let header = SpotlightGameInfoView(game: game, logo: nil,
            presentation: .init(game: game, metadata: nil, totalPlaytime: 0, lastPlayed: nil),
            isRunning: false, focusedPill: 0, onPill: { _ in }, onHoverPill: { _ in },
            cloud: model, showsCloudPill: true)
        let s07 = output.appendingPathComponent("s07"), s08 = output.appendingPathComponent("s08")
        for path in [s07, s08] { try fm.createDirectory(at: path, withIntermediateDirectories: true) }
        let sizes = [(CGSize(width: 1440, height: 800), "wide"), (CGSize(width: 1100, height: 700), "narrow")]
        model.update(game.id) { $0.personalAppComparison = nil; $0.completedItem = nil }
        for (size, width) in sizes {
            try render("before-\(width)", s07, header.environment(\.nxAppLocale, fr), size: size)
            try render("before-\(width)", s08, panel.environment(\.nxAppLocale, fr), size: size)
        }
        model.update(game.id) { $0.personalAppComparison = .update(offer) }
        for (size, width) in sizes {
            try render("available-\(width)", s07, header.environment(\.nxAppLocale, fr), size: size)
            try render("available-\(width)", s08, panel.environment(\.nxAppLocale, fr), size: size)
        }

        receiver.performCloudLibrary(.restore(.app), for: game)
        try await finish(receiver)
        try require(try version(app) == "1.0" && model.states[game.id]?.previousApp == nil,
                    "Generic restore must not replace the local app")
        _ = await snapshot(receiver)

        func approve(cancel: Bool = false, capture: Bool = false) throws {
            receiver.reviewPersonalAppUpdate(for: game)
            guard let notice = receiver.settingsNotice else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: "Expected an update confirmation"])
            }
            try require(notice.choices == ["Cancel", "Update app"] && receiver.settingsNoticeFocus == notice.cancelIndex,
                        "Cancel must be the default")
            if capture {
                for (size, width) in sizes {
                    try renderNotice("confirm-\(width)", s08, notice, width: size.width)
                }
            }
            receiver.settingsNotice = nil
            notice.runAnswer(cancel ? .back : .retry)
        }
        try approve(cancel: true, capture: true)
        try require(try model.active == nil && version(app) == "1.0", "Cancel started a replacement")

        offline.withLock { $0 = true }
        try approve()
        try await finish(receiver)
        try require(try version(app) == "1.0" && model.queue.isEmpty && model.queuePause == nil,
                    "A failed personal update must not be replayed")
        offline.withLock { $0 = false }
        _ = await snapshot(receiver)

        func startWhileRunning() async throws {
            RunningGameMonitor.oortProbeRunning.withLock { $0 = bundleID }
            try approve()
            try require(model.active?.request.entry.storage == nil && model.active?.request.sourceReference == nil,
                        "Approval must remain personal and must not survive a restart")
            try await until { model.states[game.id]?.progress?.phase == .readyToInstall }
            try require(try version(app) == "1.0" && model.states[game.id]?.previousApp == nil,
                        "An app was replaced while the game was running")
        }
        func closeFixtureGame() {
            RunningGameMonitor.oortProbeRunning.withLock { $0 = nil }
            model.appInstallWake?.yield(())
        }
        try await startWhileRunning()
        let parked = app.deletingLastPathComponent().appendingPathComponent("Parked.app")
        try fm.moveItem(at: app, to: parked)
        try fm.copyItem(at: parked, to: app)
        let edit = app.appendingPathComponent("Contents/local-change")
        let localChange = Data("keep this local edit".utf8)
        try localChange.write(to: edit)
        closeFixtureGame()
        try await finish(receiver)
        try require(try version(app) == "1.0" && Data(contentsOf: edit) == localChange, "The changed local app was lost")
        _ = await snapshot(receiver)
        try require(model.states[game.id]?.personalAppComparison == .different, "Modified app still offers replacement")
        try require(model.states[game.id]?.issue?.message ==
                    L10n.text("The update could not be verified again. The installed app was kept.", context: fr),
                    "The stale-confirmation message must explain why the current app was kept")
        for (size, width) in sizes {
            try render("different-\(width)", s08, panel.environment(\.nxAppLocale, fr), size: size)
        }
        try fm.removeItem(at: app) // Only the test copy; the original fixture was parked.
        try fm.moveItem(at: parked, to: app)
        _ = await snapshot(receiver)

        try await startWhileRunning()
        for (size, width) in sizes {
            try render("waiting-\(width)", s08, panel.environment(\.nxAppLocale, fr), size: size)
        }
        closeFixtureGame()
        try await finish(receiver)
        let backup = model.states[game.id]?.previousApp
        try require(try version(app) == "2.0" && backup.flatMap { try version($0) } == "1.0",
                    model.states[game.id]?.issue?.message ?? "Expected B installed and A recoverable")
        try require(try Data(contentsOf: sentinel) == originalSave && fm.contentsOfDirectory(atPath: save.path) == ["sentinel"],
                    "The save sentinel was modified")
        let ready = await snapshot(receiver)
        try require(ready.isPlayableLocally && model.states[game.id]?.personalAppComparison == .current,
                    "The restored app must remain playable and match the personal cloud")
        for (size, width) in sizes {
            try render("kept-\(width)", s08, panel.environment(\.nxAppLocale, fr), size: size)
        }

        // Oort NX closes and opens again on the same folder: the app it kept is offered at the same place.
        let folder = app.deletingLastPathComponent()
        func reopen() async throws -> CloudLibraryState? {
            let repository = CatalogRepository(store: .init(directory: folder))
            let reopened = AppViewModel(settingsStore: .init(fileURL: folder.appendingPathComponent("settings.json")),
                                        catalog: try repository.load(), repository: repository)
            try reopened.cloudLibrary.oortProbeInstallPersonal(backend, scope: scope, profile: folder)
            try require(reopened.cloudLibrary.states[game.id]?.previousApp == nil, "The new model must start without the kept app")
            let shown = await snapshot(reopened)
            let again = CloudLibraryPanel(viewModel: reopened, model: reopened.cloudLibrary, game: shown)
            for (size, width) in sizes {
                try render("reopened-\(width)", s08, again.environment(\.nxAppLocale, fr), size: size)
            }
            return reopened.cloudLibrary.states[game.id]
        }
        let state = try await reopen(), found = state?.previousApp
        try require(found.flatMap { try version($0) } == "1.0"
                    && found?.resolvingSymlinksInPath().path == backup?.resolvingSymlinksInPath().path,
                    "The kept app is lost once Oort NX closes: \(found?.path ?? "none")")
        try require(state?.previousAppBytes == backup.map { DirectorySize.bytes(at: $0) } && state?.previousAppBytes != 0,
                    "The kept app has no size: \(String(describing: state?.previousAppBytes))")
        print("Personal A → B: consent, refusal, failure, changed copy, wait, recovery, reopening and unchanged save verified.")
    }
'''


def main():
    output = capture_destination("personal-update-captures-")
    output.mkdir(parents=True, exist_ok=True)
    renderer = render("    @MainActor static func renderNotice")
    renderer = renderer.replace("/* NOTICE_LAYOUT */", "cancelIndex: notice.cancelIndex,")
    renderer = renderer.replace("SeleneCanvas(size: .init(width: 1920, height: 1080))", "SeleneCanvas(size: .init(size))")
    renderer = renderer.replace("Color(red: 0.09, green: 0.13, blue: 0.20)", "SeleneTheme.baseGradient")
    resources, environment = rclone()
    run_host(header().replace("import SwiftUI", "import SwiftUI\nimport os") + SCENARIO + renderer, save_model=True,
             capture=output, resources=(ICON, *resources), environment=environment, package_name=package_name())


if __name__ == "__main__":
    main()
