import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Writes the exact bytes, without any newline translation, or stops with a failure.
private func emit(_ text: String, to handle: FileHandle) {
    do { try handle.write(contentsOf: Data(text.utf8)) } catch { exit(1) }
}

/// Returns once the leader has exited; the standard pipes are still open through this process.
private func waitForExit(of leader: Int32) {
    #if os(Windows)
    // The runner still holds the leader's process handle, so it can be opened after the leader has exited.
    if let process = OpenProcess(DWORD(SYNCHRONIZE), false, DWORD(leader)) {
        WaitForSingleObject(process, 15_000)
        CloseHandle(process)
    }
    #else
    while getppid() == leader { usleep(10_000) }
    #endif
}

let arguments = CommandLine.arguments
if arguments.count == 3, arguments[1] == "--after", let leader = Int32(arguments[2]) {
    waitForExit(of: leader)
    // Let the runner observe the leader's exit while both output pipes are still open.
    Thread.sleep(forTimeInterval: 1.2)
    emit("tail", to: .standardOutput)
    emit("late\n", to: .standardError)
    exit(0)
}

emit("leader:", to: .standardOutput)
let descendant = Process()
descendant.executableURL = URL(fileURLWithPath: arguments[0])
descendant.arguments = ["--after", String(ProcessInfo.processInfo.processIdentifier)]
do { try descendant.run() } catch { exit(1) }
exit(0)
