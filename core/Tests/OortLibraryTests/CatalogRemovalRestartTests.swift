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

    func testEmptiedTrashConcludesTheRemoval() throws {
        for lost in ["bucket", "folder", "trash", "replaced folder"] {
            let fixture = try interruptedRemoval(count: 2)
            defer { fixture.cleanup() }
            for index in 0...1 { try files.removeItem(at: try fixture.target(index).deletingLastPathComponent()) }
            let games = fixture.sources[0].deletingLastPathComponent()
            if lost == "trash" { try files.removeItem(at: fixture.trash) }
            if lost.hasSuffix("folder") { try files.removeItem(at: games) }
            if lost == "replaced folder" { try files.createDirectory(at: games, withIntermediateDirectories: false) }
            try fixture.restart()
            try assertConcluded(fixture)
        }
    }

    func testOneFileGoneConcludesTheRemovalWithoutMovingTheOther() throws {
        for trashed in [true, false] {
            let fixture = try interruptedRemoval(count: 2)
            defer { fixture.cleanup() }
            let kept = trashed ? try fixture.target(1) : fixture.sources[1]
            if !trashed { try fixture.bringBack(1) }
            try files.removeItem(at: try fixture.target(0).deletingLastPathComponent())
            try fixture.restart()
            try assertConcluded(fixture)
            XCTAssertEqual(try Data(contentsOf: kept), Data([1]))
            XCTAssertEqual(files.fileExists(atPath: fixture.sources[1].path), !trashed)
        }
    }

    func testAnotherFileInThePlaceOfAGoneOneIsLeftAlone() throws {
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        // Written while the original still exists, so that the two never share an inode.
        try Data([9]).write(to: fixture.sources[0])
        try files.removeItem(at: try fixture.target(0).deletingLastPathComponent())
        try fixture.restart()
        try assertConcluded(fixture)
        XCTAssertEqual(try Data(contentsOf: fixture.sources[0]), Data([9]))
    }

    // Cut between the record and the catalog: the game never left the library, and it stays there.
    func testFileGoneBeforeTheCatalogChangedKeepsTheGame() throws {
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        try files.removeItem(at: try fixture.target(0).deletingLastPathComponent())
        let backup = fixture.catalog.appendingPathComponent("catalog.json.bak")
        try Data(contentsOf: backup).write(to: fixture.catalog.appendingPathComponent("catalog.json"))
        try assertConcluded(fixture, leaving: fixture.saved.games)
    }

    // A drive that is not connected hides its files and its Trash together: nothing says that they are gone.
    func testDisconnectedDriveStillWaits() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        let games = fixture.sources[0].deletingLastPathComponent()
        let away = fixture.root.appendingPathComponent("away")
        try files.createDirectory(at: away, withIntermediateDirectories: false)
        try files.moveItem(at: games, to: away.appendingPathComponent("games"))
        try files.moveItem(at: fixture.trash, to: away.appendingPathComponent("trash"))
        assertRefused(fixture, blocker: .originalFolderUnavailable)
        // An empty folder made at the same path is not the drive's.
        try files.createDirectory(at: games, withIntermediateDirectories: false)
        assertRefused(fixture, blocker: .unknown)
        try files.removeItem(at: games)
        try files.moveItem(at: away.appendingPathComponent("games"), to: games)
        try files.moveItem(at: away.appendingPathComponent("trash"), to: fixture.trash)
        try assertRestored(fixture)
    }

    // The root of every exFAT drive has the same inode and no creation date: it does not say which drive this is.
    func testAnotherExFATDriveOfTheSameNameStillWaits() throws {
        guard files.isExecutableFile(atPath: "/usr/bin/hdiutil") else {
            throw XCTSkip("Needs disk images to make two drives")
        }
        let root = files.temporaryDirectory.appendingPathComponent("catalog-restart-\(UUID())").resolvingSymlinksInPath()
        let drive = root.appendingPathComponent("OortT")
        try files.createDirectory(at: drive, withIntermediateDirectories: true)
        defer {
            try? hdiutil(["detach", "-force", drive.path]) // ignored: fixture cleanup
            try? files.removeItem(at: root) // ignored: only the disposable fixture is removed
        }
        let own = root.appendingPathComponent("own.dmg"), other = root.appendingPathComponent("other.dmg")
        for image in [own, other] {
            try hdiutil(["create", "-size", "10m", "-fs", "ExFAT", "-volname", "OortT", image.path])
        }
        func attach(_ image: URL) throws {
            try files.createDirectory(at: drive, withIntermediateDirectories: true)
            try hdiutil(["attach", "-nobrowse", "-noautoopen", "-mountpoint", drive.path, image.path])
        }
        try attach(own)
        let fixture = try interruptedRemoval(count: 1, drive: drive)
        try hdiutil(["detach", "-force", drive.path])
        try attach(other)
        // macOS usually gives the next drive the number of the one that left. Not left to chance here.
        try fixture.renumber(to: drive)
        assertRefused(fixture, blocker: .unknown)
        try hdiutil(["detach", "-force", drive.path])
        try attach(own)
        try fixture.renumber(to: drive)
        try assertRestored(fixture)
    }

    func testFolderGoneWithAFileStillInTheTrashStillRefuses() throws {
        let fixture = try interruptedRemoval(count: 1)
        defer { fixture.cleanup() }
        try files.removeItem(at: fixture.sources[0].deletingLastPathComponent())
        let target = try fixture.target(0)
        assertRefused(fixture, blocker: .originalFolderUnavailable)
        XCTAssertEqual(try Data(contentsOf: target), Data([0]))
    }

    // The removal under way reports its failure first; only the next opening may conclude it.
    func testFileLostDuringTheRemovalIsReportedThenConcluded() throws {
        let fixture = try interruptedRemoval(count: 2)
        defer { fixture.cleanup() }
        try assertRestored(fixture)
        let store = store(fixture)
        let current = try store.loadOrMigrate()
        let game = try XCTUnwrap(current.games.first)
        var draft = current
        draft.games = []
        XCTAssertThrowsError(try store.removeFiles(from: current, saving: draft, gameID: game.id,
                                                   files: fixture.sources) {
            if files.fileExists(atPath: fixture.sources[0].path) { try files.removeItem(at: fixture.sources[0]) }
        }) { XCTAssertTrue($0 is CatalogRemovalRecovery, "\($0)") }
        try assertConcluded(fixture)
        XCTAssertEqual(try Data(contentsOf: fixture.sources[1]), Data([1]))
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
        // Another volume's Trash says nothing about a file that is no longer there either.
        try files.removeItem(at: fixture.sources[0])
        assertRefused(fixture, blocker: .unknown)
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
    /// With an exFAT `drive`, the games are at its root and the removal stops before it moves the first file.
    private func interruptedRemoval(count: Int, drive: URL? = nil) throws -> Fixture {
        let root = drive?.deletingLastPathComponent()
            ?? files.temporaryDirectory.appendingPathComponent("catalog-restart-\(UUID())").resolvingSymlinksInPath()
        let games = drive ?? root.appendingPathComponent("games")
        let trash = drive?.appendingPathComponent(".Trashes/501") ?? root.appendingPathComponent("fixture-trash")
        try files.createDirectory(at: games, withIntermediateDirectories: true)
        try files.createDirectory(at: trash, withIntermediateDirectories: drive != nil)
        if drive == nil, try OortSystem.persistentEntryIdentity(at: games)?.birthSeconds == 0 {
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
        let current = catalog.appendingPathComponent("catalog.json")
        var record = Data(), changed = Data()
        do {
            _ = try store.removeFiles(from: saved, saving: draft, gameID: game.id, files: sources) {
                record = try Data(contentsOf: journal)
                changed = try Data(contentsOf: current)
            }
        } catch CatalogRemovalFailure.trashUnavailable where drive != nil {
            // exFAT refuses the move and the removal undoes itself. Cut just before, it leaves this catalog.
            try changed.write(to: current)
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

    private func store(_ fixture: Fixture) -> CatalogStore {
        CatalogStore(directory: fixture.catalog, publication: .atomic, kinds: .base, legacy: nil,
                     removalTrashDirectory: { _ in fixture.trash })
    }

    /// The library opens, the record is kept aside as it was, and a second opening finds nothing left to do.
    private func assertConcluded(_ fixture: Fixture, leaving games: [CatalogGame] = [],
                                 file: StaticString = #filePath, line: UInt = #line) throws {
        let record = try Data(contentsOf: fixture.journal)
        let before = try files.subpathsOfDirectory(atPath: fixture.root.path).filter { !$0.hasPrefix("catalog/") }
        let opened = try store(fixture).loadOrMigrate()
        XCTAssertEqual(opened.games, games, file: file, line: line)
        XCTAssertEqual(try store(fixture).loadOrMigrate(), opened, file: file, line: line)
        XCTAssertFalse(files.fileExists(atPath: fixture.journal.path), file: file, line: line)
        let archive = fixture.catalog.appendingPathComponent(LibraryPaths.inheritedRemoval)
        XCTAssertEqual(try Data(contentsOf: archive), record, file: file, line: line)
        let after = try files.subpathsOfDirectory(atPath: fixture.root.path).filter { !$0.hasPrefix("catalog/") }
        XCTAssertEqual(after.sorted(), before.sorted(), "No game file may move", file: file, line: line)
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
        func restart() throws { try renumber { $0 + 1 } }

        /// The record's volume under the number that `drive` has now.
        func renumber(to drive: URL) throws {
            let device = Int(try XCTUnwrap(try OortSystem.persistentEntryIdentity(at: drive)).device)
            try renumber { _ in device }
        }

        private func renumber(_ change: (Int) -> Int) throws {
            try rewrite { item in
                for key in ["identity", "origin", "trash"] {
                    var entry = try XCTUnwrap(item[key] as? [String: Any])
                    entry["device"] = change(try XCTUnwrap(entry["device"] as? Int))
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
