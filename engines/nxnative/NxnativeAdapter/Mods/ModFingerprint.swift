import Foundation
import CryptoKit
import OortLibrary

/// What a mod holds, by content: one digest for its RomFS files and one for its code patches, nil without any.
/// It covers what the game and the build read, not a readme beside them, so a mod installed again matches.
public struct ModFingerprint: Codable, Equatable, Sendable {
    public let files: String?
    public let code: String?

    var filesOnly: ModFingerprint { ModFingerprint(files: files, code: nil) }
}

/// Digests of mod trees, read again only when a path, a size or a date changed since the last read.
/// A tree can weigh gigabytes: `ModTrials` holds the cache and reads away from the main thread.
struct ModFingerprintCache {
    private var known: [URL: (listing: String, digest: String?)] = [:]
    /// Trees read in full, for the tests of the cache.
    private(set) var reads = 0

    mutating func fingerprint(of mod: LocalMod) throws -> ModFingerprint {
        let found = ModFingerprint(files: try digest(of: mod.romfs, in: mod.folder), code: try digest(of: mod.exefs, in: mod.folder))
        guard found.files != nil || found.code != nil else { throw CocoaError(.fileReadCorruptFile) }
        return found
    }

    private mutating func digest(of tree: URL?, in folder: URL) throws -> String? {
        guard let tree else { return nil }
        // The Atmosphère layouts are several folders deep, and none of them may lead out of the mod.
        var step = folder
        for component in tree.pathComponents.dropFirst(folder.pathComponents.count) {
            step.appendPathComponent(component)
            guard ModFolderScanner.isRealDirectory(step) else { throw CocoaError(.fileReadUnknown) }
        }
        let entries = try Self.entries(of: tree)
        let listing = Self.listing(entries)
        if let kept = known[tree], kept.listing == listing { return kept.digest }
        reads += 1
        let digest = entries.isEmpty ? nil : try Self.digest(entries)
        // A file written meanwhile would leave a digest of neither version.
        guard try Self.listing(Self.entries(of: tree)) == listing else { throw CocoaError(.fileReadUnknown) }
        known[tree] = (listing, digest)
        return digest
    }

    private struct Entry {
        let url: URL
        /// Relative to the tree, in one Unicode form: a volume may change it in a copy.
        let path: String
        /// Where a link points. A link is never followed.
        let link: String?
        let stamp: String
    }

    private static func entries(of tree: URL) throws -> [Entry] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
                                         .contentModificationDateKey, .attributeModificationDateKey]
        var failure: Error?
        guard let walker = FileManager.default.enumerator(at: tree, includingPropertiesForKeys: Array(keys),
            options: .producesRelativePathURLs, errorHandler: { failure = $1; return false }) else { throw CocoaError(.fileReadUnknown) }
        var found: [Entry] = []
        for case let url as URL in walker where url.lastPathComponent != ".DS_Store" {
            let values = try url.resourceValues(forKeys: keys)
            if values.isDirectory == true { continue }
            let isLink = values.isSymbolicLink == true
            guard isLink || values.isRegularFile == true else { throw CocoaError(.fileReadUnknown) }
            let dates = [values.contentModificationDate, values.attributeModificationDate]
                .map { String($0?.timeIntervalSinceReferenceDate ?? 0) }
            found.append(Entry(url: url, path: url.relativePath.precomposedStringWithCanonicalMapping,
                               link: isLink ? try FileManager.default.destinationOfSymbolicLink(atPath: url.path) : nil,
                               stamp: ([String(values.fileSize ?? 0)] + dates).joined(separator: " ")))
        }
        if let failure { throw failure }
        return found.sorted { $0.path.utf8.lexicographicallyPrecedes($1.path.utf8) }
    }

    private static func listing(_ entries: [Entry]) -> String {
        var hash = SHA256()
        for entry in entries { hash.update(data: Data("\(entry.path)\u{0}\(entry.link ?? "")\u{0}\(entry.stamp)\u{0}".utf8)) }
        return hex(hash.finalize())
    }

    private static func digest(_ entries: [Entry]) throws -> String {
        var hash = SHA256()
        for entry in entries {
            var contents = SHA256()
            if let link = entry.link {
                contents.update(data: Data(link.utf8))
            } else {
                let handle = try FileHandle(forReadingFrom: entry.url)
                defer { try? handle.close() } // ignored: the file was only read
                try handle.forEachChunk {
                    try Task.checkCancellation()
                    contents.update(data: $0)
                }
            }
            hash.update(data: Data("\(entry.link == nil ? "file" : "link")\u{0}\(entry.path)\u{0}".utf8))
            hash.update(data: Data(contents.finalize()))
        }
        return hex(hash.finalize())
    }

    private static func hex(_ digest: SHA256.Digest) -> String { digest.map { String(format: "%02x", $0) }.joined() }
}
