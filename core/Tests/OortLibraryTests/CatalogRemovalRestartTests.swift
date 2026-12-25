import Foundation
import XCTest
@testable import OortLibrary

/// The removal record is read after an interruption, often after a restart. A volume's device number
/// is not kept from one start to the next, and a Trash can refuse to be opened.
final class CatalogRemovalRestartTests: XCTestCase {
    private let files = FileManager.default

    func testRestartWithEveryFileStillInPlace() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try fixture.bringBack(0)
        try fixture.bringBack(1)
        try fixture.restart()
        try assertRestored(fixture)
    }

    func testRestartWithEveryFileInTheTrash() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try fixture.restart()
        try assertRestored(fixture)
    }

    func testRestartWithOnlyOneOfTwoFilesMoved() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try fixture.bringBack(1)
        try fixture.restart()
        try assertRestored(fixture)
    }

    func testRecoveryCutAfterARestartCanBeRunAgain() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try fixture.restart()
        let cut = CatalogPublication { _, _, _, _ in throw POSIXError(.EIO) }
        let interrupted = CatalogStore(directory: fixture.catalog, publication: cut, kinds: .base, legacy: nil,
                                       removalTrashDirectory: { _ in fixture.trash })
        XCTAssertThrowsError(try interrupted.loadOrMigrate()) { XCTAssertTrue($0 is CatalogRemovalRecovery) }
        for (index, source) in fixture.sources.enumerated() {
            XCTAssertEqual(try Data(contentsOf: source), Data([UInt8(index)]))
        }
        XCTAssertTrue(files.fileExists(atPath: fixture.journal.path))
        try assertRestored(fixture)
    }

    func testTrashThatCannotBeOpenedNoLongerBlocksFilesThatAreInPlace() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        // What 0.6.3 could leave: the files never moved, their empty folders already made in the Trash.
        try fixture.bringBack(0, keepingBucket: true)
        try fixture.bringBack(1, keepingBucket: true)
        try refuseToOpen(fixture.trash)
        defer { allowOpening(fixture.trash) }
        try assertRestored(fixture)
    }

    func testTrashThatCannotBeOpenedStillGivesFilesBack() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try refuseToOpen(fixture.trash)
        defer { allowOpening(fixture.trash) }
        try assertRestored(fixture)
    }

    func testRestartStillRefusesAReplacedFolder() throws {
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        try fixture.bringBack(0)
        let games = fixture.sources[0].deletingLastPathComponent()
        let old = fixture.root.appendingPathComponent("old-games")
        try files.moveItem(at: games, to: old)
        try files.createDirectory(at: games, withIntermediateDirectories: false)
        try files.moveItem(at: old.appendingPathComponent(fixture.sources[0].lastPathComponent), to: fixture.sources[0])
        try fixture.restart()
        assertRefused(fixture, blocker: .unknown)
        XCTAssertEqual(try Data(contentsOf: fixture.sources[0]), Data([0]))
    }

    func testRestartStillRefusesAnOccupiedDestination() throws {
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        try Data([9]).write(to: fixture.sources[0])
        let target = try fixture.target(0)
        try fixture.restart()
        assertRefused(fixture, blocker: .originalLocationOccupied)
        XCTAssertEqual(try Data(contentsOf: fixture.sources[0]), Data([9]))
        XCTAssertEqual(try Data(contentsOf: target), Data([0]))
    }

    // Without the rule that entries of one volume stay on one volume, this record would be accepted.
    func testRestartStillRefusesATrashOnAnotherVolume() throws {
        guard files.isExecutableFile(atPath: "/usr/bin/hdiutil") else {
            throw XCTSkip("Needs a disk image to make a second volume")
        }
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        try fixture.bringBack(0)
        try fixture.restart()
        let image = fixture.root.appendingPathComponent("other-volume.dmg")
        try files.moveItem(at: fixture.trash, to: fixture.root.appendingPathComponent("old-trash"))
        try files.createDirectory(at: fixture.trash, withIntermediateDirectories: false)
        try hdiutil(["create", "-size", "10m", "-fs", "HFS+", "-volname", "OortT", image.path])
        try hdiutil(["attach", "-nobrowse", "-noautoopen", "-mountpoint", fixture.trash.path, image.path])
        defer { try? hdiutil(["detach", "-force", fixture.trash.path]) } // ignored: fixture cleanup
        let other = try XCTUnwrap(try OortSystem.persistentEntryIdentity(at: fixture.trash))
        // Give the record the other folder's number and date: only its volume tells them apart.
        try fixture.rewrite { item in
            var trash = try XCTUnwrap(item["trash"] as? [String: Any])
            trash["inode"] = other.inode
            trash["birthSeconds"] = other.birthSeconds
            trash["birthNanoseconds"] = other.birthNanoseconds
            item["trash"] = trash
        }
        assertRefused(fixture, blocker: .unknown)
        XCTAssertEqual(try Data(contentsOf: fixture.sources[0]), Data([0]))
    }

    private func hdiutil(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw XCTSkip("hdiutil \(arguments[0]) failed") }
    }

    /// A removal that moved every file and stopped before it could drop its record.
    private func interruptedRemoval(count: Int) throws -> Fixture {
        let root = files.temporaryDirectory.appendingPathComponent("catalog-restart-\(UUID())").resolvingSymlinksInPath()
        let games = root.appendingPathComponent("games"), trash = root.appendingPathComponent("fixture-trash")
        try files.createDirectory(at: games, withIntermediateDirectories: true)
        try files.createDirectory(at: trash, withIntermediateDirectories: false)
        if try OortSystem.persistentEntryIdentity(at: games)?.birthSeconds == 0 {
            throw XCTSkip("Without creation dates, the device number stays required")
        }
        let sources = (0..<count).map { games.appendingPathComponent("game\($0).fixture") }
        for (index, source) in sources.enumerated() { try Data([UInt8(index)]).write(to: source) }
        let catalog = root.appendingPathComponent("catalog")
        let journal = catalog.appendingPathComponent("catalog-removal-pending.json")
        let store = CatalogStore(directory: catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in trash })
        let game = CatalogGame(steam: SteamCatalogGame(appID: 42, name: "Fixture"))
        var draft = try store.loadOrMigrate()
        draft.games = [game]
        let saved = try store.save(draft, expectedRevision: draft.revision)
        draft = saved
        draft.games = []
        var record = Data()
        _ = try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: sources) {
            record = try Data(contentsOf: journal)
        }
        try record.write(to: journal)
        return Fixture(root: root, trash: trash, catalog: catalog, journal: journal, saved: saved, sources: sources)
    }

    private func assertRestored(_ fixture: Fixture, file: StaticString = #filePath, line: UInt = #line) throws {
        let store = CatalogStore(directory: fixture.catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in fixture.trash })
        XCTAssertEqual(try store.loadOrMigrate().games, fixture.saved.games, file: file, line: line)
        for (index, source) in fixture.sources.enumerated() {
            XCTAssertEqual(try Data(contentsOf: source), Data([UInt8(index)]), file: file, line: line)
        }
        XCTAssertFalse(files.fileExists(atPath: fixture.journal.path), file: file, line: line)
        allowOpening(fixture.trash)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: fixture.trash.path), [], file: file, line: line)
    }

    private func assertRefused(_ fixture: Fixture, blocker: CatalogRemovalRecovery.Blocker,
                               file: StaticString = #filePath, line: UInt = #line) {
        let store = CatalogStore(directory: fixture.catalog, publication: .atomic, kinds: .base, legacy: nil,
                                 removalTrashDirectory: { _ in fixture.trash })
        XCTAssertThrowsError(try store.loadOrMigrate(), file: file, line: line) {
            XCTAssertEqual(($0 as? CatalogRemovalRecovery)?.blocker, blocker, "\($0)", file: file, line: line)
        }
        XCTAssertTrue(files.fileExists(atPath: fixture.journal.path), file: file, line: line)
    }

    /// It can still be listed by name and written to, not opened for synchronization.
    private func refuseToOpen(_ trash: URL) throws {
        do { try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: trash.path) }
        catch { throw XCTSkip("This filesystem cannot set the fixture's directory permissions") }
        do {
            try CatalogPublication.synchronize(trash)
            allowOpening(trash)
            throw XCTSkip("This system can synchronize a directory without read permission")
        } catch let error as POSIXError where error.code == .EACCES {}
    }

    private func allowOpening(_ trash: URL) {
        try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path) // ignored: fixture cleanup
    }

    private struct Fixture {
        let root, trash, catalog, journal: URL
        let saved: CatalogDocument
        let sources: [URL]

        func target(_ index: Int) throws -> URL {
            let record = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: journal)) as? [String: Any])
            let items = try XCTUnwrap(record["items"] as? [[String: Any]])
            return try XCTUnwrap(URL(string: try XCTUnwrap(items[index]["target"] as? String)))
        }

        func bringBack(_ index: Int, keepingBucket: Bool = false) throws {
            let moved = try target(index)
            try FileManager.default.moveItem(at: moved, to: sources[index])
            if !keepingBucket { try FileManager.default.removeItem(at: moved.deletingLastPathComponent()) }
        }

        func rewrite(_ change: (inout [String: Any]) throws -> Void) throws {
            var record = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: journal)) as? [String: Any])
            var items = try XCTUnwrap(record["items"] as? [[String: Any]])
            for index in items.indices { try change(&items[index]) }
            record["items"] = items
            try JSONSerialization.data(withJSONObject: record).write(to: journal)
        }

        /// The same volume under another device number, as after a restart.
        func restart() throws {
            try rewrite { item in
                for key in ["identity", "origin", "trash"] {
                    var entry = try XCTUnwrap(item[key] as? [String: Any])
                    entry["device"] = try XCTUnwrap(entry["device"] as? Int) + 1
                    item[key] = entry
                }
            }
        }

        func cleanup() {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: trash.path) // ignored: fixture cleanup
            try? FileManager.default.removeItem(at: root) // ignored: only the disposable fixture is removed
        }
    }
}
