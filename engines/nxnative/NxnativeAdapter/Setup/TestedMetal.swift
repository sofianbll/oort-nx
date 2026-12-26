import Foundation
import OortLibrary
import Synchronization

/// The tested Metal compiler, whatever Xcode is on this Mac: the one place that decides which compiler builds use.
/// This Xcode's own when it is the tested one; else Apple's image of the tested one, which Oort NX opens by itself
/// because the `xcrun` of another Xcode refuses it. It never downloads (`MetalInstall` does) and never settles for
/// another compiler.
public final class TestedMetal: Sendable {
    public enum State: Equatable, Sendable {
        /// `/usr/bin/xcrun metal` is the tested compiler: nothing to open.
        case xcode
        /// Oort NX opened the tested compiler. `relay` is the folder of the `xcrun` that serves it.
        case opened(relay: URL)
        /// Apple's image is on this Mac and not open, as after every restart: not a fault, Oort NX opens it when needed.
        case closed(version: String)
        /// Not on this Mac: Apple has to be asked for it.
        case absent
        case unavailable(Problem)
    }

    public enum Problem: Equatable, Sendable {
        /// The engine asks for a compiler `ToolchainRequirements` has no asset for.
        case unknownVersion(String)
        /// Apple said the download went well and the compiler is not where macOS keeps it.
        case notDelivered
        /// The compiler's folder is there without its image: Apple changed how it stores it.
        case changed
        case noSpace
        /// Oort NX could not prepare its own folder.
        case unwritable(folder: String, reason: String)
        /// macOS did not open the image.
        case refused(String)
        /// macOS had not opened the image when its time ran out.
        case late
        /// Opened, and it does not run.
        case silent
        /// Opened, and it is not the version its asset promised.
        case otherVersion(String)

        /// What the player reads: the cause, then what to do.
        public var sentence: String {
            switch self {
            case .unknownVersion(let version):
                L10n.format("This engine needs Metal %@, which this version of Oort NX does not know. Look for an Oort NX update.", [version])
            case .notDelivered:
                L10n.text("Apple did not deliver the tested Metal compiler. Try again later. If it still fails, look for an Oort NX update.")
            case .changed:
                L10n.text("The Metal compiler is on this Mac, but Oort NX can no longer open it. Look for an Oort NX update.")
            case .noSpace:
                L10n.text("This Mac is out of free space. Free some space, then try again.")
            case .unwritable(let folder, _):
                L10n.format("Oort NX cannot write to %@. Check that this folder is yours and not locked, then try again.", [folder])
            case .refused:
                L10n.text("macOS did not open the Metal compiler. Restart your Mac, then try again.")
            case .late:
                L10n.text("macOS took too long to open the Metal compiler. Try again. If it still fails, restart your Mac.")
            case .silent:
                L10n.text("The Metal compiler does not answer. Restart your Mac, then try again.")
            case .otherVersion(let version):
                L10n.format("Apple delivered Metal %@ instead of the tested version. Look for an Oort NX update.", [version])
            }
        }

        /// What macOS said, for the log; nil when the sentence says it all.
        var reason: String? {
            switch self {
            case .unwritable(_, let reason), .refused(let reason): reason.isEmpty ? nil : reason
            case .unknownVersion, .notDelivered, .changed, .noSpace, .late, .silent, .otherVersion: nil
            }
        }
    }

    public enum Opening: Sendable {
        /// Only looks: at launch, and for a check nobody asked for.
        case never
        /// Opens it, unless that already failed: the Setup check looks again every few seconds.
        case unlessFailed
        case always
    }

    private struct Look {
        var certified: String
        var state: State
        var openingFailed = false
    }

    private struct AssetInfo: Decodable {
        struct Properties: Decodable {
            var build: String
            enum CodingKeys: String, CodingKey { case build = "Build" }
        }
        var properties: Properties
        enum CodingKeys: String, CodingKey { case properties = "MobileAssetProperties" }
    }

    private enum Asset { case missing, changed, image(URL) }

    /// For `xcrun`: which Metal answers, asked as the engine calls it. `xcrun` has a cache entry per SDK, so without
    /// `-sdk macosx` this could say one thing and the engine find another.
    static let question = ["-sdk", "macosx", "metal", "--version"]
    /// `xcrun` keeps "missing Metal Toolchain" in its cache after Metal arrives. `--no-cache` asks again and corrects that
    /// one entry, for the checks that follow and for the engine; `--kill-cache` would empty the cache of every tool.
    public static let freshQuestion = ["--no-cache"] + question

    public static let shared = TestedMetal(folder: AppData.cacheRoot.appendingPathComponent("Metal", isDirectory: true))

    /// The relay's words when the compiler closed during a build; `PortingFailureReason` finds them in the log.
    static let lostCompiler = "tested Metal compiler is not open"
    /// A command stopped by its limit; no real exit status is negative.
    private static let lateStatus: Int32 = -2

    private let folder: URL
    private let assets: URL
    private let requirements: ToolchainRequirements
    private let runner: any CommandRunning & Sendable
    private let quitRunner: any CommandRunning & Sendable
    private let last = Mutex<Look?>(nil)
    /// Held for a whole `prepare`: two checks at once open the image once.
    private let preparing = Mutex(())

    /// Every command has a limit, or an `hdiutil` that never answers would hold the Metal checks and the builds for good.
    /// An opening takes 3 to 5 s, so 60 s is a Mac in trouble. A limited command stops with Oort NX: not the one at quit.
    package init(folder: URL,
                 assets: URL = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_MetalToolchain"),
                 requirements: ToolchainRequirements = .current,
                 runner: any CommandRunning & Sendable = SystemCommandRunner.limited(seconds: 60),
                 quitRunner: any CommandRunning & Sendable = SystemCommandRunner()) {
        self.folder = folder
        self.assets = assets
        self.requirements = requirements
        self.runner = runner
        self.quitRunner = quitRunner
    }

    /// Always the same place, so an image that stayed open is found again; never macOS's own, whose name is random.
    private var mount: URL { folder.appendingPathComponent("mount", isDirectory: true) }
    private var compiler: URL { mount.appendingPathComponent("Metal.xctoolchain/usr/bin/metal") }
    private var relay: URL { folder.appendingPathComponent("bin", isDirectory: true) }
    private var clone: URL { folder.appendingPathComponent("image.dmg") }
    private var isOpen: Bool { FileManager.default.isExecutableFile(atPath: compiler.path) }

    /// What the last `prepare` found for this compiler; nil before the first. Runs no command, so the main thread may ask.
    public func state(for certified: String) -> State? {
        guard let look = last.withLock({ $0 }), look.certified == certified else { return nil }
        if case .opened = look.state, !isOpen { return .closed(version: certified) }
        return look.state
    }

    /// Finds the tested compiler and, when `opening` says so, opens it. Takes seconds: never on the main thread.
    public func prepare(certified: String, developerDir: URL?, opening: Opening) -> State {
        preparing.withLock { _ in
            let look = look(for: certified, developerDir: developerDir, opening: opening)
            last.withLock { $0 = look }
            return look.state
        }
    }

    /// When Oort NX quits, after the build stopped. Nobody waits for it, and a refusal is harmless: the next opening
    /// finds the image where it is.
    public func closeAtQuit() {
        guard isOpen else { return }
        _ = try? quitRunner.run(URL(fileURLWithPath: "/bin/sh"), // ignored: an image that stays open is found again
                                ["-c", "/usr/bin/hdiutil detach \"$1\" >/dev/null 2>&1 &", "sh", mount.path],
                                environment: nil, currentDirectory: nil)
    }

    private func look(for certified: String, developerDir: URL?, opening: Opening) -> Look {
        let before = last.withLock { $0?.certified == certified ? $0 : nil }
        if isOpen {
            if let before, case .opened = before.state { return before }
            // Open since an earlier run, or for another engine.
            if version(compiler.path, ["--version"]) == certified {
                removeClone()
                do { try writeRelay() } catch { return Look(certified: certified, state: .unavailable(problem(error))) }
                return Look(certified: certified, state: .opened(relay: relay))
            }
            close()
        }
        // The cache may only confirm what a fresh answer said: the fresh one takes 0.7 s, and the Setup check asks every 4 s.
        if before?.state == .xcode, opening != .always, version("/usr/bin/xcrun", Self.question, developerDir: developerDir) == certified {
            return Look(certified: certified, state: .xcode)
        }
        if version("/usr/bin/xcrun", Self.freshQuestion, developerDir: developerDir) == certified {
            return Look(certified: certified, state: .xcode)
        }
        guard let build = requirements.metalAssets[certified] else {
            return Look(certified: certified, state: .unavailable(.unknownVersion(certified)))
        }
        switch asset(build) {
        case .missing: return Look(certified: certified, state: .absent)
        case .changed: return Look(certified: certified, state: .unavailable(.changed))
        case .image(let image):
            switch opening {
            case .never, .unlessFailed:
                if let before, before.openingFailed { return before }
                if case .never = opening { return Look(certified: certified, state: .closed(version: certified)) }
            case .always: break
            }
            if let problem = open(image, certified: certified) {
                return Look(certified: certified, state: .unavailable(problem), openingFailed: true)
            }
            return Look(certified: certified, state: .opened(relay: relay))
        }
    }

    private func asset(_ build: String) -> Asset {
        let folders: [URL]
        do {
            folders = try FileManager.default.contentsOfDirectory(at: assets, includingPropertiesForKeys: nil)
        } catch CocoaError.fileReadNoSuchFile {
            return .missing
        } catch {
            return .changed
        }
        var found = false
        for folder in folders where folder.pathExtension == "asset" {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("Info.plist")), // ignored: an asset that says nothing is not this one
                  let info = try? PropertyListDecoder().decode(AssetInfo.self, from: data), // ignored: same
                  info.properties.build == build else { continue }
            found = true
            let restore = folder.appendingPathComponent("AssetData/Restore")
            // ignored: a folder that cannot be read has no image, which `changed` says
            let images = try? FileManager.default.contentsOfDirectory(at: restore, includingPropertiesForKeys: nil)
            if let image = images?.first(where: { $0.pathExtension == "dmg" }) { return .image(image) }
        }
        return found ? .changed : .missing
    }

    /// Opens a clone: macOS opens an image once, so Oort NX and Oort NX Dev would refuse each other Apple's own.
    /// Read-only, out of the Finder, and checked by macOS (no `-noverify`): the compiler runs from the user's folder.
    private func open(_ image: URL, certified: String) -> Problem? {
        defer { removeClone() }
        do {
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            removeClone()
            // On another volume than Apple's, a clone is not possible: a copy.
            if clonefile(image.path, clone.path, 0) != 0 { try FileManager.default.copyItem(at: image, to: clone) }
            try writeRelay()
        } catch {
            return problem(error)
        }
        let attached = run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", mount.path, clone.path])
        guard attached.status != Self.lateStatus else { return .late }
        guard attached.status == 0 else {
            return .refused(attached.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let answer = version(compiler.path, ["--version"])
        guard answer != certified else { return nil }
        close()
        return answer.map { .otherVersion($0) } ?? .silent
    }

    /// A refusal ("Resource busy") is not an error: whatever comes next looks at what is open.
    private func close() {
        _ = run("/usr/bin/hdiutil", ["detach", mount.path])
    }

    private func removeClone() {
        try? FileManager.default.removeItem(at: clone) // ignored: usually there is none; one that stays takes no space
    }

    private func problem(_ error: any Error) -> Problem {
        (error as? CocoaError)?.code == .fileWriteOutOfSpace ? .noSpace
            : .unwritable(folder: (folder.path as NSString).abbreviatingWithTildeInPath, reason: error.localizedDescription)
    }

    private func version(_ executable: String, _ arguments: [String], developerDir: URL? = nil) -> String? {
        MetalVersion.parse(run(executable, arguments, developerDir: developerDir).stdout)
    }

    private func run(_ executable: String, _ arguments: [String], developerDir: URL? = nil) -> CommandResult {
        var environment = ProcessInfo.processInfo.environment
        if let developerDir { environment["DEVELOPER_DIR"] = developerDir.path }
        do {
            return try runner.run(URL(fileURLWithPath: executable), arguments, environment: environment, currentDirectory: nil)
        } catch is CommandDeadline {
            return CommandResult(status: Self.lateStatus, stdout: "", stderr: "")
        } catch {
            return CommandResult(status: -1, stdout: "", stderr: error.localizedDescription)
        }
    }

    private func writeRelay() throws {
        let script = relay.appendingPathComponent("xcrun")
        let files = FileManager.default
        guard files.contents(atPath: script.path) != Data(Self.relayScript.utf8) || !files.isExecutableFile(atPath: script.path) else { return }
        try files.createDirectory(at: relay, withIntermediateDirectories: true)
        try Data(Self.relayScript.utf8).write(to: script, options: .atomic)
        try files.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    /// The engine finds this `xcrun` first in its PATH. 69, not xcrun's 72: `PortingFailureReason` reads 72 as Python.
    static let relayScript = """
    #!/bin/sh
    # Oort NX: xcrun for the engine. The Metal tools come from the tested compiler Oort NX opened; the rest is Apple's xcrun.
    tools=$(dirname "$0")/../mount/Metal.xctoolchain/usr/bin
    find= sdk= skip= tool=
    for a in "$@"; do
      case "$skip" in sdk) sdk=$a; skip=; continue;; other) skip=; continue;; esac
      case "$a" in
        -sdk|--sdk) skip=sdk;;
        -toolchain|--toolchain) skip=other;;
        -f|-find|--find) find=1;;
        -*) ;;
        *) tool=$a; break;;
      esac
    done
    case "$tool" in metal|metallib|metal-*|air-*) ;; *) exec /usr/bin/xcrun "$@";; esac
    # Never another compiler in silence: a build that lost this one must stop.
    [ -x "$tools/$tool" ] || { echo "xcrun: Oort NX's \(lostCompiler) ($tool)" >&2; exit 69; }
    tools=$(cd "$tools" && pwd)
    [ -n "$find" ] && { echo "$tools/$tool"; exit 0; }
    while [ "$1" != "$tool" ]; do shift; done
    shift
    if [ -n "$sdk" ] || [ -z "$SDKROOT" ]; then
      SDKROOT=$(/usr/bin/xcrun -sdk "${sdk:-macosx}" --show-sdk-path) || exit $?
      export SDKROOT
    fi
    exec "$tools/$tool" "$@"

    """
}
