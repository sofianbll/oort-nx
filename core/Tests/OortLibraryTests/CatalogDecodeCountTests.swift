import Foundation
import Synchronization
import XCTest
@testable import OortLibrary

/// How many times a player's gesture reads the whole catalog from JSON: with 500 games each reading is felt.
final class CatalogDecodeCountTests: XCTestCase {
    private static let games = 500

    /// One favourite reads the whole catalog four times: the load, the save's own reading, the encoded bytes and the
    /// staged file. The backup of a sound main file is never decoded.
    func testAFavouriteReadsTheCatalogFourTimesAndNeverItsBackup() throws {
        try withLibrary { store, saved, _ in
            CountedRecord.decoded.withLock { $0 = 0 }
            let changed = try CatalogRepository(store: store).setFavorite(true, for: saved.games[0].id)
            let decoded = CountedRecord.decoded.withLock { $0 }
            XCTAssertTrue(changed.games[0].isFavorite)
            XCTAssertEqual(Double(decoded) / Double(Self.games), 4, "whole catalogs decoded for one favourite")
        }
    }

    /// An unreadable main file is when the backup matters: it is decoded, and the error says whether it can be used.
    func testADamagedMainStillSaysWhetherItsBackupCanBeUsed() throws {
        try withLibrary { store, _, folder in
            try Data("damaged".utf8).write(to: folder.appendingPathComponent("catalog.json"))
            CountedRecord.decoded.withLock { $0 = 0 }
            XCTAssertThrowsError(try store.loadOrMigrate()) {
                XCTAssertEqual($0 as? CatalogStoreError, .invalidCatalog(backupAvailable: true))
            }
            XCTAssertEqual(CountedRecord.decoded.withLock { $0 }, Self.games, "the backup, once")
            try Data("damaged too".utf8).write(to: folder.appendingPathComponent("catalog.json.bak"))
            XCTAssertThrowsError(try store.loadOrMigrate()) {
                XCTAssertEqual($0 as? CatalogStoreError, .invalidCatalog(backupAvailable: false))
            }
        }
    }

    /// 500 saved games, in the main file and in its backup.
    private func withLibrary(_ body: (CatalogStore, CatalogDocument, URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("catalog-count-\(UUID())")
        defer { try? FileManager.default.removeItem(at: folder) } // ignored: only the disposable fixture is removed
        let store = CatalogStore(directory: folder, kinds: .init([CountedRecord.self]), legacy: nil)
        var draft = try store.loadOrMigrate()
        draft.games = (0..<Self.games).map {
            let record = CountedRecord(id: UUID(), name: "Fixture \($0)")
            return CatalogGame(record: record, personalizationKey: record.id.uuidString)
        }
        let first = try store.save(draft, expectedRevision: draft.revision)
        try body(store, try store.save(first, expectedRevision: first.revision), folder)
    }
}

/// A source's record that counts how often it is read from JSON.
private struct CountedRecord: CatalogSourceRecord {
    static let integration = CatalogIntegration(rawValue: "counted")
    static let decoded = Mutex(0)
    let id: UUID
    let name: String
    var isFavorite = false
    var isHidden = false
    var isInstalledForLibrary: Bool { true }
    var librarySearchTerms: [String] { [] }

    init(id: UUID, name: String) { self.id = id; self.name = name }
    private enum CodingKeys: String, CodingKey { case id, name, isFavorite, isHidden }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        isFavorite = try c.decode(Bool.self, forKey: .isFavorite)
        isHidden = try c.decode(Bool.self, forKey: .isHidden)
        Self.decoded.withLock { $0 += 1 }
    }
    func validateRecord(personalizationKey: String) throws {}
    func presence(sourceEnabled: Bool) -> CatalogRecordPresence {
        .init(requiresReview: false, isDownloading: false, isListedNormally: true, launchTarget: nil, installations: [])
    }
}
