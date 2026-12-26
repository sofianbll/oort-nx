import Foundation
import OortLibrary

/// The Metal card's install, judged by the compiler that answers: xcodebuild also says 0 when it installs nothing
/// this Xcode can use.
public enum MetalInstall {
    public struct Outcome: Equatable {
        public var result: CommandResult
        /// The compiler that answers now; nil when none does.
        public var metalVersion: String?
        /// Where the tested compiler stands now: `.unavailable` is a card of its own, which says why.
        public var state: TestedMetal.State
        /// The download failed with this sentence; nil with a failed `result`: `SetupCheck.installFailure` finds it in the output.
        public var failure: String?
    }

    public static func downloading(_ certified: String) -> SetupOverride {
        .working(L10n.text("DOWNLOADING…"), detail: L10n.format("Asking Apple for Metal %@…", [certified]))
    }

    public static var opening: SetupOverride {
        .working(L10n.text("OPENING…"), detail: L10n.text("macOS checks the Metal compiler before opening it. This takes a few seconds."))
    }

    /// What the card says as soon as Install is pressed: only a compiler that is not on this Mac is downloaded.
    public static func firstStep(_ state: TestedMetal.State?, certified: String) -> SetupOverride {
        state == .absent ? downloading(certified) : opening
    }

    /// Opens the tested compiler when it is on this Mac; asks Apple for it, by its asset build, only when it is not.
    /// `download` runs /usr/bin/xcodebuild with these arguments; `prepare` is `TestedMetal.prepare`, which tries again;
    /// `xcodeCompiler` runs /usr/bin/xcrun with `TestedMetal.freshQuestion`, for who allows untested builds.
    public static func run(certified: String, requirements: ToolchainRequirements, allowUntested: Bool,
                           download: ([String]) -> CommandResult, prepare: () -> TestedMetal.State,
                           xcodeCompiler: () -> CommandResult) -> Outcome {
        var asked: CommandResult?
        var state = prepare()
        if state == .absent, let request = requirements.metalDownload(for: certified) {
            asked = download(request)
            state = prepare()
        }
        let problem: TestedMetal.Problem?
        switch state {
        case .xcode, .opened: return installed(certified, state, asked)
        case .unavailable(let reason): problem = reason
        // A failed download says why in its own output.
        case .absent, .closed: problem = asked?.status == 0 ? .notDelivered : nil
        }
        var answer = xcodeCompiler()
        if allowUntested {
            if MetalVersion.parse(answer.stdout) == nil {
                asked = download(ToolchainRequirements.anyMetalDownload)
                answer = xcodeCompiler()
            }
            if let version = MetalVersion.parse(answer.stdout) { return installed(version, state, asked) }
        }
        let status = asked.map(\.status) ?? 0
        let output = CommandResult(status: status == 0 ? 1 : status, stdout: asked?.stdout ?? "",
                                   stderr: [asked?.stderr, problem?.sentence, problem?.reason, answer.stderr].compactMap { $0 }
                                       .filter { !$0.isEmpty }.joined(separator: "\n"))
        return Outcome(result: output, metalVersion: MetalVersion.parse(answer.stdout), state: state, failure: problem?.sentence)
    }

    private static func installed(_ version: String, _ state: TestedMetal.State, _ asked: CommandResult?) -> Outcome {
        Outcome(result: CommandResult(status: 0, stdout: asked?.stdout ?? "", stderr: asked?.stderr ?? ""), metalVersion: version,
                state: state, failure: nil)
    }
}
