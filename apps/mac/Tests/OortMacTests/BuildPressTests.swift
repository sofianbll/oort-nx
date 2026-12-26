import AppKit
import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// A press on Build, Download or Send answers on screen in the same turn, leaves the window moving, and asks once
/// however often it is repeated. The engine and the Drive are slow doubles: no game, network, sound or window.
@MainActor
final class BuildPressTests: XCTestCase {
    /// What one question to the engine's Python, or one Drive listing, takes here.
    nonisolated private static let slow = 0.8
    private var root: URL!
    private var engineAsks: URL { root.appendingPathComponent("engine-asks") }

    override func setUp() async throws {
        let account = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }
        try XCTSkipIf(NSHomeDirectory() == account, "Writes the app's data folder: run scripts/check swift.")
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    func testBuildAnswersAtOnceAndLeavesTheWindowMoving() async throws {
        for drive in [false, true] {
            let (model, game) = try makeModel(drive: drive)
            XCTAssertNotEqual(model.portingPills(game), .porting)
            let press = ContinuousClock.now
            model.porting.startBuild(for: game)
            XCTAssertLessThan(ContinuousClock.now - press, .seconds(Self.slow), "The press waits for the checks (drive: \(drive))")
            XCTAssertEqual(model.portingPills(game), .porting, "Spotlight and Details still offer Build (drive: \(drive))")
            XCTAssertFalse(model.portingTileLook(game).isAtRest, "The cover does not change (drive: \(drive))")
            let freeze = try await longestFreeze { !model.isCheckingCloudBuild && !model.isBuilding }
            XCTAssertLessThan(freeze, .seconds(Self.slow), "The window froze during the checks (drive: \(drive))")
            // The engine double is refused: the button comes back, with the reason.
            XCTAssertNotEqual(model.portingPills(game), .porting)
            XCTAssertNotNil(model.settingsNotice)
        }
    }

    func testRepeatedPressesAskForOneBuild() async throws {
        for drive in [false, true] {
            let (model, game) = try makeModel(drive: drive)
            for _ in 0..<250 { model.porting.startBuild(for: game) }
            let request = try XCTUnwrap(model.porting.activeBuildRequest)
            XCTAssertTrue(model.buildQueue.isEmpty)
            _ = try await longestFreeze { !model.isCheckingCloudBuild && !model.isBuilding }
            XCTAssertEqual(model.activityResults.entries.map(\.id), [request.id])
            let asks = try String(contentsOf: engineAsks, encoding: .utf8).split(separator: "\n").count
            XCTAssertEqual(asks, 2, "One check asks the engine's Python twice (drive: \(drive))")
        }
    }

    /// Game options shows Cancel where Rebuild was: the second half of a double click must not press it.
    func testADoubleClickOnRebuildDoesNotCancelIt() async throws {
        let (model, game) = try makeModel(drive: true)
        model.porting.startBuild(for: game)
        let check = try XCTUnwrap(model.porting.cloudBuildCheckTask)
        for _ in 0..<250 { XCTAssertTrue(model.porting.cancelCloudBuildCheck(for: game.id)) }
        XCTAssertFalse(check.isCancelled)
        try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval + 0.1))
        XCTAssertTrue(model.porting.cancelCloudBuildCheck(for: game.id))
        XCTAssertTrue(check.isCancelled)
        _ = try await longestFreeze { !model.isCheckingCloudBuild }
        XCTAssertEqual(model.activityResults.entries.map(\.outcome), [.cancelled])
    }

    func testDownloadAndSendAnswerAtOnceAndStartOnce() async throws {
        for (action, sends) in [(CloudLibraryAction.restore(.app), false), (.upload(.app), true)] {
            let (model, game) = try makeModel(drive: false)
            let cloud = model.cloudLibrary
            let drive = RcloneStorageBackend(remote: "fixture", root: "Games", executable: URL(fileURLWithPath: "/usr/bin/true")) { _, _, _ in
                try await Task.sleep(for: .seconds(Self.slow))
                return .init(status: 1, stdout: "", stderr: "connection reset")
            }
            try cloud.oortProbeInstallScope(drive, scope: .init(remote: "fixture", account: "account",
                                                               library: .init(path: "Games", id: "1-games")))
            cloud.hasRestoredQueue = true
            cloud.update(game.id) {
                $0.copies[.app] = .init(state: sends ? .notInCloud : .cloudOnly, hasLocalCopy: sends,
                                        bytes: 1, uploadedAt: nil, skippedRoots: [])
                $0.copies[.cache] = .init(state: .notInCloud, hasLocalCopy: false, bytes: nil, uploadedAt: nil, skippedRoots: [])
            }
            let press = ContinuousClock.now
            for _ in 0..<250 { model.performCloudLibrary(action, for: game) }
            XCTAssertLessThan(ContinuousClock.now - press, .seconds(Self.slow), "\(action)")
            XCTAssertEqual(cloud.states[game.id]?.action, action)
            XCTAssertNotNil(cloud.active, "\(action)")
            XCTAssertTrue(cloud.queue.isEmpty, "\(action)")
            await cloud.stopForQuit()?.value
        }
    }

    // MARK: - Doubles

    private func makeModel(drive: Bool) throws -> (AppViewModel, PortedGame) {
        let files = FileManager.default
        let place = root.appendingPathComponent(UUID().uuidString)
        let engine = place.appendingPathComponent("engine"), apps = place.appendingPathComponent("Apps")
        let python = engine.appendingPathComponent(".venv/bin/python")
        let source = place.appendingPathComponent("Solar Garden.nsp")
        for folder in [python.deletingLastPathComponent(), apps] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data([1]).write(to: source)
        try Data().write(to: engineAsks)
        try "#!/bin/sh\necho ask >> '\(engineAsks.path)'\nsleep \(Self.slow)\necho 3.12\n"
            .write(to: python, atomically: true, encoding: .utf8)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: python.path)

        let settings = AppSettingsStore(fileURL: place.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        SoundEffectService.shared.bind(to: settings)
        let title = "0100000000001000"
        var game = PortedGame(name: "Solar Garden", url: place, platform: .macApp, sizeBytes: 1,
                              modificationDate: .now, titleId: title)
        game.sources = [.init(url: source, kind: .base, titleId: title, sizeBytes: 1)]
        let repository = CatalogRepository(store: .init(directory: place))
        let catalog = try repository.mergeNXNative(scanned: [game], enableSource: true)
        let model = AppViewModel(settingsStore: settings, catalog: catalog, repository: repository, registerNotifications: false)
        model.libraryFolder = apps
        model.setup.nxnativePath = engine.path
        model.setup.isNxnativeValid = true
        model.setup.environmentStatus = .init(repoURL: engine, tools: [], issues: [])
        model.porting.restoreBuildQueue([])
        model.activityResults.clear()
        if drive { model.cloudLibrary.oortProbeInstallArchives(.init(backend: SlowDrive())) ; model.cloudLibrary.hasRestoredQueue = true }
        return (model, try XCTUnwrap(model.libraryGames.first))
    }

    /// The longest time the main thread kept a waiting turn, until `done`.
    private func longestFreeze(until done: () -> Bool) async throws -> Duration {
        var last = ContinuousClock.now, longest = Duration.zero
        let deadline = last + .seconds(30)
        while !done(), last < deadline {
            try await Task.sleep(for: .milliseconds(5))
            let now = ContinuousClock.now
            longest = max(longest, now - last)
            last = now
        }
        XCTAssertTrue(done(), "The checks did not end")
        return longest
    }

    /// An empty Drive that takes its time to say so.
    private struct SlowDrive: StorageBackend {
        func rootDirectories() async throws -> [String] { try await answer() }
        func list() async throws -> [StorageObject] { try await answer() }
        func get(_ key: StorageObjectKey, to destination: URL,
                 progress: (@Sendable (StorageProgress) -> Void)?) async throws { throw StorageBackendError.invalidKey }
        func put(_ source: URL, as object: StorageObject,
                 progress: (@Sendable (StorageProgress) -> Void)?) async throws { throw StorageBackendError.invalidKey }
        func delete(_ key: StorageObjectKey) async throws { throw StorageBackendError.invalidKey }
        func verify(_ object: StorageObject) async throws { throw StorageBackendError.invalidKey }

        private func answer<T>() async throws -> [T] {
            try await Task.sleep(for: .seconds(BuildPressTests.slow))
            return []
        }
    }
}
