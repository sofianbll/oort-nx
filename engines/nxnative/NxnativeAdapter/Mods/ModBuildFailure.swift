import Foundation
import OortLibrary

/// A build stopped by a code mod: which one, and why the engine refused it. `PortingFailureReason` keeps it in its
/// detail, so the game's page still names the mod after a relaunch.
public struct ModBuildFailure: Equatable, Sendable {
    /// The raw value starts the saved detail.
    enum Cause: String, CaseIterable, Sendable {
        /// None of its patches names a build of this game.
        case otherVersion = "mod-version:"
        /// Two mods change the same code.
        case conflict = "mod-conflict:"
        /// The engine cannot read its patches, or needs the code they change.
        case refused = "mod-refused:"
    }

    struct Mod: Equatable, Sendable {
        /// The name the build gave it (`ModStore.codeMods`): the engine knows no other.
        let staged: String
        /// Its folder's name; nil when no mod here is it for sure.
        let folder: String?

        var name: String {
            if let folder { return folder }
            guard let label = ModStore.stagedLabel(staged) else { return staged }
            return label.isWhole ? label.text : label.text.trimmingCharacters(in: .whitespaces) + "…"
        }
    }

    let cause: Cause
    let mods: [Mod]

    /// The mods to look at again (`ModStore.codeMod(staged:)`): the failure stands while they are all still on.
    public var stagedMods: [String] { mods.map(\.staged) }

    // MARK: - The engine's words

    /// Reads the engine's own error: `finish_mods` in build_ipa_from_nsp.py, or patch_nso.py, whose lines arrive in the
    /// middle of a longer message. `folder` finds a mod's folder from its staged name.
    init?(log: String, folder: (String) -> String?) {
        let errors = log.split(whereSeparator: \.isNewline).reversed().lazy
            .filter { $0.contains("[RED] mod code patch") || $0.contains("[RED] --mods: none of ") }
            .flatMap { Self.errors(in: String($0)) }
        for error in errors {
            guard let (cause, names) = Self.refusal(error) else { continue }
            self.cause = cause
            mods = names.map { Mod(staged: $0, folder: folder($0)) }
            return
        }
        return nil
    }

    private static func errors(in line: String) -> [String] {
        switch BuildEventParser.parse(line) {
        case .say(let message), .log(let message):
            return message.split(whereSeparator: \.isNewline).reversed().map(String.init).filter { $0.hasPrefix("[RED] ") }
        case .stage, .step, .progress, .stageEnd, nil: return []
        }
    }

    private static func refusal(_ error: String) -> (Cause, [String])? {
        let opening = "[RED] --mods: none of ", closing = "'s code patches fit this version of the game"
        if error.hasPrefix(opening), let end = error.range(of: closing) {
            return (.otherVersion, [String(error[..<end.lowerBound].dropFirst(opening.count))])
        }
        guard error.hasPrefix("[RED] mod code patch") else { return nil }
        // The mod is the folder that holds `exefs` in the patch's path.
        var names: [String] = []
        for part in error.components(separatedBy: "/exefs/").dropLast() {
            let name = part.components(separatedBy: "/").last ?? ""
            if ModStore.stagedLabel(name) != nil, !names.contains(name) { names.append(name) }
        }
        switch names.count {
        case 0: return nil
        case 1: return (.refused, names) // Two files of one mod can also collide.
        default: return (.conflict, Array(names.prefix(2)))
        }
    }

    // MARK: - Saved detail

    private static let separator = "\u{1F}"

    var detail: String {
        cause.rawValue + mods.flatMap { [$0.staged, $0.folder ?? ""] }.joined(separator: Self.separator)
    }

    init?(detail: String?) {
        guard let detail, let cause = Cause.allCases.first(where: { detail.hasPrefix($0.rawValue) }) else { return nil }
        let fields = detail.dropFirst(cause.rawValue.count).components(separatedBy: Self.separator)
        guard fields.count == (cause == .conflict ? 4 : 2) else { return nil }
        self.cause = cause
        mods = stride(from: 0, to: fields.count, by: 2).map {
            Mod(staged: fields[$0], folder: fields[$0 + 1].isEmpty ? nil : fields[$0 + 1])
        }
    }

    // MARK: - Copy

    var title: String {
        switch cause {
        case .otherVersion: return L10n.format("The mod %@ is made for another version of the game", [mods[0].name])
        case .conflict: return L10n.format("The mods %1$@ and %2$@ cannot go together", [mods[0].name, mods[1].name])
        case .refused: return L10n.format("The engine cannot apply the mod %@", [mods[0].name])
        }
    }

    func what(game: String) -> String {
        switch cause {
        case .otherVersion: return L10n.format("None of its patches fits your version of %@.", [game])
        case .conflict: return L10n.format("Both change the same part of %@.", [game])
        case .refused: return L10n.text("Its patches do not work with this engine.")
        }
    }

    /// Beside the button, or instead of it when the mod is not known for sure.
    var next: String {
        switch cause {
        case .conflict: return L10n.text("Turn one of them off in Options → Mods, then build again.")
        case .otherVersion where action != .none:
            return L10n.text("You can also install the version of this mod made for your game.")
        case .refused where action != .none: return ""
        case .otherVersion, .refused: return L10n.text("Turn it off in Options → Mods, then build again.")
        }
    }

    /// Only a mod found here for sure is offered to be turned off; between two, the player chooses.
    var action: PortingFailureAction {
        guard cause != .conflict, mods[0].folder != nil else { return .none }
        return .turnOffMod(staged: mods[0].staged)
    }
}
