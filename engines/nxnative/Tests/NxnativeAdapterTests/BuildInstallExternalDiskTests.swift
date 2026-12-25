import Foundation
import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// A finished build goes into a Game apps folder on an external disk: a disk image of each format, the build folder
/// `BuildScratch` chooses for it, and the real installer. Only the engine is a script.
final class BuildInstallExternalDiskTests: XCTestCase {
    private let fm = FileManager.default
    private var root: URL!

    override func setUpWithError() throws {
        root = fm.temporaryDirectory.appendingPathComponent("OortBuildDisk-\(UUID().uuidString)").resolvingSymlinksInPath()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? fm.removeItem(at: root) } // ignored: fixture cleanup

    func testAnAPFSDiskTakesAFirstBuild() throws { try assertInstalls(on: "APFS", replacing: false) }
    func testAnAPFSDiskTakesARebuild() throws { try assertInstalls(on: "APFS", replacing: true) }
    func testAMacOSExtendedDiskTakesAFirstBuild() throws { try assertInstalls(on: "HFS+", replacing: false) }
    func testAMacOSExtendedDiskTakesARebuild() throws { try assertInstalls(on: "HFS+", replacing: true) }
    func testAnExFATDiskTakesAFirstBuild() throws { try assertInstalls(on: "ExFAT", replacing: false) }
    func testAnExFATDiskTakesARebuild() throws { try assertInstalls(on: "ExFAT", replacing: true) }

    private func assertInstalls(on format: String, replacing: Bool,
                                file: StaticString = #filePath, line: UInt = #line) throws {
        let apps = try disk(format)
        // A name of its own, to be found again in the test process's Trash.
        let final = apps.appendingPathComponent("Game-\(UUID().uuidString).app")
        if replacing { try makeApp(at: final, version: "1") }
        XCTAssertNil(GameAppDestination.folderProblem(at: apps), "Nothing warns before the build", file: file, line: line)

        let result = try build(version: "2", to: final)
        XCTAssertNil(result.error, "What the player reads", file: file, line: line)
        XCTAssertEqual(result.outputURL, final, file: file, line: line)
        XCTAssertEqual(BuildOutputInstaller.version(of: final), "2", file: file, line: line)
        if result.success {
            XCTAssertEqual(try BuildOutputInstaller.checkSignature(final).status, 0, file: file, line: line)
        }
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: apps.path).filter { $0.hasPrefix(".nxlibrary-incoming-") }, [],
                       "No second copy of the game stays hidden on the disk", file: file, line: line)

        // The dialog's Retry button.
        guard let held = result.heldApp else { return }
        var game = PortedGame(name: "Game", url: final, platform: .macApp, sizeBytes: 1, modificationDate: Date())
        PendingInstaller.hold(PendingInstall(tempApp: held, finalApp: final, record: BuildRecord(), toolchain: ToolchainInfo(),
                                             expectedDestination: result.expectedDestination), for: &game)
        XCTAssertNoThrow(try PendingInstaller.install(&game), "Retry", file: file, line: line)
    }

    private func build(version: String, to final: URL) throws -> BuildResult {
        let made = root.appendingPathComponent("engine-output.app")
        try makeApp(at: made, version: version)
        let scratch = BuildScratch.choose(core: root.appendingPathComponent("Support"), appFolder: final.deletingLastPathComponent())
        let temp = scratch.temp.appendingPathComponent("\(UUID().uuidString)/\(final.lastPathComponent)")
        try fm.createDirectory(at: temp.deletingLastPathComponent(), withIntermediateDirectories: true)
        let finished = expectation(description: "build finished")
        var result: BuildResult?
        let service = BuildService()
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/cp"), arguments: ["-R", made.path, temp.path],
                                            environment: [:], workingDirectory: root),
                      logURL: root.appendingPathComponent("build.log"), tempApp: temp, finalApp: final,
                      eventHandler: { _ in }, completion: { result = $0; finished.fulfill() })
        wait(for: [finished], timeout: 60)
        return try XCTUnwrap(result)
    }

    private func makeApp(at app: URL, version: String) throws {
        let binaries = app.appendingPathComponent("Contents/MacOS")
        try fm.createDirectory(at: binaries, withIntermediateDirectories: true)
        try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: binaries.appendingPathComponent("Game"))
        let info = ["CFBundleExecutable": "Game", "CFBundleIdentifier": "org.oort.fixture", "CFBundlePackageType": "APPL",
                    "CFBundleShortVersionString": version]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: app.appendingPathComponent("Contents/Info.plist"))
        try BuildOutputInstaller.signAdHoc(app)
    }

    private func disk(_ format: String) throws -> URL {
        let image = root.appendingPathComponent("disk.dmg"), mount = root.appendingPathComponent("disk")
        try fm.createDirectory(at: mount, withIntermediateDirectories: true)
        try hdiutil(["create", "-quiet", "-size", "40m", "-fs", format, "-volname", "OortBuild", image.path])
        try hdiutil(["attach", "-quiet", "-nobrowse", "-noautoopen", "-mountpoint", mount.path, image.path])
        addTeardownBlock { try? Self.hdiutil(["detach", "-quiet", "-force", mount.path]) } // ignored: fixture cleanup
        return mount
    }

    private func hdiutil(_ arguments: [String]) throws { try Self.hdiutil(arguments) }

    private static func hdiutil(_ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw XCTSkip("hdiutil \(arguments[0]) failed") }
    }
}
