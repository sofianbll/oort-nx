import XCTest
@testable import OortLibrary
#if os(Windows)
import Synchronization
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
        12
        #else
        3
        #endif
    }

    #if os(Windows)
    private func windowsArguments(_ script: String) -> [String] {
        let script = "$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue';\n" + script
        let encoded = Data(script.utf16.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8($0 >> 8)] }).base64EncodedString()
        return ["-NoProfile", "-NonInteractive", "-OutputFormat", "Text", "-EncodedCommand", encoded]
    }

    private func startDescendant(_ script: String) -> String {
        let childArguments = windowsArguments("""
        $leader = [Diagnostics.Process]::GetProcessById([int]$env:OORT_TEST_LEADER)
        [void]$leader.Handle
        $started = [Threading.EventWaitHandle]::OpenExisting("oort-command-$env:OORT_TEST_LEADER")
        [void]$started.Set()
        \(script)
        """).joined(separator: " ")
        // Start the drain clock only after PowerShell has loaded and the descendant holds the leader's handle.
        // Sharing the leader's console (which is hidden) preserves its stdout and stderr in the descendant.
        return """
        $env:OORT_TEST_LEADER = "$PID"
        $started = [Threading.EventWaitHandle]::new($false, 'ManualReset', "oort-command-$PID")
        $child = [Diagnostics.ProcessStartInfo]::new()
        $child.FileName = "$PSHOME\\powershell.exe"
        $child.Arguments = '\(childArguments)'
        $child.UseShellExecute = $false
        [void][Diagnostics.Process]::Start($child)
        if (!$started.WaitOne(11000)) { throw 'Descendant did not start' }
        """
    }

    private func assertCancelsWindowsProcess(_ script: String, within limit: Duration) async throws {
        let started = expectation(description: "child wrote its PID to inherited stderr")
        let pid = Mutex<Int32?>(nil)
        let executable = shell
        let args = windowsArguments(script)
        let task = Task {
            try await SystemCommandRunner().runCancellable(executable, args, environment: nil, seconds: 13, onStderr: { line in
                if line.hasPrefix("ready:"), let child = Int32(line.dropFirst(6)), child > 0 {
                    pid.withLock { $0 = child }
                    started.fulfill()
                }
            })
        }
        defer { task.cancel() }
        await fulfillment(of: [started], timeout: startTimeout)
        guard let child = pid.withLock({ $0 }) else {
            _ = try await task.value
            return XCTFail("The child did not report its PID")
        }
        let process = try XCTUnwrap(OpenProcess(DWORD(SYNCHRONIZE), false, DWORD(bitPattern: child)))
        defer { CloseHandle(process) }
        XCTAssertEqual(WaitForSingleObject(process, 0), DWORD(WAIT_TIMEOUT))
        let start = ContinuousClock().now
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { XCTAssertLessThan(start.duration(to: .now), limit) }
        XCTAssertEqual(WaitForSingleObject(process, 1000), DWORD(WAIT_OBJECT_0))
    }

    func testWindowsNativeSpawnHandleListVariants() throws {
        let executable = OortSystem.windowsPath(try OortSystem.windowsSystemTool("tar.exe"))
        var security = SECURITY_ATTRIBUTES()
        security.nLength = DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size)
        security.bInheritHandle = true
        func null(_ access: DWORD) throws -> HANDLE {
            let handle = "NUL".withCString(encodedAs: UTF16.self) {
                CreateFileW($0, access, DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE), &security,
                            DWORD(OPEN_EXISTING), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
            }
            let opened = try XCTUnwrap(handle)
            guard opened != INVALID_HANDLE_VALUE else { throw POSIXError(.EIO) }
            return opened
        }
        let input = try null(GENERIC_READ)
        defer { CloseHandle(input) }
        let sink = try null(DWORD(bitPattern: GENERIC_WRITE))
        defer { CloseHandle(sink) }
        let stderr = try null(DWORD(bitPattern: GENERIC_WRITE))
        defer { CloseHandle(stderr) }
        var reader: HANDLE?, writer: HANDLE?
        guard CreatePipe(&reader, &writer, &security, 0), let reader, let writer else {
            return XCTFail("CreatePipe: Win32 \(GetLastError())")
        }
        defer { CloseHandle(reader); CloseHandle(writer) }

        for (kind, output) in [("NUL", sink), ("pipe", writer)] {
            for duplicate in [false, true] {
                for explicit in [false, true] {
                    let label = "stdout=\(kind) duplicate=\(duplicate) env=\(explicit ? "explicit" : "empty")"
                    var handles = [input, output, stderr] + (duplicate ? [output] : [])
                    var environment: [WCHAR] = explicit ? Array("OORT_TEST_MARKER=fixture".utf16) + [0, 0] : [0, 0]
                    var command = Array("\"\(executable)\" --version".utf16) + [0]
                    var size: SIZE_T = 0
                    _ = InitializeProcThreadAttributeList(nil, 1, 0, &size)
                    let memory = try XCTUnwrap(HeapAlloc(GetProcessHeap(), 0, size))
                    defer { HeapFree(GetProcessHeap(), 0, memory) }
                    let attributes = OpaquePointer(memory)
                    guard InitializeProcThreadAttributeList(attributes, 1, 0, &size) else {
                        XCTFail("\(label): InitializeProcThreadAttributeList Win32 \(GetLastError())"); continue
                    }
                    let (stage, code) = handles.withUnsafeMutableBufferPointer { list -> (String, DWORD) in
                        defer { DeleteProcThreadAttributeList(attributes) }
                        guard UpdateProcThreadAttribute(attributes, 0, 0x0002_0002, list.baseAddress,
                                                        SIZE_T(list.count * MemoryLayout<HANDLE>.stride), nil, nil) else {
                            return ("UpdateProcThreadAttribute", GetLastError())
                        }
                        var startup = STARTUPINFOEXW()
                        startup.StartupInfo.cb = DWORD(MemoryLayout<STARTUPINFOEXW>.size)
                        startup.StartupInfo.dwFlags = DWORD(STARTF_USESTDHANDLES)
                        startup.StartupInfo.hStdInput = input
                        startup.StartupInfo.hStdOutput = output
                        startup.StartupInfo.hStdError = stderr
                        startup.lpAttributeList = attributes
                        var child = PROCESS_INFORMATION()
                        let flags = DWORD(CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW)
                        let result = executable.withCString(encodedAs: UTF16.self) { path in
                            command.withUnsafeMutableBufferPointer { argv in
                                environment.withUnsafeMutableBufferPointer { env in
                                    withUnsafeMutablePointer(to: &startup) { info -> DWORD in
                                        CreateProcessW(path, argv.baseAddress, nil, nil, true, flags, env.baseAddress.map(UnsafeMutableRawPointer.init),
                                                       nil, info.pointer(to: \.StartupInfo)!, &child) ? 0 : GetLastError()
                                    }
                                }
                            }
                        }
                        if result == 0 {
                            // Diagnostic only: do not let the child execute outside its job.
                            XCTAssertTrue(TerminateProcess(child.hProcess, 0), label)
                            XCTAssertEqual(WaitForSingleObject(child.hProcess, 5000), DWORD(WAIT_OBJECT_0), label)
                            CloseHandle(child.hThread)
                            CloseHandle(child.hProcess)
                        }
                        return ("CreateProcessW", result)
                    }
                    print("spawn fixture \(label) \(stage) Win32 \(code)")
                    if !duplicate { XCTAssertEqual(code, 0, "\(label): \(stage)") }
                }
            }
        }
    }
    #endif

    private func command(_ unix: String, windows: String) -> [String] {
        #if os(Windows)
        windowsArguments(windows)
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

    #if os(Windows)
    func testWindowsBoundedCommandCapturesStdoutWithEachEnvironment() async throws {
        let executable = try OortSystem.windowsSystemTool("tar.exe")
        let arguments = ["--version"]
        let runner = SystemCommandRunner()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: file, options: .withoutOverwriting)
        defer { try? FileManager.default.removeItem(at: file) }
        let environments: [(String, [String: String])] = [
            ("empty", [:]), ("explicit", ["OORT_TEST_MARKER": "fixture"]),
        ]
        for (name, environment) in environments {
            var expected: String?
            do {
                let output = try FileHandle(forWritingTo: file)
                defer { try? output.close() }
                try output.truncate(atOffset: 0)
                let result = try await runner.runCancellable(executable, arguments, environment: environment, output: output)
                XCTAssertEqual(result, CommandResult(status: 0, stdout: "", stderr: ""), "file, \(name)")
                expected = try String(contentsOf: file, encoding: .utf8)
                XCTAssertFalse(expected?.isEmpty ?? true, "file, \(name)")
            } catch { XCTFail("file, \(name): \(error.localizedDescription)") }
            do {
                let result = try await runner.runCancellable(executable, arguments, environment: environment)
                XCTAssertEqual(result.status, 0, "pipe, \(name)")
                XCTAssertEqual(result.stderr, "", "pipe, \(name)")
                XCTAssertFalse(result.stdout.isEmpty, "pipe, \(name)")
                if let expected { XCTAssertEqual(result.stdout, expected, "pipe, \(name)") }
            } catch { XCTFail("pipe, \(name): \(error.localizedDescription)") }
        }
    }
    #endif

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
                                    windows: "[Console]::WriteLine([Environment]::CurrentDirectory); exit ([Console]::OpenStandardInput().ReadByte())"),
                                    environment: environment, currentDirectory: directory, input: Data([1]))
        let workingPath = result.stdout.trimmingCharacters(in: .newlines)
        #if os(Windows)
        XCTAssertEqual(workingPath.lowercased(), OortSystem.windowsPath(directory).trimmingCharacters(in: CharacterSet(charactersIn: "\\")).lowercased())
        XCTAssertEqual(result.status, 1)
        XCTAssertEqual(result.stderr, "")
        XCTAssertEqual(BoundedChild.quote(""), "\"\"")
        XCTAssertEqual(BoundedChild.quote("a b\\"), "\"a b\\\\\"")
        XCTAssertEqual(BoundedChild.quote("a\"b"), "\"a\\\"b\"")
        #else
        XCTAssertEqual(OortSystem.physicalSystemPath(workingPath), OortSystem.physicalSystemPath(directory.path))
        XCTAssertEqual(result.status, 128 + SIGPIPE)
        #endif
    }

    func testCancellableCommandTerminatesRunningProcess() async throws {
        #if os(Windows)
        try await assertCancelsWindowsProcess("[Console]::Error.Write(\"ready:$PID`n\"); [Threading.Thread]::Sleep(30000)",
                                              within: .seconds(3))
        #else
        let started = expectation(description: "process is running")
        let executable = shell
        let args = command("printf 'ready\\n' >&2; exec /bin/sleep 10", windows: "")
        let task = Task {
            try await SystemCommandRunner().runCancellable(executable, args, environment: nil, onStderr: { line in
                if line == "ready" { started.fulfill() }
            })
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
        #endif
    }

    func testCancellationDoesNotWaitForAnInheritedPipeOrIgnoredTerm() async throws {
        #if os(Windows)
        let windows = startDescendant("[Console]::Error.Write(\"ready:$PID`n\"); [Threading.Thread]::Sleep(30000)")
        try await assertCancelsWindowsProcess(windows + "\n[Threading.Thread]::Sleep(30000)", within: .seconds(8))
        #else
        let started = expectation(description: "child inherited the output pipe")
        let executable = shell
        // The pipe stays held for 20 s: only a cancellation that ignores it returns well before, whatever the runner's speed.
        let args = command("trap '' TERM; /bin/sleep 20 & printf 'ready\\n' >&2; wait", windows: "")
        let environment = environment
        let task = Task {
            try await SystemCommandRunner().runCancellable(executable, args, environment: environment, onStderr: { line in
                if line == "ready" { started.fulfill() }
            })
        }
        await fulfillment(of: [started], timeout: startTimeout)
        let clock = ContinuousClock()
        let start = clock.now
        task.cancel()
        do { _ = try await task.value; XCTFail("Expected cancellation") }
        catch is CancellationError { XCTAssertLessThan(start.duration(to: clock.now), .seconds(10)) }
        #endif
    }

    func testDeadlineBoundsSilentChildAndBlockedStdin() async throws {
        let clock = ContinuousClock()
        let start = clock.now
        // The child would stay silent for 30 s: a deadline of 1 s ends it long before, and the 15 s limit leaves a slow runner room.
        #if os(Windows)
        let executable = shell
        let args = command("", windows: "[Threading.Thread]::Sleep(30000)")
        #else
        let executable = URL(fileURLWithPath: "/bin/sleep")
        let args = ["30"]
        #endif
        do {
            _ = try await SystemCommandRunner().runCancellable(executable, args,
                environment: environment, input: Data(repeating: 1, count: 512 * 1024), seconds: 1)
            XCTFail("The command outlasted its deadline")
        } catch is CommandDeadline {
            XCTAssertLessThan(start.duration(to: clock.now), .seconds(15))
        }
    }

    func testDrainsBothStreamsAfterLeaderExit() async throws {
        #if os(Windows)
        let name = "CommandDrainFixture.exe"
        let seconds = 15.0
        #else
        let name = "CommandDrainFixture"
        let seconds = 8.0
        #endif
        #if os(macOS)
        let products = Bundle(for: CommandRunnerTests.self).bundleURL.deletingLastPathComponent()
        #else
        let products = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        #endif
        let executable = products.appendingPathComponent(name)
        let result = try await SystemCommandRunner().runCancellable(executable, [], environment: environment, seconds: seconds)
        XCTAssertEqual(result, CommandResult(status: 0, stdout: "leader:tail", stderr: "late\n"))
    }

    func testPostExitDrainStillHasDeadline() async throws {
        #if os(Windows)
        let windows = startDescendant("$leader.WaitForExit(); [Console]::Error.Write(\"held`n\"); [Threading.Thread]::Sleep(30000)") + "\nexit 0"
        let held = Mutex<ContinuousClock.Instant?>(nil)
        do {
            _ = try await SystemCommandRunner().runCancellable(shell, windowsArguments(windows),
                environment: environment, seconds: 25, onStderr: { line in
                    if line == "held" { held.withLock { $0 = .now } }
                })
            XCTFail("The command returned while a descendant still held the streams open")
        } catch is CommandDeadline {
            let afterExit = try XCTUnwrap(held.withLock { $0 })
            XCTAssertLessThan(afterExit.duration(to: .now), .seconds(7))
        }
        #else
        let start = ContinuousClock().now
        do {
            _ = try await SystemCommandRunner().runCancellable(shell, command("/bin/sleep 12 & exit 0", windows: ""),
                environment: environment, seconds: 10)
            XCTFail("The command returned while a descendant still held the streams open")
        } catch is CommandDeadline {
            XCTAssertLessThan(start.duration(to: .now), .seconds(7))
        }
        #endif
    }

    func testProgressExtendsAnInactivityDeadlineButRepeatedStatsDoNot() async throws {
        let runner = SystemCommandRunner()
        let progress: @Sendable (String) -> [Int64]? = { Int64($0).map { [$0] } }
        #if os(Windows)
        let seconds = 6.0
        #else
        // Each gap (1 s) stays far below the inactivity limit (3 s) while the whole run (5 s) exceeds it,
        // so a slow runner cannot trip the limit by itself and only real progress can keep the child alive.
        let seconds = 3.0
        #endif
        let result = try await runner.runCancellable(shell,
            command("for i in 1 2 3 4 5; do printf '%s\\n' \"$i\" >&2; /bin/sleep 1; done",
                    windows: "for ($i=1; $i -le 8; $i++) { [Console]::Error.Write(\"$i`n\"); [Threading.Thread]::Sleep(900) }"),
            environment: environment, seconds: seconds, activity: progress)
        XCTAssertEqual(result.status, 0)
        #if os(Windows)
        XCTAssertEqual(result.stderr, "1\n2\n3\n4\n5\n6\n7\n8\n")
        let repeated = Mutex(0)
        do {
            _ = try await runner.runCancellable(shell, windowsArguments(
                "for ($i=1; $i -le 8; $i++) { [Console]::Error.Write(\"1`n\"); [Threading.Thread]::Sleep(900) }"),
                environment: environment, seconds: seconds, activity: progress, onStderr: { line in
                    if line == "1" { repeated.withLock { $0 += 1 } }
                })
            XCTFail("Repeated statistics kept an inactive process alive")
        } catch is CommandDeadline { XCTAssertGreaterThanOrEqual(repeated.withLock { $0 }, 2) }
        #else
        // The child repeats the same line for 4 s, twice the 2 s limit: only a limit renewed by repeats lets it finish.
        do {
            _ = try await runner.runCancellable(shell,
                command("for i in 1 2 3 4 5 6 7 8; do printf '1\\n' >&2; /bin/sleep 0.5; done", windows: ""),
                environment: environment, seconds: 2, activity: progress)
            XCTFail("Repeated statistics kept an inactive process alive")
        } catch is CommandDeadline {}
        #endif
    }

    @MainActor
    func testWaitingForExitDoesNotServiceTheMainRunLoop() async throws {
        try checkWaitingForExit()
    }

    @MainActor
    private func checkWaitingForExit() throws {
        let runner = SystemCommandRunner()
        // On Unix close both pipes before exiting so even the synchronous path has to wait.
        let arguments = command("printf out; printf err >&2; exec 1>&- 2>&-; /bin/sleep 0.5; exit 7",
                                windows: "[Console]::Write('out'); [Console]::Error.Write('err'); [Threading.Thread]::Sleep(500); exit 7")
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
