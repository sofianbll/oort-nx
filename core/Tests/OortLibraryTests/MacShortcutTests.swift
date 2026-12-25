import Foundation
import XCTest
@testable import OortLibrary

final class MacShortcutTests: XCTestCase {
    func testChosenAppIsLocalAndAliasDoesNotCreateAnotherTile() throws {
        try withFixture { folder, app, binary in
            let store = CatalogStore(directory: folder.appendingPathComponent("catalog"), kinds: .base, legacy: nil)
            let repo = CatalogRepository(store: store)
            let initial = try repo.addMacShortcut(at: app)
            let game = try XCTUnwrap(initial.games.first)
            let alias = folder.appendingPathComponent("Alias.app")
            try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: app)
            XCTAssertEqual(try repo.addMacShortcut(at: alias), initial)
            XCTAssertEqual(try CatalogRepository(store: store).load(), initial)
            XCTAssertEqual(game.macShortcut?.url.standardizedFileURL.path, app.standardizedFileURL.path)
            XCTAssertEqual(game.macShortcut?.bundleIdentifier, "test.oort.shortcut")
            XCTAssertEqual(game.name, "Paper Racer")
            XCTAssertEqual(initial.source(.macShortcut)?.isEnabled, true)
            XCTAssertEqual(CatalogLibraryProjection.visible(games: initial.games, sources: initial.sources).map(\.id), [game.id])
            XCTAssertEqual(PlayTarget(game: game, sourceEnabled: true).installation?.applicationURL, game.macShortcut?.url)
            let sameIDOtherCopy = try makeApp(in: folder, name: "Other.app", binary: binary)
            XCTAssertEqual(try repo.addMacShortcut(at: sameIDOtherCopy).games.count, 2)
        }
    }

    func testMovedOrReplacedAppIsNeverLaunchedUntilExplicitRelinkToSameIdentity() throws {
        try withFixture { folder, app, binary in
            let repo = CatalogRepository(store: .init(directory: folder.appendingPathComponent("catalog"), kinds: .base, legacy: nil))
            let game = try XCTUnwrap(repo.addMacShortcut(at: app).games.first)
            let shortcut = try XCTUnwrap(game.macShortcut)
            let moved = folder.appendingPathComponent("Moved.app", isDirectory: true)
            try FileManager.default.moveItem(at: app, to: moved)
            XCTAssertNil(shortcut.verifiedURL())
            try FileManager.default.createSymbolicLink(at: app, withDestinationURL: moved)
            XCTAssertNil(shortcut.verifiedURL(), "The old path must not silently follow a new symlink")
            try FileManager.default.removeItem(at: app)
            let replacement = try makeApp(in: folder, name: app.lastPathComponent, binary: binary, bundleID: "test.oort.other")
            XCTAssertNil(shortcut.verifiedURL(), "A different bundle at the old path must never be used")
            XCTAssertThrowsError(try repo.relinkMacShortcut(id: game.id, at: replacement))
            XCTAssertEqual(try repo.load().games, [game])
            let relinked = try XCTUnwrap(repo.relinkMacShortcut(id: game.id, at: moved).games.first)
            XCTAssertEqual(relinked.id, game.id)
            XCTAssertEqual(relinked.personalizationReference, game.personalizationReference)
            XCTAssertEqual(relinked.macShortcut?.verifiedURL()?.standardizedFileURL.path, moved.standardizedFileURL.path)
            let executable = moved.appendingPathComponent("Contents/MacOS/Fixture")
            let bytes = try Data(contentsOf: executable)
            XCTAssertTrue(try repo.removeMacShortcut(id: game.id).games.isEmpty)
            XCTAssertEqual(try Data(contentsOf: executable), bytes, "Removing the tile never touches the chosen bundle")
            let empty = folder.appendingPathComponent("Empty.app", isDirectory: true)
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
            XCTAssertThrowsError(try repo.addMacShortcut(at: empty))
        }
    }

    /// What Options changes on a tile lives in the catalog and survives the removal's Undo; the app is never written.
    func testFavoriteHiddenAndRemovalUndoStayInTheCatalog() throws {
        try withFixture { folder, app, binary in
            let repo = CatalogRepository(store: .init(directory: folder.appendingPathComponent("catalog"), kinds: .base, legacy: nil))
            let id = try XCTUnwrap(repo.addMacShortcut(at: app).games.first).id
            let plist = app.appendingPathComponent("Contents/Info.plist")
            let bytes = try Data(contentsOf: plist)
            try repo.toggleFavorite(for: id)
            let hidden = try repo.setHidden(true, for: id)
            let game = try XCTUnwrap(hidden.games.first)
            XCTAssertTrue(game.isFavorite && game.isHidden)
            XCTAssertTrue(CatalogLibraryProjection.visible(games: hidden.games, sources: hidden.sources).isEmpty)
            XCTAssertTrue(try repo.removeMacShortcut(id: id).games.isEmpty)
            XCTAssertEqual(try repo.restoreMacShortcut(game, at: 0).games, [game])
            let shown = try repo.setHidden(false, for: id)
            XCTAssertEqual(CatalogLibraryProjection.visible(games: shown.games, sources: shown.sources).map(\.id), [id])
            XCTAssertEqual(try Data(contentsOf: plist), bytes)
        }
    }

    /// A page nobody filled shows its platform alone: no empty cell, no play time.
    func testABarePageHasOnlyItsPlatform() {
        let page = MacAppPage(values: [.releaseDate: "  ", .genres: " , ", .description: "\n"])
        XCTAssertEqual(page.facts.map(\.label), ["PLATFORM"])
        XCTAssertEqual(page.facts.map(\.value), ["Mac"])
        XCTAssertNil(page.description)
        XCTAssertTrue(page.screenshots.isEmpty)
    }

    func testAFilledPageKeepsTheOrderOfTheOtherGames() {
        let french = AppLocale(language: .french, region: "FR")
        let page = MacAppPage(values: [.genres: "Exploration, Aventure", .releaseDate: "2024-06-14",
                                       .description: " Cartographie la côte. "], context: french)
        XCTAssertEqual(page.facts.map(\.label), ["PLATFORM", "Release date", "Genres"])
        XCTAssertEqual(page.facts.map(\.value), ["Mac", "14 juin 2024", "Exploration, Aventure"])
        XCTAssertEqual(page.description, "Cartographie la côte.")
        XCTAssertEqual(MacAppPage(values: [.releaseDate: "Summer 2024"], context: french).facts.last?.value, "Summer 2024",
                       "a date the player wrote their own way is shown as written")
    }

    /// The image row of Options changes the picture of the screen it was opened from.
    func testChooseImageFollowsTheScreen() {
        XCTAssertEqual(CatalogOptionsPresentation.macAppImage(from: .spotlight), .icon)
        XCTAssertEqual(CatalogOptionsPresentation.macAppImage(from: .collection), .cover)
    }

    /// Pictures and their separation live in Oort NX's folder: the app keeps every byte.
    func testPicturesNeverWriteIntoTheApp() throws {
        try withFixture { folder, app, binary in
            let repo = CatalogRepository(store: .init(directory: folder.appendingPathComponent("catalog"), kinds: .base, legacy: nil))
            let key = try XCTUnwrap(repo.addMacShortcut(at: app).games.first).personalizationKey
            func contents() throws -> [String: Data] {
                let files = try FileManager.default.subpathsOfDirectory(atPath: app.path)
                return try files.reduce(into: [:]) { list, name in
                    let file = app.appendingPathComponent(name)
                    if try OortSystem.observeFile(at: file)?.kind == .regular { list[name] = try Data(contentsOf: file) }
                }
            }
            let before = try contents()
            XCTAssertFalse(before.isEmpty)
            let picks = ArtworkPicks(directory: folder.appendingPathComponent("artwork-picks"))
            try PlatformServices.$scoped.withValue(.init(imageResizer: FakeImageResizer())) {
                _ = try picks.save(TestImages.jpegHeader(width: 600, height: 900), titleID: key, slot: .cover)
            }
            picks.separateMacAppIcons()
            XCTAssertNotNil(picks.url(titleID: key, slot: .icon))
            XCTAssertEqual(try contents(), before)
        }
    }

    private func withFixture(_ check: (URL, URL, URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("oort-mac-shortcut-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let binary = folder.appendingPathComponent("Fixture")
        try SteamTestFixture.machHeader(cpu: 0x0100000c).write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try check(folder, makeApp(in: folder, name: "Fixture.app", binary: binary), binary)
    }

    private func makeApp(in folder: URL, name: String, binary: URL, bundleID: String = "test.oort.shortcut") throws -> URL {
        let app = folder.appendingPathComponent(name, isDirectory: true)
        let contents = app.appendingPathComponent("Contents", isDirectory: true)
        let executableFolder = contents.appendingPathComponent("MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: executableFolder, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: binary, to: executableFolder.appendingPathComponent("Fixture"))
        let info = ["CFBundleIdentifier": bundleID, "CFBundleExecutable": "Fixture",
                    "CFBundlePackageType": "APPL", "CFBundleDisplayName": "Paper Racer"]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))
        return app
    }
}
