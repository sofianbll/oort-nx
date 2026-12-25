import Foundation

public struct RcloneStorageBackend: StorageBackend {
    private static let staging = ".arcane-upload"
    private static let smallDownloadLimit: Int64 = 64 * 1024
    static let flags = RcloneConfiguration.driveFlags + ["--local-links=false", "--copy-links=false",
                                "--drive-chunk-size", "64M", "--multi-thread-streams", "4",
                                "--multi-thread-cutoff", "64M"]
    private let remote: String
    private let root: String
    private let executable: URL?
    private let config: URL?
    private let commandOverride: RcloneConfiguration.Run?
    private let referenceID: String?
    private var driveScope: CloudDriveScope?
    private var listing: RcloneListing?
    package var isReference: Bool { referenceID != nil }
    /// Folders are read together and once: several readers cost no more than one.
    package var readsTogether: Bool { listing != nil }
    let control: RcloneRemoteControl
    private let reader: RcloneReader
    package let leases: CloudTitleLeases
    /// The wait before a command Google refused for its rate is tried again; tests replace it.
    package var rateLimitPause: @Sendable (TimeInterval) async throws -> Void = { try await Task.sleep(nanoseconds: UInt64($0 * 1_000_000_000)) }

    /// `remote` is a configured rclone name (e.g. `gdrive`) or `:local:` with an absolute `root`.
    /// Credentials and unlocking stay in rclone's configuration, not the arguments or Arcane preferences.
    public init(remote: String, root: String, executable: URL? = nil, config: URL? = nil) {
        self.init(remote: remote, root: root, executable: executable, config: config,
                  control: RcloneRemoteControl(), leases: CloudTitleLeases(), commandOverride: nil)
    }

    package init(remote: String, root: String, executable: URL? = nil, config: URL? = nil,
                 readsConfiguration: Bool = false, run: @escaping RcloneConfiguration.Run) {
        self.init(remote: remote, root: root, executable: executable, config: config,
                  control: RcloneRemoteControl(), leases: CloudTitleLeases(), commandOverride: { executable, args, env in
            if !readsConfiguration, args.first == "listremotes" {
                struct Fixture: Encodable { let name: String; let type = "drive"; let source = "file" }
                return .init(status: 0, stdout: String(decoding: try JSONEncoder().encode([Fixture(name: remote)]), as: UTF8.self),
                             stderr: "")
            }
            return try await run(executable, args, env)
        })
    }

    private init(remote: String, root: String, executable: URL?, config: URL?,
                 control: RcloneRemoteControl, leases: CloudTitleLeases, commandOverride: RcloneConfiguration.Run?,
                 reader: RcloneReader? = nil, referenceID: String? = nil) {
        self.remote = remote
        self.root = root
        self.executable = executable
        self.config = config
        self.control = control
        self.reader = reader ?? RcloneReader(control: control)
        self.leases = leases
        self.commandOverride = commandOverride
        self.referenceID = referenceID
    }

    package func atRoot(_ root: String) -> Self {
        var backend = Self(remote: remote, root: root, executable: executable, config: config,
                           control: control, leases: leases, commandOverride: commandOverride, reader: reader,
                           referenceID: referenceID)
        backend.driveScope = driveScope
        backend.listing = listing
        backend.rateLimitPause = rateLimitPause
        return backend
    }

    package func descendant(ofRoot path: String) -> String? {
        let parent = root.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let prefix = parent.isEmpty ? "" : parent + "/"
        let child = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard root.hasPrefix("/") == path.hasPrefix("/"), CloudLibraryPreference.safePath(path),
              child.hasPrefix(prefix), child.count > prefix.count else { return nil }
        let relative = String(child.dropFirst(prefix.count))
        return relative.components(separatedBy: "/").contains("") ? nil : relative
    }

    /// One directory, metadata only. Keep duplicate names and directories so the caller can refuse them.
    package func directoryEntries(in prefix: String, withHashes: Bool = false) async throws
        -> [(name: String, isDirectory: Bool, object: StorageObject)] {
        let directory = try prefix.isEmpty ? basePath() : path(for: .init(prefix))
        if let entries = try await listed(prefix) {
            return entries.map { entry in
                (entry.name, entry.isDirectory, .init(key: .init(Self.join(prefix, entry.name)), size: entry.size,
                                                      hashes: withHashes ? entry.hashes : [:]))
            }
        }
        let items = try decode([Item].self, from: await run([
            "lsjson", directory, "--no-modtime", "--no-mimetype",
        ] + (withHashes ? ["--hash"] : []), listingFolder: true))
        if items.isEmpty { try await checkDirectory(try basePath(), prefix: prefix) }
        return try items.map {
            guard $0.path == $0.name, let isDirectory = $0.isDirectory else { throw StorageBackendError.invalidResponse }
            let key = prefix.isEmpty ? $0.name : prefix + "/" + $0.name
            return ($0.name, isDirectory, .init(key: .init(key), size: $0.size, hashes: $0.hashes ?? [:]))
        }
    }

    package func reference(folderID: String) -> Self? {
        guard remote != ":local:", CloudLibraryPreference.referenceFolderID(folderID) == folderID else { return nil }
        guard driveScope.map({ $0.reference == folderID }) ?? true else { return nil }
        var backend = Self(remote: remote, root: "", executable: executable, config: config,
                           control: control, leases: leases, commandOverride: commandOverride, reader: reader,
                           referenceID: folderID)
        backend.driveScope = driveScope
        backend.listing = listing
        backend.rateLimitPause = rateLimitPause
        return backend
    }

    package func resolveScope(reference: String?) async throws -> CloudDriveScope {
        let account = try await accountIdentity()
        guard let library = try await folderIdentity(root) else { throw CloudLibraryFailure.folderMissing }
        return .init(remote: remote, account: account, library: .init(path: root, id: library), reference: reference)
    }

    package func sourceFolder(_ path: String, in scope: CloudDriveScope) async throws -> CloudDriveScope.Folder? {
        guard scope.remote == remote, try await accountIdentity() == scope.account else { throw CloudLibraryFailure.scopeChanged }
        return try await folderIdentity(path).map { .init(path: path, id: $0) }
    }

    package func scoped(_ scope: CloudDriveScope) -> Self {
        var backend = self
        backend.driveScope = scope
        return backend
    }

    /// One read of this library, proved and ready; nil where the single commands must do (a local folder, a fixture,
    /// a library with no approved scope yet, an rclone that cannot serve).
    package func openListing() async throws -> RcloneListing? {
        guard let driveScope, let listing = try await unprovedListing() else { return nil }
        do { try await listing.verify(driveScope) } catch is RcloneListing.Unavailable { return nil }
        return listing
    }

    private func unprovedListing() async throws -> RcloneListing? {
        guard commandOverride == nil, !isReference, remote != ":local:", let executable = Self.findExecutable(preferred: executable)
        else { return nil }
        do { return RcloneListing(try await reader.connection(remote: remote, executable: executable, config: config)) }
        catch RcloneConfiguration.Failure.configuration { return nil }
    }

    /// The scope of an approved library as Drive has it now. A first approval goes through `resolveScope`.
    package func currentScope(reference: String?, sources path: String) async throws
        -> (scope: CloudDriveScope, sources: CloudDriveScope.Folder?) {
        do {
            if let listing = try await unprovedListing() {
                guard let library = try await listing.identity(of: root) else { throw CloudLibraryFailure.folderMissing }
                let sources = try await listing.identity(of: path).map { CloudDriveScope.Folder(path: path, id: $0) }
                return (.init(remote: remote, account: listing.account, library: .init(path: root, id: library), reference: reference), sources)
            }
        } catch is RcloneListing.Unavailable {}
        let scope = try await resolveScope(reference: reference)
        return (scope, try await sourceFolder(path, in: scope))
    }

    /// The same library read through `listing`. It answers listings and small files, and refuses every write.
    package func reading(_ listing: RcloneListing) -> Self {
        var backend = self
        backend.listing = listing
        return backend
    }

    /// Reads these folders together before they are asked one by one.
    package func warm(_ prefixes: [String]) async {
        guard let listing, let target = try? listingTarget() else { return }
        await listing.warm(prefixes.map { Self.join(target.path, $0) }, under: target.id)
    }

    private func listingTarget() throws -> (id: String, path: String) {
        if let referenceID { return (referenceID, root) }
        guard let target = scopedTarget else { throw CloudLibraryFailure.scopeChanged }
        return (target.folder.id, target.relative)
    }

    private static func join(_ parent: String, _ name: String) -> String {
        parent.isEmpty || name.isEmpty ? parent + name : parent + "/" + name
    }

    /// nil when the single command must answer.
    private func listed(_ prefix: String) async throws -> [RcloneListing.Entry]? {
        guard let listing else { return nil }
        let target = try listingTarget()
        do { return try await listing.entries(in: Self.join(target.path, prefix), under: target.id) }
        catch is RcloneListing.Unavailable { return nil }
    }

    package func verifyLibraryReadAccess() async throws {
        try await checkDirectory(basePath())
    }

    /// Ends the RC session when the cloud configuration is replaced or the app quits.
    public func stopRemoteControl() {
        control.stop()
        Task { [reader] in await reader.close() }
    }

    public static func findExecutable(preferred: URL? = nil) -> URL? {
        let environment = ProcessInfo.processInfo.environment
        return findExecutable(preferred: preferred,
                              path: environment["PATH"] ?? environment["Path"] ?? "",
                              systemDirectories: ["/opt/homebrew/bin", "/usr/local/bin"])
    }

    static func findExecutable(preferred: URL?, path: String, systemDirectories: [String]) -> URL? {
        if let preferred { return isExecutable(preferred) ? preferred : nil }
        return (systemDirectories + path.split(separator: OortSystem.commandPathSeparator).map(String.init))
            .compactMap(OortSystem.absoluteFilePath)
            .map { $0.appendingPathComponent(OortSystem.managedRcloneName) }
            .first(where: isExecutable)
    }

    public static func isExecutable(_ url: URL) -> Bool {
        url.isFileURL && FileManager.default.isExecutableFile(atPath: url.path)
            && (try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    public func list() async throws -> [StorageObject] {
        let base = try basePath()
        let exclude = "/\(Self.staging)/**"
        let items: [Item]
        if let output = try await rc("operations/list", [
            "fs": base, "remote": "", "opt": ["recurse": true, "filesOnly": true, "showHash": true],
            "_filter": ["ExcludeRule": [exclude]],
        ]) {
            items = try decode(ListResult.self, from: output).list
        } else {
            let output = try await run(["lsjson", base, "--recursive", "--files-only", "--hash", "--exclude", exclude],
                                       listingFolder: true)
            items = try decode([Item].self, from: output)
        }
        if items.isEmpty { try await checkDirectory(base) }
        return items.map {
            StorageObject(key: StorageObjectKey($0.path), size: $0.size, hashes: $0.hashes ?? [:])
        }
    }

    public func list(in prefix: StorageObjectKey) async throws -> [StorageObject] {
        try await list(in: prefix, withHashes: false)
    }

    public func rootDirectories() async throws -> [String] {
        let base = try basePath()
        if let entries = try await listed("") { return entries.filter(\.isDirectory).map(\.name) }
        let items: [Item]
        if let output = try await rc("operations/list", [
            "fs": base, "remote": "", "opt": ["dirsOnly": true, "noModTime": true, "noMimeType": true],
        ]) {
            items = try decode(ListResult.self, from: output).list
        } else {
            let output = try await run(["lsjson", base, "--dirs-only", "--no-modtime", "--no-mimetype",
                                        "--retries", "1", "--low-level-retries", "1", "--contimeout", "5s", "--timeout", "10s"],
                                       listingFolder: true)
            items = try decode([Item].self, from: output)
        }
        if items.isEmpty { try await checkDirectory(base) }
        return items.map(\.name)
    }

    package struct ArchiveEntry: Sendable {
        package let name: String
        package let id: String?
        package let isDirectory: Bool
        package let object: StorageObject

        package var normalizedName: String { name.precomposedStringWithCanonicalMapping.lowercased() }

        package static func requireUnambiguous(_ entries: [Self]) throws {
            let ids = entries.compactMap(\.id)
            guard Set(entries.map(\.normalizedName)).count == entries.count, Set(ids).count == ids.count else {
                throw CloudLibraryFailure.incomplete
            }
        }
    }

    /// Raw names and Drive object IDs, before rclone is asked to resolve a path by name.
    package func archiveEntries(in prefix: String) async throws -> [ArchiveEntry] {
        let directory = try prefix.isEmpty ? basePath() : path(for: .init(prefix))
        if let entries = try await listed(prefix) {
            return entries.map {
                ArchiveEntry(name: $0.name, id: $0.id, isDirectory: $0.isDirectory,
                             object: .init(key: .init(Self.join(prefix, $0.name)), size: $0.size, hashes: $0.hashes))
            }
        }
        let items: [Item]
        let listedParent: String
        if let output = try await rc("operations/list", [
            "fs": basePath(), "remote": prefix, "opt": ["noModTime": true, "noMimeType": true],
        ]) {
            items = try decode(ListResult.self, from: output).list
            // RC Path is relative to fs; CLI Path is relative to the directory argument.
            listedParent = prefix.isEmpty ? "" : prefix + "/"
        } else {
            let output = try await run(["lsjson", directory, "--no-modtime", "--no-mimetype"], listingFolder: true)
            items = try decode([Item].self, from: output)
            listedParent = ""
        }
        if items.isEmpty { try await checkDirectory(try basePath(), prefix: prefix) }
        return try items.map {
            guard $0.path.utf8.elementsEqual((listedParent + $0.name).utf8), let isDirectory = $0.isDirectory else {
                throw StorageBackendError.invalidResponse
            }
            let key = prefix.isEmpty ? $0.name : prefix + "/" + $0.name
            return ArchiveEntry(name: $0.name, id: $0.id, isDirectory: isDirectory,
                                object: .init(key: .init(key), size: $0.size, hashes: $0.hashes ?? [:]))
        }
    }

    @discardableResult
    package func archivePath(_ key: StorageObjectKey, directory: Bool) async throws -> Bool {
        _ = try path(for: key)
        var parent = ""
        let components = key.value.components(separatedBy: "/")
        for (index, name) in components.enumerated() {
            let matches = try await archiveEntries(in: parent).filter {
                $0.normalizedName == name.precomposedStringWithCanonicalMapping.lowercased()
            }
            try ArchiveEntry.requireUnambiguous(matches)
            guard let item = matches.first else { return false }
            guard item.name.utf8.elementsEqual(name.utf8),
                  item.isDirectory == (index < components.count - 1 || directory) else {
                throw CloudLibraryFailure.incomplete
            }
            parent = item.object.key.value
        }
        return true
    }

    package func list(in prefix: StorageObjectKey, withHashes: Bool) async throws -> [StorageObject] {
        let directory = try path(for: prefix)
        if let entries = try await listed(prefix.value) {
            return entries.filter { withHashes || !$0.isDirectory }.map {
                StorageObject(key: StorageObjectKey(prefix.value + "/" + $0.name), size: $0.size, hashes: withHashes ? $0.hashes : [:])
            }
        }
        let items: [Item]
        if let output = try await rc("operations/list", [
            "fs": basePath(), "remote": prefix.value, "opt": ["filesOnly": !withHashes, "showHash": withHashes],
        ]) {
            items = try decode(ListResult.self, from: output).list
        } else {
            let output = try await run(["lsjson", directory, withHashes ? "--hash" : "--files-only"],
                                       listingFolder: true)
            items = try decode([Item].self, from: output)
        }
        if items.isEmpty { try await checkDirectory(try basePath(), prefix: prefix.value) }
        return items.map {
            StorageObject(key: StorageObjectKey(prefix.value + "/" + $0.name), size: $0.size, hashes: $0.hashes ?? [:])
        }
    }

    package func tree(in prefix: StorageObjectKey, withHashes: Bool = true) async throws -> [StorageObject] {
        guard try await archivePath(prefix, directory: true) else { return [] }
        let target = try path(for: prefix)
        let items: [Item]
        do {
            items = try decode([Item].self, from: await run([
                "lsjson", target, "--recursive", "--no-modtime", "--no-mimetype",
            ] + (withHashes ? ["--hash-type", "MD5"] : [])))
        } catch StorageBackendError.notFound { return [] }
        // Include directories: a duplicate Drive directory makes all child paths ambiguous.
        let ids = items.compactMap(\.id)
        guard Set(items.map { $0.path.precomposedStringWithCanonicalMapping.lowercased() }).count == items.count,
              Set(ids).count == ids.count else { throw CloudLibraryFailure.incomplete }
        return items.filter { $0.isDirectory != true }.map {
            StorageObject(key: StorageObjectKey($0.path), size: $0.size, hashes: $0.hashes ?? [:])
        }
    }

    package func copyFiles(_ paths: [String], from local: URL, to key: StorageObjectKey,
                           reusing previous: StorageObjectKey?,
                           progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        guard !isReference, listing == nil else { throw StorageBackendError.invalidConfiguration }
        let reuse = try previous.map { ["--copy-dest", try path(for: $0)] } ?? []
        // Encode links on the source only. The local fixture must store the same sidecars as Drive.
        try await copyFiles(paths, from: ":local,links=true:" + local.path, to: path(for: key),
                            flags: reuse, progress: progress)
    }

    package func downloadFiles(_ paths: [String], from key: StorageObjectKey, to local: URL,
                               decodeLinks: Bool = false,
                               progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        guard local.isFileURL, OortSystem.absoluteFilePath(local.path) != nil else { throw StorageBackendError.invalidLocalFile }
        // Never ask rclone to create a symlink before Arcane has checked its target.
        guard !decodeLinks || !paths.contains(where: { $0.lowercased().hasSuffix(".rclonelink") }) else {
            throw StorageBackendError.invalidKey
        }
        try await copyFiles(paths, from: path(for: key), to: decodeLinks ? ":local,links=true:" + local.path : local.path,
                            flags: [], progress: progress)
    }

    private func copyFiles(_ paths: [String], from: String, to: String, flags: [String],
                           progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        guard !paths.isEmpty else { return }
        guard paths.allSatisfy({ !$0.hasPrefix("/") && CloudLibraryPreference.safePath($0) }) else {
            throw StorageBackendError.invalidKey
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("arcane-rclone-\(UUID())")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { throw CloudLibraryFailure.localWriteFailure(error, at: directory) as Error? ?? error }
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("paths")
        do {
            try Data((paths.joined(separator: "\n") + "\n").utf8).write(to: file)
        } catch { throw CloudLibraryFailure.localWriteFailure(error, at: directory) as Error? ?? error }
        _ = try await run(["copy", from, to, "--files-from-raw", file.path, "--checksum", "--immutable",
                           "--no-update-modtime", "--transfers", "4", "--checkers", "4",
                           "--buffer-size", "4M"] + flags, progress: progress,
                          localDestination: Self.localDestination(to))
    }

    private static func localDestination(_ argument: String) -> URL? {
        let local = [":local,links=true:", ":local:"].first(where: argument.hasPrefix)
            .map { String(argument.dropFirst($0.count)) } ?? argument
        return OortSystem.absoluteFilePath(local)
    }

    private func checkDirectory(_ base: String, prefix: String = "") async throws {
        struct Directory: Decodable { let IsDir: Bool }
        let directory: Directory?
        do {
            if let output = try await rc("operations/stat", [
                "fs": base, "remote": prefix, "opt": ["dirsOnly": true, "noModTime": true, "noMimeType": true],
            ]) {
                directory = try decode(StatResult<Directory>.self, from: output).item
            } else {
                let path = prefix.isEmpty ? base : base + (base.hasSuffix("/") || base.hasSuffix(":") ? "" : "/") + prefix
                let output = try await run(["lsjson", path, "--stat", "--no-modtime", "--no-mimetype",
                                            "--retries", "1", "--low-level-retries", "1", "--contimeout", "5s", "--timeout", "10s"],
                                           listingFolder: true)
                directory = try decode(Directory?.self, from: output)
            }
        } catch StorageBackendError.notFound { throw CloudLibraryFailure.folderMissing }
        guard directory?.IsDir == true else { throw CloudLibraryFailure.folderMissing }
    }

    public func put(_ source: URL, as object: StorageObject,
                    progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        try validateFingerprint(object)
        try await put(source, as: object, md5Only: false, progress: progress)
    }

    package func putSource(_ source: URL, as object: StorageObject,
                   progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        guard object.size >= 0, isHex(object.hashes["md5"], length: 32) else {
            throw StorageBackendError.invalidFingerprint
        }
        try await put(source, as: object, md5Only: true, progress: progress)
    }

    private func put(_ source: URL, as object: StorageObject, md5Only: Bool,
                     progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        guard !isReference, listing == nil else { throw StorageBackendError.invalidConfiguration }
        let final = try path(for: object.key)
        guard source.isFileURL, isRegularFile(source) else {
            throw StorageBackendError.invalidLocalFile
        }
        guard try await item(at: final) == nil else { throw StorageBackendError.alreadyExists }

        let temporary = try objectPath("\(Self.staging)/\(UUID().uuidString)")
        var createdFinal = false
        var publicationStarted = false
        do {
            _ = try await run(["copyto", source.path, temporary], progress: progress)
            progress?(StorageProgress(bytesTransferred: object.size, totalBytes: object.size, isVerifying: true))
            try await verify(object, at: temporary, md5Only: md5Only)
            publicationStarted = true
            if md5Only && remote == ":local:" {
                // rclone's local Move uses a replacing rename, so make the local publication exclusive.
                guard let destination = Self.localDestination(final), let staged = Self.localDestination(temporary) else {
                    throw StorageBackendError.invalidLocalFile
                }
                try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                        withIntermediateDirectories: true)
                try Task.checkCancellation()
                do { try OortSystem.renameEntry(staged, destination, mode: .noReplace) }
                catch let error as POSIXError where error.code == .EEXIST { throw StorageBackendError.alreadyExists }
                catch { throw StorageBackendError.publicationFailed }
                createdFinal = true
            } else {
                // Do not let moveto fall back to streaming data into the final key.
                _ = try await run(["moveto", temporary, final, "--ignore-existing", "--immutable", "--checksum",
                                   "--disable", "Copy", "--max-transfer", "0", "--retries", "1"])
                // A skipped move leaves our unique staging object behind, even for identical content.
                createdFinal = try await item(at: temporary) == nil
            }
            guard createdFinal else { throw StorageBackendError.alreadyExists }
            // The sources service verifies the published entry in a fresh directory listing for duplicates.
            if !md5Only { try await verify(object, at: final) }
        } catch {
            if Task.isCancelled {
                // The final name is not ours to clean up once publication might have reached Drive.
                if !publicationStarted {
                    let cleanup = Task.detached {
                        _ = try? await run(["deletefile", temporary, "--retries", "1", "--low-level-retries", "1",
                                            "--contimeout", "1s", "--timeout", "1s"])
                    }
                    let deadline = Task.detached {
                        try await Task.sleep(for: .seconds(2))
                        cleanup.cancel()
                    }
                    await cleanup.value
                    deadline.cancel()
                }
                throw CancellationError()
            }
            let cleanup = createdFinal && !md5Only ? [final, temporary] : [temporary]
            for target in cleanup {
                _ = try? await run(["deletefile", target, "--retries", "1", "--low-level-retries", "1",
                                    "--contimeout", "5s", "--timeout", "5s"])
            }
            throw error
        }
    }

    public func get(_ key: StorageObjectKey, to destination: URL,
                    progress: (@Sendable (StorageProgress) -> Void)?) async throws {
        let source = try path(for: key)
        guard destination.isFileURL else { throw StorageBackendError.invalidLocalFile }
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else { throw StorageBackendError.alreadyExists }
        // A listing read the size already; only its own downloads are this small.
        let size: Int64
        if listing == nil {
            guard let item = try await item(at: source) else { throw StorageBackendError.notFound }
            size = item.size
        } else { size = 0 }
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent(".arcane-download-\(UUID().uuidString)", isDirectory: true)
        do {
            try fm.createDirectory(at: staging, withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch { throw CloudLibraryFailure.localWriteFailure(error, at: staging) as Error? ?? StorageBackendError.invalidLocalFile }
        defer { try? fm.removeItem(at: staging) }
        let temporary: URL
        if try await listedDownload(key, to: staging.appendingPathComponent("rc")) {
            temporary = staging.appendingPathComponent("rc")
        } else if progress == nil, (1...Self.smallDownloadLimit).contains(size),
           try await rc("operations/copyfile", [
               "srcFs": basePath(), "srcRemote": key.value, "dstFs": ":local:" + staging.path, "dstRemote": "rc",
           ]) != nil {
            temporary = staging.appendingPathComponent("rc")
        } else {
            // A lost RC response can leave a partial download; the CLI uses a separate staging file.
            temporary = staging.appendingPathComponent("file")
            _ = try await run(["copyto", source, temporary.path], progress: progress, localDestination: staging)
        }
        try Task.checkCancellation()
        guard isRegularFile(temporary) else { throw StorageBackendError.invalidResponse }
        do { try fm.moveItem(at: temporary, to: destination) }
        catch let error as CocoaError where error.code == .fileWriteFileExists { throw StorageBackendError.alreadyExists }
        catch { throw CloudLibraryFailure.localWriteFailure(error, at: destination) as Error? ?? StorageBackendError.invalidLocalFile }
    }

    private func listedDownload(_ key: StorageObjectKey, to file: URL) async throws -> Bool {
        guard let listing else { return false }
        let target = try listingTarget()
        do { try await listing.download(Self.join(target.path, key.value), under: target.id, to: file) }
        catch is RcloneListing.Unavailable { return false }
        return true
    }

    public func delete(_ key: StorageObjectKey) async throws {
        _ = try await run(["deletefile", path(for: key)])
    }

    public func verify(_ object: StorageObject) async throws {
        try validateFingerprint(object)
        try await verify(object, at: path(for: object.key))
    }

    private func verify(_ object: StorageObject, at target: String, md5Only: Bool = false) async throws {
        guard let item = try await item(at: target, withHashes: true) else { throw StorageBackendError.notFound }
        guard item.size == object.size else { throw StorageBackendError.hashMismatch }
        if md5Only {
            guard isHex(item.hashes?["md5"], length: 32) else { throw StorageBackendError.hashMismatch }
            guard item.hashes?["md5"]?.lowercased() == object.hashes["md5"]?.lowercased() else {
                throw StorageBackendError.hashMismatch
            }
            return
        }
        let expected = object.hashes["sha256"]?.lowercased()
        if let actual = item.hashes?["sha256"], !actual.isEmpty {
            guard actual.lowercased() == expected else { throw StorageBackendError.hashMismatch }
            return
        }
        let output = try await run(["hashsum", "SHA-256", target, "--download"])
        let lines = output.split(separator: "\n")
        guard lines.count == 1, let digest = lines[0].split(separator: " ", maxSplits: 1).first,
              isHex(String(digest), length: 64) else { throw StorageBackendError.invalidResponse }
        guard digest.lowercased() == expected else {
            throw StorageBackendError.hashMismatch
        }
    }

    private func item(at path: String, withHashes: Bool = false) async throws -> Item? {
        let base = try basePath()
        let relative = String(path.dropFirst(base.count + (base.hasSuffix("/") ? 0 : 1)))
        if let output = try await rc("operations/stat", [
            "fs": base, "remote": relative, "opt": ["filesOnly": true, "showHash": withHashes],
        ]) { return try decode(StatResult<Item>.self, from: output).item }
        let output = try await run(["lsjson", path, "--stat", "--files-only"] + (withHashes ? ["--hash"] : []))
        return try decode(Item?.self, from: output)
    }

    private func rc(_ operation: String, _ parameters: [String: Any]) async throws -> String? {
        // A Drive command must authenticate with the checked configuration, not a cached RC filesystem.
        if commandOverride != nil || isReference || driveScope != nil { return nil }
        guard let binary = Self.findExecutable(preferred: executable) else { return nil }
        try await requireDrive()
        let environment = RcloneConfiguration.driveEnvironment(remote)
        do {
            return try await control.call(operation, parameters, executable: binary, environment: environment,
                flags: Self.flags + RcloneConfiguration.flags(config: config, environment: environment))
        } catch StorageBackendError.notFound where operation == "operations/list" {
            throw CloudLibraryFailure.folderMissing
        }
    }

    private func isRegularFile(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true
    }

    private func validateFingerprint(_ object: StorageObject) throws {
        guard object.size >= 0, isHex(object.hashes["sha256"], length: 64),
              object.hashes["md5"].map({ isHex($0, length: 32) }) ?? true else {
            throw StorageBackendError.invalidFingerprint
        }
    }

    private func isHex(_ value: String?, length: Int) -> Bool {
        guard let value else { return false }
        return value.utf8.count == length && value.utf8.allSatisfy { "0123456789abcdefABCDEF".utf8.contains($0) }
    }

    private func path(for key: StorageObjectKey) throws -> String {
        let components = key.value.components(separatedBy: "/")
        guard !components.contains(""), CloudLibraryPreference.safePath(key.value),
              components.first?.lowercased() != Self.staging else {
            throw StorageBackendError.invalidKey
        }
        return try objectPath(key.value)
    }

    private func objectPath(_ key: String) throws -> String {
        let base = try basePath()
        if remote == ":local:" {
            var candidate = URL(fileURLWithPath: root, isDirectory: true)
            if try OortSystem.observeFile(at: candidate)?.kind == .link { throw StorageBackendError.invalidKey }
            for component in key.split(separator: "/") {
                candidate.appendPathComponent(String(component))
                if try OortSystem.observeFile(at: candidate)?.kind == .link {
                    throw StorageBackendError.invalidKey
                }
            }
        }
        return base + (base.hasSuffix("/") || base.hasSuffix(":") ? "" : "/") + key
    }

    private func basePath() throws -> String {
        let name = remote.hasSuffix(":") ? String(remote.dropLast()) : remote
        guard config?.isFileURL != false else { throw StorageBackendError.invalidConfiguration }
        if remote == ":local:" {
            let local = OortSystem.portablePath(root)
            let tail = local.hasPrefix("/") ? local : String(local.dropFirst(2))
            guard OortSystem.absoluteFilePath(local) != nil, CloudLibraryPreference.validRoot(tail) else {
                throw StorageBackendError.invalidConfiguration
            }
            return remote + local
        }
        guard (isReference && root.isEmpty || CloudLibraryPreference.validRoot(root)),
              CloudLibraryPreference.validRemote(name)
        else { throw StorageBackendError.invalidConfiguration }
        let base = name + ":"
        if driveScope != nil && !isReference {
            guard let target = scopedTarget else { throw CloudLibraryFailure.scopeChanged }
            return base + target.relative
        }
        return base + root
    }

    private var scopedTarget: (folder: CloudDriveScope.Folder, relative: String)? {
        guard let scope = driveScope else { return nil }
        let cleaned = root.split(separator: "/").joined(separator: "/")
        let library = scope.library.path.split(separator: "/").joined(separator: "/")
        if cleaned == library { return (scope.library, "") }
        if let sources = scope.sources, cleaned == sources.path.split(separator: "/").joined(separator: "/") {
            return (sources, "")
        }
        let prefix = library + "/"
        guard cleaned.hasPrefix(prefix) else { return nil }
        return (scope.library, String(cleaned.dropFirst(prefix.count)))
    }

    private func binary() throws -> URL {
        guard let binary = Self.findExecutable(preferred: executable) else {
            throw StorageBackendError.backendUnavailable
        }
        return binary
    }

    package var transferTool: URL? { try? binary() }

    /// Google answers a rate limit with "use exponential backoff" and no duration (Drive API guide "Resolve
    /// errors"); rclone runs here with one low-level retry, so the wait between attempts is Oort's. Only the
    /// command the caller asked for waits: its inner probes fail at once and the whole command is tried again. A
    /// command that writes to Drive is not repeated, because Google may have applied it before refusing.
    private func run(_ arguments: [String], progress: (@Sendable (StorageProgress) -> Void)? = nil,
                     listingFolder: Bool = false, localDestination: URL? = nil,
                     checkingConfiguration: Bool = false, scopeProbe: Bool = false,
                     probingParent: String? = nil, diagnostic: Bool = false,
                     usingConfigSnapshot: Bool = false) async throws -> String {
        var attempt = 0
        while true {
            do {
                return try await runOnce(arguments, progress: progress, listingFolder: listingFolder,
                                         localDestination: localDestination, checkingConfiguration: checkingConfiguration,
                                         scopeProbe: scopeProbe, probingParent: probingParent, diagnostic: diagnostic,
                                         usingConfigSnapshot: usingConfigSnapshot)
            } catch CloudLibraryFailure.rateLimited {
                guard !scopeProbe, !checkingConfiguration, !usingConfigSnapshot, !isDriveWrite(arguments) else {
                    throw CloudLibraryFailure.rateLimited
                }
                // Every retry spent: the player is told how many, and one more try is scheduled (CloudRateLimitRetry).
                guard let delay = CloudLibraryFailure.rateLimitDelay(attempt: attempt) else {
                    throw CloudLibraryFailure.rateLimitedAfterRetries
                }
                attempt += 1
                try await rateLimitPause(delay)
            }
        }
    }

    private func isDriveWrite(_ arguments: [String]) -> Bool {
        switch arguments.first {
        case "deletefile", "moveto": return true
        case "copy", "copyto": return arguments.count > 2 && arguments[2].hasPrefix(remote + ":")
        default: return false
        }
    }

    private func runOnce(_ arguments: [String], progress: (@Sendable (StorageProgress) -> Void)? = nil,
                         listingFolder: Bool = false, localDestination: URL? = nil,
                         checkingConfiguration: Bool = false, scopeProbe: Bool = false,
                         probingParent: String? = nil, diagnostic: Bool = false,
                         usingConfigSnapshot: Bool = false) async throws -> String {
        try Task.checkCancellation()
        let writesToDrive = isDriveWrite(arguments)
        guard listing == nil || !writesToDrive else { throw StorageBackendError.invalidConfiguration }
        if writesToDrive, !isReference, let scope = driveScope, commandOverride == nil, !usingConfigSnapshot {
            let executable = try binary()
            let snapshot = try await RcloneConfigSnapshot.capture(executable: executable, config: config) {
                // Like every other command: the managed copy is verified again before it runs.
                try await RcloneDownload.runCancellable($0, $1, environment: $2)
            }
            defer { withExtendedLifetime(snapshot) {} }
            var checked = Self(remote: remote, root: root, executable: executable, config: snapshot.config).scoped(scope)
            checked.rateLimitPause = rateLimitPause
            return try await checked.runOnce(arguments, progress: progress, listingFolder: listingFolder,
                                         localDestination: localDestination, usingConfigSnapshot: true)
        }
        let flags = ["--use-json-log", "--stats", "1s", "--stats-log-level", "NOTICE"] + Self.flags
        let environment = RcloneConfiguration.driveEnvironment(remote)
        var referenceFlags: [String] = []
        if let referenceID, !checkingConfiguration, !scopeProbe {
            let prefix = (remote.hasSuffix(":") ? remote : remote + ":")
            switch arguments.first {
            case "lsjson":
                guard arguments.count > 1, arguments[1].hasPrefix(prefix) else {
                    throw StorageBackendError.invalidConfiguration
                }
            case "copy", "copyto":
                guard arguments.count > 2, arguments[1].hasPrefix(prefix),
                      Self.localDestination(arguments[2]) != nil else {
                    throw StorageBackendError.invalidConfiguration
                }
            default: throw StorageBackendError.invalidConfiguration
            }
            referenceFlags = ["--drive-root-folder-id=\(referenceID)"]
        }
        if !checkingConfiguration { try await requireDrive() }
        if let probingParent { referenceFlags = ["--drive-root-folder-id=\(probingParent)"] }
        if let scope = driveScope, !checkingConfiguration, !scopeProbe {
            guard scope.remote == remote, try await accountIdentity() == scope.account,
                  try await folderIdentity(scope.library.path) == scope.library.id else { throw CloudLibraryFailure.scopeChanged }
            if !isReference {
                guard let target = scopedTarget else { throw CloudLibraryFailure.scopeChanged }
                if let sources = scope.sources, sources != scope.library,
                   try await folderIdentity(sources.path) != sources.id { throw CloudLibraryFailure.scopeChanged }
                referenceFlags = ["--drive-root-folder-id=\(target.folder.id)"]
                if writesToDrive {
                    try await verifyFolderSeparation([target.folder.id], from: scope.reference)
                }
            }
        }
        try Task.checkCancellation()
        let command = arguments + flags + referenceFlags + RcloneConfiguration.flags(config: config, environment: environment)
        let result: CommandResult
        do {
            if let commandOverride {
                result = try await commandOverride(executable ?? URL(fileURLWithPath: "/fixture/rclone"), command,
                                                   RcloneConfiguration.driveEnvironment(remote, base: [:]))
            } else {
                let transferring = ["copy", "copyto", "hashsum"].contains(arguments.first ?? "")
                result = try await RcloneDownload.runCancellable(binary(), command, environment: environment,
                    seconds: transferring ? 120 : 60, activity: transferring ? Self.transferActivity() : nil) { line in
                    if let progress, let update = Self.transferProgress(from: line) { progress(update) }
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw CloudLibraryFailure.localWriteFailure(error, at: localDestination ?? FileManager.default.temporaryDirectory)
                as Error? ?? StorageBackendError.backendUnavailable
        }
        if result.status != 0, let failure = CloudLibraryFailure.rclone(result.stderr, status: result.status,
                                                                       listingFolder: listingFolder) {
            throw failure == .macFull ? CloudLibraryFailure.diskFull(at: localDestination ?? FileManager.default.temporaryDirectory)
                : failure
        }
        if result.stderr.contains("search result INCOMPLETE") { throw StorageBackendError.invalidResponse }
        switch result.status {
        case 0: return diagnostic ? result.stderr : result.stdout
        case 3, 4: throw StorageBackendError.notFound
        default:
            let messages: [String] = result.stderr.split(whereSeparator: \.isNewline).suffix(8).compactMap {
                guard let log = try? JSONDecoder().decode(Log.self, from: Data($0.utf8)) else { return String($0) }
                guard log.stats == nil else { return nil }
                return log.message
            }
            if messages.contains(where: {
                $0.contains("Failed to create file system") || $0.contains("Failed to load config")
            }) { throw StorageBackendError.backendUnavailable }
            // OAuth responses in stderr can contain credentials even outside recognizable keys.
            throw StorageBackendError.processFailed(status: result.status)
        }
    }

    private func requireDrive() async throws {
        guard remote != ":local:" else { return }
        let name = remote.hasSuffix(":") ? String(remote.dropLast()) : remote
        guard CloudLibraryPreference.validRemote(name) else { throw CloudLibraryFailure.requiresDrive }
        try RcloneConfiguration.requireDrive(name, in: await run(["listremotes", "--json"], checkingConfiguration: true))
        try Task.checkCancellation()
    }

    private func accountIdentity() async throws -> String {
        let response = try await run(["about", "\(remote),root_folder_id=,team_drive=:", "--json", "--log-level", "DEBUG"],
                                     scopeProbe: true, diagnostic: true)
        guard let account = CloudDriveScope.accountID(in: response) else { throw CloudLibraryFailure.scopeChanged }
        return account
    }

    private func folderIdentity(_ path: String) async throws -> String? {
        let ancestry = try await folderAncestry(path)
        return ancestry.count == path.split(separator: "/").count ? ancestry.last : nil
    }

    private func folderAncestry(_ path: String) async throws -> [String] {
        guard CloudLibraryPreference.validSourcesRoot(path) else { throw StorageBackendError.invalidKey }
        struct Folder: Decodable { let ID: String?; let Name: String; let IsDir: Bool }
        var ancestry: [String] = []
        for part in path.split(separator: "/") {
            let response = try await run(["lsjson", "\(remote):", "--dirs-only", "--no-modtime", "--no-mimetype"],
                                         listingFolder: true, scopeProbe: true, probingParent: ancestry.last)
            let matches = try decode([Folder].self, from: response).filter {
                $0.Name.precomposedStringWithCanonicalMapping == part.precomposedStringWithCanonicalMapping
            }
            if matches.isEmpty { break }
            guard matches.count == 1, matches[0].IsDir, matches[0].Name.utf8.elementsEqual(part.utf8),
                  let id = matches[0].ID, CloudDriveScope.validID(id) else { throw CloudLibraryFailure.scopeChanged }
            ancestry.append(id)
        }
        return ancestry
    }

    package func verifyFolderSeparation(_ ids: [String], from reference: String?, checkAncestors: Bool = true) async throws {
        guard let reference else { return }
        guard CloudDriveScope.validID(reference), ids.allSatisfy(CloudDriveScope.validID) else {
            throw CloudLibraryFailure.scopeChanged
        }
        guard !ids.contains(reference) else { throw CloudLibraryFailure.referenceOverlap }
        struct Directory: Decodable { let ID: String; let IsDir: Bool }
        func descendants(_ id: String) async throws -> [String] {
            // ID-rooted recursion also covers a reference shared outside the configured browse root.
            let response = try await run(["lsjson", "\(remote):", "--dirs-only", "--recursive",
                                          "--no-modtime", "--no-mimetype", "--drive-auth-owner-only=false",
                                          "--drive-trashed-only=false"],
                                         listingFolder: true, scopeProbe: true, probingParent: id)
            let folders = try decode([Directory].self, from: response)
            guard folders.allSatisfy({ $0.IsDir && CloudDriveScope.validID($0.ID) }) else {
                throw StorageBackendError.invalidResponse
            }
            return folders.map(\.ID)
        }
        if try await descendants(reference).contains(where: { ids.contains($0) }) {
            throw CloudLibraryFailure.referenceOverlap
        }
        if checkAncestors {
            for id in Set(ids) where try await descendants(id).contains(reference) {
                throw CloudLibraryFailure.referenceOverlap
            }
        }
    }

    package func verifyPersonalFolder(_ path: String, from reference: String?, allowMissing: Bool) async throws {
        guard let reference else { return }
        let ancestry = try await folderAncestry(path)
        if ancestry.contains(reference) { throw CloudLibraryFailure.referenceOverlap }
        if ancestry.count == path.split(separator: "/").count, let id = ancestry.last {
            try await verifyFolderSeparation([id], from: reference)
        } else if allowMissing {
            _ = try await checkedCreationParent(ancestry: ancestry, reference: reference)
        } else {
            throw CloudLibraryFailure.folderMissing
        }
    }

    package func checkedCreationParent(_ folder: String, reference: String?) async throws -> CloudDriveScope.CreationParent {
        let account = try await accountIdentity()
        let ancestry = folder.isEmpty ? [] : try await folderAncestry(folder)
        guard ancestry.count == folder.split(separator: "/").count else { throw CloudLibraryFailure.folderMissing }
        return .init(account: account, id: try await checkedCreationParent(ancestry: ancestry, reference: reference))
    }

    private func checkedCreationParent(ancestry: [String], reference: String?) async throws -> String {
        if let reference, ancestry.contains(reference) { throw CloudLibraryFailure.referenceOverlap }
        let id: String
        if let parent = ancestry.last {
            id = parent
        } else {
            try await requireDrive()
            let settings = try await run(["config", "redacted", remote], checkingConfiguration: true)
            var roots: [String: String] = [:]
            for line in settings.split(whereSeparator: \.isNewline) {
                let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if parts.count == 2, ["root_folder_id", "team_drive"].contains(parts[0]), !parts[1].isEmpty {
                    roots[parts[0]] = parts[1]
                }
            }
            if let configured = roots["root_folder_id"] ?? roots["team_drive"], configured != "root" {
                id = configured
            } else {
                id = try await accountIdentity()
            }
        }
        try await verifyFolderSeparation([id], from: reference, checkAncestors: false)
        return id
    }

    private func decode<T: Decodable>(_ type: T.Type, from output: String) throws -> T {
        do { return try JSONDecoder().decode(type, from: Data(output.utf8)) }
        catch { throw StorageBackendError.invalidResponse }
    }

    static func transferProgress(from line: String) -> StorageProgress? {
        guard let stats = logStats(line),
              stats.bytes >= 0, stats.totalBytes > 0 else { return nil }
        let speed = [stats.speed, stats.transferring?.first?.speed].compactMap { $0 }.first { $0.isFinite && $0 > 0 }
        let eta = stats.eta ?? speed.map { Double(max(0, stats.totalBytes - stats.bytes)) / $0 }
        return StorageProgress(bytesTransferred: min(stats.bytes, stats.totalBytes), totalBytes: stats.totalBytes,
                               bytesPerSecond: speed, etaSeconds: eta)
    }

    private static func logStats(_ line: String) -> Log.Stats? {
        (try? JSONDecoder().decode(Log.self, from: Data(line.utf8)))?.stats
    }

    /// What has to change between two statistics lines for a transfer not to be stopped as idle.
    /// Once a file's last byte is written, rclone reads it all back and no counter moves: that file gets the
    /// time a slow disk needs to read it, then the idle limit applies as before.
    package static func transferActivity(verificationBytesPerSecond: Double = 20_000_000)
        -> @Sendable (String) -> [Int64]? {
        let readings = Readings()
        return { line in
            guard let stats = logStats(line) else { return nil }
            return [stats.bytes, stats.checks ?? 0, stats.transfers ?? 0,
                    readings.beats(stats.transferring ?? [], bytesPerSecond: verificationBytesPerSecond)]
        }
    }

    private final class Readings: @unchecked Sendable {
        private let lock = NSLock()
        private var started: [String: ContinuousClock.Instant] = [:]
        private var count: Int64 = 0

        /// Grows while a fully written file is still within the time its reading takes.
        func beats(_ files: [Log.Stats.Active], bytesPerSecond: Double) -> Int64 {
            lock.lock()
            defer { lock.unlock() }
            let now = ContinuousClock.now
            var reading = false
            for file in files {
                guard let size = file.size, size > 0, (file.bytes ?? 0) >= size else { continue }
                let key = "\(size) \(file.name ?? "")"
                let since = started[key] ?? now
                started[key] = since
                if now - since < .seconds(Double(size) / bytesPerSecond) { reading = true }
            }
            if reading { count += 1 }
            return count
        }
    }

    private struct Item: Decodable {
        let path: String
        let name: String
        let id: String?
        let size: Int64
        let hashes: [String: String]?
        let isDirectory: Bool?

        enum CodingKeys: String, CodingKey {
            case path = "Path", name = "Name", id = "ID", size = "Size", hashes = "Hashes", isDirectory = "IsDir"
        }
    }

    private struct ListResult: Decodable { let list: [Item] }
    private struct StatResult<Entry: Decodable>: Decodable {
        let item: Entry?
        private enum CodingKeys: CodingKey { case item }
        init(from decoder: Decoder) throws {
            item = try decoder.container(keyedBy: CodingKeys.self).decode(Entry?.self, forKey: .item)
        }
    }

    private struct Log: Decodable {
        struct Stats: Decodable {
            struct Active: Decodable {
                let speed: Double?
                let name: String?
                let bytes: Int64?
                let size: Int64?
            }
            let bytes: Int64
            let totalBytes: Int64
            let speed: Double?
            let eta: Double?
            let transferring: [Active]?
            let checks: Int64?
            let transfers: Int64?
        }

        let message: String
        let stats: Stats?

        enum CodingKeys: String, CodingKey { case message = "msg", stats }
    }
}
