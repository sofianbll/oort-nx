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
        XCTAssertEqual(launch(f, players: second)[join], "1")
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
        plan.mode = .merge
        try plan.setMergePlayer(3)
        try await library.save(plan)
        let warmed = await play()
        XCTAssertEqual(warmed.additions[merge], "3")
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
        func run(_ features: PlayersLaunch.EngineFeatures, player: Int = 1, options: [String: String] = [:]) -> PlayersLaunch {
            PlayersLaunch.evaluate(plan: plan, app: f.app, titleID: f.id, home: f.home, environment: options,
                                   savedChoices: MemorySavedChoices(), features: features, mergePlayer: player,
                                   connected: live, fingerprints: ["opaque": hash])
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
        XCTAssertEqual(run(features, player: 3).additions, [merge: "3"])
        XCTAssertEqual(run(features, player: 3, options: [join: "0"]).additions, [merge: "3"])
        XCTAssertEqual(run(features, player: 3).status.controllerOrder[3], .mergeMode)
        XCTAssertEqual(run(.init(), player: 3).additions, [merge: "1"])
        XCTAssertEqual(run(.init(), player: 3).status.controllerMode, .unsupportedEngine)
        XCTAssertEqual(run(features, player: 3, options: [merge: "2"]).status.controllerMode, .gameOption)
        XCTAssertTrue(run(features, player: 3, options: explicit).additions.isEmpty)
        XCTAssertEqual(run(features, player: 9).status.controllerMode, .invalidMergePlayer)
        try plan.setMergePlayer(8)
        XCTAssertEqual(run(features).additions, [merge: "8"])
        XCTAssertTrue(run(features).status.supportsExtendedMerge)
        XCTAssertEqual(run(.init()).additions, [merge: "1"])
        XCTAssertFalse(run(.init()).status.supportsExtendedMerge)
    }

    private struct EveryCommitGit: CommandRunning, Sendable {
        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult { .init(status: 0, stdout: "", stderr: "") }
    }

    /// Two controllers, their places traded before Play: the game receives that order, not the order they connected
    /// and not the saved plan.
    func testTheOrderShownBeforePlayReachesTheGame() async throws {
        let f = try fixture()
        try f.writeRules([:], commit: "123abcd")
        try f.write("", to: f.host)
        let ancestry = EngineAncestry(runner: EveryCommitGit(), engineFolder: f.home)
        await PlayersLaunch.warmEngine(in: f.app, ancestry: ancestry)
        let pads = [ConnectedPlayerController(id: "first", stableID: "pad-one"),
                    ConnectedPlayerController(id: "second", stableID: "pad-two")]
        let one = String(repeating: "a", count: 64), two = String(repeating: "b", count: 64)
        let explicit = ["HOME": f.home.path]
        let library = PlayerPlanLibrary(url: f.plan)
        func order(shown: PlayerPlan?) async -> String? {
            let players = await PlayersLaunch.prepare(
                library: library, app: f.app, titleID: f.id, explicit: explicit, profiles: [], ancestry: ancestry,
                liveControllers: { (pads, ["pad-one": one, "pad-two": two]) }, shown: shown)
            return launch(f, players: players, explicit: explicit)[PlayersLaunch.orderKey]
        }
        let connected = ControllerPlayerNumbers.assign(pads, plan: nil)
        XCTAssertEqual(connected, ["first": 1, "second": 2])
        let kept = PlayerPlan.seating(pads, numbers: connected, in: nil)
        let traded = PlayerPlan.seating(pads, numbers: connected, in: nil, trading: (1, 2))
        let nothingShown = await order(shown: nil)
        XCTAssertNil(nothingShown, "Without a plan or a card, Play is as before")
        let asShown = await order(shown: kept)
        XCTAssertEqual(asShown, "1:\(one),2:\(two)")
        let afterTrade = await order(shown: traded)
        XCTAssertEqual(afterTrade, "1:\(two),2:\(one)")
        try await library.save(kept)
        let overSaved = await order(shown: traded)
        XCTAssertEqual(overSaved, "1:\(two),2:\(one)")
        let saved = await order(shown: nil)
        XCTAssertEqual(saved, "1:\(one),2:\(two)", "The order shown is for one launch")
    }

    /// The engine's rule (`dm/host/pad_slots.h`): a controller named in DM_PAD_ORDER has its place, the others take the
    /// lowest free ones as they come, and a keyboard on its own holds the first.
    private func engineSeats(_ order: String?, _ pads: [String], hashes: [String: String], keyboardOwn: Bool) -> [String: Int] {
        let reserved = Dictionary(uniqueKeysWithValues: (order?.split(separator: ",") ?? []).map { (Int($0.prefix(1))!, String($0.dropFirst(2))) })
        var seats: [String: Int] = [:]
        for pad in pads {
            seats[pad] = reserved.first { $0.value == hashes[pad] }?.key ?? (1...8).first {
                reserved[$0] == nil && !seats.values.contains($0) && !(keyboardOwn && $0 == 1)
            }
        }
        return seats
    }

    /// Up to four controllers, recognized or not, with or without a saved plan, as they are and after each trade: the
    /// game seats every controller where the card says, whichever comes first.
    func testTheGameSeatsEveryControllerWhereTheCardShowsIt() throws {
        let f = try fixture()
        let all = (1...4).map { ConnectedPlayerController(id: "\($0)", stableID: "key-\($0)") }
        let hashes = Dictionary(uniqueKeysWithValues: zip(all.map(\.id), ["a", "b", "c", "d"].map { String(repeating: $0, count: 64) }))
        var plan = PlayerPlan(mode: .pressToJoin)
        try plan.set(.init(controller: .init(stableID: "key-2")), at: 1)
        try plan.set(.init(controller: .init(stableID: "key-1")), at: 3)
        try plan.set(.init(controller: .init(stableID: "key-away")), at: 2)
        var checked = 0
        for count in 1...4 {
            let pads = Array(all.prefix(count)), ids = pads.map(\.id)
            for mask in 0..<(1 << count) {
                let recognized = Set(pads.indices.filter { mask & (1 << $0) != 0 }.map { ids[$0] })
                let fingerprints = Dictionary(uniqueKeysWithValues: pads.filter { recognized.contains($0.id) }.map { ($0.stableID!, hashes[$0.id]!) })
                for (saved, keyboardOwn) in [(nil, false), (nil, true), (plan, false), (plan, true)] as [(PlayerPlan?, Bool)] {
                    let shown = PlayerSeating(pads, recognized: recognized, plan: saved, keyboardOwnsPlayerOne: keyboardOwn)
                    let trades = ids.flatMap { one in ids.compactMap { shown.trading(one, with: $0) } }
                    for seating in [shown] + trades {
                        let order = seating.plan.flatMap {
                            run(f, $0, explicit: keyboardOwn ? ["DM_KBD_PLAYER": "own"] : [:], features: .init(order: true),
                                connected: pads, fingerprints: fingerprints).additions[PlayersLaunch.orderKey]
                        }
                        for arrival in [ids, ids.reversed()] {
                            let played = engineSeats(order, arrival, hashes: hashes, keyboardOwn: keyboardOwn)
                            let promised = seating.seats.filter { $0.number != nil }
                            XCTAssertEqual(promised.map { played[$0.controllerID] }, promised.map(\.number), "\(arrival), order \(order ?? "none")")
                            checked += promised.count
                        }
                    }
                }
            }
        }
        XCTAssertGreaterThan(checked, 1000)
    }

    /// A PIN given in Players opens that profile only, for the plan it is in: the order shown before Play neither ends it
    /// nor lends it to somebody else.
    func testATradeBeforePlayKeepsThePINGrantToThePlansOwnProfile() async throws {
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
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: "pad-one")), at: 1)
        try await library.save(plan)
        let granted = try await library.authorize(camille, pin: "2468", for: plan)
        XCTAssertTrue(granted)
        let traded = PlayerSeating(pads, recognized: ["one", "two"], plan: plan).trading("one", with: "two", active: alex.id)?.plan
        for _ in 1...2 { // The grant outlives a launch in another order.
            let players = await start(traded)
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

    func testAnOrderIsOnlyPromisedWhenTheGameWouldPlayWithIt() async throws {
        let f = try fixture()
        try f.writeRules([:], commit: "123abcd")
        try f.write("", to: f.host)
        let ancestry = EngineAncestry(runner: EveryCommitGit(), engineFolder: f.home)
        func keeps(_ options: [String: String] = [:]) async -> Bool {
            await PlayersLaunch.keepsOrder(app: f.app, titleID: f.id,
                                           explicit: ["HOME": f.home.path].merging(options) { _, option in option }, ancestry: ancestry)
        }
        let unproven = await keeps()
        XCTAssertFalse(unproven, "An engine nothing proves yet promises no order")
        await PlayersLaunch.warmEngine(in: f.app, ancestry: ancestry)
        let proven = await keeps()
        XCTAssertTrue(proven)
        let keyboard = await keeps(["DM_KBD_PLAYER": "own"])
        XCTAssertTrue(keyboard, "The keyboard on its own only takes player 1")
        for options in [[PlayersLaunch.orderKey: "1:x"], ["DM_HID_PADS": "0"], [merge: "1"]] {
            let decided = await keeps(options)
            XCTAssertFalse(decided, "\(options)")
        }
        try f.write("\(PlayersLaunch.orderKey)=1:x\n", to: f.titleEnv)
        let file = await keeps()
        XCTAssertFalse(file, "The game's env.txt decides")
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
