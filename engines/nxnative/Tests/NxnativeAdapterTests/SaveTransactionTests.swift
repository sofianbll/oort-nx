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
}
