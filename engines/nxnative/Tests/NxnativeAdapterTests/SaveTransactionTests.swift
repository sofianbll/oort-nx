import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class SaveTransactionTests: XCTestCase {
    private struct RecoveryJournal: Encodable {
        let version: Int
        let id = UUID()
        let titleID: String
        let before: UUID
        let after: [SaveInventoryEntry] = []
        let mutatedSlots: [SaveSlot] = [.account]
        let committed = false
    }

    func testProfileCopySeedsAnEmptyNamespaceWithoutMovingTheOriginal() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let original = try h.location()
        let player = try SaveLocation.profileLocation(titleID: h.tid, profileID: UUID(), in: h.base)
        let another = try SaveLocation.profileLocation(titleID: h.tid, profileID: UUID(), in: h.base)
        let slot: SaveSlot = .device
        let originalFile = original.directory(slot).appendingPathComponent("data")
        try h.write("first profile", originalFile)
        XCTAssertFalse(SaveFiles.exists(player.directory(slot)))
        XCTAssertFalse(SaveFiles.exists(another.directory(slot)))
        let environment = try player.profileLaunchEnvironment(shared: original)
        XCTAssertEqual(environment["DM_SAVE"], player.directory(.account).path)
        XCTAssertEqual(environment["DM_SAVE_SYNC"], "0")
        let tx = SaveTransaction(store: SaveSnapshotStore(root: h.backups), isRunning: { false })
        try tx.copyProfileSaves(from: original, to: player, identity: h.identity)
        let copy = player.directory(slot).appendingPathComponent("data")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "first profile")
        try h.write("second profile", copy)
        XCTAssertThrowsError(try tx.copyProfileSaves(from: original, to: player, identity: h.identity))
        XCTAssertEqual(try String(contentsOf: originalFile, encoding: .utf8), "first profile")
        XCTAssertEqual(try String(contentsOf: copy, encoding: .utf8), "second profile")
    }

    // Choosing another game's progress must not silently create a backup for that unrelated game.
    func testProfileCopyRefusesAnotherTitleBeforeCreatingBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let source = try h.location()
        let destination = try SaveLocation.profileLocation(titleID: "0100000000000002", profileID: UUID(), in: h.base)
        let file = source.directory(.account).appendingPathComponent("data")
        try h.write("source progress", file)
        let store = SaveSnapshotStore(root: h.backups)
        let tx = SaveTransaction(store: store, isRunning: { false })

        XCTAssertThrowsError(try tx.copyProfileSaves(from: source, to: destination, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .changed)
        }
        XCTAssertEqual(try store.list(titleID: h.tid), [])
        XCTAssertFalse(SaveFiles.exists(destination.root))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "source progress")
    }

    // A profile copy must not seed another player with progress from an unfinished cloud pull.
    func testProfileCopyRefusesSourceCloudPullJournal() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let source = try h.location()
        let destination = try SaveLocation.profileLocation(titleID: h.tid, profileID: UUID(), in: h.base)
        let file = source.directory(.account).appendingPathComponent("data")
        try h.write("progress before rollback", file)
        try h.write("unfinished pull", source.cloudPullJournal)
        let store = SaveSnapshotStore(root: h.backups)
        let tx = SaveTransaction(store: store, isRunning: { false })

        XCTAssertThrowsError(try tx.copyProfileSaves(from: source, to: destination, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .changed)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "progress before rollback")
        XCTAssertEqual(try String(contentsOf: source.cloudPullJournal, encoding: .utf8), "unfinished pull")
        XCTAssertFalse(SaveFiles.exists(destination.root))
        XCTAssertEqual(try store.list(titleID: h.tid), [])
    }

    func testImportReplacesOnlyChosenSlotAndKeepsSafetyBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        try h.write("old", location.directory(.account).appendingPathComponent("obsolete"))
        try h.write("island", location.directory(.device).appendingPathComponent("data"))
        try h.write("sentinel", location.root.appendingPathComponent("save.work/data"))
        try h.write("sync", location.root.appendingPathComponent("save.sync"))
        let source = h.base.appendingPathComponent("export")
        try h.write("new", source.appendingPathComponent("data"))
        let preview = try store.stageImport(source: source, slot: .account, location: location)
        let tx = SaveTransaction(store: store, isRunning: { false })
        let backup = try tx.importSave(preview, location: location, identity: h.identity)
        XCTAssertEqual(backup.reason, .beforeImport)
        XCTAssertFalse(SaveFiles.exists(location.directory(.account).appendingPathComponent("obsolete")))
        XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("data"), encoding: .utf8), "new")
        XCTAssertEqual(try String(contentsOf: location.directory(.device).appendingPathComponent("data"), encoding: .utf8), "island")
        XCTAssertEqual(try String(contentsOf: location.root.appendingPathComponent("save.work/data"), encoding: .utf8), "sentinel")
        XCTAssertEqual(try String(contentsOf: location.root.appendingPathComponent("save.sync"), encoding: .utf8), "sync")
        try tx.restore(backup, location: location, identity: h.identity)
        XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("obsolete"), encoding: .utf8), "old")
        XCTAssertNoThrow(try tx.recover(location: location))
    }
    /// nxnative e6048dea: a cut-short cloud pull leaves `save.pull`; the game's next start puts this Mac's save back,
    /// so an import or restore before then is refused and changes nothing.
    func testCloudPullJournalRefusesImportAndRestore() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        try h.write("mine", location.directory(.account).appendingPathComponent("data"))
        let backup = try store.create(location: location, identity: h.identity, reason: .manual)
        let source = h.base.appendingPathComponent("export")
        try h.write("new", source.appendingPathComponent("data"))
        let preview = try store.stageImport(source: source, slot: .account, location: location)
        try h.write("journal", location.cloudPullJournal)
        let tx = SaveTransaction(store: store, isRunning: { false })
        XCTAssertThrowsError(try tx.importSave(preview, location: location, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .cloudPullPending)
        }
        XCTAssertThrowsError(try tx.restore(backup, location: location, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .cloudPullPending)
        }
        XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("data"), encoding: .utf8), "mine")
        XCTAssertEqual(try String(contentsOf: location.cloudPullJournal, encoding: .utf8), "journal")
    }
    func testRestoreRemovesSlotAbsentInSnapshot() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let empty = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("new", location.directory(.device).appendingPathComponent("island"))
        let tx = SaveTransaction(store: store, isRunning: { false })
        try tx.restore(empty, location: location, identity: h.identity)
        XCTAssertFalse(SaveFiles.exists(location.directory(.device)))
    }
    func testRestartRollsBackInterruptedTwoSlotRestore() throws {
        for checkpoint in ["journal", "account", "device", "committed"] {
            let h = try SaveTestHome(); defer { h.remove() }
            let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
            try h.write("target-account", location.directory(.account).appendingPathComponent("data"))
            try h.write("target-device", location.directory(.device).appendingPathComponent("data"))
            let target = try store.create(location: location, identity: h.identity, reason: .manual)
            try h.write("original-account", location.directory(.account).appendingPathComponent("data"))
            try h.write("original-device", location.directory(.device).appendingPathComponent("data"))
            var io = SaveFileIO()
            io.afterMutation = { stage in if stage == checkpoint { throw SaveFailure.io("Simulated interruption") } }
            let tx = SaveTransaction(store: store, isRunning: { false }, io: io)
            XCTAssertThrowsError(try tx.restore(target, location: location, identity: h.identity))
            let restarted = SaveTransaction(store: store, isRunning: { false })
            try restarted.recover(location: location)
            try restarted.recover(location: location)
            let prefix = checkpoint == "committed" ? "target" : "original"
            XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("data"), encoding: .utf8), prefix + "-account")
            XCTAssertEqual(try String(contentsOf: location.directory(.device).appendingPathComponent("data"), encoding: .utf8), prefix + "-device")
        }
    }
    func testRestorePreviewRejectsChangedCurrentSave() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        try h.write("target", location.directory(.account).appendingPathComponent("data"))
        let snapshot = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("current", location.directory(.account).appendingPathComponent("data"))
        let preview = try store.stageRestore(snapshot, location: location)
        try h.write("changed while confirming", location.directory(.account).appendingPathComponent("data"))
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).restore(preview, location: location, identity: h.identity))
        XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("data"), encoding: .utf8), "changed while confirming")
        try store.discardRestore(preview, location: location)
    }

    // The player must get the backup they confirmed, not a file changed in the preview's staging folder.
    func testRestoreRejectsChangedStagingAfterPreview() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("target", file)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("current", file)
        let preview = try store.stageRestore(target, location: location)
        try h.write("unconfirmed", preview.staging.appendingPathComponent("save/data"))

        let tx = SaveTransaction(store: store, isRunning: { false })
        XCTAssertThrowsError(try tx.restore(preview, location: location, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .invalidSnapshot)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current")
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
    }

    // A staged file changed after the import preview must not replace the player's current progress.
    func testImportRejectsChangedStagingAfterPreview() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        let source = h.base.appendingPathComponent("export")
        try h.write("current", file)
        try h.write("exported", source.appendingPathComponent("data"))
        let preview = try store.stageImport(source: source, slot: .account, location: location)
        try h.write("unconfirmed", preview.staging.appendingPathComponent("data"))

        let tx = SaveTransaction(store: store, isRunning: { false })
        XCTAssertThrowsError(try tx.importSave(preview, location: location, identity: h.identity)) {
            XCTAssertEqual($0 as? SaveFailure, .changed)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current")
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
    }

    // Recovery must not clear a journal that names another game, even if its backup ID is valid here.
    func testRecoveryKeepsJournalForAnotherTitle() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("current", file)
        let backup = try store.create(location: location, identity: h.identity, reason: .manual)
        let journal = location.root.appendingPathComponent(".nxlibrary-save-transaction.json")
        let bytes = try JSONEncoder().encode(RecoveryJournal(version: 1, titleID: "0100000000000002", before: backup.id))
        try bytes.write(to: journal)

        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).recover(location: location)) {
            XCTAssertEqual($0 as? SaveFailure, .recoveryRequired)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current")
        XCTAssertEqual(try Data(contentsOf: journal), bytes)
    }

    // An older launcher must leave a newer journal for a version that knows how to recover it.
    func testRecoveryKeepsUnsupportedJournalVersion() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("current", file)
        let backup = try store.create(location: location, identity: h.identity, reason: .manual)
        let journal = location.root.appendingPathComponent(".nxlibrary-save-transaction.json")
        let bytes = try JSONEncoder().encode(RecoveryJournal(version: 3, titleID: h.tid, before: backup.id))
        try bytes.write(to: journal)

        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).recover(location: location)) {
            XCTAssertEqual($0 as? SaveFailure, .recoveryRequired)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current")
        XCTAssertEqual(try Data(contentsOf: journal), bytes)
    }

    // If the player opens the game while rollback is copying, recovery must not swap the active save.
    func testRecoveryStopsWhenGameOpensDuringRollbackCopy() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        let source = h.base.appendingPathComponent("export")
        try h.write("original", file)
        try h.write("imported", source.appendingPathComponent("data"))
        let preview = try store.stageImport(source: source, slot: .account, location: location)
        var interruption = SaveFileIO()
        interruption.afterMutation = { if $0 == "account" { throw SaveFailure.io("Interrupted") } }
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: interruption)
            .importSave(preview, location: location, identity: h.identity))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "imported")
        XCTAssertTrue(SaveTransaction.needsRecovery(location: location))

        var running = false
        var recoveryIO = SaveFileIO()
        let copy = recoveryIO.copy
        recoveryIO.copy = { source, destination in
            try copy(source, destination)
            running = true
        }
        let tx = SaveTransaction(store: store, isRunning: { running }, io: recoveryIO)
        XCTAssertThrowsError(try tx.recover(location: location)) {
            XCTAssertEqual($0 as? SaveFailure, .running)
        }
        XCTAssertTrue(running)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "imported")
        XCTAssertTrue(SaveTransaction.needsRecovery(location: location))
    }

    func testPartialRollbackCopyDoesNotBlockNextRecovery() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("target", file)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("original", file)
        var io = SaveFileIO()
        io.afterMutation = { if $0 == "account" { throw SaveFailure.io("Interrupted") } }
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: io)
            .restore(target, location: location, identity: h.identity))
        io.copy = { _, destination in
            try h.write("part", destination.appendingPathComponent("data"))
            throw POSIXError(.ENOSPC)
        }
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: io).recover(location: location))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "target")
        let restarted = SaveTransaction(store: store, isRunning: { false })
        try restarted.recover(location: location)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "original")
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
    }
    func testRecoveryKeepsUnexpectedExternalChangesAndItsJournal() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("target", file)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("original", file)
        var io = SaveFileIO()
        io.afterMutation = { if $0 == "account" { throw SaveFailure.io("Interrupted") } }
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: io).restore(target, location: location, identity: h.identity))
        try h.write("external change", file)
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).recover(location: location))
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "external change")
        XCTAssertTrue(SaveTransaction.needsRecovery(location: location))
        XCTAssertEqual(try store.list(titleID: h.tid).count, 2)
    }
    func testRecoveryReadsOlderBackupsAndJournalsWithSystemAccessLabels() throws {
        for checkpoint in ["account", "committed"] {
            let h = try SaveTestHome(); defer { h.remove() }
            let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
            let file = location.directory(.account).appendingPathComponent("data")
            try h.write("original", file)
            let source = h.base.appendingPathComponent("export")
            try h.write("imported", source.appendingPathComponent("data"))
            let preview = try store.stageImport(source: source, slot: .account, location: location)
            var io = SaveFileIO()
            io.afterMutation = { if $0 == checkpoint { throw SaveFailure.io("Interrupted") } }
            XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: io)
                .importSave(preview, location: location, identity: h.identity))

            // Earlier versions recorded macOS access labels, which may disappear on rename.
            let backup = try XCTUnwrap(store.list(titleID: h.tid).first)
            var recordedBackup = backup
            recordedBackup.entries[0].attributes["com.apple.macl"] = Data([1, 2, 3])
            let backupFolder = try store.directory(snapshotID: backup.id, titleID: h.tid)
            try JSONEncoder().encode(recordedBackup).write(to: backupFolder.appendingPathComponent("manifest.json"))
            let journalURL = location.root.appendingPathComponent(".nxlibrary-save-transaction.json")
            var journal = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: journalURL)) as? [String: Any])
            var after = try XCTUnwrap(journal["after"] as? [[String: Any]])
            var attributes = try XCTUnwrap(after[0]["attributes"] as? [String: String])
            attributes["com.apple.macl"] = Data([4, 5, 6]).base64EncodedString()
            after[0]["attributes"] = attributes
            journal["after"] = after
            try JSONSerialization.data(withJSONObject: journal).write(to: journalURL)

            let restarted = SaveTransaction(store: store, isRunning: { false })
            try restarted.recover(location: location)
            try restarted.recover(location: location)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), checkpoint == "committed" ? "imported" : "original")
            XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
            XCTAssertNoThrow(try store.verify(snapshotID: backup.id, titleID: h.tid))
        }
    }
    func testRunningStaleAndWrongTitleRefused() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        try h.write("old", location.directory(.account).appendingPathComponent("data"))
        let source = h.base.appendingPathComponent("export")
        try h.write("new", source.appendingPathComponent("data"))
        let preview = try store.stageImport(source: source, slot: .account, location: location)
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { true }).importSave(preview, location: location, identity: h.identity))
        try h.write("changed", location.directory(.account).appendingPathComponent("data"))
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).importSave(preview, location: location, identity: h.identity))
        let backup = try store.create(location: location, identity: h.identity, reason: .manual)
        let other = SaveIdentity(titleID: "0100000000000002", gameName: "Other", version: nil, buildID: nil)
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).restore(backup, location: location, identity: other))
    }

    // The Finder may leave a .DS_Store in a backup the player opened: the backup still restores, without that file.
    func testRestoreIgnoresFinderFileAddedToBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let folder = location.directory(.account), file = folder.appendingPathComponent("slot/progress")
        try h.write("target", file)
        try h.write("root", folder.appendingPathComponent("data"))
        let value = Data("GuestName".utf8)
        for url in [file, file.deletingLastPathComponent()] {
            XCTAssertEqual(value.withUnsafeBytes { setxattr(url.path, "org.d2rmobile.guest-name", $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }, 0)
        }
        XCTAssertEqual(chmod(file.deletingLastPathComponent().path, 0o750), 0)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("current", file)
        let backup = try store.directory(snapshotID: target.id, titleID: h.tid).appendingPathComponent("save")
        for path in [".DS_Store", "slot/.DS_Store"] { try h.write("finder", backup.appendingPathComponent(path)) }

        try SaveTransaction(store: store, isRunning: { false }).restore(target, location: location, identity: h.identity)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "target")
        XCTAssertEqual(try SaveFiles.inventory(location), target.entries)
        var info = stat()
        XCTAssertEqual(lstat(file.deletingLastPathComponent().path, &info), 0)
        XCTAssertEqual(info.st_mode & 0o777, 0o750)
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
        XCTAssertEqual(try String(contentsOf: backup.appendingPathComponent(".DS_Store"), encoding: .utf8), "finder")
    }

    // Only the Finder's own file is ignored: any other addition still refuses the backup.
    func testRestoreRefusesAnyOtherAdditionToBackup() throws {
        for addition in ["notes.txt", ".hidden", ".DS_Store/file", "new/.DS_Store"] {
            let h = try SaveTestHome(); defer { h.remove() }
            let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
            let file = location.directory(.account).appendingPathComponent("data")
            try h.write("target", file)
            let target = try store.create(location: location, identity: h.identity, reason: .manual)
            try h.write("current", file)
            let backup = try store.directory(snapshotID: target.id, titleID: h.tid)
            try h.write("added", backup.appendingPathComponent("save/" + addition))

            XCTAssertThrowsError(try store.stageRestore(target, location: location), addition) {
                XCTAssertEqual($0 as? SaveFailure, .invalidSnapshot, addition)
            }
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current", addition)
        }
    }

    // The safety backup opened in the Finder between the interruption and the restart must still undo the change.
    func testRollbackIgnoresFinderFileAddedToSafetyBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let safety = try interruptedRestore(at: "account", h, location, store)
        try h.write("finder", safety.appendingPathComponent("save/.DS_Store"))

        try SaveTransaction(store: store, isRunning: { false }).recover(location: location)
        let folder = location.directory(.account)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("data"), encoding: .utf8), "original")
        XCTAssertFalse(SaveFiles.exists(folder.appendingPathComponent(".DS_Store")))
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
    }

    // The new save is already in place: a lost safety backup must not keep Play off. The previous save may then
    // exist only in the transaction folder, so recovery leaves that folder as it is.
    func testCommittedRecoveryFinishesWithoutSafetyBackupAndKeepsPreviousSave() throws {
        for checkpoint in ["committed", "cleanup", "cleanup-item"] {
            let h = try SaveTestHome(); defer { h.remove() }
            let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
            let safety = try interruptedRestore(at: checkpoint, h, location, store)
            try FileManager.default.moveItem(at: safety, to: h.base.appendingPathComponent("moved by the player"))
            let previous = try transactionFiles(location)
            XCTAssertTrue(previous.contains { $0.hasSuffix("/account/data") }, checkpoint)

            XCTAssertNoThrow(try SaveTransaction(store: store, isRunning: { false }).recover(location: location), checkpoint)
            XCTAssertFalse(SaveTransaction.needsRecovery(location: location), checkpoint)
            XCTAssertEqual(try String(contentsOf: location.directory(.account).appendingPathComponent("data"), encoding: .utf8), "target", checkpoint)
            XCTAssertEqual(try transactionFiles(location), previous, checkpoint)
        }
    }

    // Without its safety backup, recovery still never guesses: an unfinished change or a save changed since stays blocked.
    func testRecoveryWithoutSafetyBackupStaysBlockedWhenResultIsNotTheCommittedSave() throws {
        for (checkpoint, external) in [("account", false), ("committed", true)] {
            let h = try SaveTestHome(); defer { h.remove() }
            let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
            let safety = try interruptedRestore(at: checkpoint, h, location, store)
            try FileManager.default.moveItem(at: safety, to: h.base.appendingPathComponent("moved by the player"))
            let file = location.directory(.account).appendingPathComponent("data")
            if external { try h.write("external change", file) }
            let previous = try transactionFiles(location)

            XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }).recover(location: location), checkpoint)
            XCTAssertTrue(SaveTransaction.needsRecovery(location: location), checkpoint)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), external ? "external change" : "target", checkpoint)
            XCTAssertEqual(try transactionFiles(location), previous, checkpoint)
        }
    }

    // The engine looks a save file up by the exact bytes of its name. Swift compares both spellings of "é" as equal,
    // so only the bytes on disk show a copy that respelled one.
    func testRestoreKeepsAccentedNameBytesWhenFinderTouchedBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let folder = location.directory(.account)
        let names = try writeAccentedSave(folder)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("current", folder.appendingPathComponent("extra"))
        let backup = try store.directory(snapshotID: target.id, titleID: h.tid).appendingPathComponent("save")
        for path in [".DS_Store", "Pok\u{E9}mon/.DS_Store"] { try h.write("finder", backup.appendingPathComponent(path)) }
        let opened = try nameBytes(backup), content = try SaveFiles.inventory(backup, slot: .account)

        try SaveTransaction(store: store, isRunning: { false }).restore(target, location: location, identity: h.identity)
        XCTAssertEqual(try nameBytes(folder), names)
        XCTAssertEqual(try SaveFiles.inventory(location), target.entries)
        XCTAssertEqual(try nameBytes(backup), opened)
        XCTAssertEqual(try SaveFiles.inventory(backup, slot: .account), content)
    }

    func testRollbackKeepsAccentedNameBytesWhenFinderTouchedSafetyBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let folder = location.directory(.account)
        try writeAccentedSave(folder)
        let safety = try interruptedRestore(at: "account", h, location, store).appendingPathComponent("save")
        let names = try nameBytes(safety)
        for path in [".DS_Store", "Pok\u{E9}mon/.DS_Store"] { try h.write("finder", safety.appendingPathComponent(path)) }
        let opened = try nameBytes(safety), content = try SaveFiles.inventory(safety, slot: .account)

        try SaveTransaction(store: store, isRunning: { false }).recover(location: location)
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("data"), encoding: .utf8), "original")
        XCTAssertTrue(names.contains(Array("caf\u{E9}.sav".utf8)))
        XCTAssertEqual(try nameBytes(folder), names)
        XCTAssertEqual(try nameBytes(safety), opened)
        XCTAssertEqual(try SaveFiles.inventory(safety, slot: .account), content)
        XCTAssertFalse(SaveTransaction.needsRecovery(location: location))
    }

    // A .DS_Store already in the save when the backup was made belongs to that save.
    func testFinderFileRecordedInBackupIsRestoredWithIt() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let folder = location.directory(.account), recorded = folder.appendingPathComponent(".DS_Store")
        try h.write("target", folder.appendingPathComponent("data"))
        try h.write("view", recorded)
        try h.write("kept", folder.appendingPathComponent("other/keep"))
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        let backup = try store.directory(snapshotID: target.id, titleID: h.tid).appendingPathComponent("save")
        for added in [nil, "other/.DS_Store"] as [String?] {
            let label = added ?? "untouched"
            try h.write("current", folder.appendingPathComponent("data"))
            try FileManager.default.removeItem(at: recorded)
            if let added { try h.write("finder", backup.appendingPathComponent(added)) }

            try SaveTransaction(store: store, isRunning: { false }).restore(target, location: location, identity: h.identity)
            XCTAssertEqual(try SaveFiles.inventory(location), target.entries, label)
            XCTAssertEqual(try String(contentsOf: recorded, encoding: .utf8), "view", label)
        }
    }

    func testEmptyFolderNamedLikeFinderFileRefusesBackup() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let file = location.directory(.account).appendingPathComponent("data")
        try h.write("target", file)
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("current", file)
        let backup = try store.directory(snapshotID: target.id, titleID: h.tid).appendingPathComponent("save")
        try FileManager.default.createDirectory(at: backup.appendingPathComponent(".DS_Store"), withIntermediateDirectories: false)

        XCTAssertThrowsError(try store.stageRestore(target, location: location)) {
            XCTAssertEqual($0 as? SaveFailure, .invalidSnapshot)
        }
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "current")
    }

    // The game may open while recovery looks for the safety backup.
    func testCommittedRecoveryWithoutSafetyBackupStopsWhenGameOpens() throws {
        let h = try SaveTestHome(); defer { h.remove() }
        let location = try h.location(); let store = SaveSnapshotStore(root: h.backups)
        let safety = try interruptedRestore(at: "committed", h, location, store)
        try FileManager.default.moveItem(at: safety, to: h.base.appendingPathComponent("moved by the player"))
        var checks = 0

        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { checks += 1; return checks > 1 }).recover(location: location))
        XCTAssertTrue(SaveTransaction.needsRecovery(location: location))
    }

    /// Writes composed names as a game would, without a URL that would respell them; returns the names on disk.
    @discardableResult
    private func writeAccentedSave(_ folder: URL) throws -> [[UInt8]] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let sub = "Pok\u{E9}mon", files = ["caf\u{E9}.sav", sub + "/\u{30D6}.bin"]
        XCTAssertEqual(mkdir(folder.path + "/" + sub, 0o755), 0)
        for path in files {
            let fd = open(folder.path + "/" + path, O_CREAT | O_EXCL | O_WRONLY, 0o644)
            XCTAssertGreaterThanOrEqual(fd, 0)
            try FileHandle(fileDescriptor: fd, closeOnDealloc: true).write(contentsOf: Data("progress".utf8))
        }
        let names = try nameBytes(folder)
        XCTAssertEqual(names, ([sub] + files).map { Array($0.utf8) }.sorted { $0.lexicographicallyPrecedes($1) })
        return names
    }

    /// Every path below a folder, as the bytes `readdir` returns.
    private func nameBytes(_ folder: URL) throws -> [[UInt8]] {
        func visit(_ path: [UInt8], _ prefix: [UInt8]) throws -> [[UInt8]] {
            let directory = try XCTUnwrap(opendir((path + [0]).map { CChar(bitPattern: $0) }))
            defer { closedir(directory) }
            var found: [[UInt8]] = []
            while let entry = readdir(directory) {
                let count = Int(entry.pointee.d_namlen), isFolder = entry.pointee.d_type == UInt8(DT_DIR)
                let name = withUnsafeBytes(of: &entry.pointee.d_name) { Array($0.prefix(count)) }
                if name == Array(".".utf8) || name == Array("..".utf8) { continue }
                found.append(prefix + name)
                if isFolder { found += try visit(path + Array("/".utf8) + name, prefix + name + Array("/".utf8)) }
            }
            return found
        }
        return try visit(Array(folder.path.utf8), []).sorted { $0.lexicographicallyPrecedes($1) }
    }

    /// Restores "target" over "original" and stops at a checkpoint; returns the folder of the safety backup.
    private func interruptedRestore(at checkpoint: String, _ h: SaveTestHome, _ location: SaveLocation,
                                    _ store: SaveSnapshotStore) throws -> URL {
        let folder = location.directory(.account)
        try h.write("target", folder.appendingPathComponent("data"))
        let target = try store.create(location: location, identity: h.identity, reason: .manual)
        try h.write("original", folder.appendingPathComponent("data"))
        try h.write("removed first", folder.appendingPathComponent("z"))
        var io = SaveFileIO()
        io.afterMutation = { if $0 == checkpoint { throw SaveFailure.io("Interrupted") } }
        XCTAssertThrowsError(try SaveTransaction(store: store, isRunning: { false }, io: io)
            .restore(target, location: location, identity: h.identity))
        XCTAssertTrue(SaveTransaction.needsRecovery(location: location))
        let safety = try XCTUnwrap(store.list(titleID: h.tid).first { $0.reason == .beforeRestore })
        return try store.directory(snapshotID: safety.id, titleID: h.tid)
    }

    private func transactionFiles(_ location: SaveLocation) throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: location.root.path)
            .filter { $0.hasPrefix(".nxlibrary-save-transaction-") }.sorted()
    }
}
