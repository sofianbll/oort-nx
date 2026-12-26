import Foundation
import OortLibrary

/// The Metal card's install, judged by the compiler that answers: xcodebuild also says 0 when it installs nothing
/// this Xcode can use, for example an asset already on the Mac that belongs to another Xcode.
public enum MetalInstall {
    public struct Outcome: Equatable {
        public var result: CommandResult
        /// The compiler that answers now; nil when none does.
        public var metalVersion: String?
        /// What the card shows; nil with a failed `result`: the sentence `SetupCheck.installFailure` finds in its output.
        public var failure: SetupOverride?
    }

    /// The certified compiler first, by Apple's asset build; if no compiler answers then, the one this Xcode uses.
    /// `download` runs /usr/bin/xcodebuild with these arguments; `compiler` runs `xcrun metal --version`.
    public static func run(certified: String, requirements: ToolchainRequirements, allowUntested: Bool,
                           download: ([String]) -> CommandResult, compiler: () -> CommandResult) -> Outcome {
        var asked = requirements.metalDownload(for: certified).map(download)
        var answer = compiler()
        if MetalVersion.parse(answer.stdout) == nil {
            asked = download(ToolchainRequirements.anyMetalDownload)
            answer = compiler()
        }
        let now = MetalVersion.parse(answer.stdout)
        guard let asked else {
            return Outcome(result: CommandResult(status: 1, stdout: "", stderr: "Apple offers no Metal \(certified) for this Xcode."),
                           metalVersion: now,
                           failure: .failed(L10n.format("Apple offers no Metal %@ for this Xcode. Update Xcode, or allow untested builds.", [certified])))
        }
        guard let now else {
            let output = CommandResult(status: asked.status == 0 ? 1 : asked.status, stdout: asked.stdout,
                                       stderr: [asked.stderr, answer.stderr].joined(separator: "\n"))
            return Outcome(result: output, metalVersion: nil, failure: asked.status == 0
                ? .failed(L10n.text("Xcode reported no error, but Metal is still missing. In Xcode, open Settings → Components and get Metal Toolchain."))
                : nil)
        }
        if now == certified || allowUntested {
            return Outcome(result: CommandResult(status: 0, stdout: asked.stdout, stderr: asked.stderr), metalVersion: now, failure: nil)
        }
        guard asked.status == 0 else { return Outcome(result: asked, metalVersion: now, failure: nil) }
        return Outcome(result: CommandResult(status: 1, stdout: asked.stdout,
                                             stderr: "This Xcode uses Metal \(now); builds wait for an update to \(AppIdentity.displayName) tested with it."),
                       metalVersion: now,
                       failure: .failed(L10n.format("This Xcode installed Metal %@, not the tested %@. Allow untested builds to build with it.", [now, certified])))
    }
}
