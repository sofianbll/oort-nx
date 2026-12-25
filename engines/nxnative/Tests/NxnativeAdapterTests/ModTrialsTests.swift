import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// One test per row of what a trial is attached to, each both ways: the change, then the return.
final class ModTrialsTests: XCTestCase {
    private let fm = FileManager.default
    private let engineA = String(repeating: "a", count: 40), engineB = String(repeating: "b", count: 40)
    private var root: URL!
    private var app: URL!
    private var store: ModStore!
    private var trials: ModTrials!
    private var file: URL { ModTrials.file(for: store) }

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("ModTrials-\(UUID())")
        app = root.appendingPathComponent("Game.app")
        store = ModStore(supportFolder: root.appendingPathComponent("game"), recordsFile: root.appendingPathComponent("records/mods.json"),
                         titleID: "0100000000010000", canWrite: { true }, trash: { try FileManager.default.removeItem(at: $0) })
        trials = ModTrials()
        try install(version: "1.2.0", engine: engineA)
    }

    override func tearDownWithError() throws { try fm.removeItem(at: root) }

    // MARK: - What changes

    func testAModNeverTriedIsUntriedAndReadingWritesNothing() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        let before = try snapshot()
        await expect("Skin", .untried(.never))
        XCTAssertEqual(try snapshot(), before)
    }

    func testTheAnswerGivesTheWordForThisVersion() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        await expect("Skin", .verified)
        try await answer("Skin", works: false)
        await expect("Skin", .notWorking)
        try await answer("Skin", works: true)
        await expect("Skin", .verified)
        XCTAssertEqual(try saved().count, 1, "a new answer in the same conditions replaces the old one")
    }

    func testAnotherGameVersionAsksAgainAndTheOldOneBringsTheTrialBack() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try add("Cheat", code: ["a.pchtxt": "one"])
        try await answer("Skin", works: true)
        try await answer("Cheat", works: false)
        try install(version: "1.3.0", engine: engineA)
        await expect("Skin", .recheck([.gameVersion]))
        await expect("Cheat", .recheck([.gameVersion]))
        try await answer("Skin", works: false)
        await expect("Skin", .notWorking)
        try install(version: "1.2.0", engine: engineA)
        await expect("Skin", .verified)
        await expect("Cheat", .notWorking)
    }

    func testOtherContentAsksAgainAndTheOldContentBringsTheTrialBack() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try add("Cheat", code: ["a.pchtxt": "one"])
        try await answer("Skin", works: true)
        try await answer("Cheat", works: true)
        try add("Skin", files: ["a.bfres": "two"])
        try add("Cheat", code: ["a.pchtxt": "two"])
        await expect("Skin", .recheck([.content]))
        await expect("Cheat", .recheck([.content]))
        try add("Skin", files: ["a.bfres": "one"])
        try add("Cheat", code: ["a.pchtxt": "one"])
        await expect("Skin", .verified)
        await expect("Cheat", .verified)
    }

    func testAnotherEngineAsksAgainForCodeOnly() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try add("Cheat", code: ["a.pchtxt": "one"])
        try add("Both", files: ["a.byml": "one"], code: ["a.pchtxt": "two"])
        for name in ["Skin", "Cheat", "Both"] { try await answer(name, works: true) }
        try install(version: "1.2.0", engine: engineB)
        await expect("Skin", .verified)
        await expect("Cheat", .recheck([.engine]))
        await expect("Both", .recheck([.engine]))
        try install(version: "1.2.0", engine: String(engineA.prefix(10)))
        for name in ["Skin", "Cheat", "Both"] { await expect(name, .verified) }
        XCTAssertEqual(try saved().first { $0.folderName == "Skin" }?.engine, nil)
    }

    func testTheEngineComesFromTheBuildRecordOfThisAppOnly() async throws {
        try add("Cheat", code: ["a.pchtxt": "one"])
        try install(version: "1.2.0", engine: nil)
        let build = BuildRecord(outputPath: app.path, engineCommit: engineA)
        try await trials.record(works: true, folderName: "Cheat", in: store, app: app, build: build, online: false)
        XCTAssertEqual(try saved().first?.engine, engineA)
        let elsewhere = BuildRecord(outputPath: "/elsewhere/Game.app", engineCommit: engineA)
        let state = await trials.state(of: "Cheat", in: store, app: app, build: elsewhere)
        XCTAssertEqual(Word(state), .recheck([.engine]))
    }

    func testOtherModsKeepTheWordAndAreReported() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try add("Hat", files: ["b.bfres": "one"], on: false)
        try await answer("Skin", works: true)
        XCTAssertEqual(try saved().first?.otherMods, [])
        try store.setOn(true, folderName: "Hat")
        await expect("Skin", .verified, otherModsChanged: true)
        try store.setOn(false, folderName: "Hat")
        await expect("Skin", .verified, otherModsChanged: false)
        try store.setOn(true, folderName: "Hat")
        try await answer("Skin", works: false)
        XCTAssertEqual(try saved().first?.otherMods, ["Hat"])
        await expect("Skin", .notWorking, otherModsChanged: false)
    }

    func testAnUnknownGameVersionIsUntriedAndRefusesAnAnswer() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        let before = try snapshot()
        for version in [nil, "", "  "] {
            try install(version: version, engine: engineA)
            await expect("Skin", .untried(.unknownGameVersion))
            await refuse("Skin", .unknownGameVersion)
        }
        XCTAssertEqual(try snapshot(), before)
        try install(version: "1.2.0", engine: engineA)
        await expect("Skin", .verified)
    }

    // MARK: - Which mod

    func testTwoFilesOfOneModKeepTheirOwnTrial() async throws {
        try download("Red", modID: 7, content: "red")
        try await answer("Red", works: true)
        // GameBanana's other file of the same mod takes the folder and the place of the first one.
        try download("Blue", modID: 7, content: "blue")
        XCTAssertEqual(store.mods().map(\.folderName), ["Red"])
        await expect("Red", .recheck([.content]))
        try await answer("Red", works: false)
        await expect("Red", .notWorking)
        try download("Red", modID: 7, content: "red")
        await expect("Red", .verified)
    }

    func testARemovedModKeepsItsTrialAndFindsItAgain() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        try store.remove(folderName: "Skin")
        await expect("Skin", .untried(.unreadableMod))
        XCTAssertEqual(try saved().count, 1)
        try add("Skin", files: ["a.bfres": "one"])
        await expect("Skin", .verified)
        // Imported by hand under another name, and in the Atmosphère layout.
        try add("Skin (copy)", files: ["a.bfres": "one"], layout: "atmosphere/contents/0100000000010000/romfs")
        await expect("Skin (copy)", .verified, otherModsChanged: true)
    }

    func testAChangedVersionNamesTheTrialOfTheContentThatIsThere() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        try add("Skin", files: ["a.bfres": "two"])
        try await answer("Skin", works: false)
        try add("Skin", files: ["a.bfres": "one"])
        try install(version: "1.3.0", engine: engineA)
        await expect("Skin", .recheck([.gameVersion]))
        let state = await trials.state(of: "Skin", in: store, app: app, build: nil)
        XCTAssertEqual(state.trial?.works, true, "the other content's answer is not this mod's")
    }

    func testAModRemovedAfterATrialIsStillKnownByItsNumber() async throws {
        try download("Pack", modID: 7, content: "seven")
        try await answer("Pack", works: false)
        var removed = await trials.removedMods(in: store, app: app, build: nil)
        XCTAssertEqual(removed, [:], "an installed mod is told from its own content")
        try store.remove(folderName: "Pack")
        try add("By hand", files: ["a.bfres": "one"])
        try await answer("By hand", works: true)
        try store.remove(folderName: "By hand")
        removed = await trials.removedMods(in: store, app: app, build: nil)
        XCTAssertEqual(removed.mapValues(Word.init), [7: .notWorking])
        try install(version: "1.3.0", engine: engineA)
        removed = await trials.removedMods(in: store, app: app, build: nil)
        XCTAssertEqual(removed.mapValues(Word.init), [7: .recheck([.gameVersion])])
        try install(version: nil, engine: engineA)
        removed = await trials.removedMods(in: store, app: app, build: nil)
        XCTAssertEqual(removed, [:], "without a version nothing is said")
    }

    func testAnotherModInTheSameFolderNameIsNotTheModThatWasTried() async throws {
        try download("Pack", modID: 7, content: "seven")
        try await answer("Pack", works: true)
        try store.remove(folderName: "Pack")
        try download("Pack", modID: 8, content: "eight")
        await expect("Pack", .untried(.never))
    }

    func testAMixedModTriedOnlineAnswersForItsFilesOnly() async throws {
        try add("Both", files: ["a.byml": "one"], code: ["a.pchtxt": "one"])
        try add("Cheat", code: ["b.pchtxt": "one"])
        try add("Hat", files: ["b.bfres": "one"])
        try await answer("Both", works: true, online: true)
        let online = try XCTUnwrap(try saved().first)
        XCTAssertEqual(online.otherMods, ["Hat"], "code mods are off online")
        XCTAssertNil(online.engine)
        await expect("Both", .untried(.filesOnly(online)))
        try add("Both", files: ["a.byml": "two"], code: ["a.pchtxt": "one"])
        await expect("Both", .untried(.never))
        try add("Both", files: ["a.byml": "one"], code: ["a.pchtxt": "one"])
        try await answer("Both", works: false)
        try await answer("Both", works: true, online: true)
        await expect("Both", .notWorking)
        await refuse("Cheat", .codeIsOffOnline, online: true)
        try await answer("Hat", works: true, online: true)
        await expect("Hat", .verified, otherModsChanged: false)
    }

    func testAnAnswerOnlineThatChangesNoBadgeIsReported() async throws {
        try add("Both", files: ["a.byml": "one"], code: ["a.pchtxt": "one"])
        try add("Hat", files: ["b.bfres": "one"])
        func reported() async throws -> Set<String> {
            let read = await trials.read(store, app: app, build: nil)
            return try XCTUnwrap(read).answeredOnline
        }
        try await answer("Both", works: false, online: true)
        try await answer("Hat", works: true, online: true)
        var found = try await reported()
        XCTAssertEqual(found, [], "its state says it already, and a mod without code was seen whole")
        try await answer("Both", works: true)
        found = try await reported()
        XCTAssertEqual(found, [], "an older answer online says nothing more")
        try await answer("Both", works: false, online: true)
        await expect("Both", .verified)
        found = try await reported()
        XCTAssertEqual(found, ["Both"])
        try install(version: "1.3.0", engine: engineA)
        found = try await reported()
        XCTAssertEqual(found, [], "it was for another version of the game")
        try await answer("Both", works: true, online: true)
        await expect("Both", .recheck([.gameVersion]))
        found = try await reported()
        XCTAssertEqual(found, ["Both"])
    }

    // MARK: - The file

    func testADamagedOrNewerFileStaysAsItIsAndBlocksNothing() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        let whole = try Data(contentsOf: file)
        let newer = Data(String(decoding: whole, as: UTF8.self).replacingOccurrences(of: "\"format\" : 1", with: "\"format\" : 2").utf8)
        let other = Data(String(decoding: whole, as: UTF8.self).replacingOccurrences(of: store.titleID, with: "0100000000020000").utf8)
        XCTAssertNotEqual(newer, whole)
        XCTAssertNotEqual(other, whole)
        for bytes in [Data(), Data("not json".utf8), whole.prefix(whole.count / 2), newer, other, Data(#"{"format":2,"games":[]}"#.utf8)] {
            try bytes.write(to: file)
            await expect("Skin", .untried(.unreadableTrials))
            await refuse("Skin", .unreadableTrials)
            XCTAssertEqual(try Data(contentsOf: file), Data(bytes))
            try store.setOn(false, folderName: "Skin")
            try store.setOn(true, folderName: "Skin")
            try store.sync()
            XCTAssertNotNil(store.overlayValue())
            XCTAssertEqual(try Data(contentsOf: file), Data(bytes))
        }
        try whole.write(to: file)
        await expect("Skin", .verified)
    }

    func testAnInterruptedWriteLeavesTheTrialsAsTheyWere() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try await answer("Skin", works: true)
        let before = try Data(contentsOf: file)
        let folder = file.deletingLastPathComponent()
        // What a stop during the write leaves: a part of the new file, under another name.
        try before.prefix(20).write(to: folder.appendingPathComponent(".dat.nosync-part"))
        await expect("Skin", .verified)
        try fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) } // ignored: removed with the fixture
        do {
            try await answer("Skin", works: false)
            XCTFail("the folder refuses the write")
        } catch ModTrialError.writeFailed {}
        XCTAssertEqual(try Data(contentsOf: file), before)
        await expect("Skin", .verified)
    }

    func testAnAnswerTouchesNeitherTheRecordsNorTheGameAndWorksWhileItRuns() async throws {
        try add("Skin", files: ["a.bfres": "one"])
        try add("Cheat", code: ["a.pchtxt": "one"])
        let running = ModStore(supportFolder: store.supportFolder, recordsFile: store.recordsFile, titleID: store.titleID,
                               canWrite: { false }, trash: { _ in XCTFail() }, allowsAutomaticMaintenance: false)
        let before = try snapshot()
        try await trials.record(works: true, folderName: "Skin", in: running, app: app, build: nil, online: false)
        try await trials.record(works: true, folderName: "Cheat", in: running, app: app, build: nil, online: false)
        let state = await trials.state(of: "Skin", in: running, app: app, build: nil)
        XCTAssertEqual(Word(state), .verified)
        XCTAssertEqual(try snapshot(), before)
    }

    func testAnswersGivenTogetherAreAllKept() async throws {
        let names = (0..<12).map { "Mod \($0)" }
        for name in names { try add(name, files: ["a.bfres": name]) }
        let (store, app, trials) = (store!, app!, trials!)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for name in names {
                group.addTask { try await trials.record(works: true, folderName: name, in: store, app: app, build: nil, online: false) }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(Set(try saved().map(\.folderName)), Set(names))
    }

    // MARK: - The fingerprint

    func testTheFingerprintFollowsContentAndPathsOnly() throws {
        var cache = ModFingerprintCache()
        let mod = try add("Skin", files: ["a.bfres": "one", "dir/b.bfres": "two", "é.bfres": "three"], code: ["x.pchtxt": "four"])
        let first = try cache.fingerprint(of: mod)
        let copy = root.appendingPathComponent("copy")
        try fm.copyItem(at: mod.folder, to: copy)
        for path in ["romfs/a.bfres", "romfs/dir/b.bfres"] {
            try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: copy.appendingPathComponent(path).path)
        }
        try write("finder", to: copy.appendingPathComponent("romfs/dir/.DS_Store"))
        try write("read me", to: copy.appendingPathComponent("readme.txt"))
        let copied = LocalMod(folderName: "copy", folder: copy, romfs: copy.appendingPathComponent("romfs"),
                              exefs: copy.appendingPathComponent("exefs"), isOn: true)
        XCTAssertEqual(try cache.fingerprint(of: copied), first)

        try write("onf", to: copy.appendingPathComponent("romfs/a.bfres"))
        XCTAssertNotEqual(try cache.fingerprint(of: copied).files, first.files)
        XCTAssertEqual(try cache.fingerprint(of: copied).code, first.code)
        try write("one", to: copy.appendingPathComponent("romfs/a.bfres"))
        XCTAssertEqual(try cache.fingerprint(of: copied), first)
        try fm.moveItem(at: copy.appendingPathComponent("romfs/a.bfres"), to: copy.appendingPathComponent("romfs/c.bfres"))
        XCTAssertNotEqual(try cache.fingerprint(of: copied).files, first.files)
    }

    func testALinkIsSeenButNeverFollowed() throws {
        var cache = ModFingerprintCache()
        let mod = try add("Skin", files: ["a.bfres": "one"])
        let plain = try cache.fingerprint(of: mod)
        let outside = root.appendingPathComponent("outside")
        try write("secret", to: outside.appendingPathComponent("file.bin"))
        try fm.createSymbolicLink(at: mod.folder.appendingPathComponent("romfs/link"), withDestinationURL: outside)
        let linked = try cache.fingerprint(of: mod)
        XCTAssertNotEqual(linked, plain)
        try write("changed", to: outside.appendingPathComponent("file.bin"))
        XCTAssertEqual(try cache.fingerprint(of: mod), linked)
        // A layout folder that leads out of the mod is not read.
        let folder = store.modsFolder.appendingPathComponent("Out")
        try write("x", to: outside.appendingPathComponent("contents/0100000000010000/romfs/a.bin"))
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: folder.appendingPathComponent("atmosphere"), withDestinationURL: outside)
        let out = try XCTUnwrap(store.mods().first { $0.folderName == "Out" })
        XCTAssertNotNil(out.romfs)
        XCTAssertThrowsError(try cache.fingerprint(of: out))
    }

    func testAModThatCannotBeReadToItsEndHasNoFingerprint() async throws {
        let mod = try add("Skin", files: ["a.bfres": "one", "dir/b.bfres": "two"])
        try add("Empty", files: [:])
        await expect("Empty", .untried(.unreadableMod))
        let closed = mod.folder.appendingPathComponent("romfs/dir")
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: closed.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: closed.path) } // ignored: removed with the fixture
        await expect("Skin", .untried(.unreadableMod))
        await refuse("Skin", .unreadableMod)
        XCTAssertFalse(fm.fileExists(atPath: file.path))
    }

    func testTheFingerprintIsKeptWhileSizesAndDatesStay() async throws {
        let mod = try add("Skin", files: ["a.bfres": "one"])
        // Same size and same modification date on both sides, as an archive can restore them.
        let changed = mod.folder.appendingPathComponent("romfs/a.bfres")
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: changed.path)
        for _ in 0..<3 { await expect("Skin", .untried(.never)) }
        var reads = await trials.fingerprintReads
        XCTAssertEqual(reads, 1)
        try await answer("Skin", works: true)
        try write("two", to: changed)
        try fm.setAttributes([.modificationDate: date], ofItemAtPath: changed.path)
        await expect("Skin", .recheck([.content]))
        reads = await trials.fingerprintReads
        XCTAssertEqual(reads, 2)
    }

    // MARK: - Fixture

    private enum Word: Equatable {
        case verified, notWorking, recheck(Set<ModTrialState.Change>), untried(ModTrialState.Reason)

        init(_ state: ModTrialState) {
            switch state {
            case .verified: self = .verified
            case .notWorking: self = .notWorking
            case .needsRecheck(_, let changes, _, _): self = .recheck(changes)
            case .untried(let reason): self = .untried(reason)
            }
        }
    }

    private func expect(_ name: String, _ word: Word, otherModsChanged: Bool? = nil, line: UInt = #line) async {
        let state = await trials.state(of: name, in: store, app: app, build: nil)
        XCTAssertEqual(Word(state), word, name, line: line)
        guard let otherModsChanged else { return }
        switch state {
        case .verified(_, let changed), .notWorking(_, let changed), .needsRecheck(_, _, _, let changed):
            XCTAssertEqual(changed, otherModsChanged, name, line: line)
        case .untried: XCTFail("\(name) has no trial", line: line)
        }
    }

    private func answer(_ name: String, works: Bool, online: Bool = false) async throws {
        try await trials.record(works: works, folderName: name, in: store, app: app, build: nil, online: online)
    }

    private func refuse(_ name: String, _ expected: ModTrialError, online: Bool = false, line: UInt = #line) async {
        do {
            try await answer(name, works: true, online: online)
            XCTFail("\(name) was recorded", line: line)
        } catch { XCTAssertEqual(error as? ModTrialError, expected, line: line) }
    }

    private struct Saved: Decodable { let trials: [ModTrial] }

    private func saved() throws -> [ModTrial] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Saved.self, from: Data(contentsOf: file)).trials
    }

    private func install(version: String?, engine: String?) throws {
        var info: [String: String] = [:]
        info["CFBundleShortVersionString"] = version
        info["DMCommit"] = engine
        let plist = app.appendingPathComponent("Contents/Info.plist")
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    }

    @discardableResult
    private func add(_ name: String, files: [String: String]? = nil, code: [String: String]? = nil, on: Bool = true,
                     layout: String = "romfs") throws -> LocalMod {
        let folder = (code == nil ? store.modsFolder : store.codeModsFolder).appendingPathComponent(name)
        for (tree, contents) in [(layout, files), ("exefs", code)] {
            guard let contents else { continue }
            let root = folder.appendingPathComponent(tree)
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            for (path, text) in contents { try write(text, to: root.appendingPathComponent(path)) }
        }
        try store.setOn(on, folderName: name)
        return try XCTUnwrap(store.mods().first { $0.folderName == name })
    }

    private func download(_ name: String, modID: Int, content: String) throws {
        let tree = root.appendingPathComponent("download-\(UUID())/romfs")
        try write(content, to: tree.appendingPathComponent("a.bfres"))
        try store.adopt(romfs: tree, exefs: nil, name: name, record: ModRecord(folderName: name, isOn: true, gameBananaModID: modID))
    }

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    /// Bytes and dates of the records and of the game's folder, never of the trials.
    private func snapshot() throws -> [String: String] {
        var found: [String: String] = [:]
        for folder in [store.supportFolder, store.recordsFile] {
            let inside = fm.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
            for url in [folder] + inside {
                let values = try fm.attributesOfItem(atPath: url.path)
                let bytes = values[.type] as? FileAttributeType == .typeRegular ? try Data(contentsOf: url).base64EncodedString() : ""
                found[url.path] = "\(String(describing: values[.modificationDate])) \(bytes)"
            }
        }
        return found
    }
}
