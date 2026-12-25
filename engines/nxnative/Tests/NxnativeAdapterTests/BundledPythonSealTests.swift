import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// Starts a real Python through every call the adapter makes, on a synthetic bundle, and checks that no file appears
/// in it: a new file breaks the app's code signature. The updater's own call is held by `run_update_wait.py`.
final class BundledPythonSealTests: XCTestCase {
    /// Runs the bundled Python for real, and answers for Xcode, git and the other tools.
    private final class PythonOnlyRunner: CommandRunning, @unchecked Sendable { // allowed: the test calls it from one thread
        let python: URL
        private(set) var starts: [[String]] = []
        init(python: URL) { self.python = python }

        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult {
            guard executable.path == python.path else { return CommandResult(status: 0, stdout: "", stderr: "") }
            starts.append(arguments)
            let result = try SystemCommandRunner().run(executable, arguments, environment: environment,
                                                       currentDirectory: currentDirectory)
            XCTAssertEqual(result.status, 0, "\(arguments.prefix(3)): \(result.stderr)")
            return result
        }
    }

    private var root: URL!
    private var runtime: BundledRuntime!
    private var engine: URL!

    override func setUpWithError() throws {
        // Apple's own /usr/bin/python3 keeps its bytecode in the user's caches, or writes none: it would prove nothing.
        guard let host = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"].map(URL.init(fileURLWithPath:))
            .first(where: { FileManager.default.isExecutableFile(atPath: $0.path) }) else {
            if ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" { XCTFail("no standard Python on this runner") }
            throw XCTSkip("needs a standard Python in /opt/homebrew or /usr/local")
        }
        root = FileManager.default.temporaryDirectory.appendingPathComponent("BundledPythonSeal-\(UUID().uuidString)")
        let resources = root.appendingPathComponent("Oort NX.app/Contents/Resources")
        engine = root.appendingPathComponent("engine")
        let made = try SystemCommandRunner().run(host, ["-m", "venv", "--without-pip",
                                                        resources.appendingPathComponent("Runtime/python").path],
                                                 environment: nil, currentDirectory: nil)
        XCTAssertEqual(made.status, 0, made.stderr)
        runtime = try XCTUnwrap(BundledRuntime.locate(resourceURL: resources))

        let libraries = resources.appendingPathComponent("Runtime/python/lib")
        let version = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: libraries.path).first)
        let packages = libraries.appendingPathComponent("\(version)/site-packages")
        try write("", to: packages.appendingPathComponent("unprotected.py"))
        try write("", to: packages.appendingPathComponent("lz4/__init__.py"))
        try write("", to: packages.appendingPathComponent("lz4/block.py"))
        try write("__version__ = '5.0.9'\ndef cs_version(): return (5, 0, 1280)\n",
                  to: packages.appendingPathComponent("capstone/__init__.py"))
        for name in ["fontTools", "zbic", "nsz"] { try write("", to: packages.appendingPathComponent("\(name)/__init__.py")) }
        // A Python before 3.14 has no compression.zstd: the check then takes this one.
        try write("", to: packages.appendingPathComponent("backports/zstd/__init__.py"))
        try FileManager.default.createDirectory(at: engine.appendingPathComponent("dm"), withIntermediateDirectories: true)
        try write("""
        import lz4.block, sys
        if '--fixture-child' not in sys.argv:
            import subprocess   # the engine starts its tools with the same Python and environment
            subprocess.run([sys.executable, __file__, '--fixture-child'], check=True)
        def is_merged(path): return False
        """, to: engine.appendingPathComponent("scripts/build_ipa_from_nsp.py"))
        try write("""
        import lz4.block
        T_NACP = 'nacp'
        class Error(Exception): pass
        class Package:
            root = None
            def meta(self): return {}
        class Nup:
            application = None
            def __init__(self, path): pass
            def __enter__(self): return self
            def __exit__(self, *_): pass
            def tree_bytes(self, root): return 1
        def scan(n, program=None): return 0x0100000000010000, Package(), {}, {}
        """, to: engine.appendingPathComponent("scripts/pack_nup.py"))
    }

    override func tearDownWithError() throws {
        if let root, FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    private func bundleFiles() throws -> Set<String> {
        Set(try FileManager.default.subpathsOfDirectory(atPath: runtime.root.path))
    }

    func testNoStartOfTheBundledPythonWritesIntoTheApp() throws {
        let toolchain = EngineToolchain.resolve(runtime: runtime, repo: engine)
        let runner = PythonOnlyRunner(python: runtime.python)
        let keys = root.appendingPathComponent("prod.keys")
        let developer = root.appendingPathComponent("Developer")
        let untouched = try bundleFiles()
        _ = try runner.run(runtime.python, ["-I", "-c", "import unprotected"], environment: [:], currentDirectory: nil)
        let before = try bundleFiles()
        XCTAssertNotEqual(before, untouched, "this Python writes no bytecode at all: the checks below would prove nothing")

        func check(_ call: String, _ body: () throws -> Void) throws {
            let started = runner.starts.count
            try body()
            XCTAssertGreaterThan(runner.starts.count, started, "\(call) did not start Python")
            XCTAssertEqual(try bundleFiles().subtracting(before), [], call)
        }

        try check("SetupProbe") {
            _ = SetupProbe(runner: runner, toolchain: toolchain, developerDir: nil, engineFolder: engine,
                           pinnedCommit: "pin", certifiedMetal: "1.0", allowUntested: false,
                           keysDirectory: root, libraryFolder: nil).facts()
        }
        try check("NXNativeEnvironment") {
            _ = NXNativeEnvironment(repoURL: engine, toolchain: toolchain, developerDir: developer, runner: runner).inspect()
        }
        try check("CompatibilityChecker") {
            _ = MacNXNative(place: Place(UUID()), checkout: engine.path, prescribed: "pin", expected: "pin", keys: root,
                            developerDir: nil, runner: runner).compatibility(toolchain: toolchain)
        }
        try check("EnginePackageReader") {
            _ = try EnginePackageReader(repo: engine, toolchain: toolchain, keys: keys, developerDir: developer, runner: runner)
                .contents(of: [(url: root.appendingPathComponent("game.nsp"), alreadyIdentified: true)])
        }
        try check("NUPSourceCatalog") {
            let catalog = NUPSourceCatalog(repo: engine, toolchain: toolchain, developerDir: developer, runner: runner)
            _ = try? catalog.scan(nup: root.appendingPathComponent("game.nup"), program: nil) // ignored: the synthetic game has no profile
        }
        try check("BuildCommandBuilder") {
            let build = BuildCommandBuilder.make(repo: engine, toolchain: toolchain, workspace: root, keys: nil,
                                                 output: root.appendingPathComponent("Game.app"), developerDir: developer)
            _ = try runner.run(build.executable, build.arguments, environment: build.environment,
                               currentDirectory: build.workingDirectory)
        }
    }
}
