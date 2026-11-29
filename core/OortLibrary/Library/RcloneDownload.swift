import Crypto
import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The optional Drive helper is not part of the app or of the game build runtime.
public struct RcloneDownload: Sendable {
    public static let version = "1.75.2"
    public static let host = "downloads.rclone.org"
    // SHA-256 of the executable member of the already pinned release ZIP.
    private static let executableSHA256 = "af0257730173748dc9706ad3c83288bf3a0c5d5e9768fef20235e375e9d835e1"
    private static let partialArchive = "download.part"

    struct Release: Sendable {
        let url: URL
        let bytes: Int
        let sha256: String
        let member: String
        let executableBytes: Int
    }

    static let release = Release(
        url: URL(string: "https://\(host)/v\(version)/rclone-v\(version)-osx-arm64.zip")!,
        bytes: 32_648_708, sha256: "610ab7d48615135dfc60b763858b11a426a0d3d1160c1bb76fb0ae6011b02edd",
        member: "rclone-v\(version)-osx-arm64/rclone", executableBytes: 88_766_114)
    public static var downloadBytes: Int { release.bytes }

    public enum Failure: Error, Equatable, Sendable {
        case network, response, redirect, integrity, space, installation

        public var messageKey: String {
            switch self {
            case .network: return "Could not reach the rclone download server. Check your connection and retry."
            case .response, .redirect: return "The official rclone download did not complete. Retry."
            case .integrity: return "The rclone download could not be verified. Nothing was installed."
            case .space: return "There is not enough space on this Mac to install rclone."
            case .installation: return "Could not change Oort NX’s copy of rclone. Retry."
            }
        }
    }

    let directory: URL
    private let expectedSHA256: String
    private var executable: URL { directory.appendingPathComponent("rclone") }
    private static let receipt = "oort-install"
    private static let verification = Verification()

    /// Where a downloaded executable's signature is checked before it is installed (Apple's code signing on a Mac).
    private let verifier: (any ExecutableVerifier)?

    /// `verifier` checks the downloaded executable's signature; without one, nothing is ever installed.
    public init(supportRoot: URL, verifier: any ExecutableVerifier) {
        self.init(supportRoot: supportRoot, expectedSHA256: Self.executableSHA256, verifier: verifier)
    }

    init(supportRoot: URL, expectedSHA256: String, verifier: (any ExecutableVerifier)?) {
        directory = supportRoot.appendingPathComponent("DriveTools", isDirectory: true)
            .appendingPathComponent("rclone-\(Self.version)", isDirectory: true)
        self.expectedSHA256 = expectedSHA256
        self.verifier = verifier
    }

    private var parent: URL { directory.deletingLastPathComponent() }
    private var supportRoot: URL { parent.deletingLastPathComponent() }

    public var installedExecutable: URL? {
        guard Self.isDirectory(supportRoot), Self.isDirectory(parent), Self.isDirectory(directory),
              !Self.isLink(executable), RcloneStorageBackend.isExecutable(executable),
              Self.hasReceipt(in: directory),
              (try? FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()) == [Self.receipt, "rclone"],
              (try? withApprovedFile { _, _ in true }) == true
        else { return nil }
        return executable
    }

    private final class Verification: @unchecked Sendable {
        let lock = NSLock()
        var last: (stamp: String, checksum: String)?
    }

    private static func stamp(_ fd: Int32) throws -> String {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { throw Failure.integrity }
        return "\(info.st_dev):\(info.st_ino):\(info.st_size):\(OortSystem.modified(info).seconds):\(OortSystem.modified(info).nanoseconds):\(OortSystem.changed(info).seconds):\(OortSystem.changed(info).nanoseconds)"
    }

    private static func checksum(_ file: FileHandle) throws -> String {
        var hash = SHA256()
        while let bytes = try file.read(upToCount: 256 * 1024), !bytes.isEmpty { hash.update(data: bytes) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func withApprovedFile<T>(_ use: (FileHandle, String) throws -> T) throws -> T {
        let fd = open(executable.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw Failure.integrity }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        if expectedSHA256 == Self.executableSHA256, lseek(fd, 0, SEEK_END) != Self.release.executableBytes {
            throw Failure.integrity
        }
        try file.seek(toOffset: 0)
        let stamp = try Self.stamp(fd)
        let checksum = try Self.verification.lock.withLock {
            if let last = Self.verification.last, last.stamp == stamp { return last.checksum }
            let checksum = try Self.checksum(file)
            guard try Self.stamp(fd) == stamp else { throw Failure.integrity }
            Self.verification.last = (stamp, checksum)
            return checksum
        }
        guard checksum == expectedSHA256, try Self.stamp(fd) == stamp else { throw Failure.integrity }
        return try use(file, stamp)
    }

    private static func managedCopy(_ tool: URL) -> Self? {
        // Only compared, never installed: no verifier.
        let managed = Self(supportRoot: AppData.supportRoot, expectedSHA256: Self.executableSHA256, verifier: nil)
        let path = managed.executable.standardizedFileURL.path
        if tool.standardizedFileURL.path == path || tool.resolvingSymlinksInPath().path == path { return managed }
        return nil
    }

    static func requireApproved(_ tool: URL) throws {
        if let managed = managedCopy(tool), managed.installedExecutable == nil { throw Failure.integrity }
    }

    package static func identity(of tool: URL) -> String? {
        let path = tool.resolvingSymlinksInPath().path
        guard RcloneStorageBackend.isExecutable(tool), (try? requireApproved(tool)) != nil else { return nil }
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        guard let stamp = try? stamp(fd) else { return nil }
        return SHA256.hash(data: Data("\(tool.standardizedFileURL.path)\n\(path)\n\(stamp)".utf8))
            .map { String(format: "%02x", $0) }.joined()
    }

    final class Launchable {
        let url: URL
        private let scratch: URL?

        init(_ url: URL, scratch: URL? = nil) { self.url = url; self.scratch = scratch }
        deinit { if let scratch { try? FileManager.default.removeItem(at: scratch) } }
    }

    static func launchable(_ tool: URL) throws -> Launchable {
        guard let managed = managedCopy(tool) else { return Launchable(tool) }
        return try managed.launchable()
    }

    func launchable() throws -> Launchable {
        guard installedExecutable != nil else { throw Failure.integrity }
        return try withApprovedFile { file, approved in
            // Spawn the checked inode's private snapshot, never the replaceable installation pathname.
            var template = FileManager.default.temporaryDirectory.appendingPathComponent("oort-drive-XXXXXX").path.utf8CString
            guard let scratch = template.withUnsafeMutableBufferPointer({ buffer in
                mkdtemp(buffer.baseAddress!).map { URL(fileURLWithPath: String(cString: $0), isDirectory: true) }
            }) else { throw Failure.installation }
            let launch = Launchable(scratch.appendingPathComponent("rclone"), scratch: scratch)
            if !OortSystem.clone(file.fileDescriptor, to: launch.url.path) {
                try Data().write(to: launch.url, options: .withoutOverwriting)
                let output = try FileHandle(forWritingTo: launch.url)
                defer { try? output.close() }
                try file.seek(toOffset: 0)
                while let bytes = try file.read(upToCount: 256 * 1024), !bytes.isEmpty { try output.write(contentsOf: bytes) }
            }
            guard try Self.stamp(file.fileDescriptor) == approved else { throw Failure.integrity }
            guard chmod(launch.url.path, 0o500) == 0 else { throw Failure.installation }
            return launch
        }
    }

    package static func runCancellable(_ tool: URL, _ arguments: [String], environment: [String: String],
                                       seconds: Double = 60, activity: (@Sendable (String) -> [Int64]?)? = nil,
                                       onStderr: (@Sendable (String) -> Void)? = nil) async throws -> CommandResult {
        try Task.checkCancellation()
        let launch = try launchable(tool)
        defer { withExtendedLifetime(launch) {} }
        return try await SystemCommandRunner().runCancellable(launch.url, arguments, environment: environment,
                                                              seconds: seconds, activity: activity, onStderr: onStderr)
    }

    private static func isLink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    private static func isDirectory(_ url: URL) -> Bool {
        !isLink(url) && (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    private static func hasReceipt(in directory: URL) -> Bool {
        let receipt = directory.appendingPathComponent(Self.receipt)
        let values = try? receipt.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        return !isLink(receipt) && values?.isRegularFile == true && values?.fileSize == 0
    }

    public func moveInstalledCopyToTrash() throws {
        guard installedExecutable != nil else { throw Failure.installation }
        do { try OortSystem.trash(directory) }
        catch { throw Failure.installation }
    }

    public func install(progress: @escaping @MainActor @Sendable (Double) async -> Void) async throws -> URL {
        try await install(Self.release, transport: .ephemeral, progress: progress)
    }

    func install(_ release: Release, transport: URLSessionConfiguration,
                 available: (URL) throws -> Int? = { try $0.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity },
                 progress: @escaping @MainActor @Sendable (Double) async -> Void = { _ in }) async throws -> URL {
        let files = FileManager.default
        do {
            try Task.checkCancellation()
            guard RedirectPolicy.allows(release.url, origin: Self.release.url) else { throw Failure.redirect }
            if let installedExecutable { return installedExecutable }
            if !Self.isDirectory(supportRoot) {
                try files.createDirectory(at: supportRoot, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            }
            guard Self.isDirectory(supportRoot) else { throw Failure.installation }
            if !Self.isDirectory(parent) {
                do {
                    try files.createDirectory(at: parent, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                } catch where Self.isDirectory(parent) { /* Another installer created it. */ }
            }
            guard Self.isDirectory(parent) else { throw Failure.installation }
            let (stage, stageLease) = try await makeDownloadStage()
            defer {
                try? files.removeItem(at: stage)
                close(stageLease)
            }
            if let free = try available(parent), free < release.bytes + release.executableBytes { throw Failure.space }
            let archive = stage.appendingPathComponent("download.zip")
            try await Self.fetch(release, to: archive, configuration: transport, progress: progress)
            let payload = stage.appendingPathComponent("payload", isDirectory: true)
            try files.createDirectory(at: payload, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let candidate = payload.appendingPathComponent("rclone")
            try await Self.extract(release, archive: archive, to: candidate)
            guard verifier?.hasValidSignature(candidate) == true,
                  try Self.checksum(FileHandle(forReadingFrom: candidate)) == expectedSHA256 else { throw Failure.integrity }
            try Data().write(to: payload.appendingPathComponent(Self.receipt), options: .withoutOverwriting)
            try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: candidate.path)
            try Task.checkCancellation()
            guard OortSystem.rename(payload.path, directory.path, .noReplace) == 0 else {
                let error = errno
                if error == EEXIST, let installedExecutable { return installedExecutable }
                if error == ENOSPC { throw Failure.space }
                throw Failure.installation
            }
            return executable
        } catch {
            if Task.isCancelled { throw CancellationError() }
            if let failure = error as? Failure { throw failure }
            if Self.outOfSpace(error) { throw Failure.space }
            if error is URLError { throw Failure.network }
            throw Failure.installation
        }
    }

    private func makeDownloadStage() async throws -> (URL, Int32) {
        let parentFD = open(parent.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parentFD >= 0 else { throw Failure.installation }
        defer { close(parentFD) }
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(2)
        while flock(parentFD, LOCK_EX | LOCK_NB) != 0 {
            guard errno == EWOULDBLOCK, clock.now < deadline else { throw Failure.installation }
            try await Task.sleep(for: .milliseconds(20))
        }
        let files = FileManager.default
        let prefix = ".download-"
        // The parent lock covers the gap between creating a staging directory and locking that directory.
        for orphan in (try? files.contentsOfDirectory(atPath: parent.path)) ?? []
            where orphan.hasPrefix(prefix) && UUID(uuidString: String(orphan.dropFirst(prefix.count))) != nil {
            let fd = Self.lockStage(parentFD, orphan)
            guard fd >= 0 else { continue }
            defer { close(fd) }
            let url = parent.appendingPathComponent(orphan, isDirectory: true)
            if let entries = try? files.contentsOfDirectory(atPath: url.path),
               Set(entries).isSubset(of: [Self.partialArchive, "download.zip", "payload"]) {
                try? files.removeItem(at: url)
            }
        }
        try Task.checkCancellation()
        let name = prefix + UUID().uuidString
        let stage = parent.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let fd = Self.lockStage(parentFD, name)
        guard fd >= 0 else { try? files.removeItem(at: stage); throw Failure.installation }
        return (stage, fd)
    }

    private static func lockStage(_ parent: Int32, _ name: String) -> Int32 {
        let fd = openat(parent, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return -1 }
        var info = stat()
        if fstat(fd, &info) == 0, info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700,
           flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
        close(fd)
        return -1
    }

    private static func fetch(_ release: Release, to archive: URL, configuration: URLSessionConfiguration,
                              progress: @escaping @MainActor @Sendable (Double) async -> Void) async throws {
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        let partial = archive.deletingLastPathComponent().appendingPathComponent(partialArchive)
        try Data().write(to: partial, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: partial)
        let body = DownloadStream(release: release, output: output)
        let session = URLSession(configuration: configuration, delegate: body, delegateQueue: nil)
        defer {
            body.stop()
            session.invalidateAndCancel()
            try? output.close()
        }
        var request = URLRequest(url: release.url)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let task = session.dataTask(with: request)
        try await withTaskCancellationHandler {
            task.resume()
            for try await fraction in body.updates { await progress(fraction) }
        } onCancel: { task.cancel() }
        try Task.checkCancellation()
        try output.close()
        await progress(1)
        try Task.checkCancellation()
        // Only the length- and digest-checked archive is visible to the extractor.
        guard OortSystem.rename(partial.path, archive.path, .noReplace) == 0 else {
            if errno == ENOSPC { throw Failure.space }
            throw Failure.installation
        }
    }

    private static func extract(_ release: Release, archive: URL, to candidate: URL) async throws {
        try Task.checkCancellation()
        try Data().write(to: candidate, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: candidate)
        defer { try? output.close() }
        // Only the pinned member of an already verified archive is ever extracted; no archive path becomes a local path.
        let unzip = try await SystemCommandRunner().runCancellable(URL(fileURLWithPath: "/usr/bin/unzip"),
            ["-p", archive.path, release.member], environment: [:], output: output)
        guard unzip.status == 0 else {
            if unzip.status == 50 { throw Failure.space } // Info-ZIP: disk full.
            throw Failure.integrity
        }
        guard try candidate.resourceValues(forKeys: [.fileSizeKey]).fileSize == release.executableBytes else {
            throw Failure.integrity
        }
    }

    private static func outOfSpace(_ error: Error) -> Bool {
        let error = error as NSError
        return (error.domain == NSPOSIXErrorDomain && error.code == Int(ENOSPC))
            || (error.domain == NSCocoaErrorDomain && error.code == NSFileWriteOutOfSpaceError)
            || (error.userInfo[NSUnderlyingErrorKey] as? NSError).map(outOfSpace) == true
    }

    /// Caps the bytes written to staging. We buffer only progress; FoundationNetworking may queue body chunks
    /// before calling the delegate, so this is not a bound on URLSession's memory.
    final class DownloadStream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let release: Release
        private let output: FileHandle
        private let lock = NSLock()
        private var accepted = false
        private var stopped = false
        private var received = 0
        private var digest = SHA256()
        let updates: AsyncThrowingStream<Double, Error>
        private let feed: AsyncThrowingStream<Double, Error>.Continuation

        init(release: Release, output: FileHandle) {
            self.release = release
            self.output = output
            (updates, feed) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingNewest(1))
        }

        /// Wait for an in-flight write before the caller closes the file.
        func stop() { lock.withLock { stopped = true } }

        private func finish(_ error: Error? = nil) {
            stopped = true
            feed.finish(throwing: error)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            let allow = lock.withLock {
                guard !stopped else { return false }
                guard let http = response as? HTTPURLResponse,
                      RedirectPolicy.allows(http.url, origin: release.url), !(300..<400).contains(http.statusCode) else {
                    finish(Failure.redirect)
                    return false
                }
                let length = http.value(forHTTPHeaderField: "Content-Length")
                let matches = length.map { Int64($0.trimmingCharacters(in: .whitespaces)) == Int64(release.bytes) }
                    ?? (http.expectedContentLength == -1 || http.expectedContentLength == Int64(release.bytes))
                guard http.statusCode == 200, matches else {
                    finish(Failure.response)
                    return false
                }
                accepted = true
                return true
            }
            completionHandler(allow ? .allow : .cancel)
            if !allow { dataTask.cancel() } // FoundationNetworking ignores the response disposition.
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let cancel = lock.withLock {
                guard !stopped else { return false }
                guard accepted, data.count <= release.bytes - received else {
                    finish(Failure.response)
                    return true
                }
                do {
                    try output.write(contentsOf: data)
                    digest.update(data: data)
                    let previous = received
                    received += data.count
                    if received < release.bytes, received / (1024 * 1024) > previous / (1024 * 1024) {
                        feed.yield(Double(received) / Double(release.bytes))
                    }
                    return false
                } catch {
                    finish(error)
                    return true
                }
            }
            if cancel { dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            lock.withLock {
                guard !stopped else { return }
                if let error { finish(error); return }
                guard accepted, received == release.bytes else { finish(Failure.response); return }
                guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == release.sha256 else {
                    finish(Failure.integrity)
                    return
                }
                finish()
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard RedirectPolicy.allows(request.url, origin: release.url) else {
                lock.withLock { if !stopped { finish(Failure.redirect) } }
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    final class RedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        let origin: URL
        init(origin: URL) { self.origin = origin }

        static func allows(_ url: URL?, origin: URL) -> Bool {
            guard let url else { return false }
            return url.scheme == "https" && url.host == origin.host && (url.port == nil || url.port == 443)
                && url.user == nil && url.password == nil
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(Self.allows(request.url, origin: origin) ? request : nil)
        }
    }
}
