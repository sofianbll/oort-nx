import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class CloudSavesTests: XCTestCase {
    private var home: URL!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("CloudSavesTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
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
        let prefs = CloudSavesPreferences(write: { writes[$1] = $0 }, home: home)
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
        let prefs = CloudSavesPreferences(write: { _, _ in writes += 1 }, home: home)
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

    func testOffBeforeLaunchClearsTheGamesPreviousChoice() throws {
        var writes: [String: String?] = ["org.nxnative.a": "old-folder"]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home)
        try prefs.applyBeforeLaunch(.off, domain: "org.nxnative.a")
        XCTAssertEqual(writes["org.nxnative.a"], .some(nil))
    }

    // With iCloud Drive off, Play must not sync with the game's old folder.
    func testICloudDriveOffBeforeLaunchClearsTheGamesPreviousChoice() throws {
        let domain = "org.nxnative.a"
        var writes: [String: String?] = [domain: "old-folder"]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home)

        XCTAssertThrowsError(try prefs.applyBeforeLaunch(.iCloudDrive, domain: domain)) {
            XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .iCloudDriveOff)
        }
        XCTAssertEqual(writes[domain], .some(nil))

        let root = CloudSaves.iCloudDriveRoot(home: home)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try prefs.applyBeforeLaunch(.iCloudDrive, domain: domain)
        XCTAssertEqual(writes[domain], .some(root.appendingPathComponent("nxnative Saves").path))
    }

    // If the new folder cannot be created, Play must not sync with the game's old folder.
    func testUnavailableFolderBeforeLaunchClearsTheGamesPreviousChoice() throws {
        let domain = "org.nxnative.a"
        var writes: [String: String?] = [domain: "old-folder"]
        let prefs = CloudSavesPreferences(write: { path, domain in writes[domain] = .some(path) }, home: home)
        let parent = home.appendingPathComponent("file")
        try Data("fixture".utf8).write(to: parent)
        let folder = parent.appendingPathComponent("Saves")

        XCTAssertThrowsError(try prefs.applyBeforeLaunch(.folder(folder.path), domain: domain)) {
            XCTAssertEqual($0 as? CloudSavesPreferences.Failure, .folderUnavailable(folder.path))
        }
        XCTAssertEqual(writes[domain], .some(nil))
    }
}
