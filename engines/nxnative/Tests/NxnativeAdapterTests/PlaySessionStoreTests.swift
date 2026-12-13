import XCTest
import Combine
@testable import OortLibrary
@testable import NxnativeAdapter

final class PlaySessionStoreTests: XCTestCase {
    private var now: Date!
    private var url: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        now = Date(timeIntervalSince1970: 1_000)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("NXSessions-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: directory) }
        url = directory.appendingPathComponent("play-sessions.json")
    }

    private func game(_ name: String = "Game",
                      titleId: String = "0100000000010000",
                      bundleId: String = "org.nxnative.0100000000010000") -> PortedGame {
        PortedGame(name: name,
                   url: URL(fileURLWithPath: "/tmp/\(name).app"),
                   platform: .macApp,
                   sizeBytes: 1,
                   modificationDate: Date(timeIntervalSince1970: 0),
                   bundleId: bundleId,
                   titleId: titleId)
    }

    private func store() -> PlaySessionStore {
        PlaySessionStore(fileURL: url, now: { [unowned self] in self.now })
    }

    func testUnreadableHistoryIsPreservedWhenPlayStarts() throws {
        let corrupt = Data("[{\"gameID\":".utf8)
        try corrupt.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = store()
        XCTAssertNotNil(store.loadError)
        XCTAssertTrue(store.start(gameID: UUID(), sourceID: "synthetic"))
        XCTAssertEqual(try Data(contentsOf: url), corrupt)
        XCTAssertNotNil(store.loadError)
    }

    // A damaged unified history must not be replaced or shown as an older, incomplete history.
    func testCorruptUnifiedStateIsNotReplacedByLegacyFallback() throws {
        let paths = store()
        let legacyGame = UUID()
        let legacy = PlaySession(gameID: legacyGame, titleID: "legacy", bundleID: nil,
                                 startedAt: now - 60, endedAt: now, lastHeartbeatAt: now)
        try JSONEncoder().encode([legacy]).write(to: url)
        let totals = [CarriedEntry(gameID: legacyGame, playtime: .init(duration: 100, lastPlayed: now))]
        try JSONEncoder().encode(totals).write(to: paths.totalsURL)
        let corrupt = Data("{\"sessions\":".utf8)
        try corrupt.write(to: paths.stateURL)

        let reopened = store()
        XCTAssertNotNil(reopened.loadError)
        XCTAssertTrue(reopened.sessions.isEmpty)
        XCTAssertTrue(reopened.carried.isEmpty)
        XCTAssertTrue(reopened.start(gameID: UUID(), sourceID: "fixture"))
        XCTAssertNotNil(reopened.loadError)
        XCTAssertEqual(reopened.totalDuration(for: legacyGame), 0)
        XCTAssertEqual(try Data(contentsOf: paths.stateURL), corrupt)
    }

    func testFoldingSessionKeepsItsTimeWhenLegacyTotalsCannotBeWritten() throws {
        let fm = FileManager.default
        let totals = store().totalsURL
        let obstruction = totals.appendingPathExtension("tmp")
        defer {
            try? fm.removeItem(at: url)
            try? fm.removeItem(at: obstruction)
        }
        let store = store()
        let oldest = UUID()
        let recent = UUID()
        for index in 0..<PlaySessionStore.maxSessions {
            let id = index == 0 ? oldest : recent
            store.start(gameID: id, sourceID: "fixture")
            now = now.addingTimeInterval(10)
            store.end(gameID: id)
        }
        try fm.createDirectory(at: obstruction, withIntermediateDirectories: false)
        store.start(gameID: recent, sourceID: "fixture")
        store.heartbeat(for: recent)
        let reopened = self.store()
        XCTAssertEqual(reopened.totalDuration(for: oldest), 10)
        XCTAssertNotNil(reopened.lastPlayed(for: oldest))
    }

    func testUnreadableTotalsBlockAllWritesEvenWhenSessionsAreTrimmed() throws {
        let totals = store().totalsURL
        let corrupt = Data("[{\"gameID\":".utf8)
        try corrupt.write(to: totals)
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: totals)
        }
        let store = store()
        XCTAssertNotNil(store.loadError)
        let game = UUID()
        for _ in 0...PlaySessionStore.maxSessions {
            store.start(gameID: game, sourceID: "synthetic")
            store.end(gameID: game)
        }
        XCTAssertEqual(try Data(contentsOf: totals), corrupt)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertNotNil(store.loadError)
    }

    func testStartAndEnd() {
        let store = store()
        let game = game()
        XCTAssertTrue(store.start(for: game))
        XCTAssertTrue(store.isRunning(gameID: game.id))
        now = now.addingTimeInterval(3600)
        store.end(gameID: game.id)
        XCTAssertFalse(store.isRunning(gameID: game.id))
        XCTAssertEqual(store.totalDuration(for: game.id), 3600, accuracy: 0.001)
        XCTAssertEqual(store.lastPlayed(for: game.id), Date(timeIntervalSince1970: 1_000))
    }

    func testStartWithBundleIDRecordsIt() throws {
        let store = store()
        let id = UUID()
        XCTAssertTrue(store.start(gameID: id, sourceID: "steam-570", bundleID: "com.example.game"))
        let session = try XCTUnwrap(store.sessions.last)
        XCTAssertEqual(session.gameID, id)
        XCTAssertEqual(session.titleID, "steam-570")
        XCTAssertEqual(session.bundleID, "com.example.game")
        XCTAssertTrue(session.isActive)
    }

    func testDuplicateStartIsRejected() {
        let store = store()
        let game = game()
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(10)
        XCTAssertFalse(store.start(for: game))
        XCTAssertEqual(store.sessions.count, 1)
    }

    func testSteamSessionIsQualifiedAndOnlyItsOwnerEndsIt() {
        let store = store()
        let steamID = UUID()
        let nx = game()
        XCTAssertTrue(store.start(gameID: steamID, sourceID: "steam-570"))
        XCTAssertFalse(store.start(gameID: steamID, sourceID: "steam-570"), "one running session per game")
        XCTAssertTrue(store.start(for: nx))
        now = now.addingTimeInterval(120)
        // An nxnative app quitting ends its own session only.
        XCTAssertEqual(store.end(bundleID: nx.bundleId).map(\.gameID), [nx.id])
        XCTAssertTrue(store.isRunning(gameID: steamID))
        store.heartbeat(for: steamID)
        now = now.addingTimeInterval(60)
        store.end(gameID: steamID)
        XCTAssertEqual(store.totalDuration(for: steamID), 180, accuracy: 0.001)
        XCTAssertEqual(store.sessions.first { $0.gameID == steamID }?.titleID, "steam-570")
        XCTAssertNil(store.sessions.first { $0.gameID == steamID }?.bundleID)
        // Reloaded from disk with the old decoder shape.
        let reloaded = PlaySessionStore(fileURL: url, now: { [unowned self] in self.now })
        XCTAssertEqual(reloaded.totalDuration(for: steamID), 180, accuracy: 0.001)
    }

    func testDanglingSessionClosesAtHeartbeat() {
        let store = store()
        let game = game()
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(60)
        store.heartbeat(for: game.id)
        now = now.addingTimeInterval(600)
        store.closeInterruptedSessions()
        XCTAssertFalse(store.isRunning(gameID: game.id))
        XCTAssertEqual(store.totalDuration(for: game.id), 60, accuracy: 0.001)
    }

    func testRestartDoesNotExtendAPlayWhoseIncarnationIsUnproven() {
        let store = store()
        let game = game()
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(90)
        store.closeInterruptedSessions()
        XCTAssertFalse(store.isRunning(gameID: game.id))
        XCTAssertEqual(store.totalDuration(for: game.id), 0, accuracy: 0.001)
    }

    func testSessionUsesEffectiveBundleIdWhenStoredIdIsMissing() {
        let store = store()
        var game = game()
        game.bundleId = nil
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(60)
        XCTAssertTrue(store.isRunning(gameID: game.id))
        now = now.addingTimeInterval(30)
        store.end(bundleID: "org.nxnative.0100000000010000")
        XCTAssertFalse(store.isRunning(gameID: game.id))
        XCTAssertEqual(store.totalDuration(for: game.id), 90, accuracy: 0.001)
    }

    func testPersistsAcrossInstances() {
        let game = game()
        let first = store()
        XCTAssertTrue(first.start(for: game))
        now = now.addingTimeInterval(120)
        first.end(gameID: game.id)
        let second = store()
        XCTAssertEqual(second.totalDuration(for: game.id), 120, accuracy: 0.001)
    }

    func testCorruptFileFallsBackToEmpty() throws {
        try Data("nope".utf8).write(to: url)
        let store = store()
        XCTAssertTrue(store.sessions.isEmpty)
        XCTAssertNotNil(store.loadError)
    }

    func testEndByBundleIDReturnsTheSessionsItEnded() {
        let store = store()
        let game = game()
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(95)
        let ended = store.end(bundleID: "org.nxnative.0100000000010000")
        XCTAssertEqual(ended.map(\.gameID), [game.id])
        XCTAssertEqual(ended.first?.duration ?? 0, 95, accuracy: 0.001)
        XCTAssertTrue(store.end(bundleID: "org.nxnative.0100000000010000").isEmpty)
    }

    // The attributed game's play time must keep counting after another process with the same bundle exits.
    func testEndBundlePreservesAttributedGame() {
        let store = store()
        let attributed = UUID(), other = UUID()
        let bundle = "local.fixture.shared"
        XCTAssertTrue(store.start(gameID: attributed, sourceID: "first", bundleID: bundle))
        XCTAssertTrue(store.start(gameID: other, sourceID: "second", bundleID: bundle))

        now = now.addingTimeInterval(30)
        XCTAssertEqual(store.end(bundleID: bundle, preserving: [attributed]).map(\.gameID), [other])
        XCTAssertTrue(store.isRunning(gameID: attributed))

        now = now.addingTimeInterval(20)
        XCTAssertEqual(store.end(gameID: attributed).map(\.gameID), [attributed])
        XCTAssertEqual(store.totalDuration(for: other), 30)
        XCTAssertEqual(store.totalDuration(for: attributed), 50)
    }

    func testEndByGameIDReturnsTheSessionsItEnded() {
        let store = store(), id = UUID()
        XCTAssertTrue(store.start(gameID: id, sourceID: "steam-440"))
        now = now.addingTimeInterval(120)
        let ended = store.end(gameID: id)
        XCTAssertEqual(ended.map(\.gameID), [id])
        XCTAssertEqual(ended.first?.duration ?? 0, 120, accuracy: 0.001)
        XCTAssertTrue(store.end(gameID: id).isEmpty)
    }

    private func play(_ game: PortedGame, for seconds: TimeInterval, in store: PlaySessionStore) {
        XCTAssertTrue(store.start(for: game))
        now = now.addingTimeInterval(seconds)
        store.end(gameID: game.id)
        now = now.addingTimeInterval(10)
    }

    func testTotalAndLastPlayedSurviveTrimming() {
        let store = store()
        let old = game("Old", titleId: "0100000000020000", bundleId: "org.nxnative.0100000000020000")
        let busy = game("Busy")
        let oldStart = now!
        play(old, for: 3600, in: store)
        for _ in 0..<250 { play(busy, for: 60, in: store) }

        XCTAssertLessThanOrEqual(store.sessions.count, 200)
        XCTAssertFalse(store.sessions.contains { $0.gameID == old.id })
        XCTAssertEqual(store.totalDuration(for: old.id), 3600, accuracy: 0.001)
        XCTAssertEqual(store.lastPlayed(for: old.id), oldStart)
        XCTAssertEqual(store.totalDuration(for: busy.id), 250 * 60, accuracy: 0.001)

        let reloaded = self.store()
        XCTAssertNil(reloaded.loadError)
        XCTAssertEqual(reloaded.totalDuration(for: old.id), 3600, accuracy: 0.001)
        XCTAssertEqual(reloaded.lastPlayed(for: old.id), oldStart)
        XCTAssertEqual(reloaded.totalDuration(for: busy.id), 250 * 60, accuracy: 0.001)
    }

    func testTrimmingKeepsRunningSession() {
        let store = store()
        let running = game("Running", titleId: "0100000000020000", bundleId: "org.nxnative.0100000000020000")
        let busy = game("Busy")
        XCTAssertTrue(store.start(for: running))
        for _ in 0..<250 { play(busy, for: 60, in: store) }
        XCTAssertTrue(store.isRunning(gameID: running.id))
        store.end(gameID: running.id)
        XCTAssertEqual(store.totalDuration(for: running.id), 250 * 70, accuracy: 0.001)
    }

    func testLoadsLegacyArrayFile() throws {
        let game = game()
        let session = PlaySession(gameID: game.id, titleID: "0100000000010000",
                                  bundleID: game.bundleId, startedAt: now,
                                  endedAt: now.addingTimeInterval(300),
                                  lastHeartbeatAt: now.addingTimeInterval(300))
        try JSONEncoder().encode([session]).write(to: url)
        let store = store()
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.sessions, [session])
        XCTAssertEqual(store.totalDuration(for: game.id), 300, accuracy: 0.001)
        XCTAssertEqual(store.lastPlayed(for: game.id), now)
    }
    func testWritesUnifiedStateWithoutChangingLegacyFiles() throws {
        let legacy = Data("[]".utf8)
        try legacy.write(to: url)
        let totals = store().totalsURL
        try legacy.write(to: totals)
        let store = store()
        let busy = game("Busy")
        for _ in 0..<205 { play(busy, for: 60, in: store) }
        XCTAssertEqual(try Data(contentsOf: url), legacy)
        XCTAssertEqual(try Data(contentsOf: totals), legacy)
        let reopened = self.store()
        XCTAssertEqual(reopened.sessions, store.sessions)
        XCTAssertEqual(reopened.totalDuration(for: busy.id), 205 * 60)
    }

    // MARK: - Steam's own playtime as a baseline

    private func session(_ store: PlaySessionStore, _ id: UUID, from start: TimeInterval, to end: TimeInterval?) {
        now = Date(timeIntervalSince1970: start)
        store.start(gameID: id, sourceID: "steam-440")
        guard let end else { return }
        now = Date(timeIntervalSince1970: end)
        store.end(gameID: id)
    }

    private func external(_ duration: TimeInterval = 3_600, lastPlayed: TimeInterval? = nil,
                          since: TimeInterval = 1_000) -> ExternalPlaytime {
        ExternalPlaytime(duration: duration, lastPlayed: lastPlayed.map { Date(timeIntervalSince1970: $0) },
                         since: Date(timeIntervalSince1970: since))
    }

    func testNoExternalKeepsTodaysTotals() {
        let store = store(), id = UUID()
        session(store, id, from: 1_100, to: 1_400)
        store.setExternal([:])
        XCTAssertEqual(store.totalDuration(for: id), 300, accuracy: 0.001)
        XCTAssertEqual(store.lastPlayed(for: id), Date(timeIntervalSince1970: 1_100))
    }

    func testExternalAloneIsItsTotal() {
        let store = store(), id = UUID()
        store.setExternal([id: external()])
        XCTAssertEqual(store.totalDuration(for: id), 3_600, accuracy: 0.001)
        XCTAssertNil(store.lastPlayed(for: id))
    }

    func testSessionsAfterSinceAreAdded() {
        let store = store(), id = UUID()
        session(store, id, from: 1_100, to: 1_400)
        store.setExternal([id: external()])
        XCTAssertEqual(store.totalDuration(for: id), 3_900, accuracy: 0.001)
    }

    func testSessionsBeforeSinceAreNotAdded() {
        let store = store(), id = UUID()
        session(store, id, from: 500, to: 900)
        store.setExternal([id: external()])
        XCTAssertEqual(store.totalDuration(for: id), 3_600, accuracy: 0.001)
    }

    func testStraddlingSessionCountsOnlyAfterSince() {
        let store = store(), id = UUID()
        session(store, id, from: 800, to: 1_300)
        store.setExternal([id: external()])
        XCTAssertEqual(store.totalDuration(for: id), 3_900, accuracy: 0.001)

        let running = UUID()
        session(store, running, from: 800, to: nil)
        now = Date(timeIntervalSince1970: 1_300)
        store.setExternal([running: external()])
        XCTAssertEqual(store.totalDuration(for: running), 3_900, accuracy: 0.001)
    }

    func testCarriedTimeIsIgnoredWithExternal() {
        let store = store(), id = UUID()
        for index in 0...PlaySessionStore.maxSessions {
            let start = TimeInterval(index * 10)
            session(store, id, from: start, to: start + 5)
        }
        XCTAssertFalse(store.carried.isEmpty)
        now = Date(timeIntervalSince1970: 3_000)
        store.setExternal([id: external(since: 2_002)])
        XCTAssertEqual(store.totalDuration(for: id), 3_603, accuracy: 0.001)
    }

    func testLastPlayedIsTheLaterOfBoth() {
        let store = store(), id = UUID()
        session(store, id, from: 1_100, to: 1_400)
        store.setExternal([id: external(lastPlayed: 2_000)])
        XCTAssertEqual(store.lastPlayed(for: id), Date(timeIntervalSince1970: 2_000))
        store.setExternal([id: external(lastPlayed: 900)])
        XCTAssertEqual(store.lastPlayed(for: id), Date(timeIntervalSince1970: 1_100))
    }

    // Sessions trimmed out of the recent list after Steam's value was seen still count until Steam moves on.
    func testTrimmedSessionsAfterSinceStillCount() {
        let store = store(), id = UUID()
        store.setExternal([id: external(since: 0)])
        for index in 0...PlaySessionStore.maxSessions {
            let start = TimeInterval(10 + index * 10)
            session(store, id, from: start, to: start + 5)
        }
        XCTAssertFalse(store.carried.isEmpty)
        let sessionsTotal = TimeInterval(PlaySessionStore.maxSessions + 1) * 5
        XCTAssertEqual(store.totalDuration(for: id), 3_600 + sessionsTotal, accuracy: 0.001)

        let reloaded = PlaySessionStore(fileURL: url, now: { [unowned self] in self.now })
        reloaded.setExternal([id: external(since: 0)])
        XCTAssertEqual(reloaded.totalDuration(for: id), 3_600 + sessionsTotal, accuracy: 0.001)

        store.setExternal([id: external(7_200, since: 5_000)])
        XCTAssertEqual(store.totalDuration(for: id), 7_200, accuracy: 0.001, "Steam's new value covers them")
    }

    func testTrimmedStraddlingSessionCarriesOnlyItsPartAfterSince() {
        let store = store(), id = UUID()
        store.setExternal([id: external(since: 3)])
        session(store, id, from: 0, to: 10)
        for index in 0..<PlaySessionStore.maxSessions {
            let start = TimeInterval(100 + index * 10)
            session(store, id, from: start, to: start + 5)
        }
        XCTAssertEqual(store.carried[id]?.duration, 10)
        XCTAssertEqual(store.totalDuration(for: id), 3_600 + 7 + TimeInterval(PlaySessionStore.maxSessions) * 5, accuracy: 0.001)
    }

    func testTotalWithAGivenExternalIgnoresThePublishedOne() {
        let store = store(), id = UUID()
        session(store, id, from: 1_100, to: 1_400)
        store.setExternal([id: external(10)])
        XCTAssertEqual(store.totalDuration(for: id, with: external()), 3_900, accuracy: 0.001)
        XCTAssertEqual(store.totalDuration(for: id, with: nil), 300, accuracy: 0.001)
    }

    // While Steam's totals are hidden (source off, other account, launch), trimming still keeps its part.
    func testTrimWhileTotalsAreHiddenKeepsThePartAfterTheKnownValue() {
        let store = store(), id = UUID()
        store.setTrimReferences([id: Date(timeIntervalSince1970: 0)])
        store.setExternal([:])
        for index in 0...PlaySessionStore.maxSessions {
            let start = TimeInterval(10 + index * 10)
            session(store, id, from: start, to: start + 5)
        }
        store.setExternal([id: external(since: 0)])
        XCTAssertEqual(store.totalDuration(for: id), 3_600 + TimeInterval(PlaySessionStore.maxSessions + 1) * 5, accuracy: 0.001)
    }

    func testOlderTotalsFileWithoutExternalFieldsStillLoads() throws {
        let id = UUID()
        let json = #"[{"gameID":"\#(id.uuidString)","playtime":{"duration":120,"lastPlayed":0}}]"#
        let probe = PlaySessionStore(fileURL: url, now: { [unowned self] in self.now })
        try Data(json.utf8).write(to: probe.totalsURL)
        let loaded = PlaySessionStore(fileURL: url, now: { [unowned self] in self.now })
        XCTAssertNil(loaded.loadError)
        XCTAssertEqual(loaded.carried[id], CarriedPlaytime(duration: 120, lastPlayed: Date(timeIntervalSinceReferenceDate: 0)))
    }

    func testAGameFoundAlreadyRunningIsNotAnnounced() {
        let store = store(), id = UUID()
        var started: [UUID] = []
        store.onStart = { started.append($0) }
        XCTAssertTrue(store.start(gameID: id, sourceID: "steam-440", announces: false))
        XCTAssertTrue(store.isRunning(gameID: id))
        XCTAssertEqual(started, [])
    }

    func testStartsAreAnnouncedOnce() {
        let store = store(), id = UUID()
        var started: [UUID] = []
        store.onStart = { started.append($0) }
        store.start(gameID: id, sourceID: "steam-440")
        store.start(gameID: id, sourceID: "steam-440")
        let nx = game()
        store.start(for: nx)
        XCTAssertEqual(started, [id, nx.id])
    }
}
