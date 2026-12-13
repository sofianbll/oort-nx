import XCTest
@testable import OortLibrary

final class PlayEngineTests: XCTestCase {
    @MainActor func testRegisteringAThirdAdapterDoesNotChangeThePlayCaller() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let steam = FixtureAdapter(source: .steam, acceptance: .handedOff)
        let native = FixtureAdapter(source: .init(rawValue: "nxnative"), acceptance: .gameOpened)
        let third = FixtureAdapter(source: .init(rawValue: "fixture"), acceptance: .gameOpened)
        let profile = PlayProfile(id: UUID(), isGuest: true, blocksPlay: false)
        let record = FixtureRecord()
        let target = PlayTarget(game: .init(record: record, personalizationKey: "fixture"), sourceEnabled: true)
        let original = PlayEngine([steam, native], directory: directory)
        XCTAssertEqual(original.availability(of: target), .unavailable(.unsupportedSource))
        XCTAssertEqual(original.play(target, profile: profile, request: RequestID(UUID())).admission, .refused(.unsupportedSource))

        let extended = PlayEngine([steam, native, third], directory: directory)
        let request = RequestID(UUID())
        var events: [PlayFact] = []
        XCTAssertEqual(extended.availability(of: target), .available)
        let received = extended.play(target, profile: profile, request: request, observe: { events.append($0) })
        XCTAssertEqual(received.admission, .accepted(.gameOpened))
        XCTAssertEqual(extended.play(target, profile: profile, request: request), received)
        let persisted = await third.waiting?.backedByJournal()
        XCTAssertEqual(persisted, true)
        let restarted = PlayEngine([steam, native, third], directory: directory)
        var replayed: [PlayFact] = []
        XCTAssertEqual(restarted.play(target, profile: profile, request: request, observe: { replayed.append($0) }), received)
        XCTAssertEqual(replayed, events)
        XCTAssertEqual(third.gameID, record.id)
        XCTAssertEqual(third.installation, "fixture-installation")
        XCTAssertEqual(third.profile, profile)
        XCTAssertEqual(events.map(\.event), [.ready, .exited])
        XCTAssertEqual(events.map(\.sequence), [1, 2])
        XCTAssertNil(steam.gameID)
        XCTAssertNil(native.gameID)

        let disabled = PlayTarget(game: target.game, sourceEnabled: false)
        XCTAssertEqual(extended.play(disabled, profile: profile, request: request).admission, .refused(.stale))
        XCTAssertEqual(extended.play(disabled, profile: profile, request: RequestID(UUID())).admission, .refused(.sourceDisabled))
        XCTAssertEqual(extended.play(nil, profile: profile, request: RequestID(UUID())).admission, .refused(.missingTarget))
        XCTAssertEqual(third.attempts, 1, "The fake starts only a usable installation.")

        var steamGame = SteamCatalogGame(appID: 42, name: "Steam fixture")
        steamGame.hasBeenRecognized = true
        let library = URL(fileURLWithPath: "/fixture/Steam")
        let content = library.appendingPathComponent("steamapps/common/Fixture")
        let app = content.appendingPathComponent("Fixture.app")
        let application = CatalogNativeApplication(NativeMacApplication(
            url: app, executableURL: app.appendingPathComponent("Contents/MacOS/Fixture"),
            bundleIdentifier: "test.fixture", name: "Fixture", architectures: [.arm64],
            isDeclaredGame: true, fileObservations: []))
        let installation = SteamCatalogInstallation(libraryURL: library, contentURL: content,
                                                    applications: [application], availability: .available)
        steamGame.installations = [installation]
        let steamTarget = PlayTarget(game: .init(steam: steamGame), sourceEnabled: true)
        XCTAssertEqual(extended.play(steamTarget, profile: profile, request: RequestID(UUID())).admission, .accepted(.handedOff))

        steamGame.installations.append(.init(libraryURL: library, contentURL: content.appendingPathComponent("Other"),
                                            applications: [application], availability: .available))
        let ambiguous = PlayTarget(game: .init(steam: steamGame), sourceEnabled: true)
        XCTAssertEqual(extended.play(ambiguous, profile: profile, request: RequestID(UUID())).admission, .refused(.installationNeedsReview))
        XCTAssertNil(ambiguous.installation)
        XCTAssertEqual(steam.attempts, 1)
    }

    @MainActor func testInterruptedHandoffCannotBeResubmittedByEitherAlias() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let adapter = FixtureAdapter(source: FixtureRecord.integration, acceptance: .pending)
        let original = PlayEngine([adapter], directory: directory)
        let target = PlayTarget(game: .init(record: FixtureRecord(), personalizationKey: "one"), sourceEnabled: true)
        let alias = PlayTarget(game: .init(record: FixtureRecord(), personalizationKey: "two"), sourceEnabled: true)
        let profile = PlayProfile(id: nil, isGuest: false, blocksPlay: false)
        let request = RequestID(UUID())
        let received = original.play(target, profile: profile, request: request)
        XCTAssertEqual(received.admission, .accepted(.pending))
        let reserved = await adapter.submission?.value
        XCTAssertEqual(reserved, .accepted(.handedOff))
        XCTAssertEqual(original.play(target, profile: profile, request: request), received)
        XCTAssertEqual(original.play(alias, profile: profile, request: RequestID(UUID())).admission, .refused(.outcomeUnknown))
        let restarted = PlayEngine([adapter], directory: directory)
        XCTAssertEqual(restarted.play(target, profile: profile, request: request).admission, .refused(.outcomeUnknown))
        XCTAssertEqual(restarted.play(alias, profile: profile, request: RequestID(UUID())).admission, .refused(.outcomeUnknown))
        XCTAssertEqual(adapter.attempts, 1)
    }

    // Two Play gestures must not both hand off the same app or leave the winning handoff unprotected.
    @MainActor func testCompetingRequestsOnlyOneClaimsTheSameScope() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) } // ignored: a temporary folder
        let adapter = FixtureAdapter(source: FixtureRecord.integration, acceptance: .pending)
        let engine = PlayEngine([adapter], directory: directory)
        let target = PlayTarget(game: .init(record: FixtureRecord(), personalizationKey: "one"), sourceEnabled: true)
        let alias = PlayTarget(game: .init(record: FixtureRecord(), personalizationKey: "two"), sourceEnabled: true)
        let profile = PlayProfile(id: nil, isGuest: false, blocksPlay: false)
        let first = RequestID(UUID()), second = RequestID(UUID())

        // Both admissions run on the main actor before either submission task can start.
        XCTAssertEqual(engine.play(target, profile: profile, request: first).admission, .accepted(.pending))
        let firstSubmission = try XCTUnwrap(adapter.submission)
        XCTAssertEqual(engine.play(alias, profile: profile, request: second).admission, .accepted(.pending))
        let secondSubmission = try XCTUnwrap(adapter.submission)
        let outcomes = [await firstSubmission.value, await secondSubmission.value]

        XCTAssertEqual(outcomes.filter { $0 == .accepted(.handedOff) }.count, 1)
        XCTAssertEqual(outcomes.filter { $0 == .refused(.outcomeUnknown) }.count, 1)
        let winner = outcomes[0] == .accepted(.handedOff) ? first : second
        let held = directory.appendingPathComponent("fixture-app.held")
        XCTAssertEqual(try Data(contentsOf: held), Data(winner.id.uuidString.utf8))
    }

    @MainActor func testOrphanedHandoffIsReleasedAtLaunchSoPlayIsNoLongerRefused() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) } // ignored: a temporary folder
        let adapter = FixtureAdapter(source: FixtureRecord.integration, acceptance: .pending)
        let target = PlayTarget(game: .init(record: FixtureRecord(), personalizationKey: "one"), sourceEnabled: true)
        let profile = PlayProfile(id: nil, isGuest: false, blocksPlay: false)
        let crashed = PlayEngine([adapter], directory: directory)
        _ = crashed.play(target, profile: profile, request: RequestID(UUID()))
        let reserved = await adapter.submission?.value
        XCTAssertEqual(reserved, .accepted(.handedOff))
        let restarted = PlayEngine([adapter], directory: directory)
        XCTAssertEqual(restarted.play(target, profile: profile, request: RequestID(UUID())).admission, .refused(.outcomeUnknown))

        let later = Date().addingTimeInterval(60)
        XCTAssertEqual(PlayEngine.releaseOrphanedHandoffs(running: [], launchedBefore: later, directory: directory), ["fixture-app"])
        XCTAssertEqual(restarted.play(target, profile: profile, request: RequestID(UUID())).admission, .accepted(.pending))
    }

    func testReleaseKeepsRunningFreshUnreadableAndUnexpectedLocksAndRequests() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) } // ignored: a temporary folder
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let uuid = Data(UUID().uuidString.utf8)
        func put(_ name: String, _ bytes: Data) throws { try bytes.write(to: directory.appendingPathComponent(name)) }
        try put("running.held", uuid)
        try put("fresh.held", uuid)
        try put("oversized.held", Data(repeating: 97, count: 200))
        try put("garbage.held", Data("not a request".utf8))
        try put("Bad Name.held", uuid)
        try put("orphan.held", uuid)
        let request = directory.appendingPathComponent(UUID().uuidString + ".json")
        try Data("{}".utf8).write(to: request)
        let old = Date().addingTimeInterval(-3600)
        for name in ["running", "oversized", "garbage", "orphan", "Bad Name"] {
            try FileManager.default.setAttributes([.modificationDate: old],
                                                  ofItemAtPath: directory.appendingPathComponent(name + ".held").path)
        }
        var kept: Set<String> = ["running.held", "fresh.held", "oversized.held", "garbage.held", "Bad Name.held",
                                 request.lastPathComponent]
        // An unreadable lock, where the system can make one: Windows has no permission that stops its owner reading.
        let denied = directory.appendingPathComponent("denied.held")
        try put("denied.held", uuid)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: denied.path)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: denied.path)
        if FileManager.default.isReadableFile(atPath: denied.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: denied.path)
            try FileManager.default.removeItem(at: denied)
        } else {
            kept.insert("denied.held")
        }
        let cutoff = Date().addingTimeInterval(-60)

        let removed = PlayEngine.releaseOrphanedHandoffs(running: ["running"], launchedBefore: cutoff, directory: directory)

        XCTAssertEqual(removed, ["orphan"])
        let names = Set(try FileManager.default.contentsOfDirectory(atPath: directory.path))
        XCTAssertEqual(names, kept)
    }

    func testReleaseWithoutDirectoryDoesNothing() {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        XCTAssertEqual(PlayEngine.releaseOrphanedHandoffs(running: [], launchedBefore: Date(), directory: directory), [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
    }
}

@MainActor private final class FixtureAdapter: PlayAdapter {
    let source: CatalogIntegration
    let acceptance: PlayAcceptance
    var gameID: UUID?
    var installation: String?
    var profile: PlayProfile?
    var attempts = 0
    var waiting: PlayGesture?
    var submission: Task<PlayResult, Never>?

    init(source: CatalogIntegration, acceptance: PlayAcceptance) {
        self.source = source
        self.acceptance = acceptance
    }

    func availability(of target: PlayTarget) -> PlayAvailability { target.installationAvailability }

    func admit(_ target: PlayTarget, profile: PlayProfile, gesture: PlayGesture) -> PlayResult {
        if case .unavailable(let reason) = availability(of: target) { return .refused(reason) }
        if acceptance == .pending {
            if gesture.hasUnsettledHandoff("fixture-app") { return .refused(.outcomeUnknown) }
            submission = Task {
                if let refusal = await gesture.reserve("fixture-app") { return .refused(refusal) }
                return .accepted(.handedOff)
            }
        }
        waiting = gesture
        attempts += 1
        gameID = target.game.id
        installation = target.installation?.id
        self.profile = profile
        if acceptance != .pending {
            gesture.emit(.ready)
            gesture.emit(.exited)
        }
        return .accepted(acceptance)
    }
}

private struct FixtureRecord: CatalogSourceRecord {
    static let integration = CatalogIntegration(rawValue: "fixture")
    var id = UUID()
    var name = "Fixture"
    var isFavorite = false
    var isHidden = false
    var isInstalledForLibrary: Bool { true }
    var librarySearchTerms: [String] { [] }

    func validateRecord(personalizationKey: String) throws {}

    func presence(sourceEnabled: Bool) -> CatalogRecordPresence {
        .init(requiresReview: false, isDownloading: false, isListedNormally: sourceEnabled,
              launchTarget: nil, installations: [
                .init(id: "fixture-installation", contentURL: URL(fileURLWithPath: "/fixture"),
                      applicationURL: nil, executableURL: nil, bundleIdentifier: nil, availability: .available, size: .unknown)
              ])
    }
}
