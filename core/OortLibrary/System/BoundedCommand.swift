import Foundation

#if !os(Windows)
/// The leader stays unreaped until the group is stopped, so its group ID cannot be recycled.
final class BoundedChild: @unchecked Sendable {
    private static let live = Live()
    private final class Live: @unchecked Sendable {
        let lock = NSLock()
        var children: [pid_t: BoundedChild] = [:]
        var quitting = false
    }

    let pid: pid_t

    init(_ executable: URL, _ arguments: [String], environment: [String: String]?,
         directory: URL? = nil, input: FileHandle? = nil,
         output: FileHandle? = nil, error: FileHandle? = nil) throws {
        var args = ([executable.path] + arguments).map { strdup($0) }
        var env = (environment ?? ProcessInfo.processInfo.environment).map { strdup("\($0.key)=\($0.value)") }
        defer { (args + env).forEach { free($0) } }
        guard !args.contains(nil), !env.contains(nil) else { throw POSIXError(.ENOMEM) }
        args.append(nil)
        env.append(nil)
        let registry = Self.live
        registry.lock.lock()
        defer { registry.lock.unlock() }
        guard !registry.quitting else { throw CancellationError() }
        let child = try OortSystem.spawnCommand(executable.path, arguments: &args, environment: &env,
                                                directory: directory?.path, standard: [input, output, error])
        pid = child
        registry.children[child] = self
    }

    var status: Int32? {
        Self.live.lock.withLock {
            guard Self.live.children[pid] === self else { return nil }
            return OortSystem.commandStatus(pid)
        }
    }

    func stop() {
        let registry = Self.live
        registry.lock.withLock {
            if registry.children[pid] === self {
                registry.children.removeValue(forKey: pid)
                stopGroup()
            }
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
        kill(-pid, SIGKILL)
        let child = pid
        DispatchQueue.global(qos: .utility).async {
            while waitpid(child, nil, 0) == -1 && errno == EINTR {}
        }
    }
}

func checkPOSIX(_ error: Int32) throws {
    if error != 0 { throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO) }
}
#endif

package struct CommandDeadline: Error {}

struct BoundedCommandRunner: CommandRunning, Sendable {
    // macOS can close the streams after the leader exits under load. Bound an open pipe, not normal exit latency.
    static let postExitDrainSafetyLimit = 3.0

    let seconds: Double
    let cancellation: CommandCancellation

    func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
             currentDirectory: URL?) throws -> CommandResult {
        try run(executable, arguments, environment: environment, currentDirectory: currentDirectory, input: nil)
    }

    #if !os(Windows)
    func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
             currentDirectory: URL? = nil, input: Data?, output: FileHandle? = nil,
             onStderr: ((String) -> Void)? = nil, activity: ((String) -> [Int64]?)? = nil) throws -> CommandResult {
        try cancellation.check()
        let stdin = try input.map { _ in try Self.commandPipe() }
        let stdout = output == nil ? try Self.commandPipe() : nil
        let stderr = try Self.commandPipe()
        let writeEnd = stdin?.fileHandleForWriting
        if let writeEnd { try OortSystem.prepareCommandInput(writeEnd.fileDescriptor) }
        let child = try BoundedChild(executable, arguments, environment: environment, directory: currentDirectory,
            input: stdin?.fileHandleForReading, output: output ?? stdout?.fileHandleForWriting, error: stderr.fileHandleForWriting)
        defer { child.stop() }
        try stdin?.fileHandleForReading.close()
        try stdout?.fileHandleForWriting.close()
        try stderr.fileHandleForWriting.close()
        defer { try? writeEnd?.close() }
        var fds = [stdout?.fileHandleForReading, stderr.fileHandleForReading, writeEnd].enumerated().map {
            pollfd(fd: $0.element?.fileDescriptor ?? -1, events: Int16($0.offset == 2 ? POLLOUT : POLLIN), revents: 0)
        }
        for fd in fds.map(\.fd) where fd >= 0 {
            if fcntl(fd, F_SETFL, O_NONBLOCK) != 0 { try checkPOSIX(errno) }
        }
        var offset = 0
        var transcript = CommandTranscript()
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        let now = { ProcessInfo.processInfo.systemUptime }
        var deadline = now() + seconds
        var drainDeadline: Double?
        while true {
            try cancellation.check()
            if let status = child.status {
                if fds[0].fd < 0 && fds[1].fd < 0 {
                    return transcript.result(status, onStderr: onStderr)
                }
                if drainDeadline == nil { drainDeadline = now() + Self.postExitDrainSafetyLimit }
            }
            let instant = now()
            guard instant < deadline else { throw CommandDeadline() }
            let drainLimitReached = drainDeadline.map { instant >= $0 } ?? false
            // Nothing more to read: only the exit is awaited, a moment away.
            let interval: Int32 = drainLimitReached ? 0 : fds[0].fd < 0 && fds[1].fd < 0 ? 1 : 50
            if poll(&fds, nfds_t(fds.count), interval) < 0 {
                if errno == EINTR { continue }
                try checkPOSIX(errno)
            }
            // Drain buffered data from closed pipes even if the reader was rescheduled after the limit.
            if drainLimitReached, fds.prefix(2).contains(where: { $0.fd >= 0 && $0.revents & Int16(POLLHUP) == 0 }) {
                throw CommandDeadline()
            }
            for index in 0..<2 where fds[index].fd >= 0 && fds[index].revents != 0 {
                let count = read(fds[index].fd, &buffer, buffer.count)
                if count == 0 { fds[index].fd = -1; continue }
                if count < 0 {
                    if errno == EINTR || errno == EAGAIN { continue }
                    try checkPOSIX(errno)
                }
                try transcript.append(Data(buffer.prefix(count)), to: index, onStderr: onStderr, activity: activity) {
                    deadline = now() + seconds
                }
            }
            if let input, fds[2].fd >= 0, fds[2].revents != 0 {
                let count = input.withUnsafeBytes { bytes in
                    write(fds[2].fd, bytes.baseAddress?.advanced(by: offset), min(16 * 1024, bytes.count - offset))
                }
                if count > 0 { offset += count }
                if offset == input.count || (count < 0 && errno == EPIPE) {
                    fds[2].fd = -1
                    try writeEnd?.close()
                } else if count < 0 && errno != EINTR && errno != EAGAIN { try checkPOSIX(errno) }
            }
        }
    }

    static func commandPipe() throws -> Pipe {
        let pipe = Pipe()
        // Only the descriptors the child explicitly duplicates onto stdin/stdout/stderr may survive exec.
        for end in [pipe.fileHandleForReading, pipe.fileHandleForWriting] {
            let fd = end.fileDescriptor
            if fcntl(fd, F_SETFD, FD_CLOEXEC) != 0 { try checkPOSIX(errno) }
        }
        return pipe
    }
    #endif
}

struct CommandTranscript {
    private var collected = [Data(), Data()]
    private var lines = LineBuffer()
    private var unterminated = 0
    private var lastActivity: [Int64]?

    mutating func append(_ chunk: Data, to index: Int, onStderr: ((String) -> Void)?,
                         activity: ((String) -> [Int64]?)?, extendDeadline: () -> Void) throws {
        // On long transfers the progress lines matter, not an unbounded history of repeated stats.
        if index == 0, collected[0].count + chunk.count > 128 * 1024 * 1024 { throw POSIXError(.EFBIG) }
        if index == 1, collected[1].count >= 1024 * 1024 { collected[1].removeFirst(512 * 1024) }
        collected[index].append(chunk)
        guard index == 1, onStderr != nil || activity != nil else { return }
        if let newline = chunk.lastIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            unterminated = chunk.endIndex - newline - 1
        } else { unterminated += chunk.count }
        guard unterminated <= 1024 * 1024 else { throw POSIXError(.EFBIG) }
        for line in lines.append(chunk) {
            if let next = activity?(line), next != lastActivity {
                lastActivity = next
                extendDeadline()
            }
            onStderr?(line)
        }
    }

    mutating func result(_ status: Int32, onStderr: ((String) -> Void)?) -> CommandResult {
        if let onStderr { lines.finish().forEach(onStderr) }
        return .init(status: status, stdout: String(decoding: collected[0], as: UTF8.self),
                     stderr: String(decoding: collected[1], as: UTF8.self))
    }
}
