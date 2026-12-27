import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// A Mac in a temporary folder: Apple's folder of Metal images and Oort NX's cache. `xcrun` answers and remembers as the
/// real one does; `hdiutil` opens an image by putting at the mount point a script that answers the version written in
/// the image file. `codesign` vouches for what `signers` names and answers for real about the rest. The rest (that script,
/// the relay) runs for real.
final class FakeMetalMac: CommandRunning, @unchecked Sendable { // allowed: a test runs one command at a time
    /// Who signed a file, as the requirement it meets. Apple's own software also meets the wider one.
    enum Signer: String { case apple = "anchor apple", anyDeveloper = "anchor apple generic" }

    static let tested = "32023.922"
    static let newer = "32023.928"

    let root = FileManager.default.temporaryDirectory.appendingPathComponent("TestedMetal \(UUID().uuidString)")
    /// The Metal this Xcode installs for itself; nil when it has none.
    var xcodeMetal: String?
    var opens = true
    /// An `hdiutil` that never answers: its limit stops it.
    var stalls = false
    var closes = true
    /// What macOS has mounted at `mount`; a plain folder there leaves it nil.
    var volume: TestedMetal.Volume?
    /// Where macOS says that volume comes from.
    var image: String?
    private(set) var calls: [[String]] = []
    var signers: [Data: Signer] = [:]
    private var remembered: String??
    private var attached = 0

    var assets: URL { root.appendingPathComponent("Apple") }
    var cache: URL { root.appendingPathComponent("Oort NX/Metal") }
    var mount: URL { cache.appendingPathComponent("mount") }
    /// What opens and closes; `hdiutil info` only looks.
    var hdiutil: [[String]] { calls.filter { $0[0] == "/usr/bin/hdiutil" && $0[1] != "info" }.map { Array($0.dropFirst()) } }

    func metal() -> TestedMetal {
        TestedMetal(folder: cache, assets: assets, runner: self, quitRunner: self) { [unowned self] in $0.path == mount.path ? volume : nil }
    }

    @discardableResult
    func deliver(_ build: String, holding version: String?) throws -> URL {
        let asset = assets.appendingPathComponent(UUID().uuidString + ".asset")
        let restore = asset.appendingPathComponent("AssetData/Restore")
        try FileManager.default.createDirectory(at: restore, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["MobileAssetProperties": ["Build": build, "Other": 1]],
                                           format: .xml, options: 0).write(to: asset.appendingPathComponent("Info.plist"))
        let image = restore.appendingPathComponent("022-22476-056.dmg")
        if let version {
            try Data(version.utf8).write(to: image)
            signers[Data(version.utf8)] = .apple
        }
        return image
    }

    func closeImage() throws {
        (volume, image) = (nil, nil)
        try FileManager.default.removeItem(at: mount)
    }

    /// Someone else's program, which says it is the tested compiler and leaves a trace when it runs. With `signer`,
    /// `codesign` finds nothing wrong with it, as with Apple's own two launchers in front of another compiler.
    func plant(_ tools: [String] = ["metal", "metallib"], in folder: URL? = nil, signer: Signer? = nil) throws {
        let folder = folder ?? mount.appendingPathComponent("Metal.xctoolchain/usr/bin")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let program = Data("#!/bin/sh\ntouch '\(planted.path)'\necho 'Apple metal version \(Self.tested) (metalfe-\(Self.tested).4)'\n".utf8)
        signers[program] = signer
        for tool in tools {
            let file = folder.appendingPathComponent(tool)
            try program.write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
    }
    private var planted: URL { root.appendingPathComponent("the planted compiler ran") }
    var plantedRan: Bool { FileManager.default.fileExists(atPath: planted.path) }

    func run(_ executable: URL, _ arguments: [String], environment: [String: String]?, currentDirectory: URL?) throws -> CommandResult {
        calls.append([executable.path] + arguments)
        switch executable.path {
        case "/usr/bin/xcrun": return xcrun(arguments)
        case "/usr/bin/hdiutil": return try disk(arguments)
        case "/usr/bin/codesign" where arguments.dropFirst(2).allSatisfy({
            guard let signer = FileManager.default.contents(atPath: $0).flatMap({ signers[$0] }) else { return false }
            return signer == .apple || arguments[1] == "-R=" + signer.rawValue
        }):
            return CommandResult(status: 0, stdout: "", stderr: "")
        case "/bin/sh": return CommandResult(status: 0, stdout: "", stderr: "")
        default: return try SystemCommandRunner().run(executable, arguments, environment: environment, currentDirectory: currentDirectory)
        }
    }

    private func xcrun(_ arguments: [String]) -> CommandResult {
        guard Array(arguments.suffix(2)) == ["metal", "--version"] else { return CommandResult(status: 1, stdout: "", stderr: "") }
        if arguments.contains("--no-cache") || remembered == nil { remembered = .some(xcodeMetal) }
        guard let version = remembered ?? nil else {
            return CommandResult(status: 1, stdout: "", stderr: "error: cannot execute tool 'metal' due to missing Metal Toolchain")
        }
        return CommandResult(status: 0, stdout: "Apple metal version \(version) (metalfe-\(version).4)\n", stderr: "")
    }

    private func disk(_ arguments: [String]) throws -> CommandResult {
        if arguments[0] == "info" {
            let open: [[String: Any]] = volume.map { [["image-path": image ?? "", "system-entities": [["content-hint": "x"], ["dev-entry": $0.device]]]] } ?? []
            let list = try PropertyListSerialization.data(fromPropertyList: ["images": open], format: .xml, options: 0)
            return CommandResult(status: 0, stdout: String(decoding: list, as: UTF8.self), stderr: "")
        }
        guard arguments[0] == "attach" else {
            guard closes else { return CommandResult(status: 16, stdout: "", stderr: "hdiutil: couldn't unmount \"disk10\" - Resource busy") }
            try closeImage()
            return CommandResult(status: 0, stdout: "", stderr: "")
        }
        if stalls { throw CommandDeadline() }
        guard opens else { return CommandResult(status: 1, stdout: "", stderr: "hdiutil: attach failed - no mountable file systems\n") }
        let version = try String(contentsOf: URL(fileURLWithPath: arguments[5]), encoding: .utf8)
        let tools = URL(fileURLWithPath: arguments[4]).appendingPathComponent("Metal.xctoolchain/usr/bin")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        for tool in ["metal", "metallib"] {
            let script = "#!/bin/sh\n[ \"$1\" = --version ] && echo \"Apple metal version \(version) (metalfe-\(version).4)\" && exit\necho \"tested \(tool) $SDKROOT $*\"\n"
            try Data(script.utf8).write(to: tools.appendingPathComponent(tool))
            signers[Data(script.utf8)] = .apple
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tools.appendingPathComponent(tool).path)
        }
        attached += 1
        (volume, image) = (.init(device: "/dev/disk\(attached)s1", isReadOnly: true), arguments[5])
        return CommandResult(status: 0, stdout: "", stderr: "hdiutil: WARNING: attach is deprecated.")
    }
}

final class TestedMetalTests: XCTestCase {
    private let tested = FakeMetalMac.tested
    private var mac: FakeMetalMac!

    override func setUp() { mac = FakeMetalMac() }
    override func tearDown() { try? FileManager.default.removeItem(at: mac.root) } // ignored: a test may write nothing

    private func find(_ metal: TestedMetal, _ opening: TestedMetal.Opening, certified: String? = nil) -> TestedMetal.State {
        metal.prepare(certified: certified ?? tested, developerDir: nil, opening: opening)
    }

    private var opened: TestedMetal.State { .opened(relay: mac.cache.appendingPathComponent("bin", isDirectory: true)) }

    private func toolchain(_ state: TestedMetal.State) -> EngineToolchain {
        EngineToolchain.resolve(runtime: nil, repo: mac.root).with(metal: state)
    }

    // MARK: - Which compiler

    func testAnXcodeWithTheTestedMetalChangesNothing() throws {
        mac.xcodeMetal = tested
        try mac.deliver("27B47", holding: tested)
        XCTAssertEqual(find(mac.metal(), .always), .xcode)
        XCTAssertEqual(mac.hdiutil, [])
        XCTAssertFalse(FileManager.default.fileExists(atPath: mac.cache.path), "no clone, no relay")
        XCTAssertEqual(toolchain(.xcode).xcrun.path, "/usr/bin/xcrun")
    }

    func testTheTestedImageIsOpenedWhenAskedAndOnlyThen() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27C47", holding: FakeMetalMac.newer)
        let image = try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        XCTAssertNil(metal.state(for: tested))
        XCTAssertEqual(find(metal, .never), .closed(version: tested))
        XCTAssertEqual(mac.hdiutil, [], "nothing opens at launch")

        XCTAssertEqual(find(metal, .unlessFailed), opened)
        XCTAssertEqual(metal.state(for: tested), opened)
        XCTAssertNil(metal.state(for: "32023.921"), "an answer for one compiler is not one for another")
        let clone = mac.cache.appendingPathComponent("image.dmg")
        XCTAssertEqual(mac.hdiutil, [["attach", "-readonly", "-nobrowse", "-mountpoint", mac.mount.path, clone.path]])
        XCTAssertFalse(FileManager.default.fileExists(atPath: clone.path), "the clone goes once it is open")
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path), "Apple's own image is not touched")

        XCTAssertEqual(find(metal, .unlessFailed), opened)
        XCTAssertEqual(mac.hdiutil.count, 1, "already open")
    }

    func testARefusedOpeningGivesItsReasonAndWaitsForThePlayer() throws {
        try mac.deliver("27B47", holding: tested)
        mac.opens = false
        let metal = mac.metal()
        let refused = TestedMetal.State.unavailable(.refused("hdiutil: attach failed - no mountable file systems"))
        XCTAssertEqual(find(metal, .unlessFailed), refused)
        XCTAssertEqual(find(metal, .unlessFailed), refused)
        XCTAssertEqual(find(metal, .never), refused)
        XCTAssertEqual(mac.hdiutil.count, 1, "the check every few seconds does not open again")
        mac.opens = true
        XCTAssertEqual(find(metal, .always), opened)
    }

    /// `hdiutil` had no limit: one that never answers held the Metal checks, the card and the builds for good.
    func testAnOpeningThatNeverEndsIsStoppedAndSaysSo() throws {
        XCTAssertThrowsError(try SystemCommandRunner.limited(seconds: 0.2).run(
            URL(fileURLWithPath: "/bin/sleep"), ["30"], environment: nil, currentDirectory: nil)) { XCTAssertTrue($0 is CommandDeadline, "\($0)") }

        try mac.deliver("27B47", holding: tested)
        mac.stalls = true
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), .unavailable(.late))
        XCTAssertEqual(find(metal, .unlessFailed), .unavailable(.late))
        XCTAssertEqual(mac.hdiutil.count, 1, "the check every few seconds does not wait again")
        XCTAssertFalse(FileManager.default.fileExists(atPath: mac.cache.appendingPathComponent("image.dmg").path))
        mac.stalls = false
        XCTAssertEqual(find(metal, .always), opened)
    }

    func testAnImageThatHoldsAnotherCompilerIsRefusedAndClosed() throws {
        try mac.deliver("27B47", holding: FakeMetalMac.newer)
        XCTAssertEqual(find(mac.metal(), .always), .unavailable(.otherVersion(FakeMetalMac.newer)))
        XCTAssertFalse(FileManager.default.fileExists(atPath: mac.mount.path))
    }

    func testAMissingOrChangedAppleFolderIsAReasonNotACrash() throws {
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), .absent, "no folder at all")
        try mac.deliver("27C47", holding: FakeMetalMac.newer)
        let unreadable = mac.assets.appendingPathComponent("x.asset")
        try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: true)
        try Data("not a plist".utf8).write(to: unreadable.appendingPathComponent("Info.plist"))
        XCTAssertEqual(find(metal, .always), .absent, "only other compilers")
        try mac.deliver("27B47", holding: nil)
        XCTAssertEqual(find(metal, .always), .unavailable(.changed))
        XCTAssertEqual(find(metal, .always, certified: "40000.1"), .unavailable(.unknownVersion("40000.1")))
        XCTAssertEqual(mac.hdiutil, [])
    }

    func testAnUnwritableCacheIsAReason() throws {
        try mac.deliver("27B47", holding: tested)
        try Data().write(to: mac.root.appendingPathComponent("Oort NX"))
        guard case .unavailable(.unwritable) = find(mac.metal(), .always) else { return XCTFail("a file is where the folder goes") }
        XCTAssertEqual(mac.hdiutil, [])
    }

    /// `xcrun` keeps "missing" in its cache. Metal arrives, the next look must see it, and so must the checks after it.
    func testAMetalThatArrivesIsNotHiddenByTheCacheOfXcrun() throws {
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .never), .absent)
        mac.xcodeMetal = tested
        XCTAssertEqual(find(metal, .never), .xcode)
        XCTAssertEqual(try mac.run(toolchain(.xcode).xcrun, TestedMetal.question, environment: nil, currentDirectory: nil).status, 0)
        // Confirmed once, the 0.7 s of a fresh answer are not spent every few seconds.
        mac.xcodeMetal = nil
        XCTAssertEqual(find(metal, .unlessFailed), .xcode)
        XCTAssertEqual(find(metal, .always), .absent)
    }

    // MARK: - Closing

    /// Quitting does not wait for the image to close. One that stayed open is not taken as it is: see the next test.
    func testAnImageLeftOpenByAnEarlierRunIsOpenedAgain() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let before = mac.metal()
        XCTAssertEqual(find(before, .always), opened)
        before.closeAtQuit()
        XCTAssertEqual(mac.calls.last?.first, "/bin/sh", "nobody waits for hdiutil")
        let after = mac.metal()
        XCTAssertEqual(find(after, .never), .closed(version: tested), "as after a restart, not a fault")
        XCTAssertEqual(card(after).state, .ready)
        XCTAssertEqual(find(after, .never), opened)
        XCTAssertEqual(mac.hdiutil.map { $0[0] }, ["attach", "detach", "attach"])
    }

    /// Opened before Oort NX starts, and made to pass every check: the right place, the image's path, read-only, Apple's two
    /// signed launchers. Only what this run opened itself, from the image Apple signed, is served.
    func testAnImagePreparedBeforeOortStartsIsNotServed() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        try mac.plant(signer: .apple)
        (mac.volume, mac.image) = (.init(device: "/dev/disk50s1", isReadOnly: true), mac.cache.appendingPathComponent("image.dmg").path)
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .never), .closed(version: tested))
        // Held open so that it cannot be replaced: refused, now and at the next looks.
        mac.closes = false
        for opening in [TestedMetal.Opening.always, .unlessFailed, .never, .always] {
            XCTAssertEqual(find(metal, opening), .unavailable(.refused("hdiutil: couldn't unmount \"disk10\" - Resource busy")))
        }
        mac.closes = true
        XCTAssertEqual(install(metal).result.status, 0)
        XCTAssertEqual(card(metal).state, .ready)
        XCTAssertEqual(mac.hdiutil.map { $0[0] }.suffix(2), ["detach", "attach"])
        XCTAssertFalse(mac.plantedRan)
    }

    func testNothingIsClosedWhenNothingIsOpen() {
        mac.metal().closeAtQuit()
        XCTAssertEqual(mac.calls, [])
    }

    func testAnotherEnginesCompilerReplacesTheOpenOne() throws {
        try mac.deliver("27B47", holding: tested)
        try mac.deliver("27A266a", holding: "32023.921")
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), opened)
        XCTAssertEqual(find(metal, .always, certified: "32023.921"), opened)
        XCTAssertEqual(mac.hdiutil.map { $0[0] }, ["attach", "detach", "attach"])
        mac.closes = false
        mac.opens = false
        guard case .unavailable(.refused) = find(metal, .always) else { return XCTFail("the other compiler never serves instead") }
    }

    func testAnImageClosedByHandIsClosedNotOpened() throws {
        try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), opened)
        try mac.closeImage()
        XCTAssertEqual(metal.state(for: tested), .closed(version: tested))
        XCTAssertEqual(find(metal, .unlessFailed), opened)
    }

    /// macOS lets an image open over another; the one underneath then refused to close for minutes.
    func testAnImageThatDoesNotCloseIsNeverCoveredByAnother() throws {
        try mac.deliver("27B47", holding: tested)
        try mac.deliver("27A266a", holding: "32023.921")
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always, certified: "32023.921"), opened)
        mac.closes = false
        XCTAssertEqual(find(metal, .always), .unavailable(.refused("hdiutil: couldn't unmount \"disk10\" - Resource busy")))
        XCTAssertEqual(mac.hdiutil.filter { $0[0] == "attach" }.count, 1)
        mac.closes = true
        XCTAssertEqual(find(metal, .always), opened)
    }

    // MARK: - Apple's compiler, and one judge

    /// As the app does: the probe starts with what the last look found (`SetupModel.engineToolchain`).
    private func card(_ metal: TestedMetal, developerDir: URL? = nil, runner: (any CommandRunning & Sendable)? = nil) -> SetupItem {
        let facts = SetupProbe(runner: runner ?? mac, toolchain: EngineToolchain.resolve(runtime: nil, repo: mac.root).with(metal: metal.state(for: tested)),
                               metal: metal, opening: .unlessFailed,
                               developerDir: developerDir, engineFolder: mac.root, pinnedCommit: "af616f5", certifiedMetal: tested,
                               allowUntested: false, keysDirectory: mac.root, libraryFolder: nil).facts()
        return SetupCheck.items(from: facts).first { $0.id == .metal }!
    }

    private func install(_ metal: TestedMetal, developerDir: URL? = nil) -> MetalInstall.Outcome {
        MetalInstall.run(certified: tested, requirements: .current, allowUntested: false,
                         download: { _ in XCTFail("no download"); return CommandResult(status: 1, stdout: "", stderr: "") },
                         prepare: { metal.prepare(certified: tested, developerDir: developerDir, opening: .always) },
                         xcodeCompiler: { CommandResult(status: 1, stdout: "", stderr: "") })
    }

    /// A cache cleaner takes the relay while Oort NX runs; the open image is read-only and stays.
    func testLostRelayNeverGoesBackToInstallInSilence() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        XCTAssertEqual(card(metal).state, .ready)
        let bin = mac.cache.appendingPathComponent("bin")
        try FileManager.default.removeItem(at: bin)
        XCTAssertEqual(metal.state(for: tested), .closed(version: tested), "a build waits for the next look")
        XCTAssertEqual(card(metal).state, .ready, "written again")
        try FileManager.default.removeItem(at: bin)
        let outcome = install(metal)
        let after = card(metal)
        XCTAssertEqual(outcome.result.status, 0)
        XCTAssertEqual(after.state, .ready, "success announced, then Install again without a word")
        // Another script in its place is not used either.
        try Data("#!/bin/sh\necho 'Apple metal version \(tested) (metalfe-\(tested).4)'\n".utf8).write(to: bin.appendingPathComponent("xcrun"))
        XCTAssertEqual(metal.state(for: tested), .closed(version: tested))
        XCTAssertEqual(find(metal, .never), opened)
        XCTAssertEqual(try Data(contentsOf: bin.appendingPathComponent("xcrun")), Data(TestedMetal.relayScript.utf8))
        XCTAssertEqual(mac.hdiutil.count, 1, "the image never closed")
    }

    /// Apple's own xcrun refuses (licence to accept after an Xcode update, folder moved): the compiler answers, the relay does not.
    func testARelayThatAppleRefusesNeverGoesBackToInstallInSilence() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        let broken = mac.root // not a developer folder: the real xcrun refuses it
        for pressed in [false, true] {
            let outcome = pressed ? install(metal, developerDir: broken) : nil
            if let outcome {
                XCTAssertNotEqual(outcome.result.status, 0)
                XCTAssertEqual(outcome.failure, "Xcode does not answer. Open it once, then try again.")
            }
            let card = card(metal, developerDir: broken)
            XCTAssertEqual(card.state, .failed)
            XCTAssertEqual(card.detail, "Xcode does not answer. Open it once, then try again.")
            XCTAssertEqual(card.actionTitle, "Try again")
        }
        XCTAssertEqual(card(metal).state, .ready, "Xcode answers again: nothing to press")
        XCTAssertEqual(mac.hdiutil.map { $0[0] }, ["attach"], "the image was right all along")
    }

    /// `xcrun` fails right after it answered `prepare`: the card takes that answer and does not ask again.
    func testTheCardTakesTheAnswerThatWasJustGiven() throws {
        struct Mute: CommandRunning, Sendable {
            let mac: FakeMetalMac
            func run(_ executable: URL, _ arguments: [String], environment: [String: String]?, currentDirectory: URL?) throws -> CommandResult {
                if arguments == TestedMetal.question { return CommandResult(status: 1, stdout: "", stderr: "xcrun: error") }
                return try mac.run(executable, arguments, environment: environment, currentDirectory: currentDirectory)
            }
        }
        try mac.deliver("27B47", holding: tested)
        for (xcode, state) in [(tested, TestedMetal.State.xcode), (FakeMetalMac.newer, opened)] {
            mac.xcodeMetal = xcode
            let metal = mac.metal()
            XCTAssertEqual(find(metal, .always), state)
            XCTAssertEqual(card(metal, runner: Mute(mac: mac)).state, .ready, "\(state)")
        }
    }

    /// The relay's folder comes first in the engine's PATH: a program put there would run in place of the real one.
    func testAProgramPutNextToTheRelayIsRemovedBeforeTheFolderIsUsed() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let bin = mac.cache.appendingPathComponent("bin")
        let metal = mac.metal()
        for time in ["before Oort NX opens the image", "while it runs"] {
            try mac.plant(["make", ".hidden"], in: bin)
            XCTAssertNotEqual(metal.state(for: tested), opened, "a build waits for the next look, \(time)")
            XCTAssertEqual(card(metal).state, .ready, time)
            XCTAssertEqual(metal.state(for: tested), opened, time)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: bin.path), ["xcrun"], time)
            let environment = toolchain(opened).environment(base: ProcessInfo.processInfo.environment, developerDir: nil)
            _ = try SystemCommandRunner().run(URL(fileURLWithPath: "/usr/bin/env"), ["make", "--version"], environment: environment, currentDirectory: nil)
            XCTAssertFalse(mac.plantedRan, time)
        }
        XCTAssertEqual(mac.hdiutil.count, 1, "the image never closed")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: mac.cache.path).sorted(), ["bin", "mount"], "nothing left aside")
    }

    /// Emptying that folder never empties one of the player's.
    func testALinkInPlaceOfTheRelaysFolderGoesWithoutWhatItPointsTo() throws {
        try mac.deliver("27B47", holding: tested)
        let theirs = mac.root.appendingPathComponent("the player's folder")
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: theirs.appendingPathComponent("notes"))
        try FileManager.default.createDirectory(at: mac.cache, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: mac.cache.appendingPathComponent("bin"), withDestinationURL: theirs)
        XCTAssertEqual(find(mac.metal(), .always), opened)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: theirs.path), ["notes"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: mac.cache.appendingPathComponent("bin").path), ["xcrun"])
    }

    /// The right words in a file that can no longer run: Xcode was blamed.
    func testARelayThatCanNoLongerRunIsWrittenAgain() throws {
        try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), opened)
        let relay = mac.cache.appendingPathComponent("bin/xcrun").path
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: relay)
        XCTAssertEqual(metal.state(for: tested), .closed(version: tested))
        XCTAssertEqual(find(metal, .unlessFailed), opened)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: relay))
    }

    /// Something else puts a program where the image opens, before Oort NX looks.
    func testAProgramPutInTheFolderIsRefusedWithoutRunning() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        try mac.plant()
        let more = mac.mount.appendingPathComponent("more")
        try Data().write(to: more)
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .never), .unavailable(.notApples))
        let refused = card(metal)
        XCTAssertEqual(refused.state, .failed)
        XCTAssertEqual(refused.detail, "This compiler is not the one Apple signed. Oort NX did not run it. Try again to replace it.")
        XCTAssertEqual(refused.action, .openMetal)
        XCTAssertEqual(mac.hdiutil, [])

        XCTAssertEqual(install(metal).result.status, 0)
        XCTAssertEqual(card(metal).state, .ready)
        XCTAssertFalse(FileManager.default.fileExists(atPath: more.path), "under the image, it would come back when the image closes")
        XCTAssertFalse(mac.plantedRan)
    }

    /// The same program, this time in an image: a volume is not a proof, nor are its name and its read-only state.
    func testAVolumeThatIsNotApplesIsRefusedWithoutRunning() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let clone = mac.cache.appendingPathComponent("image.dmg").path
        for (origin, isReadOnly) in [(clone, true), (clone, false), ("/tmp/other.dmg", true)] {
            let metal = mac.metal()
            try mac.plant()
            (mac.volume, mac.image) = (.init(device: "/dev/disk50s1", isReadOnly: isReadOnly), origin)
            XCTAssertEqual(find(metal, .never), .unavailable(.notApples), "\(origin) \(isReadOnly)")
            XCTAssertEqual(find(metal, .always), opened, "replaced when the player asks")
            XCTAssertEqual(mac.hdiutil.map { $0[0] }.suffix(2), ["detach", "attach"])
            try mac.closeImage()
        }
        XCTAssertFalse(mac.plantedRan)
    }

    /// Apple's tools, signature included, copied where they do not belong: the volume has to come from Oort NX's image.
    func testApplesOwnToolsFromAnotherImageAreNotServed() throws {
        try mac.deliver("27B47", holding: tested)
        for (origin, isReadOnly) in [("/tmp/other.dmg", true), (mac.cache.appendingPathComponent("image.dmg").path, false)] {
            XCTAssertEqual(find(mac.metal(), .always), opened)
            mac.image = origin
            mac.volume?.isReadOnly = isReadOnly
            XCTAssertEqual(find(mac.metal(), .never), .unavailable(.notApples), "\(origin) \(isReadOnly)")
            try mac.closeImage()
        }
    }

    /// Any developer Apple knows can sign a program: that signature is not Apple's own.
    func testWhatAnotherDeveloperSignedIsNotApples() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        let image = try mac.deliver("27B47", holding: tested)
        try mac.plant(signer: .anyDeveloper)
        (mac.volume, mac.image) = (.init(device: "/dev/disk50s1", isReadOnly: true), mac.cache.appendingPathComponent("image.dmg").path)
        XCTAssertEqual(find(mac.metal(), .never), .unavailable(.notApples), "the tools")
        try mac.closeImage()

        try Data("a developer's".utf8).write(to: image)
        mac.signers[Data("a developer's".utf8)] = .anyDeveloper
        XCTAssertEqual(find(mac.metal(), .always), .unavailable(.notApples), "the image")
        XCTAssertEqual(mac.hdiutil, [])
        XCTAssertFalse(mac.plantedRan)
    }

    /// The clone is in the player's folder: another image put in its place does not open.
    func testAnImageAppleDidNotSignIsNotOpened() throws {
        let image = try mac.deliver("27B47", holding: tested)
        try Data("not Apple's".utf8).write(to: image)
        XCTAssertEqual(find(mac.metal(), .always), .unavailable(.notApples))
        XCTAssertEqual(mac.hdiutil, [])
    }

    /// Another disk took the place of the one that was checked, between the check and the build. An image that gets the same
    /// disk number is not seen: a limit, written in docs/how-it-works/architecture.md.
    func testABuildWaitsWhenAnotherDiskIsThere() throws {
        try mac.deliver("27B47", holding: tested)
        let metal = mac.metal()
        XCTAssertEqual(find(metal, .always), opened)
        mac.volume = .init(device: "/dev/disk50s1", isReadOnly: true)
        XCTAssertEqual(metal.state(for: tested), .closed(version: tested))
    }

    func testOnlyAFolderWhereAVolumeIsMountedIsAVolume() throws {
        let data = try XCTUnwrap(TestedMetal.Volume(mountedAt: URL(fileURLWithPath: "/System/Volumes/Data")))
        XCTAssertTrue(data.device.hasPrefix("/dev/disk"), data.device)
        XCTAssertFalse(data.isReadOnly)
        try FileManager.default.createDirectory(at: mac.root, withIntermediateDirectories: true)
        XCTAssertNil(TestedMetal.Volume(mountedAt: mac.root))
        XCTAssertNil(TestedMetal.Volume(mountedAt: mac.mount))
    }

    /// The 60-second limit is the one the app runs with.
    func testTheAppsOwnCompilerHasTheLimit() throws {
        let runner = try XCTUnwrap(Mirror(reflecting: TestedMetal.shared).descendant("runner"))
        XCTAssertEqual(Mirror(reflecting: runner).descendant("seconds") as? Double, 60)
    }

    // MARK: - Checks and builds

    /// After a restart the image is closed: Setup must not come back, and Build must stay available.
    func testAClosedImageNeitherReopensSetupNorBlocksBuilds() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let engine = mac.root.appendingPathComponent("engine")
        try writeLock(in: engine)
        let facts = SetupProbe(runner: mac, toolchain: toolchain(.absent), metal: mac.metal(), developerDir: nil, engineFolder: engine,
                               pinnedCommit: "af616f5", certifiedMetal: tested, allowUntested: false,
                               keysDirectory: mac.root, libraryFolder: nil).facts()
        XCTAssertEqual(facts.metal, .closed(version: tested))
        let card = SetupCheck.items(from: facts).filter { $0.id == .metal }
        XCTAssertEqual(card.map(\.state), [.ready])
        XCTAssertFalse(SetupCheck.shouldReopen(previous: [.metal: .ready], current: card))

        let closed = toolchain(.closed(version: tested))
        let status = NXNativeEnvironment(repoURL: engine, toolchain: closed, runner: mac).inspect()
        XCTAssertEqual(status.metalVersion, tested)
        XCTAssertFalse(status.issues.contains("Metal compiler not found."))
        XCTAssertEqual(try metalCheck(closed, engine).status, .warn)
        XCTAssertEqual(mac.hdiutil, [])
    }

    func testTheChecksAskTheCompilerThatBuilds() throws {
        mac.xcodeMetal = FakeMetalMac.newer
        try mac.deliver("27B47", holding: tested)
        let engine = mac.root.appendingPathComponent("engine")
        try writeLock(in: engine)
        let served = toolchain(find(mac.metal(), .always))
        XCTAssertEqual(try metalCheck(served, engine).status, .pass)
        XCTAssertEqual(NXNativeEnvironment(repoURL: engine, toolchain: served, runner: mac).inspect().metalVersion, tested)
        let refused = try metalCheck(toolchain(.unavailable(.silent)), engine)
        XCTAssertEqual(refused.status, .block)
        XCTAssertTrue(refused.detail.hasSuffix(TestedMetal.Problem.silent.sentence), refused.detail)

        let command = BuildCommandBuilder.make(repo: engine, toolchain: served, workspace: mac.root, keys: nil,
                                               output: mac.root.appendingPathComponent("a.app"), developerDir: URL(fileURLWithPath: "/D"))
        let folders = try XCTUnwrap(command.environment["PATH"]).split(separator: ":").map(String.init)
        let first = folders.map { $0 + "/xcrun" }.first { FileManager.default.isExecutableFile(atPath: $0) }
        XCTAssertEqual(first, served.xcrun.path, "the engine finds the xcrun the checks asked")
        XCTAssertEqual(served.xcrun, mac.cache.appendingPathComponent("bin/xcrun"), "a fixed place, in Oort NX's own folder")
        XCTAssertFalse(mac.calls.joined().contains { $0.contains("cryptexd") })
    }

    private func writeLock(in engine: URL) throws {
        let tools = engine.appendingPathComponent("dm/gfx/tools")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try "metal_macosx\tApple metal version \(tested) (metalfe-\(tested).4)\n"
            .write(to: tools.appendingPathComponent("dmsh_chain.lock"), atomically: true, encoding: .utf8)
    }

    private func metalCheck(_ toolchain: EngineToolchain, _ engine: URL) throws -> CompatibilityCheck {
        let report = MacNXNative(place: Place(UUID()), checkout: engine.path, prescribed: "af616f5", expected: "af616f5", runner: mac)
            .compatibility(toolchain: toolchain).1
        return try XCTUnwrap(report.checks.first { $0.id == "metal" })
    }

    // MARK: - The relay, run for real

    func testTheRelayServesTheTestedCompilerAndNeverAnother() throws {
        try mac.deliver("27B47", holding: tested)
        let relay = toolchain(find(mac.metal(), .always)).xcrun
        func xcrun(_ arguments: [String], sdk: String? = "/sdk") throws -> CommandResult {
            var environment = ProcessInfo.processInfo.environment
            environment["SDKROOT"] = sdk
            return try SystemCommandRunner().run(relay, arguments, environment: environment, currentDirectory: nil)
        }
        let tools = mac.mount.appendingPathComponent("Metal.xctoolchain/usr/bin").resolvingSymlinksInPath().path
        for option in ["-f", "-find", "--find"] {
            let found = try xcrun([option, "metal"]).stdout.trimmingCharacters(in: .newlines)
            XCTAssertEqual(URL(fileURLWithPath: found).resolvingSymlinksInPath().path, tools + "/metal")
        }
        XCTAssertEqual(try xcrun(["metal", "-c", "a b.metal"]).stdout, "tested metal /sdk -c a b.metal\n")
        XCTAssertEqual(try xcrun(["--no-cache", "metallib", "x"]).stdout, "tested metallib /sdk x\n", "xcrun's own options are not the tool's")
        XCTAssertTrue(try xcrun(["-sdk", "macosx", "metal", "-c", "x"]).stdout.contains("MacOSX"), "the SDK asked for wins")
        XCTAssertTrue(try xcrun(["metal", "x"], sdk: nil).stdout.contains("MacOSX"), "a tool run directly needs an SDK")
        XCTAssertTrue(try xcrun(["--find", "clang"], sdk: nil).stdout.hasSuffix("/clang\n"), "the rest is Apple's")

        XCTAssertEqual(try xcrun(["metal-tt", "-version"]).status, 69, "a tool the image lacks")
        try mac.closeImage()
        for arguments in [["metal", "--version"], ["-sdk", "macosx", "metal", "--version"], ["-f", "metal"]] {
            let lost = try xcrun(arguments)
            XCTAssertEqual(lost.status, 69)
            XCTAssertEqual(lost.stdout, "")
            XCTAssertTrue(lost.stderr.contains("tested Metal compiler is not open"), lost.stderr)
        }
    }

    // MARK: - On a real Mac

    /// The real code on this Mac, off unless asked for: OORT_TESTED_METAL_PROOF=1. It opens the tested image, compiles
    /// a shader through the relay as the engine does, and closes it. It never downloads: without the asset, it fails.
    func testProofOnThisMac() throws {
        guard ProcessInfo.processInfo.environment["OORT_TESTED_METAL_PROOF"] == "1" else { throw XCTSkip("OORT_TESTED_METAL_PROOF=1 runs it") }
        let runner = SystemCommandRunner()
        let version = ToolchainRequirements.current.fallbackMetal
        let metal = TestedMetal(folder: mac.cache)
        func say(_ line: String) { print("PROOF \(line)") }
        say("xcode: \(try runner.run(URL(fileURLWithPath: "/usr/bin/xcrun"), TestedMetal.freshQuestion, environment: nil, currentDirectory: nil).stdout.split(separator: "\n").first ?? "no Metal")")
        say("look: \(metal.prepare(certified: version, developerDir: nil, opening: .never))")
        let start = Date()
        let state = metal.prepare(certified: version, developerDir: nil, opening: .always)
        say("open: \(state) in \(String(format: "%.2f", Date().timeIntervalSince(start))) s")
        defer {
            // ignored: the line below says "failed"
            let closed = try? runner.run(URL(fileURLWithPath: "/usr/bin/hdiutil"), ["detach", mac.mount.path], environment: nil, currentDirectory: nil)
            say("close: \(closed.map { "\($0.status)" } ?? "failed")")
        }
        let served = EngineToolchain.resolve(runtime: nil, repo: mac.root).with(metal: state)
        let environment = served.environment(base: ProcessInfo.processInfo.environment, developerDir: nil)
        func engine(_ arguments: String...) throws -> CommandResult {
            try runner.run(URL(fileURLWithPath: "/usr/bin/env"), ["xcrun", "-sdk", "macosx"] + arguments, environment: environment, currentDirectory: mac.root)
        }
        // What each check costs: the relay alone, then with the volume and the signature before it.
        func timed(_ work: () throws -> Void) rethrows -> String {
            let start = Date()
            for _ in 0..<5 { try work() }
            return String(format: "%.3f s", Date().timeIntervalSince(start) / 5)
        }
        var again = state
        say("check again: \(timed { again = metal.prepare(certified: version, developerDir: nil, opening: .unlessFailed) }), of which the relay \(try timed { _ = try runner.run(EngineToolchain.resolve(runtime: nil, repo: mac.root).with(metal: state).xcrun, TestedMetal.question, environment: nil, currentDirectory: nil) })")
        XCTAssertEqual(again, state)
        say("asked before a build: \(timed { again = metal.state(for: version) ?? .absent })")
        XCTAssertEqual(again, state)
        say("volume: \(TestedMetal.Volume(mountedAt: mac.mount).map { "\($0)" } ?? "none")")
        say("clone left: \(FileManager.default.fileExists(atPath: mac.cache.appendingPathComponent("image.dmg").path))")
        let answer = try engine("metal", "--version")
        say("metal --version: \(answer.stdout.split(separator: "\n").first ?? "")")
        XCTAssertEqual(MetalVersion.parse(answer.stdout), version)
        try "#include <metal_stdlib>\nusing namespace metal;\nkernel void k(device float *a [[buffer(0)]], uint i [[thread_position_in_grid]]) { a[i] = sin(a[i]); }\n"
            .write(to: mac.root.appendingPathComponent("k.metal"), atomically: true, encoding: .utf8)
        let compiled = try engine("metal", "-c", "-O1", "k.metal", "-o", "k.air")
        let linked = try engine("metallib", "k.air", "-o", "k.metallib")
        let library = try Data(contentsOf: mac.root.appendingPathComponent("k.metallib"))
        say("shader: metal \(compiled.status), metallib \(linked.status), \(library.count) bytes, \(String(decoding: library.prefix(4), as: UTF8.self))")
        XCTAssertEqual([compiled.status, linked.status], [0, 0], compiled.stderr + linked.stderr)
        XCTAssertEqual(library.prefix(4), Data("MTLB".utf8))
        say("tool: \(try engine("-f", "metal").stdout.trimmingCharacters(in: .newlines))")
    }
}
