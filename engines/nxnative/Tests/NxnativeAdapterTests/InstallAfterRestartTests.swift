import Foundation
import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// An installation can be interrupted, or wait for its game to close, and be taken up again after a restart.
/// A volume's device number is not kept from one start to the next.
final class InstallAfterRestartTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!
    private var final: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("OortRestart-\(UUID().uuidString)").resolvingSymlinksInPath()
        // A name of its own, to be found again in the test process's Trash.
        final = root.appendingPathComponent("Apps/Final-\(UUID().uuidString).app")
        try fm.createDirectory(at: final.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) }

    func testAReplacementStoppedAfterPublicationIsFinished() throws {
        for copied in [false, true] {
            let temp = try makeApp("Temp-\(copied)", marker: "new")
            try makeApp(at: final, marker: "old")
            try interrupt(temp, copied: copied)
            try StoredRecord.restart(try receipt())
            XCTAssertNoThrow(try BuildOutputInstaller.install(tempApp: temp, finalApp: final), "copied: \(copied)")
            XCTAssertEqual(try marker(final), "new")
            XCTAssertFalse(fm.fileExists(atPath: temp.path), "copied: \(copied)")
            XCTAssertEqual(try hidden(".nxlibrary-incoming-"), [])
            XCTAssertEqual(try trashed(), ["old"], "copied: \(copied)")
            try emptyTrash()
            try fm.removeItem(at: final)
            try fm.removeItem(at: receipt())
        }
    }

    func testAPreparedAppIsPublished() throws {
        for copied in [false, true] {
            let temp = try makeApp("Temp-\(copied)", marker: "new")
            try makeApp(at: final, marker: "old")
            var io = BuildInstallIO()
            io.sameVolume = { _, _ in !copied }
            io.publish = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
            XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
            try StoredRecord.restart(try receipt())
            XCTAssertNoThrow(try BuildOutputInstaller.install(tempApp: temp, finalApp: final), "copied: \(copied)")
            XCTAssertEqual(try marker(final), "new")
            XCTAssertEqual(try trashed(), ["old"], "copied: \(copied)")
            try emptyTrash()
            try fm.removeItem(at: final)
            try fm.removeItem(at: receipt())
        }
    }

    func testAFinishedInstallationIsAcknowledgedAfterItsSourceWasCleanedUp() throws {
        let temp = try makeApp("Temp", marker: "new")
        try makeApp(at: final, marker: "old")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        try StoredRecord.restart(try receipt())
        XCTAssertNoThrow(try BuildOutputInstaller.install(tempApp: temp, finalApp: final))
        XCTAssertEqual(try marker(final), "new")
    }

    func testAReplacedAppIsStillRefused() throws {
        let temp = try makeApp("Temp", marker: "new")
        try makeApp(at: final, marker: "old")
        var io = BuildInstallIO()
        io.publish = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        try fm.moveItem(at: final, to: root.appendingPathComponent("Original.app"))
        try makeApp(at: final, marker: "other")
        try StoredRecord.restart(try receipt())
        assertDestinationChanged { try BuildOutputInstaller.install(tempApp: temp, finalApp: self.final) }
        XCTAssertEqual(try marker(final), "other")
        XCTAssertEqual(try marker(temp), "new")
    }

    // Without the rule that entries of one volume stay on one volume, this receipt would be accepted.
    func testAnAppOnAnotherVolumeIsStillRefused() throws {
        let temp = try makeApp("Temp", marker: "new")
        try makeApp(at: final, marker: "old")
        var io = BuildInstallIO()
        io.publish = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        let saved = try receipt()
        let bytes = try Data(contentsOf: saved)
        let apps = final.deletingLastPathComponent()
        try fm.moveItem(at: apps, to: root.appendingPathComponent("Old apps"))
        try fm.createDirectory(at: apps, withIntermediateDirectories: false)
        try mountDisk(at: apps)
        try makeApp(at: final, marker: "other disk")
        try bytes.write(to: saved)
        // Give the receipt the other app's number and date: only its volume tells them apart.
        try StoredRecord.restart(saved, naming: ["previous": final])
        assertDestinationChanged { try BuildOutputInstaller.install(tempApp: temp, finalApp: self.final) }
        XCTAssertEqual(try marker(final), "other disk")
        XCTAssertEqual(try marker(temp), "new")
    }

    // The app that was replaced waits at the reserved path: deleting it there would lose it for good.
    func testTheNextBuildSendsTheReplacedAppToTheTrash() throws {
        for older in [false, true] {
            let temp = try makeApp("Temp-\(older)", marker: "new")
            try makeApp(at: final, marker: "old")
            try interrupt(temp, copied: true)
            try StoredRecord.restart(try receipt(), withoutDates: older)
            let next = try makeApp("Next-\(older)", marker: "next")
            try BuildOutputInstaller.install(tempApp: next, finalApp: final)
            XCTAssertEqual(try marker(final), "next")
            XCTAssertEqual(Set(try trashed()), ["old", "new"], "older receipt: \(older)")
            XCTAssertEqual(try hidden(".nxlibrary-incoming-"), [])
            try emptyTrash()
            try fm.removeItem(at: final)
            try fm.removeItem(at: receipt())
        }
    }

    func testAReceiptOfAnOlderVersionStillWorksDuringTheSameStart() throws {
        let temp = try makeApp("Temp", marker: "new")
        try makeApp(at: final, marker: "old")
        try interrupt(temp, copied: false)
        try StoredRecord.rewrite(try receipt(), withoutDates: true)
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try trashed(), ["old"])
    }

    // MARK: - A build that waits for its game to close

    func testAWaitingBuildIsInstalled() throws {
        var game = try waitingGame()
        game = try reloaded(game, restarted: true)
        XCTAssertEqual(try PendingInstaller.install(&game), .installed)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertNil(game.pendingInstall)
    }

    func testAWaitingBuildAlreadyPublishedIsAcknowledged() throws {
        var game = try waitingGame()
        let pending = try XCTUnwrap(game.pendingInstall)
        var io = BuildInstallIO()
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: pending.tempApp, finalApp: final,
                                                              expectedDestination: pending.expectedDestination, io: io))
        try StoredRecord.restart(try receipt())
        game = try reloaded(game, restarted: true)
        XCTAssertEqual(try PendingInstaller.install(&game), .installed)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try trashed(), ["old"])
    }

    func testAWaitingBuildStillRefusesAReplacedApp() throws {
        var game = try waitingGame()
        try fm.moveItem(at: final, to: root.appendingPathComponent("Original.app"))
        try makeApp(at: final, marker: "other")
        game = try reloaded(game, restarted: true)
        XCTAssertThrowsError(try PendingInstaller.install(&game))
        XCTAssertEqual(try marker(final), "other")
        XCTAssertNotNil(game.pendingInstall)
    }

    func testAWaitingBuildOfAnOlderVersionStillWorksDuringTheSameStart() throws {
        var game = try reloaded(try waitingGame(), restarted: false, withoutDates: true)
        XCTAssertEqual(try PendingInstaller.install(&game), .installed)
        XCTAssertEqual(try marker(final), "new")
    }

    // MARK: - A waiting build given up for a newer one

    // An exchange on one disk puts the replaced app where the build was: deleting it there would lose it for good.
    func testTheNextBuildSendsAReplacedAppLeftInTheWaitingFolderToTheTrash() throws {
        for (held, record) in giveUpCases {
            var game = try waitingGame()
            let pending = try XCTUnwrap(game.pendingInstall)
            var io = BuildInstallIO()
            io.afterPublish = { throw CocoaError(.userCancelled) }
            XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: pending.tempApp, finalApp: final,
                                                                  expectedDestination: pending.expectedDestination, io: io))
            XCTAssertEqual(try marker(pending.tempApp), "old")
            game = try reloaded(game, record)
            try giveUp(&game, held: held)
            // Built and installed at once, the next build also replaced the app that was in place.
            XCTAssertEqual(Set(try trashed()), held ? ["old"] : ["old", "new"], "held: \(held), record: \(record)")
            XCTAssertFalse(fm.fileExists(atPath: pending.folder.path))
            try startAgain()
        }
    }

    func testTheNextBuildStillDeletesAWaitingBuild() throws {
        for (held, record) in giveUpCases {
            for first in [false, true] {
                var game = try waitingGame(first: first)
                let folder = try XCTUnwrap(game.pendingInstall?.folder)
                game = try reloaded(game, first ? .same : record)
                try giveUp(&game, held: held)
                XCTAssertEqual(try trashed(), held || first ? [] : ["old"], "held: \(held), record: \(record), first: \(first)")
                XCTAssertFalse(fm.fileExists(atPath: folder.path))
                try startAgain()
            }
        }
    }

    // Such a record cannot tell which app waits in the folder.
    func testTheNextBuildSendsAnAppOfAnUnknownOriginToTheTrash() throws {
        var game = try waitingGame()
        game.pendingInstall?.expectedDestination = nil
        try giveUp(&game, held: true)
        XCTAssertEqual(try trashed(), ["new"])
    }

    func testAReplacedAppTheTrashRefusesStaysInItsFolder() throws {
        var game = try waitingGame()
        let pending = try XCTUnwrap(game.pendingInstall)
        var io = BuildInstallIO()
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: pending.tempApp, finalApp: final, io: io))
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: pending.folder.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: pending.folder.path) } // ignored: cleanup
        PendingInstaller.discard(&game)
        XCTAssertNil(game.pendingInstall)
        XCTAssertEqual(try trashed(), [])
        XCTAssertEqual(try marker(pending.tempApp), "old")
    }

    // MARK: - Fixtures

    private enum SavedRecord: CaseIterable { case same, restarted, older, olderRestarted }

    /// The next build waits too (`held`) or is installed at once, for each way the saved record can come back.
    private var giveUpCases: [(held: Bool, record: SavedRecord)] {
        [true, false].flatMap { held in SavedRecord.allCases.map { (held, $0) } }
    }

    private func reloaded(_ game: PortedGame, _ record: SavedRecord) throws -> PortedGame {
        if record == .same { return try JSONDecoder().decode(PortedGame.self, from: JSONEncoder().encode(game)) }
        return try reloaded(game, restarted: record != .older, withoutDates: record != .restarted)
    }

    private func giveUp(_ game: inout PortedGame, held: Bool) throws {
        let next = try makeApp("Next", marker: "next")
        if held {
            let pending = PendingInstall(tempApp: next, finalApp: final, record: BuildRecord(), toolchain: ToolchainInfo(),
                                         expectedDestination: BuildOutputInstaller.expectedDestination(at: final))
            PendingInstaller.hold(pending, for: &game)
            XCTAssertEqual(game.pendingInstall, pending)
            XCTAssertEqual(try marker(next), "next")
        } else {
            try BuildOutputInstaller.install(tempApp: next, finalApp: final)
            PendingInstaller.discard(&game)
            XCTAssertNil(game.pendingInstall)
            XCTAssertEqual(try marker(final), "next")
        }
    }

    private func startAgain() throws {
        try emptyTrash()
        try fm.removeItem(at: root)
        try fm.createDirectory(at: final.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    private func makeApp(at app: URL, marker: String) throws {
        try fm.createDirectory(at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data(marker.utf8).write(to: app.appendingPathComponent("Contents/Info.plist"))
    }

    private func makeApp(_ name: String, marker: String) throws -> URL {
        // As in the app, a build carries the name of the app it becomes.
        let app = root.appendingPathComponent("Temp/\(name)/\(final.lastPathComponent)")
        try makeApp(at: app, marker: marker)
        return app
    }

    private func marker(_ app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("Contents/Info.plist"), encoding: .utf8)
    }

    /// Stops once the new app is in place, before the old one is put away.
    private func interrupt(_ temp: URL, copied: Bool) throws {
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in !copied }
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "new")
    }

    private func assertDestinationChanged(_ install: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try install(), file: file, line: line) {
            guard case .replaceFailed(let reason)? = $0 as? BuildInstallError else {
                return XCTFail("\($0)", file: file, line: line)
            }
            XCTAssertEqual(reason, "The destination changed since this installation started.", file: file, line: line)
        }
    }

    private func hidden(_ prefix: String) throws -> [URL] {
        try fm.contentsOfDirectory(at: final.deletingLastPathComponent(), includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(prefix) }
    }

    private func receipt() throws -> URL { try XCTUnwrap(try hidden(".nxlibrary-install-").first) }

    /// This test's apps in the test process's own Trash.
    private func trashItems() throws -> [URL] {
        let trash = try XCTUnwrap(OortSystem.currentTrash.root, "a test process gets a Trash of its own")
        let name = final.deletingPathExtension().lastPathComponent
        return try fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(name) }
    }

    private func trashed() throws -> [String] { try trashItems().map(marker) }
    private func emptyTrash() throws { for item in try trashItems() { try fm.removeItem(at: item) } }

    /// `first`: no app is installed yet.
    private func waitingGame(first: Bool = false) throws -> PortedGame {
        let temp = try makeApp("Held", marker: "new")
        if !first { try makeApp(at: final, marker: "old") }
        var game = PortedGame(name: "Game", url: final, platform: .macApp, sizeBytes: 1,
                              modificationDate: Date(timeIntervalSince1970: 0), versionString: "1.0.0")
        game.pendingInstall = PendingInstall(tempApp: temp, finalApp: final, record: BuildRecord(), toolchain: ToolchainInfo(),
                                             expectedDestination: BuildOutputInstaller.expectedDestination(at: final))
        return game
    }

    private func reloaded(_ game: PortedGame, restarted: Bool, withoutDates: Bool = false) throws -> PortedGame {
        let file = root.appendingPathComponent("game.json")
        try JSONEncoder().encode(game).write(to: file)
        if restarted { try StoredRecord.restart(file, withoutDates: withoutDates) }
        else { try StoredRecord.rewrite(file, withoutDates: withoutDates) }
        return try JSONDecoder().decode(PortedGame.self, from: Data(contentsOf: file))
    }

    private func mountDisk(at folder: URL) throws {
        let image = root.appendingPathComponent("other-volume.dmg")
        try StoredRecord.mountDisk(image, at: folder)
        addTeardownBlock { StoredRecord.unmountDisk(at: folder) }
    }
}

/// Rewrites a record on disk as a restart, or an older version, would have left it.
enum StoredRecord {
    /// The same volumes under other device numbers. `naming` puts another entry's number and date in a field.
    static func restart(_ file: URL, withoutDates: Bool = false, naming: [String: URL] = [:]) throws {
        try rewrite(file, withoutDates: withoutDates, naming: naming, deviceShift: 1)
    }

    static func rewrite(_ file: URL, withoutDates: Bool, naming: [String: URL] = [:], deviceShift: Int64 = 0) throws {
        var changed = 0
        func visit(_ value: Any, name: String?) throws -> Any {
            if let list = value as? [Any] { return try list.map { try visit($0, name: nil) } }
            guard var entry = value as? [String: Any] else { return value }
            guard let device = entry["device"] as? Int64, entry["inode"] != nil else {
                for (key, child) in entry { entry[key] = try visit(child, name: key) }
                return entry
            }
            changed += 1
            entry["device"] = device + deviceShift
            if let other = name.flatMap({ naming[$0] }) {
                let found = try XCTUnwrap(try OortSystem.persistentEntryIdentity(at: other))
                entry["inode"] = found.inode
                entry["type"] = found.type
                entry["birthSeconds"] = found.birthSeconds
                entry["birthNanoseconds"] = found.birthNanoseconds
            }
            if withoutDates { for key in ["type", "birthSeconds", "birthNanoseconds"] { entry[key] = nil } }
            return entry
        }
        let record = try visit(JSONSerialization.jsonObject(with: Data(contentsOf: file)), name: nil)
        XCTAssertGreaterThan(changed, 0, "The record names no entry")
        try JSONSerialization.data(withJSONObject: record).write(to: file)
    }

    static func mountDisk(_ image: URL, at folder: URL) throws {
        try hdiutil(["create", "-quiet", "-size", "10m", "-fs", "HFS+", "-volname", "OortT", image.path])
        try hdiutil(["attach", "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", folder.path, image.path])
    }

    static func unmountDisk(at folder: URL) {
        try? hdiutil(["detach", "-quiet", "-force", folder.path]) // ignored: fixture cleanup
    }

    private static func hdiutil(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw XCTSkip("hdiutil \(arguments[0]) failed") }
    }
}
