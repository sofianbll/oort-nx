import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class SteamOptionsTests: XCTestCase {
    private let steam = CatalogOptionsPresentation(source: .steam, canPlay: true, hasApp: true)
    private let macApp = CatalogOptionsPresentation(source: .macApp, canPlay: true, hasApp: true)
    private let movedApp = CatalogOptionsPresentation(source: .macApp, canPlay: false, hasApp: false)

    private func all(_ p: CatalogOptionsPresentation, _ origin: GameOptionsOrigin = .spotlight) -> [GameOptionsRow] {
        CatalogOptionsSection.allCases.flatMap { p.rows($0, origin: origin) }
    }

    func testSteamRowsBySection() {
        XCTAssertEqual(steam.rows(.general, origin: .spotlight), [.play, .move, .favorite, .hidden])
        for origin in [GameOptionsOrigin.collection, .details] {
            XCTAssertEqual(steam.rows(.general, origin: origin), [.play, .favorite, .hidden], "Only Spotlight has an order to change")
        }
        XCTAssertEqual(steam.rows(.details, origin: .collection), [.changeArtwork, .changeMetadata, .storePage])
        XCTAssertEqual(steam.rows(.app, origin: .collection), [.showInFinder])
        XCTAssertEqual(steam.title(.play), GameOptionsRow.play.title)
    }

    func testMacAppRowsBySection() {
        XCTAssertEqual(macApp.rows(.general, origin: .spotlight), [.play, .favorite, .hidden])
        XCTAssertEqual(macApp.rows(.details, origin: .spotlight), [.identifyGame, .changeArtwork])
        XCTAssertEqual(macApp.rows(.app, origin: .spotlight), [.locateApp, .showInFinder, .removeTile])
        XCTAssertEqual(macApp.title(.play), "Open")
        XCTAssertEqual(macApp.title(.changeArtwork), "Choose image…")
        XCTAssertEqual(macApp.about(.changeArtwork), "Your own picture.")
        XCTAssertEqual(macApp.about(.play), "Open the app on this Mac.")
        XCTAssertEqual(macApp.about(.locateApp), "Choose the original app at its new location.")
        XCTAssertEqual(macApp.about(.removeTile), "The app stays installed. You can undo the removal.")
    }

    /// Finding the app again is the one useful step once it moved: first in the panel, and what a dim Open leads to.
    func testAMovedMacAppPutsLocateFirst() {
        XCTAssertEqual(movedApp.quickRows(origin: .spotlight), [.locateApp, .favorite, .hidden])
        XCTAssertEqual(movedApp.rows(.app, origin: .spotlight), [.locateApp, .removeTile])
        XCTAssertTrue(movedApp.isDimmed(.play))
        XCTAssertFalse(movedApp.isDimmed(.locateApp))
        XCTAssertFalse(movedApp.isDimmed(.removeTile))
        for row in [GameOptionsRow.play, .locateApp] {
            XCTAssertEqual(movedApp.about(row), "The app was moved. Choose it at its new location.")
        }
    }

    /// With All settings, the short panel holds at most five entries, and none is only there.
    func testTheShortPanelIsShortAndRepeatsAllSettings() {
        for p in [steam, macApp, movedApp] {
            for origin in [GameOptionsOrigin.spotlight, .collection, .details] {
                let quick = p.quickRows(origin: origin)
                XCTAssertLessThanOrEqual(quick.count + 1, 5)
                XCTAssertTrue(Set(quick).isSubset(of: all(p, origin)))
            }
        }
    }

    func testCatalogOptionsOfferNothingFromNxnative() {
        for p in [steam, macApp, movedApp] {
            let rows = all(p)
            XCTAssertTrue(Set(rows).isDisjoint(with: [.fullscreen, .frameRate, .consoleMode, .cheats, .mods, .openSaves, .rebuild,
                                                      .attachSources, .openLog, .removeSources, .removeGame, .restoreDefaults]))
            XCTAssertEqual(rows.count, Set(rows).count)
            XCTAssertTrue(rows.allSatisfy { p.about($0) != nil })
        }
    }

    func testPlayAndFinderDimWithoutAnInstallation() {
        let missing = CatalogOptionsPresentation(source: .steam, canPlay: false, hasApp: false)
        XCTAssertTrue(missing.isDimmed(.play))
        XCTAssertTrue(missing.isDimmed(.showInFinder))
        XCTAssertFalse(missing.isDimmed(.favorite))
        XCTAssertFalse(steam.isDimmed(.play))
        for row in [GameOptionsRow.play, .showInFinder] {
            XCTAssertEqual(missing.about(row), "Refresh the Steam source or check the installation in Steam.", "A dim row says why")
        }
        XCTAssertEqual(steam.about(.play), "Start the game through Steam.")
        XCTAssertEqual(steam.about(.showInFinder), "Reveal the app in Finder.")
    }

    func testSteamArtworkPutsTheExactAppFirstWithoutRepeats() throws {
        let shot = try XCTUnwrap(URL(string: "https://shared.akamai.steamstatic.com/shot1.jpg"))
        let steamCover = SteamStoreArt.candidates(appID: 10, slot: .cover)
        let other = ArtworkCandidate(slot: .cover, source: "SteamGridDB", url: try XCTUnwrap(URL(string: "https://example.com/c.png")))
        let covers = ArtworkCandidates.steamList(for: .cover, appID: 10, screenshots: [shot],
                                                 online: [steamCover[0], other, ArtworkCandidate(slot: .logo, source: "x", url: shot)])
        XCTAssertEqual(covers.map(\.url), [steamCover[0].url, other.url])
        let backgrounds = ArtworkCandidates.steamList(for: .background, appID: 10, screenshots: [shot])
        XCTAssertEqual(backgrounds.map(\.source), ["Steam library", "Steam screenshot 1"])
        XCTAssertTrue(ArtworkCandidates.steamList(for: .icon, appID: 10, screenshots: [shot]).isEmpty)
        XCTAssertTrue(ArtworkCandidates.steamList(for: .cover, appID: 0, screenshots: []).isEmpty)
    }
}

final class SteamLaunchSettingTests: XCTestCase {
    func testSteamStaysInTheBackgroundByDefaultAndOldFilesKeepIt() throws {
        XCTAssertTrue(AppSettings().steamInBackground)
        let old = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertTrue(old.steamInBackground)
        var off = AppSettings(); off.steamInBackground = false
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(off))
        XCTAssertFalse(back.steamInBackground)
    }

    func testTheSettingIsListedWithSteamAndMarkedChangedWhenOff() throws {
        let row = try XCTUnwrap(SettingsCatalog.all.first { $0.id == "steamInBackground" })
        XCTAssertEqual(row.group, .sources)
        var off = AppSettings(); off.steamInBackground = false
        XCTAssertTrue(row.isChanged(off))
        XCTAssertFalse(row.isChanged(AppSettings()))
    }
}
