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

    func testTrashThatCannotBeOpenedDoesNotBlockTheCatalog() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("catalog-removal-\(UUID())").resolvingSymlinksInPath()
        let trash = root.appendingPathComponent("fixture-trash")
        try files.createDirectory(at: trash, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) } // ignored: fixture cleanup
        do { try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: trash.path) }
        catch { throw XCTSkip("This filesystem cannot set the fixture's directory permissions") }
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path) } // ignored: fixture cleanup
        do {
            try CatalogPublication.synchronize(trash)
            throw XCTSkip("This system can synchronize a directory without read permission")
        } catch let error as POSIXError where error.code == .EACCES {
            // The test needs a directory that can be inspected but cannot be opened for synchronization.
        }
        let catalog = root.appendingPathComponent("catalog")
        let journal = catalog.appendingPathComponent("catalog-removal-pending.json")
        let store = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in trash })
        let source = root.appendingPathComponent("game.fixture")
        let original = Data([1, 2])
        try original.write(to: source)
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        var draft = try store.loadOrMigrate()
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []

        XCTAssertThrowsError(try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: [source]) {}) {
            guard case .trashUnavailable? = $0 as? CatalogRemovalFailure else { return XCTFail("Unexpected error: \($0)") }
        }
        XCTAssertFalse(files.fileExists(atPath: journal.path))
        XCTAssertEqual(try store.loadOrMigrate(), saved)
        XCTAssertEqual(try Data(contentsOf: source), original)
    }

    func testCatalogOnlyRemovalDoesNotPublishAFileRecoveryJournal() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("catalog-removal-\(UUID())").resolvingSymlinksInPath()
        defer { try? files.removeItem(at: root) } // ignored: fixture cleanup
        let journal = root.appendingPathComponent("catalog-removal-pending.json")
        let publication = CatalogPublication { staged, destination, replacing, validate in
            XCTAssertFalse(FileManager.default.fileExists(atPath: journal.path),
                           "A catalog-only edit must not leave a file recovery record")
            try CatalogPublication.atomic.publish(staged, destination, replacing, validate)
        }
        let store = CatalogStore(directory: root, publication: publication, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in throw POSIXError(.EACCES) })
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        var draft = try store.loadOrMigrate()
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []

        _ = try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: []) {
            XCTFail("No files to move")
        }
        XCTAssertTrue(try store.loadOrMigrate().games.isEmpty)
    }

    func testCatalogOnlyRemovalWithUncertainSaveDoesNotClaimFilesNeedRecovery() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent("catalog-removal-\(UUID())").resolvingSymlinksInPath()
        defer { try? files.removeItem(at: root) } // ignored: fixture cleanup
        let journal = root.appendingPathComponent("catalog-removal-pending.json")
        let store = CatalogStore(directory: root, publication: .atomic, kinds: .base, legacy: nil)
        var draft = try store.loadOrMigrate()
        draft.games = [CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        let gameID = try XCTUnwrap(saved.games.first).id
        draft = saved
        draft.games = []
        let failedSync = CatalogPublication(syncDirectory: { _ in throw POSIXError(.EIO) },
                                            publish: CatalogPublication.atomic.publish)
        let unreliable = CatalogStore(directory: root, publication: failedSync, kinds: .base, legacy: nil)

        XCTAssertThrowsError(try unreliable.removeFiles(from: saved, saving: draft, gameID: gameID, files: []) {}) {
            XCTAssertEqual($0 as? CatalogStoreError, .commitUncertain, "Unexpected error: \($0)")
        }
        XCTAssertFalse(files.fileExists(atPath: journal.path))
        XCTAssertTrue(try store.loadOrMigrate().games.isEmpty, "A fresh load determines whether the edit was published")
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
        let independent = root.appendingPathComponent("independent.fixture")
        let first = root.appendingPathComponent("first.fixture"), second = root.appendingPathComponent("second.fixture")
        let original = Data([1, 2]), replacement = Data([7, 8])
        try Data([4]).write(to: independent)
        try original.write(to: first)
        try Data([3]).write(to: second)
        var draft = try store.loadOrMigrate()
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []
        var attempts = 0
        XCTAssertThrowsError(try store.removeFiles(from: saved, saving: draft, gameID: game.id,
                                                   files: [independent, first, second]) {
            attempts += 1
            if attempts == 3 {
                try replacement.write(to: first, options: .withoutOverwriting)
                throw POSIXError(.EIO)
            }
        }) { XCTAssertTrue($0 is CatalogRemovalRecovery) }

        XCTAssertEqual(try Data(contentsOf: independent), Data([4]), "One blocked path must not stop other files coming back")
        let reopened = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                    removalTrashDirectory: { _ in trash })
        XCTAssertThrowsError(try reopened.loadOrMigrate()) { XCTAssertTrue($0 is CatalogRemovalRecovery) }
        XCTAssertEqual(try Data(contentsOf: first), replacement, "Recovery must not overwrite the replacement")
        XCTAssertTrue(files.fileExists(atPath: journal.path))
        let bucket = try XCTUnwrap(try files.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).first {
            files.fileExists(atPath: $0.appendingPathComponent(first.lastPathComponent).path)
        })
        XCTAssertEqual(try Data(contentsOf: bucket.appendingPathComponent(first.lastPathComponent)), original)

        try files.removeItem(at: first) // Only the synthetic blocker just created above.
        let restored = try reopened.loadOrMigrate()
        XCTAssertEqual(restored.games, [game])
        XCTAssertEqual(try Data(contentsOf: independent), Data([4]))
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
