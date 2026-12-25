import Foundation
import OortLibrary

public final class SaveSnapshotStore {
    public let root: URL
    internal let io: SaveFileIO
    public init(root: URL) { self.root = root; self.io = SaveFileIO() }
    internal init(root: URL, io: SaveFileIO) { self.root = root; self.io = io }
    private func titleRoot(_ titleID: String) throws -> URL {
        guard SaveLocation.validID(titleID) else { throw SaveFailure.invalidTitleID }
        let url = root.appendingPathComponent(titleID.uppercased())
        try SaveFiles.safePath(url); return url
    }
    public func backupFolder(titleID: String) throws -> URL {
        let folder = try titleRoot(titleID)
        try SaveFiles.makeDirectory(folder)
        return folder
    }

    public enum FolderPreview {
        case imported(SaveImportPreview)
        case backup(SaveRestorePreview)
    }

    /// The same picker accepts an external game save or a whole backup from Finder.
    /// Only an existing snapshot of the selected title can enter the restore path.
    public func previewFolder(_ selection: URL, slot: SaveSlot, location: SaveLocation) throws -> FolderPreview {
        try SaveFiles.safePath(selection)
        let folder = selection.standardizedFileURL
        let backups = root.standardizedFileURL.path
        guard folder.path == backups || folder.path.hasPrefix(backups + "/") else {
            return .imported(try stageImport(source: folder, slot: slot, location: location))
        }

        let titleFolder = try titleRoot(location.titleID).standardizedFileURL
        guard folder.deletingLastPathComponent().path == titleFolder.path,
              !folder.lastPathComponent.hasPrefix(".") else {
            throw SaveFailure.io("Choose a dated backup folder for this game.")
        }
        let snapshot = try readManifest(folder, titleID: location.titleID)
        let registered = try directory(snapshotID: snapshot.id, titleID: location.titleID)
        guard registered.standardizedFileURL.path == folder.path else { throw SaveFailure.invalidSnapshot }
        return .backup(try stageRestore(snapshot, location: location))
    }

    public func create(location: SaveLocation, identity: SaveIdentity, reason: SaveSnapshotReason) throws -> SaveSnapshot {
        guard identity.titleID == location.titleID else { throw SaveFailure.invalidSnapshot }
        let before = try SaveFiles.inventory(location)
        try SaveFiles.checkSpace(at: root, bytes: before.reduce(0) { $0 + $1.byteCount })
        let id = UUID(); let created = Date()
        let parent = try titleRoot(location.titleID)
        try SaveFiles.makeDirectory(parent)
        let temp = parent.appendingPathComponent(".creating-\(id)")
        try SaveFiles.makeDirectory(temp)
        defer { try? SaveFiles.remove(temp) }
        let slots = Set(before.map(\.slot))
        for slot in SaveSlot.allCases where slots.contains(slot) {
            try io.copy(location.directory(slot), temp.appendingPathComponent(slot.fileName))
        }
        guard try SaveFiles.inventory(location) == before else { throw SaveFailure.changed }
        let version = slots.allSatisfy(\.isLegacy) ? 1 : 2
        let snapshot = SaveSnapshot(schemaVersion: version, id: id, identity: identity, created: created,
                                    reason: reason, presentSlots: slots, entries: before)
        try verifyContents(snapshot, directory: temp)
        try SaveFiles.syncTree(temp)
        try SaveFiles.durableWrite(snapshot, to: temp.appendingPathComponent("manifest.json"))
        let final = parent.appendingPathComponent("\(Int64(created.timeIntervalSince1970 * 1000))-\(id)")
        try FileManager.default.moveItem(at: temp, to: final)
        try SaveFiles.syncDirectory(parent)
        return snapshot
    }
    public func list(titleID: String) throws -> [SaveSnapshot] {
        let parent = try titleRoot(titleID)
        guard SaveFiles.exists(parent) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .map { try readManifest($0, titleID: titleID) }.sorted { $0.created > $1.created }
    }
    public func directory(snapshotID: UUID, titleID: String) throws -> URL {
        let parent = try titleRoot(titleID)
        let candidates = try FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil)
            .filter { !$0.lastPathComponent.hasPrefix(".") && $0.lastPathComponent.hasSuffix("-\(snapshotID)") }
        guard candidates.count == 1 else { throw SaveFailure.invalidSnapshot }
        try SaveFiles.safePath(candidates[0]); return candidates[0]
    }
    public func verify(snapshotID: UUID, titleID: String) throws -> SaveSnapshot {
        let url = try directory(snapshotID: snapshotID, titleID: titleID)
        let snapshot = try readManifest(url, titleID: titleID)
        guard snapshot.id == snapshotID else { throw SaveFailure.invalidSnapshot }
        try verifyContents(snapshot, directory: url, ignoringFinderFiles: true)
        return snapshot
    }
    private func readManifest(_ directory: URL, titleID: String) throws -> SaveSnapshot {
        let file = directory.appendingPathComponent("manifest.json")
        try SaveFiles.safePath(file)
        guard let data = try? SaveFiles.readRegular(file, limit: 32 * 1024 * 1024),
              let snapshot = try? JSONDecoder().decode(SaveSnapshot.self, from: data),
              snapshot.hasSupportedSchema, snapshot.identity.titleID == titleID.uppercased(),
              snapshot.entries.allSatisfy({ ($0.path.isEmpty || SaveFiles.validRelative($0.path)) && $0.byteCount >= 0 && $0.byteCount < Int64.max / Int64(max(1, snapshot.entries.count)) }) else { throw SaveFailure.invalidSnapshot }
        // Read older schema-1 backups portably too: provenance is assigned by macOS to a copy.
        var portable = snapshot
        portable.entries = snapshot.entries.map(\.portable)
        return portable
    }
    /// A backup the player opened may hold a `.DS_Store` the Finder added; the copies Oort NX makes of it must match exactly.
    internal func verifyContents(_ snapshot: SaveSnapshot, directory: URL, ignoringFinderFiles: Bool = false) throws {
        var actual: [SaveInventoryEntry] = []
        for slot in SaveSlot.allCases {
            var entries = try SaveFiles.inventory(directory.appendingPathComponent(slot.fileName), slot: slot)
            if ignoringFinderFiles {
                let recorded = Set(snapshot.entries.filter { $0.slot == slot }.map(\.path))
                entries.removeAll { !$0.isDirectory && !recorded.contains($0.path) && ($0.path as NSString).lastPathComponent == ".DS_Store" }
            }
            actual += entries
        }
        guard actual == snapshot.entries, Set(actual.map(\.slot)) == snapshot.presentSlots else { throw SaveFailure.invalidSnapshot }
    }
    /// Copies one slot of a verified backup as its manifest records it, leaving the backup and any added file as they are.
    internal func copySlot(_ slot: SaveSlot, of snapshot: SaveSnapshot, from backup: URL, to destination: URL,
                           using io: SaveFileIO) throws {
        let source = backup.appendingPathComponent(slot.fileName)
        let entries = snapshot.entries.filter { $0.slot == slot }
        let recorded = Set(entries.map(\.path))
        guard slot.isDirectory,
              try FileManager.default.subpathsOfDirectory(atPath: source.path).contains(where: { !recorded.contains($0) }) else {
            return try io.copy(source, destination)
        }
        func pair(_ entry: SaveInventoryEntry) -> (URL, URL) {
            entry.path.isEmpty ? (source, destination)
                : (source.appendingPathComponent(entry.path), destination.appendingPathComponent(entry.path))
        }
        for entry in entries {
            let (from, to) = pair(entry)
            if entry.isDirectory { try FileManager.default.createDirectory(at: to, withIntermediateDirectories: false) }
            else { try io.copy(from, to) }
        }
        // Children first: a folder may be read-only, and filling it would change its dates.
        for entry in entries.reversed() where entry.isDirectory {
            let (from, to) = pair(entry)
            try SaveFiles.copyDirectoryMetadata(from, to)
        }
    }
    public func currentInventory(location: SaveLocation) throws -> [SaveInventoryEntry] { try SaveFiles.inventory(location) }
    public func stageImport(source: URL, slot: SaveSlot, location: SaveLocation) throws -> SaveImportPreview {
        guard slot.isLegacy else { throw SaveFailure.unsafePath }
        try location.validate()
        try SaveFiles.safePath(source)
        let source = try RyujinxSaveFolder.payload(for: source, titleID: location.titleID)
        let managed = [location.root, root]
        guard !managed.contains(where: { source.path == $0.path || source.path.hasPrefix($0.path + "/") || $0.path.hasPrefix(source.path + "/") }) else { throw SaveFailure.unsafePath }
        let entries = try SaveFiles.inventory(source, slot: slot)
        guard entries.contains(where: { !$0.isDirectory }) else { throw SaveFailure.emptyImport }
        let current = try SaveFiles.inventory(location)
        try SaveFiles.checkSpace(at: location.root, bytes: entries.reduce(0) { $0 + $1.byteCount })
        try SaveFiles.makeDirectory(location.root)
        let id = UUID(); let staging = location.root.appendingPathComponent(".nxlibrary-save-preview-\(id)")
        do {
            try io.copy(source, staging)
            guard try SaveFiles.inventory(source, slot: slot) == entries,
                  try SaveFiles.inventory(staging, slot: slot) == entries else { throw SaveFailure.changed }
        } catch { try? SaveFiles.remove(staging); throw error }
        return SaveImportPreview(id: id, source: source, staging: staging, slot: slot, entries: entries, currentEntries: current)
    }
    public func validate(_ preview: SaveImportPreview, location: SaveLocation) throws {
        try validateStaging(preview, location: location)
        guard try SaveFiles.inventory(preview.source, slot: preview.slot) == preview.entries,
              try SaveFiles.inventory(preview.staging, slot: preview.slot) == preview.entries,
              try SaveFiles.inventory(location) == preview.currentEntries else { throw SaveFailure.changed }
    }
    private func validateStaging(_ preview: SaveImportPreview, location: SaveLocation) throws {
        guard preview.slot.isLegacy else { throw SaveFailure.unsafePath }
        guard preview.staging.path == location.root.appendingPathComponent(".nxlibrary-save-preview-\(preview.id)").path else { throw SaveFailure.unsafePath }
        try location.validate(); try SaveFiles.safePath(preview.staging)
    }
    public func discard(_ preview: SaveImportPreview, location: SaveLocation) throws {
        try validateStaging(preview, location: location); try SaveFiles.remove(preview.staging)
    }
}
