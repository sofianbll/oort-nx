import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class PortingFailureReasonTests: XCTestCase {
    /// One real line per table row, as the pinned engine prints it ("[RED] " + its BuildError text).
    static let engineLines: [(id: String, kind: PortingFailureReason.Kind, line: String)] = [
        ("rosetta.intel", .rosetta, "[RED] this Python (/usr/local/bin/python3) is an Intel one running under Rosetta, and the tools it starts would run as Intel code too: run the script with an arm64 Python"),
        ("translator.run", .translator, "[RED] the shader translator does not run (exit code 1): /x/dmsh_xlate is the committed native executable; check out the repository again if it is missing or damaged"),
        ("translator.start", .translator, "[RED] the shader translator does not start ([Errno 2] No such file): /x/translator"),
        ("zbic.missing", .zbic, "[RED] main: ZBIC (zstd) segments need the zbic package (python3 -m pip install zbic)"),
        ("clt.selected", .cltSelected, "[RED] the selected developer folder is the Command Line Tools (/Library/Developer/CommandLineTools), which have no iOS SDK"),
        ("metal.other", .otherMetal, "[RED] this Mac's Metal compiler is not the one the shaders were tested with (dm/gfx/tools/dmsh_chain.lock): 32023.999"),
        ("shaders.regression", .shaderRegression, "[RED] 12 shaders that translated in b-abc fail in b-def: a change to the translation chain broke them"),
        ("nsp.damaged", .damagedNSP, "[RED] 3 files fail the NCA's hash check (an incomplete copy or a broken download); copy or download it again, or pass --allow-damaged"),
        ("nsp.tables", .damagedNSP, "[RED] the NSP is damaged: a filesystem's own tables fail the NCA's hash check, so --allow-damaged cannot read it either: an incomplete copy or a broken download, which a SHA-256 of each NCA shows (its file name is the hash's first 16 bytes); copy or download it again"),
        ("nsp.truncated", .damagedNSP, "[RED] truncated PFS0 header: Example.nsp"),
        ("files.format", .damagedNSP, "[RED] base: 3 file(s) whose bytes do not start as their names promise (a .zs file that is not a zstd stream), so the game files are damaged:\n  Model/a.zs (12,288 bytes, starts 00000000)\nPack again from a good copy of the game (--allow-damaged packs these files as they are)"),
        // Issue #20 (Pokémon Legends: Arceus 1.1.1, the version its profile registers), as the JSON progress carries it.
        ("shaders.profile", .unknown, #"[RED] the split shader tables differ from game profile 01001F5010DFA000's:\nshader_map.tsv: 36 row(s) only in the profile, 36 only in the split\nEither these game files are not the versions the profile registers, or shader_split.py now reads them differently and the profile's tables were not split again (the split's tables: /x/tables)"#),
        ("files.version", .unknown, "[RED] no NSP for update v655360 (the game profile needs these versions: v0, v655360)"),
        ("language.missing", .unknown, "[RED] the game has no ja (Japanese); its languages: en-US (American English), fr (French) (--language / LANGUAGE)"),
        ("arm32.program", .a32Program, "[RED] Mario Kart 8 Deluxe v0 (1.0.0) is a 32-bit ARM program, which nxnative does not run"),
        ("keys.missing", .keys, "[RED] no such file: /Users/x/prod.keys"),
        ("keys.tooOld", .keysTooOld, "[RED] Example.nsp: prod.keys has no key_area_key_application_14 (master key 14, which came with firmware 21.0.0): the keys are older than the game; dump prod.keys again from a console on firmware 21.0.0 or later"),
        ("keys.ticket", .keys, "[RED] Example.nsp: no title key for rights ID 00000000000000000000000000000000: the package has no common ticket for it"),
        ("games.several", .severalGames, "[RED] more than one game in the folder, keep one game per folder: 0100000000010000, 0100000000020000"),
        ("games.noTitleID", .noTitleID, "[RED] no game package with a readable content meta in /Users/x/Games/Foo"),
        ("disk.low", .diskFull, "[RED] less than 40 GB free on the volume of /Users/x/work"),
        ("disk.app", .diskFull, "the app needs 12.4 GB on the volume of /Users/x/Temp (no APFS clones from the build there) and 13.1 GB are free"),
        ("disk.full", .diskFull, "OSError: [Errno 28] No space left on device"),
        ("icloud.detritus", .cloudFolder, "x.app: resource fork, Finder information, or similar detritus not allowed"),
    ]

    private func classify(_ log: String, sources: [String] = [], keys: String = "",
                          mounted: Bool = true, readable: Bool = true, exitCode: Int32? = nil) -> PortingFailureReason {
        PortingFailureClassifier.classify(log: log, keysPath: keys, sourcePaths: sources, exitCode: exitCode,
                                          isReadable: { _ in readable }, isMounted: { _ in mounted })
    }

    func testEveryRowMatchesItsEngineLine() {
        for row in Self.engineLines {
            XCTAssertEqual(classify("step 1\n\(row.line)\nexit 1").kind, row.kind, row.id)
        }
    }

    func testEveryTableRowHasAnEngineLine() {
        XCTAssertEqual(Set(PortingFailureClassifier.table.map(\.id)), Set(Self.engineLines.map(\.id)))
    }

    func testRealStopWinsOverProvisionalWarning() {
        let log = """
        [RED] provisional game profile: values guessed from the survey, the game may not boot
        stage 3 of 7
        [RED] 3 files fail the NCA's hash check (an incomplete copy or a broken download)
        """
        XCTAssertEqual(classify(log).kind, .damagedNSP)
    }

    func testProvisionalAloneIsNoProfile() {
        XCTAssertEqual(classify("[RED] provisional game profile: values guessed\nTraceback").kind, .noProfile)
    }

    func testNoProfileDetailIsJumpTable() {
        let log = """
        {"ev": "say", "msg": "no game profile for 0100D1B006744000: reusing the provisional profile"}
        {"ev": "say", "msg": "[RED] patch_nso.py exit code 1 on main (full output: rewrite_main.log)"}
        {"ev": "say", "msg": "AssertionError: jump table 997b78"}
        """
        let reason = classify(log)
        XCTAssertEqual(reason, PortingFailureReason(kind: .noProfile, detail: "997b78"))
        // The address stays in the saved detail for the log; the player reads no address.
        XCTAssertFalse(reason.what(game: "A Game").contains("997b78"))
        XCTAssertEqual(reason.action, .openEngineSettings)
    }

    func testJSONWrappedLinesMatch() {
        XCTAssertEqual(classify(#"{"ev": "say", "msg": "[RED] no such file: /Users/x/keys/prod.keys"}"#).kind, .keys)
    }

    /// The line of 26 December 2026: the screen said « The porting stopped », and only the log named the mod.
    func testModForAnotherVersionIsNamed() {
        let reason = classify(#"{"ev": "say", "msg": "[RED] --mods: none of 00000000-ea3594bce1967ef25c69181d-Adjust Music Volume's code patches fit this version of the game (D00E4F399E411D0613AA8D26B1C02FEF00000000.ips): it is made for another version", "t": 1.5}"#)
        XCTAssertEqual(reason.title, "The mod Adjust Music Volume is made for another version of the game")
        XCTAssertNotEqual(reason.action, .none)
        XCTAssertNil(reason.nextBesideLog, "the button says it all; a version for this game may not exist")
        XCTAssertFalse(reason.what(game: "A Game").contains("Arcane recognises"))
    }

    /// patch_nso.py's refusals arrive inside the tail of its log, under the line that only gives its exit code.
    private func rewriteLog(_ error: String) -> String {
        """
        {"ev": "say", "msg": "---- last lines of /T/rewrite_main.log ----\\nmain: 3 cuts\\n[RED] \(error)"}
        {"ev": "say", "msg": "[RED] patch_nso.py exit code 1 on main (full output: /T/rewrite_main.log)"}
        """
    }
    private let night = "00000000-ea3594bce1967ef25c69181d-Night Racing"
    private let snow = "00000001-0123456789abcdef01234567-Caf\\u00e9 de neige"

    func testTwoModsThatCollideAreBothNamedAndNoneIsTurnedOff() {
        let reason = classify(rewriteLog("mod code patches /T/code-mods/\(night)/exefs/a.ips and /T/code-mods/\(snow)/exefs/b.pchtxt both patch main at 0x1000: two mods (or two versions of one) that cannot go together"))
        XCTAssertEqual(reason.title, "The mods Night Racing and Café de neige cannot go together")
        XCTAssertEqual(reason.what(game: "A Game"), "Both change the same part of A Game.")
        XCTAssertEqual(reason.next, "Turn one of them off in Options → Mods, then build again.")
        XCTAssertEqual(reason.action, .none, "the player chooses which one")
        XCTAssertEqual(reason.modFailure?.stagedMods.count, 2)
    }

    func testAModTheEngineRefusesIsNamed() {
        for error in ["mod code patch /T/code-mods/\(night)/exefs/a.ips: 0x10+4 lies outside main (0x8 bytes)",
                      "mod code patch /T/code-mods/\(night)/exefs/a.ips: 0x10+4 overlaps the registered cut at 0x10 of main, which the host needs",
                      "mod code patch: /T/code-mods/\(night)/exefs/a.ips: cut off at byte 12",
                      "mod code patches /T/code-mods/\(night)/exefs/a.ips and /T/code-mods/\(night)/exefs/b.ips both patch main at 0x10: two mods (or two versions of one) that cannot go together"] {
            let reason = classify(rewriteLog(error))
            XCTAssertEqual(reason.title, "The engine cannot apply the mod Night Racing", error)
            XCTAssertEqual(reason.action, .turnOffMod(staged: night), error)
            XCTAssertNil(reason.nextBesideLog, "the button says it all")
        }
        // No mod named: the generic stop, never a guess.
        XCTAssertEqual(classify(rewriteLog("mod code patch: not a build ID: 'xyz'")), PortingFailureReason(kind: .unknown))
    }

    func testAModFailureSurvivesARelaunchAndAnEarlierLauncher() throws {
        for log in [rewriteLog("mod code patches /T/code-mods/\(night)/exefs/a.ips and /T/code-mods/\(snow)/exefs/b.ips both patch main at 0x10"),
                    "[RED] --mods: none of \(night)'s code patches fit this version of the game (a.ips): it is made for another version"] {
            let reason = classify(log)
            XCTAssertEqual(reason.kind, .unknown, "an older launcher still reads the saved kind")
            let decoded = try JSONDecoder().decode(PortingFailureReason.self, from: JSONEncoder().encode(reason))
            XCTAssertEqual(decoded.modFailure, reason.modFailure)
            XCTAssertEqual(decoded.title, reason.title)
            XCTAssertEqual(decoded.action, reason.action)
        }
    }

    func testAMissingUpdateSpeaksLikeAnotherVersionOfTheGame() {
        let reason = classify("[RED] no NSP for update v655360 (the game profile needs these versions: v0, v655360)")
        XCTAssertEqual(reason, PortingFailureReason(kind: .unknown, detail: PortingFailureReason.profileMismatchDetail))
    }

    func testNextendoBuildFailureShowsTheEngineMessage() {
        let log = """
        {"ev": "say", "msg": "provisional game profile"}
        {"ev": "stage_end", "name": "Nextendo game patch", "ok": false}
        {"ev": "say", "msg": "[RED] Nextendo game patch could not be verified, no game code was changed: <urlopen error timed out>"}
        """
        let reason = classify(log)
        XCTAssertEqual(reason.what(game: "A Game"),
                       "Nextendo game patch could not be verified, no game code was changed: <urlopen error timed out>")
        XCTAssertEqual(reason.action, .none)
        let incompleteRead = """
        {"ev": "stage_end", "name": "Nextendo game patch", "ok": false}
        {"ev": "say", "msg": "[RED] IncompleteRead: response closed early"}
        """
        XCTAssertEqual(classify(incompleteRead).what(game: "A Game"), "IncompleteRead: response closed early")

        let laterFailure = """
        {"ev": "stage_end", "name": "Nextendo game patch", "ok": true}
        {"ev": "stage_end", "name": "Mac app", "ok": false}
        {"ev": "say", "msg": "[RED] pack_app.py failed"}
        """
        XCTAssertEqual(classify(laterFailure), PortingFailureReason(kind: .unknown))
    }

    func testPortedGameDecodesWithoutReason() throws {
        let game = PortedGame(name: "A", url: URL(fileURLWithPath: "/a.app"), platform: .macApp, sizeBytes: 1,
                              modificationDate: Date(timeIntervalSince1970: 0))
        var data = try JSONEncoder().encode(game)
        var json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        json.removeValue(forKey: "portingFailureReason")
        data = try JSONSerialization.data(withJSONObject: json)
        XCTAssertNil(try JSONDecoder().decode(PortedGame.self, from: data).portingFailureReason)

        var failed = game
        failed.portingFailureReason = PortingFailureReason(kind: .diskFull, detail: "40")
        let back = try JSONDecoder().decode(PortedGame.self, from: JSONEncoder().encode(failed))
        XCTAssertEqual(back.portingFailureReason, PortingFailureReason(kind: .diskFull, detail: "40"))
    }

    // MARK: - A refused or failed build tells what to do (0.6.2, C1, C3, C4, C6, C11)

    func testFailedPillsFixTheCauseOrOpenTheLog() {
        XCTAssertEqual(FailedPill.pills(for: nil), [.retry, .openLog, .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .unknown)), [.retry, .openLog, .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .keysWrong, detail: "a.nsp")),
                       [.retry, .fix(.importKeys), .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .diskFull, detail: "40")),
                       [.retry, .fix(.openStorage), .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .noProfile)),
                       [.retry, .fix(.openEngineSettings), .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .shaderRegression)),
                       [.portAnyway(flag: "--allow-shader-regressions"), .openLog, .delete])
        XCTAssertEqual(FailedPill.pills(for: PortingFailureReason(kind: .noProfile)).count, 3)
        XCTAssertEqual(FailedPill.fix(.importKeys).title, "Import prod.keys")
        // Turning the mod off builds again: Try again alone would fail the same way.
        let mod = classify("[RED] --mods: none of \(night)'s code patches fit this version of the game (a.ips): it is made for another version")
        XCTAssertEqual(FailedPill.pills(for: mod), [.fix(.turnOffMod(staged: night)), .openLog, .delete])
        XCTAssertEqual(FailedPill.pills(for: mod).first?.title, "Turn off this mod and rebuild")
    }

    /// The app of the build before still plays: the reason keeps its button, after every other pill.
    func testAFailedRebuildOverAPlayableAppKeepsTheRepair() {
        let failed = PortingPills.normalAfterFailure(.failed)
        XCTAssertEqual(failed.repairPill(for: PortingFailureReason(kind: .keysWrong)), .fix(.importKeys))
        XCTAssertEqual(failed.repairPill(for: PortingFailureReason(kind: .diskFull)), .fix(.openStorage))
        XCTAssertEqual(failed.repairPill(for: PortingFailureReason(kind: .shaderRegression)), .portAnyway(flag: "--allow-shader-regressions"))
        XCTAssertNil(failed.repairPill(for: PortingFailureReason(kind: .unknown)), "nothing to press but the log")
        XCTAssertNil(failed.repairPill(for: nil))
        XCTAssertEqual(failed.count, 3, "Play, Options and Favorite keep their places")
        for other in [PortingPills.normal, .queued, .porting, .failed(.failed), .normalAfterFailure(.cancelled)] {
            XCTAssertNil(other.repairPill(for: PortingFailureReason(kind: .keysWrong)), "\(other)")
        }
        XCTAssertEqual(PortingFailureReason(kind: .keysWrong).nextBesideLog, PortingFailureReason(kind: .keysWrong).next)
        XCTAssertNil(PortingFailureReason(kind: .unknown).nextBesideLog, "the line above already opens the log")
    }

    func testEveryKindOffersAWayForward() {
        for kind in PortingFailureReason.Kind.allCases {
            let reason = PortingFailureReason(kind: kind, detail: nil)
            XCTAssertFalse(reason.title.isEmpty, "\(kind)")
            XCTAssertFalse(reason.what(game: "Game").isEmpty, "\(kind)")
            XCTAssertFalse(reason.next.isEmpty, "\(kind)")
            let pills = FailedPill.pills(for: reason)
            XCTAssertEqual(pills.count, 3, "\(kind)")
            XCTAssertEqual(pills.contains { if case .fix = $0 { return true } else { return false } },
                           reason.action.repairsCause, "\(kind)")
        }
    }

    func testNoProfileAndProfileMismatchSpeakPlainly() {
        let noProfile = PortingFailureReason(kind: .noProfile, detail: "1a2b3c")
        let mismatch = PortingFailureReason(kind: .unknown, detail: PortingFailureReason.profileMismatchDetail)
        let wrongKeys = PortingFailureReason(kind: .keysWrong, detail: "a.nsp")
        for reason in [noProfile, mismatch, wrongKeys, PortingFailureReason(kind: .keys)] {
            let text = [reason.title, reason.what(game: "Game"), reason.next].joined(separator: " ")
            for jargon in ["0x", "header_key", "rewrite stopped", "shader tables", "jump table"] {
                XCTAssertFalse(text.contains(jargon), "\(reason.kind): \(jargon)")
            }
        }
        XCTAssertEqual(noProfile.action, .openEngineSettings)
        XCTAssertEqual(mismatch.action, .openEngineSettings)
    }

    func testRefusedBuildKeepsItsWordsAndButtonAfterARelaunch() throws {
        let refusal = BuildRefusal(title: "Not enough disk space", what: "40 GB are needed.", next: "Free some space.",
                                   action: .openStorage)
        let reason = PortingFailureReason.refused(refusal)
        XCTAssertEqual(reason.kind, .unknown)
        XCTAssertEqual(reason.title, "Not enough disk space")
        XCTAssertEqual(reason.what(game: "Game"), "40 GB are needed.")
        XCTAssertEqual(reason.next, "Free some space.")
        XCTAssertEqual(reason.action, .openStorage)
        XCTAssertEqual(FailedPill.pills(for: reason), [.retry, .fix(.openStorage), .delete])
        let back = try JSONDecoder().decode(PortingFailureReason.self, from: JSONEncoder().encode(reason))
        XCTAssertEqual(back, reason)
        XCTAssertEqual(back.action, .openStorage)
        let plain = PortingFailureReason.refused(BuildRefusal(title: "T", what: "W"))
        XCTAssertEqual(plain.next, "")
        XCTAssertEqual(plain.action, PortingFailureAction.none)
    }

    func testPortedGameKeepsTheLogOfTheLastAttempt() throws {
        var game = PortedGame(name: "A", url: URL(fileURLWithPath: "/a.app"), platform: .macApp, sizeBytes: 1,
                              modificationDate: Date(timeIntervalSince1970: 0))
        XCTAssertNil(game.lastAttemptLogPath)
        game.lastBuild = BuildRecord(startedAt: Date(timeIntervalSince1970: 0), endedAt: Date(timeIntervalSince1970: 1),
                                     exitCode: 0, logPath: "/old/success.log")
        game.lastAttemptLogPath = "/new/failure.log"
        let back = try JSONDecoder().decode(PortedGame.self, from: JSONEncoder().encode(game))
        XCTAssertEqual(back.lastAttemptLogPath, "/new/failure.log")
        XCTAssertEqual(back.lastBuild?.logPath, "/old/success.log")
        var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(game)) as! [String: Any]
        json.removeValue(forKey: "lastAttemptLogPath")
        let older = try JSONDecoder().decode(PortedGame.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(older.lastAttemptLogPath)
        var persisted = game
        persisted.lastAttemptLogPath = nil
        try persisted.applyCatalogBuildOutcome(game)
        XCTAssertEqual(persisted.lastAttemptLogPath, "/new/failure.log")
    }

    func testUnmountedVolumeWinsFirst() {
        let reason = classify("[RED] no such file: /Volumes/Games/x.nsp", sources: ["/Volumes/Games/x.nsp"], mounted: false)
        XCTAssertEqual(reason, PortingFailureReason(kind: .driveMissing, detail: "Games"))
    }

    func testUnreadableKeysWithoutAMessage() {
        XCTAssertEqual(classify("nx_extract exit code 3", keys: "/k/prod.keys", readable: false).kind, .keys)
    }

    func testPythonLaunchFailureDoesNotBlameUnreadableKeys() {
        let logs = [
            """
            python: error: failed with exit code 17664
            xcode-select: Failed to locate 'python', requesting installation of command line developer tools.
            """,
            "nxbuild: line 0: exec: /fixture dir/.venv/bin/python: cannot execute: No such file or directory",
            "nxbuild: line 0: exec: /fixture/.venv/bin/python: cannot execute: Undefined error: 0",
        ]
        for log in logs {
            let reason = classify(log, keys: "/synthetic/prod.keys", readable: false)
            XCTAssertEqual(reason.title, "Python could not start", log)
            XCTAssertEqual(reason.what(game: "Fixture"), "macOS could not launch Python.", log)
            XCTAssertEqual(reason.action, .openSetup, log)
        }
    }

    func testPythonLaunchExitStatusIsAFallbackWhenTheLogIsMissing() {
        for exitCode in [-1, 72] as [Int32] {
            let reason = classify("", keys: "/synthetic/prod.keys", readable: false, exitCode: exitCode)
            XCTAssertEqual(reason.action, .openSetup)
        }
        let reason = classify("[RED] no such file: /synthetic/prod.keys", keys: "/synthetic/prod.keys",
                              readable: false, exitCode: 72)
        XCTAssertEqual(reason.title, "Your keys could not be read")
        XCTAssertEqual(reason.action, .importKeys)
    }

    func testUnknownKeepsNoDetail() {
        XCTAssertEqual(classify("something odd"), PortingFailureReason(kind: .unknown, detail: nil))
    }

    func testDiskFullDetailIsGB() {
        XCTAssertEqual(classify("[RED] less than 40 GB free on the volume of /x").detail, "40")
    }

    func testPackAppDiskFullDetailIsRoundedGB() {
        let log = """
        the app needs 12.4 GB on the volume of /Users/x/Temp (no APFS clones from the build there) and 13.1 GB are free
        [RED] pack_app.py exit code 1
        """
        let reason = classify(log, keys: "/unreadable/prod.keys", readable: false)
        XCTAssertEqual(reason.kind, .diskFull)
        XCTAssertEqual(reason.detail, "14")
        XCTAssertEqual(reason.what(game: "Ocarina of Time"), "The porting needs at least 14 GB free on the work volume.")
        XCTAssertEqual(reason.action, .openStorage)
    }

    func testSourcesWithoutKeysDoNotFallBackToKeysOnUnrecognizedFailure() {
        let log = "some unknown crash or error"
        let reason = classify(log, keys: "")
        XCTAssertEqual(reason.kind, .unknown)
    }

    func testNoTitleIDDetailIsFolder() {
        XCTAssertEqual(classify("[RED] no game package with a readable content meta in /Users/x/Foo").detail, "/Users/x/Foo")
        // Engines before nxnative 5c4dc18f said it this way.
        XCTAssertEqual(classify("[RED] no NSP with a readable title ID in /Users/x/Foo").detail, "/Users/x/Foo")
    }

    func testPortAnywayOnlyForTwoKinds() {
        XCTAssertEqual(PortingFailureReason(kind: .shaderRegression).action, .portAnyway(flag: "--allow-shader-regressions"))
        XCTAssertEqual(PortingFailureReason(kind: .damagedNSP).action, .portAnyway(flag: "--allow-damaged"))
        XCTAssertEqual(PortingFailureReason(kind: .otherMetal).action, .openEngineSettings)
        for kind in PortingFailureReason.Kind.allCases where kind != .shaderRegression && kind != .damagedNSP {
            if case .portAnyway = PortingFailureReason(kind: kind).action { XCTFail("\(kind) offers Port anyway") }
        }
    }

    func testArgumentsKeepGateFlag() {
        XCTAssertEqual(PortingFailureClassifier.arguments(["a", "--allow-other-metal", "--allow-damaged"],
                                                          adding: "--allow-shader-regressions"),
                       ["a", "--allow-other-metal", "--allow-shader-regressions"])
        XCTAssertEqual(PortingFailureClassifier.arguments(["a", "--allow-damaged"], adding: nil), ["a"])
    }

    func testKeyOutcomeMapping() {
        let tooOld = PortingFailureReason.from(.tooOld(part: .update, generation: 12, missing: "key_area_key_application_0b"))
        XCTAssertEqual(tooOld, PortingFailureReason(kind: .keysTooOld, detail: "12.1.0"))
        XCTAssertEqual(PortingFailureReason.from(.wrongHeaderKey(file: "base.nsp")),
                       PortingFailureReason(kind: .keysWrong, detail: "base.nsp"))
        XCTAssertEqual(PortingFailureReason.from(.noHeaderKey)?.kind, .keys)
        XCTAssertNil(PortingFailureReason.from(.fits))
        XCTAssertNil(PortingFailureReason.from(.cannotCheck(file: "x.xci")))
    }

    func testEveryKindHasCopy() {
        for kind in PortingFailureReason.Kind.allCases {
            let reason = PortingFailureReason(kind: kind, detail: "detail")
            XCTAssertFalse(reason.title.isEmpty, "\(kind)")
            XCTAssertFalse(reason.title.hasSuffix("."), "\(kind) title ends with a full stop")
            XCTAssertFalse(reason.what(game: "Game").isEmpty, "\(kind)")
            XCTAssertFalse(reason.next.isEmpty, "\(kind)")
        }
    }

    func testTooOldCopyNamesFirmware() {
        XCTAssertTrue(PortingFailureReason(kind: .keysTooOld, detail: "19.0.0").next.contains("19.0.0"))
    }

    func testEngineKeyErrorNamesFirmwareWithoutKeepingKeyNames() {
        let line = Self.engineLines.first { $0.id == "keys.tooOld" }!.line
        let reason = classify(#"{"ev":"say","msg":""# + line + #""}"#)
        XCTAssertEqual(reason, PortingFailureReason(kind: .keysTooOld, detail: "21.0.0"))
        XCTAssertEqual(reason.action, .importKeys)
        XCTAssertFalse(reason.next.contains("key_area_key"))
    }

    func testUnknownFirmwareDoesNotRecommendTheLastKnownVersion() {
        let log = "prod.keys has no titlekek_15 (master key 15, which came with a firmware after 21.0.0): the keys are older than the game; dump prod.keys again from a console on a firmware after 21.0.0"
        XCTAssertEqual(classify(log), PortingFailureReason(kind: .keysTooOld))
    }

    func testFinalKeyPreflightWinsOverEarlierPackageProbeFirmware() {
        let earlier = #"{"ev":"say","msg":"[RED] base.nsp: prod.keys has no key_area_key_application_10 (master key 10, which came with firmware 17.0.0): the keys are older than the game"}"#
        let final = #"{"ev":"say","msg":"[RED] update.nsp: prod.keys has no key_area_key_application_14 (master key 14, which came with firmware 21.0.0): the keys are older than the game"}"#
        XCTAssertEqual(classify(earlier + "\n" + final).detail, "21.0.0")
        let future = final.replacingOccurrences(of: "which came with firmware 21.0.0", with: "which came with a firmware after 21.0.0")
        XCTAssertNil(classify(earlier + "\n" + future).detail)
    }

    func testMissingLanguageNamesItAndPointsToGameOptions() {
        let line = Self.engineLines.first { $0.id == "language.missing" }!.line
        let reason = classify(#"{"ev":"say","msg":""# + line + #""}"#)
        XCTAssertEqual(reason.kind, .unknown, "an older launcher still reads the saved kind")
        XCTAssertEqual(reason.title, "The game does not have this language")
        XCTAssertTrue(reason.what(game: "Game").contains("Japanese"))
        XCTAssertTrue(reason.next.contains("Game Default"))
        XCTAssertEqual(reason.action, .none)
        XCTAssertEqual(PortingFailureReason(kind: .unknown).title, "The porting stopped")
    }

    /// The engine's profile and the split disagree: other game files, or an engine that reads them differently.
    /// The player is told both, without blame, and an older launcher still reads the saved reason.
    func testProfileTableMismatchExplainsBothCausesAndStaysReadable() throws {
        let line = Self.engineLines.first { $0.id == "shaders.profile" }!.line
        let reason = classify(#"{"ev":"say","msg":""# + line + #""}"#)
        XCTAssertEqual(reason.kind, .unknown, "an older launcher still reads the saved kind")
        XCTAssertEqual(reason.title, "The engine's profile does not match these files")
        XCTAssertTrue(reason.what(game: "Pokémon Legends: Arceus").contains("Pokémon Legends: Arceus"))
        XCTAssertTrue(reason.next.contains("engine update"))
        XCTAssertEqual(reason.action, .openEngineSettings)
        let decoded = try JSONDecoder().decode(PortingFailureReason.self, from: JSONEncoder().encode(reason))
        XCTAssertEqual(decoded.title, reason.title)
    }

    func testDamageThatAllowDamagedCannotReadOffersNoPortAnyway() {
        for id in ["nsp.tables", "nsp.truncated"] {
            let reason = classify(Self.engineLines.first { $0.id == id }!.line)
            XCTAssertEqual(reason.kind, .damagedNSP, id)
            XCTAssertEqual(reason.action, .none, id)
            XCTAssertFalse(reason.next.contains("port anyway"), id)
        }
        let files = classify(Self.engineLines.first { $0.id == "nsp.damaged" }!.line)
        XCTAssertEqual(files.action, .portAnyway(flag: "--allow-damaged"))
    }

    func testMissingTicketDoesNotSuggestReplacingKeysOrPortAnyway() {
        let line = "[RED] Example.nsp: no title key for rights ID 00000000000000000000000000000000: the package has no common ticket for it"
        let reason = classify(line, keys: "/synthetic/prod.keys")
        XCTAssertEqual(reason.title, "Game ticket missing")
        XCTAssertEqual(reason.action, .none)
        XCTAssertTrue(reason.next.contains("ticket"))
    }

    func testMissingTicketKeepsThePersistedKindReadableByEarlierLaunchers() throws {
        let line = Self.engineLines.first { $0.id == "keys.ticket" }!.line
        let reason = classify(line)
        let data = try JSONEncoder().encode(reason)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["kind"] as? String, "keys")
        let decoded = try JSONDecoder().decode(PortingFailureReason.self, from: data)
        XCTAssertEqual(decoded.title, "Game ticket missing")
        XCTAssertEqual(decoded.action, .none)
    }
}

/// The pinned engine still prints every message the table and the porting progress read; a re-pin that rewords one
/// fails here.
final class PortingFailureEngineTests: XCTestCase {
    func testFragmentsStillInPinnedEngine() throws {
        let explicitEngine = ProcessInfo.processInfo.environment["NX_TEST_ENGINE_REPO"]
        let engine = explicitEngine.map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("nxnative")
        guard FileManager.default.fileExists(atPath: engine.appendingPathComponent(".git").path) else {
            if explicitEngine != nil { return XCTFail("NX_TEST_ENGINE_REPO is not an engine checkout") }
            throw XCTSkip("no ~/nxnative checkout")
        }
        let source = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("apps/mac/OortMac/ViewModels/AppViewModel.swift")
        let text = try String(contentsOf: source, encoding: .utf8)
        guard let match = text.range(of: #"defaultPinnedEngineCommit = "[0-9a-f]{40}""#, options: .regularExpression) else {
            return XCTFail("no defaultPinnedEngineCommit in AppViewModel.swift")
        }
        let pin = ProcessInfo.processInfo.environment["NX_TEST_ENGINE_COMMIT"]
            ?? String(text[match].dropFirst("defaultPinnedEngineCommit = \"".count).dropLast())
        guard pin.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil else {
            return XCTFail("NX_TEST_ENGINE_COMMIT must be a full commit hash")
        }
        for row in PortingFailureClassifier.table where row.engineFragment != nil {
            let fragment = row.engineFragment!
            let found = gitGrep(fragment, at: pin, in: engine)
            if row.id == "zbic.missing" && !found { continue }
            XCTAssertTrue(found, "\(row.id): \"\(fragment)\" is no longer in nxnative \(pin.prefix(7))")
        }
        XCTAssertTrue(gitGrep(PortingProgress.shaderCacheWorkMessage, at: pin, in: engine),
                      "progress: \"\(PortingProgress.shaderCacheWorkMessage)\" is no longer in nxnative \(pin.prefix(7))")
    }

    private func gitGrep(_ fragment: String, at commit: String, in repo: URL) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", repo.path, "grep", "-q", "-F", fragment, commit, "--", "scripts", "dm/gfx/tools", "dm/tools", "dm/mac"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
