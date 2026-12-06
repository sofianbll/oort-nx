import Foundation
import OortLibrary
import NxnativeAdapter

enum NXLibraryError: Error, LocalizedError {
    case baseRequired
    case missingSources
    case missingTitleId
    case missingKeys
    case invalidKeys(KeyIssue)
    case engineMissing
    /// The detail is a whole sentence; `cause` picks the title and the button (`refusal`).
    case environmentBlocked(String, cause: EnvironmentCause = .other)
    case incompatibleToolchain(String)
    case buildAlreadyRunning
    case appMissing(String)
    case launchFailed(String)
    case noSelectedGame
    /// The imported keys cannot open the game (`KeyCheck`); the engine was not started.
    case keyCheck(PortingFailureReason, game: String)

    /// Where a refused build is repaired.
    enum EnvironmentCause: Equatable {
        /// The Mac's tools: Xcode, Metal, Python, the engine's checks. Setup shows what is missing.
        case setup
        /// Not enough room on a volume the build needs.
        case space
        /// The Game apps folder is missing, read-only or unusable.
        case gameFolder
        /// The engine lacks what these files need.
        case engine
        /// Another job holds the Mac, or the game itself has to change: nothing to open.
        case other
    }

    var errorDescription: String? {
        switch self {
        case .baseRequired:
            return L10n.text("Select a base game. Updates and DLC alone cannot be built.")
        case .missingSources:
            return L10n.text("The source files are missing. Attach or locate the original base, update and DLC files first.")
        case .missingTitleId:
            return L10n.text("The game has no title ID. Choose a valid NSP, XCI, NSZ or XCZ source.")
        case .missingKeys:
            return L10n.text("prod.keys is missing. Import it in Settings.")
        case .invalidKeys(let issue):
            return issue.message
        case .engineMissing:
            return L10n.text("The nxnative checkout was not found.")
        case .environmentBlocked(let detail, _):
            return detail
        case .incompatibleToolchain(let detail):
            return L10n.format("The toolchain is not certified: %@", [String(describing: detail)])
        case .buildAlreadyRunning:
            return L10n.text("A build is already running.")
        case .appMissing(let path):
            return L10n.format("The app bundle is missing: %@", [String(describing: path)])
        case .launchFailed(let name):
            return L10n.format("macOS could not launch %@.", [String(describing: name)])
        case .noSelectedGame:
            return L10n.text("Select a game first.")
        case .keyCheck(let reason, let game):
            return "\(reason.what(game: game)) \(reason.next)"
        }
    }

    /// What the player reads and presses when this error stops a build: the cause, what to do, one button.
    var refusal: BuildRefusal {
        switch self {
        case .missingKeys:
            return BuildRefusal(PortingFailureReason(kind: .keys), game: "")
        case .invalidKeys(let issue):
            return BuildRefusal(title: L10n.text("Your keys could not be read"), what: issue.message,
                                next: L10n.text("Import prod.keys from your console again."), action: .importKeys)
        case .keyCheck(let reason, let game):
            return BuildRefusal(reason, game: game)
        case .engineMissing:
            return BuildRefusal(title: L10n.text("The engine was not found"), what: errorDescription ?? "",
                                next: L10n.text("Choose the engine folder in the engine settings."),
                                action: .openEngineSettings)
        case .incompatibleToolchain(let detail):
            return BuildRefusal(title: L10n.text("The toolchain is not certified"), what: detail,
                                next: L10n.text("Use the tested engine, or allow untested toolchains, in the engine settings."),
                                action: .openEngineSettings)
        case .environmentBlocked(let detail, let cause):
            switch cause {
            case .setup:
                return BuildRefusal(title: L10n.text("This Mac is not ready to build"), what: detail,
                                    next: L10n.text("Open Setup to see what is missing."), action: .openSetup)
            case .space:
                return BuildRefusal(title: L10n.text("Not enough disk space"), what: detail,
                                    next: L10n.text("Free some space, then try again."), action: .openStorage)
            case .gameFolder:
                return BuildRefusal(title: L10n.text("The Game apps folder cannot be used"), what: detail,
                                    next: L10n.text("Choose another folder in Game folders."), action: .openGameFolders)
            case .engine:
                return BuildRefusal(title: L10n.text("This engine cannot build these files"), what: detail,
                                    next: L10n.text("Look for an engine update in the engine settings."),
                                    action: .openEngineSettings)
            case .other:
                return BuildRefusal(title: L10n.text("This game cannot be built"), what: detail)
            }
        default:
            return BuildRefusal(title: L10n.text("This game cannot be built"), what: errorDescription ?? "")
        }
    }
}
