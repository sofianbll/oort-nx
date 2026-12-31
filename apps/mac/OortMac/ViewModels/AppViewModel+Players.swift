import Combine
import Foundation
import GameController
import OortLibrary
import NxnativeAdapter

extension AppViewModel {
    private static let playerPlanLibrary = PlayerPlanLibrary(
        url: AppData.supportRoot.appendingPathComponent("players.json"))
    // The launch probe gives both: no controller, no engine checkout.
    @MainActor static var playerEngineProofs: [String: EngineAncestry] = [:]
    @MainActor static var playerPads = PlayerLaunchPadCache()

    @MainActor private static func playerEngineProof(for path: String) -> EngineAncestry? {
        guard !path.isEmpty else { return nil }
        if let kept = playerEngineProofs[path] { return kept }
        let proof = EngineAncestry(runner: SystemCommandRunner(), engineFolder: URL(fileURLWithPath: path))
        playerEngineProofs[path] = proof
        return proof
    }

    static func warmPlayerEngines(_ apps: [URL], path: String) async {
        guard !Task.isCancelled, let proof = await playerEngineProof(for: path) else { return }
        for app in apps {
            guard !Task.isCancelled else { return }
            await PlayersLaunch.warmEngine(in: app, ancestry: proof)
        }
    }

    @MainActor func watchPlayerPads() {
        Self.playerPads.watch(GameControllerService.shared.$connectedControllers)
        ControllerPlayerLights.shared.watch(GameControllerService.shared, games: $runningGameCount)
        refreshPlayerLights()
    }

    /// The lights follow the saved plan; an unreadable one leaves the controllers in the order they connected.
    @MainActor func refreshPlayerLights() {
        Task { @MainActor in
            // ignored: an unreadable plan is said where it is edited (Players); the lights fall back to the order.
            ControllerPlayerLights.shared.plan = try? await readPlayerPlan()
        }
    }

    @MainActor func readPlayerPlan() async throws -> PlayerPlan? {
        try await Self.playerPlanLibrary.load(committed: settingsStore?.settings.launcherChoices.players)
    }

    @MainActor func savePlayerPlan(_ plan: PlayerPlan) async throws {
        if let store = settingsStore, store.settings.launcherChoices.players != nil {
            var change = AppSettingsDraft(store.settings, fields: [
                .init("playerPlan", \.launcherChoices.players) { _ in "" }
            ])
            change.values.launcherChoices.players = plan
            try store.commit(change)
            _ = try await Self.playerPlanLibrary.load(committed: plan)
        } else {
            try await Self.playerPlanLibrary.save(plan)
        }
        ControllerPlayerLights.shared.plan = plan
    }

    @MainActor func unlockPlayerProfile(_ id: UUID, pin: String, for plan: PlayerPlan) async throws -> Bool {
        guard let profile = playerProfiles.first(where: { $0.id == id }) else { return false }
        return try await Self.playerPlanLibrary.authorize(profile, pin: pin, for: plan,
                                                          committed: settingsStore?.settings.launcherChoices.players)
    }

    @MainActor var controllerQuestionSource: ControllerQuestionModel.Source {
        .init(read: { [weak self] in try await self?.readPlayerPlan() },
              write: { [weak self] in try await self?.savePlayerPlan($0) },
              unlock: { [weak self] in try await self?.unlockPlayerProfile($0, pin: $1, for: $2) == true },
              // Even after a refused write: it keeps its players, and only another try can succeed.
              profiles: { [weak self] in self?.localProfiles },
              asks: { [weak self] in self?.settingsStore?.settings.askWhoIsPlaying == .severalControllers },
              keyboardOwnsPlayerOne: { [weak self] in self?.settingsStore?.settings.keyboardPlays == .ownPlayer })
    }

    @MainActor func acceptPlayerDraftGrants(_ grants: [PlayerPlanLibrary.DraftAuthorization], plan: PlayerPlan) async {
        guard settingsStore?.settings.launcherChoices.players == plan else { return }
        await Self.playerPlanLibrary.accept(grants, committed: plan, profiles: playerProfiles)
    }

    /// Before a game with two controllers or more: who plays which place, and the way to change it for this game. The
    /// answer resumes the same Play gesture with the order shown and its lines; without a card, it resumes at once with
    /// neither.
    @MainActor func showsPlayers(before game: PortedGame,
                                 launch: @escaping @MainActor (PlayRefusal?, PlayerPlan?, [PlayersBeforePlayModel.Line]?) -> Void) -> Bool {
        guard connectedControllers().count > 1, let titleID = game.titleId else { return false }
        launchingGameId = game.id
        Task { @MainActor [weak self] in
            guard let self else { return }
            @MainActor func answer(_ refusal: PlayRefusal?, _ plan: PlayerPlan?, _ lines: [PlayersBeforePlayModel.Line]?) {
                launchCard = nil
                launchingGameId = nil
                launch(refusal, plan, lines)
                if launchingGameId == nil { presentAfterLaunchNotice() }
            }
            let saved: PlayerPlan?
            do { saved = try await readPlayerPlan() }
            catch { return answer(nil, nil, nil) } // ignored: said where the plan is edited; the game starts without it
            let environment = playerEnvironment(for: game)
            let keepsOrder = await PlayersLaunch.keepsOrder(app: game.url, titleID: titleID, explicit: environment,
                                                            ancestry: Self.playerEngineProof(for: setup.nxnativePath))
            // With every controller on one player, there is no order to show.
            guard saved?.mode != .merge, connectedControllers().count > 1 else { return answer(nil, nil, nil) }
            let card = PlayersBeforePlayModel(
                gameName: game.name, plan: saved,
                keyboardOwnsPlayerOne: environment[KeyboardPlays.engineKey] == KeyboardPlays.ownPlayer.engineValue,
                profiles: playerProfiles, active: playerProfiles.isEmpty ? nil : localProfiles?.active,
                pads: connectedControllers(),
                recognized: { keepsOrder ? Self.playerPads.recognized($0) : [] },
                answer: { choice in
                    // The lights go back to the saved plan; in the game, the engine has them.
                    self.refreshPlayerLights()
                    switch choice {
                    case .play(let plan, let lines): answer(nil, plan, lines)
                    case .back: answer(.notStarted, nil, nil)
                    }
                })
            card.follow(GameControllerService.shared.$connectedControllers, scans: Self.playerPads.scanned) {
                ControllerPlayerLights.shared.plan = $0
            }
            launchCard = card
        }
        return true
    }

    /// The choices the game starts with that decide on its players.
    @MainActor private func playerEnvironment(for game: PortedGame) -> [String: String] {
        var explicit = playProfile.isGuest ? NextendoLaunch.guestEnvironment() :
            runtimeSettings.gameSettings(for: game)?.multiplayerLaunch(
                settings: settingsStore?.settings ?? AppSettings(), adapters: .current()).environment ?? [:]
        // As at Play: the player's keyboard choice, unless the game has its own.
        if explicit[KeyboardPlays.engineKey] == nil {
            explicit[KeyboardPlays.engineKey] = settingsStore?.settings.keyboardPlays.engineValue
        }
        return explicit
    }

    @MainActor func playerLaunchStatus(for game: PortedGame) async -> PlayersLaunchStatus? {
        guard let titleID = game.titleId, !titleID.isEmpty else { return nil }
        return await preparePlayers(for: game, titleID: titleID, environment: playerEnvironment(for: game), preview: true).status
    }

    /// `shown` is the order seen before Play, for this launch only. Alone since, a controller is not left at the place a
    /// trade gave it: nobody would be player 1.
    @MainActor func preparePlayers(for game: PortedGame, titleID: String, environment: [String: String],
                                   mergePlayer: Int = 1, preview: Bool = false, shown: PlayerPlan? = nil) async -> PlayersLaunch {
        let path = setup.nxnativePath
        let ancestry = Self.playerEngineProof(for: path)
        if preview, let ancestry {
            await PlayersLaunch.warmEngine(in: game.url, ancestry: ancestry)
        } else if let ancestry {
            // A new or replaced bundle may not be in the startup warm-up yet. Never wait on Play.
            let app = game.url
            Task.detached(priority: .utility) { await PlayersLaunch.warmEngine(in: app, ancestry: ancestry) }
        }
        let controllers = connectedControllers
        return await PlayersLaunch.prepare(
            library: Self.playerPlanLibrary, app: game.url, titleID: titleID, explicit: environment,
            profiles: playerProfiles, ancestry: ancestry, mergePlayer: mergePlayer, liveControllers: {
                Self.playerPads.snapshot(controllers())
            }, avatarSymbols: ProfilePortrait.symbols, portraitDirectory: preview ? nil : FileManager.default.temporaryDirectory,
            committedPlan: settingsStore?.settings.launcherChoices.players,
            shown: connectedControllers().count > 1 ? shown : nil)
    }

    @MainActor private var playerProfiles: [LocalProfile] {
        guard let localProfiles, !localProfiles.failed else { return [] }
        return localProfiles.profiles
    }

    /// The first press of a controller whose Home button macOS keeps. The override is set in System Settings, where a
    /// controller does nothing: the notice says the path and that a mouse or a keyboard is needed there. Without a way
    /// to open System Settings, it only says the path.
    func showHomeButtonNotice(canOpenSettings: Bool, openSettings: @escaping () -> Void) {
        showSettingsNotice(title: L10n.text("Home opens the Apple overlay"),
                           message: L10n.text("To use the Home button in Oort NX, open System Settings › Game Controllers, choose your controller, then add Oort NX to Home Button Overrides. You will need a mouse or a keyboard there."),
                           actionTitle: "Open System Settings", cancelTitle: canOpenSettings ? "Keep Apple’s action" : "OK",
                           retry: canOpenSettings ? openSettings : nil)
    }
}

/// Main reads only the roster and the published hashes. A scan that a newer roster overtook is dropped.
@MainActor final class PlayerLaunchPadCache {
    /// A scan ended: the game may recognize more controllers than before.
    let scanned = PassthroughSubject<Void, Never>()
    private let scan: @MainActor () async -> [String: String]
    private var watch: AnyCancellable?
    private var signature: [ConnectedPlayerController] = []
    private var fingerprints: [String: String] = [:]
    private var scanning: Task<Void, Never>?
    private var revision = 0

    /// `scan` gives the hash of each controller the game reads itself, by stable identity.
    init(scan: @escaping @MainActor () async -> [String: String] = PlayerLaunchPadCache.liveHID) { self.scan = scan }

    func watch(_ controllers: some Publisher<[ConnectedController], Never>) {
        guard watch == nil else { return }
        watch = controllers.sink { [weak self] in self?.update($0) }
    }

    func snapshot(_ controllers: [ConnectedController]) -> ([ConnectedPlayerController], [String: String]) {
        (observations(controllers), fingerprints)
    }

    /// The controllers the game will tell apart, by id.
    func recognized(_ controllers: [ConnectedController]) -> Set<String> {
        Set(controllers.filter { $0.stableID.flatMap { fingerprints[$0] } != nil }.map(\.id))
    }

    private func observations(_ controllers: [ConnectedController]) -> [ConnectedPlayerController] {
        controllers.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
    }

    private func update(_ controllers: [ConnectedController]) {
        let next = observations(controllers)
        guard next != signature else { return }
        signature = next
        // One still here keeps its hash, which its identity decides: only a new one waits for the scan.
        let here = Set(next.compactMap(\.stableID))
        fingerprints = fingerprints.filter { here.contains($0.key) }
        scanning?.cancel()
        revision += 1
        guard !here.isEmpty else { return }
        let ticket = revision
        scanning = Task(priority: .utility) { [weak self, scan] in
            let result = await scan()
            guard let self, !Task.isCancelled, revision == ticket else { return }
            fingerprints = result
            scanned.send()
        }
    }

    private static func liveHID() async -> [String: String] {
        let names = Set(GCController.controllers().filter { $0.extendedGamepad != nil }.compactMap(\.vendorName))
        let salt = ControllerHardwareID.installationSalt
        return await Task.detached(priority: .utility) {
            PlayerPadFingerprint.liveHID(gameControllerNames: names) { serial, vendor, product in
                ControllerHardwareID.make(serial: serial, bluetoothAddress: nil, vendor: vendor, product: product, salt: salt)
            }
        }.value
    }
}
