import XCTest
import Darwin
@testable import OortLibrary
@testable import NxnativeAdapter

final class BuildServiceTests: XCTestCase {
    /// A build that cannot even start (here: its working folder is gone) closes its log and its output pipes.
    func testBuildThatCannotStartLeavesNoFilesOpen() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("NXNoStart-\(UUID())")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        func openFiles() -> Int { (try? fm.contentsOfDirectory(atPath: "/dev/fd").count) ?? 0 }
        let service = BuildService()
        func failOnce() throws -> BuildResult? {
            let done = expectation(description: "launch failure reported")
            var result: BuildResult?
            service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "true"],
                                                environment: [:], workingDirectory: root.appendingPathComponent("missing")),
                          logURL: root.appendingPathComponent("build.log"), tempApp: root.appendingPathComponent("t.app"),
                          finalApp: root.appendingPathComponent("f.app"), eventHandler: { _ in },
                          completion: { result = $0; done.fulfill() })
            wait(for: [done], timeout: 10)
            return result
        }
        XCTAssertEqual(try failOnce()?.success, false)
        let before = openFiles()
        for _ in 0..<20 { _ = try failOnce() }
        XCTAssertLessThan(openFiles() - before, 5, "each failed start must close its log file and both pipes")
    }

    func testDestinationDisconnectedDuringBuildKeepsTheReadyAppWithoutRecreatingTheFolder() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("NXDisconnected-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        let destinationFolder = root.appendingPathComponent("Chosen games")
        try fm.createDirectory(at: destinationFolder, withIntermediateDirectories: true)
        let staged = root.appendingPathComponent("Staging/Game.app")
        let script = root.appendingPathComponent("engine.sh")
        try """
        mkdir -p "$1/Contents"
        printf '<plist><dict/></plist>' > "$1/Contents/Info.plist"
        rmdir "$2"
        """.write(to: script, atomically: true, encoding: .utf8)
        let finished = expectation(description: "ready app preserved")
        var result: BuildResult?
        let service = BuildService()
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [script.path, staged.path, destinationFolder.path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("build.log"), tempApp: staged,
            finalApp: destinationFolder.appendingPathComponent("Game.app"), eventHandler: { _ in },
            completion: { result = $0; finished.fulfill() })
        wait(for: [finished], timeout: 10)
        let ready = try XCTUnwrap(result)
        XCTAssertTrue(ready.installationFailed)
        XCTAssertEqual(ready.heldApp, staged)
        XCTAssertFalse(fm.fileExists(atPath: destinationFolder.path))
        XCTAssertTrue(fm.fileExists(atPath: staged.appendingPathComponent("Contents/Info.plist").path))
    }

    func testDoesNotInstallOverAnUnrelatedAppThatAppearsDuringTheBuild() throws {
        // Whatever this test throws away goes to the test process's own Trash (OortSystem.currentTrash).
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("NXOccupied-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let final = root.appendingPathComponent("Game.app")
        let staged = root.appendingPathComponent("Staging/Game.app")
        let script = root.appendingPathComponent("engine.sh")
        try """
        mkdir -p "$1/Contents" "$2/Contents"
        printf new > "$1/Contents/Info.plist"
        printf unrelated > "$2/Contents/Info.plist"
        """.write(to: script, atomically: true, encoding: .utf8)
        let finished = expectation(description: "build completes")
        var result: BuildResult?
        let service = BuildService(fileManager: fm)
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [script.path, staged.path, final.path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("build.log"), tempApp: staged, finalApp: final,
            eventHandler: { _ in }, completion: { result = $0; finished.fulfill() })
        wait(for: [finished], timeout: 10)
        let ready = try XCTUnwrap(result)
        XCTAssertTrue(ready.installationFailed)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "unrelated")
        XCTAssertEqual(try String(contentsOf: staged.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")
        var game = PortedGame(name: "Game", url: final, platform: .macApp, sizeBytes: 1, modificationDate: Date())
        let pending = PendingInstall(tempApp: staged, finalApp: final, record: BuildRecord(),
                                     toolchain: ToolchainInfo(), expectedDestination: try XCTUnwrap(ready.expectedDestination))
        game.pendingInstall = try JSONDecoder().decode(PendingInstall.self, from: JSONEncoder().encode(pending))
        XCTAssertThrowsError(try PendingInstaller.install(&game, fileManager: fm))
        XCTAssertEqual(game.pendingInstall, pending)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "unrelated")
    }

    func testSplitUTF8EventIsDeliveredWithoutChangingTheRawLog() throws {
        let prefix = #"{"ev":"say","msg":"Caf"#
        let script = #"""
        printf '{"ev":"say","msg":"Caf\303'
        attempts=0
        while [ "$(/usr/bin/stat -f %z "$1")" -lt "$2" ] && [ "$attempts" -lt 1000 ]; do
            /bin/sleep 0.001
            attempts=$((attempts + 1))
        done
        printf '\251"}\n'
        exit 1
        """#
        let (events, log) = try captureOutput(script: script, firstChunkBytes: prefix.utf8.count + 1)
        XCTAssertEqual(events, [.say("Café")])
        XCTAssertEqual(log, Data("{\"ev\":\"say\",\"msg\":\"Café\"}\n".utf8))
    }

    func testFinalEventAndStderrLineAreDeliveredWithoutTrailingNewline() throws {
        let (events, _) = try captureOutput(script: #"""
        printf '{"ev":"say","msg":"Finished"}'
        printf 'Compiler detail' >&2
        exit 1
        """#)
        XCTAssertTrue(events.contains(.say("Finished")))
        XCTAssertTrue(events.contains(.log("Compiler detail")))
    }

    func testMalformedUTF8LineDoesNotDiscardTheFollowingEvent() throws {
        let (events, log) = try captureOutput(script: #"""
        printf '\377\n{"ev":"say","msg":"Still here"}\n'
        exit 1
        """#)
        XCTAssertTrue(events.contains(.say("Still here")))
        XCTAssertEqual(log.first, 0xff, "The raw log keeps the original bytes")
    }

    func testLogWriteFailureWarnsOnceAndKeepsEngineEvents() throws {
        var oldLimit = rlimit()
        guard getrlimit(RLIMIT_FSIZE, &oldLimit) == 0 else { return XCTFail("getrlimit failed") }
        var limited = oldLimit
        limited.rlim_cur = min(oldLimit.rlim_cur, 1024)
        let oldSignal = signal(SIGXFSZ, SIG_IGN)
        defer { _ = signal(SIGXFSZ, oldSignal) }
        guard setrlimit(RLIMIT_FSIZE, &limited) == 0 else { return XCTFail("setrlimit failed") }
        defer { _ = setrlimit(RLIMIT_FSIZE, &oldLimit) }
        let (events, log) = try captureOutput(script: #"""
        printf '{"ev":"say","msg":"%4096s"}\n' 'too big for the log'
        printf '{"ev":"say","msg":"Still here"}\n'
        printf '{"ev":"say","msg":"Finished"}\n'
        exit 1
        """#)
        XCTAssertLessThanOrEqual(log.count, 1024)
        XCTAssertTrue(events.contains(.say("Still here")))
        XCTAssertTrue(events.contains(.say("Finished")))
        XCTAssertEqual(events.filter { if case .log = $0 { true } else { false } }.count, 1)
    }

    func testInstallationPhaseRejectsCancellationBeforePublication() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("NXInstallPhase-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let staged = root.appendingPathComponent("Staged.app")
        let final = root.appendingPathComponent("Game.app")
        let finished = expectation(description: "installed")
        let installing = expectation(description: "entered non-cancellable phase")
        let service = BuildService()
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: ["-c", #"mkdir -p "$1/Contents"; touch "$1/Contents/Info.plist""#, "synthetic", staged.path],
            environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("build.log"), tempApp: staged, finalApp: final,
            onInstalling: {
                XCTAssertFalse(service.cancel())
                XCTAssertFalse(FileManager.default.fileExists(atPath: final.path))
                installing.fulfill()
            }, eventHandler: { _ in }, completion: {
                XCTAssertTrue($0.success)
                XCTAssertFalse($0.cancelled)
                finished.fulfill()
            })
        wait(for: [installing, finished], timeout: 10, enforceOrder: true)
        XCTAssertTrue(fm.fileExists(atPath: final.path))
    }

    private func captureOutput(script: String, firstChunkBytes: Int = 0) throws -> ([BuildEvent], Data) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXOutput-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("engine.sh")
        let log = root.appendingPathComponent("build.log")
        try script.write(to: file, atomically: true, encoding: .utf8)
        let finished = expectation(description: "captured output")
        var events: [BuildEvent] = []
        let service = BuildService()
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [file.path, log.path, String(firstChunkBytes)],
            environment: ["PATH": "/usr/bin:/bin"], workingDirectory: root),
            logURL: log, tempApp: root.appendingPathComponent("Temp.app"),
            finalApp: root.appendingPathComponent("Final.app"),
            eventHandler: { events.append($0) }, completion: { _ in finished.fulfill() })
        wait(for: [finished], timeout: 10)
        return (events, try Data(contentsOf: log))
    }

    func testFailedInstallationKeepsReadyBuildForRetryWithoutRunningEngineAgain() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXInstallRetry-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let final = root.appendingPathComponent("Applications/Game.app")
        let temp = root.appendingPathComponent("Temp/Game.app")
        try FileManager.default.createDirectory(at: final.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: final.appendingPathComponent("Contents/Info.plist"))
        let script = root.appendingPathComponent("engine.sh")
        let runs = root.appendingPathComponent("engine-runs")
        try """
        echo run >> "$2"
        mkdir -p "$1/Contents"
        printf new > "$1/Contents/Info.plist"
        """.write(to: script, atomically: true, encoding: .utf8)
        let denied = DenyInstallDirectory(parent: final.deletingLastPathComponent())
        let service = BuildService(fileManager: denied)
        let finished = expectation(description: "installation failed after compilation")
        var result: BuildResult?
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [script.path, temp.path, runs.path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("build.log"), tempApp: temp, finalApp: final,
            eventHandler: { _ in }, completion: { result = $0; finished.fulfill() })
        wait(for: [finished], timeout: 10)
        let ready = try XCTUnwrap(result)
        XCTAssertFalse(ready.success)
        XCTAssertFalse(ready.cancelled)
        XCTAssertNotNil(ready.error)
        XCTAssertTrue(ready.installationFailed)
        XCTAssertEqual(ready.heldApp, temp)
        XCTAssertNil(ready.outputURL)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "old")
        XCTAssertEqual(try String(contentsOf: temp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")

        var game = PortedGame(name: "Game", url: final, platform: .macApp, sizeBytes: 1, modificationDate: Date())
        game.status = .built
        let pending = PendingInstall(tempApp: try XCTUnwrap(ready.heldApp), finalApp: final,
            record: BuildRecord(startedAt: Date(timeIntervalSince1970: 10), engineCommit: "2716f78"),
            toolchain: ToolchainInfo(engineCommit: "2716f78"),
            expectedDestination: ready.expectedDestination)
        PendingInstaller.hold(pending, for: &game)
        XCTAssertThrowsError(try PendingInstaller.install(&game, fileManager: denied))
        XCTAssertEqual(game.pendingInstall, pending)
        let store = CatalogRepository(store: CatalogStore(directory: root.appendingPathComponent("catalog")))
        try store.configureSource(.nxnative, enabled: true, root: nil)
        try store.updateNXNativeGames { $0 = [game] }
        game = try XCTUnwrap(store.load().nxnativeGames.first)
        XCTAssertEqual(game.pendingInstall, pending)
        XCTAssertEqual(try PendingInstaller.install(&game), .installed)
        XCTAssertNil(game.pendingInstall)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")
        XCTAssertEqual(try String(contentsOf: runs, encoding: .utf8), "run\n", "Retry installs the existing build without starting the engine")
    }

    func testFailedEngineDoesNotKeepItsPartialOutputAsReady() throws {
        try assertUnreadyOutput(script: "mkdir -p \"$1/Contents\"; printf partial > \"$1/Contents/Info.plist\"; exit 1")
    }

    func testInvalidSuccessfulOutputDoesNotBecomeAReadyBuild() throws {
        try assertUnreadyOutput(script: "mkdir -p \"$1\"; exit 0")
    }

    private func assertUnreadyOutput(script: String) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXUnready-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let file = root.appendingPathComponent("engine.sh")
        try script.write(to: file, atomically: true, encoding: .utf8)
        let service = BuildService()
        let finished = expectation(description: "unready build")
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [file.path, root.appendingPathComponent("Temp.app").path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("build.log"), tempApp: root.appendingPathComponent("Temp.app"),
            finalApp: root.appendingPathComponent("Final.app"), eventHandler: { _ in }, completion: { result in
                XCTAssertFalse(result.success)
                XCTAssertFalse(result.installationFailed)
                XCTAssertNil(result.heldApp)
                XCTAssertNil(result.outputURL)
                XCTAssertNotNil(result.error)
                finished.fulfill()
            })
        wait(for: [finished], timeout: 10)
    }

    func testParsesEventsAndInstallsApp() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NXBuild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent("fake.sh")
        let tempApp = root.appendingPathComponent("Temp.app")
        let finalApp = root.appendingPathComponent("Final.app")
        try """
        #!/bin/sh
        echo '{"ev":"stage","k":1,"n":2,"name":"extract"}'
        echo '{"ev":"progress","frac":0.5,"done":1,"total":2,"eta":1}'
        mkdir -p "$1/Contents"
        printf '<plist><dict/></plist>' > "$1/Contents/Info.plist"
        echo '{"ev":"stage_end","name":"extract","ok":true,"elapsed":0.1,"summary":"done"}'
        exit 0
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let command = BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
                                   arguments: [script.path, tempApp.path],
                                   environment: [:], workingDirectory: root)
        let service = BuildService()
        let exp = expectation(description: "build")
        var events: [BuildEvent] = []
        service.start(command: command,
                      logURL: root.appendingPathComponent("build.log"),
                      tempApp: tempApp, finalApp: finalApp,
                      eventHandler: { events.append($0) },
                      completion: { result in
            XCTAssertTrue(result.success)
            exp.fulfill()
        })
        wait(for: [exp], timeout: 10)
        XCTAssertTrue(events.contains { if case .stage = $0 { return true }; return false })
        XCTAssertTrue(FileManager.default.fileExists(atPath: finalApp.appendingPathComponent("Contents/Info.plist").path))
    }

    /// The game is open while its own build finishes: the new app waits beside the old one.
    func testHeldBuildKeepsTempAppAndLeavesFinalApp() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NXHold-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent("fake.sh")
        let tempApp = root.appendingPathComponent("Temp/Game.app")
        let finalApp = root.appendingPathComponent("Final.app")
        try FileManager.default.createDirectory(at: finalApp.appendingPathComponent("Contents"),
                                                withIntermediateDirectories: true)
        try "old".write(to: finalApp.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
        try """
        #!/bin/sh
        mkdir -p "$1/Contents"
        printf 'new' > "$1/Contents/Info.plist"
        exit 0
        """.write(to: script, atomically: true, encoding: .utf8)
        let command = BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
                                   arguments: [script.path, tempApp.path],
                                   environment: [:], workingDirectory: root)
        let service = BuildService()
        let exp = expectation(description: "held")
        var result: BuildResult?
        service.start(command: command, logURL: root.appendingPathComponent("build.log"),
                      tempApp: tempApp, finalApp: finalApp, holdInstall: { true },
                      eventHandler: { _ in }, completion: { result = $0; exp.fulfill() })
        wait(for: [exp], timeout: 10)
        XCTAssertEqual(result?.success, true)
        XCTAssertEqual(result?.heldApp, tempApp)
        XCTAssertNil(result?.outputURL)
        XCTAssertEqual(try String(contentsOf: finalApp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "old")
        XCTAssertEqual(try String(contentsOf: tempApp.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")
    }

    func testSaveLeaseHoldsBuildUntilExclusiveInstallationIsPossible() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSaveHold-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let script = root.appendingPathComponent("fake.sh")
        let temp = root.appendingPathComponent("Temp.app")
        let final = root.appendingPathComponent("Final.app")
        try "mkdir -p \"$1/Contents\"\nprintf new > \"$1/Contents/Info.plist\"\n".write(to: script, atomically: true, encoding: .utf8)
        let gate = SaveOperationGate()
        let token = try XCTUnwrap(gate.begin(titleID: "0100000000000001"))
        let done = expectation(description: "held behind saves")
        let service = BuildService()
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [script.path, temp.path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("log"), tempApp: temp, finalApp: final,
            acquireInstall: {
                guard let lease = gate.begin(titleID: "0100000000000001") else { return nil }
                return { gate.end(titleID: "0100000000000001", token: lease) }
            }, eventHandler: { _ in }, completion: { result in
                XCTAssertTrue(result.success)
                XCTAssertEqual(result.heldApp, temp)
                XCTAssertFalse(FileManager.default.fileExists(atPath: final.path))
                done.fulfill()
            })
        wait(for: [done], timeout: 10)
        gate.end(titleID: "0100000000000001", token: token)
    }

    func testUnreadableProfilesReportTheDenialAndKeepTheBuildForRetry() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("NXProfileHold-\(UUID())")
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let profiles = root.appendingPathComponent("profiles.json")
        XCTAssertFalse(LocalProfileStore(directory: root, settings: .init(), name: "Fixture").failed)
        let restored = try Data(contentsOf: profiles)
        try Data("unreadable".utf8).write(to: profiles)
        let denied = LocalProfileStore(directory: root, settings: .init(), name: "Fixture").failed
        XCTAssertTrue(denied)

        let script = root.appendingPathComponent("fake.sh")
        let temp = root.appendingPathComponent("Stage/Game.app")
        let final = root.appendingPathComponent("Game.app")
        try "mkdir -p \"$1/Contents\"\nprintf new > \"$1/Contents/Info.plist\"\n".write(to: script, atomically: true, encoding: .utf8)
        let done = expectation(description: "installation blocked by unreadable profiles")
        let service = BuildService()
        var result: BuildResult?
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
            arguments: [script.path, temp.path], environment: [:], workingDirectory: root),
            logURL: root.appendingPathComponent("log"), tempApp: temp, finalApp: final,
            acquireInstall: {
                if denied { throw SaveFailure.profilesUnavailable }
                return {}
            }, eventHandler: { _ in }, completion: { result = $0; done.fulfill() })
        wait(for: [done], timeout: 10)
        let ready = try XCTUnwrap(result)
        XCTAssertTrue(ready.installationFailed)
        XCTAssertEqual(ready.error, SaveFailure.profilesUnavailable.localizedDescription)
        XCTAssertEqual(ready.heldApp, temp)
        XCTAssertFalse(fm.fileExists(atPath: final.path))
        XCTAssertEqual(try Data(contentsOf: profiles), Data("unreadable".utf8))

        try restored.write(to: profiles, options: .atomic)
        XCTAssertFalse(LocalProfileStore(directory: root, settings: .init(), name: "Fixture").failed)
        var game = PortedGame(name: "Game", url: final, platform: .macApp, sizeBytes: 0, modificationDate: .now)
        game.pendingInstall = PendingInstall(tempApp: temp, finalApp: final, record: BuildRecord(), toolchain: ToolchainInfo())
        XCTAssertEqual(try PendingInstaller.install(&game), .installed)
        XCTAssertEqual(try String(contentsOf: final.appendingPathComponent("Contents/Info.plist"), encoding: .utf8), "new")
    }

    func testCancelKillsChild() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("NXCancel-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let script = root.appendingPathComponent("cancel.sh")
        let pidFile = root.appendingPathComponent("child.pid")
        try """
        #!/bin/sh
        sleep 30 &
        echo $! > "$1.tmp"
        mv "$1.tmp" "$1"
        wait
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let command = BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
                                   arguments: [script.path, pidFile.path],
                                   environment: [:], workingDirectory: root)
        let service = BuildService()
        let exp = expectation(description: "cancelled")
        let pid = try start(service, command, root: root, pidFile: pidFile, done: exp)
        XCTAssertTrue(service.cancel())
        wait(for: [exp], timeout: 10)
        // The wrapper and its pipes may finish while launchd is still reaping the orphan.
        assertGone(pid)
    }

    // MARK: - Tools in sessions of their own (nxnative 0b124486)

    /// A build script that runs `sleep 60` in a session of its own, as nxnative's proc_group does, and writes its pid.
    /// `stops`: on SIGTERM it stops the tool's group and exits 143, as the engine does; otherwise it ignores SIGTERM.
    private func sessionToolBuild(stops: Bool) throws -> (BuildCommand, URL, URL) {
        let python = URL(fileURLWithPath: "/usr/bin/python3")
        guard FileManager.default.isExecutableFile(atPath: python.path) else { throw XCTSkip("system Python unavailable") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSession-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let pidFile = root.appendingPathComponent("tool.pid")
        let script = """
        import os, signal, subprocess, sys, time
        tool = subprocess.Popen(['/bin/sleep', '60'], start_new_session=True)
        def stop(*_):
            os.killpg(tool.pid, signal.SIGTERM); tool.wait(); sys.exit(143)
        signal.signal(signal.SIGTERM, stop if \(stops ? "True" : "False") else signal.SIG_IGN)
        open(sys.argv[1] + '.tmp', 'w').write(str(tool.pid)); os.rename(sys.argv[1] + '.tmp', sys.argv[1])
        time.sleep(60)
        """
        let command = BuildCommand(executable: python, arguments: ["-I", "-c", script, pidFile.path],
                                   environment: [:], workingDirectory: root)
        return (command, root, pidFile)
    }

    private func start(_ service: BuildService, _ command: BuildCommand, root: URL, pidFile: URL,
                       done: XCTestExpectation) throws -> pid_t {
        service.start(command: command, logURL: root.appendingPathComponent("build.log"),
                      tempApp: root.appendingPathComponent("Temp.app"), finalApp: root.appendingPathComponent("Final.app"),
                      eventHandler: { _ in }, completion: { result in
            XCTAssertTrue(result.cancelled)
            done.fulfill()
        })
        let deadline = Date().addingTimeInterval(10)
        while !FileManager.default.fileExists(atPath: pidFile.path), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        return try XCTUnwrap(Int32(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private func assertGone(_ pid: pid_t, file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(3)
        while kill(pid, 0) == 0, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertEqual(kill(pid, 0), -1, "the tool is still running", file: file, line: line)
    }

    /// Quitting Arcane mid-build sends the same SIGTERM as a cancel, so the engine stops its tools itself, at once.
    func testQuitLetsTheEngineStopItsTools() throws {
        let (command, root, pidFile) = try sessionToolBuild(stops: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = BuildService(stopGrace: 8)
        let done = expectation(description: "stopped")
        let tool = try start(service, command, root: root, pidFile: pidFile, done: done)
        let began = Date()
        service.terminateNow()
        XCTAssertLessThan(Date().timeIntervalSince(began), 5)
        wait(for: [done], timeout: 10)
        assertGone(tool)
    }

    /// A script that does not stop in time is killed with its tools, including one in a session of its own.
    func testQuitKillsToolsTheScriptLeft() throws {
        let (command, root, pidFile) = try sessionToolBuild(stops: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = BuildService(stopGrace: 1)
        let done = expectation(description: "killed")
        let tool = try start(service, command, root: root, pidFile: pidFile, done: done)
        service.terminateNow()
        wait(for: [done], timeout: 10)
        assertGone(tool)
    }

    func testCancelKillsToolsTheScriptLeft() throws {
        let (command, root, pidFile) = try sessionToolBuild(stops: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let service = BuildService(stopGrace: 1)
        let done = expectation(description: "cancelled")
        let tool = try start(service, command, root: root, pidFile: pidFile, done: done)
        service.cancel()
        wait(for: [done], timeout: 10)
        assertGone(tool)
    }

    // MARK: - Quitting around an installation

    /// Quitting between the exchange of the two apps and the move of the old one: it is in the build's folder then.
    func testQuitDuringTheInstallationKeepsTheReplacedApp() throws {
        let files = QuitAfterExchange()
        let build = try QuitFixture(files: files)
        defer { build.clean() }
        var atQuit: String?
        files.quit = {
            build.quit()
            atQuit = build.mark(build.temp)
        }
        let result = try XCTUnwrap(build.run(self))
        XCTAssertNil(files.quit, "the installation never reached the exchange")
        XCTAssertEqual(atQuit, "old", "the replaced app is still on the disk if the process ends here")
        XCTAssertTrue(result.success)
        XCTAssertEqual(build.mark(build.final), "new")
        XCTAssertEqual(try build.trashed(), ["old"])
    }

    /// The engine has finished, the installation has not started: quitting prevents it, and the build goes away.
    func testQuitJustBeforeTheInstallationPreventsItAndRemovesTheBuild() throws {
        let build = try QuitFixture()
        defer { build.clean() }
        // The last line has no newline, so it is delivered once the engine has exited.
        let result = try XCTUnwrap(build.run(self, onLog: { if $0 == "last line" { build.quit() } }))
        XCTAssertTrue(result.cancelled)
        XCTAssertFalse(build.fm.fileExists(atPath: build.folder.path))
        XCTAssertEqual(build.mark(build.final), "old")
        XCTAssertEqual(try build.trashed(), [])
    }

    /// The build waits for its game to close: quitting before the library records it does not delete it.
    func testQuitWithAnAppWaitingForItsGameKeepsIt() throws {
        let build = try QuitFixture()
        defer { build.clean() }
        let result = try XCTUnwrap(build.run(self, gameOpen: true))
        XCTAssertEqual(result.heldApp, build.temp)
        build.quit()
        XCTAssertEqual(build.mark(build.temp), "new")
        XCTAssertEqual(build.mark(build.final), "old")
    }

    /// Once installed, nothing of the player is left in the folder: quitting still removes it.
    func testQuitAfterTheInstallationRemovesTheFolder() throws {
        let build = try QuitFixture()
        defer { build.clean() }
        XCTAssertEqual(try XCTUnwrap(build.run(self)).success, true)
        XCTAssertTrue(build.fm.fileExists(atPath: build.folder.path))
        build.quit()
        XCTAssertFalse(build.fm.fileExists(atPath: build.folder.path))
        XCTAssertEqual(build.mark(build.final), "new")
        XCTAssertEqual(try build.trashed(), ["old"])
    }

    /// Quitting while the engine works still removes the unfinished build.
    func testQuitDuringTheBuildRemovesItsFolder() throws {
        let (command, root, pidFile) = try sessionToolBuild(stops: true)
        defer { try? FileManager.default.removeItem(at: root) } // ignored: a temporary folder
        let folder = root.appendingPathComponent("Temp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let service = BuildService(stopGrace: 8)
        let done = expectation(description: "stopped")
        let tool = try start(service, command, root: root, pidFile: pidFile, done: done)
        service.terminateNow(removing: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        wait(for: [done], timeout: 10)
        assertGone(tool)
    }
}

/// A game already installed ("old") and a build of it ("new") in a temporary folder of its own.
// allowed: every stored value is a constant
private final class QuitFixture: @unchecked Sendable {
    let fm: FileManager
    let root: URL
    let folder: URL
    let temp: URL
    let final: URL
    private let service: BuildService

    init(files: FileManager = .default) throws {
        fm = files
        root = files.temporaryDirectory.appendingPathComponent("NXQuit-\(UUID())").resolvingSymlinksInPath()
        let name = "Game-\(UUID()).app"
        folder = root.appendingPathComponent("Temp/\(UUID())")
        temp = folder.appendingPathComponent(name)
        final = root.appendingPathComponent("Apps/\(name)")
        service = BuildService(fileManager: files)
        try files.createDirectory(at: final.appendingPathComponent("Contents"), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: final.appendingPathComponent("Contents/Info.plist"))
    }

    /// As the app does when it closes: on the main thread, where nothing sent to the main queue has run yet.
    func quit() {
        if Thread.isMainThread { service.terminateNow(removing: folder) }
        else { DispatchQueue.main.sync { service.terminateNow(removing: folder) } }
    }

    func run(_ test: XCTestCase, gameOpen: Bool = false, onLog: @escaping (String) -> Void = { _ in }) -> BuildResult? {
        let done = test.expectation(description: "build ended")
        var result: BuildResult?
        let script = "mkdir -p \"$1/Contents\"; printf new > \"$1/Contents/Info.plist\"; printf 'last line' >&2"
        service.start(command: BuildCommand(executable: URL(fileURLWithPath: "/bin/sh"),
                                            arguments: ["-c", script, "engine", temp.path],
                                            environment: [:], workingDirectory: root),
                      logURL: root.appendingPathComponent("build.log"), tempApp: temp, finalApp: final,
                      holdInstall: { gameOpen },
                      eventHandler: { if case .log(let line) = $0 { onLog(line) } },
                      completion: { result = $0; done.fulfill() })
        test.wait(for: [done], timeout: 10)
        return result
    }

    func mark(_ app: URL) -> String? {
        // ignored: an app that is not there has no mark
        try? String(contentsOf: app.appendingPathComponent("Contents/Info.plist"), encoding: .utf8)
    }

    private func trashItems() throws -> [URL] {
        let trash = try XCTUnwrap(OortSystem.currentTrash.root)
        guard fm.fileExists(atPath: trash.path) else { return [] }
        let name = final.deletingPathExtension().lastPathComponent
        return try fm.contentsOfDirectory(at: trash, includingPropertiesForKeys: nil).filter { $0.lastPathComponent.hasPrefix(name) }
    }

    func trashed() throws -> [String] { try trashItems().compactMap(mark) }

    func clean() {
        do {
            for item in try trashItems() { try fm.removeItem(at: item) }
            try fm.removeItem(at: root)
        } catch { XCTFail("the fixture was not cleaned: \(error)") }
    }
}

/// Calls `quit` once, when the installer prepares the place of the replaced app: the exchange has just been made.
// allowed: `quit` is set before the build starts, then used by the installer's queue alone
private final class QuitAfterExchange: FileManager, @unchecked Sendable {
    var quit: (() -> Void)?
    override func createDirectory(at url: URL, withIntermediateDirectories createIntermediates: Bool,
                                  attributes: [FileAttributeKey: Any]? = nil) throws {
        if url.lastPathComponent.hasPrefix(".arcane-previous-"), let quit {
            self.quit = nil
            quit()
        }
        try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
    }
}

private final class DenyInstallDirectory: FileManager, @unchecked Sendable {
    let parent: URL
    init(parent: URL) { self.parent = parent.standardizedFileURL; super.init() }
    override func isWritableFile(atPath path: String) -> Bool {
        if URL(fileURLWithPath: path).standardizedFileURL == parent { return false }
        return super.isWritableFile(atPath: path)
    }
}

