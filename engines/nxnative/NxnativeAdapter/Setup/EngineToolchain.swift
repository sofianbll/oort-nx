import Foundation
import OortLibrary

/// The Python and build tools a released Arcane carries in
/// `Contents/Resources/Runtime` (scripts/bundle_runtime.sh). Read-only: a broken
/// one is fixed by reinstalling the app, never with pip.
public struct BundledRuntime: Equatable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public var python: URL { root.appendingPathComponent("python/bin/python3") }
    public var binDirectory: URL { root.appendingPathComponent("bin") }
    public var versionsURL: URL { root.appendingPathComponent("versions.json") }

    /// What `bundle_runtime.sh` pinned, for Settings; nil when versions.json is missing.
    public func versionSummary() -> String? {
        guard let data = try? Data(contentsOf: versionsURL),
              let versions = try? JSONDecoder().decode([String: String].self, from: data) else { return nil }
        let order = [("python", "Python"), ("capstone", "capstone"), ("lz4", "lz4"),
                     ("fonttools", "fonttools"), ("zbic", "zbic"), ("nsz", "nsz"), ("zstd", "zstd"), ("glslang", "glslang")]
        return order.compactMap { key, name in versions[key].map { "\(name) \($0)" } }.joined(separator: " · ")
    }

    /// The running app's runtime; nil in a developer build without one.
    public static func locate(resourceURL: URL? = Bundle.main.resourceURL,
                              fileManager: FileManager = .default) -> BundledRuntime? {
        guard let resourceURL else { return nil }
        let runtime = BundledRuntime(root: resourceURL.appendingPathComponent("Runtime"))
        return fileManager.isExecutableFile(atPath: runtime.python.path) ? runtime : nil
    }
}

/// Which Python and which PATH every engine process runs with: the bundled
/// runtime when the app has one, else the engine checkout's own `.venv`.
public struct EngineToolchain: Equatable, Sendable {
    /// Where Xcode, .NET and (in a developer build) Homebrew tools live.
    public static let standardPath = "/opt/homebrew/bin:/usr/local/bin:/usr/local/share/dotnet:/usr/bin:/bin:/usr/sbin:/sbin"

    public let python: URL
    public let extraPath: [String]
    public let isBundled: Bool
    /// What `TestedMetal` found; nil before it looked, and then `xcrun` is Apple's.
    public private(set) var metal: TestedMetal.State? = nil

    public func with(metal: TestedMetal.State?) -> EngineToolchain {
        var copy = self
        copy.metal = metal
        return copy
    }

    /// The `xcrun` the engine finds in its PATH. Every Metal check asks this one, so what is checked is what builds.
    public var xcrun: URL {
        (metalRelay ?? URL(fileURLWithPath: "/usr/bin", isDirectory: true)).appendingPathComponent("xcrun")
    }

    private var metalRelay: URL? {
        if case .opened(let relay)? = metal { relay } else { nil }
    }

    /// The tested compiler while its image is closed: it cannot answer yet, and is opened and asked before a build.
    var closedMetal: String? {
        if case .closed(let version)? = metal { version } else { nil }
    }

    public static func resolve(runtime: BundledRuntime?, repo: URL) -> EngineToolchain {
        if let runtime {
            return EngineToolchain(python: runtime.python, extraPath: [runtime.binDirectory.path], isBundled: true)
        }
        return EngineToolchain(python: repo.appendingPathComponent(".venv/bin/python"), extraPath: [], isBundled: false)
    }

    public func environment(base: [String: String], developerDir: URL?) -> [String: String] {
        var env = base
        // Microsoft's dotnet-install script puts .NET in ~/.dotnet, which the engine also searches (its TOOL_PATHS).
        let home = (base["HOME"] ?? NSHomeDirectory()) + "/.dotnet"
        let path = ([metalRelay?.path].compactMap { $0 } + extraPath + [Self.standardPath, home]).joined(separator: ":")
        env["PATH"] = path + (base["PATH"].map { ":" + $0 } ?? "")
        if isBundled {
            // The app bundle is read-only and must not pick up the player's own packages.
            env["PYTHONNOUSERSITE"] = "1"
            env["PYTHONDONTWRITEBYTECODE"] = "1"
        }
        if let developerDir { env["DEVELOPER_DIR"] = developerDir.path }
        return env
    }
}
