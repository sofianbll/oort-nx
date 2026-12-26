import Foundation
import OortLibrary

public struct ToolStatus: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var ok: Bool
    public var detail: String
}

public struct EnvironmentStatus: Equatable {
    public var repoURL: URL
    public var pythonURL: URL?
    public var developerDir: URL?
    public var metalVersion: String?
    public var xcodeVersion: String?
    public var tools: [ToolStatus]
    public var issues: [String]
    public var canBuild: Bool { issues.isEmpty }
}

public enum MetalVersion {
    public static func parse(_ text: String) -> String? {
        guard let range = text.range(of: "version ") else { return nil }
        return text[range.upperBound...]
            .split(whereSeparator: { $0.isWhitespace })
            .first.map(String.init)
    }
}

public final class NXNativeEnvironment {
    public let repoURL: URL
    public let toolchain: EngineToolchain
    public let developerDir: URL?
    private let runner: CommandRunning

    public var pythonURL: URL { toolchain.python }

    public init(
        repoURL: URL = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("nxnative"),
        toolchain: EngineToolchain,
        developerDir: URL? = nil,
        runner: CommandRunning = SystemCommandRunner()
    ) {
        self.repoURL = repoURL
        self.toolchain = toolchain
        self.developerDir = developerDir
        self.runner = runner
    }

    private func run(_ executable: String, _ args: [String]) -> CommandResult {
        let env = toolchain.environment(base: ProcessInfo.processInfo.environment, developerDir: developerDir)
        return (try? runner.run(URL(fileURLWithPath: executable), args,
                                environment: env, currentDirectory: repoURL))
            ?? CommandResult(status: -1, stdout: "", stderr: "failed")
    }

    private static func pythonAtLeast312(_ version: String) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 2 else { return false }
        return parts[0] > 3 || (parts[0] == 3 && parts[1] >= 12)
    }

    public func inspect() -> EnvironmentStatus {
        var issues: [String] = []
        let fm = FileManager.default
        let script = repoURL.appendingPathComponent("scripts/build_ipa_from_nsp.py")
        let dm = repoURL.appendingPathComponent("dm")
        if !fm.fileExists(atPath: script.path) || !fm.fileExists(atPath: dm.path) {
            issues.append(L10n.format("nxnative engine not found in %@.", [repoURL.path]))
        }
        if !fm.fileExists(atPath: pythonURL.path) {
            issues.append(L10n.format("Python not found in %@.", [pythonURL.deletingLastPathComponent().path]))
        } else {
            let version = run(pythonURL.path, ["-c", "import sys; print(f'{sys.version_info[0]}.{sys.version_info[1]}')"])
                .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
            if !version.isEmpty, !Self.pythonAtLeast312(version) {
                issues.append(L10n.format("Python %@ is too old. nxnative needs 3.12 or later.", [version]))
            }
            // The engine README's packages: zbic reads system 22.0.0+ code, nsz converts NSZ / XCZ files.
            let probe = run(pythonURL.path, ["-c", "import lz4.block, capstone, fontTools, zbic, nsz\nimport sys\ntry:\n import compression.zstd\nexcept ImportError:\n import backports.zstd"])
            if probe.status != 0 {
                issues.append(L10n.text("Python lacks one of these modules: lz4, capstone, fontTools, zbic, nsz, zstd."))
            } else {
                // nxnative's rewriter needs Capstone 5.x; Capstone 6 renamed the ARM64 names it uses.
                let capstone = run(pythonURL.path, ["-c", "import capstone; print(capstone.cs_version()[0], capstone.__version__)"])
                    .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
                if let major = capstone.split(separator: " ").first, major != "5" {
                    let installed = capstone.split(separator: " ").dropFirst().joined()
                    issues.append(L10n.format("Capstone %@ is installed. nxnative needs version 5. Run pip install 'capstone>=5,<6'.", [installed]))
                }
            }
        }

        let xcode = run("/usr/bin/xcodebuild", ["-version"])
        let xcodeVersion = xcode.stdout.split(separator: "\n").first.map(String.init)
        if xcode.status != 0 { issues.append(L10n.text("Xcode is not available.")) }

        let metal = toolchain.closedMetal ?? MetalVersion.parse(run(toolchain.xcrun.path, TestedMetal.question).stdout)
        if metal == nil { issues.append(L10n.text("Metal compiler not found.")) }

        // Since nxnative 641636e2 the shader translator and nx_extract are committed native executables: no .NET.

        // A Mac build needs no xcodegen, and SPIRV-Cross is the engine's own in-repo build.
        var tools: [ToolStatus] = []
        // make builds the engine's Mac host (it comes with Xcode).
        for tool in ["zstd", "glslangValidator", "make"] {
            let result = run("/usr/bin/env", [tool, "--version"])
            let ok = result.status == 0
            tools.append(ToolStatus(id: tool, name: tool, ok: ok,
                                    detail: ok ? L10n.text("available") : L10n.text("not found")))
            if !ok { issues.append(L10n.format("%@ is missing.", [tool])) }
        }

        let developer = developerDir ?? URL(fileURLWithPath:
            run("/usr/bin/xcode-select", ["-p"]).stdout.trimmingCharacters(in: .whitespacesAndNewlines))

        return EnvironmentStatus(
            repoURL: repoURL, pythonURL: pythonURL, developerDir: developer,
            metalVersion: metal, xcodeVersion: xcodeVersion,
            tools: tools, issues: issues
        )
    }
}
