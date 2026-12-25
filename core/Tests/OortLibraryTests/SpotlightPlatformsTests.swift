import XCTest
@testable import OortLibrary

final class SpotlightPlatformsTests: XCTestCase {
    private let switchSource = CatalogIntegration(rawValue: "nxnative")
    private let later = CatalogIntegration(rawValue: "zeta")
    private let earlier = CatalogIntegration(rawValue: "alpha")

    func testChoicesAreCatalogCountsAndDoNotReorderTheQuery() {
        let z = game("Zelda", FixtureSwitch.self, favorite: true)
        let a = game("Adventure", FixtureSwitch.self, favorite: true)
        let steam = steam("Steam", mac: true, .sourceUnavailable)
        let mac = game("Mac", FixtureMac.self, favorite: true)
        let hidden = game("Hidden", FixtureSwitch.self, favorite: true, hidden: true)
        let catalog = [z, steam, hidden, game("Zeta", FixtureZeta.self), mac, a, game("Alpha", FixtureAlpha.self)]
        let platforms = projection(catalog)
        XCTAssertEqual(platforms.cards.map(\.integration), [nil, switchSource, .macShortcut, earlier, later])
        XCTAssertEqual(platforms.cards.map(\.count), [6, 2, 2, 1, 1])
        for (filter, cloud, expected): (LibraryFilter, Set<UUID>, [UUID]) in [
            (.favorites, [], [a.id, z.id]), (.cloud, [z.id, mac.id], [z.id]), (.installed, [], [a.id, z.id])
        ] {
            let queried = LibraryQuery(filter: filter, sort: .name).applyCatalog(to: catalog, history: NoPlayHistory(), cloudOnly: cloud)
            XCTAssertEqual(platforms.games(queried, on: switchSource).map(\.id), expected)
        }
        let installed = LibraryQuery(filter: .installed).applyCatalog(to: catalog, history: NoPlayHistory())
        XCTAssertEqual(platforms.games(installed, on: .macShortcut).map(\.id), [mac.id])
        XCTAssertEqual(platforms.card(for: .macShortcut).count, 2)
    }

    func testMacGathersLocalAppsAndSteamGamesWithARecordedMacApp() {
        let mac = game("Atlas", FixtureMac.self)
        let unplugged = steam("Signal", mac: true, .sourceUnavailable)
        var catalog = (1...16).map { game("Switch \($0)", FixtureSwitch.self) } + [mac]
        XCTAssertEqual(projection(catalog).cards.map(\.count), [17, 16, 1])
        catalog.append(unplugged)
        var hidden = steam("Hidden", mac: true, .available)
        hidden.setHidden(true)
        let platforms = projection(catalog + [hidden])
        XCTAssertEqual(platforms.cards.map(\.integration), [nil, switchSource, .macShortcut], "Steam never has a card")
        XCTAssertEqual(platforms.cards.map(\.count), [18, 16, 2])
        XCTAssertEqual(platforms.games(catalog, on: .macShortcut).map(\.id), [mac.id, unplugged.id])
    }

    func testASteamGameWithoutARecordedMacAppStaysUnderAll() {
        let unknown = steam("Unknown", mac: false, .unavailable)
        let toolOnly = steam("Tool only", mac: true, declaredGame: false, .requiresReview)
        var never = SteamCatalogGame(appID: 9, name: "Never installed")
        never.hasBeenRecognized = true
        let catalog = [unknown, toolOnly, CatalogGame(steam: never), game("Atlas", FixtureMac.self)]
        let platforms = projection(catalog)
        XCTAssertEqual(platforms.cards.map(\.integration), [nil, .macShortcut])
        XCTAssertEqual(platforms.cards.map(\.count), [4, 1])
        XCTAssertEqual(platforms.games(catalog, on: nil), catalog)
        XCTAssertEqual(platforms.games(catalog, on: .macShortcut).map(\.name), ["Atlas"])
    }

    func testASavedSteamChoiceShowsAllAndIsNotCommitted() {
        let catalog = [game("Zelda", FixtureSwitch.self), steam("Signal", mac: true, .available)]
        let platforms = projection(catalog)
        XCTAssertNil(platforms.card(for: .steam).integration)
        XCTAssertEqual(platforms.games(catalog, on: .steam), catalog)
        var picker = SpotlightPlatformPicker(.steam, in: platforms)
        XCTAssertNil(picker.cursor)
        XCTAssertFalse(picker.wantsCommit, "Closing an untouched ribbon keeps the saved value")
        XCTAssertTrue(picker.move(by: 1, in: platforms))
        XCTAssertEqual(picker.cursor, switchSource)
    }

    func testEmptySinglePlatformUnknownAndPickerSettling() {
        let empty = projection([])
        XCTAssertEqual(empty.cards, [.init(integration: nil, count: 0)])
        let mac = game("Mac", FixtureMac.self)
        let one = projection([mac])
        let unknown = CatalogIntegration(rawValue: "not-installed")
        XCTAssertNil(one.card(for: unknown).integration)
        XCTAssertEqual(one.games([mac], on: unknown), [mac])

        var picker = SpotlightPlatformPicker(unknown, in: one)
        XCTAssertFalse(picker.wantsCommit)
        XCTAssertFalse(picker.move(by: -1, in: one))
        XCTAssertTrue(picker.move(by: 1, in: one))
        XCTAssertEqual(picker.cursor, .macShortcut)
        XCTAssertTrue(picker.wantsCommit)
        XCTAssertNil(picker.settled)
        XCTAssertFalse(picker.move(by: 1, in: one))
        picker.settle()
        XCTAssertEqual(picker.settled, .macShortcut)
        picker.reconcile(in: empty)
        XCTAssertNil(picker.cursor)
        XCTAssertNil(picker.settled)
        XCTAssertFalse(picker.wantsCommit)
    }

    func testAnUnknownRecordIsPreservedButNeverGetsACard() throws {
        let unknown = game("Unknown", FixtureAlpha.self)
        let document = CatalogDocument(sources: [.init(integration: earlier, isEnabled: true)], games: [unknown])
        let decoded = try JSONDecoder().decode(CatalogDocument.self, from: JSONEncoder().encode(document))
        XCTAssertEqual(decoded.preservedGames.count, 1)
        XCTAssertTrue(decoded.games.isEmpty)
        XCTAssertEqual(projection(CatalogLibraryProjection.visible(games: decoded.games, sources: decoded.sources)).cards,
                       [.init(integration: nil, count: 0)])
    }

    func testRailHeadCannotBeLiftedOrDisplaced() {
        let game = SpotlightItem.game(UUID())
        let items: [SpotlightItem] = [.platform, game, .card(.addGame)]
        var state = SpotlightState()
        state.reconcile(with: items)
        XCTAssertEqual(state.selectedItem(in: items), game)
        XCTAssertTrue(state.move(by: -1, in: items))
        XCTAssertEqual(state.selectedItem(in: items), .platform)
        XCTAssertFalse(state.beginLift(in: items))
        XCTAssertEqual(SpotlightRow.moving(game, by: -1, in: items), items)
        XCTAssertEqual(SpotlightRow.moving(.platform, by: 1, in: items), items)
    }

    private func projection(_ games: [CatalogGame]) -> SpotlightPlatforms {
        SpotlightPlatforms(listedGames: games, preferredOrder: [switchSource, .macShortcut])
    }

    private func steam(_ name: String, mac: Bool, declaredGame: Bool = true,
                       _ availability: CatalogInstallationAvailability) -> CatalogGame {
        let library = URL(fileURLWithPath: "/fixture/Steam")
        let content = library.appendingPathComponent("steamapps/common/\(name)")
        let app = content.appendingPathComponent("\(name).app")
        let application = CatalogNativeApplication(NativeMacApplication(
            url: app, executableURL: app.appendingPathComponent("Contents/MacOS/Fixture"), bundleIdentifier: "test.fixture",
            name: name, architectures: [.arm64], isDeclaredGame: declaredGame, fileObservations: []))
        var game = SteamCatalogGame(appID: 42, name: name)
        game.hasBeenRecognized = true
        game.installations = [.init(libraryURL: library, contentURL: content, applications: mac ? [application] : [],
                                    availability: availability)]
        return CatalogGame(steam: game)
    }

    private func game<T: FixtureSource>(_ name: String, _ type: T.Type, favorite: Bool = false,
                                       hidden: Bool = false, installed: Bool = true) -> CatalogGame {
        CatalogGame(record: Fixture<T>(name: name, isFavorite: favorite, isHidden: hidden, isInstalledForLibrary: installed),
                    personalizationKey: name)
    }
}

private protocol FixtureSource {
    static var integration: CatalogIntegration { get }
}

private enum FixtureSwitch: FixtureSource { static let integration = CatalogIntegration(rawValue: "nxnative") }
private enum FixtureMac: FixtureSource { static let integration = CatalogIntegration.macShortcut }
private enum FixtureAlpha: FixtureSource { static let integration = CatalogIntegration(rawValue: "alpha") }
private enum FixtureZeta: FixtureSource { static let integration = CatalogIntegration(rawValue: "zeta") }

private struct Fixture<Source: FixtureSource>: CatalogSourceRecord {
    static var integration: CatalogIntegration { Source.integration }
    var id = UUID()
    let name: String
    var isFavorite: Bool
    var isHidden: Bool
    let isInstalledForLibrary: Bool
    var librarySearchTerms: [String] { [] }
    func validateRecord(personalizationKey: String) throws {}
    func presence(sourceEnabled: Bool) -> CatalogRecordPresence {
        .init(requiresReview: false, isDownloading: false, isListedNormally: sourceEnabled, launchTarget: nil, installations: [])
    }
}
