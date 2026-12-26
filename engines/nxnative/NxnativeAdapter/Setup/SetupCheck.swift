import Foundation
import OortLibrary

/// The Setup check's cards, in screen order: the player's folders first,
/// then prerequisites for building games.
public enum SetupItemID: String, CaseIterable, Codable {
    case library, sources, xcode, metal, engine, runtime, keys
}

public enum SetupState: String, Codable, Equatable {
    case ready, missing, needsYou, working, warning, failed
}

/// What A does on a card besides its own job (install, clone, choose a file or folder): a way out the card points to.
public enum SetupItemAction: Equatable, Sendable {
    /// The card's own job.
    case main
    /// Opens the tested Metal compiler again: it is on this Mac, so nothing is downloaded and nothing is asked.
    case openMetal
    /// Turns on the untested toolchain override, after a question.
    case allowUntested
    /// Shows the engine folder in the Finder, so the player can move it away or undo changes.
    case showEngineFolder
    /// Does what the Xcode card does: a tool that comes with Xcode is missing.
    case xcode
    /// Opens the page to download Oort NX: again, or a newer one.
    case downloadApp
}

/// One card: a short uppercase chip on the card, the rest in the panel below.
public struct SetupItem: Identifiable, Equatable {
    public let id: SetupItemID
    public var title: String
    public var state: SetupState
    public var chip: String
    public var about: String
    public var detail: String
    public var inlineError: String? = nil
    /// What A does on the card ("Install", "Clone"…); nil when A does nothing.
    public var actionTitle: String?
    /// Which job A does; `actionTitle` names it.
    public var action: SetupItemAction = .main
    /// While working: how far it has got, for the card's bar; nil draws a moving bar.
    public var progress: Double? = nil
    /// Optional choices stay visible without counting as unfinished Setup steps.
    public var isRequired: Bool = true
    /// Ready, but with something Arcane has not tested (the newest engine): an orange chip, no alarm.
    public var isUntested: Bool = false
}

/// What a probe found; `SetupCheck.items(from:)` turns it into cards.
public struct SetupFacts: Equatable {
    /// nil: no usable Xcode; 69: its licence or first launch is not done.
    public var xcodeStatus: Int32?
    public var metalVersion: String?
    public var certifiedMetal: String
    public var allowUntested: Bool
    public var engine: EngineCheckout
    public var engineFolder: URL
    public var pinnedCommit: String
    public var engineRemote: String? = nil
    /// Where the tested compiler comes from, or why it cannot serve; nil when `TestedMetal` was not asked.
    public var metal: TestedMetal.State? = nil
    /// nil when Python, its modules and the tools all run.
    public var runtimeProblem: String?
    /// A build tool that comes with Xcode (make) and did not run; nil when it runs.
    public var missingXcodeTool: String? = nil
    public var runtimeIsBundled = true
    /// Where Oort NX can be downloaded again; nil in a build without a release page.
    public var appDownloadPage: URL? = nil
    public var keys: LocalKeyStatus
    public var keysError: String?
    /// Only engines with an extracted-folder input can build without prod.keys.
    public var keysOptional: Bool = false
    /// nil: no folder chosen.
    public var libraryReadable: Bool?
    /// Read access permits discovery; new builds also need permission to write here.
    public var libraryWritable: Bool? = nil
    public var libraryFolder: URL? = nil
    /// Your games can ask for a choice until the user chooses a folder or accepts the default with Skip.
    public var libraryNeedsConfirmation: Bool = false
    public var sourcesFolder: URL? = nil
    public var sourcesReadable: Bool? = nil
    public var extractedFoldersSupported: Bool = false
    /// "27.1"; nil when xcodebuild did not say.
    public var xcodeVersion: String?
    public var requirements: ToolchainRequirements
    /// The newest nxnative the player chose in Settings → Setup and engine; nil while the tested engine is in use.
    public var newestEngine: NewestEngineChoice? = nil

    public init(xcodeStatus: Int32?, metalVersion: String?, certifiedMetal: String, allowUntested: Bool,
                engine: EngineCheckout, engineFolder: URL, pinnedCommit: String,
                runtimeProblem: String?, keys: LocalKeyStatus, keysError: String?, libraryReadable: Bool?,
                xcodeVersion: String? = nil,
                requirements: ToolchainRequirements = .current) {
        self.xcodeStatus = xcodeStatus
        self.metalVersion = metalVersion
        self.certifiedMetal = certifiedMetal
        self.allowUntested = allowUntested
        self.engine = engine
        self.engineFolder = engineFolder
        self.pinnedCommit = pinnedCommit
        self.runtimeProblem = runtimeProblem
        self.keys = keys
        self.keysError = keysError
        self.libraryReadable = libraryReadable
        self.xcodeVersion = xcodeVersion
        self.requirements = requirements
    }
}

/// What a running action shows over the probed state until it finishes.
public enum SetupOverride: Equatable {
    case working(String, progress: Double? = nil, detail: String? = nil)
    case needsYou(String), failed(String)
}

public enum SetupCheck {
    /// The technical screen has no folder choices; those belong to Your games and Settings → Porting → Game folders.
    public static func requirements(_ items: [SetupItem]) -> [SetupItem] {
        items.filter { $0.id != .library && $0.id != .sources }
    }

    public static func items(from facts: SetupFacts) -> [SetupItem] {
        SetupItemID.allCases.map { item($0, facts) }
    }

    public static func applying(_ overrides: [SetupItemID: SetupOverride], to items: [SetupItem]) -> [SetupItem] {
        items.map { item in
            guard let override = overrides[item.id] else { return item }
            var item = item
            switch override {
            case .working(let chip, let progress, let detail):
                item.state = .working
                item.chip = progress.map { "\(chip) \(Int(($0 * 100).rounded()))%" } ?? chip
                item.progress = progress
                if let detail { item.detail = detail }
                item.actionTitle = nil
            case .needsYou(let chip):
                item.state = .needsYou
                item.chip = chip
            case .failed(let message):
                item.state = .failed
                item.chip = L10n.text("COULDN'T INSTALL")
                item.detail = message
                if item.id == .metal, item.action == .main { item.actionTitle = L10n.text("Try again") }
            }
            return item
        }
    }

    /// The cards that just turned ready, for the sound and the chip's pop; none the first time the cards show.
    public static func newlyReady(before: [SetupItem], after: [SetupItem]) -> Set<SetupItemID> {
        guard !before.isEmpty else { return [] }
        let ready = { (items: [SetupItem]) in Set(items.filter { $0.state == .ready }.map(\.id)) }
        return ready(after).subtracting(ready(before))
    }

    /// The overrides a new probe leaves in place. A card that is ready now ends what was waiting on it ("Finish in
    /// Installer", an old failure), and so does one whose probe found a failure of its own, which says more; a running
    /// action keeps its chip until it reports back.
    public static func remaining(_ overrides: [SetupItemID: SetupOverride], base: [SetupItem]) -> [SetupItemID: SetupOverride] {
        let settled = Set(base.filter { ($0.state == .ready && $0.actionTitle == nil) || $0.state == .failed }.map(\.id))
        return overrides.filter { id, override in
            if case .working = override { return true }
            return !settled.contains(id)
        }
    }

    /// The cards Arcane fixes by itself, in card order: anything missing it can
    /// install, the certified Metal compiler and a fresh engine clone. Since nxnative 641636e2 the
    /// engine's tools are native executables, so there is no .NET to install or update.
    public static func automatic(_ items: [SetupItem]) -> [SetupItemID] {
        let xcodeReady = items.first { $0.id == .xcode }?.state == .ready
        return items.compactMap { item in
            // Only a card's own job runs by itself; a way out (the override, the Finder) waits for the player.
            guard item.state != .working, item.actionTitle != nil, item.action == .main else { return nil }
            switch item.id {
            case .metal:
                // Metal comes through Xcode.
                return xcodeReady && item.state == .missing ? item.id : nil
            case .engine:
                return item.state == .missing ? item.id : nil
            default:
                return nil
            }
        }
    }

    /// The screen opens by itself only when a card that was ready has broken,
    /// never for something the player has not set up yet.
    public static func shouldReopen(previous: [SetupItemID: SetupState], current: [SetupItem]) -> Bool {
        requirements(current).contains { item in
            item.isRequired && previous[item.id] == .ready
                && (item.state == .missing || item.state == .warning || item.state == .failed)
        }
    }

    private static func item(_ id: SetupItemID, _ f: SetupFacts) -> SetupItem {
        switch id {
        case .xcode:
            let about = L10n.text("Apple's developer tools. Every game is compiled with them.")
            switch f.xcodeStatus {
            case nil:
                return SetupItem(id: id, title: L10n.text("Xcode"), state: .missing, chip: L10n.text("NOT INSTALLED"), about: about,
                                 detail: L10n.text("Get it from the App Store, then open it once."), actionTitle: L10n.text("Get Xcode"))
            case 69?:
                return SetupItem(id: id, title: L10n.text("Xcode"), state: .needsYou, chip: L10n.text("OPEN XCODE ONCE"), about: about,
                                 detail: L10n.text("Open Xcode and accept its licence; it then installs its components."),
                                 actionTitle: L10n.text("Open Xcode"))
            default:
                let minimum = f.requirements.minimumXcode
                if let version = f.xcodeVersion, VersionNumber.isOlder(version, than: minimum) {
                    return SetupItem(id: id, title: L10n.text("Xcode"), state: .needsYou, chip: L10n.text("UPDATE XCODE"), about: about,
                                     detail: L10n.format("Xcode %@ is installed; the engine needs %@ or newer. Update it from the App Store.", [String(describing: version), String(describing: minimum)]),
                                     actionTitle: L10n.text("Open App Store"))
                }
                return ready(id, "Xcode", about, f.xcodeVersion.map { L10n.format("Xcode %@, installed and set up.", [String(describing: $0)]) } ?? L10n.text("Installed and set up."))
            }
        case .metal:
            let about = L10n.text("Compiles each game's shaders for this Mac's GPU.")
            if let version = f.metalVersion, version == f.certifiedMetal {
                return ready(id, "Metal compiler", about, L10n.format("Version %@, the one this engine is tested with.", [String(describing: version)]))
            }
            let isKnown = f.requirements.metalDownload(for: f.certifiedMetal) != nil
            if let version = f.metalVersion, f.allowUntested {
                // The override hides Install: whoever turned it on to get past this card has to know the way back.
                return ready(id, "Metal compiler", about, isKnown
                    ? L10n.format("Version %@, not the tested one. To install that one, turn off “%@” in the engine settings.",
                                  [version, L10n.text("Untested toolchain override")])
                    : L10n.format("Version %@; the untested toolchain override is on, so builds may differ.", [String(describing: version)]))
            }
            guard let version = f.metalVersion, !isKnown else {
                if case .unavailable(let problem)? = f.metal {
                    var card = SetupItem(id: id, title: L10n.text("Metal compiler"), state: .failed,
                                         chip: isKnown ? L10n.text("COULDN'T OPEN") : L10n.text("NOT INSTALLED"), about: about, detail: problem.sentence, actionTitle: L10n.text("Try again"))
                    card.action = .openMetal
                    if problem.needsNewerOort, f.appDownloadPage != nil {
                        card.action = .downloadApp
                        card.actionTitle = L10n.text("Download Oort NX")
                    }
                    return card
                }
                // Another Metal is not the tested one: the card says so once, and offers the same single button.
                return SetupItem(id: id, title: L10n.text("Metal compiler"), state: .missing, chip: L10n.text("NOT INSTALLED"), about: about,
                                 detail: f.metalVersion.map {
                                     L10n.format("Xcode has version %@. This engine builds games with %@, which Oort NX downloads from Apple.",
                                                 [$0, f.certifiedMetal])
                                 } ?? L10n.text("Oort NX downloads it from Apple."),
                                 actionTitle: L10n.text("Install"))
            }
            // The engine asks for a compiler Oort NX does not know: only then the same way out as Settings → Engine, the override.
            let detail = VersionNumber.isOlder(f.certifiedMetal, than: version)
                ? L10n.format("Version %@ is newer than the tested %@. Builds should work.", [String(describing: version), String(describing: f.certifiedMetal)])
                : L10n.format("Version %@ is older than the %@ the engine needs. Updating Xcode is safer.", [String(describing: version), String(describing: f.certifiedMetal)])
            var card = SetupItem(id: id, title: L10n.text("Metal compiler"), state: .warning, chip: L10n.text("NOT CERTIFIED"), about: about,
                                 detail: detail, actionTitle: L10n.text("Allow untested builds"))
            card.action = .allowUntested
            return card
        case .engine:
            let about = f.engineRemote ?? L10n.text("nxnative, used as it is upstream, at the commit this version of Arcane is tested with.")
            let short = String(f.pinnedCommit.prefix(7))
            switch f.engine {
            case .missing:
                return SetupItem(id: id, title: L10n.text("nxnative engine"), state: .missing, chip: L10n.text("NOT INSTALLED"), about: about,
                                 detail: L10n.format("Arcane clones it into %@ at %@.", [String(describing: f.engineFolder.path), String(describing: short)]), actionTitle: L10n.text("Clone"))
            case .notACheckout:
                var card = SetupItem(id: id, title: L10n.text("nxnative engine"), state: .warning, chip: L10n.text("NOT A CHECKOUT"), about: about,
                                     detail: L10n.format("%@ is not a copy Oort NX can update. Move it elsewhere to get a fresh copy.", [String(describing: f.engineFolder.path)]),
                                     actionTitle: L10n.text("Show folder"))
                card.action = .showEngineFolder
                return card
            case .checkout(_, _, .unreadable):
                // git comes with Xcode, like make: the Xcode card is the way out.
                var card = SetupItem(id: id, title: L10n.text("nxnative engine"), state: .warning, chip: L10n.text("NEEDS XCODE"),
                                     about: about, detail: L10n.text("Git comes with Xcode and could not run. Set up Xcode; this card then checks again."),
                                     actionTitle: xcodeActionTitle(f))
                card.action = .xcode
                return card
            case .checkout(_, _, .modified):
                var card = SetupItem(id: id, title: L10n.text("nxnative engine"), state: .warning, chip: L10n.text("LOCAL CHANGES"), about: about,
                                     detail: L10n.format("Files in %@ were changed; Oort NX never touches them. Move the folder elsewhere to get a fresh copy.", [String(describing: f.engineFolder.path)]),
                                     actionTitle: L10n.text("Show folder"))
                card.action = .showEngineFolder
                return card
            case .checkout(let head, _, .clean) where head == f.newestEngine?.commit && head != f.pinnedCommit:
                // The player's own choice: ready, never "other version", and A goes back to the tested engine.
                var card = ready(id, L10n.text("nxnative engine"), NewestEngineCopy.note,
                                 NewestEngineCopy.setupDetail(choice: f.newestEngine!, tested: f.pinnedCommit))
                card.chip = L10n.text("NEWEST ENGINE")
                card.isUntested = true
                card.actionTitle = L10n.text("Back to tested")
                return card
            case .checkout(let head, let relation, .clean) where head != f.pinnedCommit:
                // Setup reopens for it; changing a checkout requires confirmation.
                if relation == .divergent {
                    return SetupItem(id: id, title: L10n.text("nxnative engine"), state: .warning, chip: L10n.text("OTHER VERSION"), about: about,
                                     detail: L10n.format("The engine here is at %@, not the %@ this version of Arcane is tested with. Switch moves it to %@. Games you built keep playing.", [String(describing: head.prefix(7)), String(describing: short), String(describing: short)]),
                                     actionTitle: L10n.text("Switch"))
                }
                return SetupItem(id: id, title: L10n.text("nxnative engine"), state: .warning, chip: L10n.text("UPDATE READY"), about: about,
                                 detail: L10n.format("This version of Arcane uses nxnative %@; the engine here is at %@. Update downloads it and switches to it. Games you built keep playing.", [String(describing: short), String(describing: head.prefix(7))]),
                                 actionTitle: L10n.text("Update"))
            case .checkout:
                return ready(id, L10n.text("nxnative engine"), about, L10n.format("At %@ in %@.", [String(describing: short), f.engineFolder.path]))
            }
        case .runtime:
            let about = L10n.text("Python 3.14 with its modules, zstd and glslang, inside Arcane.")
            let title = L10n.text("Python and tools")
            let missing = L10n.text("This build does not include Python and tools.")
            if let problem = f.runtimeProblem {
                if !f.runtimeIsBundled {
                    return SetupItem(id: id, title: title, state: .failed, chip: L10n.text("NOT INCLUDED"), about: missing,
                                     detail: L10n.text(problem) + ".", actionTitle: nil)
                }
                var card = SetupItem(id: id, title: title, state: .failed, chip: L10n.text("REINSTALL APP"), about: about,
                                     detail: L10n.format("%@. Reinstall Arcane from its DMG.", [L10n.text(problem)]),
                                     actionTitle: f.appDownloadPage == nil ? nil : L10n.text("Download Oort NX"))
                if f.appDownloadPage != nil { card.action = .downloadApp }
                return card
            }
            if let tool = f.missingXcodeTool {
                // make comes with Xcode: reinstalling Oort NX would not bring it.
                var card = SetupItem(id: id, title: title, state: .missing, chip: L10n.text("NEEDS XCODE"),
                                     about: f.runtimeIsBundled ? about : missing,
                                     detail: L10n.format("%@ comes with Xcode. Set up Xcode; this card then checks again.", [String(describing: tool)]),
                                     actionTitle: xcodeActionTitle(f))
                card.action = .xcode
                return card
            }
            if !f.runtimeIsBundled {
                return ready(id, title, missing, L10n.text("This build uses local Python and tools."))
            }
            return SetupItem(id: id, title: title, state: .ready, chip: L10n.text("✓ INCLUDED"), about: about,
                             detail: L10n.text("Nothing to install."), actionTitle: nil)
        case .keys:
            let about = L10n.text("Your console's prod.keys, which unlock your own games. They stay on this Mac.")
            let error = f.keysError ?? {
                if case .invalid(let issue) = f.keys { return issue.message }
                return nil
            }()
            if let count = f.keys.applicationGenerations {
                return SetupItem(id: id, title: L10n.text("Keys"), state: .ready, chip: L10n.text("✓ IMPORTED"), about: about,
                                 detail: L10n.format("Header key and %@ application key generations.", [String(describing: count)]),
                                 inlineError: error, actionTitle: L10n.text("Replace"))
            }
            if f.keysOptional {
                return SetupItem(id: id, title: L10n.text("Keys"), state: .ready, chip: L10n.text("OPTIONAL"), about: about,
                                 detail: L10n.text("Needed for NSP/XCI packages. Extracted folders do not use keys."),
                                 inlineError: error, actionTitle: L10n.text("Choose file"))
            }
            return SetupItem(id: id, title: L10n.text("Keys"), state: .missing, chip: L10n.text("NOT IMPORTED"), about: about,
                             detail: error ?? L10n.text("Choose your prod.keys file."), inlineError: error,
                             actionTitle: L10n.text("Choose file"))
        case .library:
            let about = GameFoldersCopy.appsAbout
            if f.libraryNeedsConfirmation {
                return SetupItem(id: id, title: GameFoldersCopy.appsTitle, state: .needsYou, chip: L10n.text("CHOOSE FOLDER"), about: about,
                                 detail: f.libraryFolder.map { L10n.format("Choose this folder or another: %@", [String(describing: $0.path)]) }
                                    ?? L10n.text("Choose where to keep your game apps. An empty folder is fine."),
                                 actionTitle: L10n.text("Choose folder"))
            }
            switch f.libraryReadable {
            case nil:
                return SetupItem(id: id, title: GameFoldersCopy.appsTitle, state: .missing, chip: L10n.text("NOT CHOSEN"), about: about,
                                 detail: L10n.text("Choose the folder containing your game apps."), actionTitle: L10n.text("Choose folder"))
            case false?:
                return SetupItem(id: id, title: GameFoldersCopy.appsTitle, state: .warning, chip: L10n.text("NOT READABLE"), about: about,
                                 detail: f.libraryFolder.map { L10n.format("Cannot read %@. Reconnect it or choose another.", [String(describing: $0.path)]) }
                                    ?? L10n.text("Arcane cannot read this folder. Reconnect it or choose another."), actionTitle: L10n.text("Choose folder"))
            case true?:
                if f.libraryWritable == false {
                    return SetupItem(id: id, title: GameFoldersCopy.appsTitle, state: .warning, chip: L10n.text("READ ONLY"), about: about,
                                     detail: L10n.text("Choose a writable folder for new builds. Existing apps still play."),
                                     actionTitle: L10n.text("Change"))
                }
                return SetupItem(id: id, title: GameFoldersCopy.appsTitle, state: .ready, chip: L10n.text("✓ READY"), about: about,
                                 detail: [GameFoldersCopy.appsContents, f.libraryFolder?.path].compactMap { $0 }.joined(separator: "\n"),
                                 actionTitle: L10n.text("Change"))
            }
        case .sources:
            let about = GameFoldersCopy.sourcesAbout(extractedFolders: f.extractedFoldersSupported)
            switch f.sourcesReadable {
            case nil:
                return SetupItem(id: id, title: GameFoldersCopy.sourcesTitle, state: .ready, chip: L10n.text("OPTIONAL"), about: about,
                                 detail: L10n.text("Existing game apps play without sources. Choose later in Settings → Porting → Game folders."),
                                 actionTitle: L10n.text("Choose folder"), isRequired: false)
            case false?:
                return SetupItem(id: id, title: GameFoldersCopy.sourcesTitle, state: .warning, chip: L10n.text("FOLDER UNAVAILABLE"), about: about,
                                 detail: f.sourcesFolder.map { L10n.format("Unavailable: %@. Existing game apps still play.", [String(describing: $0.path)]) }
                                    ?? L10n.text("Reconnect this folder or choose another. Existing game apps still play."),
                                 actionTitle: L10n.text("Change"), isRequired: false)
            case true?:
                return SetupItem(id: id, title: GameFoldersCopy.sourcesTitle, state: .ready, chip: L10n.text("✓ CHOSEN"), about: about,
                                 detail: f.sourcesFolder?.path ?? L10n.text("Ready to find game sources."), actionTitle: L10n.text("Change"), isRequired: false)
            }
        }
    }

    /// The sentence a failed install shows on its card: the cause in the player's words, never the last line of git or
    /// xcodebuild, which stays in the log. A presses the card's action again.
    public static func installFailure(_ id: SetupItemID, output: String, folder: URL) -> String {
        let text = output.lowercased()
        let offline = ["could not resolve host", "unable to access", "failed to connect", "timed out", "network is unreachable",
                       "could not connect", "connection refused", "internet connection appears to be offline"]
        if offline.contains(where: text.contains) {
            return id == .metal
                ? L10n.text("Oort NX could not reach Apple. Check your internet connection, then try again.")
                : L10n.text("Oort NX could not reach GitHub. Check your internet connection, then try again.")
        }
        if text.contains("no space left on device") {
            return L10n.text("This Mac is out of free space. Free some space, then try again.")
        }
        // Apple's server is silent, out of reach, or no longer has this compiler: xcodebuild may say the same for all three,
        // so the sentence names none.
        if id == .metal, text.contains("failed fetching catalog") {
            return L10n.text("The compiler did not arrive. Check your internet connection and try again. If it still fails, look for an Oort NX update.")
        }
        let denied = ["permission denied", "read-only file system", "operation not permitted", "could not create work tree",
                      "could not create leading directories"]
        if id == .engine, denied.contains(where: text.contains) {
            return L10n.format("Oort NX cannot write to %@. Check that this folder is yours and not locked, then try again.",
                               [folder.path])
        }
        return id == .metal
            ? L10n.text("The cause is unknown. Try again; the details are in the log.")
            : L10n.text("The engine could not be downloaded. Try again; the details are in the log.")
    }

    /// What A says on a card whose way out is the Xcode card: the same words as that card.
    private static func xcodeActionTitle(_ f: SetupFacts) -> String {
        switch f.xcodeStatus {
        case nil: return L10n.text("Get Xcode")
        case 69?: return L10n.text("Open Xcode")
        default:
            if let version = f.xcodeVersion, VersionNumber.isOlder(version, than: f.requirements.minimumXcode) {
                return L10n.text("Open App Store")
            }
            return L10n.text("Open Xcode")
        }
    }

    private static func ready(_ id: SetupItemID, _ title: String, _ about: String, _ detail: String) -> SetupItem {
        SetupItem(id: id, title: title, state: .ready, chip: L10n.text("✓ READY"), about: about, detail: detail, actionTitle: nil)
    }
}
