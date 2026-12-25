import XCTest
@testable import OortLibrary

/// The library narrowed to Steam: its row in Sort and filter, and what each state of the reading says.
final class SteamShelfTests: XCTestCase {
    private static let states: [CatalogSourceStatus] = [.disabled, .idle, .scanning, .ready, .partial, .cancelled, .failed]

    func testSteamIsTheLastChoiceAndOnlyWhileItsSourceIsOn() {
        var query = LibraryQuery(sort: .name, played: .notPlayed)
        XCTAssertEqual(LibraryMenuItem.gamesShown(steam: false, in: query), LibraryPlayed.allCases.map(LibraryMenuItem.played))
        XCTAssertEqual(LibraryMenuItem.gamesShown(steam: true, in: query), LibraryPlayed.allCases.map(LibraryMenuItem.played) + [.steam])
        XCTAssertEqual(LibraryMenuItem.all(steam: true, in: query).count, LibrarySort.allCases.count + 4)
        query.show(.steam)
        XCTAssertEqual(LibraryMenuItem.gamesShown(steam: true, in: query).suffix(2), [.steam, .steamReading])
        XCTAssertFalse(LibraryMenuItem.gamesShown(steam: false, in: query).contains(.steamReading))
    }

    func testGamesShownHasOneChoiceAtATime() {
        var query = LibraryQuery(filter: .cloud, sort: .name, played: .played)
        func chosen() -> [LibraryMenuItem] { LibraryMenuItem.gamesShown(steam: true, in: query).filter { $0.isChosen(in: query) } }
        XCTAssertEqual(chosen(), [.played(.played)])
        query.show(.steam)
        XCTAssertEqual(chosen(), [.steam])
        XCTAssertEqual(query, LibraryQuery(filter: .all, sort: .name, played: .any, source: .steam), "Steam opens on All games")
        for played in LibraryPlayed.allCases {
            query.show(.steam)
            query.show(.played(played))
            XCTAssertEqual(chosen(), [.played(played)])
            XCTAssertNil(query.source)
        }
        query.show(.steam)
        let before = query
        for item in [LibraryMenuItem.steamReading, .sort(.recent)] { query.show(item) }
        XCTAssertEqual(query, before, "neither is a choice of games")
    }

    func testOnlyACompleteReadingGivesACount() {
        for status in Self.states {
            for listed in [0, 3] {
                for hidden in [false, true] {
                    let shelf = SteamShelf(status, listed: listed, hasHidden: hidden)
                    let counted = ([shelf.title, shelf.pill] + shelf.lines).contains { $0.count != nil }
                    XCTAssertEqual(counted, status == .ready && (listed > 0 || !hidden), "\(status) \(listed) \(hidden)")
                    XCTAssertEqual(shelf.isEmpty, listed == 0)
                }
            }
        }
        let zero = SteamShelf(.ready, listed: 0, hasHidden: false)
        XCTAssertEqual(zero.title, .init("%lld Steam games detected", count: 0))
        XCTAssertEqual(zero.lines.map(\.key), ["Check finished.",
            "Only games installed in their Mac version show here, not Windows versions or games still to install."])
    }

    func testHiddenGamesAreNeitherCountedNorNamed() {
        let shelf = SteamShelf(.ready, listed: 0, hasHidden: true)
        XCTAssertEqual(shelf.title, .init("No visible games"))
        XCTAssertEqual(shelf.lines, [])
        XCTAssertTrue(shelf.opensSettings)
        for status in Self.states where status != .ready {
            XCTAssertEqual(SteamShelf(status, listed: 0, hasHidden: true), SteamShelf(status, listed: 0, hasHidden: false),
                           "an unfinished reading says nothing of what is hidden")
        }
        XCTAssertEqual(SteamShelf(.ready, listed: 2, hasHidden: true), SteamShelf(.ready, listed: 2, hasHidden: false))
    }

    func testAReadingOffersCancelThenRefresh() {
        for status in Self.states {
            let shelf = SteamShelf(status, listed: 0, hasHidden: false)
            XCTAssertEqual(shelf.request, status == .scanning ? .cancelSteamRefresh : .refreshSteam, "\(status)")
            XCTAssertEqual(shelf.button.key, status == .scanning ? "Cancel" : "Refresh Steam", "\(status)")
        }
        XCTAssertEqual(SteamShelf(.scanning, listed: 0, hasHidden: false).title.key, "Reading Steam libraries…")
        for status in [CatalogSourceStatus.partial, .cancelled, .failed] {
            let shelf = SteamShelf(status, listed: 0, hasHidden: false), state = SteamSourceEntries.state(status, found: 0)
            XCTAssertEqual(shelf.title, state.summary)
            XCTAssertEqual(shelf.lines, [state.detail])
        }
    }

    func testListedGamesSayBesideTheTabsThatTheyWereNotVerified() {
        for status in Self.states where status != .ready {
            XCTAssertEqual(SteamShelf(status, listed: 2, hasHidden: false).pill, SteamSourceEntries.state(status, found: 0).summary)
            XCTAssertEqual(SteamShelf(status, listed: 0, hasHidden: false).pill.key, "Steam", "the empty shelf already says it")
        }
        XCTAssertEqual(SteamShelf(.ready, listed: 2, hasHidden: false).pill.key, "Steam")
    }

    func testEveryWordIsInTheCatalogInEachLanguage() {
        var keys: Set<String> = ["Open settings"]
        for status in Self.states {
            for (listed, hidden) in [(0, false), (0, true), (2, false)] {
                let shelf = SteamShelf(status, listed: listed, hasHidden: hidden)
                keys.formUnion(([shelf.title, shelf.pill, shelf.button] + shelf.lines).map(\.key))
            }
        }
        for key in keys {
            for language in AppLanguage.allCases where ![.automatic, .english].contains(language) {
                let context = AppLocale(language: language, region: "FR")
                let text = key.contains("%lld") ? L10n.count(key, 2, context: context) : L10n.text(key, context: context)
                if key != "Steam" { XCTAssertNotEqual(text, key.replacingOccurrences(of: "%lld", with: "2"), "\(language) \(key)") }
            }
        }
        let french = AppLocale(language: .french, region: "FR")
        XCTAssertEqual([0, 1, 2].map { L10n.count("%lld Steam games detected", $0, context: french) },
                       ["0 jeu Steam détecté", "1 jeu Steam détecté", "2 jeux Steam détectés"])
    }

    func testTheButtonBesideTheRowGivesTheFocusBack() {
        for leave in [{ (state: inout SpotlightState) in state.moveUp() },
                      { state in state.moveSideways(by: -1, screenshotCount: 0) }] {
            var state = SpotlightState(selectedKey: SpotlightItem.platform.key, focus: .steamReading)
            XCTAssertTrue(leave(&state))
            XCTAssertEqual(state.focus, .row)
            XCTAssertEqual(state.selectedKey, SpotlightItem.platform.key)
        }
        var state = SpotlightState(selectedKey: SpotlightItem.platform.key, focus: .steamReading)
        XCTAssertFalse(state.moveSideways(by: 1, screenshotCount: 0))
        XCTAssertFalse(state.moveDown(selectedIsGame: false, screenshotCount: 0))
        state.reconcile(with: [.platform, .game(UUID())])
        XCTAssertEqual(state.focus, .steamReading, "a reading that ends does not take the focus")
        XCTAssertTrue(SpotlightFocusArea.steamReading.isOnRow)
    }
}
