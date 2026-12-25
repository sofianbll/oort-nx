import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class CloudSavesTests: XCTestCase {
    private var home: URL!
    private var preferences: UserDefaults!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSavesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        preferences = try XCTUnwrap(UserDefaults(suiteName: home.appendingPathComponent("test-preferences").path))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: home)
    }

    func testFolderURLs() {
        XCTAssertNil(CloudSaves.off.folderURL(home: home))
        XCTAssertEqual(CloudSaves.iCloudDrive.folderURL(home: home)?.path,
                       home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/nxnative Saves").path)
        XCTAssertEqual(CloudSaves.folder("/tmp/Saves").folderURL(home: home)?.path, "/tmp/Saves")
        XCTAssertNil(CloudSaves.folder("").folderURL(home: home))
    }

    func testAlternativesLeaveOutTheCurrentChoiceAndAFolderNeverPicked() {
        XCTAssertEqual(CloudSaves.off.alternatives(picked: ""), [.iCloudDrive])
        XCTAssertEqual(CloudSaves.off.alternatives(picked: "/a"), [.iCloudDrive, .folder("/a")])
        XCTAssertEqual(CloudSaves.iCloudDrive.alternatives(picked: "/a"), [.off, .folder("/a")])
        XCTAssertEqual(CloudSaves.folder("/a").alternatives(picked: "/a"), [.off, .iCloudDrive])
        XCTAssertEqual(CloudSaves.folder("/Games/Switch/Saves").detail, "Switch › Saves")
    }

    func testSettingsDecodeWithoutCloudSavesAsOff() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.cloudSaves, .off)
        XCTAssertEqual(decoded.cloudSavesPickedFolder, "")

        var settings = AppSettings()
        settings.cloudSaves = .folder("/x")
        settings.cloudSavesPickedFolder = "/x"
        let round = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(round.cloudSaves, .folder("/x"))
        XCTAssertEqual(round.cloudSavesPickedFolder, "/x")
    }

    func testApplyWritesEveryDomainOnceAndOffRemoves() throws {
        var writes: [String: String?] = [:]
        let prefs = CloudSavesPreferences(write: { writes[$1] = $0 }, home: home, preferences: preferences)
        let folder = home.appendingPathComponent("Saves")

        try prefs.apply(.folder(folder.path), to: ["org.nxnative.a", "org.nxnative.b", "org.nxnative.a"])
        XCTAssertEqual(writes.count, 2)
        XCTAssertEqual(writes["org.nxnative.a"], .some(folder.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))

        try prefs.apply(.off, to: ["org.nxnative.a"])
        XCTAssertEqual(writes["org.nxnative.a"], .some(nil))
    }

    func testICloudDriveNeedsItsRoot() throws {
        var writes = 0
        let prefs = CloudSavesPreferences(write: { _, _ in writes += 1 }, home: home, preferences: preferences)
        XCTAssertThrowsError(try prefs.apply(.iCloudDrive, to: ["org.nxnative.a"])) {
            XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .iCloudDriveOff)
        }
        XCTAssertEqual(writes, 0)

        try FileManager.default.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home),
                                                withIntermediateDirectories: true)
        try prefs.apply(.iCloudDrive, to: ["org.nxnative.a"])
        XCTAssertEqual(writes, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CloudSaves.iCloudDrive.folderURL(home: home)!.path))
    }

    func testAPickedFolderThatIsGoneIsNotRecreatedAtLaunch() throws {
        let moved = home.appendingPathComponent("Drive")
        let folder = moved.appendingPathComponent("Saves")
        var writes: [String: String?] = ["org.nxnative.a": folder.path]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)

        XCTAssertThrowsError(try prefs.applyBeforeLaunch(.folder(folder.path), domain: "org.nxnative.a")) {
            XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .folderUnavailable(folder.path))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: moved.path))
        XCTAssertEqual(writes["org.nxnative.a"], .some(nil))

        // Back in place, the next launch takes it again.
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.folder(folder.path), domain: "org.nxnative.a")
        XCTAssertEqual(writes["org.nxnative.a"], .some(folder.path))
    }

    func testAFileInPlaceOfThePickedFolderIsRefusedAtLaunch() throws {
        let file = home.appendingPathComponent("Saves")
        try Data("fixture".utf8).write(to: file)
        var writes: [String: String?] = ["org.nxnative.a": file.path]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        XCTAssertThrowsError(try prefs.applyBeforeLaunch(.folder(file.path), domain: "org.nxnative.a")) {
            XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .folderUnavailable(file.path))
        }
        XCTAssertEqual(writes["org.nxnative.a"], .some(nil))
        XCTAssertEqual(try Data(contentsOf: file), Data("fixture".utf8))
    }

    func testChoosingAMissingFolderStillCreatesIt() throws {
        var writes: [String: String?] = [:]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        let folder = home.appendingPathComponent("Drive/Saves")
        try prefs.apply(.folder(folder.path), to: ["org.nxnative.a"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(writes["org.nxnative.a"], .some(folder.path))
    }

    /// Nothing but a launch creates iCloud Drive › nxnative Saves, so the first one still has to.
    func testLaunchStillCreatesTheICloudDriveFolder() throws {
        var writes: [String: String?] = [:]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        try FileManager.default.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home),
                                                withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        let folder = CloudSaves.iCloudDrive.folderURL(home: home)!
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(writes["org.nxnative.a"], .some(folder.path))
    }

    /// Once used, iCloud Drive › nxnative Saves that is gone was moved, renamed or deleted: refused like a picked one.
    func testTheICloudDriveFolderThatIsGoneIsNotRecreatedAtLaunch() throws {
        let fm = FileManager.default
        var writes: [String: String?] = [:]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        let folder = CloudSaves.iCloudDrive.folderURL(home: home)!
        let renamed = CloudSaves.iCloudDriveRoot(home: home).appendingPathComponent("Renamed")
        try fm.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home), withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        try fm.moveItem(at: folder, to: renamed)

        // Another game, after Oort NX restarted: the folder is the library's, not one game's.
        let later = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        // Twice: a refusal must not make the next launch count as the first one.
        for attempt in 1...2 {
            writes["org.nxnative.b"] = .some(folder.path)
            XCTAssertThrowsError(try later.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.b"), "launch \(attempt)") {
                XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .folderUnavailable(folder.path))
            }
            XCTAssertFalse(fm.fileExists(atPath: folder.path), "launch \(attempt)")
            XCTAssertEqual(writes["org.nxnative.b"], .some(nil), "launch \(attempt)")
        }

        // Back in place, the next launch takes it again.
        if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
        try fm.moveItem(at: renamed, to: folder)
        try later.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.b")
        XCTAssertEqual(writes["org.nxnative.b"], .some(folder.path))
    }

    /// The folder an earlier version made counts as used from the first launch that finds it.
    func testAnICloudDriveFolderAlreadyThereIsRemembered() throws {
        let prefs = CloudSavesPreferences(write: { _, _ in }, home: home, preferences: preferences)
        let folder = CloudSaves.iCloudDrive.folderURL(home: home)!
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        try FileManager.default.removeItem(at: folder)
        XCTAssertThrowsError(try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testSavingTheChoiceAgainCreatesTheICloudDriveFolderAgain() throws {
        var writes: [String: String?] = [:]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        let folder = CloudSaves.iCloudDrive.folderURL(home: home)!
        try FileManager.default.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home), withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        try FileManager.default.removeItem(at: folder)
        prefs.choiceSaved()
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertEqual(writes["org.nxnative.a"], .some(folder.path))
    }

    /// iCloud Drive chosen while it is off: that launch leaves no trace, so the first one after it is turned on still
    /// creates the folder. Turned off later, the cause stays iCloud Drive, not its folder.
    func testICloudDriveTurnedOnAfterTheChoiceStillGetsItsFolder() throws {
        let fm = FileManager.default
        let prefs = CloudSavesPreferences(write: { _, _ in }, home: home, preferences: preferences)
        let root = CloudSaves.iCloudDriveRoot(home: home)
        func assertOff(line: UInt = #line) {
            XCTAssertThrowsError(try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a"), line: line) {
                XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .iCloudDriveOff, line: line)
            }
        }
        assertOff()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        XCTAssertTrue(fm.fileExists(atPath: CloudSaves.iCloudDrive.folderURL(home: home)!.path))
        try fm.removeItem(at: root)
        assertOff()
        XCTAssertFalse(fm.fileExists(atPath: root.path))
    }

    /// Off or a picked folder says nothing about nxnative Saves: the first launch with iCloud Drive still creates it.
    func testOtherChoicesDoNotCountAsUsingTheICloudDriveFolder() throws {
        let prefs = CloudSavesPreferences(write: { _, _ in }, home: home, preferences: preferences)
        try FileManager.default.createDirectory(at: CloudSaves.iCloudDriveRoot(home: home), withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.folder(home.path), domain: "org.nxnative.a")
        try prefs.applyBeforeLaunch(.off, domain: "org.nxnative.a")
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: "org.nxnative.a")
        XCTAssertTrue(FileManager.default.fileExists(atPath: CloudSaves.iCloudDrive.folderURL(home: home)!.path))
    }

    func testOffBeforeLaunchClearsTheGamesPreviousChoice() throws {
        var writes: [String: String?] = ["org.nxnative.a": "old-folder"]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home, preferences: preferences)
        try prefs.applyBeforeLaunch(.off, domain: "org.nxnative.a")
        XCTAssertEqual(writes["org.nxnative.a"], .some(nil))
    }
}
