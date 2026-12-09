import XCTest
@testable import OortMac

/// Settings → Permissions with every source replaced: no macOS request, no folder, no keychain is touched.
@MainActor
final class PermissionsModelTests: XCTestCase {
    private final class Fake {
        var notification = NotificationStatus.notAsked
        var notificationAnswer = NotificationStatus.allowed
        var folders = [PermissionsFolder(url: URL(fileURLWithPath: "/fixture/Games"), isAppsFolder: false),
                       PermissionsFolder(url: URL(fileURLWithPath: "/fixture/Apps"), isAppsFolder: true)]
        var removable: Set<String> = []
        var access: [String: FolderAccess] = [:]
        var drive = true
        var passwordReadable = true
        var openable: Set<String> = []
        var log: [String] = []
        /// Runs once, in the middle of the next folder read: a result that arrives late.
        var duringRead: (() async -> Void)?

        var sources: PermissionsSources {
            PermissionsSources(
                notificationStatus: { self.notification },
                requestNotifications: { self.log.append("notifications"); self.notification = self.notificationAnswer },
                gameFolders: { self.folders },
                access: { url in
                    self.log.append("read \(url.path)")
                    if let hook = self.duringRead { self.duringRead = nil; await hook() }
                    return self.access[url.path] ?? .allowed
                },
                isRemovable: { self.removable.contains($0.path) },
                hasDriveConnection: { self.drive },
                readDrivePassword: { self.log.append("password"); return self.passwordReadable },
                open: { url in self.log.append("open \(url.absoluteString)"); return self.openable.contains(url.absoluteString) })
        }
    }

    private func model(_ fake: Fake) -> PermissionsModel { PermissionsModel(sources: fake.sources) }

    // MARK: States of each row

    func testNotificationsFollowTheSystemState() async {
        let fake = Fake()
        let model = model(fake)
        for (status, expected) in [(NotificationStatus.notAsked, PermissionsModel.State.notAsked),
                                   (.allowed, .allowed), (.denied, .denied)] {
            fake.notification = status
            await model.refresh()
            XCTAssertEqual(model.state(.notifications), expected)
        }
        XCTAssertEqual(fake.log, [], "reading the state asks nothing")
    }

    func testFolderRowsStartNotCheckedAndAreNotReadByTheModel() async {
        let fake = Fake()
        let model = model(fake)
        await model.refresh()
        XCTAssertEqual(model.state(.gameFolders), .notAsked)
        XCTAssertEqual(fake.log, [], "no folder is read before a press")
    }

    func testGameFoldersAllowedWhenEveryFolderReads() async {
        let fake = Fake()
        let model = model(fake)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .allowed)
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Apps"])
    }

    func testGameFoldersRefusedNamesTheFolderThatRefused() async {
        let fake = Fake()
        fake.access["/fixture/Games"] = .denied
        let model = model(fake)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .denied)
        XCTAssertEqual(model.refusedFolders.map(\.url.path), ["/fixture/Games"])
    }

    func testAMissingFolderIsNotARefusal() async {
        let fake = Fake()
        fake.access["/fixture/Games"] = .missing
        let model = model(fake)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .allowed, "the folder that exists reads")
        fake.access["/fixture/Apps"] = .missing
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .notNeeded, "nothing left to read")
    }

    func testWithoutAFolderTheRowHasNothingToAsk() {
        let fake = Fake()
        fake.folders = []
        let model = model(fake)
        XCTAssertEqual(model.state(.gameFolders), .notNeeded)
        XCTAssertEqual(model.state(.externalDrives), .notNeeded)
    }

    func testExternalDrivesAreNotNeededWithoutARemovableFolder() async {
        let fake = Fake()
        let model = model(fake)
        XCTAssertEqual(model.state(.externalDrives), .notNeeded)
        await model.perform(.externalDrives)
        XCTAssertEqual(fake.log, [], "a row that does not apply never reads")
    }

    func testExternalDrivesReadOnlyTheRemovableFolderAndTheOthersAreLeftToGameFolders() async {
        let fake = Fake()
        fake.removable = ["/fixture/Games"]
        let model = model(fake)
        XCTAssertEqual(model.state(.externalDrives), .notAsked)
        await model.perform(.externalDrives)
        XCTAssertEqual(fake.log, ["read /fixture/Games"])
        XCTAssertEqual(model.state(.externalDrives), .allowed)
        await model.perform(.gameFolders)
        XCTAssertEqual(fake.log.last, "read /fixture/Apps")
        fake.access["/fixture/Games"] = .denied
        await model.perform(.externalDrives)
        XCTAssertEqual(model.state(.externalDrives), .denied)
        XCTAssertEqual(model.state(.gameFolders), .allowed, "a refusal on the drive does not touch the other row")
    }

    func testGoogleDriveStatesFollowTheKeychainRead() async {
        let fake = Fake()
        let model = model(fake)
        XCTAssertEqual(model.state(.googleDrive), .notAsked)
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .allowed)
        fake.passwordReadable = false
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .denied)
        fake.passwordReadable = true
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .allowed, "a refused keychain read is asked again: it has no System Settings pane")
    }

    func testGoogleDriveRowIsOnlyThereWithAConnection() async {
        let fake = Fake()
        fake.drive = false
        let model = model(fake)
        XCTAssertFalse(model.showsDrive)
        await model.perform(.googleDrive)
        XCTAssertEqual(fake.log, [], "no connection, no keychain read")
        await model.askForEverythingMissing()
        XCTAssertFalse(fake.log.contains("password"))
    }

    // MARK: Ask for everything missing

    func testAskAllFollowsTheOrderOfTheRows() async {
        let fake = Fake()
        fake.removable = ["/fixture/Apps"]
        let model = model(fake)
        await model.refresh()
        await model.askForEverythingMissing()
        XCTAssertEqual(fake.log, ["notifications", "read /fixture/Games", "read /fixture/Apps", "password"])
        XCTAssertEqual(Set(PermissionsModel.Row.allCases.map(model.state)), [.allowed])
        XCTAssertTrue(model.refused.isEmpty)
        XCTAssertFalse(model.canAskAll)
        XCTAssertFalse(model.isAsking)
    }

    func testAskAllSkipsWhatIsAllowedOrNotNeeded() async {
        let fake = Fake()
        fake.notification = .allowed
        fake.drive = false
        let model = model(fake)
        await model.refresh()
        await model.askForEverythingMissing()
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Apps"],
                       "notifications are allowed, no drive is in use, no connection is configured")
    }

    func testAskAllNeverAsksAgainWhatWasRefusedAndGoesOnWithTheNextRow() async {
        let fake = Fake()
        fake.notification = .denied
        let model = model(fake)
        await model.refresh()
        await model.askForEverythingMissing()
        XCTAssertFalse(fake.log.contains("notifications"), "macOS does not ask twice: the row waits for System Settings")
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Apps", "password"])
        XCTAssertEqual(model.refused, [.notifications])
    }

    func testAFreshRefusalStaysOnItsRowAndTheChainContinues() async {
        let fake = Fake()
        fake.notificationAnswer = .denied
        fake.access["/fixture/Apps"] = .denied
        fake.passwordReadable = false
        let model = model(fake)
        await model.refresh()
        await model.askForEverythingMissing()
        XCTAssertEqual(fake.log, ["notifications", "read /fixture/Games", "read /fixture/Apps", "password"])
        XCTAssertEqual(model.refused, [.notifications, .gameFolders, .googleDrive], "the final list, in the order of the rows")
        XCTAssertEqual(model.refusedFolders.map(\.url.path), ["/fixture/Apps"])
    }

    func testAskAllDoesNotRunTwiceAtTheSameTime() async {
        let fake = Fake()
        let model = model(fake)
        await model.refresh()
        fake.duringRead = { await model.askForEverythingMissing() }
        await model.askForEverythingMissing()
        XCTAssertEqual(fake.log.filter { $0 == "notifications" }.count, 1)
        XCTAssertEqual(fake.log.filter { $0 == "password" }.count, 1)
        XCTAssertEqual(fake.log.filter { $0 == "read /fixture/Games" }.count, 1, "the second press, in the middle of a read, asks nothing")
    }

    // MARK: System Settings

    func testARefusedRowOpensItsPaneAndDoesNotAskAgain() async {
        let fake = Fake()
        fake.notification = .denied
        fake.openable = [SystemSettingsPane.notifications.url.absoluteString]
        let model = model(fake)
        await model.refresh()
        await model.perform(.notifications)
        XCTAssertEqual(fake.log, ["open x-apple.systempreferences:com.apple.Notifications-Settings.extension"])
    }

    func testFoldersOpenFilesAndFolders() async {
        let fake = Fake()
        fake.access["/fixture/Games"] = .denied
        fake.removable = ["/fixture/Apps"]
        fake.openable = [SystemSettingsPane.filesAndFolders.url.absoluteString]
        let model = model(fake)
        await model.perform(.gameFolders)
        fake.log = []
        await model.perform(.gameFolders)
        XCTAssertEqual(fake.log, ["open x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders"])
    }

    func testWhenTheAddressDoesNotOpenTheSettingsAppOpens() {
        let fake = Fake()
        let model = model(fake)
        model.openSettings(.filesAndFolders)
        XCTAssertEqual(fake.log, ["open x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders",
                                  "open \(SystemSettingsPane.app.absoluteString)"])
        fake.log = []
        fake.openable = [SystemSettingsPane.notifications.url.absoluteString]
        model.openSettings(.notifications)
        XCTAssertEqual(fake.log.count, 1, "no fallback when the address opened")
    }

    func testBackFromSystemSettingsALiftedRefusalIsSeenWithoutAnotherAsk() async {
        let fake = Fake()
        fake.access["/fixture/Games"] = .denied
        let model = model(fake)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .denied)
        fake.access["/fixture/Games"] = .allowed
        fake.passwordReadable = false
        await model.recheckRefusals()
        XCTAssertEqual(model.state(.gameFolders), .allowed)
        XCTAssertEqual(model.state(.googleDrive), .notAsked, "the keychain is not read again behind the player's back")
        XCTAssertFalse(fake.log.contains("password"))
    }

    // MARK: A late answer

    func testAReadThatEndsAfterTheFoldersChangedIsDropped() async {
        let fake = Fake()
        let model = model(fake)
        fake.duringRead = {
            fake.folders = [PermissionsFolder(url: URL(fileURLWithPath: "/fixture/Other"), isAppsFolder: false)]
            await model.refresh()
        }
        fake.access["/fixture/Games"] = .denied
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .notAsked, "the old read says nothing about the new folder")
        XCTAssertTrue(model.refusedFolders.isEmpty)
    }

    // MARK: Notice E17

    func testTheIdentifierNoticeOffersThePageAndOpensIt() {
        var opened = 0
        let notice = SettingsNotice.identifierMoved { opened += 1 }
        XCTAssertEqual(notice.actionTitle, "See permissions")
        XCTAssertEqual(notice.cancelTitle, "Later")
        XCTAssertTrue(notice.primaryFirst)
        XCTAssertEqual(notice.defaultAnswer, .retry, "it opens on the main answer")
        XCTAssertEqual(notice.choices, ["Later", "See permissions"], "a pair: the way out on the left, the action on the right")
        notice.runAnswer(.back)
        XCTAssertEqual(opened, 0, "Later does nothing")
        notice.runAnswer(.retry)
        XCTAssertEqual(opened, 1)
    }
}
