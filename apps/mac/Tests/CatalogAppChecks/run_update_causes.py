#!/usr/bin/env python3
"""The app update says what happened in the player's language: an installed version that did not reopen, a macOS too old
for the release, GitHub out of reach, the requirement lines, and work left by Oort NX 0.3.0 or earlier (0.6.3, L9).

The real update coordinator and its dialog in the shared probe home, whose sandbox has no network: GitHub cannot be
reached, as offline. No window, no sound, no download. Needs a debug build of the app (`scripts/check swift`).
"""
from pathlib import Path
import sys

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

/// Draw the production dialogue in a fixture that is never ordered on screen.
@MainActor func render(_ updater: AppUpdater, _ name: String, size: CGSize = CGSize(width: 1440, height: 900),
                       zoom: CGFloat = 1, pale: Bool = false, traverse: Bool = false) throws -> Int {
    let colour: Color = pale ? Color.white : Color(red: 0.08, green: 0.13, blue: 0.19)
    let view = ZStack {
        colour.ignoresSafeArea()
        SeleneOverlay(style: .dialog) {
            AppUpdateDialog(updater: updater, blockedReason: updater.blockedReason(), currentEngine: "a1b2c3d")
        }
    }
    let host = NSHostingView(rootView: view.seleneCanvasRoot(zoom: zoom)
        .environment(\.nxAppLocale, L10n.context).environment(\.seleneButtonNames, .nintendo)
        .environment(\.seleneReduceMotion, true))
    host.frame.size = size
    let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.contentView = host
    defer { window.contentView = nil }
    window.layoutIfNeeded()
    func settle() {
        for _ in 0..<18 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            host.layoutSubtreeIfNeeded()
        }
    }
    func capture(_ name: String) throws {
        precondition(!window.isVisible)
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        host.cacheDisplay(in: host.bounds, to: image)
        let output = AppData.profile.home.appendingPathComponent("captures")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try image.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent(name + ".png"))
    }
    settle()
    try capture(name)
    let end = updater.notesScrollEnd
    if traverse {
        let focus = updater.offerFocus
        updater.scrollOfferNotes(by: 3)
        require(updater.notesScroll == min(3, end) && updater.offerFocus == focus,
                "notes: le bas défile sans quitter le bouton")
        for _ in 0...end { updater.scrollOfferNotes(by: 3) }
        settle()
        require(end > 0 && updater.notesScroll == end,
                "notes: le bas atteint la fin et ne la dépasse pas (\(updater.notesScroll)/\(end))")
        try capture(name + "-end")
        updater.scrollOfferNotes(by: -3)
        require(updater.notesScroll == max(0, end - 3) && updater.offerFocus == focus,
                "notes: le haut remonte sans quitter le bouton")
        updater.notesScroll = 0
    }
    return end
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
                if updater.state != .checking { break }
                try? await Task.sleep(nanoseconds: 50_000_000); turns += 1
            }
            require(updater.state == .offline || updater.state == .failed(L10n.text("GitHub did not answer. Check your connection, then try again.")),
                    "le réseau interdit ne fournit aucune offre")
            updater.oortProbeState(.failed(L10n.text("GitHub did not answer. Check your connection, then try again.")))
            let failed = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(failed.title == P("Update unavailable", "Mise à jour indisponible"), "GitHub inaccessible: \(failed.title)")
            let prefix = locale.language.rawValue
            _ = try render(updater, "\(prefix)-github")
            updater.oortProbeState(.offline, runningVersion: "0.6.3")
            let offline = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(offline.title == P("You’re offline", "Tu es hors ligne") && offline.notes == nil,
                    "hors ligne: titre distinct, sans notes")
            require(offline.decisionStatus == P("You can keep using Oort NX 0.6.3.", "Oort NX 0.6.3 reste utilisable."),
                    "hors ligne: indique ce qui reste utilisable")
            require(offline.primaryTitle == P("Retry", "Réessayer") && L10n.text(offline.cancelTitle) == P("Close", "Fermer"),
                    "hors ligne: Retry et Close")
            _ = try render(updater, "\(prefix)-offline")

            let offer = release("")!
            let empty = AppUpdate.Release(tag: "v0.6.4", version: "0.6.4", notes: "", zipURL: offer.zipURL,
                                          digest: offer.digest, archiveBytes: offer.archiveBytes)
            updater.oortProbeState(.available(empty), runningVersion: "0.6.3")
            updater.offerFocus = .cancel
            let offered = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(offered.title == P("Update available", "Mise à jour disponible"), "offre: \(offered.title)")
            require(offered.message == P("0.6.3 installed → 0.6.4 available", "0.6.3 installée → 0.6.4 disponible"),
                    "offre: version installée → version proposée: \(offered.message)")
            require(offered.notes?.details == "" && updater.dialogConfirmEnabled,
                    "sans notes: mise à jour disponible et pas de contenu inventé")
            _ = try render(updater, "\(prefix)-empty")
            updater.oortProbeState(.readyToInstall(empty), runningVersion: "0.6.3")
            updater.offerFocus = .confirm
            let ready = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(ready.message.contains(P("Downloaded and verified", "Téléchargée et vérifiée")),
                    "prête: le téléchargement et la vérification sont terminés")
            _ = try render(updater, "\(prefix)-ready")
            updater.oortProbeState(.downloading(0.42), runningVersion: "0.6.3")
            _ = try render(updater, "\(prefix)-downloading")
            updater.oortProbeState(.outOfSpace, runningVersion: "0.6.3")
            _ = try render(updater, "\(prefix)-space")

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
            require(try render(updater, "\(prefix)-installed") == 0, "E14: one note shows whole")
            func items(_ text: String) -> String { (1...20).map { "- \(text) \($0)." }.joined(separator: "\n") }
            let fr = "## En français\n### En bref\n- Retrouve plus vite tes jeux avec les filtres.\n### Correctifs\n\(items("Note"))"
            let en = "## In English\n### In short\n- Find your games faster with filters.\n### Fixed\n\(items("Item"))"
            let long = AppUpdate.Release(tag: empty.tag, version: empty.version, notes: fr + "\n" + en, zipURL: empty.zipURL,
                                        digest: empty.digest, archiveBytes: empty.archiveBytes,
                                        requirements: .init(engineCommit: "b2c3d4e"))
            updater.offer = long
            updater.oortProbeState(.available(long), runningVersion: "0.6.3")
            updater.blockedReason = { .cloud }
            updater.offerFocus = .confirm
            let waiting = AppUpdateDialog(updater: updater, blockedReason: .cloud)
            require(!updater.dialogConfirmEnabled && waiting.decisionStatus == P("Wait for it to finish before updating.",
                                                                                 "Attends sa fin avant de mettre à jour."),
                    "cloud: indique pourquoi l’installation attend")
            require(updater.moveOfferFocus(left: false) && updater.offerFocus == .cancel,
                    "cloud: la manette ne donne pas le focus à l’action bloquée")
            updater.confirmDialog()
            require(updater.state == .available(long), "cloud: aucun téléchargement ne part")
            _ = try render(updater, "\(prefix)-cloud")
            updater.blockedReason = { nil }
            require(updater.dialogConfirmEnabled && updater.state == .available(long), "cloud terminé: aucun départ automatique")
            let offeredNotes = AppUpdateDialog(updater: updater, blockedReason: nil).notes
            require(offeredNotes?.highlight == P("Find your games faster with filters.", "Retrouve plus vite tes jeux avec les filtres.")
                    && offeredNotes?.details.hasSuffix(P("Item 20.", "Note 20.")) == true,
                    "notes longues: le résumé précède les détails de la bonne langue")
            require(updater.moveOfferFocus(left: false) && updater.offerFocus == .confirm, "droite sélectionne la mise à jour")
            require(updater.moveOfferFocus(left: true) && updater.offerFocus == .cancel, "gauche sélectionne Plus tard")
            _ = try render(updater, "\(prefix)-long", traverse: true)
            _ = try render(updater, "\(prefix)-long-compact", size: CGSize(width: 940, height: 660), zoom: 1.25, pale: true)
            let short = release("## En français\n### En bref\n- Retrouve tes filtres.\n### Nouveau\n- Le filtre reste.\n"
                                + "## In English\n### In short\n- Find your filters.\n### New\n- The filter stays.")!
            updater.offer = short
            updater.oortProbeState(.available(short), runningVersion: "0.6.2")
            require(try render(updater, "\(prefix)-short") == 0, "notes courtes: sans aide de défilement")
            updater.offer = long
            updater.oortProbeState(.installed(version: "0.6.4"), runningVersion: "0.6.3")
            updater.offerFocus = .confirm
            require(AppUpdateDialog(updater: updater, blockedReason: nil).notes == offeredNotes,
                    "même langue et même contenu dans l’offre et après installation")
            _ = try render(updater, "\(prefix)-installed-long")
            updater.offer = nil
            let installed = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(installed.title == P("Update installed", "Mise à jour installée"), "E14 title: \(installed.title)")
            require(installed.message == P("Quit and reopen Oort NX to finish.",
                                            "Quitte Oort NX, puis rouvre-le pour terminer."), "E14 message: \(installed.message)")
            require(installed.primaryTitle == P("Quit Oort NX", "Quitter Oort NX") && updater.dialogHasSecondaryButton
                    && L10n.text(installed.cancelTitle) == P("Later", "Plus tard"),
                    "E14 buttons: \(installed.primaryTitle) / \(installed.cancelTitle)")
            updater.checkNow(presenting: false)
            require(updater.state == .installed(version: "0.6.4"), "E14: a check never offers the installed version again")

            // E14 · U1: a macOS too old for the release: both versions, OK alone, no release notes. (That nothing is
            // downloaded is checked by run_update_wait.py.)
            updater.oortProbeState(.needsNewerMacOS(version: "0.6.3", minimum: "27", running: "26.1"))
            let tooOld = AppUpdateDialog(updater: updater, blockedReason: nil)
            require(tooOld.title == P("Oort NX 0.6.3 needs a newer macOS", "Oort NX 0.6.3 demande un macOS plus récent"),
                    "E14 macOS title: \(tooOld.title)")
            require(tooOld.message == P("This Mac has macOS 26.1. Oort NX 0.6.3 needs macOS 27 or later. Nothing was downloaded, and your current version keeps working.",
                                        "Ce Mac a macOS 26.1. Oort NX 0.6.3 demande macOS 27 ou plus récent. Rien n’a été téléchargé, et ta version actuelle continue de fonctionner."),
                    "E14 macOS message: \(tooOld.message)")
            require(tooOld.primaryTitle == "OK" && !updater.dialogHasSecondaryButton && !tooOld.showsNotes,
                     "E14 macOS buttons: \(tooOld.primaryTitle)")
            _ = try render(updater, "\(prefix)-macos")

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
        L10n.setContext(AppLocale(language: .german, region: "DE"))
        let german = AppUpdater()
        let notes = "## In English\n### In short\n- Find your games faster with filters.\n### Fixed\n"
            + (1...20).map { "- Filter choice persists after restart (\($0))." }.joined(separator: "\n")
        let germanOffer = AppUpdate.Release(tag: "v0.6.4", version: "0.6.4", notes: notes,
            zipURL: URL(fileURLWithPath: "/synthetic"), digest: nil, archiveBytes: 16,
            requirements: .init(engineCommit: "b2c3d4e"))
        german.oortProbeState(.available(germanOffer), runningVersion: "0.6.3")
        german.offerFocus = .cancel
        german.blockedReason = { .cloud }
        require(AppUpdateDialog(updater: german, blockedReason: .cloud).notes?.englishFallback == true,
                "repli anglais signalé dans une interface allemande")
        _ = try render(german, "de-cloud-compact", size: CGSize(width: 940, height: 660), zoom: 1.25, pale: true)
        _ = try render(german, "de-cloud-80", zoom: 0.8)
        if failures > 0 { exit(1) }
        print("Update causes: every update state says what happened and what to do, in the player's language: PASS")
    }
}
'''

output = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else None
run_host(HOST + FIXTURE, save_model=True, capture=output,
         environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
