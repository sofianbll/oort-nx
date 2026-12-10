#!/usr/bin/env python3
"""Check pause snapshots, unchanged Activity rows and queue wake-up on the shared Debug app."""
from audit_probe_host import run_host
from run_cloud_screens import capture_destination
from screen_host import ICON, header, package_name, rclone, render

SCENARIO = r'''
        let store = CloudTransferQueue()
        let scope = CloudDriveScope(remote: "fixture", account: "fixture-account",
            library: .init(path: "Games", id: "fixture-games"))
        let head = CloudTransferQueue.Entry(id: UUID(), action: .restore(.app), token: UUID(),
            storage: "fixture:Games", driveScope: scope, toolIdentity: "fixture-tool")
        let next = CloudTransferQueue.Entry(id: UUID(), action: .downloadSources, token: UUID(),
            storage: "fixture:Files", driveScope: scope, toolIdentity: "fixture-tool")
        let paused = ProcessInfo.processInfo.environment["OORT_QUEUE_PAUSED"] == "1"
        var saved = head
        saved.isUserPaused = paused
        let wireEntry = try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as! [String: Any]
        // An unpaused entry must retain the pre-pause shape.
        precondition(paused ? wireEntry["userPaused"] as? Bool == true : wireEntry["userPaused"] == nil)
        store.save([saved, next])
        await store.flush()
        let reopened = await CloudTransferQueue().load()
        let entries = CloudTransferQueue.restoring(reopened, gameIDs: [head.id, next.id])
        precondition(entries == [saved, next])
        precondition(entries[0].token == head.token && entries[0].driveScope == scope)
        precondition(entries[0].permitsTool("fixture-tool") && !entries[0].permitsTool("replaced-tool"))
        var resumed = entries[0]
        precondition(resumed.isUserPaused == paused && !entries[1].isUserPaused)
        resumed.isUserPaused = false
        precondition(resumed == head)

        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        let vm = AppViewModel(settingsStore: settings, catalog: .init(), repository: .init(store: .init(directory: data)))
        // What the copied app's patches used to impose: a fresh profile, guided setup, no cloud library.
        precondition(vm.firstRunSetup.page.isGuided)
        precondition(vm.cloudLibrary.preference.remote == nil && !vm.cloudLibrary.preference.enabled)
        let fr = AppLocale(language: .french, region: "FR")
        L10n.setContext(fr)
        for (entry, name) in zip(entries, ["Observatoire lunaire", "Jardin orbital"]) {
            vm.cloudLibrary.queue.append(.init(token: entry.token!, id: entry.id, name: name, action: entry.action,
                storage: entry.storage, scope: .init(title: "", urls: []), importDestination: nil,
                sourceFiles: nil, onSuccess: nil, driveScope: entry.driveScope, toolIdentity: entry.toolIdentity))
            vm.cloudLibrary.update(entry.id) { $0.action = entry.action; $0.queued = true }
        }
        var focus = ActivityCenterFocus()
        focus.selected = .queuedCloud(head.token!)
        let activity = ActivityCenterView(viewModel: vm, porting: vm.porting, cloudLibrary: vm.cloudLibrary,
            focus: focus, onFocus: { _ in }, onOpen: { _ in }, onCancel: { _ in },
            onBack: {}, onOutside: {}).environment(\.nxAppLocale, fr)
        try render("activite-large-fr", output, activity, size: .init(width: 1440, height: 800))
        try render("activite-etroite-fr", output, activity, size: .init(width: 960, height: 600))
        if !paused { try await checkQueueAfterCacheCleanup(in: data.appendingPathComponent("queue-wake")) }
    }

    // Without a wake at cleanup completion, the next upload stays queued until another player action.
    @MainActor static func checkQueueAfterCacheCleanup(in root: URL) async throws {
        let fm = FileManager.default
        let remote = root.appendingPathComponent("remote")
        try fm.createDirectory(at: remote, withIntermediateDirectories: true)
        let titles = ["A000000000000001", "A000000000000002", "A000000000000003"]
        var games = zip(titles, ["Lunar Observatory", "Orbital Garden", "Cloud Harbor"]).map { title, name in
            PortedGame(name: name, url: root.appendingPathComponent("\(title).app"), platform: .macApp,
                       sizeBytes: 0, modificationDate: Date(timeIntervalSince1970: 0),
                       bundleId: "local.arcane.queue.\(title)", titleId: title)
        }
        for game in games.prefix(2) {
            let executable = game.url.appendingPathComponent("Contents/MacOS/Fixture")
            try fm.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: executable)
            let info = ["CFBundleIdentifier": game.bundleId!, "CFBundleExecutable": "Fixture",
                        "CFBundlePackageType": "APPL", "DMTitleID": game.titleId!]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
                .write(to: game.url.appendingPathComponent("Contents/Info.plist"))
            let sign = try await SystemCommandRunner().runCancellable(URL(fileURLWithPath: "/usr/bin/codesign"),
                ["--force", "--sign", "-", game.url.path], environment: [:])
            precondition(sign.status == 0, sign.stderr)
        }
        let workspace = root.appendingPathComponent("workspace")
        let cache = workspace.appendingPathComponent("\(titles[2])_build")
        try fm.createDirectory(at: cache, withIntermediateDirectories: true)
        try Data("cache".utf8).write(to: cache.appendingPathComponent("fixture"))
        games[2].workspacePath = workspace.path
        games[2].buildCachePath = cache.path
        let (a, b, c) = (games[0], games[1], games[2])

        AppData.preferences.set("fixture:Games", forKey: CloudLibraryPreference.storageKey)
        AppData.preferences.set(true, forKey: CloudLibraryPreference.enabledKey)
        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        let repository = CatalogRepository(store: .init(directory: root))
        let vm = AppViewModel(settingsStore: settings, catalog: .init(games: games.map { .init(nxnative: $0) }),
                              repository: repository, registerNotifications: false)
        let rclone = RcloneStorageBackend.findExecutable(
            preferred: ProcessInfo.processInfo.environment["OORT_PROBE_RCLONE"].map {
                URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent($0)
            })
        guard let rclone else { preconditionFailure("Local rclone fixture unavailable") }
        let config = root.appendingPathComponent("rclone.conf")
        try Data().write(to: config)
        let (uploadStarts, uploadStarted) = AsyncStream<Void>.makeStream()
        let (uploadHold, releaseUpload) = AsyncStream<Void>.makeStream()
        let backend = RcloneStorageBackend(remote: ":local:", root: remote.path, executable: rclone, config: config) {
            tool, args, _ in
            if args.first == "copy", args[1] == ":local,links=true:\(a.url.path)" {
                uploadStarted.yield(())
                for await _ in uploadHold {}
            }
            var localArgs = args
            if let index = localArgs.firstIndex(of: "--password-command") { localArgs.removeSubrange(index...index + 1) }
            return try await SystemCommandRunner().runCancellable(tool, localArgs, environment: [:])
        }
        let model = vm.cloudLibrary
        let scope = CloudDriveScope(remote: "fixture", account: "account-a", library: .init(path: "Games", id: "folder-a"))
        try model.oortProbeInstallScope(backend, scope: scope)
        model.hasRestoredQueue = true
        let action = CloudLibraryAction.upload(.app)
        for game in [a, b] {
            model.update(game.id) {
                $0.copies = [.app: .init(state: .notInCloud, hasLocalCopy: true, bytes: nil, uploadedAt: nil, skippedRoots: []),
                             .cache: .init(state: .notInCloud, hasLocalCopy: false, bytes: nil, uploadedAt: nil, skippedRoots: [])]
            }
            vm.performCloudLibrary(action, for: game)
        }
        guard let sending = model.active, sending.request.id == a.id,
              let queued = model.queue.first, queued.id == b.id else {
            preconditionFailure("A must be active with B queued behind it")
        }
        Task { await sending.task.value; uploadStarted.finish() }
        var upload = uploadStarts.makeAsyncIterator()
        let started = await upload.next()
        precondition(started != nil, "A ended before reaching the fixture transport")

        let (trashCalls, trashCalled) = AsyncStream<Void>.makeStream()
        let releaseTrash = DispatchSemaphore(value: 0)
        let trashedCache = root.appendingPathComponent("trashed-cache")
        vm.storageManager = StorageManager(supportRoot: root, applicationsRoot: root, logsRoot: root, trash: { @Sendable url in
            precondition(url.path == cache.path)
            trashCalled.yield(())
            releaseTrash.wait()
            try FileManager.default.moveItem(at: url, to: trashedCache)
        })
        let cleanupWatch = vm.$isCleaningStorage.dropFirst().filter { !$0 }.sink { _ in trashCalled.finish() }
        defer { cleanupWatch.cancel() }
        vm.deleteCaches(for: c)
        precondition(vm.isCleaningStorage, "Cache cleanup did not start")
        var trash = trashCalls.makeAsyncIterator()
        let entered = await trash.next()
        precondition(entered != nil, "Cache cleanup ended without calling the fake Trash")

        releaseUpload.finish()
        await sending.task.value
        precondition(vm.activityResults.entries.contains { $0.id == sending.request.token && $0.outcome == .succeeded },
                     "A must finish successfully while the cache cleanup is held")
        precondition(model.active == nil && model.queue.first?.token == queued.token &&
                     vm.cloudChangeWait(action, for: b) == .storageCleanup)
        releaseTrash.signal()
        for await cleaning in vm.$isCleaningStorage.values where !cleaning { break }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        precondition(fm.fileExists(atPath: trashedCache.path), "The fake Trash did not move the cache")
        precondition(!model.queue.contains { $0.token == queued.token }, "B stayed queued after the cache cleanup finished")
        await model.active?.task.value
        precondition(vm.activityResults.entries.contains { $0.id == queued.token && $0.outcome == .succeeded },
                     "B must finish without another player action")
        await model.queueStore.flush()
        await vm.activityStore.flush()
    }
'''


def main():
    output = capture_destination("cloud-queue-pause-captures-")
    output.mkdir(parents=True, exist_ok=True)
    # ImageRenderer draws neither the Activity list's ScrollView nor its lazy stack.
    host = (header() + "        ActivityCenterView.oortProbeRendersFlat = true\n" + SCENARIO
            + render().replace("SeleneCanvas(size: .init(width: 1920, height: 1080))", "SeleneCanvas(size: .init(size))"))
    tools, environment = rclone()
    for paused, phase in enumerate(("avant", "apres")):
        run_host(host, save_model=True, capture=output / phase, resources=(ICON, *tools), package_name=package_name(),
                 environment={**environment, "OORT_QUEUE_PAUSED": str(paused), "OORT_HEADLESS_INPUT": "1"})
    for name in ("activite-large-fr.png", "activite-etroite-fr.png"):
        assert (output / "avant" / name).read_bytes() == (output / "apres" / name).read_bytes(), name
    print("Pause snapshot reopens with its original identity; French Activity screenshots are unchanged.")


if __name__ == "__main__":
    main()
