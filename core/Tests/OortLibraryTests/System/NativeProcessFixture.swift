import Foundation
#if os(Windows)
import WinSDK
#endif

enum NativeProcessFixture {
    static func terminate(_ pid: Int32) -> Bool {
        #if os(Windows)
        guard let process = OpenProcess(DWORD(PROCESS_TERMINATE), false, DWORD(bitPattern: pid)) else { return false }
        defer { CloseHandle(process) }
        return TerminateProcess(process, 1)
        #else
        return kill(pid, SIGKILL) == 0
        #endif
    }

    static func ended(_ pid: Int32) -> Bool {
        #if os(Windows)
        guard let process = OpenProcess(DWORD(SYNCHRONIZE), false, DWORD(bitPattern: pid)) else {
            return GetLastError() == DWORD(ERROR_INVALID_PARAMETER)
        }
        defer { CloseHandle(process) }
        return WaitForSingleObject(process, 0) == DWORD(WAIT_OBJECT_0)
        #else
        return kill(pid, 0) == -1 && errno == ESRCH
        #endif
    }

    static func pause(_ pid: Int32, paused: Bool) -> Bool {
        #if os(Windows)
        guard let list = CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPTHREAD), 0), list != INVALID_HANDLE_VALUE else { return false }
        defer { CloseHandle(list) }
        var entry = THREADENTRY32()
        entry.dwSize = DWORD(MemoryLayout<THREADENTRY32>.size)
        guard Thread32First(list, &entry) else { return false }
        var changed: [HANDLE] = []
        defer { for handle in changed { CloseHandle(handle) } }
        repeat {
            guard entry.th32OwnerProcessID == DWORD(bitPattern: pid) else { continue }
            guard let thread = OpenThread(DWORD(THREAD_SUSPEND_RESUME), false, entry.th32ThreadID) else {
                if paused { for handle in changed { ResumeThread(handle) } }
                return false
            }
            let result = paused ? SuspendThread(thread) : ResumeThread(thread)
            guard result != DWORD.max else {
                CloseHandle(thread)
                if paused { for handle in changed { ResumeThread(handle) } }
                return false
            }
            changed.append(thread)
        } while Thread32Next(list, &entry)
        return !changed.isEmpty
        #else
        return kill(pid, paused ? SIGSTOP : SIGCONT) == 0
        #endif
    }
}
