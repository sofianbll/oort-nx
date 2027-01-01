import Darwin
import Foundation
import OortLibrary

public struct PlayersLaunchStatus: Equatable, Sendable {
    public enum PlanState: Equatable, Sendable { case absent, unreadable, active }
    public enum Omission: Equatable, Sendable {
        case unsupportedEngine, environmentFileUnreadable, environmentFile, gameOption
        case networkMode(PlayerLaunchNetworkMode), missingProfile, lockedProfile, invalidNickname
        case mergeMode, disconnectedController, unconfirmedController, controllerIdentityUnavailable
        case incompatibleKeyboardSlot, controllerInputDisabled, invalidPortrait, portraitExportFailed
    }

    public let plan: PlanState
    public let controllerMode: Omission?
    public let nickname: Omission?
    public let controllerOrder: [Int: Omission]
    public let profileNames: [Int: Omission]
    public let portraits: [Int: Omission]
    public let supportsExtendedMerge: Bool

    init(plan: PlanState, controllerMode: Omission?, nickname: Omission?,
         controllerOrder: [Int: Omission] = [:], profileNames: [Int: Omission] = [:],
         portraits: [Int: Omission] = [:], supportsExtendedMerge: Bool = false) {
        self.plan = plan
        self.controllerMode = controllerMode
        self.nickname = nickname
        self.controllerOrder = controllerOrder
        self.profileNames = profileNames
        self.portraits = portraits
        self.supportsExtendedMerge = supportsExtendedMerge
    }
}

public struct PlayersLaunch: Sendable {
    static let controllerKeys: Set<String> = [PlayerLaunchEnvironment.pressToJoinKey, PlayerLaunchEnvironment.mergeKey]
    private static let nicknameKey = PlayerLaunchEnvironment.nicknameKey
    static let orderKey = "DM_PAD_ORDER"
    static func nameKey(_ slot: Int) -> String { "DM_USER_\(slot)_NAME" }
    static func imageKey(_ slot: Int) -> String { "DM_USER_\(slot)_IMAGE" }

    struct EngineFeatures: Equatable, Sendable {
        var order = false
        var extendedMerge = false
        var names = false
        var images = false

        static let macFix = "4e48725b0785210ea51186a446c344a3fee04265"
        static let orderCommit = "4c5e76d212a512a7524b6183ba578b18f4c0aece"
        static let mergeCommit = "c77f82a732036858748990f8d048855673a7c3e0"
        static let namesCommit = "3b67ef1f03023507ecf6174add942a4f1f94942b"
        static let imagesCommit = "22143d4e80b29347d056a0868bfec520938ca1c9"

        static func packedCommit(in app: URL) -> String? {
            guard let commit = MacNXNative.embeddedStamp(in: app),
                  commit.utf8.allSatisfy("0123456789abcdefABCDEF".utf8.contains),
                  FileManager.default.isReadableFile(atPath: HomeMenu.hostExecutable(in: app).path)
            else { return nil }
            return commit
        }

        static func cached(in app: URL, ancestry: EngineAncestry?) -> Self {
            guard let ancestry, let commit = packedCommit(in: app) else { return .init() }
            func contains(_ feature: String) -> Bool { (ancestry.keptAnswer(feature, in: commit) ?? nil) == true }
            let fixed = contains(macFix)
            return .init(order: fixed && contains(orderCommit), extendedMerge: fixed && contains(mergeCommit),
                         names: contains(namesCommit), images: contains(imagesCommit))
        }

        static func installed(in app: URL, ancestry: EngineAncestry?) async -> Self {
            guard let ancestry, let commit = packedCommit(in: app) else { return .init() }
            async let fixed = ancestry.answer(macFix, in: commit)
            async let names = ancestry.answer(namesCommit, in: commit)
            async let images = ancestry.answer(imagesCommit, in: commit)
            if await fixed == true {
                async let order = ancestry.answer(orderCommit, in: commit)
                async let merge = ancestry.answer(mergeCommit, in: commit)
                return await .init(order: order == true, extendedMerge: merge == true, names: names == true, images: images == true)
            }
            return await .init(names: names == true, images: images == true)
        }
    }

    public let status: PlayersLaunchStatus
    let additions: [String: String]
    let portraitFiles: PlayerLaunchPortraits?
    package func discardPortraits() { portraitFiles?.clean() }

    public typealias LiveControllers = @MainActor @Sendable () -> (connected: [ConnectedPlayerController],
                                                                  fingerprints: [String: String])

    /// Prepare proof ahead of Play. Unknown ancestry never enables an option.
    public static func warmEngine(in app: URL, ancestry: EngineAncestry) async {
        _ = await EngineFeatures.installed(in: app, ancestry: ancestry)
    }

    private init(plan: PlayersLaunchStatus.PlanState, controllerMode: PlayersLaunchStatus.Omission? = nil,
                 nickname: PlayersLaunchStatus.Omission? = nil, additions: [String: String] = [:],
                 controllerOrder: [Int: PlayersLaunchStatus.Omission] = [:],
                 profileNames: [Int: PlayersLaunchStatus.Omission] = [:],
                 portraits: [Int: PlayersLaunchStatus.Omission] = [:],
                 portraitFiles: PlayerLaunchPortraits? = nil, supportsExtendedMerge: Bool = false) {
        status = .init(plan: plan, controllerMode: controllerMode, nickname: nickname,
                       controllerOrder: controllerOrder, profileNames: profileNames, portraits: portraits,
                       supportsExtendedMerge: supportsExtendedMerge)
        self.additions = additions
        self.portraitFiles = portraitFiles
    }

    /// Whether this game, opened with several controllers, gives player 1 to the first press: Play's own answer. A game
    /// built with an engine too old to wait does not.
    public static func waitsForPress(app: URL, titleID: String, explicit: [String: String]) async -> Bool {
        let plan = PlayerPlan(mode: .pressToJoin)
        // A library of its own: asking never ends a PIN grant. The plan is given, so its file is not read.
        return await prepare(library: PlayerPlanLibrary(url: app), app: app, titleID: titleID, explicit: explicit,
                             profiles: [], committedPlan: plan, shown: plan)
            .additions[PlayerLaunchEnvironment.pressToJoinKey] == "1"
    }

    /// `shown` is for a game opened with several controllers (`PlayerPlan.forGame`): what Oort said before Play. For this
    /// launch only, it takes the place of the saved plan and wins over what the game decides about its controllers.
    /// Without it, one controller starts from the saved plan, for who uses Oort now (`active`).
    public static func prepare(library: PlayerPlanLibrary, app: URL, titleID: String, explicit: [String: String],
                               profiles: [LocalProfile], ancestry: EngineAncestry? = nil,
                               liveControllers: LiveControllers? = nil, avatarSymbols: [String] = [],
                               portraitDirectory: URL? = nil, committedPlan: PlayerPlan? = nil,
                               shown: PlayerPlan? = nil, active: UUID? = nil) async -> Self {
        let snapshot: (plan: PlayerPlan?, unlocked: Set<UUID>)
        do { snapshot = try await library.launchPlan(profiles: profiles, committed: committedPlan) }
        catch { return .init(plan: .unreadable) }
        let features = EngineFeatures.cached(in: app, ancestry: ancestry)
        var saved = snapshot.plan
        // Nobody to tell apart: no press to wait for, whatever mode the plan was saved with.
        if saved?.mode == .pressToJoin { saved?.mode = .inOrder }
        if shown == nil, let one = saved?.slot(1), one.answeredBy != nil || active != nil && one.profileID != active {
            let connected = await liveControllers?().connected ?? []
            saved = saved?.now(active, among: connected,
                               keyboardOwnsPlayerOne: explicit[KeyboardPlays.engineKey] == KeyboardPlays.ownPlayer.engineValue)
        }
        guard let plan = shown ?? saved else { return .init(plan: .absent, supportsExtendedMerge: features.extendedMerge) }
        let environment = NSWorkspaceLauncher.gameEnvironment(
            inheriting: ProcessInfo.processInfo.environment, explicit: explicit, suppressInheritedPlayerMode: true)
        // Use the child's HOME; nxnative derives the per-title env.txt from it, not from the save path.
        let home = environment["HOME"] ?? ""
        guard home.hasPrefix("/") else { return unreadableEnvironment(for: plan, features: features) }
        let live = features.order && plan.mode != .merge && plan.slots.values.contains(where: { $0.controller != nil })
            ? await liveControllers?() : nil
        return evaluate(plan: plan, app: app, titleID: titleID,
                        home: URL(fileURLWithPath: home, isDirectory: true), environment: environment,
                        profiles: profiles, unlocked: snapshot.unlocked, features: features, overridesGame: shown != nil,
                        connected: live?.connected ?? [], fingerprints: live?.fingerprints ?? [:],
                        avatarSymbols: avatarSymbols, portraitDirectory: portraitDirectory)
    }

    static func evaluate(plan: PlayerPlan, app: URL, titleID: String, home: URL, environment: [String: String],
                         savedChoices: SavedChoicesStore = SystemSavedChoices(),
                         profiles: [LocalProfile] = [], unlocked: Set<UUID> = [],
                         features: EngineFeatures = .init(), overridesGame: Bool = false,
                         connected: [ConnectedPlayerController] = [], fingerprints: [String: String] = [:],
                         avatarSymbols: [String] = [], portraitDirectory: URL? = nil) -> Self {
        let access = plan.slot(1)?.profileAccess(in: profiles, unlockedProfileIDs: unlocked)
        let info = ImportService.info(at: app)
        let installedTitle = (info?["DMTitleID"] as? String) ?? titleID
        let fileValues: [String: String]
        do {
            let hex = "0123456789abcdefABCDEF".utf8
            guard installedTitle.utf8.count == 16, installedTitle.utf8.allSatisfy(hex.contains) else {
                return unreadableEnvironment(for: plan, features: features)
            }
            let title = home.appendingPathComponent("Library/Application Support/nxnative")
                .appendingPathComponent(installedTitle).appendingPathComponent("env.txt")
            let bundled = app.appendingPathComponent("Contents/Resources/dm/env.txt")
            fileValues = try readEnv(title).merging(readEnv(bundled)) { title, _ in title }
        } catch {
            return unreadableEnvironment(for: plan, features: features)
        }

        let rules = (info?["DMSettings"] as? [Any] ?? []).compactMap { $0 as? [String: Any] }
        func saved(_ key: String) -> String? {
            guard (environment["DM_SAVED_CHOICES"] ?? fileValues["DM_SAVED_CHOICES"]) != "0",
                  let domain = info?["CFBundleIdentifier"] as? String, !domain.isEmpty,
                  let rule = rules.first(where: { $0["env"] as? String == key }),
                  let value = savedChoices.value(key, domain: domain), value.utf8.count < 256,
                  !value.utf8.contains(0) else { return nil }
            if let values = rule["values"] as? [Any] {
                return values.contains { ($0 as? String) == value } ? value : nil
            }
            guard let min = rule["min"] as? Double, let max = rule["max"] as? Double,
                  let number = LauncherSetting.number(value), number >= min, number <= max else { return nil }
            return value
        }
        let fileKeys = Set(fileValues.keys)
        func game(_ key: String) -> String? { environment[key] ?? fileValues[key] ?? saved(key) }
        // The engine takes a value of the launch before env.txt and the game's saved choices (`dm/mac/launcher.c`).
        let overridden = overridesGame ? controllerKeys.union([orderKey]) : []
        func blocked(_ key: String) -> PlayersLaunchStatus.Omission? {
            if overridden.contains(key) { return nil }
            if fileKeys.contains(key) { return .environmentFile }
            if environment[key] != nil || saved(key) != nil { return .gameOption }
            return nil
        }
        func effective(_ key: String) -> String? { overridden.contains(key) ? nil : game(key) }
        let existing = Set(controllerKeys.union([nicknameKey]).filter { blocked($0) != nil })
        let network = networkMode(effective(NextendoLaunch.networkKey))
        let capabilities = capabilities(in: app)
        let mergeKey = PlayerLaunchEnvironment.mergeKey, joinKey = PlayerLaunchEnvironment.pressToJoinKey
        let mergeEnabled = effective(mergeKey).map { strtol($0, nil, 10) != 0 } ?? false
        let joinEnabled = effective(joinKey).map { atoi($0) != 0 } ?? false
        var additions = PlayerLaunchEnvironment.values(
            plan: plan, capabilities: capabilities, networkMode: network,
            envFileKeys: existing, profiles: profiles, unlockedProfileIDs: unlocked)

        let controllerOverride: PlayersLaunchStatus.Omission?
        if features.order || features.extendedMerge {
            switch plan.mode {
            case .merge:
                controllerOverride = blocked(mergeKey) ?? (joinEnabled ? blocked(joinKey) : nil) ??
                    (features.order && effective(orderKey)?.isEmpty == false ? blocked(orderKey) : nil)
            case .pressToJoin:
                controllerOverride = blocked(joinKey) ?? (mergeEnabled ? blocked(mergeKey) : nil)
            case .inOrder:
                controllerOverride = (joinEnabled ? blocked(joinKey) : nil) ?? (mergeEnabled ? blocked(mergeKey) : nil)
            }
        } else if !overridesGame, !fileKeys.isDisjoint(with: controllerKeys) {
            controllerOverride = .environmentFile
        } else {
            controllerOverride = existing.isDisjoint(with: controllerKeys) ? nil : .gameOption
        }
        let controller: PlayersLaunchStatus.Omission?
        if let controllerOverride { controller = controllerOverride }
        else if (plan.mode == .merge && !capabilities.merge && !features.extendedMerge) ||
                    (plan.mode == .pressToJoin && !capabilities.pressToJoin) {
            controller = .unsupportedEngine
        } else { controller = nil }
        if plan.mode == .merge {
            // Always player 1, even for a plan saved when another player could take them all.
            additions[mergeKey] = controller == nil ? "1" : nil
        } else if plan.mode == .pressToJoin {
            additions[joinKey] = controller == nil ? "1" : nil
        }
        if overridden.contains(joinKey), additions[joinKey] != nil {
            // Either would take the first press its place: the engine ignores the wait when it merges, and an order says
            // who sits where. An empty order is none (`pad_order_parse`).
            for (key, off) in [(mergeKey, "0"), (orderKey, "")] where game(key)?.isEmpty == false { additions[key] = off }
        }

        let nickname: PlayersLaunchStatus.Omission?
        switch access {
        case nil, .guest: nickname = nil
        case .missing: nickname = .missingProfile
        case .locked: nickname = .lockedProfile
        case .ready:
            if let reason = blocked(nicknameKey) { nickname = reason }
            else if !capabilities.nickname { nickname = .unsupportedEngine }
            else if network != .offline && network != .local { nickname = .networkMode(network) }
            else { nickname = additions[nicknameKey] == nil ? .invalidNickname : nil }
        }
        var order: [Int: PlayersLaunchStatus.Omission] = [:]
        var reservations: [String] = []
        let resolved = plan.resolveControllers(connected)
        // A place that waits for player 1 sends nothing: not its order, nor a name another person would carry.
        let seated = plan.inEffect(for: connected, keyboardOwnsPlayerOne: effective("DM_KBD_PLAYER") == "own")
        let liveIDs = Dictionary(grouping: connected, by: \.id)
        let rawHIDDisabled = effective("DM_HID_PADS").map { atoi($0) == 0 } ?? false
        for number in plan.slots.keys.sorted() where plan.slot(number)?.controller != nil {
            if let reason = blocked(orderKey) { order[number] = reason }
            else if plan.mode == .merge || mergeEnabled {
                order[number] = .mergeMode
            } else if !features.order { order[number] = .unsupportedEngine }
            else if rawHIDDisabled { order[number] = .controllerInputDisabled }
            else if number == 1 && effective("DM_KBD_PLAYER") == "own" { order[number] = .incompatibleKeyboardSlot }
            else {
                switch resolved.slots[number] {
                case .connected(let id):
                    if let stable = liveIDs[id]?.first?.stableID, let hash = fingerprints[stable] {
                        if seated.slot(number) == plan.slot(number) { reservations.append("\(number):\(hash)") }
                    } else { order[number] = .controllerIdentityUnavailable }
                case .needsConfirmation: order[number] = .unconfirmedController
                default: order[number] = .disconnectedController
                }
            }
        }
        if !reservations.isEmpty { additions[orderKey] = reservations.joined(separator: ",") }

        var names: [Int: PlayersLaunchStatus.Omission] = [:]
        var portraits: [Int: PlayersLaunchStatus.Omission] = [:]
        var files: PlayerLaunchPortraits?
        for (number, slot) in plan.slots where slot.profileID != nil {
            func unavailable(_ key: String, supported: Bool) -> PlayersLaunchStatus.Omission? {
                if let reason = blocked(key) { return reason }
                if !supported { return .unsupportedEngine }
                if network != .offline && network != .local { return .networkMode(network) }
                return nil
            }
            switch slot.profileAccess(in: profiles, unlockedProfileIDs: unlocked) {
            case .missing:
                if number != 1 { names[number] = .missingProfile }
                portraits[number] = .missingProfile
            case .locked:
                if number != 1 { names[number] = .lockedProfile }
                portraits[number] = .lockedProfile
            case let .ready(profile):
                if number != 1 {
                    let key = nameKey(number)
                    if let reason = unavailable(key, supported: features.names) { names[number] = reason }
                    else if let name = PlayerLaunchEnvironment.wireName(profile.name) {
                        if seated.slot(number) == plan.slot(number) { additions[key] = name }
                    }
                    else { names[number] = .invalidNickname }
                }
                let key = imageKey(number)
                if let reason = unavailable(key, supported: features.images) { portraits[number] = reason }
                else if let root = portraitDirectory, seated.slot(number) == plan.slot(number) {
                    if let jpeg = PlayerLaunchPortraits.jpeg(profile: profile, symbols: avatarSymbols) {
                        do {
                            if files == nil { files = try PlayerLaunchPortraits(in: root) }
                            additions[key] = try files?.write(jpeg, player: number)
                        } catch { portraits[number] = .portraitExportFailed }
                    } else { portraits[number] = .invalidPortrait }
                }
            case .guest: break
            }
        }
        return .init(plan: .active, controllerMode: controller, nickname: nickname, additions: additions,
                     controllerOrder: order, profileNames: names, portraits: portraits, portraitFiles: files,
                     supportsExtendedMerge: features.extendedMerge)
    }

    private static func unreadableEnvironment(for plan: PlayerPlan, features: EngineFeatures) -> Self {
        let profiles = plan.slots.filter { $0.value.profileID != nil }.mapValues { _ in PlayersLaunchStatus.Omission.environmentFileUnreadable }
        let controllers = plan.slots.filter { $0.value.controller != nil }.mapValues { _ in PlayersLaunchStatus.Omission.environmentFileUnreadable }
        return .init(plan: .active, controllerMode: .environmentFileUnreadable, nickname: profiles[1],
                     controllerOrder: controllers, profileNames: profiles.filter { $0.key != 1 }, portraits: profiles,
                     supportsExtendedMerge: features.extendedMerge)
    }

    private static func networkMode(_ value: String?) -> PlayerLaunchNetworkMode {
        switch value {
        case "offline": return .offline
        case "ldn", "lan": return .local
        case "nextendo": return .nextendo
        default: return .automatic
        }
    }

    private static func capabilities(in app: URL) -> PlayerLaunchCapabilities {
        guard let host = try? Data(contentsOf: HomeMenu.hostExecutable(in: app), options: [.mappedIfSafe]) else {
            return .init()
        }
        func supports(_ key: String) -> Bool {
            host.range(of: Data("\0\(key)\0".utf8)) != nil || host.starts(with: Data("\(key)\0".utf8))
        }
        return .init(pressToJoin: supports(PlayerLaunchEnvironment.pressToJoinKey),
                     merge: supports(PlayerLaunchEnvironment.mergeKey), nickname: supports(nicknameKey))
    }

    private static func readEnv(_ url: URL) throws -> [String: String] {
        let fd = open(url.path, O_RDONLY | O_NONBLOCK | O_CLOEXEC)
        if fd == -1, errno == ENOENT { return [:] }
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        var info = stat()
        let limit = 1_048_576
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_size <= limit else {
            // shortcut: ignore the plan for unusual files rather than guessing at nxnative's input.
            throw CocoaError(.fileReadCorruptFile)
        }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count == info.st_size, String(data: data, encoding: .utf8) != nil, !data.contains(0) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let spaces = CharacterSet(charactersIn: " \t")
        var values: [String: String] = [:]
        for bytes in data.split(separator: 10) {
            guard bytes.count < 4095 else { throw CocoaError(.fileReadCorruptFile) }
            let line = bytes.drop(while: { $0 == 32 || $0 == 9 })
            guard line.first != 35, let equals = line.firstIndex(of: 61), equals != line.startIndex else { continue }
            let key = String(decoding: line[..<equals], as: UTF8.self).trimmingCharacters(in: spaces)
            let value = line[(equals + 1)...]
            let end = value.lastIndex(where: { $0 != 32 && $0 != 9 && $0 != 13 }).map { $0 + 1 } ?? value.startIndex
            if values[key] == nil { values[key] = String(decoding: value[..<end], as: UTF8.self) }
        }
        return values
    }
}
