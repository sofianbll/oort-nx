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

    private func lifecycle(_ facts: Facts) -> GameLifecycle {
        GameLifecycle.observing(facts.game, fetchesSources: facts.fetches,
                                work: facts.work == .porting ? .porting : facts.work == .queued ? .queued : nil)
    }

    /// The one computation gives, on every case, the pills and the main button the old rules gave.
    func testTheLifecycleGivesThePillsAndTheMainButtonOfMain() {
        for facts in matrix() {
            let here = GameResourceState.sourcesAvailable(for: facts.game)
            let state = lifecycle(facts)
            let pills = MainRules.pills(facts, here: here)
            XCTAssertEqual(state.pills, pills, "\(facts)")
            XCTAssertEqual(state.primary, MainRules.spotlightPrimary(facts, here: here, pills: pills), "\(facts)")
            XCTAssertEqual(GameLifecycle(game: facts.game, filesHere: here, fetchesSources: facts.fetches,
                                         work: facts.work == .porting ? .porting : facts.work == .queued ? .queued : nil), state, "\(facts)")
        }
    }

    /// Every state but Archived and Unreachable (not produced yet) comes out of the matrix.
    func testTheMatrixReachesEveryState() {
        var seen = Set<String>()
        for facts in matrix() {
            switch lifecycle(facts) {
            case .ready(.none): seen.insert("ready")
            case .ready(.some(_)): seen.insert("ready after a failure")
            case .toBuild: seen.insert("to build")
            case .notFound(.app): seen.insert("app not found")
            case .notFound(.files): seen.insert("files not found")
            case .notFound(.nothingAttached): seen.insert("nothing attached")
            case .failed(_, filesReachable: true): seen.insert("failed, can build")
            case .failed(_, filesReachable: false): seen.insert("failed, cannot build")
            case .working(.porting, _): seen.insert("porting")
            case .working(.queued, _): seen.insert("queued")
            }
        }
        XCTAssertEqual(seen.count, 10, "\(seen.sorted())")
    }

    private func game(_ status: GameStatus, app: Bool = true) -> PortedGame {
        var game = PortedGame(name: "Synthetic", url: folder.appendingPathComponent(app ? "Synthetic.app" : "Workspace"),
                              platform: .macApp, sizeBytes: 0, modificationDate: .distantPast)
        game.status = status
        return game
    }

    private var here: GameFileItem { GameFileItem(url: folder.appendingPathComponent("Here.nsp"), kind: .base, sizeBytes: 1) }

    /// The cases of the library audit (05/12), named.
    func testTheAuditCases() {
        // A "ghost" entry: never built, no game files attached. Not found; the button attaches the sources.
        XCTAssertEqual(GameLifecycle.observing(game(.notBuilt, app: false)), .notFound(.nothingAttached))
        XCTAssertEqual(GameLifecycle.observing(game(.notBuilt, app: false)).primary, .attachSources)
        // The app was removed by a disk cleanup and the game files are still here (B1, B3): To build, not unavailable.
        var removed = game(.appMissing)
        removed.sources = [here]
        XCTAssertEqual(GameLifecycle.observing(removed), .toBuild)
        XCTAssertEqual(GameLifecycle.observing(removed).primary, .build)
        // The same without the game files: Not found, what is missing is the app.
        removed.sources = []
        XCTAssertEqual(GameLifecycle.observing(removed), .notFound(.app))
        // A failed rebuild over an app that still plays: Ready, with the failure noted.
        var rebuilt = game(.built)
        rebuilt.portingFailure = .failed
        XCTAssertEqual(GameLifecycle.observing(rebuilt), .ready(lastFailure: .failed))
        // A failed first build with the game files here (B2): the failure shows, Try again builds.
        var first = game(.notBuilt, app: false)
        first.sources = [here]
        first.portingFailure = .failed
        XCTAssertEqual(GameLifecycle.observing(first), .failed(.failed, filesReachable: true))
        // Only the cloud knows the game files: Not found here, and To build when Build can fetch them.
        var cloud = game(.notBuilt, app: false)
        cloud.cloudImportPending = true
        XCTAssertEqual(GameLifecycle.observing(cloud), .notFound(.files))
        XCTAssertEqual(GameLifecycle.observing(cloud, fetchesSources: true), .toBuild)
        // In the queue, the main button still says what the game will need.
        XCTAssertEqual(GameLifecycle.observing(removed, work: .queued), .working(.queued, resting: .notFound(.app)))
        XCTAssertEqual(GameLifecycle.observing(removed, work: .queued).pills, .queued)
    }

    /// A game whose app plays never touches the disk to decide its main button.
    func testAPlayableGameDoesNotReadTheDisk() {
        var reads = 0
        let state = GameLifecycle(game: game(.built), filesHere: { reads += 1; return false }())
        XCTAssertEqual(state.primary, .play)
        XCTAssertEqual(reads, 0)
    }

    /// An unbuilt game with its files here asks the disk once, however many rules need the answer.
    func testTheDiskIsReadAtMostOnce() {
        var reads = 0
        var unbuilt = game(.notBuilt, app: false)
        unbuilt.sources = [here]
        XCTAssertEqual(GameLifecycle(game: unbuilt, filesHere: { reads += 1; return true }()), .toBuild)
        XCTAssertEqual(reads, 1)
    }

    /// Porting and the queue show their pills without a look at the disk (a sleeping drive would hold the view).
    func testPillsOfAGameAtWorkDoNotReadTheDisk() {
        var gone = game(.notBuilt, app: false)
        gone.sources = [GameFileItem(url: folder.appendingPathComponent("Gone.nsp"), kind: .base, sizeBytes: 1)]
        XCTAssertEqual(GameLifecycle.pills(of: gone, work: .porting), .porting)
        XCTAssertEqual(GameLifecycle.pills(of: gone, work: .queued), .queued)
        XCTAssertEqual(GameLifecycle.pills(of: gone), .unavailable(.sourcesMissing))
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
