import Foundation

enum InstallationFileReadError: Error { case tooLarge, unsafeFile, sourceChanged, invalidText }

/// Retain only this small identity after parsing, not all source-file contents.
struct InstallationFileObservation: Equatable, Sendable {
    let url: URL
    let identity: OortSystem.FileObservation?
    var byteCount: Int64 { identity?.size ?? 0 }

    static func capture(fileDescriptor: Int32, url: URL) throws -> Self {
        guard let identity = try? OortSystem.observeDescriptor(fileDescriptor), identity.kind == .regular else {
            throw InstallationFileReadError.unsafeFile
        }
        return Self(url: url, identity: identity)
    }

    static func capture(_ file: FileHandle, url: URL) throws -> Self {
        guard let identity = try? OortSystem.observeFile(file), identity.kind == .regular else {
            throw InstallationFileReadError.unsafeFile
        }
        return Self(url: url, identity: identity)
    }

    static func absent(at url: URL) throws -> Self {
        guard try OortSystem.observeFile(at: url) == nil else { throw InstallationFileReadError.sourceChanged }
        return Self(url: url, identity: nil)
    }

    func verifyUnchanged() throws {
        let current: OortSystem.FileObservation?
        do { current = try OortSystem.observeFile(at: url) }
        catch { throw InstallationFileReadError.sourceChanged }
        guard current == identity else {
            throw InstallationFileReadError.sourceChanged
        }
    }
}

/// Bounded read from a regular file with no final symlink following.
/// The same identity is checked after the read and again before scan publication.
package struct InstallationFileSnapshot {
    package let data: Data
    let observation: InstallationFileObservation

    package static func read(at url: URL, maximumBytes: Int) throws -> Self {
        guard maximumBytes >= 0, maximumBytes < Int.max else { throw InstallationFileReadError.tooLarge }
        let handle = try openReadOnly(url)
        defer { try? handle.close() }
        let observation = try InstallationFileObservation.capture(handle, url: url)
        guard observation.byteCount >= 0, observation.byteCount <= Int64(maximumBytes) else { throw InstallationFileReadError.tooLarge }
        let bytes = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        guard bytes.count <= maximumBytes else { throw InstallationFileReadError.tooLarge }
        try observation.verifyUnchanged()
        guard Int64(bytes.count) == observation.byteCount else { throw InstallationFileReadError.sourceChanged }
        return Self(data: bytes, observation: observation)
    }

    static func openReadOnly(_ url: URL) throws -> FileHandle {
        try OortSystem.openReadOnlyNoFollow(url)
    }

    package func verifyUnchanged() throws { try observation.verifyUnchanged() }

    var text: String {
        get throws {
            guard let result = String(data: data, encoding: .utf8) else { throw InstallationFileReadError.invalidText }
            return result
        }
    }
}
