import XCTest
@testable import OortLibrary

/// Identify the game: what is asked and when, and the link a player keeps, corrects and takes back.
@MainActor final class GameMatchTests: XCTestCase {
    /// Counts what is asked; an answer comes only when the test gives it, even to a search given up meanwhile.
    @MainActor private final class Service {
        var asked: [String] = []
        private var waiting: [CheckedContinuation<Result<[GameMatchCandidate], GameMatchIssue>, Never>] = []
        func search(_ source: GameMatchSource, _ title: String) async throws(GameMatchIssue) -> [GameMatchCandidate] {
            asked.append("\(source.name): \(title)")
            return try await withCheckedContinuation { waiting.append($0) }.get()
        }
        func answer(_ result: Result<[GameMatchCandidate], GameMatchIssue>) async {
            for _ in 0..<100 where waiting.isEmpty { await Task.yield() }
            guard !waiting.isEmpty else { return XCTFail("No source was asked") }
            waiting.removeFirst().resume(returning: result)
            for _ in 0..<20 { await Task.yield() }
        }
    }

    private let tile = UUID()
    private func match(_ id: Int = 1, _ source: GameMatchSource = .launchBox, platform: String = "Apple Mac OS") -> GameMatch {
        .init(source: source, page: URL(string: "https://gamesdb.launchbox-app.com/games/details/\(id)-paper-racer")!,
              title: "Paper Racer", platform: platform)
    }
    private func candidate(_ id: Int = 1, platform: String = "Apple Mac OS") -> GameMatchCandidate {
        .init(match: match(id, platform: platform), releaseDate: "2024-06-14", studio: "Studio")
    }
    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testNothingIsAskedBeforeSearchThenOnlyTheChosenSource() async {
        let service = Service(), screen = IdentifyGame(title: "Paper Racer", search: service.search)
        screen.choose(.theGamesDB)
        screen.title = " Paper Racer 2 "
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(service.asked, [])
        screen.move(to: .search)
        screen.start()
        screen.start()
        await service.answer(.success([candidate()]))
        XCTAssertEqual(service.asked, ["TheGamesDB: Paper Racer 2"])
        XCTAssertEqual(screen.state, .found([candidate()]))
        XCTAssertEqual(screen.focus, .result(0))
    }

    func testAnAnswerAfterCancelOrAnotherSourceIsDropped() async {
        let service = Service(), screen = IdentifyGame(title: "Paper Racer", search: service.search)
        screen.start()
        XCTAssertEqual(screen.rows.last, .stop)
        screen.cancel()
        await service.answer(.success([candidate()]))
        XCTAssertEqual(screen.state, .ready)
        screen.start()
        screen.choose(.igdb)
        await service.answer(.success([candidate()]))
        XCTAssertEqual(screen.state, .ready)
        XCTAssertEqual(service.asked.count, 2)
    }

    func testEveryMessageLeadsSomewhere() async {
        let service = Service(), screen = IdentifyGame(title: "Paper Racer", search: service.search)
        let cases: [(Result<[GameMatchCandidate], GameMatchIssue>, GameMatchIssue, IdentifyGame.Row)] = [
            (.success([]), .notFound, .editTitle), (.failure(.unavailable), .unavailable, .otherSource), (.failure(.limited), .limited, .otherSource),
        ]
        for (result, issue, way) in cases {
            screen.move(to: .search)
            screen.start()
            await service.answer(result)
            XCTAssertEqual(screen.state, .failed(issue))
            XCTAssertEqual(screen.focus, way)
        }
        screen.showOtherSource()
        XCTAssertEqual(screen.focus, .source(.theGamesDB))
        XCTAssertEqual(screen.source, .launchBox, "Seeing another source does not choose it")
        screen.title = "  "
        XCTAssertFalse(screen.canSearch)
    }

    func testAWindowsPageNeverGivesItsDate() async {
        XCTAssertNil(candidate(platform: "Windows").releaseDate)
        XCTAssertNil(candidate(platform: "PC").releaseDate)
        XCTAssertEqual(candidate().releaseDate, "2024-06-14")
        let french = AppLocale(language: .french, region: "FR")
        XCTAssertEqual(candidate().summary(context: french), "Mac · 14 juin 2024 · Studio")
        XCTAssertEqual(candidate(platform: "Windows").summary(context: french), "Édition Windows, sa date n’est pas reprise · Studio")
    }

    func testOptionsSayWhetherTheAppIsIdentifiedAndWhatWasSent() async {
        func row(_ match: GameMatch?, _ searched: Bool) -> [String?] {
            let options = CatalogOptionsPresentation(source: .macApp, canPlay: true, hasApp: true, match: match, wasSearched: searched)
            XCTAssertEqual(options.rows(.details, origin: .collection), [.identifyGame, .changeMetadata, .changeArtwork, .changeBackground])
            return [options.title(.identifyGame), options.about(.identifyGame)]
        }
        XCTAssertEqual(row(nil, false), [L10n.text("Identify the game"), L10n.text("Not identified yet. You can open the app without it. No title was sent.")])
        XCTAssertEqual(row(nil, true), [L10n.text("Identify the game"), L10n.text("Not identified yet. You can open the app without it.")])
        XCTAssertEqual(row(match(platform: "PC"), true), [L10n.text("Correct the match"), "Paper Racer · Windows · LaunchBox"])
    }

    func testALinkSurvivesRestartAndUndoRestoresTheOneBeforeACorrection() async throws {
        let folder = folder(), offers = UndoOffers(), matches = GameMatches(directory: folder)
        try matches.noteSearch("tile")
        try matches.link(match(1), key: "tile", game: tile, offers: offers) {}
        let first = try XCTUnwrap(offers.offer)
        XCTAssertEqual(first.message, L10n.text("Game linked. Your text and pictures are kept."))
        try matches.link(match(1), key: "tile", game: tile, offers: offers) {}
        XCTAssertEqual(offers.offer?.id, first.id, "The same page again changes nothing")
        try matches.link(match(2), key: "tile", game: tile, offers: offers) {}
        XCTAssertEqual(GameMatches(directory: folder).match("tile"), match(2))
        XCTAssertTrue(GameMatches(directory: folder).wasSearched("tile"))
        XCTAssertNil(matches.match("other"))
        XCTAssertTrue(offers.answers(inOptionsOf: tile))
        XCTAssertTrue(offers.perform())
        XCTAssertEqual(GameMatches(directory: folder).match("tile"), match(1))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["game-matches.json"], "No text or picture is written")
    }

    func testAnUnreadableOrNewerFileIsKeptBeside() async throws {
        for bytes in ["not json", #"{"version":2,"matches":{},"searched":[]}"#] {
            let folder = folder(), file = folder.appendingPathComponent("game-matches.json")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data(bytes.utf8).write(to: file)
            let matches = GameMatches(directory: folder)
            XCTAssertNil(matches.match("tile"))
            try matches.set(match(), key: "tile")
            XCTAssertEqual(GameMatches(directory: folder).match("tile"), match())
            let kept = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: folder.path).first { $0.contains("unreadable") })
            XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent(kept), encoding: .utf8), bytes)
        }
    }

    func testOnlyAnOfferMadeInOptionsAnswersThere() async {
        let offers = UndoOffers()
        XCTAssertFalse(offers.answers(inOptionsOf: nil))
        offers.offer("hidden") {}
        XCTAssertTrue(offers.answers(inOptionsOf: nil))
        XCTAssertFalse(offers.answers(inOptionsOf: tile))
        offers.offer("leaves", about: UUID(), lasting: 10, undo: {}, commit: {})
        offers.offer("corrected", optionsOf: tile) {}
        XCTAssertFalse(offers.answers(inOptionsOf: tile), "A removal that waits keeps its turn")
        offers.finish()
        XCTAssertTrue(offers.answers(inOptionsOf: tile))
        XCTAssertTrue(offers.answers(inOptionsOf: nil))
        XCTAssertFalse(offers.answers(inOptionsOf: UUID()), "Another game's Options")
    }
}
