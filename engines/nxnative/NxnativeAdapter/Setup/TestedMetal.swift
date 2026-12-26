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
        /// Opened, and Apple's `xcrun`, which the relay asks for the SDK, does not answer: Xcode is not ready.
        case xcode(String)
        /// What is where Oort NX opens the image is not the compiler Apple signed. This check did not run it.
        case notApples

        /// Trying again would find the same: only another version of Oort NX changes it.
        var needsNewerOort: Bool {
            switch self {
            case .unknownVersion, .changed, .otherVersion: true
            case .notDelivered, .noSpace, .unwritable, .refused, .late, .silent, .xcode, .notApples: false
            }
        }

        /// What the player reads under "Couldn't open": the cause, which those words do not say, then what to do.
        public var sentence: String {
            switch self {
            case .unknownVersion(let version):
                L10n.format("This engine needs Metal %@, which this version of Oort NX does not know. Look for an Oort NX update.", [version])
            case .notDelivered:
                L10n.text("Apple did not deliver the tested version. Try again later, or look for an Oort NX update.")
            case .changed:
                L10n.text("Apple now stores this compiler another way. Look for an Oort NX update.")
            case .noSpace:
                L10n.text("This Mac is out of free space. Free some space, then try again.")
            case .unwritable(let folder, _):
                L10n.format("Oort NX cannot write to %@. Check that this folder is yours and not locked, then try again.", [folder])
            case .refused:
                L10n.text("macOS refused this compiler. Restart your Mac, then try again.")
            case .late:
                L10n.text("macOS took too long. Try again. If it still fails, restart your Mac.")
            case .silent:
                L10n.text("The Metal compiler does not answer. Restart your Mac, then try again.")
            case .otherVersion(let version):
                L10n.format("Apple delivered Metal %@ instead of the tested version. Look for an Oort NX update.", [version])
            case .xcode:
                L10n.text("Xcode does not answer. Open it once, then try again.")
            case .notApples:
                L10n.text("This compiler is not the one Apple signed. Oort NX did not run it. Try again to replace it.")
            }
        }

        /// What macOS said, for the log; nil when the sentence says it all.
        var reason: String? {
            switch self {
            case .unwritable(_, let reason), .refused(let reason), .xcode(let reason): reason.isEmpty ? nil : reason
            case .unknownVersion, .notDelivered, .changed, .noSpace, .late, .silent, .otherVersion, .notApples: nil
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

    /// What macOS has mounted at a folder.
    package struct Volume: Equatable, Sendable {
        package var device: String
        package var isReadOnly: Bool

        package init(device: String, isReadOnly: Bool) {
            self.device = device
            self.isReadOnly = isReadOnly
        }

        /// nil when nothing is mounted at exactly this folder, whatever the folder holds. Runs no command.
        package init?(mountedAt folder: URL) {
            var info = statfs()
            guard let parent = TestedMetal.realPath(folder.deletingLastPathComponent()), statfs(folder.path, &info) == 0 else { return nil }
            func text<T>(_ field: T) -> String { withUnsafeBytes(of: field) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
            guard text(info.f_mntonname) == parent + "/" + folder.lastPathComponent else { return nil }
            self.init(device: text(info.f_mntfromname), isReadOnly: info.f_flags & UInt32(MNT_RDONLY) != 0)
        }
    }

    private struct Look {
        var certified: String
        var state: State
        var openingFailed = false
        /// The volume that was checked, when one is open.
        var volume: Volume? = nil
    }

    /// `hdiutil info -plist`: the images that are open, and the volumes of each.
    private struct OpenImages: Decodable {
        struct Image: Decodable {
            struct Entity: Decodable {
                var device: String?
                enum CodingKeys: String, CodingKey { case device = "dev-entry" }
            }
            var path: String?
            var entities: [Entity]?
            enum CodingKeys: String, CodingKey { case path = "image-path", entities = "system-entities" }
        }
        var images: [Image]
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
    private let volume: @Sendable (URL) -> Volume?
    private let last = Mutex<Look?>(nil)
    /// The volume this run of Oort NX opened from Apple's signed image: no other one is served.
    private let opened = Mutex<Volume?>(nil)
    /// Held for a whole `prepare`: two checks at once open the image once.
    private let preparing = Mutex(())

    /// Every command has a limit, or an `hdiutil` that never answers would hold the Metal checks and the builds for good.
    /// An opening takes 3 to 5 s, so 60 s is a Mac in trouble. A limited command stops with Oort NX: not the one at quit.
    package init(folder: URL,
                 assets: URL = URL(fileURLWithPath: "/System/Library/AssetsV2/com_apple_MobileAsset_MetalToolchain"),
                 requirements: ToolchainRequirements = .current,
                 runner: any CommandRunning & Sendable = SystemCommandRunner.limited(seconds: 60),
                 quitRunner: any CommandRunning & Sendable = SystemCommandRunner(),
                 volume: @escaping @Sendable (URL) -> Volume? = { Volume(mountedAt: $0) }) {
        self.folder = folder
        self.assets = assets
        self.requirements = requirements
        self.runner = runner
        self.quitRunner = quitRunner
        self.volume = volume
    }

    /// Always the same place, so an image that stayed open is found again; never macOS's own, whose name is random.
    private var mount: URL { folder.appendingPathComponent("mount", isDirectory: true) }
    private var compiler: URL { mount.appendingPathComponent("Metal.xctoolchain/usr/bin/metal") }
    private var relay: URL { folder.appendingPathComponent("bin", isDirectory: true) }
    private var script: URL { relay.appendingPathComponent("xcrun") }
    private var clone: URL { folder.appendingPathComponent("image.dmg") }

    /// What the last `prepare` found for this compiler; nil before the first. Runs no command, so the main thread may ask.
    /// Another volume there, or anything changed in the relay's folder, is not what was checked: `closed`, so a build waits
    /// for the next `prepare`. An image swapped under the same disk number, which macOS gives again, is not seen here.
    public func state(for certified: String) -> State? {
        guard let look = last.withLock({ $0 }), look.certified == certified else { return nil }
        if case .opened = look.state, volume(mount) != look.volume || !isRelayIntact { return .closed(version: certified) }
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
        guard volume(mount) != nil else { return }
        _ = try? quitRunner.run(URL(fileURLWithPath: "/bin/sh"), // ignored: an image that stays open is found again
                                ["-c", "/usr/bin/hdiutil detach \"$1\" >/dev/null 2>&1 &", "sh", mount.path],
                                environment: nil, currentDirectory: nil)
    }

    private func look(for certified: String, developerDir: URL?, opening: Opening) -> Look {
        let before = last.withLock { $0?.certified == certified ? $0 : nil }
        // A compiler that is there and is not Apple's: refused without running it.
        var isForeign = false
        if let open = volume(mount) {
            if !isApples(open) {
                isForeign = true
            } else if opened.withLock({ $0 }) == open {
                guard let problem = judge(certified, developerDir) else {
                    return Look(certified: certified, state: .opened(relay: relay), volume: open)
                }
                switch problem {
                // The right compiler: opening it again would change nothing.
                case .xcode, .unwritable, .noSpace: return Look(certified: certified, state: .unavailable(problem), volume: open)
                default: close() // Another engine's, or one that no longer answers.
                }
            }
            // Else an image an earlier run left open, or one prepared to look like it: nothing here tells them apart, so it
            // counts as closed, and `open` replaces it with Apple's.
        } else {
            isForeign = FileManager.default.isExecutableFile(atPath: compiler.path)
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
            if opening != .always {
                // The player is told, and Try again replaces it.
                if isForeign { return Look(certified: certified, state: .unavailable(.notApples), openingFailed: true) }
                if let before, before.openingFailed { return before }
                if opening == .never { return Look(certified: certified, state: .closed(version: certified)) }
            }
            let problem = open(image, certified: certified, developerDir: developerDir)
            return Look(certified: certified, state: problem.map { .unavailable($0) } ?? .opened(relay: relay), openingFailed: problem != nil,
                        volume: volume(mount))
        }
    }

    /// Whether this looks like the image Oort NX opens here: asked before anything in it runs. macOS answers, without the
    /// network: which image this volume comes from, and who signed the two tools the engine calls. 0.03 s. It finds a
    /// damaged, moved or replaced compiler, not a program made to pass: these tools start others, and the image is known by
    /// its path. `open` checks the whole image, and `opened` remembers which one that was.
    private func isApples(_ open: Volume) -> Bool {
        guard open.isReadOnly else { return false }
        let list = Data(run("/usr/bin/hdiutil", ["info", "-plist"]).stdout.utf8)
        // ignored: a list that cannot be read vouches for nothing
        guard let images = (try? PropertyListDecoder().decode(OpenImages.self, from: list))?.images else { return false }
        let ours = [clone.path, (Self.realPath(folder) ?? folder.path) + "/" + clone.lastPathComponent]
        return images.contains { ours.contains($0.path ?? "") && ($0.entities ?? []).contains { $0.device == open.device } }
            && isSigned([compiler, compiler.deletingLastPathComponent().appendingPathComponent("metallib")])
    }

    /// Signed by Apple as its own software, and unchanged since; a developer's signature is not enough.
    private func isSigned(_ files: [URL]) -> Bool {
        run("/usr/bin/codesign", ["--verify", "-R=anchor apple"] + files.map(\.path)).status == 0
    }

    /// The one judge, for Install, the card and the check before a build: the relay, asked as the engine asks it.
    private func judge(_ certified: String, _ developerDir: URL?) -> Problem? {
        do { try writeRelay() } catch { return problem(error) }
        let served = run(script.path, Self.question, developerDir: developerDir)
        if MetalVersion.parse(served.stdout) == certified { return nil }
        // The relay needs the compiler and Apple's `xcrun`: the compiler alone says which one failed.
        guard let answer = version(compiler.path, ["--version"]) else { return .silent }
        return answer == certified ? .xcode(served.stderr.trimmingCharacters(in: .whitespacesAndNewlines)) : .otherVersion(answer)
    }

    private static func realPath(_ folder: URL) -> String? {
        try? folder.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath // ignored: a folder that is not there has none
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
    /// Read-only and out of the Finder. The clone is in the user's folder: Apple's signature is checked (0.9 s), then
    /// `hdiutil` checks its checksum (no `-noverify`).
    private func open(_ image: URL, certified: String, developerDir: URL?) -> Problem? {
        // Never over what is mounted: macOS allows it, and the image underneath then refused to close for minutes.
        if volume(mount) != nil {
            let closed = close()
            guard volume(mount) == nil else { return .refused(closed.stderr.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        defer { removeClone() }
        do {
            // Whatever was put in this folder would come back each time the image closes.
            if FileManager.default.fileExists(atPath: mount.path) { try FileManager.default.removeItem(at: mount) }
            try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
            removeClone()
            // On another volume than Apple's, a clone is not possible: a copy.
            if clonefile(image.path, clone.path, 0) != 0 { try FileManager.default.copyItem(at: image, to: clone) }
            try writeRelay()
        } catch {
            return problem(error)
        }
        guard isSigned([clone]) else { return .notApples }
        let attached = run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-mountpoint", mount.path, clone.path])
        guard attached.status != Self.lateStatus else { return .late }
        guard attached.status == 0 else {
            return .refused(attached.stderr.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        guard let open = volume(mount), isApples(open) else {
            close()
            return .notApples
        }
        opened.withLock { $0 = open }
        let problem = judge(certified, developerDir)
        switch problem {
        case nil, .xcode?: break // Stays open: it answers as soon as Xcode does.
        default: close()
        }
        return problem
    }

    /// A refusal ("Resource busy") is not an error: whatever comes next looks at what is open.
    @discardableResult
    private func close() -> CommandResult { run("/usr/bin/hdiutil", ["detach", mount.path]) }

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

    /// The relay, and nothing else: its folder comes first in the engine's PATH, so a `make` or a `clang` put there would
    /// run in place of the real one.
    private var isRelayIntact: Bool {
        // ignored: a folder that cannot be read is written again
        (try? FileManager.default.contentsOfDirectory(atPath: relay.path)) == [script.lastPathComponent]
            && FileManager.default.contents(atPath: script.path) == Data(Self.relayScript.utf8) && FileManager.default.isExecutableFile(atPath: script.path)
    }

    /// Before every use: this folder is a cache, which a cleaner empties while the image, read-only, stays. A whole new
    /// folder takes its place in one step, so a build that is running always finds an `xcrun` there, and a link put in its
    /// place goes without what it points to.
    private func writeRelay() throws {
        guard !isRelayIntact else { return }
        let fresh = folder.appendingPathComponent("bin.new", isDirectory: true)
        if FileManager.default.fileExists(atPath: fresh.path) { try FileManager.default.removeItem(at: fresh) }
        for place in [relay, fresh] { try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true) }
        let written = fresh.appendingPathComponent(script.lastPathComponent)
        try Data(Self.relayScript.utf8).write(to: written)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: written.path)
        try OortSystem.renameEntry(fresh, relay, mode: .swap)
        try? FileManager.default.removeItem(at: fresh) // ignored: the old folder is out of the PATH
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
