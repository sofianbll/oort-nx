import CryptoKit
import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class BuildOutputInstallerTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NXInstall-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func makeApp(_ name: String, marker: String) throws -> URL {
        let app = root.appendingPathComponent(name)
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try marker.write(to: app.appendingPathComponent("Contents/Info.plist"),
                         atomically: true, encoding: .utf8)
        return app
    }

    func testReplacesOldApp() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8),
                       "new")
    }

    func testCompletedInstallCanBeRetriedAfterItsSourceWasCleanedUp() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertNoThrow(try BuildOutputInstaller.install(tempApp: temp, finalApp: final))
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")
    }

    func testAnInterruptedReplacementKeepsAnAppAtTheFinalPath() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        let fm = InterruptAfterMovingCurrentApp(current: final)
        _ = try? BuildOutputInstaller.install(tempApp: temp, finalApp: final, fileManager: fm)
        XCTAssertTrue(FileManager.default.fileExists(atPath: final.appendingPathComponent("Contents/Info.plist").path))
    }

    private func marker(_ app: URL) throws -> String {
        try String(contentsOf: app.appendingPathComponent("Contents/Info.plist"), encoding: .utf8)
    }

    private func incomingApps() throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix(".nxlibrary-incoming-") }
    }

    func testFailureBeforePublicationPreservesBothAppsAndCanBeRetried() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.publish = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "old")
        XCTAssertEqual(try marker(temp), "new")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertTrue(try incomingApps().isEmpty, "same-volume installs do not copy the app")
    }

    func testInterruptionAfterPublicationNeverSwapsTheOldAppBack() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try marker(temp), "old", "the old app is still available before cleanup")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
    }

    func testFirstInstallAndRetryAfterInterruption() throws {
        let temp = try makeApp("Temp.app", marker: "first")
        let final = root.appendingPathComponent("Applications/Final.app")
        var io = BuildInstallIO()
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "first")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "first")
    }

    func testFirstInstallDoesNotOverwriteAnAppThatAppearsBeforePublication() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = root.appendingPathComponent("Final.app")
        var io = BuildInstallIO()
        let publish = io.publish
        io.publish = { source, destination, replacing in
            _ = try self.makeApp("Final.app", marker: "external")
            try publish(source, destination, replacing)
        }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "external")
        XCTAssertEqual(try marker(temp), "new")
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final))
        XCTAssertEqual(try marker(final), "external", "a retry must not overwrite an unrelated change")
        try FileManager.default.removeItem(at: final)
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
    }

    // Checking only vacant destinations lets a rebuild overwrite a different app placed there during compilation.
    func testRebuildRejectsDestinationReplacedAfterExpectation() throws {
        let fm = FileManager.default
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "original")
        let expected = BuildOutputInstaller.expectedDestination(at: final)
        let parked = root.appendingPathComponent("Original.app")
        try fm.moveItem(at: final, to: parked)
        _ = try makeApp("Final.app", marker: "other")

        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, expectedDestination: expected))
        XCTAssertEqual(try marker(final), "other")
        XCTAssertEqual(try marker(temp), "new")
        XCTAssertEqual(try marker(parked), "original")
    }

    // Removing the incoming-path ownership check deletes an unrelated folder beside the installed game.
    func testUnknownIncomingAppIsNeverRemoved() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        let key = SHA256.hash(data: Data(final.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let other = try makeApp(".nxlibrary-incoming-\(key).app", marker: "other")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in false }

        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(other), "other")
        XCTAssertEqual(try marker(final), "old")
        XCTAssertEqual(try marker(temp), "new")
    }

    // Ignoring a corrupt receipt lets a retry swap the previous app back into place.
    func testCorruptReceiptStopsRetryWithoutSwappingBack() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in true }
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try marker(temp), "old")
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
        let receipt = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix(".nxlibrary-install-") })
        let damaged = Data("{".utf8)
        try damaged.write(to: receipt)

        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io)) { error in
            guard case .replaceFailed? = error as? BuildInstallError else { return XCTFail("Unexpected error: \(error)") }
        }
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try marker(temp), "old")
        XCTAssertEqual(try Data(contentsOf: receipt), damaged)
    }

    // Cleaning a copied build by path alone deletes whatever replaced it while the new app was being published.
    func testCrossVolumeCleanupKeepsAReplacementAtTheStagedPath() throws {
        let fm = FileManager.default
        let temp = try makeApp("Temp.app", marker: "new")
        let final = root.appendingPathComponent("Final.app")
        let parked = root.appendingPathComponent("Published source.app")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in false }
        io.afterPublish = {
            try fm.moveItem(at: temp, to: parked)
            _ = try self.makeApp("Temp.app", marker: "other")
        }

        try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try marker(temp), "other")
        XCTAssertEqual(try marker(parked), "new")
        XCTAssertTrue(try incomingApps().isEmpty)
    }

    func testCrossVolumePreparationSurvivesPublicationFailure() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in false }
        io.publish = { _, _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "old")
        XCTAssertEqual(try marker(temp), "new")
        let copy = try XCTUnwrap(try incomingApps().first)
        XCTAssertEqual(try marker(copy), "new")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertTrue(try incomingApps().isEmpty)
    }

    func testCrossVolumeCopyFailurePreservesBothAppsAndCanBeRetried() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in false }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final,
                                                              fileManager: FailDuringCopy(), io: io))
        XCTAssertEqual(try marker(final), "old")
        XCTAssertEqual(try marker(temp), "new")
        XCTAssertTrue(try incomingApps().isEmpty, "partial copies are not left as prepared apps")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertTrue(try incomingApps().isEmpty)
    }

    func testCrossVolumeInterruptionAfterPublicationCanBeRetried() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = try makeApp("Final.app", marker: "old")
        var io = BuildInstallIO()
        io.sameVolume = { _, _ in false }
        io.afterPublish = { throw CocoaError(.userCancelled) }
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final, io: io))
        XCTAssertEqual(try marker(final), "new")
        XCTAssertEqual(try marker(temp), "new", "the source is retained until publication is acknowledged")
        XCTAssertEqual(try marker(try XCTUnwrap(try incomingApps().first)), "old")
        try BuildOutputInstaller.install(tempApp: temp, finalApp: final)
        XCTAssertEqual(try marker(final), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: temp.path))
        XCTAssertTrue(try incomingApps().isEmpty)
    }

    func testNextBuildToTheSameDestinationStartsANewInstallation() throws {
        let first = try makeApp("First.app", marker: "first")
        let final = try makeApp("Final.app", marker: "old")
        try BuildOutputInstaller.install(tempApp: first, finalApp: final)
        let second = try makeApp("Second.app", marker: "second")
        try BuildOutputInstaller.install(tempApp: second, finalApp: final)
        try BuildOutputInstaller.install(tempApp: second, finalApp: final)
        XCTAssertEqual(try marker(final), "second")
    }

    func testRejectsOverlappingAppPaths() throws {
        let final = try makeApp("Final.app", marker: "old")
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: final, finalApp: final))
        let nested = try makeApp("Final.app/Nested.app", marker: "new")
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: nested, finalApp: final))
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: final, finalApp: nested))
        XCTAssertEqual(try marker(final), "old")
        XCTAssertEqual(try marker(nested), "new")
    }

    func testInvalidTempPreservesOldApp() throws {
        let temp = root.appendingPathComponent("Broken.app")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
        let final = try makeApp("Final.app", marker: "old")
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final))
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8),
                       "old")
    }

    func testRefusesToReplaceANonAppItem() throws {
        let temp = try makeApp("Temp.app", marker: "new")
        let final = root.appendingPathComponent("Final.app")
        try FileManager.default.createDirectory(at: final, withIntermediateDirectories: true)
        try Data("source".utf8).write(to: final.appendingPathComponent("source.nsp"))
        XCTAssertThrowsError(try BuildOutputInstaller.install(tempApp: temp, finalApp: final))
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: final.appendingPathComponent("source.nsp").path))
        XCTAssertEqual(try String(contentsOf: temp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8),
                       "new")
    }
}

private final class InterruptAfterMovingCurrentApp: FileManager, @unchecked Sendable {
    let current: URL
    init(current: URL) { self.current = current; super.init() }

    override func moveItem(at source: URL, to destination: URL) throws {
        try super.moveItem(at: source, to: destination)
        if source == current { throw CocoaError(.userCancelled) }
    }
}

private final class FailDuringCopy: FileManager, @unchecked Sendable {
    override func copyItem(at source: URL, to destination: URL) throws {
        try createDirectory(at: destination, withIntermediateDirectories: true)
        try Data("partial".utf8).write(to: destination.appendingPathComponent("partial"))
        throw CocoaError(.fileWriteOutOfSpace)
    }
}
