import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class SavePresentationTests: XCTestCase {
    func testSavesOpensPanelWithoutMovingCheats() {
        XCTAssertEqual(GameOptionsRow.openSaves.title, "Saves")
        XCTAssertTrue(GameOptionsRow.openSaves.opensSubmenu)
        let p = GameOptionsPresentation(supportsRenderScale: false, isPlayable: true, sourcesDetached: false)
        let rows = p.focusableRows(level: .main, origin: .details)
        XCTAssertEqual(Array(rows.prefix(5)), [.play, .editDetails, .cheats, .mods, .openSaves])
        XCTAssertEqual(Array(rows.suffix(3)), [.rebuild, .showInFinder, .removeGame])
    }
    func testCloudImportHasAnActionInsteadOfBeingDisabled() {
        XCTAssertEqual(SavePresentation.importAction(available: true, busy: false, running: false,
            recovery: false, cloud: true), .cloudSettings)
        XCTAssertEqual(SavePresentation.importAction(available: true, busy: false, running: false,
            recovery: false, cloud: false), .chooseFolder)
        XCTAssertEqual(SavePresentation.importAction(available: true, busy: true, running: false,
            recovery: false, cloud: true), .unavailable)
        XCTAssertEqual(SavePresentation.importAction(available: true, busy: false, running: true,
            recovery: false, cloud: false), .unavailable)
    }
    func testRestoreWarningNamesVersionsAndKeepsBackupPromise() {
        let identity = SaveIdentity(titleID: "0100000000000001", gameName: "Game", version: "1.0", buildID: nil)
        let snapshot = SaveSnapshot(id: UUID(), identity: identity, created: Date(), reason: .manual, presentSlots: [], entries: [])
        let message = SavePresentation.restoreMessage(snapshot, installedVersion: "2.0")
        XCTAssertTrue(message.contains("1.0")); XCTAssertTrue(message.contains("2.0"))
        XCTAssertTrue(message.contains("backed up")); XCTAssertTrue(message.contains("Cloud"))
    }
    func testRunningAndCloudCopyExplainsScope() {
        XCTAssertTrue(SavePresentation.cloudNotice.contains("local"))
        XCTAssertTrue(SavePresentation.closedNotice.contains("Finder"))
        XCTAssertTrue(SavePresentation.importWarning.contains("newer"))
    }

    /// A save copy refused for space says so in the player's language and offers Storage; another failure quotes macOS.
    func testCopyFailuresNameTheirCause() throws {
        XCTAssertEqual(SaveFailure.copy(errno: ENOSPC), .noSpace)
        XCTAssertEqual(SaveFailure.noSpace.localizedDescription,
                       "There is not enough space on this Mac to copy the save. Free some space, then try again.")
        guard case .copyFailed(let reason) = SaveFailure.copy(errno: EACCES) else { return XCTFail("EACCES is not a full disk") }
        XCTAssertFalse(reason.isEmpty)
        XCTAssertEqual(SaveFailure.copyFailed(reason).localizedDescription, "The save could not be copied. macOS says: " + reason)
        let folder = FileManager.default.temporaryDirectory
        XCTAssertThrowsError(try SaveFiles.checkSpace(at: folder, bytes: .max)) { XCTAssertEqual($0 as? SaveFailure, .noSpace) }
    }

    func testLegacyAndMultiuserRestoreExplainTheirScope() {
        let identity = SaveIdentity(titleID: "0100000000000001", gameName: "Game", version: nil, buildID: nil)
        var snapshot = SaveSnapshot(id: UUID(), identity: identity, created: Date(), reason: .manual, presentSlots: [], entries: [])
        XCTAssertTrue(SavePresentation.restoreMessage(snapshot, installedVersion: nil).contains("kept"))
        snapshot.schemaVersion = 2
        XCTAssertTrue(SavePresentation.restoreMessage(snapshot, installedVersion: nil).contains("all local users"))
        XCTAssertTrue(SavePresentation.cloudNotice.contains("primary"))
        XCTAssertEqual(SavePresentation.slotName(.user2), "User 2")
        XCTAssertEqual(SavePresentation.slotName(.users), "Local users")
    }
}
