import Foundation

extension CatalogStore {
    private var removalJournal: URL { directory.appendingPathComponent(LibraryPaths.removalJournal) }

    /// A copy made before path repair may contain the old library's live journal. Keep its bytes, never replay it.
    /// The caller holds the copy's catalog lock.
    static func preserveInheritedRemoval(in root: URL, from old: URL) throws {
        let journal = root.appendingPathComponent(LibraryPaths.removalJournal)
        guard let data = try LibraryPaths.read(journal) else { return }
        let targetsOld = (try? JSONDecoder().decode(RemovalPaths.self, from: data))?.items.contains {
            LibraryMove.contains($0.source, in: old) || LibraryMove.contains($0.target, in: old)
        } == true
        guard targetsOld || (try? LibraryPaths.read(old.appendingPathComponent(LibraryPaths.removalJournal))) == data else { return }
        try archiveRemoval(in: root)
    }

    /// Sets the record aside, whole, where nothing replays it.
    private static func archiveRemoval(in root: URL) throws {
        let journal = root.appendingPathComponent(LibraryPaths.removalJournal)
        var archive = root.appendingPathComponent(LibraryPaths.inheritedRemoval)
        if try RemovalIdentity.read(archive) != nil {
            archive = root.appendingPathComponent(UUID().uuidString + "-" + LibraryPaths.inheritedRemoval)
        }
        do { try OortSystem.renameEntry(journal, archive, mode: .noReplace) }
        catch { throw CatalogRemovalRecovery(journal: journal) }
        try CatalogPublication.synchronize(root)
    }

    func refusePendingRemoval() throws {
        if try RemovalIdentity.read(removalJournal) != nil { throw CatalogRemovalRecovery(journal: removalJournal) }
    }

    func removeFiles(from original: CatalogDocument, saving draft: CatalogDocument, gameID: UUID, files: [URL],
                     beforeTrash: () throws -> Void) throws -> CatalogDocument {
        try locked {
            try recoverRemoval()
            guard try removalDocument() == original,
                  let index = original.games.firstIndex(where: { $0.id == gameID }) else {
                throw CatalogStoreError.staleRevision
            }
            if files.isEmpty {
                return try saveLocked(draft, expectedRevision: original.revision)
            }
            let fm = FileManager.default
            let moveRevision = UUID()
            let items: [RemovalIntent.Item]
            do {
                items = try files.enumerated().map { index, file in
                    guard file.isFileURL else { throw CatalogStoreError.staleRevision }
                    let parent = file.deletingLastPathComponent().resolvingSymlinksInPath()
                    let source = parent.appendingPathComponent(file.lastPathComponent)
                    let trash = try removalTrashDirectory(source).resolvingSymlinksInPath()
                    let bucket = trash.appendingPathComponent("Oort NX - \(moveRevision)-\(index)")
                    let target = bucket.appendingPathComponent(source.lastPathComponent)
                    guard let identity = try RemovalIdentity.read(source),
                          let origin = try RemovalIdentity.read(parent), origin.isDirectory,
                          let trashIdentity = try RemovalIdentity.read(trash), trashIdentity.isDirectory,
                          origin.device == identity.device, trashIdentity.device == identity.device,
                          !source.path.hasPrefix(trash.path + "/"), !trash.path.hasPrefix(source.path + "/")
                    else { throw CatalogRemovalFailure.trashUnavailable }
                    return .init(source: source, target: target, identity: identity, origin: origin, trash: trashIdentity)
                }
            } catch { throw CatalogRemovalFailure.trashUnavailable }
            guard Set(items.map(\.identity)).count == items.count else { throw CatalogRemovalFailure.duplicateFiles }
            // A Trash can be visible and allow mkdir, yet refuse the open needed to synchronize it.
            do {
                for trash in Set(items.map(\.trashRoot)) {
                    try CatalogPublication.synchronize(trash)
                }
            } catch { throw CatalogRemovalFailure.trashUnavailable }
            let intent = RemovalIntent(original: original.revision, moved: moveRevision, restored: UUID(),
                                       record: original.games[index], index: index,
                                       exclusions: original.cloudImportExclusions, items: items)
            do {
                let bytes = try JSONEncoder().encode(intent)
                guard bytes.count <= RemovalIntent.maximumBytes else { throw CatalogRemovalFailure.writeFailed }
                let stage = try CatalogPublication.stage(bytes, in: directory)
                defer { try? fm.removeItem(at: stage) }
                try CatalogPublication.atomic.publish(stage, removalJournal, false) {}
                try CatalogPublication.synchronize(directory)
            } catch {
                try refusePendingRemoval()
                throw CatalogRemovalFailure.writeFailed
            }
            let saved: CatalogDocument
            do {
                saved = try saveLocked(draft, expectedRevision: original.revision, revision: moveRevision)
                for item in items {
                    try beforeTrash()
                    var volumes = RemovalVolumes()
                    try item.checkParents(&volumes)
                    guard try RemovalIdentity.read(item.source) == item.identity else {
                        throw CatalogStoreError.staleRevision
                    }
                    do { try OortSystem.makePrivateDirectory(item.bucket) }
                    catch { throw CatalogRemovalFailure.trashUnavailable }
                    try CatalogPublication.synchronize(item.trashRoot)
                    guard try RemovalIdentity.read(item.source) == item.identity else {
                        throw CatalogStoreError.staleRevision
                    }
                    try item.rename(from: item.source, to: item.target)
                    guard try RemovalIdentity.read(item.target) == item.identity else {
                        throw CatalogStoreError.staleRevision
                    }
                }
                try verifyTrashed(items)
            } catch {
                try recoverRemoval(concluding: false)
                if error is CatalogStoreError || error is CatalogRemovalFailure { throw error }
                throw CatalogRemovalFailure.writeFailed
            }
            do { try finishRemoval() }
            catch { throw CatalogRemovalRecovery(journal: removalJournal) }
            return saved
        }
    }

    private func verifyTrashed(_ items: [RemovalIntent.Item]) throws {
        var volumes = RemovalVolumes()
        for item in items {
            try item.checkParents(&volumes)
            guard try RemovalIdentity.read(item.target) == item.identity,
                  try RemovalIdentity.read(item.source) == nil else { throw CatalogStoreError.staleRevision }
        }
    }

    /// Undoes an interrupted removal, including one that moved all files but still has its intent. When a file is
    /// gone for good, the removal stands instead: no file moves, the catalog stays as it is and the record is kept
    /// aside. `concluding` is false while that removal still runs, so that it reports its own failure.
    func recoverRemoval(concluding: Bool = true) throws {
        do {
            guard try RemovalIdentity.read(removalJournal) != nil else { return }
            if LibraryMove.moved(directory) {
                let previous = directory.deletingLastPathComponent().appendingPathComponent("NXLibrary", isDirectory: true)
                try Self.preserveInheritedRemoval(in: directory, from: previous)
                if try RemovalIdentity.read(removalJournal) == nil { return }
            }
            let data = try InstallationFileSnapshot.read(at: removalJournal, maximumBytes: RemovalIntent.maximumBytes).data
            let intent = try kinds.decoder().decode(RemovalIntent.self, from: data)
            var catalog = try removalDocument()
            guard intent.version == 1, intent.index >= 0,
                  [intent.original, intent.moved, intent.restored].contains(catalog.revision)
            else { throw CatalogStoreError.staleRevision }
            if concluding, intent.cannotBeUndone {
                try Self.archiveRemoval(in: directory)
                return
            }
            let counts = Dictionary(grouping: intent.items, by: \.identity).mapValues(\.count)
            var volumes = RemovalVolumes()
            func undo(_ item: RemovalIntent.Item, deferringAliases: Bool) throws -> Bool {
                if try RemovalIdentity.read(item.source.deletingLastPathComponent()) == nil {
                    throw CatalogRemovalRecovery(journal: removalJournal, blocker: .originalFolderUnavailable)
                }
                try item.checkParents(&volumes)
                let source = try RemovalIdentity.read(item.source)
                let target = try RemovalIdentity.read(item.target)
                let sourceIsItem = volumes.matches(source, item.identity)
                let targetIsItem = volumes.matches(target, item.identity)
                if source != nil, !sourceIsItem, targetIsItem {
                    throw CatalogRemovalRecovery(journal: removalJournal, blocker: .originalLocationOccupied)
                }
                // Once an item is home, a Trash that refuses to be opened must not keep the library closed.
                if sourceIsItem && target == nil {
                    // A previous recovery may have stopped just after the rename.
                    try CatalogPublication.synchronize(item.source.deletingLastPathComponent())
                    if (try? RemovalIdentity.read(item.bucket))?.isDirectory == true {
                        try? CatalogPublication.synchronize(item.bucket)
                    }
                } else if catalog.revision == intent.moved, source == nil, targetIsItem {
                    try item.rename(from: item.target, to: item.source)
                    guard volumes.matches(try RemovalIdentity.read(item.source), item.identity) else {
                        throw CatalogStoreError.staleRevision
                    }
                } else if deferringAliases, catalog.revision == intent.moved, source == nil, target == nil,
                          counts[item.identity, default: 0] > 1 {
                    // Old plans could put the only directory entry in another item's bucket.
                    return false
                } else { throw CatalogStoreError.staleRevision }
                if OortSystem.removeEmptyDirectory(item.bucket) { try? CatalogPublication.synchronize(item.trashRoot) }
                return true
            }
            var firstFailure: (any Error)?
            let deferred = intent.items.reversed().filter { item in
                do { return try !undo(item, deferringAliases: true) }
                catch {
                    // A blocked original must not strand the other items in the Trash.
                    if firstFailure == nil { firstFailure = error }
                    return false
                }
            }
            if let firstFailure { throw firstFailure }
            for item in deferred { _ = try undo(item, deferringAliases: false) }
            if catalog.revision == intent.moved {
                catalog.games.removeAll { $0.id == intent.record.id }
                catalog.games.insert(intent.record, at: min(intent.index, catalog.games.count))
                catalog.cloudImportExclusions = intent.exclusions
                _ = try saveLocked(catalog, expectedRevision: intent.moved, revision: intent.restored)
            }
            // Includes a rollback catalog publication whose directory flush previously failed.
            try CatalogPublication.synchronize(directory)
            try finishRemoval()
        } catch let pending as CatalogRemovalRecovery {
            throw pending
        } catch { throw CatalogRemovalRecovery(journal: removalJournal) }
    }

    private func finishRemoval() throws {
        try FileManager.default.removeItem(at: removalJournal)
        try CatalogPublication.synchronize(directory)
    }
}

private struct RemovalPaths: Decodable {
    struct Item: Decodable { let source: URL; let target: URL }
    let items: [Item]
}

private struct RemovalIntent: Codable {
    static let maximumBytes = 16 * 1024 * 1024
    var version = 1
    let original: UUID
    let moved: UUID
    let restored: UUID
    let record: CatalogGame
    let index: Int
    let exclusions: Set<String>?
    let items: [Item]

    /// One file at least is neither in its folder nor in the Trash, and every other one is accounted for.
    var cannotBeUndone: Bool {
        var volumes = RemovalVolumes(), left = Set<OortSystem.PersistentEntryIdentity>()
        for item in items {
            // ignored: what cannot be read is not known to be gone; the recovery that follows gives the reason
            guard let isLeft = try? item.isLeft(&volumes) else { return false }
            if isLeft { left.insert(item.identity) }
        }
        // By identity: an old record can name one file twice.
        return items.contains { !left.contains($0.identity) }
    }

    struct Item: Codable {
        let source: URL
        let target: URL
        let identity: OortSystem.PersistentEntryIdentity
        let origin: OortSystem.PersistentEntryIdentity
        let trash: OortSystem.PersistentEntryIdentity
        var bucket: URL { target.deletingLastPathComponent() }
        var trashRoot: URL { bucket.deletingLastPathComponent() }

        /// Nil when neither folder of the record proves that its volume is connected.
        func isLeft(_ volumes: inout RemovalVolumes) throws -> Bool? {
            let folder = try RemovalIdentity.read(source.deletingLastPathComponent())
            let foundTrash = try RemovalIdentity.read(trashRoot)
            let device = origin.hasBirth && volumes.matches(folder, origin) ? folder?.device
                : trash.hasBirth && volumes.matches(foundTrash, trash) ? foundTrash?.device : nil
            guard let device, [folder, foundTrash].allSatisfy({ $0 == nil || $0?.device == device }) else { return nil }
            // Whatever is in its place in the Trash, even another file, is left to the recovery's own checks.
            if try RemovalIdentity.read(target) != nil { return true }
            if volumes.matches(try RemovalIdentity.read(source), identity) { return true }
            // The drive may have left between two reads: its files then look gone.
            guard try RemovalIdentity.read(source.deletingLastPathComponent()) == folder,
                  try RemovalIdentity.read(trashRoot) == foundTrash else { return nil }
            return false
        }

        func checkParents(_ volumes: inout RemovalVolumes) throws {
            let foundTrash = try RemovalIdentity.read(trashRoot)
            guard volumes.matches(try RemovalIdentity.read(source.deletingLastPathComponent()), origin),
                  volumes.matches(foundTrash, trash) else { throw CatalogStoreError.staleRevision }
            if let current = try RemovalIdentity.read(bucket) {
                guard current.isDirectory, current.device == foundTrash?.device else { throw CatalogStoreError.staleRevision }
            }
        }

        func rename(from: URL, to: URL) throws {
            do { try OortSystem.renameEntry(from, to, mode: .noReplace) }
            catch { throw CatalogRemovalFailure.trashUnavailable }
            if to == source {
                // Coming back: only the folder that receives the item has to be flushed.
                try CatalogPublication.synchronize(source.deletingLastPathComponent())
                try? CatalogPublication.synchronize(bucket)
            } else {
                try CatalogPublication.synchronize(bucket)
                try CatalogPublication.synchronize(source.deletingLastPathComponent())
            }
        }
    }
}

/// A volume's device number can change at each start of the computer, and the record outlives a restart.
/// An entry is recognised by its type, inode and creation date; entries recorded on one volume must still
/// share one.
private struct RemovalVolumes {
    private var devices: [Int64: Int64] = [:] // recorded, then found

    mutating func matches(_ found: OortSystem.PersistentEntryIdentity?,
                          _ recorded: OortSystem.PersistentEntryIdentity) -> Bool {
        guard let found, found.type == recorded.type, found.inode == recorded.inode,
              found.birthSeconds == recorded.birthSeconds,
              found.birthNanoseconds == recorded.birthNanoseconds else { return false }
        // Without a creation date, an inode number alone could name another volume's entry.
        if recorded.birthSeconds == 0 && recorded.birthNanoseconds == 0 { return found.device == recorded.device }
        if let device = devices[recorded.device] { return found.device == device }
        devices[recorded.device] = found.device
        return true
    }
}

private extension OortSystem.PersistentEntryIdentity {
    /// The root of an exFAT or FAT volume has none, and the same inode on every volume.
    var hasBirth: Bool { birthSeconds != 0 || birthNanoseconds != 0 }
}

private enum RemovalIdentity {
    static func read(_ url: URL) throws -> OortSystem.PersistentEntryIdentity? {
        try OortSystem.persistentEntryIdentity(at: url)
    }
}

package enum CatalogRemovalFailure: LocalizedError {
    case trashUnavailable, writeFailed, gameBusy, duplicateFiles

    package var errorDescription: String? {
        switch self {
        case .trashUnavailable: return L10n.text("Trash is unavailable on this volume. The files were kept.")
        case .writeFailed: return L10n.text("The removal could not be saved. The files were kept.")
        case .gameBusy: return L10n.text("Close the game before removing its files. Do not launch it from Finder during the removal.")
        case .duplicateFiles: return L10n.text("Several selected paths refer to the same file. The files were kept.")
        }
    }
}

package struct CatalogRemovalRecovery: LocalizedError {
    package enum Blocker { case unknown, originalFolderUnavailable, originalLocationOccupied }
    package let journal: URL
    package var blocker: Blocker = .unknown

    package var errorDescription: String? {
        L10n.format("Removal could not be fully undone. Recovery record: %@", [journal.path])
    }
}
