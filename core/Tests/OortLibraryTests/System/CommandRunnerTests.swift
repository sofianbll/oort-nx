import XCTest
@testable import OortLibrary
#if os(Windows)
import WinSDK
#endif

final class CommandRunnerTests: XCTestCase {
    private var shell: URL {
        #if os(Windows)
        URL(fileURLWithPath: ProcessInfo.processInfo.environment.first { $0.key.lowercased() == "systemroot" }!.value)
            .appendingPathComponent("System32/WindowsPowerShell/v1.0/powershell.exe")
        #else
        URL(fileURLWithPath: "/bin/sh")
        #endif
    }

    private var environment: [String: String]? {
        #if os(Windows)
        nil
        #else
        [:]
        #endif
    }

    private var startTimeout: Double {
        #if os(Windows)
        8
        #else
        3
        #endif
    }

    #if os(Windows)
    private func encoded(_ script: String) -> String {
        Data(script.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] }).base64EncodedString()
    }

    private func startDescendant(_ script: String) -> String {
        """
        $child = [Diagnostics.ProcessStartInfo]::new()
        $child.FileName = (Join-Path $PSHOME 'powershell.exe')
        $child.Arguments = '-NoProfile -EncodedCommand \(encoded(script))'
        $child.UseShellExecute = $false
        $child.CreateNoWindow = $true
        [void][Diagnostics.Process]::Start($child)
        """
    }
    #endif

    private func command(_ unix: String, windows: String) -> [String] {
        #if os(Windows)
        ["-NoProfile", "-EncodedCommand", encoded(windows)]
        #else
        ["-c", unix]
        #endif
    }

    func testBoundedCommandPipesAreCloseOnExec() throws {
        let pipe = try BoundedCommandRunner.commandPipe()
        for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] {
            #if os(Windows)
            var flags: DWORD = 0
            XCTAssertTrue(GetHandleInformation(end._handle, &flags))
            XCTAssertEqual(flags & DWORD(HANDLE_FLAG_INHERIT), 0)
            #else
            XCTAssertEqual(fcntl(end.fileDescriptor, F_GETFD), FD_CLOEXEC)
            #endif
        }
    }

    func testChildUsesItsWorkingDirectoryAndDefaultSIGPIPE() throws {
        let directory = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
        #if os(Windows)
        let seconds = 8.0
        #else
        let seconds = 3.0
        #endif
        let runner = BoundedCommandRunner(seconds: seconds, cancellation: .init())
        // Stdin configures the parent's broken-pipe policy before the child is spawned.
        let result = try runner.run(shell, command("pwd -P; /bin/cat >/dev/null; kill -PIPE $$; exit 0",
                                    windows: "[Console]::WriteLine([Environment]::CurrentDirectory); [void][Console]::In.Read(); exit 7"),
                                    environment: environment, currentDirectory: directory, input: Data([1]))
        let workingPath = result.stdout.trimmingCharacters(in: .newlines)
        #if os(Windows)
        XCTAssertEqual(workingPath.lowercased(), OortSystem.windowsPath(directory).trimmingCharacters(in: CharacterSet(charactersIn: "\\")).lowercased())
        XCTAssertEqual(result.status, 7)
        XCTAssertEqual(BoundedChild.quote(""), "\"\"")
        XCTAssertEqual(BoundedChild.quote("a b\\"), "\"a b\\\\\"")
        XCTAssertEqual(BoundedChild.quote("a\"b"), "\"a\\\"b\"")
        #else
        XCTAssertEqual(OortSystem.physicalSystemPath(workingPath), OortSystem.physicalSystemPath(directory.path))
        XCTAssertEqual(result.status, 128 + SIGPIPE)
        #endif
    }

    func testCancellableCommandTerminatesRunningProcess() async throws {
        let started = expectation(description: "process is running")
        let executable = shell
        let args = command("printf 'ready\\n' >&2; exec /bin/sleep 10",
                           windows: "[Console]::Error.Write(\"ready`n\"); Start-Sleep -Seconds 10")
        let task = Task {
            try await SystemCommandRunner().runCancellable(executable, args, environment: nil) { line in
                if line == "ready" { started.fulfill() }
            }
        }
        await fulfillment(of: [started], timeout: startTimeout)
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            XCTAssertLessThan(start.duration(to: clock.now), .seconds(3))
        }
    }

    func testCancellationDoesNotWaitForAnInheritedPipeOrIgnoredTerm() async throws {
        let started = expectation(description: "child inherited the output pipe")
        let executable = shell
        #if os(Windows)
        let windows = startDescendant("Start-Sleep -Seconds 10") + "\n[Console]::Error.Write(\"ready`n\"); Start-Sleep -Seconds 10"
        #else
        let windows = ""
        #endif
        let args = command("trap '' TERM; /bin/sleep 2 & printf 'ready\\n' >&2; wait", windows: windows)
        let environment = environment
        let task = Task {
            try await SystemCommandRunner().runCancellable(executable, args, environment: environment) { line in
                if line == "ready" { started.fulfill() }
            }
        }
        await fulfillment(of: [started], timeout: startTimeout)
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { XCTAssertLessThan(start.duration(to: clock.now), .seconds(1)) }
    }

    func testDeadlineBoundsSilentChildAndBlockedStdin() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        #if os(Windows)
        let executable = shell
        let args = command("", windows: "Start-Sleep -Seconds 10")
        #else
        let executable = URL(fileURLWithPath: "/bin/sleep")
        let args = ["4"]
        #endif
        do {
            _ = try await SystemCommandRunner().runCancellable(executable, args,
                environment: environment, input: Data(repeating: 1, count: 512 * 1024), seconds: 0.25)
            XCTFail("The command outlasted its deadline")
        } catch is CommandDeadline {
            XCTAssertLessThan(start.duration(to: clock.now), .seconds(1))
        }
    }

    func testDrainsBothStreamsAfterLeaderExit() async throws {
        #if os(Windows)
        let windows = "[Console]::Write('leader:')\n" + startDescendant(
            "Start-Sleep -Milliseconds 1100; [Console]::Write('tail'); [Console]::Error.Write(\"late`n\")") + "\nexit 0"
        #else
        let windows = ""
        #endif
        let result = try await SystemCommandRunner().runCancellable(shell, command(
            "printf 'leader:'; (/bin/sleep 1.2; printf 'tail'; printf 'late\\n' >&2) & exit 0", windows: windows),
            environment: environment, seconds: 8)
        XCTAssertEqual(result, CommandResult(status: 0, stdout: "leader:tail", stderr: "late\n"))
    }

    func testPostExitDrainStillHasDeadline() async throws {
        let start = ContinuousClock().now
        #if os(Windows)
        let windows = startDescendant("Start-Sleep -Seconds 12") + "\nexit 0"
        #else
        let windows = ""
        #endif
        do {
            _ = try await SystemCommandRunner().runCancellable(shell, command("/bin/sleep 12 & exit 0", windows: windows),
                environment: environment, seconds: 10)
            XCTFail("The command returned while a descendant still held the streams open")
        } catch is CommandDeadline {
            XCTAssertLessThan(start.duration(to: .now), .seconds(7))
        }
    }

    func testProgressExtendsAnInactivityDeadlineButRepeatedStatsDoNot() async throws {
        let runner = SystemCommandRunner()
        let progress: @Sendable (String) -> [Int64]? = { Int64($0).map { [$0] } }
        #if os(Windows)
        let seconds = 1.4
        #else
        let seconds = 0.7
        #endif
        let result = try await runner.runCancellable(shell,
            command("for i in 1 2 3 4 5; do printf '%s\\n' \"$i\" >&2; /bin/sleep 0.2; done",
                    windows: "1..8 | ForEach-Object { [Console]::Error.Write(\"$_`n\"); Start-Sleep -Milliseconds 200 }"),
            environment: environment, seconds: seconds, activity: progress)
        XCTAssertEqual(result.status, 0)
        do {
            _ = try await runner.runCancellable(shell,
                command("for i in 1 2 3 4 5; do printf '1\\n' >&2; /bin/sleep 0.2; done",
                        windows: "1..8 | ForEach-Object { [Console]::Error.Write(\"1`n\"); Start-Sleep -Milliseconds 200 }"),
                environment: environment, seconds: 0.5, activity: progress)
            XCTFail("Repeated statistics kept an inactive process alive")
        } catch is CommandDeadline {}
    }

    @MainActor
    func testWaitingForExitDoesNotServiceTheMainRunLoop() async throws {
        try checkWaitingForExit()
    }

    @MainActor
    private func checkWaitingForExit() throws {
        let runner = SystemCommandRunner()
        // Close both pipes before exiting so even the synchronous path has to wait.
        let arguments = command("printf out; printf err >&2; exec 1>&- 2>&-; /bin/sleep 0.5; exit 7",
                                windows: "[Console]::Write('out'); [Console]::Error.Write('err'); Start-Sleep -Milliseconds 500; exit 7")
        for streaming in [false, true] {
            let tick = expectation(description: "main run loop timer")
            let timer = Timer(timeInterval: 0, repeats: false) { _ in tick.fulfill() }
            RunLoop.main.add(timer, forMode: .default)
            defer { timer.invalidate() }

            let result = try streaming
                ? runner.stream(shell, arguments, environment: nil, currentDirectory: nil, onLine: { _ in })
                : runner.run(shell, arguments, environment: nil, currentDirectory: nil)

            XCTAssertTrue(timer.isValid, "Main run loop serviced while waiting (streaming: \(streaming))")
            XCTAssertEqual(result, CommandResult(status: 7, stdout: "out", stderr: "err"))
            wait(for: [tick], timeout: 1)
        }
    }
}
