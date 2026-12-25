import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import OortLibrary

/// The page of an app of this Mac, value by value: what is asked and when, and what the player's choices survive.
@MainActor final class MacAppDetailsTests: XCTestCase {
    override func invokeTest() {
        PlatformServices.$scoped.withValue(.init(imageResizer: FakeImageResizer())) { super.invokeTest() }
    }

    private actor Calls {
        var urls: [URL] = []
        func add(_ url: URL) { urls.append(url) }
    }
    private let key = "mac-fixture", tile = UUID()
    private let launchBox = GameMatch(source: .launchBox, page: URL(string: "https://gamesdb.launchbox-app.com/games/details/7-fixture")!,
                                      title: "Fixture", platform: "Apple Mac OS")

    private func folder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func launchBoxPage(platform: String) throws -> String {
        let graph: [Any] = [platform, ["name": 0], "Arcade", ["name": 2], [3], "Fixture", 7, "Its text.", "2024-06-14",
                            ["gameKey": 6, "name": 5, "platform": 1, "overview": 7, "gameGenres": 4, "releaseDate": 8]]
        return "<script id=\"__NUXT_DATA__\">\(String(decoding: try JSONSerialization.data(withJSONObject: graph), as: UTF8.self))</script>"
    }
    private let gamesDBPage = """
    <h1>Fixture</h1><p>Platform: <a>Mac OS</a></p><p>Genre(s): Adventure | Puzzle</p><p>ReleaseDate: 2023-01-02</p>
    """
    private let gamesDBList = """
    <a href="/game.php?id=9"><div class="card-footer"><p>Fixture</p><p class="text-muted">Mac OS</p></div></a> TheGamesDB
    """

    /// The two services as the app runs them, on pages kept here; `out` does not answer.
    private func services(_ folder: URL, _ calls: Calls, platform: String = "Apple Mac OS",
                          out: Set<MetadataDatabase> = []) throws -> [MetadataDatabase: DatabaseMetadataService] {
        let page = try launchBoxPage(platform: platform), gamesDBPage = gamesDBPage, gamesDBList = gamesDBList
        return Dictionary(uniqueKeysWithValues: MetadataDatabase.allCases.map { database in
            (database, DatabaseMetadataService(database: database, directory: folder, transport: { request in
                let url = request.url!
                await calls.add(url)
                if out.contains(database) { throw URLError(.notConnectedToInternet) }
                let html = database == .launchBox ? page : url.path == "/search.php" ? gamesDBList : gamesDBPage
                return (Data(html.utf8), HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
            }))
        })
    }

    private func ask(_ lookup: MacAppLookup, _ services: [MetadataDatabase: DatabaseMetadataService],
                     choices: [GameMatchSource: Int] = [:], now: Date = Date()) async -> [GameMatchSource: DatabaseMetadataResult] {
        var results: [GameMatchSource: DatabaseMetadataResult] = [:]
        for source in GameMatchSource.allCases where lookup.asks(source, choices: choices[source, default: 0]) {
            guard let database = source.database else { continue }
            results[source] = await services[database]!.load(lookup.query, page: lookup.page(source), now: now)
        }
        return results
    }

    func testOpeningAsksNothingForAnUnlinkedAppAndOnlyThePageOfALinkedOne() async throws {
        let calls = Calls(), services = try services(folder(), calls)
        let unlinked = await ask(MacAppLookup(title: "Fixture", match: nil), services)
        XCTAssertTrue(unlinked.isEmpty)
        var urls = await calls.urls
        XCTAssertEqual(urls, [])

        let linked = MacAppLookup(title: "My own name", match: launchBox)
        XCTAssertEqual(linked.query.name, "Fixture")
        let read = await ask(linked, services)
        XCTAssertEqual(read[.launchBox]?.preview?.option(for: .releaseDate)?.value, "2024-06-14")
        XCTAssertEqual(read.count, 1)
        urls = await calls.urls
        XCTAssertEqual(urls, [launchBox.page], "The page is read by its address: no title is sent")
        _ = await ask(linked, services)
        urls = await calls.urls
        XCTAssertEqual(urls.count, 1, "Opening again within the week asks nothing")
    }

    func testTwoSourcesAndThePlayersTextHoldTogetherWithoutIGDBAcrossRestartAndCorrection() async throws {
        let folder = folder(), calls = Calls(), services = try services(folder, calls)
        let lookup = MacAppLookup(title: "Fixture", match: launchBox)
        XCTAssertFalse(lookup.asks(.igdb, choices: 0))
        let read = await ask(lookup, services, choices: [.theGamesDB: 1])
        let picks = MetadataPicks(directory: folder), matches = GameMatches(directory: folder), offers = UndoOffers()
        let date = try XCTUnwrap(read[.launchBox]?.preview?.option(for: .releaseDate))
        let genres = try XCTUnwrap(read[.theGamesDB]?.preview?.option(for: .genres))
        try matches.link(launchBox, key: key, game: tile, offers: offers) {}
        try picks.set(date.value, titleID: key, field: .releaseDate, source: date.source)
        try picks.set(genres.value, titleID: key, field: .genres, source: genres.source)
        try picks.set("My words.", titleID: key, field: .description)

        let corrected = GameMatch(source: .theGamesDB, page: URL(string: "https://thegamesdb.net/game.php?id=9")!, title: "Fixture", platform: "Mac OS")
        try matches.link(corrected, key: key, game: tile, offers: offers) {}
        let kept = MetadataPicks(directory: folder)
        XCTAssertEqual(MetadataField.allCases.map { kept.value(titleID: key, field: $0) }, ["My words.", "Adventure, Puzzle", nil, nil, "2024-06-14"])
        XCTAssertEqual(MacAppChoices(key: key, picks: kept, artwork: .init(directory: folder)).information, """
        Release date: \(try XCTUnwrap(MacAppPage.day("2024-06-14", locale: L10n.context.formatLocale))) · LaunchBox (Mac edition)
        Genres: Adventure, Puzzle · TheGamesDB (Mac edition)
        Description: your text, kept
        """)
        let hosts = Set(await calls.urls.map(\.host))
        XCTAssertEqual(hosts, ["gamesdb.launchbox-app.com", "thegamesdb.net"])
    }

    func testAWindowsPageOffersEverythingButItsDate() async throws {
        let match = GameMatch(source: .launchBox, page: launchBox.page, title: "Fixture", platform: "Windows")
        let read = await ask(MacAppLookup(title: "Fixture", match: match), try services(folder(), Calls(), platform: "Windows"))
        let preview = try XCTUnwrap(read[.launchBox]?.preview)
        XCTAssertNil(preview.option(for: .releaseDate))
        XCTAssertEqual(preview.option(for: .genres).map { MacAppChoices.name(ofSource: $0.source) }, "LaunchBox (Windows edition)")
    }

    func testOneSourceOutLeavesTheOtherAndOfflineTheLastValuesStay() async throws {
        let folder = folder(), lookup = MacAppLookup(title: "Fixture", match: launchBox), chosen = [GameMatchSource.theGamesDB: 1]
        let read = await ask(lookup, try services(folder, Calls(), out: [.theGamesDB]), choices: chosen)
        XCTAssertNotNil(read[.launchBox]?.preview)
        XCTAssertEqual(read[.theGamesDB]?.issue, .unavailable)

        let offline = try services(folder, Calls(), out: [.launchBox, .theGamesDB])
        let later = await ask(lookup, offline, now: Date().addingTimeInterval(8 * 86400))
        XCTAssertEqual(later[.launchBox]?.preview, read[.launchBox]?.preview)
        XCTAssertEqual(later[.launchBox]?.isStale, true)
        XCTAssertEqual(later[.launchBox]?.issue, .unavailable, "The row offers Retry")
    }

    func testIconAndBackgroundSayTheirOwnSourceAndForgetItWithThePicture() async throws {
        let folder = folder(), picks = MetadataPicks(directory: folder), artwork = ArtworkPicks(directory: folder)
        func rows() -> [String] {
            let choices = MacAppChoices(key: key, picks: picks, artwork: .init(directory: folder))
            return [choices.icon, choices.background]
        }
        XCTAssertEqual(rows(), ["Square tile · The Mac app’s own icon", "Panoramic background · None"])
        let picture = TestImages.jpegHeader(width: 600, height: 600)
        try artwork.save(picture, titleID: key, slot: .icon)
        try artwork.save(picture, titleID: key, slot: .background, source: "SteamGridDB")
        XCTAssertEqual(rows(), ["Square tile · your file, kept", "Panoramic background · SteamGridDB"])
        try picks.set("Arcade", titleID: key, field: .genres, source: "LaunchBox · Windows")
        try artwork.save(picture, titleID: key, slot: .background)
        XCTAssertEqual(rows(), ["Square tile · your file, kept", "Panoramic background · your file, kept"])
        try artwork.save(picture, titleID: key, slot: .icon, source: "LaunchBox")
        artwork.remove(titleID: key, slot: .icon)
        XCTAssertNil(artwork.source(titleID: key, slot: .icon))
        XCTAssertEqual(rows()[0], "Square tile · The Mac app’s own icon")
        XCTAssertEqual(picks.value(titleID: key, field: .genres), "Arcade")
    }

    /// Without it, a wrong first link had no way back.
    func testAFirstLinkCanBeUndoneToo() async throws {
        let matches = GameMatches(directory: folder()), offers = UndoOffers()
        try matches.link(launchBox, key: key, game: tile, offers: offers) {}
        XCTAssertEqual(offers.offer?.message, "Game linked. Your text and pictures are kept.")
        XCTAssertTrue(offers.answers(inOptionsOf: tile))
        XCTAssertTrue(offers.perform())
        XCTAssertNil(matches.match(key))
    }

    /// Command Z takes back the last gesture: never a link behind a genre picked since.
    func testCommandZLeavesALinkOnceSomethingElseIsPickedOrItsNoticeIsGone() async throws {
        let matches = GameMatches(directory: folder()), offers = UndoOffers()
        try matches.link(launchBox, key: key, game: tile, offers: offers) {}
        XCTAssertTrue(offers.answersCommandZ)
        offers.hide(try XCTUnwrap(offers.offer?.id))
        XCTAssertFalse(offers.answersCommandZ)
        XCTAssertNotNil(offers.offer, "The Activity center names it, and still offers it")
        offers.retract(inOptionsOf: UUID())
        XCTAssertNotNil(offers.offer, "Another game's Options")
        offers.retract(inOptionsOf: tile)
        XCTAssertFalse(offers.perform())
        XCTAssertEqual(matches.match(key), launchBox)

        // Any other gesture keeps its way back after its notice.
        offers.offer("hidden") {}
        offers.hide(try XCTUnwrap(offers.offer?.id))
        offers.retract(inOptionsOf: tile)
        XCTAssertTrue(offers.answersCommandZ)

        // A link that waits behind a removal leaves without touching the removal.
        offers.offer("leaves", about: UUID(), lasting: 10, undo: {}, commit: {})
        offers.offer("linked", optionsOf: tile) {}
        offers.retract(inOptionsOf: tile)
        XCTAssertTrue(offers.finish())
        XCTAssertNil(offers.offer)
    }

    /// An app that moved, or a guest, cannot open it: the page does not promise it.
    func testOfflineOnlyPromisesToOpenAnAppThatCanOpen() async {
        let french = AppLocale(language: .french, region: "FR")
        XCTAssertEqual(MacAppPage.offlineMessage(name: "Atlas", canOpen: true, context: french),
                       "Les dernières informations et tes images locales restent visibles. Tu peux ouvrir Atlas.")
        XCTAssertEqual(MacAppPage.offlineMessage(name: "Atlas", canOpen: false, context: french),
                       "Les dernières informations et tes images locales restent visibles.")
    }

    func testOptionsListFourRowsThatSayWhatIsKept() async throws {
        let folder = folder(), picks = MetadataPicks(directory: folder)
        func options() -> CatalogOptionsPresentation {
            .init(source: .macApp, canPlay: true, hasApp: true, choices: .init(key: key, picks: picks, artwork: .init(directory: folder)))
        }
        XCTAssertEqual(options().rows(.details, origin: .collection), [.identifyGame, .changeMetadata, .changeArtwork, .changeBackground])
        XCTAssertEqual(options().rows(.details, origin: .collection).dropFirst().map(options().title),
                       ["Choose the information…", "Choose the icon…", "Choose the background…"])
        XCTAssertEqual(options().about(.changeMetadata), "Description, genres, developer, publisher and release date.")
        try picks.set("Studio", titleID: key, field: .developer, source: "IGDB")
        XCTAssertEqual(options().about(.changeMetadata), "Developer: Studio · IGDB")
        XCTAssertEqual(options().about(.changeArtwork), "Square tile · The Mac app’s own icon")
        XCTAssertEqual(options().about(.changeBackground), "Panoramic background · None")
    }
}
