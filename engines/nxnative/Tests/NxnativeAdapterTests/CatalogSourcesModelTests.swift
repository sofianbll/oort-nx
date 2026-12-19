import XCTest
import Combine
@testable import OortLibrary
@testable import NxnativeAdapter

@MainActor
final class CatalogSourcesModelTests: XCTestCase {
    private static let rescanSpacing: TimeInterval = 0.2

    func testDiscoveryUsesTheSavedSteamRootEvenWhenDisabled() throws {
        let (fixture, repository, _) = try prepared()
        let custom = fixture.root.appendingPathComponent("Custom Steam")
        let configuration = try repository.configureSource(.steam, enabled: false, root: custom).source(.steam)!
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: configuration) { _ in }
        XCTAssertFalse(model.configuration.isEnabled)
        XCTAssertEqual(model.discoveryRoot, custom)
    }

    func testDiscoveryWithoutASavedRootUsesTheDefault() throws {
        let (_, repository, initial) = try prepared()
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial) { _ in }
        XCTAssertEqual(model.discoveryRoot, CatalogSourcesModel.defaultSteamRoot)
    }

    func testSettingsChoiceReplaysAtMostOnceAndNeverOverwritesAnotherSourceChange() throws {
        let (fixture, repository, initial) = try prepared()
        let root = fixture.root.appendingPathComponent("New Steam")
        let choice = SteamSourceChoice(enabled: false, root: root, replaces: initial.generation)
        let first = try repository.applySteamChoice(choice)
        XCTAssertEqual(first.source(.steam)?.rootURL, root)
        XCTAssertEqual(try repository.applySteamChoice(choice).revision, first.revision)
        let other = try repository.configureSource(.steam, enabled: false, root: fixture.root)
        XCTAssertThrowsError(try repository.applySteamChoice(choice))
        XCTAssertEqual(try repository.load().source(.steam), other.source(.steam))
    }

    private func prepared() throws -> (SteamTestFixture, CatalogRepository, CatalogSourceConfiguration) {
        let f = try SteamTestFixture.temporary(in: self)
        _ = try CatalogTestSupport.writeLegacy([CatalogTestSupport.completeLegacyGame()], to: f.root)
        let repository = CatalogRepository(store: CatalogStore(directory: f.root))
        return (f, repository, try repository.load().source(.steam)!)
    }
    private func snapshot(_ root: URL, id: UInt32 = 10, partial: Bool = false) -> SteamLibrarySnapshot {
        let content = root.appendingPathComponent("steamapps/common/Game")
        let app = content.appendingPathComponent("Game.app")
        let native = NativeMacApplication(url: app, executableURL: app.appendingPathComponent("Contents/MacOS/game"),
                                          bundleIdentifier: "test.steam", name: "Steam game", architectures: [.arm64],
                                          isDeclaredGame: true, fileObservations: [])
        return .init(libraries: [.init(root: root, isReadable: true, isComplete: !partial)],
                     games: [.init(appID: id, name: "Steam game", installationURL: content, libraryURL: root,
                                   reportedSizeBytes: 1, buildID: nil, nativeApps: [native], state: .nativeReady)],
                     issues: partial ? [.init(url: root, appID: nil, reason: .invalidManifest)] : [])
    }
    func testDisabledInitializationDoesNotScanAndEnableCommitsDiscovery() async throws {
        let (f, repository, initial) = try prepared()
        let done = expectation(description: "discovered")
        let calls = SourceCallCounter()
        let scan = snapshot(f.root)
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in calls.increment(); return scan }) { doc in
            if doc.games.contains(where: { $0.steamGame != nil }) { done.fulfill() }
        }
        XCTAssertEqual(calls.value, 0); XCTAssertEqual(model.status, .disabled)
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [done], timeout: 30)
        XCTAssertEqual(calls.value, 1); XCTAssertEqual(model.status, .ready)
        XCTAssertEqual(model.observedGameCount, 1)
        XCTAssertEqual(try repository.load().source(.steam)?.isEnabled, true)
    }
    func testDisableCancelsAndIgnoredWorkerCancellationStillCannotCommit() async throws {
        let (f, repository, initial) = try prepared()
        let entered = expectation(description: "worker")
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let scan = snapshot(f.root)
        let returned = expectation(description: "worker returned")
        let rejected = expectation(description: "must not discover"); rejected.isInverted = true
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in
            entered.fulfill()
            // Held until the test releases it, so the worker can only return after the source was disabled.
            _ = gate.wait(timeout: .now() + 30)
            returned.fulfill()
            return scan
        }) { if $0.games.contains(where: { $0.steamGame != nil }) { rejected.fulfill() } }
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [entered], timeout: 30)
        model.configure(enabled: false, root: nil)
        gate.signal()
        await fulfillment(of: [returned], timeout: 30)
        await fulfillment(of: [rejected], timeout: 0.5)
        XCTAssertEqual(model.status, .disabled)
        XCTAssertEqual(try repository.load().games.count, 1)
    }
    func testCancelKeepsOptInAndExistingRecords() async throws {
        let (f, repository, initial) = try prepared()
        let entered = expectation(description: "worker")
        let gate = DispatchSemaphore(value: 0)
        defer { gate.signal() }
        let scan = snapshot(f.root)
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in
            entered.fulfill(); _ = gate.wait(timeout: .now() + 30); return scan
        }, onCommit: { _ in })
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [entered], timeout: 30)
        model.cancel(); gate.signal()
        XCTAssertEqual(model.status, .cancelled)
        XCTAssertEqual(try repository.load().source(.steam)?.isEnabled, true)
        XCTAssertEqual(try repository.load().games.count, 1)
    }
    func testNewRootWinsWhenOldWorkerReturnsLater() async throws {
        let (f, repository, initial) = try prepared()
        let entered = expectation(description: "old worker"), done = expectation(description: "new worker")
        let gate = DispatchSemaphore(value: 0), other = f.root.appendingPathComponent("Other")
        defer { gate.signal() }
        let oldReturned = expectation(description: "old worker returned")
        let oldCommitted = expectation(description: "old source must not commit"); oldCommitted.isInverted = true
        let old = snapshot(f.root, id: 10), new = snapshot(other, id: 20)
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { root, _ in
            if root.path == f.root.path {
                entered.fulfill()
                // Held until the new root has committed, however slow the host is: the old worker must return last.
                _ = gate.wait(timeout: .now() + 30)
                oldReturned.fulfill()
                return old
            }
            return new
        }) {
            if $0.games.contains(where: { $0.steamGame?.appID == 20 }) { done.fulfill() }
            if $0.games.contains(where: { $0.steamGame?.appID == 10 }) { oldCommitted.fulfill() }
        }
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [entered], timeout: 30)
        model.configure(enabled: true, root: other)
        await fulfillment(of: [done], timeout: 30)
        gate.signal()
        await fulfillment(of: [oldReturned], timeout: 30)
        await fulfillment(of: [oldCommitted], timeout: 0.5)
        XCTAssertEqual(try repository.load().games.compactMap { $0.steamGame?.appID }, [20])
        XCTAssertEqual(model.configuration.rootURL?.path, other.path)
        XCTAssertEqual(model.status, .ready)
    }
    func testFavoriteChangeWhileWorkerRunsIsRetained() async throws {
        let (f, repository, initial) = try prepared()
        let entered = expectation(description: "worker"), done = expectation(description: "committed")
        let gate = DispatchSemaphore(value: 0), scan = snapshot(f.root)
        defer { gate.signal() }
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in
            entered.fulfill(); _ = gate.wait(timeout: .now() + 30); return scan
        }) { if $0.games.contains(where: { $0.steamGame != nil }) { done.fulfill() } }
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [entered], timeout: 30)
        let id = try repository.load().games[0].id
        _ = try repository.setFavorite(false, for: id)
        gate.signal()
        await fulfillment(of: [done], timeout: 30)
        XCTAssertFalse(try repository.load().games[0].isFavorite)
        XCTAssertEqual(model.status, .ready)
    }
    func testFailedSourceCanRefreshIntoPartialSnapshotWithoutDroppingKnownData() async throws {
        let (f, repository, initial) = try prepared()
        let failed = expectation(description: "failure"), partial = expectation(description: "partial")
        let counter = SourceCallCounter(), scan = snapshot(f.root, partial: true)
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in
            if counter.increment() == 1 { throw POSIXError(.EACCES) }; return scan
        }, onCommit: { _ in })
        let observation = model.observe { change in
            guard change == .status else { return }
            if model.status == .failed { failed.fulfill() }; if model.status == .partial { partial.fulfill() }
        }
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [failed], timeout: 30)
        XCTAssertEqual(try repository.load().games.count, 1)
        model.refresh()
        await fulfillment(of: [partial], timeout: 30)
        XCTAssertEqual(try repository.load().games.count, 2)
        XCTAssertEqual(model.issues.count, 1)
        withExtendedLifetime(observation) {}
    }

    func testDownloadingGameIsNotCountedForReview() async throws {
        let (f, repository, initial) = try prepared()
        let done = expectation(description: "committed")
        let content = f.root.appendingPathComponent("steamapps/common/Game")
        let scan = SteamLibrarySnapshot(libraries: [.init(root: f.root, isReadable: true, isComplete: true)],
                                        games: [.init(appID: 10, name: "Steam game", installationURL: content, libraryURL: f.root,
                                                      reportedSizeBytes: 0, buildID: nil, nativeApps: [], state: .downloading)],
                                        issues: [])
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial, scanner: { _, _ in scan }) { doc in
            if doc.games.contains(where: { $0.steamGame != nil }) { done.fulfill() }
        }
        model.configure(enabled: true, root: f.root)
        await fulfillment(of: [done], timeout: 30)
        XCTAssertEqual(model.observedGameCount, 1)
        XCTAssertEqual(model.reviewCount, 0)
    }

    // MARK: - Rescans when Steam rewrites a manifest

    func testEveryScanRechecksWatchedFoldersEvenWithTheSameLibraryPaths() async throws {
        let (f, repository, initial) = try prepared()
        let root = try f.library()
        let library = f.root.appendingPathComponent("Later")
        let scan = SteamLibrarySnapshot(libraries: [.init(root: root, isReadable: true, isComplete: true),
                                                  .init(root: library, isReadable: true, isComplete: true)],
                                       games: [], issues: [])
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial,
                                        scanner: { _, _ in scan }, onCommit: { _ in })
        // The app hands every value to SteamManifestWatcher, which retries a folder that was missing
        // (SteamManifestWatcherTests in the Mac's tests): the model must send the same paths again after each scan.
        var sent: [[URL]] = []
        let observation = model.observe { change in if change != .status { sent.append(model.libraryRoots) } }
        defer { withExtendedLifetime(observation) {} }
        model.configure(enabled: true, root: root)
        await settled(model)
        XCTAssertEqual(model.status, .ready)
        let first = sent.count
        _ = try f.library("Later")
        model.refresh()
        await settled(model)
        XCTAssertEqual(model.status, .ready)
        XCTAssertGreaterThan(sent.count, first, "an unchanged list of libraries is sent again after the scan")
        XCTAssertEqual(sent.last.map(Set.init), Set([root, library]))
    }

    func testSettledReturnsOnceTheScanHasEnded() async throws {
        let (f, repository, initial) = try prepared()
        let root = try f.library()
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial,
                                        scanner: { _, _ in Thread.sleep(forTimeInterval: 0.2); return .init(libraries: [], games: [], issues: []) },
                                        onCommit: { _ in })
        await model.settled()
        model.configure(enabled: true, root: root)
        XCTAssertEqual(model.status, .scanning)
        await model.settled()
        XCTAssertNotEqual(model.status, .scanning)
    }

    /// Waits for the scan `configure` or `refresh` just started: the status is already `.scanning` when they return.
    private func settled(_ model: CatalogSourcesModel) async {
        await model.settled()
    }
    /// `holdSecondScan` blocks the scan that follows the first one until the test releases it.
    private func watching(holdSecondScan: (entered: XCTestExpectation, release: DispatchSemaphore)? = nil,
                          extraLibraries: [URL] = []) async throws -> (CatalogSourcesModel, SourceCallCounter, URL) {
        let (f, repository, initial) = try prepared()
        let calls = SourceCallCounter()
        let base = snapshot(f.root)
        let scan: SteamLibrarySnapshot
        if !extraLibraries.isEmpty {
            scan = .init(libraries: ([f.root] + extraLibraries).map { .init(root: $0, isReadable: true, isComplete: true) },
                         games: base.games, issues: [])
        } else { scan = base }
        let model = CatalogSourcesModel(repository: repository, initialConfiguration: initial,
                                        scanner: { _, _ in
                                            if calls.increment() == 2, let hold = holdSecondScan {
                                                hold.entered.fulfill()
                                                _ = hold.release.wait(timeout: .now() + 30)
                                            }
                                            return scan
                                        },
                                        rescanQuiet: 0.05, rescanSpacing: Self.rescanSpacing) { _ in }
        model.configure(enabled: true, root: f.root)
        await settled(model)
        return (model, calls, f.root)
    }

    func testLibraryRootsFollowTheCommittedScan() async throws {
        let external = URL(fileURLWithPath: "/tmp/catalog-external-library")
        let (model, _, root) = try await watching(extraLibraries: [external])
        XCTAssertEqual(model.libraryRoots, [root, external])
    }

    func testBurstOfChangesRescansOnce() async throws {
        let (model, calls, _) = try await watching()
        XCTAssertEqual(calls.value, 1)
        let rescan = expectation(description: "the rescan starts")
        rescan.assertForOverFulfill = false
        let observation = model.observe { change in
            if change == .status, model.status == .scanning { rescan.fulfill() }
        }
        defer { observation.cancel() }
        // Deliver one burst without letting an overloaded test host turn it into separate quiet periods.
        for _ in 0..<5 { model.steamFilesChanged() }
        await fulfillment(of: [rescan], timeout: 30)
        await model.settled()
        // A rescan the burst wrongly queued would start within the spacing; the window outlasts it.
        try await Task.sleep(nanoseconds: 600_000_000)
        await model.settled()
        XCTAssertEqual(calls.value, 2)
    }

    func testChangeDuringScanRescansOnceAfterIt() async throws {
        let held = expectation(description: "the second scan is running")
        let release = DispatchSemaphore(value: 0)
        defer { release.signal() }
        let (model, calls, _) = try await watching(holdSecondScan: (held, release))
        XCTAssertEqual(calls.value, 1)
        let queued = expectation(description: "the queued rescan starts")
        var starts = 0
        let observation = model.observe { change in
            guard change == .status, model.status == .scanning else { return }
            starts += 1
            if starts == 2 { queued.fulfill() }
        }
        defer { observation.cancel() }
        model.refresh()
        await fulfillment(of: [held], timeout: 30)
        XCTAssertEqual(model.status, .scanning)
        for _ in 0..<3 { model.steamFilesChanged() }
        // The quiet period is 50 ms: the rescan is due while the second scan is still held.
        try await Task.sleep(nanoseconds: 500_000_000)
        release.signal()
        await fulfillment(of: [queued], timeout: 30)
        await model.settled()
        // A second queued rescan would start within the spacing; the window outlasts it.
        try await Task.sleep(nanoseconds: 600_000_000)
        await model.settled()
        XCTAssertEqual(calls.value, 3)
    }

    func testRescansAreSpacedApart() async throws {
        let (model, calls, _) = try await watching()
        let rescans = expectation(description: "both rescans start")
        rescans.expectedFulfillmentCount = 2
        var starts: [Date] = []
        let observation = model.observe { change in
            guard change == .status, model.status == .scanning else { return }
            starts.append(Date())
            if starts.count == 1 { model.steamFilesChanged() }
            rescans.fulfill()
        }
        defer { observation.cancel() }
        model.steamFilesChanged()
        await fulfillment(of: [rescans], timeout: 30)
        await settled(model)
        XCTAssertEqual(calls.value, 3)
        guard starts.count == 2 else { return XCTFail("Expected two rescan starts") }
        // Status publishes just after the model records the start time.
        XCTAssertGreaterThanOrEqual(starts[1].timeIntervalSince(starts[0]), Self.rescanSpacing - 0.01)
    }

    func testDisablingDropsAPendingRescanAndClearsLibraries() async throws {
        let (model, calls, root) = try await watching()
        XCTAssertEqual(model.libraryRoots, [root])
        model.steamFilesChanged()
        model.configure(enabled: false, root: root)
        XCTAssertEqual(model.libraryRoots, [])
        try await Task.sleep(nanoseconds: 500_000_000)
        XCTAssertEqual(calls.value, 1)
    }
}

private final class SourceCallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0
    @discardableResult func increment() -> Int { lock.lock(); defer { lock.unlock() }; stored += 1; return stored }
    var value: Int { lock.lock(); defer { lock.unlock() }; return stored }
}
