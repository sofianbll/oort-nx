import XCTest
import ImageIO
import OortLibrary
@testable import NxnativeAdapter

final class PlayersLaunchTests: XCTestCase {
    private let merge = PlayerLaunchEnvironment.mergeKey
    private let join = PlayerLaunchEnvironment.pressToJoinKey
    private let nick = PlayerLaunchEnvironment.nicknameKey
    private let network = NextendoLaunch.networkKey

    private struct Fixture {
        let home: URL
        let id = "0100000000000001"
        let domain = "local.fixture.players"
        var app: URL { home.appendingPathComponent("Fixture.app") }
        var host: URL { HomeMenu.hostExecutable(in: app) }
        var plan: URL { home.appendingPathComponent("players.json") }
        var bundleEnv: URL { app.appendingPathComponent("Contents/Resources/dm/env.txt") }
        var titleEnv: URL { home.appendingPathComponent("Library/Application Support/nxnative/\(id)/env.txt") }
        var info: URL { app.appendingPathComponent("Contents/Info.plist") }

        func write(_ text: String, to url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }

        func writeRules(_ options: [String: [String]], commit: String? = nil) throws {
            var properties: [String: Any] = [
                "CFBundleIdentifier": domain, "CFBundleExecutable": "fixture", "CFBundlePackageType": "APPL",
                "DMTitleID": id,
                "DMSettings": options.map { ["env": $0.key, "values": $0.value] },
            ]
            properties["DMCommit"] = commit
            try FileManager.default.createDirectory(at: info.deletingLastPathComponent(), withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: properties, format: .xml, options: 0).write(to: info)
        }
    }

    private func fixture() throws -> Fixture {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("PlayersLaunch-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: false)
        addTeardownBlock { try FileManager.default.removeItem(at: home) }
        return Fixture(home: home)
    }

    private func run(_ fixture: Fixture, _ plan: PlayerPlan, explicit: [String: String] = [:],
                     choices: SavedChoicesStore = MemorySavedChoices(), profiles: [LocalProfile] = [],
                     features: PlayersLaunch.EngineFeatures = .init(),
                     connected: [ConnectedPlayerController] = [], fingerprints: [String: String] = [:]) -> PlayersLaunch {
        PlayersLaunch.evaluate(plan: plan, app: fixture.app, titleID: fixture.id, home: fixture.home,
                               environment: explicit, savedChoices: choices, profiles: profiles, features: features,
                               connected: connected, fingerprints: fingerprints)
    }

    private func launch(_ fixture: Fixture, players: PlayersLaunch? = nil,
                        explicit: [String: String] = [:]) -> [String: String] {
        let stub = LaunchServiceTests.FakeLauncher()
        LaunchService(launcher: stub).launch(appURL: fixture.app, environment: explicit, players: players) {
            XCTAssertTrue($0.accepted)
        }
        XCTAssertEqual(stub.opened, fixture.app)
        return NSWorkspaceLauncher.gameEnvironment(
            inheriting: ["HOME": fixture.home.path, "TMPDIR": fixture.home.path, "LANG": "fr", merge: "1", join: "1"],
            explicit: stub.environment, suppressInheritedPlayerMode: stub.suppressInheritedPlayerMode)
    }

    func testAbsentUnreadableAndUnusablePlanNeverBlockPlayAndKeepTheLegacyEnvironment() async throws {
        let f = try fixture()
        let library = PlayerPlanLibrary(url: f.plan)
        let explicit = ["HOME": f.home.path, network: "offline"]
        let baseline = launch(f, explicit: explicit)
        XCTAssertEqual(baseline, [
            "HOME": f.home.path, "TMPDIR": f.home.path, "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "fr", "DM_LAUNCHER": "0", network: "offline", merge: "1",
        ])
        func prepare() async -> PlayersLaunch {
            await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id, explicit: explicit, profiles: [])
        }
        let absent = await prepare()
        XCTAssertEqual(absent.status.plan, .absent)
        XCTAssertEqual(launch(f, players: absent, explicit: explicit), baseline)
        try f.write("{", to: f.plan)
        let malformed = await prepare()
        XCTAssertEqual(malformed.status.plan, .unreadable)
        XCTAssertEqual(launch(f, players: malformed, explicit: explicit), baseline)
        let directory = PlayerPlanLibrary(url: f.home)
        let unreadable = await PlayersLaunch.prepare(
            library: directory, app: f.app, titleID: f.id, explicit: explicit, profiles: [])
        XCTAssertEqual(unreadable.status.plan, .unreadable)
        XCTAssertEqual(launch(f, players: unreadable, explicit: explicit), baseline)
    }

    func testEveryStartReadsTheSavedPlanAndOnlyExactInstalledEngineKeysEnableIt() async throws {
        let f = try fixture()
        let library = PlayerPlanLibrary(url: f.plan)
        let explicit = ["HOME": f.home.path]
        func prepare() async -> PlayersLaunch {
            await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id, explicit: explicit, profiles: [])
        }
        try await library.save(.init(mode: .merge))
        try f.write("\0\(join)\0NOT_\(merge)\0\(merge)_SUFFIX\0", to: f.host)
        let unsupported = await prepare()
        XCTAssertEqual(unsupported.status.controllerMode, .unsupportedEngine)
        XCTAssertNil(launch(f, players: unsupported)[merge])
        XCTAssertNil(launch(f, players: unsupported)[join])

        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        let first = await prepare()
        let runningEnvironment = launch(f, players: first)
        XCTAssertEqual(runningEnvironment[merge], "1")
        XCTAssertNil(runningEnvironment[join])
        try await library.save(.init(mode: .pressToJoin))
        let second = await prepare()
        XCTAssertNil(launch(f, players: second)[join], "One controller waits for no press")
        XCTAssertNil(launch(f, players: second)[merge])
        XCTAssertEqual(runningEnvironment[merge], "1") // The earlier child is not reconfigured.
        try await library.save(.init(mode: .inOrder))
        let third = await prepare()
        XCTAssertNil(launch(f, players: third)[merge])
        XCTAssertNil(launch(f, players: third)[join])
        XCTAssertNil(third.status.controllerMode)
    }

    func testBothEnvFilesAndExplicitOrSavedGameOptionsKeepPriority() throws {
        let f = try fixture()
        try f.write("\0\(join)\0\(merge)\0\(nick)\0", to: f.host)
        let profile = LocalProfile(name: "Local name", look: .init(.init()))
        var plan = PlayerPlan(mode: .merge)
        try plan.set(.init(profileID: profile.id), at: 1)
        try f.write(" # \(merge)=1\r\n\t\(join) =\r\n\(network)=offline\r\n", to: f.titleEnv)
        try f.write("\(nick)=Game file name\n\(network)=nextendo\n", to: f.bundleEnv)
        let file = run(f, plan, profiles: [profile])
        XCTAssertEqual(file.status.controllerMode, .environmentFile)
        XCTAssertEqual(file.status.nickname, .environmentFile)
        XCTAssertTrue(file.additions.isEmpty)
        XCTAssertNil(launch(f, players: file)[merge])

        try f.write("\(network)=offline\n", to: f.titleEnv)
        try f.write("\(join)=0\n\(network)=nextendo\n", to: f.bundleEnv)
        let bundled = run(f, plan, profiles: [profile])
        XCTAssertEqual(bundled.additions, [nick: "Local name"])
        XCTAssertEqual(bundled.status.controllerMode, .environmentFile)

        try f.write("# No fixed options\n", to: f.bundleEnv)
        let forced = [join: "0", nick: "Explicit name"]
        let option = run(f, plan, explicit: forced, profiles: [profile])
        XCTAssertEqual(option.status.controllerMode, .gameOption)
        XCTAssertEqual(option.status.nickname, .gameOption)
        XCTAssertEqual(launch(f, players: option, explicit: forced)[join], "0")
        XCTAssertEqual(launch(f, players: option, explicit: forced)[nick], "Explicit name")

        try f.writeRules([join: ["0", "1"], nick: ["Saved name"]])
        let store = MemorySavedChoices()
        try store.set("0", join, domain: f.domain)
        try store.set("Saved name", nick, domain: f.domain)
        let saved = run(f, plan, choices: store, profiles: [profile])
        XCTAssertEqual(saved.status, .init(plan: .active, controllerMode: .gameOption, nickname: .gameOption,
                                           portraits: [1: .unsupportedEngine]))
        XCTAssertTrue(saved.additions.isEmpty)
        let ignored = run(f, plan, explicit: ["DM_SAVED_CHOICES": "0"], choices: store, profiles: [profile])
        XCTAssertEqual(ignored.additions, [merge: "1", nick: "Local name"])
        try store.set("no longer supported", join, domain: f.domain)
        XCTAssertEqual(run(f, plan, choices: store, profiles: [profile]).additions, [merge: "1"])

        let packedTitle = PlayersLaunch.evaluate(plan: plan, app: f.app, titleID: "0100000000000002",
                                                 home: f.home, environment: [:], savedChoices: store, profiles: [profile])
        XCTAssertEqual(packedTitle.status.nickname, .gameOption)
        XCTAssertEqual(packedTitle.additions, [merge: "1"])
    }

    // A mismatched catalog title must not hide the installed game's own controller choice.
    func testReadsEnvForInstalledTitleRatherThanCatalogTitle() throws {
        let f = try fixture()
        try f.writeRules([:])
        try f.write("\0\(merge)\0", to: f.host)
        try f.write("\(merge)=0\n", to: f.titleEnv)
        let catalogTitle = "0100000000000002"
        let catalogEnv = f.titleEnv.deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("\(catalogTitle)/env.txt")
        try f.write("# No controller override\n", to: catalogEnv)

        let players = PlayersLaunch.evaluate(plan: .init(mode: .merge), app: f.app, titleID: catalogTitle,
                                             home: f.home, environment: [:], savedChoices: MemorySavedChoices())
        XCTAssertEqual(players.status.controllerMode, .environmentFile)
        XCTAssertNil(players.additions[merge])
    }

    // A launch using another home must not inherit the first player's controller choice.
    func testReadsEnvFromTheChildsHome() async throws {
        let f = try fixture()
        try f.writeRules([:])
        try f.write("\0\(merge)\0", to: f.host)
        try f.write("\(merge)=0\n", to: f.titleEnv)
        let secondHome = f.home.appendingPathComponent("Second player")
        let secondEnv = secondHome.appendingPathComponent("Library/Application Support/nxnative/\(f.id)/env.txt")
        try f.write("# No controller override\n", to: secondEnv)
        let library = PlayerPlanLibrary(url: f.plan)
        try await library.save(.init(mode: .merge))

        let first = await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id,
                                                explicit: ["HOME": f.home.path], profiles: [])
        XCTAssertEqual(first.status.controllerMode, .environmentFile)
        XCTAssertNil(first.additions[merge])
        let second = await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id,
                                                 explicit: ["HOME": secondHome.path], profiles: [])
        XCTAssertNil(second.status.controllerMode)
        XCTAssertEqual(second.additions[merge], "1")
    }

    func testUnreadableFileNeverAllowsAnInjection() throws {
        let f = try fixture()
        try f.write("\0\(merge)\0", to: f.host)
        try f.write("\(merge)=0", to: f.titleEnv)
        try Data([0xff]).write(to: f.titleEnv)
        let broken = run(f, .init(mode: .merge))
        XCTAssertEqual(broken.status.controllerMode, .environmentFileUnreadable)
        XCTAssertNil(launch(f, players: broken)[merge])
        try f.write("", to: f.titleEnv)
        let empty = run(f, .init(mode: .merge))
        XCTAssertEqual(empty.additions, [merge: "1"])
        try f.write("\(merge)=\u{0301}\n", to: f.titleEnv)
        XCTAssertEqual(run(f, .init(mode: .merge)).status.controllerMode, .environmentFile)
        try f.write(String(repeating: "X", count: 4095), to: f.bundleEnv)
        XCTAssertEqual(run(f, .init(mode: .merge)).status.controllerMode, .environmentFileUnreadable)
    }

    func testNetworkModeAndProfileReasonsDoNotBlockControllerMode() throws {
        let f = try fixture()
        try f.write("\0\(merge)\0\(nick)\0", to: f.host)
        var profile = LocalProfile(name: "Local name", look: .init(.init()))
        var plan = PlayerPlan(mode: .merge)
        try plan.set(.init(profileID: profile.id), at: 1)
        let missing = run(f, plan, explicit: [network: "offline"])
        XCTAssertEqual(missing.status.nickname, .missingProfile)
        XCTAssertEqual(missing.additions, [merge: "1"])
        for mode in ["offline", "ldn", "lan"] {
            XCTAssertEqual(run(f, plan, explicit: [network: mode], profiles: [profile]).additions[nick], "Local name")
        }
        for (mode, reason) in [("nextendo", PlayerLaunchNetworkMode.nextendo), ("auto", .automatic),
                               ("unknown", .automatic), (" offline", .automatic)] {
            let result = run(f, plan, explicit: [network: mode], profiles: [profile])
            XCTAssertEqual(result.status.nickname, .networkMode(reason))
            XCTAssertNil(result.additions[nick])
        }
        try f.write("\(network)=nextendo\n", to: f.titleEnv)
        XCTAssertEqual(run(f, plan, explicit: [network: "offline"], profiles: [profile]).additions[nick], "Local name")
        XCTAssertNil(run(f, plan, profiles: [profile]).additions[nick])
        try f.write("\r\(network)=offline\n", to: f.titleEnv)
        let store = MemorySavedChoices()
        try f.writeRules([network: ["offline", "nextendo"]])
        try store.set("nextendo", network, domain: f.domain)
        XCTAssertEqual(run(f, plan, choices: store, profiles: [profile]).status.nickname, .networkMode(.nextendo))
        try store.set("offline", network, domain: f.domain)
        XCTAssertEqual(run(f, plan, choices: store, profiles: [profile]).additions[nick], "Local name")
        try f.write("\0\(merge)\0", to: f.host)
        XCTAssertEqual(run(f, plan, explicit: [network: "offline"], profiles: [profile]).status.nickname, .unsupportedEngine)
        try f.write("\0\(merge)\0\(nick)\0", to: f.host)
        profile.name = "\0"
        XCTAssertEqual(run(f, plan, explicit: [network: "offline"], profiles: [profile]).status.nickname, .invalidNickname)
    }

    func testLockedProfileNeverBlocksPlayAndPINGrantIsLimitedToCurrentPlan() async throws {
        let f = try fixture()
        let library = PlayerPlanLibrary(url: f.plan)
        try f.write("\0\(merge)\0\(nick)\0", to: f.host)
        var profile = LocalProfile(name: "Private name", look: .init(.init()))
        XCTAssertTrue(profile.setPIN("1234"))
        var plan = PlayerPlan(mode: .merge)
        try plan.set(.init(profileID: profile.id), at: 1)
        try await library.save(plan)
        let explicit = ["HOME": f.home.path, network: "offline"]
        func prepare() async -> PlayersLaunch {
            await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id, explicit: explicit, profiles: [profile])
        }
        let locked = await prepare()
        XCTAssertEqual(locked.status.nickname, .lockedProfile)
        XCTAssertEqual(launch(f, players: locked, explicit: explicit)[merge], "1")
        XCTAssertNil(launch(f, players: locked, explicit: explicit)[nick])
        let rejected = try await library.authorize(profile, pin: "9999", for: plan)
        XCTAssertFalse(rejected)
        let authorized = try await library.authorize(profile, pin: "1234", for: plan)
        XCTAssertTrue(authorized)
        let unlocked = await prepare()
        XCTAssertEqual(launch(f, players: unlocked, explicit: explicit)[nick], "Private name")
        plan.mode = .inOrder
        try await library.save(plan)
        let changed = await prepare()
        XCTAssertEqual(changed.status.nickname, .lockedProfile)
        XCTAssertNil(launch(f, players: changed, explicit: explicit)[nick])
        XCTAssertFalse(try String(contentsOf: f.plan, encoding: .utf8).contains("1234"))
    }

    func testAGuestWhoJoinsDoesNotEndTheCodeOfAnotherPlayer() async throws {
        let f = try fixture(), library = PlayerPlanLibrary(url: f.plan)
        let alex = LocalProfile(name: "Alex", look: .init(.init())), sam = LocalProfile(name: "Sam", look: .init(.init()))
        var camille = LocalProfile(name: "Camille", look: .init(.init()))
        XCTAssertTrue(camille.setPIN("1234"))
        let pads = ["a", "b", "c"].map { ConnectedPlayerController(id: $0, stableID: "hid:\($0)", modelKey: "pad") }
        let two = try XCTUnwrap(PlayerPlan.taking(pads[1], by: camille.id, among: Array(pads.prefix(2)), in: nil, active: alex.id))
        try await library.save(two)
        let authorized = try await library.authorize(camille, pin: "1234", for: two)
        XCTAssertTrue(authorized)
        for (who, unlocked) in [(nil, [camille.id]), (sam.id, [])] as [(UUID?, Set<UUID>)] {
            try await library.save(XCTUnwrap(PlayerPlan.taking(pads[2], by: who, among: pads, in: two, active: alex.id)))
            let now = try await library.launchPlan(profiles: [alex, camille, sam]).unlocked
            XCTAssertEqual(now, unlocked, who == nil ? "A guest" : "Another player")
        }
    }

    /// Settings: the code, then Save, which also writes the controller in the profile.
    func testACodeGivenInSettingsStillCountsOnceTheProfileKnowsItsController() async throws {
        let f = try fixture(), pad = ConnectedPlayerController(id: "pad", stableID: "hid:pad", modelKey: "pad")
        let store = LocalProfileStore(directory: f.home, settings: AppSettings(), name: "Alex")
        var camille = LocalProfile(name: "Camille", look: .init(.init()))
        XCTAssertTrue(camille.setPIN("1234"))
        XCTAssertTrue(store.update(camille))
        camille = store.profiles[1]
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: "hid:pad")), at: 1)
        let grant = try XCTUnwrap(PlayerPlanLibrary.DraftAuthorization(profile: camille, pin: "1234", plan: plan))
        func unlocked() async throws -> Set<UUID> {
            let library = PlayerPlanLibrary(url: f.plan)
            await library.accept([grant], committed: plan, profiles: store.profiles)
            return try await library.launchPlan(profiles: store.profiles, committed: plan).unlocked
        }
        XCTAssertTrue(store.rememberController(pad, for: camille.id, unlockedProfileIDs: [grant.profileID]))
        let known = try await unlocked()
        XCTAssertEqual(known, [camille.id])
        camille = store.profiles[1]
        XCTAssertTrue(camille.setPIN("9999"))
        XCTAssertTrue(store.update(camille))
        let changed = try await unlocked()
        XCTAssertEqual(changed, [], "Another code since")
    }

    func testEngineFingerprintVectorAndDuplicates() throws {
        let hash = try XCTUnwrap(PlayerPadFingerprint.make(transport: "hid", vendor: 0x057e, product: 0x2009,
                                                           serial: "synthetic-pad-A"))
        // Shared vector: nxnative dm/host/tests/t_hid.c, pad_order_hash launch contract.
        XCTAssertEqual(hash, "63175a1f3b3d6edf2eb9f38e9b83ca9f9bda37d1ea527d77af61aeaca0260eaf")
        XCTAssertNotEqual(hash, PlayerPadFingerprint.make(transport: "hid", vendor: 0x057e, product: 0x2009,
                                                            serial: "synthetic-pad-A "))
        XCTAssertNil(PlayerPadFingerprint.make(transport: "hid", vendor: 0, product: 0, serial: "A\0B"))
        XCTAssertNil(PlayerPadFingerprint.make(transport: "hid", vendor: 0, product: 0, serial: String(repeating: "é", count: 256)))
        XCTAssertEqual(PlayerPadFingerprint.unique([(hash, "first", nil)]), ["first": hash])
        XCTAssertTrue(PlayerPadFingerprint.unique([(hash, "first", nil), (hash, nil, nil)]).isEmpty)
        XCTAssertTrue(PlayerPadFingerprint.unique([(hash, "first", nil), ("other", "first", nil)]).isEmpty)
    }

    func testDoubleUsageCountsEachRegistryDeviceOnceButNeverMatchesPhysicalTwins() {
        XCTAssertEqual(PlayerPadFingerprint.unique([("hash", "pad", 42), ("hash", "pad", 42)]), ["pad": "hash"])
        XCTAssertEqual(PlayerPadFingerprint.unique([("hash", "pad", 42), ("hash", "pad", 43)]), [:])
        XCTAssertEqual(PlayerPadFingerprint.unique([("hash", "pad", nil), ("hash", "pad", nil)]), [:])
    }

    func testPlayOnlyUsesWarmedGitProofAndDoesNotReadHIDOnColdLaunch() async throws {
        struct PositiveGit: CommandRunning, Sendable {
            func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                     currentDirectory: URL?) throws -> CommandResult {
                XCTAssertFalse(Thread.isMainThread)
                return .init(status: 0, stdout: "", stderr: "")
            }
        }
        let f = try fixture()
        try f.writeRules([:], commit: "123abcd")
        try f.write("\0DM_PAD_MERGE\0", to: f.host)
        let ancestry = EngineAncestry(runner: PositiveGit(), engineFolder: f.home)
        let library = PlayerPlanLibrary(url: f.plan)
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(controller: .init(stableID: "pad")), at: 3)
        try await library.save(plan)
        func play() async -> PlayersLaunch {
            await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id, explicit: ["HOME": f.home.path],
                                       profiles: [], ancestry: ancestry, liveControllers: {
                XCTFail("Cold Play asked for controller data without cached proof")
                return ([], [:])
            })
        }
        let cold = await play()
        XCTAssertFalse(cold.status.supportsExtendedMerge)
        XCTAssertNil(ancestry.keptAnswer(PlayersLaunch.EngineFeatures.macFix, in: "123abcd") as Bool??)
        _ = await PlayersLaunch.EngineFeatures.installed(in: f.app, ancestry: ancestry)
        // A plan saved when player 3 could take every controller: they all play for player 1.
        try f.write(#"{"version":1,"mode":"merge","mergePlayer":3,"slots":{}}"#, to: f.plan)
        let warmed = await play()
        XCTAssertEqual(warmed.additions, [merge: "1"])
    }

    func testPortraitLeaseIsRetainedByOptionalLaunchAndRetiredOnFailureOrExit() throws {
        let f = try fixture()
        let profile = LocalProfile(name: "Portrait", look: .init(.init()))
        var plan = PlayerPlan()
        try plan.set(.init(profileID: profile.id), at: 1)
        for succeeds in [true, false] {
            let stub = LaunchServiceTests.FakeLauncher()
            stub.shouldSucceed = succeeds
            var payload: PlayersLaunch? = PlayersLaunch.evaluate(
                plan: plan, app: f.app, titleID: f.id, home: f.home, environment: [network: "offline"],
                profiles: [profile], features: .init(images: true), avatarSymbols: ["person.fill"], portraitDirectory: f.home)
            let image = try XCTUnwrap(payload?.additions["DM_USER_1_IMAGE"])
            LaunchService(launcher: stub).launch(appURL: f.app, players: payload) {
                XCTAssertEqual($0.accepted, succeeds)
            }
            payload = nil
            XCTAssertEqual(FileManager.default.fileExists(atPath: image), succeeds)
            if succeeds { try XCTUnwrap(stub.onExit)() }
            XCTAssertFalse(FileManager.default.fileExists(atPath: image))
        }
    }

    func testPreviewDoesNotDecodeThePortraitButLaunchReportsCorruption() throws {
        let f = try fixture()
        let profile = LocalProfile(name: "Broken image", portrait: Data([0, 0, 0]), look: .init(.init()))
        var plan = PlayerPlan()
        try plan.set(.init(profileID: profile.id), at: 1)
        func evaluate(_ directory: URL?) -> PlayersLaunch {
            PlayersLaunch.evaluate(plan: plan, app: f.app, titleID: f.id, home: f.home, environment: [network: "offline"],
                                   profiles: [profile], features: .init(images: true), portraitDirectory: directory)
        }
        XCTAssertNil(evaluate(nil).status.portraits[1], "Preview must not try to decode or encode the image")
        XCTAssertNil(evaluate(nil).additions["DM_USER_1_IMAGE"])
        XCTAssertEqual(evaluate(f.home).status.portraits[1], .invalidPortrait)
    }

    func testNameTruncatesOnlyBetweenWholeCharactersForEveryPlayer() throws {
        let f = try fixture()
        try f.write("\0\(nick)\0", to: f.host)
        let profile = LocalProfile(name: "12345678👨‍👩‍👧‍👦", look: .init(.init()))
        var plan = PlayerPlan()
        for number in [1, 2, 8] { try plan.set(.init(profileID: profile.id), at: number) }
        let result = PlayersLaunch.evaluate(plan: plan, app: f.app, titleID: f.id, home: f.home,
                                            environment: [network: "offline"], profiles: [profile], features: .init(names: true))
        for key in [nick, "DM_USER_2_NAME", "DM_USER_8_NAME"] { XCTAssertEqual(result.additions[key], "12345678") }
    }

    func testPackedCommitMustProveEachFeatureAndTheMacFix() async throws {
        typealias Features = PlayersLaunch.EngineFeatures
        struct Graph: CommandRunning, Sendable {
            let commits: Set<String>
            func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                     currentDirectory: URL?) throws -> CommandResult {
                let status: Int32
                if arguments.suffix(2).last != "123abcd" { status = 128 }
                else { status = commits.contains(arguments[4]) ? 0 : 1 }
                return .init(status: status, stdout: "", stderr: "")
            }
        }
        let f = try fixture()
        try f.write("\0DM_PAD_ORDER\0DM_PAD_MERGE\0DM_USER_%d_NAME\0DM_USER_%d_IMAGE\0", to: f.host)
        let controllerCommits: Set<String> = [Features.orderCommit, Features.mergeCommit]
        func prove(commit: String?, ancestors: Set<String>) async throws -> Features {
            try f.writeRules([:], commit: commit)
            let git = EngineAncestry(runner: Graph(commits: ancestors), engineFolder: f.home)
            return await Features.installed(in: f.app, ancestry: git)
        }
        let accepted = try await prove(commit: "123abcd",
                                       ancestors: controllerCommits.union([Features.macFix, Features.namesCommit]))
        XCTAssertEqual(accepted, .init(order: true, extendedMerge: true, names: true))
        let withoutFix = try await prove(commit: "123abcd", ancestors: controllerCommits.union([Features.imagesCommit]))
        XCTAssertEqual(withoutFix, .init(images: true))
        for commit in ["123abcd+dirty", "123abce", nil] {
            let unknown = try await prove(commit: commit, ancestors: controllerCommits.union([Features.macFix,
                                                    Features.namesCommit, Features.imagesCommit]))
            XCTAssertEqual(unknown, .init())
        }
    }

    func testVerifiedControllerOrderMergeAndGamePriority() throws {
        let f = try fixture()
        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        let hash = String(repeating: "a", count: 64)
        var plan = PlayerPlan(mode: .pressToJoin)
        try plan.set(.init(controller: .init(stableID: "opaque")), at: 3)
        try plan.set(.init(controller: .init(stableID: "other")), at: 5)
        // One the plan does not know is player 1: place 3 stays kept.
        let live = [ConnectedPlayerController(id: "first"), ConnectedPlayerController(id: "connection", stableID: "opaque")]
        func run(_ features: PlayersLaunch.EngineFeatures, options: [String: String] = [:]) -> PlayersLaunch {
            self.run(f, plan, explicit: options, features: features, connected: live, fingerprints: ["opaque": hash])
        }
        let features = PlayersLaunch.EngineFeatures(order: true, extendedMerge: true)
        XCTAssertEqual(run(features).additions, [join: "1", "DM_PAD_ORDER": "3:\(hash)"])
        XCTAssertEqual(run(features).status.controllerOrder, [5: .disconnectedController])
        XCTAssertEqual(run(features, options: [merge: "0"]).additions, [join: "1", "DM_PAD_ORDER": "3:\(hash)"])
        XCTAssertEqual(run(.init()).additions, [join: "1"])
        XCTAssertEqual(run(.init()).status.controllerOrder[3], .unsupportedEngine)
        let explicit = ["DM_PAD_ORDER": "user order"]
        XCTAssertEqual(run(features, options: explicit).additions, [join: "1"])
        XCTAssertEqual(run(features, options: explicit).status.controllerOrder[3], .gameOption)
        plan.mode = .merge
        XCTAssertEqual(run(features).additions, [merge: "1"])
        XCTAssertEqual(run(features, options: [join: "0"]).additions, [merge: "1"])
        XCTAssertEqual(run(features).status.controllerOrder[3], .mergeMode)
        XCTAssertEqual(run(features, options: [merge: "2"]).status.controllerMode, .gameOption)
        XCTAssertTrue(run(features, options: explicit).additions.isEmpty)
        XCTAssertTrue(run(features).status.supportsExtendedMerge)
        XCTAssertEqual(run(.init()).additions, [merge: "1"])
        XCTAssertFalse(run(.init()).status.supportsExtendedMerge)
    }

    private struct EveryCommitGit: CommandRunning, Sendable {
        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult { .init(status: 0, stdout: "", stderr: "") }
    }

    /// The engine's rule for the player number a first press gets (`front_mac.m` `pads_start` and `pad_take`,
    /// `pad_slots.h`): nil when the game does not wait for a press, or when every controller plays for one player.
    private func firstPressGets(_ game: [String: String]) -> Int? {
        guard Int(game[merge] ?? "") ?? 0 == 0, Int(game[join] ?? "") ?? 0 != 0 else { return nil }
        let reserved = (game[PlayersLaunch.orderKey] ?? "").split(separator: ",").compactMap { Int($0.prefix(1)) }
        return (1...8).first { !reserved.contains($0) && !($0 == 1 && game["DM_KBD_PLAYER"] == "own") }
    }

    /// Alex, then Camille, each with a controller the game can recognize.
    private func friends() throws -> (plan: PlayerPlan, pads: [ConnectedPlayerController], profiles: [LocalProfile]) {
        let profiles = ["Alex", "Camille"].map { LocalProfile(name: $0, look: .init(.init())) }
        var plan = PlayerPlan(mode: .inOrder)
        for (index, profile) in profiles.enumerated() {
            try plan.set(.init(profileID: profile.id, controller: .init(stableID: "pad-\(index + 1)")), at: index + 1)
        }
        return (plan, [1, 2].map { .init(id: "\($0)", stableID: "pad-\($0)") }, profiles)
    }

    /// « Alex, press a button first in the game to be player 1. » has to be true whatever the game decides about its
    /// controllers, in its saved choices, its env.txt or its launch options. Nothing is written there.
    func testWithSeveralControllersTheFirstPressIsPlayerOneWhateverTheGameChose() async throws {
        let f = try fixture()
        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        try f.writeRules([join: ["0", "1"], merge: ["1", "3"]])
        let (plan, pads, profiles) = try friends()
        let shown = PlayerPlan.forGame(with: pads, plan: plan, profiles: profiles, active: profiles[0])
        let order = PlayersLaunch.orderKey, held = "1:" + String(repeating: "a", count: 64)
        for choice in [[:], [join: "0"], [join: "1"], [merge: "1"], [merge: "3", join: "0"], [order: held]] {
            for features in [PlayersLaunch.EngineFeatures(), .init(order: true, extendedMerge: true, names: true)] {
                func check(_ place: String, env: String = "", options: [String: String] = [:], choices: MemorySavedChoices = .init()) throws {
                    try f.write(env, to: f.titleEnv)
                    let players = PlayersLaunch.evaluate(plan: shown, app: f.app, titleID: f.id, home: f.home, environment: options,
                                                         savedChoices: choices, profiles: profiles, features: features, overridesGame: true)
                    // As the engine reads them: the launch, then env.txt, then the saved choices (`dm/mac/launcher.c`).
                    let game = launch(f, players: players, explicit: options).merging(choice) { launch, _ in launch }
                    XCTAssertEqual(firstPressGets(game), 1, "\(choice) in \(place)")
                    XCTAssertNil(players.status.controllerMode)
                }
                try check("env.txt", env: choice.map { "\($0.key)=\($0.value)" }.joined(separator: "\n"))
                try check("the launch options", options: choice)
                guard choice[order] == nil else { continue } // Not a setting: the engine never saves it.
                let store = MemorySavedChoices()
                for (key, value) in choice { try store.set(value, key, domain: f.domain) }
                try check("the saved choices", choices: store)
                for (key, value) in choice { XCTAssertEqual(store.value(key, domain: f.domain), value) }
            }
        }
    }

    /// What Oort really hands macOS to open a Switch game, about its controllers, by who is there.
    func testTheGameIsOpenedWaitingForAPressFromTwoControllersOnOfAnyModel() async throws {
        let f = try fixture()
        try f.writeRules([:], commit: "123abcd")
        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        let ancestry = EngineAncestry(runner: EveryCommitGit(), engineFolder: f.home)
        await PlayersLaunch.warmEngine(in: f.app, ancestry: ancestry)
        let (plan, _, profiles) = try friends()
        let library = PlayerPlanLibrary(url: f.plan)
        try await library.save(plan)
        let explicit = ["HOME": f.home.path]
        func opened(_ pads: [ConnectedPlayerController]) async -> [String: String] {
            let shown = pads.count > 1 ? PlayerPlan.forGame(with: pads, plan: plan, profiles: profiles, active: profiles[0]) : nil
            let players = await PlayersLaunch.prepare(
                library: library, app: f.app, titleID: f.id, explicit: explicit, profiles: profiles, ancestry: ancestry,
                liveControllers: { (pads, ["pad-1": "one", "pad-2": "two"]) }, shown: shown)
            return launch(f, players: players, explicit: explicit).filter { $0.key.hasPrefix("DM_PAD_") }
        }
        let one = await opened([.init(id: "1", stableID: "pad-1", modelKey: "pro")])
        XCTAssertEqual(one, [PlayersLaunch.orderKey: "1:one"], "Alone: the saved place, and no press to wait for")
        let models = await opened([.init(id: "1", stableID: "pad-1", modelKey: "pro"), .init(id: "2", stableID: "pad-2", modelKey: "xbox")])
        XCTAssertEqual(models, [join: "1"])
        let sameModel = await opened([.init(id: "1", modelKey: "xbox"), .init(id: "2", modelKey: "xbox")])
        XCTAssertEqual(sameModel, [join: "1"], "Two that macOS cannot tell apart")
    }

    /// One controller starts from the saved plan, and the game's own choices still decide.
    func testOneControllerStartsAsBefore() async throws {
        let f = try fixture()
        try f.writeRules([join: ["0", "1"]], commit: "123abcd")
        try f.write("\0\(join)\0", to: f.host)
        let ancestry = EngineAncestry(runner: EveryCommitGit(), engineFolder: f.home)
        await PlayersLaunch.warmEngine(in: f.app, ancestry: ancestry)
        let (plan, pads, profiles) = try friends()
        let library = PlayerPlanLibrary(url: f.plan)
        func play(_ explicit: [String: String] = [:]) async -> [String: String] {
            await PlayersLaunch.prepare(
                library: library, app: f.app, titleID: f.id, explicit: ["HOME": f.home.path].merging(explicit) { _, new in new },
                profiles: profiles, ancestry: ancestry, liveControllers: { ([pads[0]], ["pad-1": "hash"]) }).additions
        }
        let nothingSaved = await play()
        XCTAssertEqual(nothingSaved, [:])
        try await library.save(plan)
        let saved = await play()
        XCTAssertEqual(saved, [PlayersLaunch.orderKey: "1:hash"])
        // No press to wait for alone: after Reset players, after the switch, or with a mode chosen in 0.6.3.
        let on = try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(true, in: nil))
        for mode in [PlayerPlan(), try XCTUnwrap(PlayerPlan.everyControllerIsPlayerOne(false, in: on))] {
            try await library.save(mode)
            let alone = await play(), chosen = await play([join: "0"])
            XCTAssertEqual(alone, [:])
            XCTAssertEqual(chosen, [:])
        }
    }

    /// One controller: an answer « me » gives the game the name of who uses Oort now, never the one of that day.
    func testOneControllerHasTheNameOfWhoUsesOortNow() async throws {
        let f = try fixture()
        try f.write("\0\(join)\0\(merge)\0\(nick)\0", to: f.host)
        let (_, pads, profiles) = try friends()
        let library = PlayerPlanLibrary(url: f.plan)
        func name(_ active: UUID?, _ pad: ConnectedPlayerController) async -> String? {
            await PlayersLaunch.prepare(library: library, app: f.app, titleID: f.id,
                                        explicit: ["HOME": f.home.path, self.network: "offline"], profiles: profiles,
                                        liveControllers: { ([pad], [:]) }, active: active).additions[nick]
        }
        let (alex, camille) = (profiles[0], profiles[1])
        try await library.save(XCTUnwrap(PlayerPlan.taking(pads[1], by: alex.id, among: pads, in: nil, active: alex.id)))
        for player in [alex, camille] {
            let sent = await name(player.id, pads[1])
            XCTAssertEqual(sent, player.name)
        }
        let nobody = await name(nil, pads[1])
        XCTAssertNil(nobody)
        // Camille was given the first controller: it says nothing of the second one, alone.
        try await library.save(XCTUnwrap(PlayerPlan.taking(pads[0], by: camille.id, among: pads, in: nil, active: alex.id)))
        let hers = await name(alex.id, pads[0]), his = await name(alex.id, pads[1])
        XCTAssertEqual(hers, camille.name)
        XCTAssertNil(his, "As before any answer")
        // Places set in 0.6.3, where Alex is player 1 with the first controller.
        try await library.save(friends().plan)
        for player in [alex, camille] {
            let sent = await name(player.id, pads[0])
            XCTAssertEqual(sent, player.name, "An old plan")
        }
    }

    /// « All controllers on player 1 »: no press is waited for, even when the game asks for one or another player had them.
    func testEveryControllerPlaysForPlayerOneWhateverTheGameChose() throws {
        let f = try fixture()
        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        let old = try JSONDecoder().decode(PlayerPlan.self, from: Data(#"{"version":1,"mode":"merge","mergePlayer":3,"slots":{}}"#.utf8))
        let (_, pads, profiles) = try friends()
        let shown = PlayerPlan.forGame(with: pads, plan: old, profiles: profiles, active: profiles[0])
        for choice in [[:], [join: "1"], [merge: "0"], [merge: "3"]] {
            let players = PlayersLaunch.evaluate(plan: shown, app: f.app, titleID: f.id, home: f.home, environment: choice,
                                                 savedChoices: MemorySavedChoices(), overridesGame: true)
            let game = launch(f, players: players, explicit: choice)
            XCTAssertEqual(game[merge], "1", "\(choice)")
            XCTAssertNil(firstPressGets(game))
        }
    }

    /// A PIN given in Players opens that profile only, for the plan it is in: the players shown before Play neither end it
    /// nor lend it to somebody else.
    func testThePlayersShownBeforePlayKeepThePINGrantToThePlansOwnProfile() async throws {
        let f = try fixture()
        try f.writeRules([:], commit: "123abcd")
        try f.write("", to: f.host)
        let ancestry = EngineAncestry(runner: EveryCommitGit(), engineFolder: f.home)
        await PlayersLaunch.warmEngine(in: f.app, ancestry: ancestry)
        var camille = LocalProfile(name: "Camille", look: .init(.init())), alex = LocalProfile(name: "Alex", look: .init(.init()))
        XCTAssertTrue(camille.setPIN("2468"))
        XCTAssertTrue(alex.setPIN("1357"))
        let profiles = [alex, camille]
        let pads = [ConnectedPlayerController(id: "one", stableID: "pad-one"), ConnectedPlayerController(id: "two", stableID: "pad-two")]
        let library = PlayerPlanLibrary(url: f.plan)
        func start(_ shown: PlayerPlan?) async -> PlayersLaunch {
            await PlayersLaunch.prepare(
                library: library, app: f.app, titleID: f.id, explicit: ["HOME": f.home.path, network: "offline"], profiles: profiles,
                ancestry: ancestry, liveControllers: { (pads, ["pad-one": "a", "pad-two": "b"]) }, shown: shown)
        }
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: "pad-two")), at: 2)
        try await library.save(plan)
        let granted = try await library.authorize(camille, pin: "2468", for: plan)
        XCTAssertTrue(granted)
        for _ in 1...2 { // The grant outlives a launch.
            let players = await start(.forGame(with: pads, plan: plan, profiles: profiles, active: nil))
            XCTAssertEqual(players.additions[PlayersLaunch.nameKey(2)], "Camille")
        }
        var alexToo = plan
        try alexToo.set(.init(profileID: alex.id), at: 2)
        let lent = await start(alexToo)
        XCTAssertNil(lent.additions[PlayersLaunch.nameKey(2)])
        XCTAssertEqual(lent.status.profileNames[2], .lockedProfile, "A PIN is not lent to a profile the saved plan does not have")
        let saved = try await library.launchPlan(profiles: profiles).plan
        XCTAssertEqual(saved, plan)
    }

    func testAPressIsOnlyPromisedWhenTheGameWouldWaitForIt() async throws {
        let f = try fixture()
        func waits(_ options: [String: String] = [:]) async -> Bool {
            await PlayersLaunch.waitsForPress(app: f.app, titleID: f.id,
                                              explicit: ["HOME": f.home.path].merging(options) { _, option in option })
        }
        try f.write("\0\(merge)\0", to: f.host)
        let old = await waits()
        XCTAssertFalse(old, "An engine that does not know the option")
        try f.write("\0\(join)\0\(merge)\0", to: f.host)
        for options in [[:], [join: "0"], [merge: "1"]] {
            let ours = await waits(options)
            XCTAssertTrue(ours, "\(options)")
        }
        try f.write("", to: f.titleEnv)
        try Data([0xff]).write(to: f.titleEnv)
        let unreadable = await waits()
        XCTAssertFalse(unreadable, "Nothing is sent when env.txt cannot be read")
    }

    func testOwnPlayerKeyboardOnlyDisplacesTheFirstController() throws {
        let f = try fixture()
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(controller: .init(stableID: "pad-one")), at: 1)
        try plan.set(.init(controller: .init(stableID: "pad-two")), at: 2)
        let live = [
            ConnectedPlayerController(id: "first", stableID: "pad-one"),
            ConnectedPlayerController(id: "second", stableID: "pad-two"),
        ]
        let first = String(repeating: "a", count: 64)
        let second = String(repeating: "b", count: 64)
        let hashes = ["pad-one": first, "pad-two": second]

        let shared = run(f, plan, features: .init(order: true), connected: live, fingerprints: hashes)
        XCTAssertTrue(shared.status.controllerOrder.isEmpty)
        XCTAssertEqual(shared.additions["DM_PAD_ORDER"], "1:\(first),2:\(second)")

        let explicit = run(f, plan, explicit: ["DM_KBD_PLAYER": "own"],
                           features: .init(order: true), connected: live, fingerprints: hashes)
        XCTAssertEqual(explicit.status.controllerOrder, [1: .incompatibleKeyboardSlot])
        XCTAssertEqual(explicit.additions["DM_PAD_ORDER"], "2:\(second)")

        try f.write("DM_KBD_PLAYER=own\n", to: f.titleEnv)
        let title = run(f, plan, features: .init(order: true), connected: live, fingerprints: hashes)
        XCTAssertEqual(title.status.controllerOrder, [1: .incompatibleKeyboardSlot])
        XCTAssertEqual(title.additions["DM_PAD_ORDER"], "2:\(second)")
    }

    func testSomeoneIsAlwaysPlayerOneWithTheControllersThatAreHere() throws {
        let f = try fixture()
        try f.write("\0\(nick)\0", to: f.host)
        let people = ["Alex", "Camille", "Sam"].map { LocalProfile(name: $0, look: .init(.init())) }
        var plan = PlayerPlan(mode: .inOrder)
        for (index, person) in people.enumerated() {
            try plan.set(.init(profileID: person.id, controller: .init(stableID: "pad-\(index + 1)")), at: index + 1)
        }
        let hashes = ["pad-1": "a", "pad-2": "b", "pad-3": "c"].mapValues { String(repeating: $0, count: 64) }
        func start(_ pads: String..., options: [String: String] = [:]) -> [String: String] {
            run(f, plan, explicit: [network: "offline"].merging(options) { _, new in new }, profiles: people,
                features: .init(order: true, names: true),
                connected: pads.map { .init(id: $0, stableID: $0) }, fingerprints: hashes).additions
        }
        let everyone = start("pad-1", "pad-2", "pad-3")
        XCTAssertEqual(everyone, [nick: "Alex", "DM_USER_2_NAME": "Camille", "DM_USER_3_NAME": "Sam",
                                  "DM_PAD_ORDER": "1:\(hashes["pad-1"]!),2:\(hashes["pad-2"]!),3:\(hashes["pad-3"]!)"])
        // Player 2's controller alone, then players 2 and 3 without player 1: the game seats them from player 1, and
        // nobody gets the name of a place another person may take.
        XCTAssertEqual(start("pad-2"), [nick: "Alex"])
        XCTAssertEqual(start("pad-3", "pad-2"), [nick: "Alex"])
        // Someone else can be player 1, or the keyboard on its own: the places stay.
        XCTAssertEqual(start("pad-2", "new")["DM_PAD_ORDER"], "2:\(hashes["pad-2"]!)")
        XCTAssertEqual(start("pad-2", options: ["DM_KBD_PLAYER": "own"])["DM_PAD_ORDER"], "2:\(hashes["pad-2"]!)")
    }

    func testPortraitsAndNamesHonorEachKeyAndLiveUntilExitOrOpenFailure() throws {
        let f = try fixture()
        try f.write("\0\(nick)\0", to: f.host)
        let first = LocalProfile(name: "First", look: .init(.init()))
        let second = LocalProfile(name: String(repeating: "é", count: 17), look: .init(.init()))
        var locked = LocalProfile(name: "Locked", look: .init(.init()))
        XCTAssertTrue(locked.setPIN("1234"))
        var plan = PlayerPlan(mode: .inOrder)
        for (number, profile) in [(1, first), (2, second), (8, locked)] {
            try plan.set(.init(profileID: profile.id), at: number)
        }
        try f.write("DM_USER_1_IMAGE=/fixture/preferred.jpg", to: f.titleEnv)
        func run(_ mode: String, features: PlayersLaunch.EngineFeatures = .init(names: true, images: true),
                 root: URL? = nil) -> PlayersLaunch {
            PlayersLaunch.evaluate(plan: plan, app: f.app, titleID: f.id, home: f.home,
                                   environment: [network: mode], savedChoices: MemorySavedChoices(),
                                   profiles: [first, second, locked], features: features,
                                   avatarSymbols: ["person.fill"], portraitDirectory: root)
        }
        let old = run("offline", features: .init(), root: f.home)
        XCTAssertEqual(old.additions, [nick: "First"])
        XCTAssertEqual(launch(f, players: old), launch(f, players: run("offline", features: .init(), root: nil)))
        XCTAssertEqual(run("nextendo", root: f.home).additions, [:])
        XCTAssertEqual(run("nextendo").status.portraits[2], .networkMode(.nextendo))
        XCTAssertEqual(run("auto").status.profileNames[2], .networkMode(.automatic))
        let preview = run("lan")
        XCTAssertNil(preview.additions["DM_USER_2_IMAGE"])
        XCTAssertNil(preview.status.portraits[2])
        XCTAssertEqual(run("offline", root: f.home.appendingPathComponent("missing")).status.portraits[2], .portraitExportFailed)
        for success in [true, false] {
            let players = run("offline", root: f.home)
            XCTAssertEqual(players.status.portraits[1], .environmentFile)
            XCTAssertNil(players.status.portraits[2])
            XCTAssertEqual(players.status.portraits[8], .lockedProfile)
            XCTAssertEqual(players.status.profileNames[8], .lockedProfile)
            XCTAssertEqual(players.additions["DM_USER_2_NAME"], String(repeating: "é", count: 16))
            let path = try XCTUnwrap(players.additions["DM_USER_2_IMAGE"])
            let url = URL(fileURLWithPath: path)
            let data = try Data(contentsOf: url)
            XCTAssertTrue(data.starts(with: [0xff, 0xd8]))
            XCTAssertLessThanOrEqual(data.count, 128 * 1024)
            let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual(image.width, 256)
            XCTAssertEqual(image.height, 256)
            let folder = url.deletingLastPathComponent()
            let attributes = try FileManager.default.attributesOfItem(atPath: folder.path)
            XCTAssertEqual(attributes[.posixPermissions] as? Int, 0o700)
            let stub = LaunchServiceTests.FakeLauncher()
            stub.shouldSucceed = success
            LaunchService(launcher: stub).launch(appURL: f.app, environment: [:], homeButton: .auto,
                                                overlay: nil, snapshot: nil, players: players, onExit: nil) {
                XCTAssertEqual($0.accepted, success)
            }
            XCTAssertEqual(stub.environment["DM_USER_2_IMAGE"], path)
            XCTAssertEqual(FileManager.default.fileExists(atPath: path), success)
            if success { try XCTUnwrap(stub.onExit)() }
            XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        }
    }
}
