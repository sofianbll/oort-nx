import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// A build stopped by a mod: the button turns off that mod and no other, and a mod turned off by hand is no longer
/// blamed. Synthetic game and mods; the build asked for only waits in the queue.
@MainActor
final class ModFailureTests: XCTestCase {
    private let guilty = "Lune sans musique dans toutes les courses", innocent = "Lune sans musique dans tous les menus"
    private var root: URL!
    private var store: ModStore!
    private var model: AppViewModel!

    override func setUp() async throws {
        let account = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) }
        try XCTSkipIf(NSHomeDirectory() == account, "Writes the app's data folder: run scripts/check swift.")
        let files = FileManager.default
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let source = root.appendingPathComponent("Solar Garden.nsp")
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([1]).write(to: source)

        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        SoundEffectService.shared.bind(to: settings)
        // A title of its own: the mods of a test never meet another's.
        let title = "0100" + UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12)
        var game = PortedGame(name: "Solar Garden", url: root, platform: .macApp, sizeBytes: 1,
                              modificationDate: .now, titleId: title)
        game.sources = [.init(url: source, kind: .base, titleId: title, sizeBytes: 1)]
        let repository = CatalogRepository(store: .init(directory: root))
        let catalog = try repository.mergeNXNative(scanned: [game], enableSource: true)
        model = AppViewModel(settingsStore: settings, catalog: catalog, repository: repository, registerNotifications: false)
        // The environment check never ends here, so a build waits its turn and no engine starts.
        model.setup.isNxnativeValid = true
        model.porting.restoreBuildQueue([])

        store = try XCTUnwrap(model.modStore(for: current))
        for name in [guilty, innocent] {
            let patch = root.appendingPathComponent(name).appendingPathComponent("exefs/version.pchtxt")
            try files.createDirectory(at: patch.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("same patch".utf8).write(to: patch)
            try store.importCodeMod(from: root.appendingPathComponent(name))
        }
    }

    override func tearDown() async throws {
        for folder in [store?.supportFolder, root].compactMap({ $0 }) where FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    private var current: PortedGame { model.libraryGames[0] }
    private var on: [String] { store.mods().filter(\.isOn).map(\.folderName) }

    /// The failure a build of the mods that are on leaves on the game, as `finishBuild` saves it.
    private func fail(blaming blamed: [String]) throws {
        let staged = try store.codeMods(store.enabledCodeMods(), stage: nil)
        let names = try blamed.map { folder in try XCTUnwrap(staged.first { try store.codeMod(staged: $0)?.folderName == folder }) }
        let paths = names.map { "/T/code-mods/\($0)/exefs/version.pchtxt" }
        let line = names.count == 1
            ? "[RED] --mods: none of \(names[0])'s code patches fit this version of the game (version.pchtxt): it is made for another version"
            : "[RED] mod code patches \(paths[0]) and \(paths[1]) both patch main at 0x10: two mods that cannot go together"
        let folders = Dictionary(uniqueKeysWithValues: zip(names, blamed))
        let reason = PortingFailureClassifier.classify(log: line, keysPath: "", sourcePaths: [], modFolder: { folders[$0] })
        model.applyCatalog(try model.catalogRepository.updateNXNative(id: current.id) {
            $0.status = .failed
            $0.portingFailure = .failed
            $0.portingFailureReason = reason
        })
        XCTAssertEqual(model.portingPills(current), .failed(.failed))
    }

    func testTheButtonTurnsOffTheGuiltyModAndBuildsAgain() throws {
        try fail(blaming: [guilty])
        let pill = try XCTUnwrap(FailedPill.pills(for: current.portingFailureReason).first)
        XCTAssertEqual(current.portingFailureReason?.title, "The mod \(guilty) is made for another version of the game")
        model.porting.pressFailedPill(pill, game: current, router: AppRouter())
        XCTAssertEqual(on, [innocent])
        XCTAssertNil(model.alertMessage)
        XCTAssertNil(current.portingFailure)
        XCTAssertEqual(model.portingPills(current), .queued)
    }

    /// The mod changed since the build: nothing is turned off on a guess.
    func testAReplacedModIsLeftOn() throws {
        try fail(blaming: [guilty])
        let pill = try XCTUnwrap(FailedPill.pills(for: current.portingFailureReason).first)
        try Data("another version".utf8).write(to: store.codeModsFolder.appendingPathComponent(guilty).appendingPathComponent("exefs/version.pchtxt"))
        model.porting.pressFailedPill(pill, game: current, router: AppRouter())
        XCTAssertEqual(Set(on), [guilty, innocent])
        XCTAssertEqual(model.portingPills(current), .queued)
    }

    func testAModTurnedOffByHandIsNoLongerBlamed() throws {
        try fail(blaming: [guilty])
        try store.setOn(false, folderName: innocent)
        model.settleModFailure(of: current)
        XCTAssertEqual(current.portingFailure, .failed, "the guilty mod is still on")
        try store.setOn(false, folderName: guilty)
        model.settleModFailure(of: current)
        XCTAssertNil(current.portingFailure)
        XCTAssertNil(current.portingFailureReason)
        XCTAssertEqual(current.status, .notBuilt)
        XCTAssertEqual(model.portingPills(current), .normal)
        XCTAssertTrue(model.buildQueue.isEmpty, "a change by hand builds nothing")
    }

    func testTurningOffEitherOfTwoModsSettlesTheirCollision() throws {
        try fail(blaming: [guilty, innocent])
        model.settleModFailure(of: current)
        XCTAssertEqual(current.portingFailure, .failed)
        try store.setOn(false, folderName: innocent)
        model.settleModFailure(of: current)
        XCTAssertNil(current.portingFailure)
    }

    func testAFailureWithoutAModIsKept() throws {
        try fail(blaming: [guilty])
        model.applyCatalog(try model.catalogRepository.updateNXNative(id: current.id) {
            $0.portingFailureReason = PortingFailureReason(kind: .diskFull)
        })
        try store.setOn(false, folderName: guilty)
        model.settleModFailure(of: current)
        XCTAssertEqual(current.portingFailureReason?.kind, .diskFull)
    }
}
