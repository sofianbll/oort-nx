import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// Characterization of a Switch game's state at rest: every combination of what the catalog records and what the disk
/// and the cloud say, compared with the rules as they were on main 95c9117f (`MainRules`, a frozen copy). A difference
/// is a change a player would see: it fails here first.
final class GameLifecycleTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("oort-lifecycle-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("synthetic".utf8).write(to: folder.appendingPathComponent("Here.nsp"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    enum Sources: CaseIterable { case none, here, missing }
    enum Work: CaseIterable { case none, porting, queued }

    struct Facts: CustomStringConvertible {
        var game: PortedGame
        var sources: Sources
        var work: Work
        var fetches: Bool
        var description: String {
            "\(game.status) app=\(game.url.pathExtension == "app") failure=\(String(describing: game.portingFailure)) "
                + "sources=\(sources) cloudImport=\(String(describing: game.cloudImportPending)) work=\(work) fetches=\(fetches)"
        }
    }

    static let statuses: [GameStatus] = [.notBuilt, .building, .built, .builtSourcesMissing, .failed, .cancelled, .needsRebuild, .appMissing]

    /// 8 statuses × 2 locations × 3 failures × 3 sources × 2 cloud imports × 3 works × 2 = 1 728 cases.
    func matrix() -> [Facts] {
        var all: [Facts] = []
        for status in Self.statuses {
            for app in [true, false] {
                for failure in [nil, PortingFailure.failed, .cancelled] {
                    for sources in Sources.allCases {
                        for cloudImport in [nil, true] as [Bool?] {
                            for work in Work.allCases {
                                for fetches in [false, true] {
                                    var game = PortedGame(name: "Synthetic", url: folder.appendingPathComponent(app ? "Synthetic.app" : "Workspace"),
                                                          platform: .macApp, sizeBytes: 0, modificationDate: .distantPast)
                                    game.status = status
                                    game.portingFailure = failure
                                    game.cloudImportPending = cloudImport
                                    switch sources {
                                    case .none: break
                                    case .here: game.sources = [GameFileItem(url: folder.appendingPathComponent("Here.nsp"), kind: .base, sizeBytes: 1)]
                                    case .missing: game.sources = [GameFileItem(url: folder.appendingPathComponent("Gone.nsp"), kind: .base, sizeBytes: 1)]
                                    }
                                    all.append(Facts(game: game, sources: sources, work: work, fetches: fetches))
                                }
                            }
                        }
                    }
                }
            }
        }
        return all
    }

    private func livePills(_ facts: Facts) -> PortingPills {
        PortingPills.make(game: facts.game, portingGameID: facts.work == .porting ? facts.game.id : nil,
                          queued: facts.work == .queued, fetchesSources: facts.fetches)
    }

    func testTheMatrixCoversEveryCase() {
        XCTAssertEqual(matrix().count, 1_728)
    }

    func testPillsAndTheMissingReasonMatchMain() {
        for facts in matrix() {
            let here = GameResourceState.sourcesAvailable(for: facts.game)
            XCTAssertEqual(here, facts.sources == .here, "\(facts)")
            XCTAssertEqual(livePills(facts), MainRules.pills(facts, here: here), "\(facts)")
            XCTAssertEqual(GameResourceState.unavailableReason(for: facts.game), MainRules.unavailableReason(facts.game, here: here), "\(facts)")
        }
    }

    /// Spotlight (and every caller of `AppViewModel.primaryStep`) and Details wrote the main button's rule twice; on main
    /// the two agree on every case, so one rule can replace both without a change on screen.
    func testSpotlightAndDetailsMainButtonsAgreeOnMain() {
        for facts in matrix() {
            let here = GameResourceState.sourcesAvailable(for: facts.game)
            let pills = MainRules.pills(facts, here: here)
            XCTAssertEqual(MainRules.spotlightPrimary(facts, here: here, pills: pills),
                           MainRules.detailsPrimary(facts, here: here, pills: pills), "\(facts)")
        }
    }
}

/// The rules as they were on main 95c9117f, copied without change: `PortingPills.make`,
/// `GameResourceState.unavailableReason(for:)`, `GamePrimaryStep.decide` as Spotlight and `AppViewModel.primaryStep`
/// called it, and `DetailsTopBlock.primaryTitle`. Only the test reads them.
enum MainRules {
    static func unavailableReason(_ game: PortedGame, here: Bool) -> GameUnavailableReason? {
        if game.isPlayableLocally { return nil }
        if game.cloudImportPending == true && game.sources.isEmpty { return .sourcesMissing }
        if game.status == .appMissing { return here ? nil : .appMissing }
        if !game.sources.isEmpty, !here { return .sourcesMissing }
        return nil
    }

    static func pills(_ facts: GameLifecycleTests.Facts, here: Bool) -> PortingPills {
        if facts.work == .porting { return .porting }
        if facts.work == .queued { return .queued }
        if !facts.fetches, let reason = unavailableReason(facts.game, here: here) { return .unavailable(reason) }
        guard let failure = facts.game.portingFailure else { return .normal }
        return facts.game.isPlayableLocally ? .normalAfterFailure(failure) : .failed(failure)
    }

    static func decide(unavailable: Bool, playable: Bool, sourcesAvailable: Bool) -> GamePrimaryStep {
        if unavailable { return .attachSources }
        if playable { return .play }
        return sourcesAvailable ? .build : .attachSources
    }

    static func spotlightPrimary(_ facts: GameLifecycleTests.Facts, here: Bool, pills: PortingPills) -> GamePrimaryStep {
        decide(unavailable: pills.unavailableReason != nil, playable: facts.game.isPlayableLocally,
               sourcesAvailable: facts.fetches || here)
    }

    static func detailsPrimary(_ facts: GameLifecycleTests.Facts, here: Bool, pills: PortingPills) -> GamePrimaryStep {
        if facts.game.isPlayableLocally { return .play }
        if pills.unavailableReason != nil || (!here && !facts.fetches) { return .attachSources }
        return .build
    }
}
