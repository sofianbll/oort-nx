import XCTest
@testable import OortLibrary

/// 0.6.3, L5: every cloud refusal or failure says its cause and the action that works, as validated (E07, E09, N3,
/// N5, N9), in English and French.
final class CloudLibraryCausesTests: XCTestCase {
    private let english = AppLocale(language: .english, region: "US")
    private let french = AppLocale(language: .french, region: "FR")

    /// E09 (N7): an unknown Drive answer no longer tells the player to check rclone; it offers the log.
    func testAnUnknownDriveAnswerSaysTryAgainThenTheLog() {
        let failure = CloudLibraryFailure.unavailable
        XCTAssertEqual(failure.message(context: english),
                       "Google Drive did not answer as expected. Try again. If it happens again, open the log.")
        XCTAssertEqual(failure.message(context: french),
                       "Google Drive n’a pas répondu comme prévu. Réessaie. Si cela recommence, ouvre le journal.")
        XCTAssertEqual(failure.action, .retry)
        XCTAssertTrue(failure.offersLog)
        XCTAssertFalse(CloudLibraryFailure.offline.offersLog)
    }

    /// E09: a connection rclone made for another service offers to change it instead of a lone Close.
    func testAConnectionThatIsNotDriveOffersToChangeIt() {
        let action = CloudLibraryFailure.requiresDrive.action
        XCTAssertEqual(action, .changeConnection)
        XCTAssertEqual(L10n.text(action.titleKey, context: english), "Change connection")
        XCTAssertEqual(L10n.text(action.titleKey, context: french), "Changer de connexion")
    }

    /// N9: offline reads as two sentences; the French does not change.
    func testOfflineIsTwoSentences() {
        XCTAssertEqual(CloudLibraryFailure.offline.message(context: english), "Offline. Google Drive is unreachable.")
        XCTAssertEqual(CloudLibraryFailure.offline.message(context: french), "Hors ligne : Google Drive est injoignable.")
    }

    /// E07 (N9): the game's page gives the cause and, offline, when to refresh.
    func testTheGamePageSaysTheCauseAndWhenToRefresh() {
        XCTAssertEqual(CloudLibraryFailure.offline.pageLine(context: english),
                       "Offline. Google Drive is unreachable · Refresh once you are back online")
        XCTAssertEqual(CloudLibraryFailure.offline.pageLine(context: french),
                       "Hors ligne : Google Drive est injoignable · Actualise une fois de nouveau en ligne")
        XCTAssertEqual(CloudLibraryFailure.authentication.pageLine(context: english),
                       "Google Drive sign-in expired or was revoked")
    }

    /// N9: an expired connection says so in Settings, instead of "Connection status unavailable".
    func testAnExpiredConnectionSaysSoInSettings() {
        XCTAssertEqual(L10n.text(CloudLibraryFailure.authentication.connectionStatusKey, context: english),
                       "Google Drive sign-in expired or was revoked.")
        XCTAssertEqual(L10n.text(CloudLibraryFailure.authentication.connectionStatusKey, context: french),
                       "La connexion à Google Drive a expiré ou a été révoquée.")
        XCTAssertEqual(CloudLibraryFailure.offline.connectionStatusKey, "Offline")
        XCTAssertEqual(CloudLibraryFailure.quotaFull.connectionStatusKey, "Connection status unavailable")
    }

    /// Drive answered, only in part: the row under the account says what is missing, the connection itself works.
    func testAnIncompleteCheckIsNotABrokenConnection() {
        XCTAssertEqual(L10n.text(CloudLibraryFailure.incomplete.connectionStatusKey, context: english), "Connection OK")
        XCTAssertEqual(L10n.text(CloudLibraryFailure.incomplete.connectionStatusKey, context: french), "Connexion réussie")
        XCTAssertEqual(CloudLibraryFailure.unavailable.connectionStatusKey, "Connection status unavailable")
    }

    /// N5: under Download, the page names what to wait for.
    func testABlockedDownloadNamesWhatToWaitFor() {
        let expected: [(CloudChangeWait, String, String)] = [
            (.gameRunning, "Close the game to download", "Ferme le jeu pour télécharger"),
            (.savesInUse, "Saves in use. Try again in a moment", "Sauvegardes en cours d’utilisation. Réessaie dans un instant"),
            (.libraryRefresh, "Wait for the library refresh", "Attends la fin de l’actualisation de la bibliothèque"),
            (.appUpdate, "Wait for the app update", "Attends la fin de la mise à jour de l’app"),
            (.buildOfTheseFiles, "Wait for the build of these files", "Attends la fin de la compilation de ces fichiers"),
            (.gameIcon, "Preparing the game icon…", "Préparation de l’icône du jeu…"),
            (.storageCleanup, "Wait for the storage cleanup", "Attends la fin du nettoyage du stockage"),
        ]
        for (wait, en, fr) in expected {
            XCTAssertEqual(L10n.text(wait.downloadKey, context: english), en)
            XCTAssertEqual(L10n.text(wait.downloadKey, context: french), fr)
        }
    }

    /// N3: the cloud library's settings say what to wait for while they cannot change.
    func testCloudSettingsSayWhatToWaitFor() {
        XCTAssertEqual(CloudSettingsWait.build("Solar Garden").message(context: english),
                       "Wait for the build of Solar Garden to finish to change the cloud library.")
        XCTAssertEqual(CloudSettingsWait.build("Solar Garden").message(context: french),
                       "Attends la fin de la compilation de Solar Garden pour modifier la bibliothèque cloud.")
        XCTAssertEqual(CloudSettingsWait.appUpdate.message(context: french),
                       "Attends la fin de la mise à jour de l’app pour modifier la bibliothèque cloud.")
        XCTAssertEqual(CloudSettingsWait.cloudTransfers.message(context: french),
                       "Attends la fin des transferts cloud pour modifier la bibliothèque cloud.")
        XCTAssertEqual(CloudSettingsWait.cloudTransfers.message(context: english),
                       "Wait for the cloud transfers to finish to change the cloud library.")
    }

    func testCloudNoticeSeparatesTheCauseFromTheNextStep() {
        let failure = CloudLibraryFailure.unavailable
        XCTAssertEqual(L10n.text(failure.noticeTitleKey, context: french), "Réponse inattendue de Drive")
        XCTAssertEqual(failure.noticeBody(context: french), ["Réessaie. Si cela recommence, ouvre le journal."])
        XCTAssertTrue(failure.offersLog)
        XCTAssertEqual(failure.action, .retry)
    }

    func testDiskFailureUsesTheVerifiedDestinationName() {
        let failure = CloudLibraryFailure.volumeFull("Fixture Archive")
        XCTAssertEqual(failure.transferDetail(context: french), "Le disque de destination « Fixture Archive » est plein.")
        XCTAssertEqual(failure.action, .freeMacStorage)
    }
}
