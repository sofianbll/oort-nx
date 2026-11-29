import Foundation
#if os(Windows)
import WinSDK
#endif

/// One optional rcd per backend. The lock guards process ownership, not concurrent RC requests.
final class RcloneRemoteControl: @unchecked Sendable {
    #if os(Windows)
    private static let study = ProcessInfo.processInfo.environment["OORT_RCD_STUDY"] ?? "baseline"
    private static func studyEnvironment(_ environment: [String: String], enabled: Bool) -> [String: String] {
        var result = environment
        if enabled { result["SystemRoot"] = ProcessInfo.processInfo.environment["SystemRoot"] }
        return result
    }

    private static func studySocketTag(_ socket: URL) -> DWORD? {
        var data = WIN32_FIND_DATAW()
        let handle = socketPath(socket).withCString(encodedAs: UTF16.self) { FindFirstFileW($0, &data) }
        guard let handle, handle != INVALID_HANDLE_VALUE else { return nil }
        defer { FindClose(handle) }
        return data.dwReserved0
    }
    #endif

    private static let directoryPrefix = "arcane-rc-"
    private static let gateName = "arcane-rc.lock"
    private static let temporary: URL = {
        if let path = ProcessInfo.processInfo.environment["TMPDIR"], path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: true)
        }
        return FileManager.default.temporaryDirectory
    }()
    private static var curl: URL {
        get throws {
            #if os(Windows)
            return try OortSystem.windowsSystemTool("curl.exe")
            #else
            return URL(fileURLWithPath: "/usr/bin/curl")
            #endif
        }
    }
    private static let sweep = Task.detached(priority: .utility) { reapOrphans(in: temporary) }
    private let lock = NSLock()
    private var session: Session?
    private var launching: RcloneDownload.Launchable?
    private var stopped = false
    private var retryAfter = 0.0

    #if !os(Windows)
    // Keep the daemon as the group leader, and give the watcher only the pipe's read end.
    // EOF means the owning app is gone (even after SIGKILL); group 0 cannot select a recycled PID.
    private static let watchedLaunch = """
        exec 3<&0
        (IFS= read -r unused <&3; kill -KILL 0) &
        exec "$@" </dev/null 3<&-
        """
    #endif

    private struct Session {
        let process: BoundedChild
        let executable: URL
        let flags: [String]
        let directory: URL
        let lease: OortSystem.DirectoryLease
        let owner: FileHandle?
        let log: SearchLog

        var socket: URL { directory.appendingPathComponent("s") }

        func stop() {
            process.stop()
            try? owner?.close()
            try? FileManager.default.removeItem(at: directory)
            withExtendedLifetime(lease) {}
        }
    }

    /// Reads what rclone writes for one fact, and keeps nothing else of it: a search Drive did not finish.
    private final class SearchLog: @unchecked Sendable {
        private let lock = NSLock()
        private var tail = Data()
        private var found = false
        private static let marker = Data("search result INCOMPLETE".utf8)
        #if os(Windows)
        let pipe: WindowsCommandPipe
        #else
        let pipe: Pipe
        #endif

        init() throws {
            pipe = try BoundedCommandRunner.commandPipe()
            #if os(Windows)
            let reader = pipe.fileHandleForReading
            DispatchQueue.global(qos: .utility).async { [weak self] in
                var buffer = [UInt8](repeating: 0, count: 4096)
                var count: DWORD = 0
                while buffer.withUnsafeMutableBytes({ ReadFile(reader._handle, $0.baseAddress, 4096, &count, nil) }),
                      count > 0, let self {
                    self.record(Data(buffer.prefix(Int(count))))
                }
            }
            #else
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty, let self else { handle.readabilityHandler = nil; return }
                self.record(chunk)
            }
            #endif
        }

        private func record(_ chunk: Data) {
            #if os(Windows)
            print("[RCD-TRACE] rclone: \(String(decoding: chunk, as: UTF8.self))")
            #endif
            lock.withLock {
                let seen = tail + chunk
                if seen.range(of: Self.marker) != nil { found = true }
                tail = Data(seen.suffix(Self.marker.count - 1))
            }
        }

        #if !os(Windows)
        deinit { pipe.fileHandleForReading.readabilityHandler = nil }
        #endif
        var sawIncompleteSearch: Bool { lock.withLock { found } }
    }

    deinit { stop() }

    func stop() {
        lock.withLock {
            stopped = true
            session?.stop()
            session = nil
            launching = nil
        }
    }

    var processID: Int32? {
        lock.withLock { session.flatMap { $0.process.status == nil ? $0.process.pid : nil } }
    }

    /// Whether Drive left anything out of a search since this rclone started.
    var sawIncompleteSearch: Bool { lock.withLock { session?.log.sawIncompleteSearch ?? false } }

    func call(_ operation: String, _ parameters: [String: Any], executable: URL,
              environment: [String: String], flags: [String], sensitive: Bool = false) async throws -> String? {
        guard let (payload, status) = try await request(operation, JSONSerialization.data(withJSONObject: parameters),
            executable: executable, environment: environment, flags: flags, sensitive: sensitive) else { return nil }
        switch status {
        case "200": return payload
        case "404":
            // An older server can also return 404 for an unsupported operation.
            let error = Self.error(in: payload)
            if (operation == "operations/list" && error == "error in ListJSON: directory not found")
                || (operation == "operations/stat" && error == "directory not found") {
                throw StorageBackendError.notFound
            }
            return nil
        default: return nil // The CLI preserves existing error classification without exposing the RC body.
        }
    }

    /// Like `call`, for a listing: a failure of Drive is classified here, since a command would only meet it again.
    func read(_ operation: String, _ parameters: Data, executable: URL,
              environment: [String: String], flags: [String]) async throws -> String? {
        guard let (payload, status) = try await request(operation, parameters, executable: executable,
                                                        environment: environment, flags: flags, sensitive: false) else { return nil }
        if status == "200" { return payload }
        if let error = Self.error(in: payload), let failure = CloudLibraryFailure.rclone(error, status: 1) { throw failure }
        return nil
    }

    private static func error(in payload: String) -> String? {
        struct Failure: Decodable { let error: String }
        return (try? JSONDecoder().decode(Failure.self, from: Data(payload.utf8)))?.error
    }

    private func request(_ operation: String, _ parameters: Data, executable: URL, environment: [String: String],
                         flags: [String], sensitive: Bool) async throws -> (payload: String, status: Substring)? {
        try Task.checkCancellation()
        try RcloneDownload.requireApproved(executable)
        let body = String(decoding: parameters, as: UTF8.self)
        // Sweep happens once off the UI executor without delaying a request or its cancellation.
        _ = Self.sweep
        try Task.checkCancellation()
        guard let current = try lock.withLock({ () throws -> Session? in
            if stopped { throw CancellationError() }
            if let session, session.process.status == nil, session.executable == executable, session.flags == flags { return session }
            session?.stop()
            session = nil
            launching = nil
            guard ProcessInfo.processInfo.systemUptime >= retryAfter else { return nil }
            if let (started, launch) = Self.launch(executable: executable, environment: environment, flags: flags) {
                session = started
                launching = launch
            }
            if session == nil { backOff() }
            return session
        }) else { return nil }

        // rcd creates the socket as it starts listening; it has failed only once it exits. Under load rclone 1.75.2
        // took 3.5 to 9.5 s to bind (0.06 s idle), so the start shares the request's budget instead of a timer of its own.
        let socket = current.socket
        #if os(Windows)
        let end = ProcessInfo.processInfo.systemUptime + 4
        let fileReady = {
            if Self.study.contains("ready") || Self.study == "all" { return Self.studySocketTag(socket) == 0x8000_0023 }
            return FileManager.default.fileExists(atPath: socket.path)
        }
        let clientEnvironment = Self.studyEnvironment([:], enabled: Self.study == "all")
        #else
        let end = ProcessInfo.processInfo.systemUptime + (sensitive ? 300 : 60)
        let fileReady = { FileManager.default.fileExists(atPath: socket.path) }
        let clientEnvironment: [String: String] = [:]
        #endif
        while !fileReady(),
              ProcessInfo.processInfo.systemUptime < end, lock.withLock({ session?.process === current.process && current.process.status == nil }) {
            do { try await Task.sleep(nanoseconds: 20_000_000) }
            catch { if sensitive { discard(current) }; throw error }
        }
        // curl reads 0 as no limit; its runner still ends the call within the request's budget.
        let remaining = max(end - ProcessInfo.processInfo.systemUptime, 1)
        let ready = fileReady()
        #if os(Windows)
        print("[RCD-TRACE] readiness=\(ready) Foundation=\(FileManager.default.fileExists(atPath: socket.path)) tag=\(String(describing: Self.studySocketTag(socket))) processStatus=\(String(describing: current.process.status))")
        #endif
        if ready {
            lock.withLock {
                if session?.process === current.process { launching = nil }
            }
        }
        let result: CommandResult?
        do {
            result = ready ? try await SystemCommandRunner().runCancellable(Self.curl,
                Self.request(socket: socket, operation: operation, body: sensitive ? "@-" : body,
                             timeout: String(format: "%.3f", remaining)),
                environment: clientEnvironment, input: sensitive ? Data(body.utf8) : nil, seconds: remaining + (sensitive ? 5 : 2)) : nil
        } catch is CancellationError {
            if sensitive || operation == "operations/copyfile" { discard(current) }
            throw CancellationError()
        }
        catch {
            #if os(Windows)
            print("[RCD-TRACE] curl launch/run: \(error.localizedDescription)")
            #endif
            discard(current); return nil
        }
        #if os(Windows)
        print("[RCD-TRACE] curl status=\(String(describing: result?.status)) stderr=\(result?.stderr ?? "")")
        #endif
        try lock.withLock {
            if stopped { throw CancellationError() }
            if (!ready || result?.status == 7 || result?.status == 28), session?.process === current.process {
                session?.stop()
                session = nil
                launching = nil
                if !ready { backOff() }
            }
        }
        guard let result, result.status == 0, let footer = result.stdout.lastIndex(of: "\n") else { return nil }
        return (String(result.stdout[..<footer]), result.stdout[result.stdout.index(after: footer)...])
    }

    private func backOff() { retryAfter = ProcessInfo.processInfo.systemUptime + 30 }

    private func discard(_ current: Session) {
        lock.withLock {
            guard session?.process === current.process else { return }
            session?.stop()
            session = nil
            launching = nil
        }
    }

    private static func launch(executable: URL, environment: [String: String], flags: [String])
        -> (Session, RcloneDownload.Launchable)? {
        guard let launch = try? RcloneDownload.launchable(executable) else {
            #if os(Windows)
            print("[RCD-TRACE] launchable failed")
            #endif
            return nil
        }
        guard let (directory, lease) = sessionDirectory(in: temporary) else {
            #if os(Windows)
            print("[RCD-TRACE] sessionDirectory failed temporary=\(socketPath(temporary))")
            #endif
            return nil
        }

        let socket = directory.appendingPathComponent("s")
        let path = socketPath(socket)
        #if os(Windows)
        let maximum = 108
        #else
        let maximum = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
        #endif
        do {
            guard path.utf8.count < maximum else { throw POSIXError(.ENAMETOOLONG) }
            let log = try SearchLog()
            defer { try? log.pipe.fileHandleForWriting.close() }
            // Socket activation or rclone's environment can otherwise override the transport.
            let environment = environment.filter { !["LISTEN_PID", "LISTEN_FDS", "LISTEN_FDNAMES", "RCLONE_RC_ADDR"].contains($0.key.uppercased()) }
            let arguments = ["rcd", "--rc-addr", "unix://\(path)", "--rc-no-auth"] + flags
            #if os(Windows)
            let owner: FileHandle? = nil
            let serverEnvironment = studyEnvironment(environment, enabled: study.hasPrefix("server") || study == "all")
            print("[RCD-TRACE] spawn path=\(path) bytes=\(path.utf8.count) SystemRoot=\(serverEnvironment["SystemRoot"] != nil)")
            let process = try BoundedChild(launch.url, arguments + ["-vv"], environment: serverEnvironment, error: log.pipe.fileHandleForWriting)
            print("[RCD-TRACE] spawned pid=\(process.pid)")
            #else
            let lifetime = try BoundedCommandRunner.commandPipe()
            let owner = lifetime.fileHandleForWriting
            defer { try? lifetime.fileHandleForReading.close() }
            let process = try BoundedChild(URL(fileURLWithPath: "/bin/sh"),
                ["-c", watchedLaunch, "oort-rcd", launch.url.path] + arguments, environment: environment,
                input: lifetime.fileHandleForReading, error: log.pipe.fileHandleForWriting)
            #endif
            return (Session(process: process, executable: executable, flags: flags, directory: directory, lease: lease,
                            owner: owner, log: log), launch)
        } catch {
            #if os(Windows)
            print("[RCD-TRACE] launch failed: \(error.localizedDescription)")
            #endif
            try? FileManager.default.removeItem(at: directory)
            withExtendedLifetime(lease) {}
            return nil
        }
    }

    private static func socketPath(_ socket: URL) -> String {
        #if os(Windows)
        OortSystem.windowsPath(socket)
        #else
        socket.path
        #endif
    }

    private static func request(socket: URL, operation: String, body: String, timeout: String) -> [String] {
        ["-q", "--silent", "--show-error", "--noproxy", "*", "--unix-socket", socketPath(socket), "--connect-timeout", "1",
         "--max-time", timeout, "--header", "Content-Type: application/json", "--data-binary", body,
         "--write-out", "\n%{http_code}", "http://localhost/\(operation)"]
    }

    /// A new private folder for one rcd, already leased.
    static func sessionDirectory(in temporary: URL) -> (URL, OortSystem.DirectoryLease)? {
        // Created and leased in one step for every sweep: unleased and empty, the folder would look orphaned.
        gated(in: temporary) {
            #if os(Windows)
            let directory = temporary.appendingPathComponent(directoryPrefix + UUID().uuidString.prefix(6), isDirectory: true)
            do { try OortSystem.makeCredentialDirectory(directory) }
            catch { print("[RCD-TRACE] makeCredentialDirectory failed: \(error)"); return nil }
            #else
            guard let directory = try? OortSystem.temporaryPrivateDirectory(in: temporary, prefix: directoryPrefix) else { return nil }
            #endif
            let lease: OortSystem.DirectoryLease
            do { lease = try OortSystem.DirectoryLease(directory, ownerOnly: true) }
            catch {
                #if os(Windows)
                print("[RCD-TRACE] DirectoryLease failed: \(error)")
                #endif
                _ = OortSystem.removeEmptyDirectory(directory)
                return nil
            }
            return (directory, lease)
        }
    }

    /// Runs `body` under the folder's lock shared by every Oort process, which `flock` drops if one dies.
    private static func gated<T>(in temporary: URL, _ body: () -> T?) -> T? {
        #if os(Windows)
        do { return try OortSystem.withFileLock(at: temporary.appendingPathComponent(gateName), body) }
        catch { print("[RCD-TRACE] gate failed: \(error)"); return nil }
        #else
        let gate = open(temporary.appendingPathComponent(gateName).path, O_RDONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard gate >= 0 else { return nil }
        defer { close(gate) }
        // Only this user's own Oort processes may hold it, each for one create or remove.
        var info = stat()
        guard fstat(gate, &info) == 0, info.st_mode & S_IFMT == S_IFREG, info.st_uid == geteuid(),
              info.st_mode & 0o077 == 0 else { return nil }
        while flock(gate, LOCK_EX) != 0 { guard errno == EINTR else { return nil } }
        return body()
        #endif
    }

    static func reapOrphans(in temporary: URL) {
        let fm = FileManager.default
        for directory in (try? fm.contentsOfDirectory(at: temporary, includingPropertiesForKeys: nil)) ?? [] {
            let name = directory.lastPathComponent
            guard name.hasPrefix(directoryPrefix), name.utf8.count == directoryPrefix.utf8.count + 6 else { continue }
            // A live Arcane instance holds its own lease. If rcd has not bound yet, rmdir prevents it from binding later.
            guard let lease = gated(in: temporary, { () -> OortSystem.DirectoryLease? in
                guard let lease = try? OortSystem.DirectoryLease(directory, ownerOnly: true) else { return nil }
                if OortSystem.removeEmptyDirectory(directory) {
                    withExtendedLifetime(lease) {}
                    return nil
                }
                return lease
            }) else { continue }
            defer { withExtendedLifetime(lease) {} }
            #if os(Windows)
            // The job already kills orphaned daemons. Leave a nonempty slot until its endpoint type is proven.
            continue
            #else
            let socket = directory.appendingPathComponent("s")
            var info = stat()
            guard lstat(socket.path, &info) == 0, info.st_mode & S_IFMT == S_IFSOCK else { continue }
            let result = try? SystemCommandRunner.runBounded(curl,
                request(socket: socket, operation: "core/quit", body: "{}", timeout: "1"),
                seconds: 2)
            // Don't lose a live daemon's address if the quit request timed out.
            if result?.stdout.hasSuffix("\n200") == true || result?.status == 7 {
                if unlink(socket.path) == 0 || errno == ENOENT { _ = rmdir(directory.path) }
            }
            #endif
        }
    }
}
