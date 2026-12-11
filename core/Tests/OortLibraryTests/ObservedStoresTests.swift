import Observation
import XCTest
@testable import OortLibrary

/// The stores a screen watches tell it when what it shows changes, and only then (Observation, on every system).
final class ObservedStoresTests: XCTestCase {
    /// Whether reading `read` and then running `change` notifies the reader.
    private func notifies(_ read: () -> Void, when change: () throws -> Void) rethrows -> Bool {
        let told = LockedFlag()
        withObservationTracking(read, onChange: { told.set() })
        try change()
        return told.value
    }

    func testATipShownOrDismissedIsSeen() {
        let suite = FileManager.default.temporaryDirectory.appendingPathComponent("oort.tests.tips.\(UUID().uuidString)").path
        guard suite.hasPrefix(FileManager.default.temporaryDirectory.path + "/") else {
            return XCTFail("The observations must write only inside the temporary directory.")
        }
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tips = Tips(defaults: defaults)
        XCTAssertTrue(notifies({ _ = tips.shown }, when: { tips.libraryAppeared(games: Tips.longLibrary, enabled: true) }))
        XCTAssertTrue(notifies({ _ = tips.shown }, when: { tips.dismiss() }))
    }

    @MainActor
    func testCancelledSettledWaitReturnsWhileTheScanIsStillRunning() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("settled-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let repo = CatalogRepository(store: CatalogStore(directory: root, kinds: .base, legacy: nil))
        let source = try XCTUnwrap(try repo.configureSource(.steam, enabled: true, root: root).source(.steam))
        let started = expectation(description: "Scan running")
        let waiting = expectation(description: "Refresh waiting")
        let returned = expectation(description: "Cancelled refresh returned")
        let gate = DispatchSemaphore(value: 0)
        // The scan ends only when the test lets it (or fails after the long guard), never by a short timer on a slow runner.
        defer { gate.signal() }
        let model = CatalogSourcesModel(repository: repo, initialConfiguration: source, scanner: { _, _ in
            started.fulfill()
            if gate.wait(timeout: .now() + 30) == .timedOut { XCTFail("The test never released the scan") }
            throw CancellationError()
        }) { _ in }
        model.refresh()
        await fulfillment(of: [started], timeout: 20)
        let refresh = Task {
            waiting.fulfill()
            await model.settled()
            returned.fulfill()
        }
        await fulfillment(of: [waiting], timeout: 20)
        refresh.cancel()
        await fulfillment(of: [returned], timeout: 20)
        XCTAssertEqual(model.status, .scanning, "Cancelling the wait must not cancel another refresh's scan")
        gate.signal()
        await refresh.value
        await model.settled()
    }

    func testAnUndoOfferAndItsNoticeAreSeen() {
        let offers = UndoOffers()
        XCTAssertTrue(notifies({ _ = offers.offer }, when: { offers.offer("Removed", undo: {}) }))
        let id = try! XCTUnwrap(offers.offer?.id)
        XCTAssertTrue(notifies({ _ = offers.isShown }, when: { offers.hide(id) }))
    }

    func testAMetadataPickBumpsTheRevisionAScreenReads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("picks-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let picks = MetadataPicks(directory: directory)
        XCTAssertTrue(try notifies({ _ = picks.revision }, when: { try picks.set("A game", titleID: "0100", field: .description) }))
    }

    func testAProfileChangeAndAGuestAreSeen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("profiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = LocalProfileStore(directory: directory, settings: AppSettings(), name: "First")
        var renamed = try XCTUnwrap(store.active)
        renamed.name = "Renamed"
        XCTAssertTrue(notifies({ _ = store.profiles }, when: { _ = store.update(renamed) }))
        let guest = LocalProfile(name: "Guest", look: LocalProfile.Look(AppSettings()))
        XCTAssertTrue(notifies({ _ = store.active }, when: { _ = store.beginGuest(guest) }))
    }

    func testAStartIsSeenAndAnnouncedOnce() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sessions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = PlaySessionStore(fileURL: folder.appendingPathComponent("play-sessions.json"))
        var started: [UUID] = []
        store.onStart = { started.append($0) }
        let game = UUID()
        XCTAssertTrue(notifies({ _ = store.sessions }, when: { store.start(gameID: game, sourceID: "steam-440") }))
        store.start(gameID: game, sourceID: "steam-440")
        XCTAssertEqual(started, [game])
    }

    func testAPictureChoiceAndAPersonalValueAreSeen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("art-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let picks = ArtworkPicks(directory: directory)
        XCTAssertTrue(notifies({ _ = picks.revision }, when: { picks.remove(titleID: "0100", slot: .cover) }))
        let personal = SteamPersonalizationStore(directory: directory)
        XCTAssertTrue(try notifies({ _ = personal.value(titleID: "10", field: .description) }, when: {
            try personal.save(fields: [.description: "Mine"], images: [:], automatic: [], titleID: "10")
        }), "a view that reads a value redraws when it changes")
    }

    @MainActor
    func testALanguageChangeIsSeen() async {
        let localization = AppLocalization()
        var settings = AppSettings()
        settings.appLanguage = settings.appLanguage == .french ? .english : .french
        XCTAssertTrue(notifies({ _ = localization.context }, when: { localization.configure(settings) }))
        L10n.setContext(AppLocale(language: .english, region: "US"))
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var raised = false
    var value: Bool { lock.lock(); defer { lock.unlock() }; return raised }
    func set() { lock.lock(); raised = true; lock.unlock() }
}
