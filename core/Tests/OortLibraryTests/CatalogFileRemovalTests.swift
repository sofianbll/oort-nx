import Foundation
import XCTest
@testable import OortLibrary

final class CatalogFileRemovalTests: XCTestCase {
    // Without the Trash containment guard, removing a file already in the Trash moves it again and drops its library record.
    func testRemovalRefusesAFileAlreadyInTrash() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("catalog-removal-\(UUID())").resolvingSymlinksInPath()
        let trash = root.appendingPathComponent("fixture-trash")
        try files.createDirectory(at: trash, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) } // ignored: only the disposable fixture is removed
        let source = trash.appendingPathComponent("already-trashed.fixture")
        let bytes = Data([42])
        try bytes.write(to: source)

        let catalog = root.appendingPathComponent("catalog")
        let store = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in trash })
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        var draft = try store.loadOrMigrate()
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []

        XCTAssertThrowsError(try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: [source]) {}) {
            guard case .trashUnavailable? = $0 as? CatalogRemovalFailure else { return XCTFail("Unexpected error: \($0)") }
        }
        XCTAssertEqual(try store.loadOrMigrate(), saved)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: trash.path), [source.lastPathComponent])
    }

    func testInterruptedRemovalKeepsReplacementAndReplaysFromTheJournal() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("catalog-removal-\(UUID())").resolvingSymlinksInPath()
        let trash = root.appendingPathComponent("fixture-trash")
        try files.createDirectory(at: trash, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        let catalog = root.appendingPathComponent("catalog")
        let journal = catalog.appendingPathComponent("catalog-removal-pending.json")
        let store = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in trash })
        let first = root.appendingPathComponent("first.fixture"), second = root.appendingPathComponent("second.fixture")
        let original = Data([1, 2]), replacement = Data([7, 8])
        try original.write(to: first)
        try Data([3]).write(to: second)
        var draft = try store.loadOrMigrate()
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []
        var moved = false
        XCTAssertThrowsError(try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: [first, second]) {
            if moved {
                try replacement.write(to: first, options: .withoutOverwriting)
                throw POSIXError(.EIO)
            }
            moved = true
        }) { XCTAssertTrue($0 is CatalogRemovalRecovery) }

        let reopened = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                    removalTrashDirectory: { _ in trash })
        XCTAssertThrowsError(try reopened.loadOrMigrate()) { XCTAssertTrue($0 is CatalogRemovalRecovery) }
        XCTAssertEqual(try Data(contentsOf: first), replacement, "Recovery must not overwrite the replacement")
        XCTAssertTrue(files.fileExists(atPath: journal.path))
        let bucket = try XCTUnwrap(try files.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).first)
        XCTAssertEqual(try Data(contentsOf: bucket.appendingPathComponent(first.lastPathComponent)), original)

        try files.removeItem(at: first) // Only the synthetic blocker just created above.
        let restored = try reopened.loadOrMigrate()
        XCTAssertEqual(restored.games, [game])
        XCTAssertEqual(try Data(contentsOf: first), original)
        XCTAssertEqual(try Data(contentsOf: second), Data([3]))
        XCTAssertFalse(files.fileExists(atPath: journal.path))
        XCTAssertEqual(try reopened.loadOrMigrate(), restored)
        XCTAssertTrue(try files.contentsOfDirectory(atPath: trash.path).isEmpty)

        draft = restored
        draft.games = []
        _ = try reopened.removeFiles(from: restored, saving: draft, gameID: game.id, files: [first, second]) {}
        XCTAssertTrue(try reopened.loadOrMigrate().games.isEmpty)
        XCTAssertFalse(files.fileExists(atPath: first.path))
        XCTAssertFalse(files.fileExists(atPath: second.path))
        XCTAssertEqual(try files.contentsOfDirectory(atPath: trash.path).count, 2)
        XCTAssertFalse(files.fileExists(atPath: journal.path))
    }
}
