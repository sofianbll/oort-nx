import Synchronization
import XCTest
@testable import OortLibrary

/// `waitUntilExit` runs the current run loop while it waits: a SwiftUI update that started a command (Game options
/// reading the engine's ancestry for its Cheats row) re-entered itself and aborted.
final class SystemCommandRunnerTests: XCTestCase {
    #if os(Windows)
    func testWindowsExplicitEnvironmentsKeepSystemRootInBothRunners() async throws {
        let shell = try OortSystem.windowsSystemTool("WindowsPowerShell/v1.0/powershell.exe")
        let arguments = ["-NoProfile", "-NonInteractive", "-Command",
                         "[Console]::Write($env:SystemRoot + '|' + $env:OORT_TEST_MARKER)"]
        let expected = try XCTUnwrap(ProcessInfo.processInfo.environment.first {
            $0.key.uppercased() == "SYSTEMROOT"
        }?.value)
        let runner = SystemCommandRunner()
        let ordinary = try runner.run(shell, arguments, environment: [:], currentDirectory: nil)
        XCTAssertEqual(ordinary.status, 0)
        XCTAssertEqual(ordinary.stdout.caseInsensitiveCompare(expected + "|"), .orderedSame)
        let bounded = try await runner.runCancellable(shell, arguments,
            environment: ["systemroot": "ignored", "OORT_TEST_MARKER": "fixture"])
        XCTAssertEqual(bounded.status, 0)
        XCTAssertEqual(bounded.stdout.caseInsensitiveCompare(expected + "|fixture"), .orderedSame)
    }
    #endif

    private func sleepCommand() throws -> (URL, [String]) {
        #if os(Windows)
        (try OortSystem.windowsSystemTool("WindowsPowerShell/v1.0/powershell.exe"),
         ["-NoProfile", "-NonInteractive", "-Command", "[Threading.Thread]::Sleep(200)"])
        #else
        (URL(fileURLWithPath: "/bin/sleep"), ["0.2"])
        #endif
    }

    func testRunWaitsWithoutRunningTheRunLoop() throws {
        let (sleep, arguments) = try sleepCommand()
        let ran = Mutex(false)
        RunLoop.current.perform { ran.withLock { $0 = true } }
        let result = try SystemCommandRunner().run(sleep, arguments, environment: nil, currentDirectory: nil)
        XCTAssertEqual(result.status, 0)
        XCTAssertFalse(ran.withLock { $0 }, "Work queued on the run loop ran while the command was awaited")
        RunLoop.current.run(until: Date())
    }

    func testStreamWaitsWithoutRunningTheRunLoop() throws {
        let (sleep, arguments) = try sleepCommand()
        let ran = Mutex(false)
        RunLoop.current.perform { ran.withLock { $0 = true } }
        let result = try SystemCommandRunner().stream(sleep, arguments, environment: nil, currentDirectory: nil) { _ in }
        XCTAssertEqual(result.status, 0)
        XCTAssertFalse(ran.withLock { $0 }, "Work queued on the run loop ran while the command was awaited")
        RunLoop.current.run(until: Date())
    }
}
