import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// Build while the tested Metal is not ready: it opens Setup, not the settings of the override, and waits for a closed image.
@MainActor
final class BuildMetalGateTests: XCTestCase {
    private let tested = ToolchainRequirements.current.fallbackMetal
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        AppData.oortProbeHome.withLock { [root] in $0 = root }
    }

    override func tearDown() async throws {
        AppData.oortProbeHome.withLock { $0 = nil }
        try? FileManager.default.removeItem(at: root) // ignored: a temporary folder
    }

    private func makeModel() throws -> AppViewModel {
        let repository = CatalogRepository(store: .init(directory: root))
        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        SoundEffectService.shared.bind(to: settings)
        return AppViewModel(settingsStore: settings, catalog: try repository.load(), repository: repository, registerNotifications: false)
    }

    private func game() throws -> PortedGame {
        let source = root.appendingPathComponent("Here.nsp")
        try Data([1]).write(to: source)
        var game = PortedGame(name: "Synthetic", url: root.appendingPathComponent("Workspace"), platform: .macApp, sizeBytes: 0,
                              modificationDate: .distantPast)
        game.titleId = "0100000000008000"
        game.sources = [GameFileItem(url: source, kind: .base, sizeBytes: 1)]
        return game
    }

    func testABuildTheMetalGateRefusesOpensSetup() throws {
        let model = try makeModel()
        let game = try game()
        XCTAssertEqual(model.primaryStep(for: game), .build)
        model.setup.compatibilityReport = CompatibilityReport(
            ok: false, checks: [.init(id: "metal", title: "Metal compiler", status: .block, detail: "x")],
            metal: .newer(installed: "32023.928", required: tested))
        XCTAssertTrue(model.buildsBlockedByToolchain)
        model.showSetupCheck = false
        var started = false
        model.runPrimaryRepair(game) { started = true }
        XCTAssertTrue(model.showSetupCheck, "Build must open Setup")
        XCTAssertFalse(started)
        XCTAssertTrue(model.buildQueue.isEmpty)
    }

    /// After a restart the image is closed and the gate lets it through (`warn`): only this wait keeps Xcode's own Metal out.
    func testABuildWaitsWhileTheTestedMetalIsClosed() throws {
        let engine = root.appendingPathComponent("engine")
        try FileManager.default.createDirectory(at: engine, withIntermediateDirectories: true)
        let model = try makeModel()
        // Without a Game apps folder the build stops before it asks about Metal.
        let apps = root.appendingPathComponent("Applications")
        try FileManager.default.createDirectory(at: apps, withIntermediateDirectories: true)
        model.libraryFolder = apps
        model.setup.testedMetal = try closedMetal()
        model.setup.nxnativePath = engine.path
        model.setup.isNxnativeValid = true
        model.setup.environmentStatus = EnvironmentStatus(repoURL: engine, pythonURL: nil, developerDir: nil, metalVersion: tested,
                                                          xcodeVersion: "27.3", tools: [], issues: [])
        model.porting.restoreBuildQueue([])
        XCTAssertFalse(model.porting.environmentCheckPending)
        XCTAssertEqual(model.setup.engineToolchain.xcrun.path, "/usr/bin/xcrun", "closed: the engine would find Xcode's own Metal")
        XCTAssertTrue(model.porting.mustQueueBuild, "Build must wait for the image")
        XCTAssertThrowsError(try model.porting.beginBuild(for: try game())) {
            XCTAssertTrue($0.localizedDescription.contains(L10n.text("This Mac is still being checked. Try again in a moment.")), "\($0)")
        }
    }

    /// Apple's image is on this Mac, nothing is open, and no command answers.
    private func closedMetal() throws -> TestedMetal {
        struct Silent: CommandRunning {
            func run(_ executable: URL, _ arguments: [String], environment: [String: String]?, currentDirectory: URL?) -> CommandResult {
                CommandResult(status: 1, stdout: "", stderr: "")
            }
        }
        let asset = root.appendingPathComponent("Apple/x.asset")
        let restore = asset.appendingPathComponent("AssetData/Restore")
        try FileManager.default.createDirectory(at: restore, withIntermediateDirectories: true)
        try PropertyListSerialization.data(fromPropertyList: ["MobileAssetProperties": ["Build": "27B47"]], format: .xml, options: 0)
            .write(to: asset.appendingPathComponent("Info.plist"))
        try Data().write(to: restore.appendingPathComponent("x.dmg"))
        let metal = TestedMetal(folder: root.appendingPathComponent("Metal"), assets: asset.deletingLastPathComponent(), runner: Silent(), quitRunner: Silent())
        XCTAssertEqual(metal.prepare(certified: tested, developerDir: nil, opening: .never), .closed(version: tested))
        return metal
    }
}
