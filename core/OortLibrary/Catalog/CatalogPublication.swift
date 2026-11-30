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
        try OortSystem.synchronizeDirectory(directory)
    }

    static let atomic = Self { staged, destination, replacing, validate in
        try validate()
        try OortSystem.publishFile(staged, at: destination, replacing: replacing)
    }

    /// Write a regular file or a new entry. An opted-in caller can replace a link entry without writing its target.
    package static func writeFile(_ bytes: Data, at destination: URL, replacingLink: Bool = false) throws {
        try OortSystem.withCheckedParents(of: destination) {
            let saved = try OortSystem.observeFile(at: destination)
            guard saved == nil || saved?.kind == .regular || (replacingLink && saved?.kind == .link) else {
                throw POSIXError(.EINVAL)
            }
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
