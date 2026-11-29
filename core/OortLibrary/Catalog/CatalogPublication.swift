import Foundation

/// Only the commit boundary is replaceable; staging, decoding, locking and
/// source/revision checks remain real in failure and concurrency tests.
package struct CatalogPublication: Sendable {
    package let publish: @Sendable (_ staged: URL, _ destination: URL, _ replacing: Bool, _ validate: () throws -> Void) throws -> Void

    let syncDirectory: @Sendable (URL) throws -> Void

    init(syncDirectory: @escaping @Sendable (URL) throws -> Void = Self.synchronize,
         publish: @escaping @Sendable (URL, URL, Bool, () throws -> Void) throws -> Void) {
        self.syncDirectory = syncDirectory
        self.publish = publish
    }

    static func synchronize(_ directory: URL) throws {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard fsync(fd) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    static let atomic = Self { staged, destination, replacing, validate in
        try validate()
        let result = replacing ? rename(staged.path, destination.path) : link(staged.path, destination.path)
        guard result == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Write only a regular file, or a new entry. Keep its old bytes if staging or verification fails.
    package static func writeFile(_ bytes: Data, at destination: URL) throws {
        try OortSystem.withCheckedParents(of: destination) {
            let saved = try OortSystem.observeFile(at: destination)
            guard saved == nil || saved?.kind == .regular else { throw POSIXError(.EINVAL) }
            let stage = try stage(bytes, in: destination.deletingLastPathComponent())
            defer { try? FileManager.default.removeItem(at: stage) }
            guard try OortSystem.observeFile(at: destination) == saved else { throw InstallationFileReadError.sourceChanged }
            try OortSystem.renameEntry(stage, destination, mode: saved == nil ? .noReplace : .replace)
        }
    }

    static func stage(_ data: Data, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(".catalog-stage-" + UUID().uuidString)
        let handle = try OortSystem.createPrivateFile(url)
        do {
            try handle.write(contentsOf: data)
            try handle.synchronize()
            try handle.close()
            return url
        } catch {
            try? handle.close()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }
}
