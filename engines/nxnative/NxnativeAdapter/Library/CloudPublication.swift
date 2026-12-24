import Darwin
import Foundation
#if DEBUG
import os
#endif

/// Puts a finished download in its place. APFS does it in one exclusive or swapping rename. Mac OS Extended
/// cannot swap and exFAT can do neither: there the previous copy is first parked in the private staging folder,
/// and a journal beside it lets the next launch finish what a stop interrupted.
enum CloudPublication {
    struct Refused: Error { let code: Int32 }

    private struct Journal: Codable { let name: String }
    private static let journalName = "replace-recovery.json"
    private static let parkedName = "previous"
    private static let stagePrefixes = [".arcane-cloud-", ".arcane-sources-"]
    private static let lock = NSLock()

    #if DEBUG
    static let oortProbeBetweenRenames = OSAllocatedUnfairLock<(@Sendable (URL) throws -> Void)?>(initialState: nil)
    #endif

    /// Returns where the previous copy is now, in `stage`. Nothing present at `destination` is ever lost:
    /// without `replacing`, anything there stops the publication.
    static func publish(_ incoming: URL, at destination: URL, replacing: Bool, stage: URL) throws -> URL? {
        if renamex_np(incoming.path, destination.path, UInt32(replacing ? RENAME_SWAP : RENAME_EXCL)) == 0 {
            return replacing ? incoming : nil
        }
        guard errno == ENOTSUP else { throw Refused(code: errno) }
        lock.lock()
        defer { lock.unlock() }
        let journal = stage.appendingPathComponent(journalName)
        try SaveFiles.durableWrite(Journal(name: destination.lastPathComponent), to: journal)
        let parked = stage.appendingPathComponent(parkedName)
        if replacing, rename(destination.path, parked.path) != 0 {
            let code = errno
            unlink(journal.path)
            throw Refused(code: code)
        }
        #if DEBUG
        try oortProbeBetweenRenames.withLock { try $0?(stage) }
        #endif
        let code = take(destination, with: incoming)
        if code != 0 {
            // The journal stays while the previous copy is still parked.
            if !replacing || take(destination, with: parked) == 0 { unlink(journal.path) }
            throw Refused(code: code)
        }
        unlink(journal.path)
        guard replacing else { return nil }
        // Same place as after a swap.
        return rename(parked.path, incoming.path) == 0 ? incoming : parked
    }

    /// A staging folder that still holds the only previous copy must not be removed.
    static func holdsPreviousCopy(_ stage: URL) -> Bool {
        exists(stage.appendingPathComponent(journalName)) && exists(stage.appendingPathComponent(parkedName))
    }

    static func recover(in folder: URL) {
        lock.lock()
        defer { lock.unlock() }
        let children = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for stage in children {
            let journal = stage.appendingPathComponent(journalName)
            guard let prefix = stagePrefixes.first(where: stage.lastPathComponent.hasPrefix),
                  UUID(uuidString: String(stage.lastPathComponent.dropFirst(prefix.count))) != nil,
                  let data = try? SaveFiles.readRegular(journal, limit: 4096),
                  let name = try? JSONDecoder().decode(Journal.self, from: data).name,
                  !name.isEmpty, !name.hasPrefix("."), !name.contains("/") else { continue }
            let visible = folder.appendingPathComponent(name)
            release(visible)
            let parked = stage.appendingPathComponent(parkedName)
            // With something at its place already, the previous copy stays here, as after a finished replacement.
            if exists(parked), !exists(visible), take(visible, with: parked) != 0 { continue }
            unlink(journal.path)
            rmdir(stage.path)
        }
    }

    /// Moves `source` to `destination` only if nothing is there. Without exclusive renames, the name is first
    /// taken with an empty folder or file of ours, which is then all that `rename` can replace.
    static func take(_ destination: URL, with source: URL) -> Int32 {
        if renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return 0 }
        guard errno == ENOTSUP else { return errno }
        var node = stat()
        guard lstat(source.path, &node) == 0 else { return errno }
        if node.st_mode & S_IFMT == S_IFDIR {
            guard mkdir(destination.path, 0o700) == 0 else { return errno }
        } else {
            let file = open(destination.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard file >= 0 else { return errno }
            close(file)
        }
        if rename(source.path, destination.path) == 0 { return 0 }
        let code = errno
        release(destination)
        return code
    }

    /// Removes an empty folder or an empty file, and nothing else.
    private static func release(_ url: URL) {
        var node = stat()
        guard lstat(url.path, &node) == 0 else { return }
        if node.st_mode & S_IFMT == S_IFDIR { rmdir(url.path) }
        else if node.st_mode & S_IFMT == S_IFREG, node.st_size == 0 { unlink(url.path) }
    }

    private static func exists(_ url: URL) -> Bool {
        var node = stat()
        return lstat(url.path, &node) == 0
    }
}

extension CloudGameArchive {
    /// Finishes, in these folders, a replacement that a stop interrupted. Local only.
    public nonisolated static func recoverInterruptedReplacements(in folders: [URL]) {
        for folder in Set(folders.map(\.standardizedFileURL)) { CloudPublication.recover(in: folder) }
    }
}
