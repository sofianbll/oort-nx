import XCTest
import Darwin
@testable import OortLibrary
@testable import NxnativeAdapter

final class SaveLocationTests: XCTestCase {
    func testEngineSaveLockIsObservedWithoutCreatingOrTakingIt() throws {
        let h = try SaveTestHome()
        defer { h.remove() }
        let location = try h.location()
        let saveLock = location.root.appendingPathComponent("save.lock")
        let sendLock = location.root.appendingPathComponent("save.send.lock")
        XCTAssertEqual(SaveStoreLock.observe(at: location), .notBlocking)
        XCTAssertFalse(FileManager.default.fileExists(atPath: location.root.path))
        try h.write("engine mark", saveLock)
        try h.write("", sendLock)
        let save = open(saveLock.path, O_RDWR)
        let send = open(sendLock.path, O_RDWR)
        defer { close(save); close(send) }
        guard save >= 0, send >= 0 else { throw POSIXError(.EIO) }
        XCTAssertEqual(SaveStoreLock.observe(at: location), .notBlocking)
        XCTAssertEqual(flock(save, LOCK_EX | LOCK_NB), 0)
        XCTAssertEqual(SaveStoreLock.observe(at: location), .inUse)
        XCTAssertEqual(flock(send, LOCK_EX | LOCK_NB), 0)
        XCTAssertEqual(SaveStoreLock.observe(at: location), .cloudSend, "the engine handles its cloud-send wait")
        let otherLock = location.root.appendingPathComponent("save_user3.lock")
        try h.write("", otherLock)
        let other = open(otherLock.path, O_RDWR)
        guard other >= 0 else { throw POSIXError(.EIO) }
        defer { close(other) }
        XCTAssertEqual(flock(other, LOCK_EX | LOCK_NB), 0)
        XCTAssertEqual(SaveStoreLock.observe(at: location), .inUse, "another active store takes precedence over a cloud send")
        XCTAssertEqual(flock(other, LOCK_UN), 0)
        XCTAssertEqual(flock(send, LOCK_UN), 0)
        XCTAssertEqual(flock(save, LOCK_UN), 0)
        XCTAssertEqual(SaveStoreLock.observe(at: location), .notBlocking)
        XCTAssertEqual(try String(contentsOf: saveLock, encoding: .utf8), "engine mark")
        XCTAssertEqual(mkfifo(location.root.appendingPathComponent("save_user2.lock").path, 0o600), 0)
        XCTAssertEqual(SaveStoreLock.observe(at: location), .notBlocking)
    }

    func testOwnCloudPreferenceBlocksDespiteLibraryOff() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        XCTAssertThrowsError(try SaveLocation.resolve(titleID: h.tid, appURL: h.app,
            home: h.home, environment: [:], gameCloudFolder: "/cloud", libraryCloudFolder: nil))
        let context = try SaveLocation.inspect(titleID: h.tid, appURL: h.app,
            home: h.home, environment: [:], gameCloudFolder: "/cloud", libraryCloudFolder: nil)
        XCTAssertNotNil(context.cloudReason)
    }
    func testIDsAndDefaultPath() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        for id in ["..", "010000000000000G", "０10000000000001", " 0100000000000001", ""] {
            XCTAssertThrowsError(try h.location(id: id))
        }
        XCTAssertEqual(try h.location(id: "01000000000000ab").titleID, "01000000000000AB")
        XCTAssertEqual(try h.location().directory(.device).lastPathComponent, "save_device")
    }
    func testEnvironmentPrecedenceAndRootDoesNotRedirectSave() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        try h.write(" DM_SAVE_SYNC =0\r\nDM_SAVE_SYNC=/ignored\nDM_ROOT=/elsewhere\n", h.support.appendingPathComponent("env.txt"))
        try h.write("DM_SAVE_SYNC=/bundle\n", h.app.appendingPathComponent("Contents/Resources/dm/env.txt"))
        XCTAssertEqual(try h.location(gameCloud: "/own").root.path, h.support.path)
        XCTAssertThrowsError(try h.location(environment: ["DM_SAVE_SYNC": "/launch"]))
        XCTAssertThrowsError(try h.location(environment: ["DM_SAVE": "/elsewhere"]))
        XCTAssertThrowsError(try h.location(environment: ["DM_SAVE": ""]))
        XCTAssertNoThrow(try h.location(environment: ["DM_SAVE_SYNC": ""]))
        XCTAssertThrowsError(try h.location(environment: ["DM_SAVE_SYNC": " 0"]))
    }
    func testSymlinkedDestinationRefusedWithoutWriting() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let elsewhere = h.base.appendingPathComponent("elsewhere")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: h.support, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: h.support.appendingPathComponent("save"), withDestinationURL: elsewhere)
        XCTAssertThrowsError(try h.location())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path), [])
    }
    func testSpecialConfigFileIsRefusedBeforeReading() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        try FileManager.default.createDirectory(at: h.support, withIntermediateDirectories: true)
        let pipe = h.support.appendingPathComponent("env.txt")
        XCTAssertEqual(mkfifo(pipe.path, 0o600), 0)
        XCTAssertThrowsError(try SaveFiles.safePath(pipe))
    }
    func testLibraryCloudAndUnreadableConfiguration() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        XCTAssertThrowsError(try h.location(libraryCloud: "/library"))
        try FileManager.default.createDirectory(at: h.support.appendingPathComponent("env.txt"), withIntermediateDirectories: true)
        XCTAssertThrowsError(try h.location())
    }

    // The launcher must refuse save management when an overlong setting makes the game's configuration unreliable.
    func testOverlongConfigurationLineRefusesSaveManagement() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let env = h.support.appendingPathComponent("env.txt")
        try h.write("OTHER=" + String(repeating: "x", count: 4088) + "\nDM_SAVE_SYNC=0\n", env)
        XCTAssertNoThrow(try h.location())

        try h.write("OTHER=" + String(repeating: "x", count: 4089) + "\nDM_SAVE_SYNC=0\n", env)
        XCTAssertThrowsError(try h.location()) {
            XCTAssertEqual($0 as? SaveFailure, .unreadableConfiguration)
        }
    }
}
