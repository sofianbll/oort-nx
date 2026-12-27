import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

/// Setup's Install button for real, on a Mac without Metal: Apple is asked, Oort NX opens what came, the engine's own
/// lock accepts it, and nothing stays open. Off unless asked for: OORT_METAL_INSTALL_PROOF=1.
/// Only a throwaway GitHub machine downloads. Anywhere else the request is refused in `download`, and Oort NX's own cache
/// is left alone, so a Mac that already has the image can rehearse the rest.
/// OORT_METAL_INSTALL_PROOF_ENGINE: a checkout of the pinned engine. OORT_METAL_INSTALL_PROOF_XCODE: the Developer folder of
/// the Xcode the compiler belongs to, whose `xcrun` can use it, and so can hide it behind its cache.
/// Each answer is one line, `RESULT key = value`, with OK or UNEXPECTED when it is known beforehand.
final class MetalInstallProof: XCTestCase {
    private let runner = SystemCommandRunner()
    private let requirements = ToolchainRequirements.current
    private var version: String { requirements.fallbackMetal }
    private var requests: [[String]] = []

    func testInstallOnAMacWithoutMetal() throws {
        let given = ProcessInfo.processInfo.environment
        guard given["OORT_METAL_INSTALL_PROOF"] == "1" else { throw XCTSkip("OORT_METAL_INSTALL_PROOF=1 runs it") }
        let hosted = given["GITHUB_ACTIONS"] == "true"
        // `swift test` starts through xcrun, which leaves its SDK here; Oort NX opened from the Finder has none.
        for name in ["SDKROOT", "TOOLCHAINS", "CPATH", "LIBRARY_PATH"] { unsetenv(name) }

        let root = FileManager.default.temporaryDirectory.appendingPathComponent("Metal install \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) } // ignored: a temporary folder
        let folder = (hosted ? AppData.cacheRoot : root.appendingPathComponent("Oort NX")).appendingPathComponent("Metal", isDirectory: true)
        let mount = folder.appendingPathComponent("mount")
        defer { closeWhatIsLeft(mount) }
        let selected = URL(fileURLWithPath: given["DEVELOPER_DIR"] ?? run("/usr/bin/xcode-select", ["-p"]).stdout.trimmingCharacters(in: .newlines))
        let owner = given["OORT_METAL_INSTALL_PROOF_XCODE"].map { URL(fileURLWithPath: $0) }
        let engine = given["OORT_METAL_INSTALL_PROOF_ENGINE"].map { URL(fileURLWithPath: $0) } ?? root

        // 1. No Metal.
        let first = TestedMetal(folder: folder)
        say("1 xcode", "\(selected.path), certified Metal \(version), folder \(folder.path)")
        let before = look(first, .never, selected)
        check("1 oort", "\(before)", before == .absent)
        say("1 card", card(first, selected, engine, root))
        // Asked now, so `xcrun` remembers "missing": what the player's Mac holds when Install is clicked.
        say("1 xcrun, selected Xcode", answer(apple(selected)))
        if let owner { say("1 xcrun, Xcode of this Metal", answer(apple(owner))) }

        // 2. Install, as the card does it.
        let installed = install(first, "2", selected, hosted: hosted)
        check("2 requests to Apple", "\(requests)", requests == [["-downloadComponent", "MetalToolchain", "-buildVersion", "27B47"]])
        check("2 install", outcome(installed), installed.result.status == 0 && installed.metalVersion == version && installed.failure == nil)

        // 6. Right after, with the caches as they are.
        say("6 xcrun, selected Xcode, its cache", answer(apple(selected)))
        let shown = card(first, selected, engine, root)
        check("6 card, selected Xcode", shown, shown == "ready")
        if let owner {
            say("6 xcrun, Xcode of this Metal, its cache", answer(apple(owner)))
            let other = look(TestedMetal(folder: root.appendingPathComponent("other")), .never, owner)
            check("6 oort, Xcode of this Metal", "\(other)", other == .xcode)
            let corrected = apple(owner)
            check("6 xcrun, Xcode of this Metal, its cache after oort", answer(corrected), MetalVersion.parse(corrected.stdout) == version)
        }

        // 3. What answers now.
        let after = look(first, .never, selected)
        check("3 oort", "\(after)", after == .opened(relay: folder.appendingPathComponent("bin", isDirectory: true)))
        let direct = run(mount.path + "/Metal.xctoolchain/usr/bin/metal", ["--version"])
        check("3 metal by its path", answer(direct), MetalVersion.parse(direct.stdout) == version)
        let clone = FileManager.default.fileExists(atPath: folder.appendingPathComponent("image.dmg").path)
        check("3 clone left", "\(clone)", !clone)

        // 4. As the engine works.
        let toolchain = EngineToolchain.resolve(runtime: nil, repo: engine).with(metal: after)
        try useAsTheEngine(toolchain, selected, engine, root)

        // 5. Oort NX quits and comes back: closed, then opened without Apple.
        first.closeAtQuit()
        check("5 after quitting", "\(waitUntilClosed(mount)) s", !isOpen(mount))
        let second = TestedMetal(folder: folder)
        let closed = look(second, .never, selected)
        check("5 oort", "\(closed)", closed == .closed(version: version))
        let waiting = card(second, selected, engine, root)
        check("5 card", waiting, waiting == "ready")
        let asked = requests.count
        let reopened = install(second, "5", selected, hosted: hosted)
        check("5 requests to Apple", "\(requests.count - asked)", requests.count == asked)
        check("5 install", outcome(reopened), reopened.result.status == 0 && reopened.metalVersion == version && reopened.failure == nil)

        // 7. Nothing stays open.
        second.closeAtQuit()
        check("7 after quitting", "\(waitUntilClosed(mount)) s", !isOpen(mount))
        let images = run("/usr/bin/hdiutil", ["info"]).stdout
        check("7 images of oort", images.contains(folder.path) ? "one is still open" : "none", !images.contains(folder.path))
    }

    /// The engine asks `xcrun` where the tools are, then runs them there (dmsh_build.py); its two locks run no game.
    private func useAsTheEngine(_ toolchain: EngineToolchain, _ xcode: URL, _ engine: URL, _ root: URL) throws {
        var environment = toolchain.environment(base: ProcessInfo.processInfo.environment, developerDir: xcode)
        environment["PYTHONDONTWRITEBYTECODE"] = "1"
        func xcrun(_ arguments: String...) -> CommandResult { run("/usr/bin/env", ["xcrun", "-sdk", "macosx"] + arguments, environment, in: root) }
        let asked = xcrun("metal", "--version")
        check("4 xcrun -sdk macosx metal --version", answer(asked), MetalVersion.parse(asked.stdout) == version)

        let source = "#include <metal_stdlib>\nusing namespace metal;\n"
            + "struct V { float4 p [[position]]; float2 uv; };\n"
            + "vertex V vs(uint i [[vertex_id]]) { V o; float2 q = float2((i<<1)&2, i&2); o.p = float4(q*2-1,0,1); o.uv = q; return o; }\n"
            + "fragment float4 fs(V v [[stage_in]], texture2d<float> t [[texture(0)]], sampler s [[sampler(0)]]) { return t.sample(s, v.uv) * 0.5f; }\n"
            + "kernel void k(device float *b [[buffer(0)]], uint i [[thread_position_in_grid]]) { b[i] = fma(b[i], 2.0f, 1.0f); }\n"
        try source.write(to: root.appendingPathComponent("k.metal"), atomically: true, encoding: .utf8)
        let options = ["-c", "-O1", "-mmacosx-version-min=26.6", "-fpreserve-invariance", "-fwrapv", "-fmetal-math-mode=relaxed", "k.metal", "-o"]
        func line(_ result: CommandResult) -> String { result.stdout.trimmingCharacters(in: .newlines) }
        let metal = line(xcrun("-f", "metal")), metallib = line(xcrun("-f", "metallib")), sdk = line(xcrun("--show-sdk-path"))
        say("4 tools", "\(metal), \(metallib), \(sdk)")
        let steps = [run("/usr/bin/env", ["xcrun", "-sdk", "macosx", "metal"] + options + ["relay.air"], environment, in: root),
                     xcrun("metallib", "relay.air", "-o", "relay.metallib"),
                     run(metal, ["-isysroot", sdk] + options + ["found.air"], environment, in: root),
                     run(metallib, ["found.air", "-o", "found.metallib"], environment, in: root)]
        for step in steps where step.status != 0 { say("4 shader error", step.stderr) }
        // ignored: a missing library is what the check says
        let libraries = ["relay", "found"].map { (try? Data(contentsOf: root.appendingPathComponent("\($0).metallib"))) ?? Data() }
        check("4 shader", "codes \(steps.map(\.status)), \(libraries.map(\.count)) bytes",
              steps.allSatisfy { $0.status == 0 } && libraries.allSatisfy { $0.starts(with: Data("MTLB".utf8)) })

        let lock = engine.appendingPathComponent("dm/gfx/tools/tool_lock.py")
        guard FileManager.default.fileExists(atPath: lock.path) else { return check("4 engine lock", "no engine given", false) }
        let gate = run("/usr/bin/env", ["python3", lock.deletingLastPathComponent().path + "/own_compilers.py", "--check-metal"], environment, in: root)
        check("4 engine lock, --check-metal", "code \(gate.status) \(gate.stdout.prefix(160))", gate.status == 0)
        // The gate also lets a Mac without Metal through. This one wants every tool of the chain, macOS and iOS Metal included.
        let strict = run("/usr/bin/env", ["python3", lock.path, "--check-tools"], environment, in: root)
        check("4 engine lock, every tool", "code \(strict.status) \(strict.stdout)", strict.status == 0)
        let without = EngineToolchain.resolve(runtime: nil, repo: engine).environment(base: ProcessInfo.processInfo.environment, developerDir: xcode)
            .merging(["PYTHONDONTWRITEBYTECODE": "1"]) { $1 }
        let refused = run("/usr/bin/env", ["python3", lock.path, "--check-tools"], without, in: root)
        check("4 engine lock without the relay", "code \(refused.status) \(refused.stdout)", refused.status != 0 && refused.stdout.contains("metal_macosx"))
    }

    // MARK: - What the card does

    private func install(_ metal: TestedMetal, _ stage: String, _ xcode: URL, hosted: Bool) -> MetalInstall.Outcome {
        let environment = EngineToolchain.resolve(runtime: nil, repo: xcode).with(metal: metal.state(for: version))
            .environment(base: ProcessInfo.processInfo.environment, developerDir: xcode)
        func stream(_ executable: String, _ arguments: [String]) -> CommandResult {
            do {
                return try runner.stream(URL(fileURLWithPath: executable), arguments, environment: environment, currentDirectory: nil) {
                    FileHandle.standardOutput.write(Data("  \($0)\n".utf8))
                }
            } catch { return CommandResult(status: -1, stdout: "", stderr: error.localizedDescription) }
        }
        return MetalInstall.run(certified: version, requirements: requirements, allowUntested: false, download: { arguments in
            requests.append(arguments)
            guard hosted else { return CommandResult(status: 1, stdout: "", stderr: "Only a GitHub machine downloads.") }
            let start = Date()
            let result = stream("/usr/bin/xcodebuild", arguments)
            check("\(stage) download", "code \(result.status) in \(seconds(since: start))", result.status == 0)
            return result
        }, prepare: { look(metal, .always, xcode, "\(stage) prepare") }, xcodeCompiler: { stream("/usr/bin/xcrun", TestedMetal.freshQuestion) })
    }

    private func look(_ metal: TestedMetal, _ opening: TestedMetal.Opening, _ xcode: URL, _ timed: String? = nil) -> TestedMetal.State {
        let start = Date()
        let state = metal.prepare(certified: version, developerDir: xcode, opening: opening)
        if let timed { say(timed, "\(state) in \(seconds(since: start))") }
        return state
    }

    private func card(_ metal: TestedMetal, _ xcode: URL, _ engine: URL, _ keys: URL) -> String {
        let facts = SetupProbe(runner: runner, toolchain: .resolve(runtime: nil, repo: engine), metal: metal, developerDir: xcode,
                               engineFolder: engine, pinnedCommit: "", certifiedMetal: version, allowUntested: false,
                               keysDirectory: keys, libraryFolder: nil).facts()
        return SetupCheck.items(from: facts).first { $0.id == .metal }.map(\.state.rawValue) ?? "no card"
    }

    // MARK: - This Mac

    /// Apple's own `xcrun`, with its cache, as the engine would ask it without Oort NX.
    private func apple(_ xcode: URL) -> CommandResult {
        run("/usr/bin/xcrun", TestedMetal.question, ProcessInfo.processInfo.environment.merging(["DEVELOPER_DIR": xcode.path]) { $1 })
    }

    private func isOpen(_ mount: URL) -> Bool { FileManager.default.fileExists(atPath: mount.appendingPathComponent("Metal.xctoolchain").path) }

    /// Oort NX does not wait for the closing; this does, 30 s at most.
    private func waitUntilClosed(_ mount: URL) -> Double {
        let start = Date()
        while isOpen(mount), Date().timeIntervalSince(start) < 30 { Thread.sleep(forTimeInterval: 0.1) }
        // The volume leaves its folder a moment before hdiutil forgets it.
        Thread.sleep(forTimeInterval: 1)
        return (Date().timeIntervalSince(start) * 10).rounded() / 10
    }

    /// A failed proof leaves no image behind either.
    private func closeWhatIsLeft(_ mount: URL) {
        if isOpen(mount) { say("cleanup", "hdiutil detach, code \(run("/usr/bin/hdiutil", ["detach", mount.path]).status)") }
    }

    private func run(_ executable: String, _ arguments: [String], _ environment: [String: String]? = nil, in directory: URL? = nil) -> CommandResult {
        do { return try runner.run(URL(fileURLWithPath: executable), arguments, environment: environment, currentDirectory: directory) }
        catch { return CommandResult(status: -1, stdout: "", stderr: error.localizedDescription) }
    }

    // MARK: - What it says

    private func answer(_ result: CommandResult) -> String {
        "code \(result.status) \(result.stdout.split(separator: "\n").first ?? result.stderr.split(separator: "\n").first ?? "no output")"
    }

    private func outcome(_ outcome: MetalInstall.Outcome) -> String {
        "code \(outcome.result.status), Metal \(outcome.metalVersion ?? "none"), \(outcome.failure.map { "\($0)" } ?? "no failure") \(outcome.result.status == 0 ? "" : outcome.result.stderr)"
    }

    private func seconds(since start: Date) -> String { String(format: "%.1f s", Date().timeIntervalSince(start)) }

    /// Written at once: a proof that is stopped keeps what it found.
    private func say(_ key: String, _ value: String) {
        let line = value.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " / ")
        FileHandle.standardOutput.write(Data("RESULT \(key) = \(line)\n".utf8))
    }

    private func check(_ key: String, _ value: String, _ expected: Bool) {
        say(key + (expected ? " [OK]" : " [UNEXPECTED]"), value)
        XCTAssertTrue(expected, "\(key): \(value)")
    }
}
