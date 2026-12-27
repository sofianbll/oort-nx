import Foundation
import OortLibrary

/// What the compatibility gate says (Settings → Setup and engine, the Rebuild hints). Without the tested Metal compiler,
/// Setup is the way out: it installs or opens it. A player who turned the untested-toolchain override on reads which other
/// one builds. Any other failed check stays "Blocked".
public enum ToolchainGateCopy {
    /// A saved override can always be turned off once a certified engine arrives.
    /// While the newest engine is in use the override stays on: Back to tested turns it off.
    public static func canChangeOverride(certified: Bool?, overrideOn: Bool, locked: Bool, newest: Bool = false) -> Bool {
        !locked && !newest && (overrideOn || certified == false)
    }
    public enum Tone: Equatable, Sendable {
        case certified
        /// A newer Metal compiler: no alarm.
        case info
        /// The tested Metal compiler is not ready, or the override builds with an older one (orange).
        case warning
        case override
        case blocked
        /// The player chose nxnative main: it builds, untested by Arcane (orange, no alarm).
        case newest
    }

    public struct Summary: Equatable, Sendable {
        public let label: String
        public let tone: Tone
        /// One or two sentences under the status, nil when the label says it all.
        public let message: String?
        /// The short line where a build is refused (Spotlight, game page).
        public let buildHint: String
    }

    /// `newest`: the engine is the newest nxnative the player chose, so a passing check means "untested", never
    /// "Certified".
    public static func summary(report: CompatibilityReport, overrideOn: Bool, newest: Bool = false) -> Summary {
        if newest && report.ok {
            // The Newest engine row right below says the sentence; the panel only names the state.
            return Summary(label: L10n.text("Newest engine"), tone: .newest, message: nil, buildHint: "")
        }
        if report.ok { return Summary(label: L10n.text("Certified"), tone: .certified, message: nil, buildHint: "") }
        let blockers = report.checks.filter { $0.status == .block }
        if !blockers.isEmpty, blockers.allSatisfy({ $0.id == "metal" }) {
            guard overrideOn else {
                return Summary(label: L10n.text("Metal not ready"), tone: .warning,
                               message: L10n.text("The Metal compiler this engine is tested with is not ready on this Mac. Open Setup."),
                               buildHint: L10n.text("The Metal compiler is not ready. Open Setup."))
            }
            switch report.metal {
            case .newer(let installed, let required):
                let head = L10n.format("Your Metal compiler (%@) is newer than the one nxnative is tested with (%@).", [String(describing: installed), String(describing: required)])
                return Summary(label: L10n.text("Newer Metal · override on"), tone: .info,
                               message: head + L10n.text(" There should be no problems; builds are recorded as untested."), buildHint: "")
            case .older(let installed, let required):
                let head = L10n.format("Your Metal compiler (%@) is older than the one nxnative needs (%@). ", [String(describing: installed), String(describing: required)])
                    + L10n.format("Updating to Metal %@ is strongly recommended.", [String(describing: required)])
                return Summary(label: L10n.text("Older Metal · override on"), tone: .warning,
                               message: head + L10n.text(" Builds are recorded as untested."), buildHint: "")
            case .same, .unknown:
                break
            }
        }
        if !overrideOn, !blockers.isEmpty, blockers.allSatisfy({ $0.id == "commit" }) {
            // Only the engine's version differs: Setup's engine card updates it; the override is not the answer.
            return Summary(label: L10n.text("Blocked"), tone: .blocked,
                           message: L10n.text("The engine here is not the version this Oort NX is tested with. Update it in Setup; games you built keep playing."),
                           buildHint: L10n.text("Engine not the tested version: update it in Setup"))
        }
        return overrideOn
            ? Summary(label: L10n.text("Override enabled"), tone: .override, message: nil, buildHint: "")
            : Summary(label: L10n.text("Blocked"), tone: .blocked, message: nil, buildHint: L10n.text("Build blocked — Settings → Setup and engine"))
    }
}
