import XCTest
import OortLibrary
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
        var password = PasswordRead.read
        /// Makes every ask wait this long, unless it is cancelled: a source that blocks.
        var delay: Duration?
        /// Runs once, in the middle of the notification request.
        var duringRequest: (() async -> Void)?
        var openable: Set<String> = []
        var log: [String] = []
        /// Runs once, in the middle of the next folder read: a result that arrives late.
        var duringRead: (() async -> Void)?

        var sources: PermissionsSources {
            PermissionsSources(
                notificationStatus: { self.notification },
                requestNotifications: {
                    self.log.append("notifications")
                    if let hook = self.duringRequest { self.duringRequest = nil; await hook() }
                    if let delay = self.delay { try? await Task.sleep(for: delay) } // ignored: a cancelled sleep ends the wait, which is the point
                    if Task.isCancelled { return } // a prompt nobody answered changes nothing
                    self.notification = self.notificationAnswer
                },
                gameFolders: { self.folders },
                access: { url in
                    self.log.append("read \(url.path)")
                    if let hook = self.duringRead { self.duringRead = nil; await hook() }
                    if let delay = self.delay { try? await Task.sleep(for: delay) } // ignored: a cancelled sleep ends the wait, which is the point
                    return self.access[url.path] ?? .allowed
                },
                isRemovable: { self.removable.contains($0.path) },
                hasDriveConnection: { self.drive },
                readDrivePassword: {
                    self.log.append("password")
                    if let delay = self.delay { try? await Task.sleep(for: delay) } // ignored: a cancelled sleep ends the wait, which is the point
                    return self.password
                },
                open: { url in self.log.append("open \(url.absoluteString)"); return self.openable.contains(url.absoluteString) })
        }
    }

    private func model(_ fake: Fake, timeouts: PermissionsTimeouts = .init()) -> PermissionsModel {
        PermissionsModel(sources: fake.sources, timeouts: timeouts)
    }
    private let quick = PermissionsTimeouts(folder: .milliseconds(60), player: .milliseconds(60))

    private func waitUntilRequestReturns(_ model: PermissionsModel) async throws {
        let deadline = ContinuousClock.now + .seconds(2)
        while model.isAsking && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertFalse(model.isAsking, "a completed source releases the request slot")
    }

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
        XCTAssertEqual(model.state(.gameFolders), .partial, "reading one of two configured folders is not a full check")
        XCTAssertEqual(model.foldersNotFound(.gameFolders).map(\.url.path), ["/fixture/Games"])
        fake.access["/fixture/Apps"] = .missing
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .missing, "a missing configured folder is not an unconfigured folder")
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
        fake.password = .refused
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .denied)
        fake.password = .read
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
        fake.password = .refused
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

    func testBackFromSystemSettingsAReopenedFolderIsCheckedOnAPressNeverByTheActivation() async {
        let fake = Fake()
        fake.access["/fixture/Games"] = .denied
        let model = model(fake)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .denied)
        await model.appBecameActive()
        XCTAssertEqual(model.state(.gameFolders), .denied, "the player did not go to System Settings: nothing changes")
        await model.perform(.gameFolders)           // opens System Settings
        fake.log = []
        fake.password = .refused
        await model.appBecameActive()
        XCTAssertEqual(model.state(.gameFolders), .notAsked, "back from System Settings: to be checked again, by a press")
        XCTAssertTrue(model.refusedFolders.isEmpty)
        XCTAssertEqual(fake.log, [], "the activation opens no folder and reads no password: macOS could ask")
        fake.access["/fixture/Games"] = .allowed
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .allowed)
    }

    func testTheActivationReadsTheNotificationStateAndNothingWhileAnAskRuns() async {
        let fake = Fake()
        let model = model(fake)
        await model.refresh()
        fake.notification = .allowed
        await model.appBecameActive()
        XCTAssertEqual(model.state(.notifications), .allowed)
        fake.notification = .denied
        fake.duringRead = {
            await model.appBecameActive()
            XCTAssertEqual(model.state(.notifications), .allowed, "an ask is running: the activation waits")
        }
        await model.perform(.gameFolders)
    }

    // MARK: One ask at a time

    func testTwoPressesOnARowAskOnce() async {
        let fake = Fake()
        let model = model(fake)
        fake.duringRead = {
            await model.perform(.gameFolders)
            XCTAssertNil(model.press(.gameFolders), "a press while an ask runs does nothing")
            XCTAssertNil(model.pressAskAll())
        }
        await model.perform(.gameFolders)
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Apps"], "each folder read once")
        XCTAssertFalse(model.isAsking)
    }

    func testAPressOnARowAndAPressOnAskAllAskOnce() async throws {
        let fake = Fake()
        let model = model(fake)
        let first = try XCTUnwrap(model.press(.gameFolders))
        XCTAssertTrue(model.isAsking, "set at the press, before the task starts")
        XCTAssertNil(model.pressAskAll())
        await first.value
        XCTAssertFalse(model.isAsking)
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Apps"])
    }

    // MARK: Leaving the page

    func testLeavingThePageStopsTheChainBetweenTwoRows() async throws {
        let fake = Fake()
        let model = model(fake)
        await model.refresh()
        fake.duringRequest = { model.cancel() }
        let task = try XCTUnwrap(model.pressAskAll())
        await task.value
        XCTAssertEqual(fake.log, ["notifications"], "no folder read and no password read after the page is gone")
        try await waitUntilRequestReturns(model)
        XCTAssertEqual(model.state(.gameFolders), .notAsked)
    }

    func testLeavingThePageStopsAReadAndKeepsNoAnswer() async throws {
        let fake = Fake()
        fake.access["/fixture/Games"] = .denied
        let model = model(fake)
        fake.duringRead = { model.cancel() }
        let task = try XCTUnwrap(model.press(.gameFolders))
        await task.value
        XCTAssertEqual(fake.log, ["read /fixture/Games"], "the second folder is not read")
        XCTAssertEqual(model.state(.gameFolders), .notAsked)
        try await waitUntilRequestReturns(model)
    }

    func testReopeningThePageCannotOverlapACancelledNativeRead() async throws {
        let fake = Fake()
        let slot = PermissionsModel.RequestSlot()
        let first = PermissionsModel(sources: fake.sources, requestSlot: slot)
        var release: CheckedContinuation<Void, Never>?
        fake.duringRead = {
            await withCheckedContinuation {
                release = $0
                first.cancel()
            }
        }
        let task = try XCTUnwrap(first.press(.gameFolders))
        await task.value

        let reopened = PermissionsModel(sources: fake.sources, requestSlot: slot)
        XCTAssertTrue(reopened.isAsking)
        XCTAssertNil(reopened.pressAskAll())
        XCTAssertEqual(fake.log, ["read /fixture/Games"])
        try XCTUnwrap(release).resume()
        try await waitUntilRequestReturns(reopened)

        XCTAssertEqual(first.state(.gameFolders), .notAsked)
        await reopened.perform(.gameFolders)
        XCTAssertEqual(reopened.state(.gameFolders), .allowed)
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Games", "read /fixture/Apps"])
    }

    // MARK: A source that blocks

    func testAnUnansweredFolderStopsAskAllAndBlocksAnotherRequestUntilTheReadReturns() async throws {
        let fake = Fake()
        fake.notification = .allowed
        fake.removable = ["/fixture/Apps"]
        let model = model(fake, timeouts: quick)
        await model.refresh()
        var release: CheckedContinuation<Void, Never>?
        fake.duringRead = { await withCheckedContinuation { release = $0 } }
        let task = try XCTUnwrap(model.pressAskAll())
        await task.value

        XCTAssertEqual(model.state(.gameFolders), .timedOut)
        XCTAssertEqual(fake.log, ["read /fixture/Games"], "the time limit stops the chain before any other prompt")
        let retry = model.press(.externalDrives)
        XCTAssertNil(retry, "opendir can still wait for macOS; a new press cannot start a second request")
        await retry?.value
        let result = try XCTUnwrap(release)
        result.resume()
        try await waitUntilRequestReturns(model)

        XCTAssertEqual(model.state(.gameFolders), .timedOut, "the late answer does not change the row")
        await model.askForEverythingMissing()
        XCTAssertEqual(fake.log, ["read /fixture/Games", "read /fixture/Games", "read /fixture/Apps", "password"])
        XCTAssertEqual(model.state(.externalDrives), .allowed)
    }

    func testAFolderThatDoesNotAnswerShowsATimeoutAndTheAskEnds() async throws {
        let fake = Fake()
        fake.delay = .seconds(30)
        let model = model(fake, timeouts: quick)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .timedOut)
        try await waitUntilRequestReturns(model)
        XCTAssertEqual(fake.log, ["read /fixture/Games"], "the next folder is not tried after a silence")
        fake.delay = nil
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .allowed, "a later press works")
    }

    func testALateAnswerAfterTheLimitIsNeverApplied() async {
        let fake = Fake()
        fake.delay = .milliseconds(200)
        let model = model(fake, timeouts: quick)
        await model.perform(.gameFolders)
        XCTAssertEqual(model.state(.gameFolders), .timedOut)
        try? await Task.sleep(for: .milliseconds(400)) // ignored: only the time passing matters
        XCTAssertEqual(model.state(.gameFolders), .timedOut)
    }

    func testAKeychainThatWaitsForThePlayerShowsATimeout() async throws {
        let fake = Fake()
        fake.delay = .seconds(30)
        let model = model(fake, timeouts: quick)
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .timedOut)
        try await waitUntilRequestReturns(model)
    }

    func testAnUnansweredNotificationPromptIsNotARefusal() async throws {
        let fake = Fake()
        fake.delay = .seconds(30)
        let model = model(fake, timeouts: quick)
        await model.perform(.notifications)
        XCTAssertEqual(model.state(.notifications), .timedOut)
        try await waitUntilRequestReturns(model)
    }

    // MARK: Keychain: read, refused, absent

    func testAnAbsentPasswordIsNotARefusal() async {
        let fake = Fake()
        fake.password = .absent
        let model = model(fake)
        await model.perform(.googleDrive)
        XCTAssertEqual(model.state(.googleDrive), .notNeeded)
        XCTAssertFalse(model.showsDrive, "nothing to read: the row leaves")
        XCTAssertFalse(model.refused.contains(.googleDrive))
        fake.log = []
        await model.askForEverythingMissing()
        XCTAssertFalse(fake.log.contains("password"))
    }

    func testThePasswordCommandIsTheOneRcloneRuns() {
        XCTAssertEqual(MacPlatformServices.rclonePasswordArguments.joined(separator: " "), "/usr/bin/security find-generic-password -a rclone -s rclone-config -w")
        XCTAssertEqual(MacPlatformServices.rclonePasswordArguments[3], RcloneConfiguration.account)
        XCTAssertEqual(MacPlatformServices.rclonePasswordArguments[5], RcloneConfiguration.service)
        XCTAssertEqual(MacKeychainSecretStore.itemNotFoundStatus, 44)
    }

    // MARK: Nothing to ask

    func testWithNothingMissingAskAllIsOffAndAsksNothing() async throws {
        let fake = Fake()
        fake.notification = .allowed
        let model = model(fake)
        await model.refresh()
        await model.perform(.gameFolders)
        await model.perform(.googleDrive)
        XCTAssertTrue(model.missing.isEmpty)
        XCTAssertFalse(model.canAskAll)
        fake.log = []
        let task = try XCTUnwrap(model.pressAskAll())
        await task.value
        XCTAssertEqual(fake.log, [])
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
        XCTAssertEqual(notice.title, L10n.text("Permissions after the update"))
        XCTAssertEqual(notice.blocks, [
            .paragraph(L10n.text("Your library and settings are kept.")),
            .list([L10n.text("Notifications: macOS may ask for permission again."), L10n.text("Home button: check if Oort NX can use it.")]),
            .paragraph(L10n.text("You’ll see what needs checking. No requests open at this step."))
        ])
        let withDrive = SettingsNotice.identifierMoved(driveConfigured: true) {}
        XCTAssertEqual(withDrive.blocks[1], .list([
            L10n.text("Notifications: macOS may ask for permission again."),
            L10n.text("Home button: check if Oort NX can use it."),
            L10n.text("Google Drive: macOS may ask for keychain access again.")
        ]))
        XCTAssertEqual(notice.actionTitle, "See permissions")
        XCTAssertEqual(notice.cancelTitle, "Later")
        XCTAssertFalse(notice.dismissOnBackdrop, "a click outside is not an answer to E17")
        XCTAssertTrue(notice.primaryFirst)
        XCTAssertEqual(notice.defaultAnswer, .retry, "it opens on the main answer")
        XCTAssertEqual(notice.choices, ["Later", "See permissions"], "a pair: the way out on the left, the action on the right")
        notice.runAnswer(.back)
        XCTAssertEqual(opened, 0, "Later does nothing")
        notice.runAnswer(.retry)
        XCTAssertEqual(opened, 1)
    }
}
