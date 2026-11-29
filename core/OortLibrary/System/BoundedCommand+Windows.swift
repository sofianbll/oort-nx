#if os(Windows)
import Foundation
import WinSDK
import ucrt

/// The process stays in a job until the caller has drained its pipes or timed out.
final class BoundedChild: @unchecked Sendable {
    private final class Live: @unchecked Sendable {
        let lock = NSLock()
        var children: [Int32: BoundedChild] = [:]
        var quitting = false
    }

    private static let live = Live()
    private let process: HANDLE
    private let job: HANDLE
    let pid: Int32

    init(_ executable: URL, _ arguments: [String], environment: [String: String]?,
         directory: URL? = nil, input: FileHandle? = nil,
         output: FileHandle? = nil, error: FileHandle? = nil) throws {
        let live = Self.live
        live.lock.lock()
        defer { live.lock.unlock() }
        guard !live.quitting else { throw CancellationError() }
        guard let job = CreateJobObjectW(nil, nil) else { throw OortSystem.windowsError() }
        do {
            var limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
            limits.BasicLimitInformation.LimitFlags = DWORD(JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE)
            guard SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits,
                                          DWORD(MemoryLayout.size(ofValue: limits))) else {
                throw OortSystem.windowsError()
            }
            let child = try Self.spawn(executable, arguments, environment: environment, directory: directory,
                                       standard: [input, output, error])
            guard let process = child.hProcess, let thread = child.hThread else {
                if let process = child.hProcess { TerminateProcess(process, 1); CloseHandle(process) }
                if let thread = child.hThread { CloseHandle(thread) }
                throw POSIXError(.EIO)
            }
            defer { CloseHandle(thread) }
            guard AssignProcessToJobObject(job, process), ResumeThread(thread) != DWORD.max else {
                let failure = OortSystem.windowsError()
                TerminateProcess(process, 1)
                CloseHandle(process)
                throw failure
            }
            self.job = job
            self.process = process
            pid = Int32(bitPattern: child.dwProcessId)
            live.children[pid] = self
        } catch {
            CloseHandle(job)
            throw error
        }
    }

    var status: Int32? {
        Self.live.lock.withLock {
            guard Self.live.children[pid] === self, WaitForSingleObject(process, 0) == DWORD(WAIT_OBJECT_0) else {
                return nil
            }
            var code: DWORD = 0
            return GetExitCodeProcess(process, &code) ? Int32(bitPattern: code) : nil
        }
    }

    func stop() {
        Self.live.lock.withLock {
            guard Self.live.children[pid] === self else { return }
            Self.live.children.removeValue(forKey: pid)
            stopGroup()
        }
    }

    static func stopAll() {
        live.lock.withLock {
            live.quitting = true
            for child in live.children.values { child.stopGroup() }
            live.children.removeAll()
        }
    }

    private func stopGroup() {
        CloseHandle(job)
        CloseHandle(process)
    }

    private static func spawn(_ executable: URL, _ args: [String], environment: [String: String]?,
                              directory: URL?, standard: [FileHandle?]) throws -> PROCESS_INFORMATION {
        guard executable.isFileURL, directory?.isFileURL != false else { throw POSIXError(.EINVAL) }
        let path = OortSystem.windowsPath(executable)
        let working = directory.map(OortSystem.windowsPath)
        guard ([path] + args + [working ?? ""]).allSatisfy({ !$0.utf16.contains(0) }) else {
            throw POSIXError(.EINVAL)
        }
        var command = Array(([path] + args).map(quote).joined(separator: " ").utf16) + [0]
        let variables = environment ?? ProcessInfo.processInfo.environment
        guard variables.allSatisfy({ key, value in
            !key.isEmpty && !key.contains("=") && !key.utf16.contains(0) && !value.utf16.contains(0)
        }) else { throw POSIXError(.EINVAL) }
        let keys = variables.keys.sorted { $0.caseInsensitiveCompare($1) == .orderedAscending }
        var env = keys.flatMap { Array("\($0)=\(variables[$0]!)".utf16) + [0] } + (keys.isEmpty ? [0, 0] : [0])

        var pipes: [HANDLE?] = []
        defer { for handle in pipes { CloseHandle(handle) } }
        for (index, handle) in standard.enumerated() {
            pipes.append(try inheritable(handle, reading: index == 0))
        }
        var winsize: SIZE_T = 0
        _ = InitializeProcThreadAttributeList(nil, 1, 0, &winsize)
        guard winsize > 0, let memory = HeapAlloc(GetProcessHeap(), 0, winsize) else {
            throw OortSystem.windowsError()
        }
        defer { HeapFree(GetProcessHeap(), 0, memory) }
        let attributes = OpaquePointer(memory)
        guard InitializeProcThreadAttributeList(attributes, 1, 0, &winsize) else {
            throw OortSystem.windowsError()
        }
        return try pipes.withUnsafeMutableBufferPointer { handles in
            defer { DeleteProcThreadAttributeList(attributes) }
            // ProcThreadAttributeValue(2, false, true, false): inherit only these standard handles.
            guard UpdateProcThreadAttribute(attributes, 0, 0x0002_0002, handles.baseAddress,
                                            SIZE_T(handles.count * MemoryLayout<HANDLE?>.stride), nil, nil) else {
                throw OortSystem.windowsError()
            }
            var startup = STARTUPINFOEXW()
            startup.StartupInfo.cb = DWORD(MemoryLayout<STARTUPINFOEXW>.size)
            startup.StartupInfo.dwFlags = DWORD(STARTF_USESTDHANDLES)
            startup.StartupInfo.hStdInput = handles[0]
            startup.StartupInfo.hStdOutput = handles[1]
            startup.StartupInfo.hStdError = handles[2]
            startup.lpAttributeList = attributes
            let flags = DWORD(CREATE_SUSPENDED | EXTENDED_STARTUPINFO_PRESENT | CREATE_UNICODE_ENVIRONMENT | CREATE_NO_WINDOW)
            var child = PROCESS_INFORMATION()
            let launched = path.withCString(encodedAs: UTF16.self) { executable in
                command.withUnsafeMutableBufferPointer { line in
                    env.withUnsafeMutableBytes { variables in
                        func create(_ cwd: UnsafePointer<WCHAR>?) -> Bool {
                            withUnsafeMutablePointer(to: &startup) { extended in
                                extended.withMemoryRebound(to: STARTUPINFOW.self, capacity: 1) { base in
                                    CreateProcessW(executable, line.baseAddress, nil, nil, true, flags,
                                                   variables.baseAddress, cwd, base, &child)
                                }
                            }
                        }
                        if let working { return working.withCString(encodedAs: UTF16.self) { create($0) } }
                        return create(nil)
                    }
                }
            }
            guard launched else { throw OortSystem.windowsError() }
            return child
        }
    }

    private static func inheritable(_ file: FileHandle?, reading: Bool) throws -> HANDLE {
        if let file {
            let current = GetCurrentProcess()
            var handle: HANDLE?
            guard DuplicateHandle(current, file._handle, current, &handle, 0, true, DWORD(DUPLICATE_SAME_ACCESS)),
                  let handle else { throw OortSystem.windowsError() }
            return handle
        }
        var security = SECURITY_ATTRIBUTES()
        security.nLength = DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size)
        security.bInheritHandle = true
        let handle = "NUL".withCString(encodedAs: UTF16.self) {
            CreateFileW($0, reading ? GENERIC_READ : DWORD(bitPattern: GENERIC_WRITE), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE),
                        &security, DWORD(OPEN_EXISTING), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
        }
        guard let handle, handle != INVALID_HANDLE_VALUE else { throw OortSystem.windowsError() }
        return handle
    }

    /// The Windows C runtime treats a backslash before a quote differently from an ordinary backslash.
    static func quote(_ value: String) -> String {
        var out = "\"", slashes = 0
        for character in value.unicodeScalars {
            if character == "\\" { slashes += 1; continue }
            out += String(repeating: "\\", count: character == "\"" ? slashes * 2 + 1 : slashes)
            out.unicodeScalars.append(character)
            slashes = 0
        }
        return out + String(repeating: "\\", count: slashes * 2) + "\""
    }
}

struct WindowsCommandPipe {
    let fileHandleForReading: FileHandle
    let fileHandleForWriting: FileHandle

    init() throws {
        var read: HANDLE?, write: HANDLE?
        guard CreatePipe(&read, &write, nil, 0), let read, let write else { throw OortSystem.windowsError() }
        do { fileHandleForReading = try OortSystem.ownFileHandle(read, flags: _O_RDONLY) }
        catch { CloseHandle(read); CloseHandle(write); throw error }
        do { fileHandleForWriting = try OortSystem.ownFileHandle(write, flags: _O_WRONLY) }
        catch { CloseHandle(write); throw error }
    }
}

extension BoundedCommandRunner {
    static func commandPipe() throws -> WindowsCommandPipe { try WindowsCommandPipe() }

    func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
             currentDirectory: URL? = nil, input: Data?, output: FileHandle? = nil,
             onStderr: ((String) -> Void)? = nil, activity: ((String) -> [Int64]?)? = nil) throws -> CommandResult {
        try cancellation.check()
        let stdin = try input.map { _ in try Self.commandPipe() }
        let stdout = output == nil ? try Self.commandPipe() : nil
        let stderr = try Self.commandPipe()
        let child = try BoundedChild(executable, arguments, environment: environment, directory: currentDirectory,
                                     input: stdin?.fileHandleForReading, output: output ?? stdout?.fileHandleForWriting,
                                     error: stderr.fileHandleForWriting)
        defer { child.stop() }
        try stdin?.fileHandleForReading.close()
        try stdout?.fileHandleForWriting.close()
        try stderr.fileHandleForWriting.close()
        let writer = CommandInput()
        if let input, let end = stdin?.fileHandleForWriting {
            // The job being closed also closes every reader. A blocked writer then exits, without holding up cancellation.
            DispatchQueue.global(qos: .utility).async { writer.write(input, to: end) }
        }
        var readers = [stdout?.fileHandleForReading, stderr.fileHandleForReading]
        var transcript = CommandTranscript()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        let now = { ProcessInfo.processInfo.systemUptime }
        var deadline = now() + seconds
        var drainDeadline: Double?
        while true {
            try cancellation.check()
            try writer.check()
            if let status = child.status {
                if readers.allSatisfy({ $0 == nil }) { return transcript.result(status, onStderr: onStderr) }
                if drainDeadline == nil { drainDeadline = now() + Self.postExitDrainSafetyLimit }
            }
            let instant = now()
            guard instant < deadline, drainDeadline.map({ instant < $0 }) ?? true else { throw CommandDeadline() }
            var received = false
            for index in readers.indices {
                guard let file = readers[index] else { continue }
                let handle = file._handle
                var waiting: DWORD = 0
                guard PeekNamedPipe(handle, nil, 0, nil, &waiting, nil) else {
                    let code = GetLastError()
                    guard code == DWORD(ERROR_BROKEN_PIPE) || code == DWORD(ERROR_PIPE_NOT_CONNECTED) else {
                        throw OortSystem.windowsError(code)
                    }
                    readers[index] = nil
                    continue
                }
                guard waiting > 0 else { continue }
                var count: DWORD = 0
                let length = min(DWORD(buffer.count), waiting)
                let ok = buffer.withUnsafeMutableBytes { ReadFile(handle, $0.baseAddress, length, &count, nil) }
                guard ok else { throw OortSystem.windowsError() }
                guard count > 0 else { readers[index] = nil; continue }
                received = true
                try transcript.append(Data(buffer.prefix(Int(count))), to: index, onStderr: onStderr, activity: activity) {
                    deadline = now() + seconds
                }
            }
            if !received { Sleep(5) }
        }
    }

    private final class CommandInput: @unchecked Sendable {
        private let lock = NSLock()
        private var failure: DWORD?

        func write(_ input: Data, to file: FileHandle) {
            defer { try? file.close() }
            input.withUnsafeBytes { bytes in
                var offset = 0
                while offset < bytes.count {
                    var count: DWORD = 0
                    guard WriteFile(file._handle, bytes.baseAddress?.advanced(by: offset),
                                    DWORD(min(16 * 1024, bytes.count - offset)), &count, nil), count > 0 else {
                        let code = GetLastError()
                        if code != DWORD(ERROR_BROKEN_PIPE) && code != DWORD(ERROR_NO_DATA) &&
                            code != DWORD(ERROR_PIPE_NOT_CONNECTED) { lock.withLock { failure = code } }
                        return
                    }
                    offset += Int(count)
                }
            }
        }

        func check() throws {
            if let code = lock.withLock({ failure }) { throw OortSystem.windowsError(code) }
        }
    }
}
#endif
