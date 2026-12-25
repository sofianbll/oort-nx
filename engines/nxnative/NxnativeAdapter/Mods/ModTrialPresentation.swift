import Foundation
import OortLibrary

/// The badge of a mod: a word and a shape, so the color never stands alone.
public enum ModTrialMark: CaseIterable, Sendable {
    case verified, needsRecheck, notWorking, untried

    public var title: String {
        switch self {
        case .verified: L10n.text("Verified")
        case .needsRecheck: L10n.text("Check again")
        case .notWorking: L10n.text("Does not work")
        case .untried: L10n.text("Not tried")
        }
    }

    /// On the mod's page, where there is room to say with which version.
    public var pageTitle: String { self == .verified ? L10n.text("Verified with your version") : title }

    public var icon: MaterialIcon {
        switch self {
        case .verified: .check
        case .needsRecheck: .history
        case .notWorking: .close
        case .untried: .info
        }
    }
}

public extension ModTrialState {
    var mark: ModTrialMark {
        switch self {
        case .verified: .verified
        case .needsRecheck: .needsRecheck
        case .notWorking: .notWorking
        case .untried: .untried
        }
    }

    /// In Options › Mods, a verified mod says the version it was tried with.
    var rowTitle: String {
        guard case .verified(let trial, _) = self else { return mark.title }
        return "\(mark.title) · \(trial.gameVersion)"
    }

    /// Why the mod has its badge, in one line; nil when the badge says it all.
    func reason(now: Date = Date()) -> String? {
        switch self {
        case .verified(let trial, _): L10n.format("Tried on %@", [Self.day(trial.date, year: !Self.sameYear(trial.date, now))])
        case .notWorking(let trial, _): L10n.format("Tried on %@, no effect", [Self.day(trial.date, year: !Self.sameYear(trial.date, now))])
        case .needsRecheck(let trial, let changes, let version, _): Self.change(changes, from: trial.gameVersion, to: version)
        case .untried(.never): nil
        case .untried(.unknownGameVersion): L10n.text("The version of this game is unknown, so a trial can't be kept.")
        case .untried(.unreadableMod): L10n.text("The files of this mod can't be read.")
        case .untried(.unreadableTrials): L10n.text("Your past answers for this game can't be read. The file stays as it is.")
        case .untried(.filesOnly): L10n.text("Tried online, without its code.")
        }
    }

    /// The sentences of the mod's page: when, which game and version, which other mods, and what changed since.
    func story(gameName: String) -> [String] {
        let trial: ModTrial, othersChanged: Bool
        var changed: String?
        switch self {
        case .verified(let kept, let others), .notWorking(let kept, let others): (trial, othersChanged) = (kept, others)
        case .needsRecheck(let kept, _, _, let others): (trial, othersChanged, changed) = (kept, others, reason())
        case .untried: return [reason()].compactMap { $0 }
        }
        var lines = [L10n.format(trial.works ? "You saw it work on %1$@, with %2$@ %3$@." : "It did not work on %1$@, with %2$@ %3$@.",
                                 [Self.day(trial.date, year: true), gameName, trial.gameVersion])]
        if !trial.otherMods.isEmpty { lines.append(L10n.format("These other mods were on: %@.", [trial.otherMods.joined(separator: ", ")])) }
        if let changed { lines.append(changed + (L10n.context.language == .chineseSimplified ? "。" : ".")) }
        if othersChanged { lines.append(L10n.text("The mods you have on have changed since.")) }
        return lines
    }

    /// A removed mod: GameBanana's page changed after the trial, so what it offers now was not tried.
    func against(updated: Date) -> ModTrialState {
        switch self {
        case .verified(let trial, let others), .notWorking(let trial, let others):
            updated <= trial.date ? self : .needsRecheck(trial, [.content], gameVersion: trial.gameVersion, otherModsChanged: others)
        case .needsRecheck, .untried: self
        }
    }

    private static func change(_ changes: Set<Change>, from old: String, to new: String) -> String {
        if changes.contains(.gameVersion) { return L10n.format("The game went from %1$@ to %2$@ since you tried it", [old, new]) }
        return changes.contains(.content) ? L10n.text("The mod changed since you tried it") : L10n.text("The game was rebuilt since you tried it")
    }

    private static func sameYear(_ first: Date, _ second: Date) -> Bool {
        Calendar.current.isDate(first, equalTo: second, toGranularity: .year)
    }

    private static func day(_ date: Date, year: Bool) -> String {
        let style = Date.FormatStyle.dateTime.day().month(.wide).locale(L10n.context.formatLocale)
        return date.formatted(year ? style.year() : style)
    }
}

public extension GameBananaGameVersion {
    var sentence: String {
        switch self {
        case .one(let version): L10n.format("The author made it for %@.", [version])
        case .range(let first, let last): L10n.format("The author made it for %1$@ to %2$@.", [first, last])
        }
    }
}

/// What the Mods band knows of the player's trials, and its filter.
public struct ModsBandTrials: Equatable, Sendable {
    /// By folder name, as last read: `badge(of:)` is what a screen shows.
    public var installed: [String: ModTrialState] = [:]
    /// Tried, then removed, by GameBanana mod id.
    public var removed: [Int: ModTrialState] = [:]
    /// Mods with files and code whose last answer was given online, by folder name: it is for the files only, so the
    /// badge still comes from an older trial.
    public var answeredOnline: Set<String> = []
    /// False while this game's trials are read, the first time or again: until then, nothing is said. The filter keeps
    /// its last tiles meanwhile, so the focus stays where it is.
    public var isRead = false
    public var verifiedOnly = false

    public init() {}

    /// The state an installed mod shows.
    public func badge(of folderName: String) -> ModTrialState? { isRead ? installed[folderName] : nil }

    /// Why no answer can be kept for any mod of this game: said once, above the list. It stays while the trials are read
    /// again, so the list does not jump.
    public var refusal: String? {
        installed.values.first {
            switch $0 {
            case .untried(.unknownGameVersion), .untried(.unreadableTrials): true
            default: false
            }
        }?.reason()
    }

    /// Why an installed mod has its badge, unless `refusal` says it for all.
    public func reason(of folderName: String, now: Date = Date()) -> String? {
        guard refusal == nil, let why = badge(of: folderName)?.reason(now: now) else { return nil }
        return answeredOnline.contains(folderName) ? "\(why) · \(L10n.text("Tried online, without its code."))" : why
    }

    /// "All" and "Verified for your version", once there is a mod to sort; a filter that is on can always be left.
    public func canFilter(mods: [LocalMod], available: [AvailableMod]) -> Bool {
        verifiedOnly || !mods.isEmpty || !available.isEmpty
    }

    /// The state of a GameBanana mod: its installed copy's, or its last trial's once removed; nil when there is
    /// nothing to say.
    public func badge(of mod: AvailableMod, record: ModRecord?) -> ModTrialState? { isRead ? state(of: mod, record: record) : nil }

    private func state(of mod: AvailableMod, record: ModRecord?) -> ModTrialState? {
        if let record { return installed[record.folderName] }
        return removed[mod.id]?.against(updated: mod.updated)
    }

    /// The band's tiles (`ModsBandLayout`), or those of "Verified for your version".
    public func tiles(mods: [LocalMod], records: [Int: ModRecord], available: [AvailableMod], status: [ModsBandAction],
                      canSearch: Bool) -> [ModsBandTile] {
        guard verifiedOnly else {
            return ModsBandLayout.tiles(installed: mods.count, available: available.map(\.id), status: status, canSearch: canSearch)
        }
        let kept = mods.indices.filter { installed[mods[$0].folderName]?.mark == .verified }.map(ModsBandTile.installed)
        let online = available.filter { state(of: $0, record: records[$0.id])?.mark == .verified }.map { ModsBandTile.available($0.id) }
        return kept + [.manage] + online + (kept.isEmpty && online.isEmpty ? [.status(.allMods)] : [])
    }
}

/// Whether the player can answer "Does it work?" for a mod, and the sentence that says why not.
public enum ModTrialQuestion {
    public enum Answer: Hashable, Sendable { case works, fails, cancel }

    public static func refusal(for mod: LocalMod, state: ModTrialState?, needsRebuild: Bool, online: Bool) -> String? {
        switch state {
        case .untried(.unknownGameVersion), .untried(.unreadableMod), .untried(.unreadableTrials): return state?.reason()
        default: break
        }
        guard mod.isOn else { return L10n.text("Turn this mod on and play before you answer.") }
        // Online, the files of a mixed mod are on, and the answer is for them.
        if online, mod.exefs != nil, mod.romfs == nil { return L10n.text("Code mods are off online. Play offline before you answer.") }
        if needsRebuild, mod.exefs != nil { return L10n.text("Rebuild the game and play before you answer.") }
        return nil
    }
}

public extension ModTrialError {
    var message: String {
        switch self {
        case .unknownGameVersion: ModTrialState.untried(.unknownGameVersion).reason() ?? ""
        case .unreadableMod: ModTrialState.untried(.unreadableMod).reason() ?? ""
        case .unreadableTrials: ModTrialState.untried(.unreadableTrials).reason() ?? ""
        case .codeIsOffOnline: L10n.text("Code mods are off online. Play offline before you answer.")
        case .writeFailed: L10n.text("Your answer couldn't be saved. Try again.")
        }
    }
}
