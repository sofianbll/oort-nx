import XCTest
@testable import OortLibrary

final class LibraryMoveTests: XCTestCase {
    private var home: URL!
    private var old: URL { home.appendingPathComponent("Library/Application Support/NXLibrary", isDirectory: true) }
    private var new: URL { home.appendingPathComponent("Library/Application Support/Oort NX", isDirectory: true) }
    private var outside: URL { home.appendingPathComponent("Outside", isDirectory: true) }
    private var saved: [String: Any] = [:]
    private var preferences: [String: Any] = [:]

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("move-\(UUID())", isDirectory: true)
        try put("{\"games\":[]}", "catalog.json")
        try put("{}", "settings.json")
        try put("picture", "artwork/one/cover.png")
        try put("synthetic", "keys/prod.keys")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: old.appendingPathComponent("keys/prod.keys").path)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: old.appendingPathComponent("keys").path)
        try put("log", "Logs/today.log")
        try put("scratch", "Temp/x")
        try put("kept", "Folder named Temp/Logs/kept.txt")
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: false)
        try FileManager.default.createSymbolicLink(at: old.appendingPathComponent("outside"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: old.appendingPathComponent("inside"), withDestinationURL: old.appendingPathComponent("artwork"))
        preferences = ["NXNative_SavedProdKeysPath": old.appendingPathComponent("keys/prod.keys").path, "NXLibrary_SetupCompleted": true,
                       "NXLibrary_UpdateRepository": "someone/else", "com.apple.trackpad": 1, "cloudSaves.folder": "/elsewhere"]
        saved = [:]
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: home) }

    private func put(_ text: String, _ name: String) throws {
        let url = old.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func tree(_ root: URL) throws -> [String: String] {
        var result: [String: String] = [:]
        let files = FileManager.default
        func visit(_ folder: URL, prefix: String) throws {
            for name in try files.contentsOfDirectory(atPath: folder.path) {
                let relative = prefix + name
                let url = folder.appendingPathComponent(name)
                let attributes = try files.attributesOfItem(atPath: url.path)
                let mode = String((attributes[.posixPermissions] as? Int ?? 0), radix: 8)
                switch attributes[.type] as? FileAttributeType {
                case .typeSymbolicLink?:
                    result[relative] = "-> " + OortSystem.portablePath(try files.destinationOfSymbolicLink(atPath: url.path))
                case .typeDirectory?:
                    result[relative] = "d" + mode
                    try visit(url, prefix: relative + "/")
                default: result[relative] = mode + ":" + (try Data(contentsOf: url)).base64EncodedString()
                }
            }
        }
        try visit(root, prefix: "")
        return result
    }

    private func move() throws -> Bool {
        try LibraryMove(from: old, to: new).prepare { preferences } savePreferences: { saved = $0 }
    }

    func testCopiesEverythingOnceAndNeverTouchesTheOriginal() throws {
        let before = try tree(old)
        XCTAssertTrue(try move())
        XCTAssertEqual(try tree(old), before)
        XCTAssertEqual(before["outside"], "-> " + OortSystem.portablePath(outside.path))
        var expected = before.filter { name, _ in !["Temp", "Logs", ".catalog.lock"].contains { name == $0 || name.hasPrefix($0 + "/") } }
        expected["inside"] = "-> " + OortSystem.portablePath(new.appendingPathComponent("artwork").path)
        var copied = try tree(new)
        XCTAssertNotNil(copied.removeValue(forKey: LibraryMove.marker))
        XCTAssertEqual(copied, expected)
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("inside/one/cover.png"), encoding: .utf8), "picture")
        XCTAssertTrue(LibraryMove.moved(new))
        XCTAssertEqual(saved["NXNative_SavedProdKeysPath"] as? String, new.appendingPathComponent("keys/prod.keys").path)
        XCTAssertEqual(saved["NXLibrary_SetupCompleted"] as? Bool, true)
        XCTAssertEqual(saved["cloudSaves.folder"] as? String, "/elsewhere")
        XCTAssertNil(saved["NXLibrary_UpdateRepository"]); XCTAssertNil(saved["com.apple.trackpad"])
        // Later changes stay apart, and a second launch copies nothing.
        try Data("new".utf8).write(to: new.appendingPathComponent("settings.json"))
        try put("older app", "settings.json")
        saved = [:]
        XCTAssertFalse(try move())
        XCTAssertTrue(saved.isEmpty)
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("settings.json"), encoding: .utf8), "new")
    }

    func testNothingToMove() throws {
        try FileManager.default.removeItem(at: old)
        XCTAssertFalse(try move())
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
        try FileManager.default.createDirectory(at: old.appendingPathComponent("Logs"), withIntermediateDirectories: true)
        XCTAssertFalse(try move())
        XCTAssertFalse(LibraryMove.moved(new))
    }

    func testAnOortLibraryAlreadyInUseIsNeverReplaced() throws {
        try FileManager.default.createDirectory(at: new, withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: new.appendingPathComponent("catalog.json"))
        let before = try tree(new)
        XCTAssertFalse(try move())
        XCTAssertEqual(try tree(new), before)
    }

    func testAFolderWithoutALibraryIsKeptBeside() throws {
        try FileManager.default.createDirectory(at: new.appendingPathComponent("Logs"), withIntermediateDirectories: true)
        try Data("early".utf8).write(to: new.appendingPathComponent("Logs/early.log"))
        XCTAssertTrue(try move())
        XCTAssertTrue(LibraryMove.moved(new))
        let aside = try FileManager.default.contentsOfDirectory(atPath: new.deletingLastPathComponent().path).filter { $0.hasPrefix("Oort NX (before the move)") }
        XCTAssertEqual(aside.count, 1)
        XCTAssertEqual(try String(contentsOf: new.deletingLastPathComponent().appendingPathComponent(aside[0] + "/Logs/early.log"), encoding: .utf8), "early")
    }

    func testPreferencesThatCannotBeSavedAreRetriedWithoutCopyingAgain() throws {
        struct Refused: Error {}
        XCTAssertThrowsError(try LibraryMove(from: old, to: new).prepare { preferences } savePreferences: { _ in throw Refused() })
        try put("changed since", "artwork/one/cover.png")
        XCTAssertTrue(try move())
        XCTAssertEqual(saved["NXLibrary_SetupCompleted"] as? Bool, true)
        XCTAssertEqual(try String(contentsOf: new.appendingPathComponent("artwork/one/cover.png"), encoding: .utf8), "picture")
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.appendingPathComponent(LibraryMove.preferenceFile).path))
    }

    func testAChangeDuringTheCopyPublishesNothing() throws {
        var reads = 0
        XCTAssertThrowsError(try LibraryMove(from: old, to: new).prepare {
            reads += 1
            if reads == 2 { return preferences.merging(["NXLibrary_SetupCompleted": false]) { $1 } }
            return preferences
        } savePreferences: { saved = $0 }) { XCTAssertEqual($0 as? LibraryMove.Failure, .sourceChanged) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: new.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: new.deletingLastPathComponent().path), ["NXLibrary"])
        XCTAssertTrue(saved.isEmpty)
    }

    func testUnsafeFilesAndFullVolumesLeaveNothingBehind() throws {
        try NativeFileFixture.testUnsupportedCopy(at: old.appendingPathComponent("pipe")) {
            XCTAssertThrowsError(try move()) { XCTAssertEqual($0 as? LibraryMove.Failure, .unsafeFile) }
        }
        final class Full: FileManager {
            override func copyItem(at srcURL: URL, to dstURL: URL) throws { throw CocoaError(.fileWriteOutOfSpace) }
        }
        XCTAssertThrowsError(try LibraryMove(from: old, to: new, fileManager: Full()).prepare { preferences } savePreferences: { saved = $0 })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: new.deletingLastPathComponent().path), ["NXLibrary"])
        XCTAssertTrue(try move())
    }

    func testARunningCopyOfTheOldLibraryStopsTheMove() throws {
        let lease = try DowngradeCheckpoint.ProfileLease(in: old)
        XCTAssertThrowsError(try move()) { XCTAssertEqual($0 as? LibraryMove.Failure, .sourceChanged) }
        withExtendedLifetime(lease) {}
    }

    func testTwoFirstLaunchesPublishOneLibrary() throws {
        let group = DispatchGroup(), lock = NSLock()
        var made = 0
        for _ in 0..<6 {
            DispatchQueue.global().async(group: group) { [old, new] in
                if (try? LibraryMove(from: old, to: new).prepare { [:] } savePreferences: { _ in }) == true { lock.withLock { made += 1 } }
            }
        }
        group.wait()
        XCTAssertEqual(made, 1)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: new.deletingLastPathComponent().path).sorted(), ["NXLibrary", "Oort NX"])
    }
}

/// Oort NX 0.6.3 runs as `app.oortnx.mac`: its first launch copies the previous preferences domain.
final class PreferencesAdoptionTests: XCTestCase {
    private let old = AppDataProfile.identifier, new = AppDataProfile.successorIdentifier
    private let successor = AppDataProfile(home: URL(fileURLWithPath: "/nonexistent"), isDevelopment: false,
                                           releaseIdentifier: AppDataProfile.successorIdentifier)

    /// Forty settings of a fictional player, with the update choices that name the old repository.
    private func previousDomain() -> PreferencesAdoption.Domain {
        var values: PreferencesAdoption.Domain = [:]
        for index in 0..<40 { values["Oort.Fixture\(index)"] = index.isMultiple(of: 2) ? index : "value \(index)" }
        values["NXLibrary_AllowUntestedToolchain"] = true
        for key in LibraryMove.skippedPreferences { values[key] = "previous" }
        values["com.apple.fixture"] = 1
        return values
    }

    /// Same keys, same values as text: NSDictionary's equality differs between Apple's Foundation and Linux's.
    private func same(_ a: PreferencesAdoption.Domain, _ b: PreferencesAdoption.Domain) -> Bool {
        a.keys.sorted() == b.keys.sorted() && a.allSatisfy { key, value in String(describing: value) == b[key].map { String(describing: $0) } }
    }

    private final class Domains {
        var store: [String: PreferencesAdoption.Domain]
        var saves = 0
        var failAt: Int?
        init(_ store: [String: PreferencesAdoption.Domain]) { self.store = store }
        func read(_ name: String) -> PreferencesAdoption.Domain { store[name] ?? [:] }
        func save(into domain: String) -> (PreferencesAdoption.Domain) throws -> Void {
            { values in
                self.saves += 1
                if self.saves == self.failAt { throw LibraryMove.Failure.preferencesUnavailable }
                self.store[domain, default: [:]].merge(values) { _, new in new }
            }
        }
    }

    func testTheProfileFollowsTheIdentifierItRunsUnder() {
        XCTAssertEqual(successor.preferencesDomain, new)
        XCTAssertEqual(AppDataProfile(isDevelopment: false).preferencesDomain, old)
        XCTAssertEqual(AppDataProfile(isDevelopment: false, releaseIdentifier: "app.oortnx").preferencesDomain, old)
        XCTAssertEqual(AppDataProfile(isDevelopment: true, releaseIdentifier: new).preferencesDomain, old + ".dev")
        XCTAssertEqual(AppDataProfile(isDevelopment: true, isTrial2: true, releaseIdentifier: new).preferencesDomain,
                       old + ".dev.trial2")
    }

    func testEverySettingIsCopiedOnceExceptTheUpdateChoicesAndTheOldDomainIsOnlyRead() throws {
        let previous = previousDomain()
        let domains = Domains([old: previous])
        let copied = try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new))
        XCTAssertEqual(copied, 41)
        let adopted = domains.read(new)
        for (key, value) in previous where !LibraryMove.skippedPreferences.contains(key) && !key.hasPrefix("com.apple.") {
            XCTAssertEqual(adopted[key].map { String(describing: $0) }, String(describing: value), key)
        }
        XCTAssertTrue(LibraryMove.skippedPreferences.allSatisfy { adopted[$0] == nil })
        XCTAssertNil(adopted["com.apple.fixture"])
        XCTAssertEqual(adopted[PreferencesAdoption.marker] as? String, old)
        XCTAssertEqual(adopted[PreferencesAdoption.noticeKey] as? Bool, true, "the shell says it once")
        XCTAssertTrue(same(domains.read(old), previous))
        // Once marked, never again: a later change in the previous version does not come back.
        domains.store[old]?["Oort.Fixture0"] = 99
        XCTAssertNil(try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new)))
        XCTAssertEqual(domains.read(new)["Oort.Fixture0"] as? Int, 0)
    }

    func testAnInterruptedCopyLeavesNoMarkAndFinishesNextTimeWithoutUndoingNewChoices() throws {
        let previous = previousDomain()
        let domains = Domains([old: previous])
        domains.failAt = 2 // the values are saved, the mark is not
        XCTAssertThrowsError(try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new)))
        XCTAssertNil(domains.read(new)[PreferencesAdoption.marker])
        XCTAssertNil(domains.read(new)[PreferencesAdoption.noticeKey])
        domains.store[new]?["Oort.Fixture1"] = "chosen after"
        domains.failAt = nil
        XCTAssertEqual(try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new)), 0)
        XCTAssertEqual(domains.read(new)["Oort.Fixture1"] as? String, "chosen after")
        XCTAssertNotNil(domains.read(new)[PreferencesAdoption.marker])
        XCTAssertTrue(same(domains.read(old), previous))
    }

    func testAnEmptyPreviousDomainIsAdoptedLaterNotMarkedAway() throws {
        let domains = Domains([:])
        XCTAssertNil(try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new)))
        XCTAssertEqual(domains.saves, 0)
        XCTAssertNil(domains.store[new])
        XCTAssertNil(domains.store[old])
        // Read empty by mistake the first time: the settings are still copied at the next launch.
        domains.store[old] = ["Oort.Fixture": "kept"]
        XCTAssertEqual(try PreferencesAdoption.prepare(successor, read: domains.read, save: domains.save(into: new)), 1)
        XCTAssertEqual(domains.read(new)["Oort.Fixture"] as? String, "kept")
    }

    func testOnlyTheSuccessorReleaseAdopts() throws {
        let domains = Domains([old: previousDomain()])
        for profile in [AppDataProfile(isDevelopment: false), AppDataProfile(isDevelopment: true, releaseIdentifier: new)] {
            XCTAssertNil(try PreferencesAdoption.prepare(profile, read: domains.read, save: domains.save(into: new)))
        }
        XCTAssertEqual(domains.saves, 0)
    }

    func testTheNoticeStaysPendingUntilAcknowledged() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) } // ignored: a temporary folder
        let suite = folder.appendingPathComponent("preferences").path
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertFalse(PreferencesAdoption.hasPendingNotice(defaults))
        defaults.set(true, forKey: PreferencesAdoption.noticeKey)
        XCTAssertTrue(PreferencesAdoption.hasPendingNotice(defaults))
        let restarted = try XCTUnwrap(UserDefaults(suiteName: suite))
        XCTAssertTrue(PreferencesAdoption.hasPendingNotice(restarted))
        PreferencesAdoption.acknowledgeNotice(restarted)
        XCTAssertFalse(PreferencesAdoption.hasPendingNotice(defaults))
    }

    func testADevelopmentCopyImportsTheReleaseSettingsWhereverTheyAre() {
        let previous: PreferencesAdoption.Domain = ["Oort.Fixture": "previous"]
        XCTAssertTrue(same(PreferencesAdoption.releaseSettings { $0 == self.old ? previous : [:] }, previous))
        let current: PreferencesAdoption.Domain = ["Oort.Fixture": "current", PreferencesAdoption.marker: old,
                                                   PreferencesAdoption.noticeKey: true]
        let read = { (name: String) -> PreferencesAdoption.Domain in name == self.new ? current : previous }
        XCTAssertTrue(same(PreferencesAdoption.releaseSettings(read: read), ["Oort.Fixture": "current"]))
    }
}
