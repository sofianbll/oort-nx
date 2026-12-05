import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class GameResourceStateTests: XCTestCase {
    private func game(_ status: GameStatus, app: Bool = true) -> PortedGame {
        var result = PortedGame(name: "Synthetic", url: URL(fileURLWithPath: app ? "/Applications/Synthetic.app" : "/workspace/Synthetic"),
                                platform: .macApp, sizeBytes: 0, modificationDate: .distantPast)
        result.status = status
        return result
    }

    func testMissingInstalledAppIsUnavailableAndRestoresWhenPresentAgain() {
        var existing = game(.built)
        existing.status = GameResourceState.reconciledStatus(for: existing, appExists: false, sourcesAvailable: false)
        XCTAssertEqual(existing.status, .appMissing)
        let presentation = GameDetailPresentation(game: existing, metadata: nil, totalPlaytime: 0, lastPlayed: nil)
        XCTAssertFalse(presentation.canPlay)
        XCTAssertTrue(presentation.sourcesDetached)
        XCTAssertEqual(GameResourceState.unavailableReason(for: existing), .appMissing)
        XCTAssertEqual(PortingPills.make(game: existing, portingGameID: nil), .unavailable(.appMissing))
        existing.status = GameResourceState.reconciledStatus(for: existing, appExists: true, sourcesAvailable: false)
        XCTAssertEqual(existing.status, .builtSourcesMissing)
        XCTAssertTrue(existing.isPlayableLocally)
        XCTAssertNil(GameResourceState.unavailableReason(for: existing))
    }

    func testUnbuiltWorkspaceDoesNotBecomeMissingApp() {
        let unbuilt = game(.notBuilt, app: false)
        XCTAssertEqual(GameResourceState.reconciledStatus(for: unbuilt, appExists: false, sourcesAvailable: false), .notBuilt)
        var old = game(.appMissing, app: false)
        XCTAssertEqual(GameResourceState.reconciledStatus(for: old, appExists: false, sourcesAvailable: false), .notBuilt)
        old.portingFailure = .failed
        XCTAssertEqual(GameResourceState.reconciledStatus(for: old, appExists: false, sourcesAvailable: true), .failed)
    }

    func testRefreshPreservesActiveBuild() {
        let building = game(.building)
        XCTAssertEqual(GameResourceState.reconciledStatus(for: building, appExists: false, sourcesAvailable: false), .building)
    }

    func testPhysicalSourcesControlRebuildWithoutBlockingExistingApp() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("NX-Source-\(UUID()).nsp")
        defer { try? FileManager.default.removeItem(at: source) }
        var pending = game(.notBuilt, app: false)
        pending.sources = [GameFileItem(url: source, kind: .base, sizeBytes: 1)]
        XCTAssertEqual(GameResourceState.unavailableReason(for: pending), .sourcesMissing)
        XCTAssertEqual(PortingPills.make(game: pending, portingGameID: nil), .unavailable(.sourcesMissing))
        try Data("synthetic".utf8).write(to: source)
        XCTAssertTrue(GameResourceState.sourcesAvailable(for: pending))
        XCTAssertNil(GameResourceState.unavailableReason(for: pending))
        XCTAssertEqual(PortingPills.make(game: pending, portingGameID: nil), .normal)
        try FileManager.default.removeItem(at: source)
        pending.url = URL(fileURLWithPath: "/Applications/Synthetic.app")
        pending.status = .builtSourcesMissing
        XCTAssertTrue(pending.isPlayableLocally)
        XCTAssertNil(GameResourceState.unavailableReason(for: pending))
    }

    func testRemovedAppMessageTakesPriorityOverPreviousRebuildFailure() {
        var missing = game(.appMissing)
        missing.portingFailure = .failed
        XCTAssertEqual(PortingPills.make(game: missing, portingGameID: nil), .unavailable(.appMissing))
    }

    /// A cleaned-up disk removed the app but kept the game files: Build makes it again, the game is not unavailable.
    func testMissingAppWithGameFilesHereOffersBuild() throws {
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("NX-Source-\(UUID()).nsp")
        defer { try? FileManager.default.removeItem(at: source) }
        try Data("synthetic".utf8).write(to: source)
        var removed = game(.built)
        removed.sources = [GameFileItem(url: source, kind: .base, sizeBytes: 1)]
        removed.status = GameResourceState.reconciledStatus(for: removed, appExists: false, sourcesAvailable: true)
        XCTAssertEqual(removed.status, .appMissing)
        XCTAssertFalse(removed.isPlayableLocally)

        XCTAssertNil(GameResourceState.unavailableReason(for: removed))
        XCTAssertEqual(PortingPills.make(game: removed, portingGameID: nil), .normal)
        let presentation = GameDetailPresentation(game: removed, metadata: nil, totalPlaytime: 0, lastPlayed: nil)
        XCTAssertFalse(presentation.canPlay)
        XCTAssertTrue(presentation.canRebuild)
        XCTAssertEqual(GamePrimaryStep.decide(unavailable: false, playable: removed.isPlayableLocally,
                                              sourcesAvailable: GameResourceState.sourcesAvailable(for: removed)), .build)
        let english = AppLocale(language: .english, region: "US")
        XCTAssertEqual(GameResourceState.missingAppNote(for: removed, context: english), "App not found · Game files on this Mac")

        // A failed rebuild after the removal keeps Try again, which builds from the same files.
        removed.portingFailure = .failed
        XCTAssertEqual(PortingPills.make(game: removed, portingGameID: nil), .failed(.failed))

        // The files leave too: nothing can make the app again, so the game is unavailable.
        removed.portingFailure = nil
        try FileManager.default.removeItem(at: source)
        XCTAssertEqual(GameResourceState.unavailableReason(for: removed), .appMissing)
        XCTAssertEqual(PortingPills.make(game: removed, portingGameID: nil), .unavailable(.appMissing))
        XCTAssertEqual(GameResourceState.missingAppNote(for: removed, context: english), "App not found")
    }

    /// Unavailable says what to do, not only what is wrong.
    func testUnavailableReasonsNameTheNextStep() {
        let english = AppLocale(language: .english, region: "US")
        let old = L10n.context
        defer { L10n.setContext(old) }
        L10n.setContext(english)
        XCTAssertEqual(GameUnavailableReason.appMissing.detail,
                       "Put the app back in its folder or find your game files in Options → Edit details")
        XCTAssertEqual(GameUnavailableReason.sourcesMissing.detail, "Find your game files in Options → Edit details")
        XCTAssertNil(GameResourceState.missingAppNote(for: game(.built), context: english))
        XCTAssertNil(GameResourceState.missingAppNote(for: game(.notBuilt, app: false), context: english))
    }
}
