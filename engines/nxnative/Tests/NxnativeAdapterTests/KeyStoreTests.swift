import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class KeyStoreTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NXKeys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: dir) }

    private func fakeKeys(header: Bool = true) -> String {
        var lines = ["key_area_key_application_00 = " + String(repeating: "00", count: 16)]
        if header { lines.append("header_key = " + String(repeating: "11", count: 32)) }
        return lines.joined(separator: "\n") + "\n"
    }

    func testImportSets0600AndKeepsOnlySummary() throws {
        let source = dir.appendingPathComponent("prod.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        let store = KeyStore(directory: dir.appendingPathComponent("keys"))
        XCTAssertEqual(try store.importKey(from: source), 1)
        let attrs = try FileManager.default.attributesOfItem(atPath: store.keyURL.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let parent = try FileManager.default.attributesOfItem(atPath: store.keyURL.deletingLastPathComponent().path)
        XCTAssertEqual((parent[.posixPermissions] as? NSNumber)?.intValue, 0o700)
    }

    func testMissingHeaderKeyThrows() throws {
        let source = dir.appendingPathComponent("bad.keys")
        try fakeKeys(header: false).write(to: source, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try KeyStore(directory: dir.appendingPathComponent("k2")).importKey(from: source))
    }

    func testWorkshopDistinguishesMissingAndInvalidKeys() throws {
        let store = KeyStore(directory: dir)
        let engine = MacNXNative(place: Place(UUID()), checkout: "", prescribed: "a123456", expected: "a123456", keys: dir)
        XCTAssertEqual(engine.workshop().localKeys, .required)
        try fakeKeys(header: false).write(to: store.keyURL, atomically: true, encoding: .utf8)
        XCTAssertEqual(engine.workshop().localKeys, .invalid(.missingHeaderKey))
        try (fakeKeys() + "malformed\n").write(to: store.keyURL, atomically: true, encoding: .utf8)
        XCTAssertEqual(engine.workshop().localKeys, .invalid(.invalidLine(3)))
        try (fakeKeys() + "#" + String(repeating: "x", count: 1_048_576))
            .write(to: store.keyURL, atomically: true, encoding: .utf8)
        XCTAssertEqual(engine.workshop().localKeys, .invalid(.unreadable))
        XCTAssertEqual(KeyCheck.run(keysURL: store.keyURL, files: []), .unreadableKeys)
    }

    func testMalformedHeaderDoesNotReplaceManagedKey() throws {
        let source = dir.appendingPathComponent("source.keys")
        let store = KeyStore(directory: dir.appendingPathComponent("managed"))
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        try store.importKey(from: source)
        let before = try Data(contentsOf: store.keyURL)
        try "header_key = 11\n".write(to: source, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try store.importKey(from: source))
        XCTAssertTrue(try Data(contentsOf: store.keyURL) == before)
    }

    func testReadingManagedKeysDoesNotChangePermissionsOrContents() async throws {
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        let store = KeyStore(directory: dir.appendingPathComponent("managed"))
        try store.importKey(from: source)
        let before = try Data(contentsOf: store.keyURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: store.keyURL.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: store.keyURL.deletingLastPathComponent().path)
        let place = Place(UUID())
        let engine: any EngineAdapter = MacNXNative(place: place, checkout: "", prescribed: "a123456",
            expected: "a123456", keys: store.keyURL.deletingLastPathComponent())
        let workshop = try await engine.workshop(place)
        XCTAssertEqual(workshop.localKeys, .available(applicationGenerations: 1, needsPrivatePermissions: true))
        let mode = try FileManager.default.attributesOfItem(atPath: store.keyURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o644)
        XCTAssertEqual(try Data(contentsOf: store.keyURL), before)
        for _ in 0..<2 {
            try store.secureManagedCopy()
            let repaired = try await engine.workshop(place)
            XCTAssertEqual(repaired.localKeys, .available(applicationGenerations: 1))
            let fm = FileManager.default
            for (url, mode) in [(store.keyURL, 0o600), (store.keyURL.deletingLastPathComponent(), 0o700)] {
                XCTAssertEqual((try fm.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue, mode)
            }
            XCTAssertEqual(try Data(contentsOf: store.keyURL), before)
        }
    }

    func testImportDoesNotChangeTheOriginalFilesPermissions() throws {
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source.path)
        _ = try KeyStore(directory: dir.appendingPathComponent("managed")).importKey(from: source)
        let mode = try FileManager.default.attributesOfItem(atPath: source.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o644)
    }

    func testManagedSymlinkIsRejectedWithoutChangingItsTarget() throws {
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source.path)
        let store = KeyStore(directory: dir)
        try FileManager.default.createSymbolicLink(at: store.keyURL, withDestinationURL: source)
        XCTAssertEqual(store.readStatus(), .invalid(.unreadable))
        let mode = try FileManager.default.attributesOfItem(atPath: source.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(mode?.intValue, 0o644)
    }

    // Without the link-count guard, repairing the managed key changes permissions on another file name.
    func testRepairRejectsHardLinkedKeyWithoutChangingEitherName() throws {
        let files = FileManager.default
        let other = dir.appendingPathComponent("other.keys")
        let managed = dir.appendingPathComponent("managed")
        try files.createDirectory(at: managed, withIntermediateDirectories: false)
        let store = KeyStore(directory: managed)
        let bytes = Data(fakeKeys().utf8)
        try bytes.write(to: other)
        try files.setAttributes([.posixPermissions: 0o644], ofItemAtPath: other.path)
        try files.linkItem(at: other, to: store.keyURL)

        XCTAssertThrowsError(try store.secureManagedCopy()) {
            XCTAssertEqual(($0 as? CocoaError)?.code, .fileWriteNoPermission)
        }
        for file in [store.keyURL, other] {
            let mode = try files.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
            XCTAssertEqual(mode?.intValue, 0o644)
            XCTAssertEqual(try Data(contentsOf: file), bytes)
        }
    }

    // If staging starts with public permissions, the key loses its file-level privacy until the final chmod.
    func testStagedKeyIsPrivateBeforePermissionRepair() throws {
        let files = KeyStagingObserver()
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        let store = KeyStore(directory: dir.appendingPathComponent("managed"), fileManager: files)
        // A strict umask on this machine would hide a public mode asked for by the import.
        let machineMask = umask(0)
        defer { umask(machineMask) }

        XCTAssertEqual(try store.importKey(from: source), 1)
        XCTAssertEqual(files.modeBeforeChmod, 0o600)
    }

    func testFailedReplacementKeepsTheManagedKeyAndTheSource() throws {
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        let managed = dir.appendingPathComponent("managed")
        let original = KeyStore(directory: managed)
        try original.importKey(from: source)
        let before = try Data(contentsOf: original.keyURL)
        let store = KeyStore(directory: managed)
        store.publish = { _, _ in throw CocoaError(.fileWriteNoPermission) }
        XCTAssertThrowsError(try store.importKey(from: source))
        XCTAssertEqual(try Data(contentsOf: store.keyURL), before)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: managed.path), ["prod.keys"])
    }

    func testSuccessfulReplacementPublishesTheNewKeyWithPrivatePermissions() throws {
        let source = dir.appendingPathComponent("source.keys")
        try fakeKeys().write(to: source, atomically: true, encoding: .utf8)
        let store = KeyStore(directory: dir.appendingPathComponent("managed"))
        try store.importKey(from: source)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: store.keyURL.path)
        let updated = fakeKeys() + "key_area_key_application_01 = " + String(repeating: "22", count: 16) + "\n"
        try updated.write(to: source, atomically: true, encoding: .utf8)
        XCTAssertEqual(try store.importKey(from: source), 2)
        XCTAssertEqual(try Data(contentsOf: store.keyURL), try Data(contentsOf: source))
        let permissions = try FileManager.default.attributesOfItem(atPath: store.keyURL.path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)
    }

    func testMalformedLineDoesNotLeakContent() throws {
        let source = dir.appendingPathComponent("malformed.keys")
        try (fakeKeys() + "TOP_SECRET_KEY_MATERIAL\n")
            .write(to: source, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try KeyStore(directory: dir.appendingPathComponent("k3")).importKey(from: source)) { error in
            XCTAssertEqual(error as? KeyIssue, .invalidLine(3))
        }
    }

    func testCRLFLineNumber() throws {
        let source = dir.appendingPathComponent("crlf.keys")
        try (fakeKeys().replacingOccurrences(of: "\n", with: "\r\n") + "BAD\r\n")
            .write(to: source, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try KeyStore(directory: dir.appendingPathComponent("k4")).importKey(from: source)) { error in
            XCTAssertEqual(error as? KeyIssue, .invalidLine(3))
        }
    }
}

private final class KeyStagingObserver: FileManager, @unchecked Sendable { // allowed: the test and import use it synchronously
    private(set) var modeBeforeChmod: Int?

    override func setAttributes(_ attributes: [FileAttributeKey: Any], ofItemAtPath path: String) throws {
        modeBeforeChmod = (try attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber)?.intValue
        try super.setAttributes(attributes, ofItemAtPath: path)
    }
}
