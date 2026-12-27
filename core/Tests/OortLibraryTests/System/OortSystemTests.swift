import XCTest
@testable import OortLibrary

/// The system folder answers the same on every system, or refuses where the system has no equivalent.
final class OortSystemTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("oort-system-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func write(_ text: String, _ name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testRenameNeverReplacesAnExistingFileOrFolder() throws {
        let source = try write("new", "source"), destination = try write("old", "destination")
        XCTAssertThrowsError(try OortSystem.renameEntry(source, destination, mode: .noReplace))
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "old")
        XCTAssertEqual(try String(contentsOf: source, encoding: .utf8), "new")
        let folder = root.appendingPathComponent("folder"), taken = root.appendingPathComponent("taken")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: false)
        XCTAssertThrowsError(try OortSystem.renameEntry(folder, taken, mode: .noReplace))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path))
    }

    func testRenameMovesWhenNothingIsThere() throws {
        let source = try write("new", "source"), destination = root.appendingPathComponent("moved")
        try OortSystem.renameEntry(source, destination, mode: .noReplace)
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
    }

    func testFileLockRefusesASecondOwnerAndReleasesAfterFailure() throws {
        let lock = root.appendingPathComponent("library.lock")
        struct Interrupted: Error {}
        XCTAssertThrowsError(try OortSystem.withFileLock(at: lock) {
            XCTAssertThrowsError(try OortSystem.withFileLock(at: lock, wait: false) {
                XCTFail("A second owner entered the critical section")
            }) { XCTAssertTrue($0 is OortSystem.FileLockBusy) }
            throw Interrupted()
        }) { XCTAssertTrue($0 is Interrupted) }
        XCTAssertTrue(try OortSystem.withFileLock(at: lock, wait: false) { true })
    }

    func testSwapExchangesTwoFolders() throws {
        let one = root.appendingPathComponent("one"), two = root.appendingPathComponent("two")
        for (folder, text) in [(one, "1"), (two, "2")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data(text.utf8).write(to: folder.appendingPathComponent("mark"))
        }
        #if os(Windows)
        XCTAssertThrowsError(try OortSystem.renameEntry(one, two, mode: .swap)) { XCTAssertTrue($0 is OortSystem.Unsupported) }
        XCTAssertEqual(try String(contentsOf: one.appendingPathComponent("mark"), encoding: .utf8), "1")
        XCTAssertEqual(try String(contentsOf: two.appendingPathComponent("mark"), encoding: .utf8), "2")
        #else
        try OortSystem.renameEntry(one, two, mode: .swap)
        XCTAssertEqual(try String(contentsOf: one.appendingPathComponent("mark"), encoding: .utf8), "2")
        XCTAssertEqual(try String(contentsOf: two.appendingPathComponent("mark"), encoding: .utf8), "1")
        #endif
    }

    func testFileTimesAreTheOnesFoundationReads() throws {
        let file = try write("x", "timed")
        let when = Date(timeIntervalSince1970: 1_700_000_000.25)
        try FileManager.default.setAttributes([.modificationDate: when], ofItemAtPath: file.path)
        let status = try XCTUnwrap(OortSystem.observeFile(at: file))
        let modified = status.modified
        XCTAssertEqual(modified.seconds, 1_700_000_000)
        XCTAssertEqual(Double(modified.nanoseconds) / 1e9, 0.25, accuracy: 0.001)
        XCTAssertGreaterThan(status.changed.seconds, 0)
    }

    func testDirectoryEntryNamesKeepTheirBytes() throws {
        _ = try write("x", "é ü.txt")
        let listing = try OortSystem.listDirectory(root, atMost: 1, cancelled: { false })
        XCTAssertEqual(listing.names, ["é ü.txt"])
        XCTAssertTrue(listing.complete)
        let empty = try OortSystem.listDirectory(root, atMost: 0, cancelled: { false })
        XCTAssertTrue(empty.names.isEmpty)
        XCTAssertFalse(empty.complete)
    }

    func testDirectoryListingDoesNotFollowALink() throws {
        let target = root.appendingPathComponent("target", isDirectory: true)
        let original = target.appendingPathComponent("original")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
        try Data("kept".utf8).write(to: original)
        let alias = root.appendingPathComponent("alias", isDirectory: true)
        #if os(Windows)
        // A junction needs no symlink privilege. Both ends are in this test's temporary tree.
        let shell = try XCTUnwrap(ProcessInfo.processInfo.environment.first { $0.key.lowercased() == "comspec" }?.value)
        let command = Process()
        command.executableURL = URL(fileURLWithPath: shell)
        command.arguments = ["/d", "/c", "mklink", "/j", OortSystem.windowsPath(alias), OortSystem.windowsPath(target)]
        try command.run()
        command.waitUntilExit()
        XCTAssertEqual(command.terminationStatus, 0)
        let redirected = alias.appendingPathComponent("original")
        XCTAssertThrowsError(try InstallationFileSnapshot.read(at: redirected, maximumBytes: 16))
        XCTAssertThrowsError(try CatalogPublication.writeFile(Data("other".utf8), at: redirected))
        XCTAssertEqual(try String(contentsOf: original, encoding: .utf8), "kept")
        #else
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: target)
        #endif
        XCTAssertEqual(try OortSystem.observeFile(at: alias)?.kind, .link)
        XCTAssertThrowsError(try OortSystem.listDirectory(alias, atMost: 10, cancelled: { false }))
    }

    func testRegularFileBytesSkipHiddenEntriesAndNeverFollowALink() throws {
        let folder = root.appendingPathComponent("game")
        try FileManager.default.createDirectory(at: folder.appendingPathComponent(".cache"), withIntermediateDirectories: true)
        try Data(count: 1000).write(to: folder.appendingPathComponent("a.bin"))
        try Data(count: 24).write(to: folder.appendingPathComponent("b.bin"))
        try Data(count: 200).write(to: folder.appendingPathComponent(".hidden"))
        try Data(count: 1000).write(to: folder.appendingPathComponent(".cache/c.bin"))
        let outside = root.appendingPathComponent("outside")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        try Data(count: 5000).write(to: outside.appendingPathComponent("big"))
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link"), withDestinationURL: outside)
        XCTAssertEqual(OortSystem.regularFileBytes(at: folder.path, includingHidden: false), 1024)
        XCTAssertEqual(OortSystem.regularFileBytes(at: folder.path, includingHidden: true), 2224)
        XCTAssertEqual(OortSystem.regularFileBytes(at: root.appendingPathComponent("none").path, includingHidden: true), 0)
    }

    func testATestProcessNeverUsesTheUsersTrash() throws {
        let own = try XCTUnwrap(OortSystem.currentTrash.root, "a test process gets a Trash of its own")
        let temporary = FileManager.default.temporaryDirectory
        #if os(Windows)
        // The Trash may not exist yet, so Foundation can resolve only one side of a path comparison.
        let temp = try OortSystem.observeFile(at: temporary)
        var ancestor = own.deletingLastPathComponent()
        var insideTemporary = false
        if let temp, temp.kind == .directory, temp.fileID != 0 {
            while let entry = try OortSystem.observeFile(at: ancestor), entry.kind == .directory {
                if entry.volume == temp.volume && entry.fileID == temp.fileID {
                    insideTemporary = true
                    break
                }
                let parent = ancestor.deletingLastPathComponent()
                guard parent != ancestor else { break }
                ancestor = parent
            }
        }
        let destination = OortSystem.windowsPath(own).split(separator: "\\").map(String.init)
        #else
        let parent = temporary.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let destination = own.resolvingSymlinksInPath().standardizedFileURL.pathComponents
        let insideTemporary = destination.count > parent.count && destination.starts(with: parent)
        #endif
        guard insideTemporary,
              !destination.contains(where: { [".trash", ".trashes", "$recycle.bin"].contains($0.lowercased()) }) else {
            XCTFail("Refusing to write: no safe, strict descendant of the temporary directory")
            return
        }
        if let entry = try OortSystem.observeFile(at: own), entry.kind != .directory {
            XCTFail("Refusing to use a non-directory as the temporary Trash")
            return
        }
        let file = try write("x", "thrown-\(UUID().uuidString)")
        try OortSystem.trash(file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        XCTAssertEqual(try String(contentsOf: own.appendingPathComponent(file.lastPathComponent), encoding: .utf8), "x")
        XCTAssertTrue(try OortSystem.trashFolder(for: root) == own, "Trash folder must match the selected private root")
    }

    func testAFolderTrashKeepsBothItemsOfTheSameName() throws {
        let trash = OortSystem.Trash.folder(at: root.appendingPathComponent("bin"))
        for text in ["first", "second"] { try trash.put(try write(text, "same")) }
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("bin/same"), encoding: .utf8), "first")
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent("bin/same 2"), encoding: .utf8), "second")
    }

    func testAConfiguredTrashMustStayInItsTemporaryTree() throws {
        let temporary = root.appendingPathComponent("temporary", isDirectory: true)
        let own = temporary.appendingPathComponent("private-trash", isDirectory: true)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        XCTAssertEqual(OortSystem.fixtureTrashRoot(own.path, in: temporary)?.path, own.resolvingSymlinksInPath().path)
        XCTAssertNil(OortSystem.fixtureTrashRoot(temporary.path, in: temporary))
        XCTAssertNil(OortSystem.fixtureTrashRoot(root.path, in: temporary))
        let simulatedTrash = temporary.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: simulatedTrash, withIntermediateDirectories: false)
        XCTAssertNil(OortSystem.fixtureTrashRoot(simulatedTrash.path, in: temporary))
        let link = temporary.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: root)
        XCTAssertNil(OortSystem.fixtureTrashRoot(link.path, in: temporary))
    }

    func testTheSystemTrashIsRefusedWhereTheSystemHasNone() throws {
        // Never calls the user's real Trash: on a system that has one, this test has nothing to check.
        try XCTSkipIf(OortSystem.hasTrash, "this system has a Trash")
        let file = try write("x", "kept")
        XCTAssertThrowsError(try OortSystem.Trash.system.put(file)) {
            XCTAssertEqual($0 as? OortSystem.Unsupported, .init(operation: "trash"))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
    }

    #if os(Windows)
    func testWindowsRemoteControlUsesPrivateSocketWithStdinAndStops() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["OORT_TEST_RCLONE"] else {
            if environment["GITHUB_ACTIONS"] == "true" { return XCTFail("The pinned Windows rclone fixture is missing") }
            throw XCTSkip("Set OORT_TEST_RCLONE to run the local socket fixture")
        }
        let executable = URL(fileURLWithPath: path)
        XCTAssertTrue(FileManager.default.fileExists(atPath: executable.path))
        try OortSystem.makeCredentialDirectory(root.appendingPathComponent("credential"))
        try OortSystem.DirectoryLease.verifyOwner(root.appendingPathComponent("credential"))
        let control = RcloneRemoteControl()
        defer { control.stop() }
        let flags = ["--config", "NUL"]
        let expected = ["fixture": "secret through stdin"]
        let result = try await control.call("rc/noop", expected, executable: executable,
            environment: ["RCLONE_RC_ADDR": "not-a-listening-address"], flags: flags, sensitive: true)
        XCTAssertEqual(try JSONDecoder().decode([String: String].self, from: Data(try XCTUnwrap(result).utf8)), expected)
        let pid = try XCTUnwrap(control.processID)
        let again = try await control.call("rc/noop", [:], executable: executable, environment: [:], flags: flags)
        XCTAssertNotNil(again)
        XCTAssertEqual(control.processID, pid)
        control.stop()
        for _ in 0..<100 where !NativeProcessFixture.ended(pid) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(NativeProcessFixture.ended(pid))

        let unavailable = RcloneRemoteControl()
        defer { unavailable.stop() }
        let missing = root.appendingPathComponent("missing.exe")
        let refused = try await unavailable.call("rc/noop", [:], executable: missing, environment: [:], flags: flags)
        XCTAssertNil(refused)
        XCTAssertNil(unavailable.processID)
    }
    #endif

    func testRCConfigMutationTransfersParametersOverStdinToLocalFixture() async throws {
        let fixtures = ProcessInfo.processInfo.environment
        guard let executable = (fixtures["OORT_TEST_RCLONE"] ?? fixtures["OORT_PROBE_RCLONE"]).map({ URL(fileURLWithPath: $0) })
            ?? RcloneStorageBackend.findExecutable() else { throw XCTSkip("rclone is not installed") }
        let config = root.appendingPathComponent("rclone.conf")
        let environment = ["RCLONE_CONFIG_PASS": "test-only"]
        let flags = RcloneConfiguration.flags(config: config, environment: environment)
        let control = RcloneRemoteControl()
        defer { control.stop() }
        let response = try await control.call("config/create", [
            "name": "local-fixture", "type": "local", "parameters": ["description": "stdin marker"],
        ], executable: executable, environment: environment, flags: flags, sensitive: true)
        XCTAssertNotNil(response)
        let result = try await SystemCommandRunner().runCancellable(executable, ["config", "show", "local-fixture"]
            + flags, environment: environment)
        XCTAssertEqual(result.status, 0)
        XCTAssertTrue(result.stdout.contains("description = stdin marker"))
    }

    func testPoolRunsAndRethrows() {
        XCTAssertEqual(OortSystem.withPool { 7 }, 7)
        struct Failure: Error {}
        XCTAssertThrowsError(try OortSystem.withPool { throw Failure() })
    }

    func testFreeSpaceHasAPlainFigure() throws {
        let space = OortSystem.freeSpace(at: root)
        XCTAssertGreaterThan(try XCTUnwrap(space.plain), 0)
    }

    func testCloneEitherCopiesTheBytesOrAsksForACopy() throws {
        let source = try write("same bytes", "original")
        let handle = try FileHandle(forReadingFrom: source)
        defer { try? handle.close() }
        let copy = root.appendingPathComponent("clone")
        if OortSystem.clone(handle, to: copy.path) {
            XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "same bytes")
        } else {
            XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        }
    }

    func testPreferencesOfAPrivateDomainSynchronize() {
        let domain = root.appendingPathComponent("oort.tests.system.\(UUID().uuidString)").path
        let defaults = UserDefaults(suiteName: domain)!
        defaults.set(1, forKey: "k")
        XCTAssertTrue(OortSystem.synchronizePreferences(domain: domain))
        defaults.removePersistentDomain(forName: domain)
    }

    #if DEBUG
    func testTheAppPreferencesOfATestStayOutOfTheAccount() {
        guard AppData.preferences !== UserDefaults.standard else {
            return XCTFail("Every checkout shares this account's xctest domain: a run would read what another one left.")
        }
        let key = "oort.tests.\(UUID())"
        AppData.preferences.set(1, forKey: key)
        XCTAssertEqual(AppData.preferences.integer(forKey: key), 1)
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
    }
    #endif
}
