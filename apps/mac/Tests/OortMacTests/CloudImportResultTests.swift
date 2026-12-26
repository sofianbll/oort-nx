import XCTest
import OortLibrary
import NxnativeAdapter
@testable import OortMac

@MainActor
final class CloudImportResultTests: XCTestCase {
    func testAnUnreadableRecordGetsItsOwnResultInsteadOfAGlobalNotice() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let repository = CatalogRepository(store: .init(directory: root))
        let model = AppViewModel(settingsStore: .init(fileURL: root.appendingPathComponent("settings.json")),
                                 catalog: try repository.load(), repository: repository, registerNotifications: false)
        model.cloudLibrary.oortProbeInstallArchives(.init(backend: UnreadableRecord()))
        model.importCloudGames(manually: true)
        await model.cloudLibrary.importTask?.value
        XCTAssertEqual(model.settingsNotice?.title, L10n.text("Refresh results"))
        let rows = try XCTUnwrap(model.settingsNotice?.importResult?.rows)
        XCTAssertEqual(rows.map(\.state), [.unreadableRecord])
        XCTAssertEqual(rows.map(\.name), ["0100000000008000"])
        XCTAssertFalse(rows[0].inLibrary)
        XCTAssertTrue(model.libraryGames.isEmpty)
    }

    func testRowsDistinguishTheFourCasesAndNeverClaimAnUnpublishedGame() {
        let fr = AppLocale(language: .french, region: "FR")
        let en = AppLocale(language: .english, region: "US")
        let old = game("Solar Garden", title: "0100000000001000")
        let new = game("Lunar Rally", title: "0100000000002000")
        let other = game("Paper Harbor", title: "0100000000003000")
        let single = result(checked: [new.title], catalog: [new])
        XCTAssertEqual(single.summary(context: fr), "1 jeu ajouté.")
        let many = result(checked: [old.title, new.title, other.title, new.title, "0100000000009000"],
                          previous: [old.id, other.id], catalog: [old, new, other])
        XCTAssertEqual(many.rows.map(\.state), [.existing, .added, .existing])
        XCTAssertEqual(many.summary(context: en), "1 game added. 2 games were already in your library.")
        let partial = result(checked: [old.title], records: [new.title], sources: ["0100000000004000"],
                             ambiguous: ["Paper Harbor\n"], previous: [old.id, new.id], catalog: [old, new])
        XCTAssertEqual(partial.rows.map(\.state), [.existing, .unreadableRecord, .ambiguousFiles, .unreadableFiles])
        XCTAssertEqual(partial.rows[1].detailKey, "The game is still in your library.")
        XCTAssertEqual(partial.rows[2].name, "Paper Harbor")
        XCTAssertEqual(partial.summary(context: fr), "1 copie vérifiée. 3 copies à vérifier.")
        let failed = CloudImportResult(rows: Array(partial.rows.dropFirst()))
        XCTAssertEqual(failed.summary(context: en), "No copies checked. No games added.")
        XCTAssertTrue(result(checked: ["0100000000009000"]).rows.isEmpty)
    }

    /// The copy is whole and nothing is left to check again: its row says the format, the summary counts no review.
    func testAnUnknownFormatIsNeitherUnreadableNorToReview() {
        let fr = AppLocale(language: .french, region: "FR")
        let old = game("Solar Garden", title: "0100000000001000")
        let archive = "Kart World [0400000000005000]"
        let read = result(checked: [old.title], unrecognized: [archive], previous: [old.id], catalog: [old])
        XCTAssertEqual(read.rows.map(\.name), ["Solar Garden", archive])
        XCTAssertEqual(L10n.text(read.rows[1].state.titleKey, context: fr), "Format non reconnu")
        XCTAssertEqual(L10n.text(read.rows[1].detailKey, context: fr),
                       "Oort NX ne sait pas ouvrir cette copie. Elle est toujours dans ton Drive.")
        XCTAssertFalse(read.rows[1].canRefresh)
        XCTAssertEqual(read.summary(context: fr), "1 jeu était déjà dans ta bibliothèque.")
        XCTAssertEqual(result(unrecognized: [archive]).summary(context: fr), "Aucune copie vérifiée. Aucun jeu ajouté.")
        XCTAssertEqual(result().summary(context: fr), "")
    }

    /// Drive keeps the same file both times: only this Mac decides whether the game counts as one to download.
    func testTheCountToDownloadLeavesOutAGameWhoseFilesAreOnThisMac() async throws {
        let title = "0100000000001000", name = "Solar Garden [0100000000001000]"
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = root.appendingPathComponent(name), file = folder.appendingPathComponent("Solar Garden.nsp")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data([1]).write(to: file)
        addTeardownBlock { AppData.preferences.removeObject(forKey: "NXLibrary_CloudLastKnownAvailability") }
        var game = PortedGame(name: "Solar Garden", url: root, platform: .macApp, sizeBytes: 1, modificationDate: .now, titleId: title)
        game.sources = [.init(url: file, kind: .base, titleId: title, sizeBytes: 1)]
        let repository = CatalogRepository(store: .init(directory: root))
        let model = AppViewModel(settingsStore: .init(fileURL: root.appendingPathComponent("settings.json")),
                                 catalog: try repository.mergeNXNative(scanned: [game], enableSource: true),
                                 repository: repository, registerNotifications: false)
        let drive = RcloneStorageBackend(remote: "fixture", root: "Games", executable: URL(fileURLWithPath: "/usr/bin/false")) { _, args, _ in
            func row(_ name: String, folder: Bool) -> String { #"[{"Name":"\#(name)","Path":"\#(name)","Size":1,"IsDir":\#(folder)}]"# }
            if args.contains("--stat") { return .init(status: 0, stdout: #"{"IsDir":true}"#, stderr: "") }
            switch args[1] {
            case "fixture:Games": return .init(status: 0, stdout: row("GameFiles", folder: true), stderr: "")
            case "fixture:Games/GameFiles": return .init(status: 0, stdout: row(name, folder: true), stderr: "")
            case "fixture:Games/GameFiles/\(name)": return .init(status: 0, stdout: row("Solar Garden.nsp", folder: false), stderr: "")
            default: return .init(status: 3, stdout: "", stderr: "directory not found")
            }
        }
        let cloud = model.cloudLibrary
        cloud.oortProbeInstallArchives(.init(backend: drive), sources: .init(backend: drive, root: "Games/GameFiles"))
        cloud.hasRestoredQueue = true
        let id = try XCTUnwrap(model.libraryGames.first?.id)
        func check() async {
            model.importCloudGames(manually: true)
            await cloud.importTask?.value
            await cloud.catalogCheck?.task.value
        }
        await check()
        XCTAssertNil(cloud.checkFailure)
        XCTAssertTrue(cloud.catalogChecked, "The check of each game must have run")
        XCTAssertFalse(cloud.lastKnown.personalFiles.contains(id))
        try FileManager.default.moveItem(at: file, to: root.appendingPathComponent("elsewhere.nsp"))
        await check()
        XCTAssertTrue(cloud.catalogChecked)
        XCTAssertEqual(cloud.lastKnown.personalFiles, [id])
    }

    private func game(_ name: String, title: String) -> CloudImportResult.CatalogEntry {
        (title, UUID(), name)
    }

    private func result(checked: [String] = [], records: [String] = [], sources: [String] = [], ambiguous: [String] = [],
                        unrecognized: [String] = [], previous: Set<UUID> = [],
                        catalog: [CloudImportResult.CatalogEntry] = []) -> CloudImportResult {
        .init(checked: checked, invalidRecords: records, invalidSources: sources, ambiguousFolders: ambiguous,
              unreadableFolders: [], unrecognizedFolders: unrecognized, previous: previous, catalog: catalog)
    }

    private struct UnreadableRecord: StorageBackend {
        func rootDirectories() async throws -> [String] { ["0100000000008000"] }
        func list() async throws -> [StorageObject] {
            [.init(key: .init("0100000000008000/manifests/invalid.json"), size: 2, hashes: [:])]
        }
        func get(_ key: StorageObjectKey, to destination: URL,
                 progress: (@Sendable (StorageProgress) -> Void)?) async throws {
            try Data("{}".utf8).write(to: destination)
        }
        func put(_ source: URL, as object: StorageObject,
                 progress: (@Sendable (StorageProgress) -> Void)?) async throws { throw StorageBackendError.invalidKey }
        func delete(_ key: StorageObjectKey) async throws { throw StorageBackendError.invalidKey }
        func verify(_ object: StorageObject) async throws { throw StorageBackendError.invalidKey }
    }
}
