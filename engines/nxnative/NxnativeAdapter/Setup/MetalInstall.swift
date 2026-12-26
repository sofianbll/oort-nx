import Foundation
import OortLibrary

/// The Metal card's install, judged by the compiler that answers: xcodebuild also says 0 when it installs nothing
/// this Xcode can use.
public enum MetalInstall {
    public struct Outcome: Equatable {
        public var result: CommandResult
        /// The compiler that answers now; nil when none does.
        public var metalVersion: String?
        /// What the card shows; nil with a failed `result`: the sentence `SetupCheck.installFailure` finds in its output.
        public var failure: SetupOverride?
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
        case .xcode, .opened: return installed(certified, asked)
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
            if let version = MetalVersion.parse(answer.stdout) { return installed(version, asked) }
        }
        let status = asked.map(\.status) ?? 0
        let output = CommandResult(status: status == 0 ? 1 : status, stdout: asked?.stdout ?? "",
                                   stderr: [asked?.stderr, problem?.message, answer.stderr].compactMap { $0 }
                                       .filter { !$0.isEmpty }.joined(separator: "\n"))
        return Outcome(result: output, metalVersion: MetalVersion.parse(answer.stdout), failure: problem.map { .failed(sentence($0)) })
    }

    private static func installed(_ version: String, _ asked: CommandResult?) -> Outcome {
        Outcome(result: CommandResult(status: 0, stdout: asked?.stdout ?? "", stderr: asked?.stderr ?? ""), metalVersion: version, failure: nil)
    }

    private static func sentence(_ problem: TestedMetal.Problem) -> String {
        switch problem {
        case .unknownVersion(let version):
            L10n.format("Apple offers no Metal %@ for this Xcode. Update Xcode, or allow untested builds.", [version])
        case .notDelivered, .changed, .noSpace, .unwritable, .refused, .silent, .otherVersion:
            problem.message
        }
    }
}
