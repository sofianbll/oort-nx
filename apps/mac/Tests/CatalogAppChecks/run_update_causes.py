#!/usr/bin/env python3
"""The app update says what happened in the player's language: an installed version that did not reopen, a macOS too old
for the release, GitHub out of reach, the requirement lines, and work left by Oort NX 0.3.0 or earlier (0.6.3, L9).

The real update coordinator and its dialog in the shared probe home, whose sandbox has no network: GitHub cannot be
reached, as offline. No window, no sound, no download. Needs a debug build of the app (`scripts/check swift`).
"""
from audit_probe_host import run_host
from screen_host import package_name
from run_protected_builds import FIXTURE

HOST = r'''
import AppKit
import SwiftUI
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

var failures = 0
func require(_ condition: Bool, _ message: String) {
    if !condition { print("FAIL: " + message); failures += 1 }
}

func release(_ body: String) -> AppUpdate.Release? {
    let asset: [String: Any] = ["name": "Oort-NX-0.6.3.zip", "size": 16, "digest": "sha256:" + String(repeating: "0", count: 64),
                                "browser_download_url": "https://github.com/Bium23/NxLibrary/releases/download/v0.6.3/Oort-NX-0.6.3.zip"]
    return AppUpdate.parseRelease(try! JSONSerialization.data(withJSONObject: ["tag_name": "v0.6.3", "body": body, "assets": [asset]]))
}

/// The last line the dialog's notes scroll to, once drawn in a window that is never shown.
@MainActor func scrollEnd(_ updater: AppUpdater) -> Int {
    updater.notesScrollEnd = -1 // A sentinel: zero must come from layout, not the initial value.
    let host = NSHostingView(rootView: AppUpdateDialog(updater: updater, requirementNotes: [], blockedReason: nil)
        .frame(width: 1440, height: 900).seleneCanvasRoot().environment(\.nxAppLocale, L10n.context))
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1440, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
    window.contentView = host
    for _ in 0..<40 {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        host.layoutSubtreeIfNeeded()
    }
    defer { window.contentView = nil }
    return updater.notesScrollEnd
}

@main struct UpdateCausesProbe {
    @MainActor static func main() async throws {
        suppressProbeNotifications()
        assertFixtureHome()
        for locale in [AppLocale(language: .english, region: "US"), AppLocale(language: .french, region: "FR")] {
            L10n.setContext(locale)
            func P(_ en: String, _ fr: String) -> String { locale.language == .french ? fr : en }

            // E15 · U2: GitHub out of reach, in the player's language.
            let updater = AppUpdater()
            updater.checkNow(presenting: false)
            var turns = 0
            while turns < 700 {
                if case .failed = updater.state { break }
                try? await Task.sleep(nanoseconds: 50_000_000); turns += 1
            }
            let offline = AppUpdateDialog(updater: updater, requirementNotes: [], blockedReason: nil)
            require(offline.title == P("Update unavailable", "Mise à jour indisponible"), "E15 title: \(offline.title)")
            require(offline.message == P("GitHub did not answer. Check your connection, then try again.",
                                         "GitHub ne répond pas. Vérifie ta connexion, puis réessaie."), "E15 message: \(offline.message)")
            require(offline.primaryTitle == P("Retry", "Réessayer") && L10n.text(offline.cancelTitle) == P("Close", "Fermer"),
                    "E15 buttons: \(offline.primaryTitle) / \(offline.cancelTitle)")

            // E14 · U1: installed, not reopened: Quit, or Later. No check offers the same version again. The dialog keeps
            // the release notes (the maintainer's choice, 10 December 2026).
            updater.offer = AppUpdate.parseRelease(Data(#"""
            {"tag_name":"v0.6.3","body":"Synthetic note.","assets":[{"name":"Oort-NX-0.6.3.zip","size":16,
              "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v0.6.3/Oort-NX-0.6.3.zip",
              "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
            """#.utf8))
            require(updater.dialogRelease?.notes == "Synthetic note.", "E14: the dialog of a loaded release shows its notes")
            updater.oortProbeState(.installed(version: "0.6.3"))
            require(updater.dialogRelease?.notes == "Synthetic note.", "E14: an installed update keeps its release notes")
            require(scrollEnd(updater) == 0, "E14: one note shows whole")
            func items(_ text: String) -> String { (1...20).map { "- \(text) \($0)." }.joined(separator: "\n") }
            updater.offer = release("## En français\n\n### Correctifs\n\n\(items("Note"))\n\n## In English\n\n### Fixed\n\n\(items("Item"))")
            require(updater.dialogNotes.contains(P("Item 20.", "Note 20.")) && !updater.dialogNotes.contains(P("Note", "Item")),
                    "E14: the notes are in the player's language: \(updater.dialogNotes)")
            let end = scrollEnd(updater)
            require(end > 9 && end < 19, "E14: long notes scroll to their last line and stop there: \(end)")
            func summary(_ heading: String, _ fixed: String) -> String {
                "#### \(heading)\n\n- A setting for TV resolution.\n- Older versions need a manual download.\n\n"
                + "#### \(fixed)\n\n- Drive errors have a next step.\n- Play unlocks after an interrupted launch.\n- Dialogs keep controller focus."
            }
            updater.offer = release("## En français\n\n### En bref\n\n\(summary("Nouveau", "Corrigé"))\n\n### Correctifs\n\n\(items("Note"))\n\n"
                + "## In English\n\n### In short\n\n\(summary("New", "Fixed"))\n\n### Fixed\n\n\(items("Item"))")
            let summaryLines = ReleaseNotesLayout.lines(updater.dialogNotes)
            require(summaryLines.filter { $0.kind == .item }.count == 5 && summaryLines.last?.text == "Dialogs keep controller focus.",
                    "E14: the two-group summary is all the dialog shows: \(updater.dialogNotes)")
            require(scrollEnd(updater) == 0, "E14: all five summary items fit without scrolling")
            updater.offer = nil
            let installed = AppUpdateDialog(updater: updater, requirementNotes: [], blockedReason: nil)
            require(installed.title == P("Update installed", "Mise à jour installée"), "E14 title: \(installed.title)")
            require(installed.message == P("Oort NX 0.6.3 is installed.\nQuit and open Oort NX again to finish.",
                                           "Oort NX 0.6.3 est installé.\nQuitte et rouvre Oort NX pour terminer."), "E14 message: \(installed.message)")
            require(installed.primaryTitle == P("Quit Oort NX", "Quitter Oort NX") && updater.dialogHasSecondaryButton
                    && L10n.text(installed.cancelTitle) == P("Later", "Plus tard"),
                    "E14 buttons: \(installed.primaryTitle) / \(installed.cancelTitle)")
            updater.checkNow(presenting: false)
            require(updater.state == .installed(version: "0.6.3"), "E14: a check never offers the installed version again")

            // E14 · U1: a macOS too old for the release: both versions, OK alone, no release notes. (That nothing is
            // downloaded is checked by run_update_wait.py.)
            updater.oortProbeState(.needsNewerMacOS(version: "0.6.3", minimum: "27", running: "26.1"))
            let tooOld = AppUpdateDialog(updater: updater, requirementNotes: [], blockedReason: nil)
            require(tooOld.title == P("Oort NX 0.6.3 needs a newer macOS", "Oort NX 0.6.3 demande un macOS plus récent"),
                    "E14 macOS title: \(tooOld.title)")
            require(tooOld.message == P("This Mac has macOS 26.1. Oort NX 0.6.3 needs macOS 27 or later. Nothing was downloaded, and your current version keeps working.",
                                        "Ce Mac a macOS 26.1. Oort NX 0.6.3 demande macOS 27 ou plus récent. Rien n’a été téléchargé, et ta version actuelle continue de fonctionner."),
                    "E14 macOS message: \(tooOld.message)")
            require(tooOld.primaryTitle == "OK" && !updater.dialogHasSecondaryButton && !tooOld.showsNotes,
                    "E14 macOS buttons: \(tooOld.primaryTitle)")

            // E15: the two requirement lines of the update dialog.
            let notes = AppUpdate.requirementNotes(.init(minimumXcode: "27.2", engineCommit: "2716f78abcdef"),
                                                   installedXcode: "27.1", currentEngine: "0000000")
            require(notes == [P("New portings need Xcode 27.2; this Mac has 27.1. Update Xcode from the App Store first. Your games keep playing.",
                                "Les nouvelles créations d’apps Mac nécessitent Xcode 27.2 ; ce Mac a 27.1. Mets d’abord Xcode à jour depuis l’App Store. Tes jeux restent jouables."),
                              P("It comes with nxnative 2716f78: after the restart, Setup downloads it in one step.",
                                "Elle arrive avec nxnative 2716f78 : après le redémarrage, la configuration le télécharge en une étape.")],
                    "E15 requirement notes: \(notes)")

            // E16 · U3: the version and the folder of the interrupted work.
            let previous = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support/NXLibrary")
            let removal = DevelopmentStartup.libraryMoveNotice(removal: true, pendingBuild: false, previousFolder: previous)
            require(removal == P("A removal started by Oort NX 0.3.0 or earlier was interrupted. To undo it, open that version again. Its data is in ~/Library/Application Support/NXLibrary.",
                                 "Une suppression commencée par Oort NX 0.3.0 ou plus ancien a été interrompue. Pour l’annuler, rouvre cette version. Ses données sont dans ~/Library/Application Support/NXLibrary."),
                    "E16 removal: \(removal ?? "nil")")
            let build = DevelopmentStartup.libraryMoveNotice(removal: false, pendingBuild: true, previousFolder: previous)
            require(build == P("A game installation started by Oort NX 0.3.0 or earlier was not finished. To finish it, open that version again. Its data is in ~/Library/Application Support/NXLibrary.",
                               "Une installation de jeu commencée par Oort NX 0.3.0 ou plus ancien n’est pas terminée. Pour la terminer, rouvre cette version. Ses données sont dans ~/Library/Application Support/NXLibrary."),
                    "E16 installation: \(build ?? "nil")")
            require(DevelopmentStartup.libraryMoveNotice(removal: false, pendingBuild: false, previousFolder: previous) == nil,
                    "E16: nothing left, no notice")
            // The notice waits for the shell, so a later startup notice never replaces it.
            let (vm, _, _) = try makeModel()
            vm.queueLibraryMoveNotice(removal!, previousFolder: previous)
            require(vm.settingsNotice == nil && vm.pendingNotice != nil, "E16: the notice waits for the shell")
            vm.pendingNotice?()
            let notice = vm.settingsNotice
            require(notice?.title == "Oort NX" && notice?.message == removal
                    && notice.map { $0.answers.map { L10n.text($0.title) } } == [P("Back", "Retour"), P("Show in Finder", "Afficher dans le Finder")]
                    && notice.map { L10n.text($0.answers[$0.initialFocus].title) } == P("Show in Finder", "Afficher dans le Finder"),
                    "E16 notice: \(notice?.title ?? "none") \(notice?.answers.map(\.title) ?? [])")
        }
        if failures > 0 { exit(1) }
        print("Update causes: every update state says what happened and what to do, in the player's language: PASS")
    }
}
'''

run_host(HOST + FIXTURE, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
