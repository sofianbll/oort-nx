import Foundation
import OortLibrary

/// A long build stops only after a question: before quitting, and before cancelling it. A question whose build ended
/// has nothing left to stop and goes away on its own.
extension PortingModel {
    /// Running, or being prepared with a cloud check or download: quitting would stop it.
    var hasBuildInProgress: Bool { app.isBuilding || app.isCheckingCloudBuild }

    private var buildInProgressName: String {
        let id = app.currentBuildGameID ?? checkingCloudBuild?.id
        return activeBuildRequest?.name ?? app.libraryGames.first { $0.id == id }?.name ?? L10n.text("Build")
    }

    // MARK: - Quit

    func askToQuit() {
        guard !app.cloudQuitRequested else { return }
        quitAsksForBuild = hasBuildInProgress
        app.cloudQuitRequested = true
    }

    /// The quit confirmation: the build first, then what else stops with it.
    func quitDialogCopy(cloudWorking: Bool, movingLibrary: Bool) -> (title: String, message: String) {
        let move = L10n.text("Quitting stops the move between files. Files already moved stay in the new folder.")
        guard hasBuildInProgress else {
            if movingLibrary { return (L10n.text("Moving the cloud library"), move) }
            return (L10n.text("A cloud transfer is in progress"),
                    L10n.text("Quitting stops the transfer. Your files and cloud copies stay intact. The next time you open Arcane, confirm uploads again from the game pages."))
        }
        var message = L10n.format("Quitting stops the build of %@. You will have to start it again. Game files and any installed app stay.",
                                  [buildInProgressName])
        if movingLibrary { message += " " + move }
        else if cloudWorking { message += " " + L10n.text("The cloud transfer also stops.") }
        return (L10n.text("A game is being built"), message)
    }

    // MARK: - Cancel

    /// Continue is preselected. A queued build is removed without a question: nothing of it is lost.
    func askToCancelBuild() {
        guard app.isBuilding, !isCancellingBuild, !isInstallingBuild, app.settingsNotice == nil,
              let id = app.currentBuildGameID else { return }
        let cancel = L10n.text("Cancel build")
        app.showSettingsNotice(
            title: L10n.format("Cancel the build of %@?", [buildInProgressName]),
            message: L10n.text("The next build may start from the beginning. Game files and any installed app stay."),
            actionTitle: cancel, cancelTitle: L10n.text("Continue"), destructive: [cancel]) { [weak self] in
                guard let self, self.app.currentBuildGameID == id else { return }
                self.cancelBuild()
            }
        cancelQuestionID = app.settingsNotice?.id
    }

    /// Called when a build ends, starts installing, or its preparation ends.
    func withdrawStopQuestions() {
        if let question = cancelQuestionID, !app.isBuilding || isInstallingBuild {
            cancelQuestionID = nil
            if app.settingsNotice?.id == question { app.settingsNotice = nil }
        }
        guard quitAsksForBuild, !hasBuildInProgress else { return }
        quitAsksForBuild = false
        // A transfer still running keeps the question, which then speaks of the transfer alone.
        guard app.cloudQuitRequested, !app.cloudLibrary.isWorking, !app.cloudLibrary.isQuitting else { return }
        // Every caller ends a build on the main thread.
        MainActor.assumeIsolated { AppDelegate.cancelGuestQuitConfirmation() }
        app.cloudQuitRequested = false
    }
}
