#!/usr/bin/env python3
"""Render the real Details header in French, with only in-memory cloud replies, on the shared Debug app.
The app-missing states also render Spotlight's and Collection's headers: a missing app with its game files here offers
Build, a failed rebuild shows its failure, and with nothing to build from the button attaches the sources."""
import re
import sys
import tempfile
from pathlib import Path

from audit_probe_host import run_host
from probe_visible import source, text_render
from screen_host import ICON, header, package_name, render

FIXTURES = r'''
extension CloudLibraryModel {
    func installNextStepFixture() -> CloudGameArchive {
        let fixture = RcloneStorageBackend(remote: "fixture", root: "Games") { _, _, _ in
            preconditionFailure("The Details probe must not read cloud storage")
        }
        let archive = CloudGameArchive(backend: fixture)
        oortProbeInstallArchives(archive, sources: CloudGameSources(backend: fixture, root: "Games/GameFiles"))
        return archive
    }
}

extension CloudArtifactStatus {
    static func nextStepFixture(_ state: State) -> Self {
        .init(state: state, hasLocalCopy: false, bytes: 100, uploadedAt: .now, skippedRoots: [], remoteFolder: nil)
    }
}
'''

SCENARIOS = r'''
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        let vm = AppViewModel(settingsStore: settings, catalog: .init(), repository: .init(store: .init(directory: data)))
        let cloud = vm.cloudLibrary
        // What the copied app's patches used to impose: a fresh profile, guided setup, no cloud library.
        precondition(vm.firstRunSetup.page.isGuided)
        precondition(cloud.preference.remote == nil && !cloud.preference.enabled)
        let fixtureArchive = cloud.installNextStepFixture()
        let fr = AppLocale(language: .french, region: "FR")
        let game = PortedGame(name: "Observatoire lunaire", url: data.appendingPathComponent("Fixture.app"),
                              platform: .macApp, sizeBytes: 0, modificationDate: .now, titleId: "0100000000001000")
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let source = data.appendingPathComponent("Fixture.nsp")
        try Data([0]).write(to: source)
        let en = AppLocale(language: .english, region: "US")
        let de = AppLocale(language: .german, region: "DE")
        // One state at a time: the game files just came from the cloud, and the game builds, waits its turn or is still to
        // build. Then a build stopped by a mod, with no app and with an earlier one that plays.
        // The states ending in -playable have an earlier app; -de is the longest button, in German.
        let truthScenarios = ["porting-after-download", "queued-after-download", "to-build-after-download",
                              "queued-playable-after-download", "porting-cloud-failed", "queued-failed",
                              "failed-mod", "failed-mod-playable", "failed-mod-playable-de", "failed-mod-unsure-playable",
                              "failed-two-mods", "failed-keys-playable"]
        let modLine = #"{"ev": "say", "msg": "[RED] --mods: none of 00000000-ea3594bce1967ef25c69181d-Lune sans musique's code patches fit this version of the game (0123.ips): it is made for another version"}"#
        // The engine's name for a longer folder, cut at 24 characters: which mod it is stays unsure here.
        let cutLine = modLine.replacingOccurrences(of: "Lune sans musique", with: "Lune sans musique dans t")
        let twoModsLine = #"{"ev": "say", "msg": "---- last lines of rewrite_main.log ----\n[RED] mod code patches /T/code-mods/00000000-ea3594bce1967ef25c69181d-Lune sans musique/exefs/a.ips and /T/code-mods/00000001-0123456789abcdef01234567-Lune rapide/exefs/b.ips both patch main at 0x10: two mods (or two versions of one) that cannot go together"}"#
        let scenarios = ["online-app", "offline-local", "offline-app", "offline-cache", "reference-files",
                         "local-files", "engine-blocked", "cache-only", "unchecked",
                         "running", "verifying", "waiting", "queued", "refreshing", "blocked",
                         "app-missing-files", "app-missing-cloud", "app-missing-nothing", "app-missing-failed",
                         "failed-keys", "failed-refused"] + truthScenarios
        SpotlightGameInfoView.oortProbeAtRest = true
        CollectionInfoView.oortProbeAtRest = true
        for state in scenarios {
            var displayed = game
            let player = state.hasSuffix("-de") ? de : fr
            cloud.states[game.id] = .init()
            cloud.localSourceIDs.removeAll()
            cloud.catalogChecked = state != "unchecked"
            cloud.remember { $0.referenceFiles.removeAll() }
            switch state {
            case "offline-local": displayed.status = .builtSourcesMissing
            case "local-files", "engine-blocked", "app-missing-files", "app-missing-failed", "failed-keys", "failed-refused",
                 _ where truthScenarios.contains(state):
                displayed.sources = [.init(url: source, name: source.lastPathComponent, sizeBytes: 1, type: .base)]
                cloud.localSourceIDs.insert(game.id)
            default: break
            }
            // An app removed from disk: its library entry stays, with or without the game files to build it again.
            if state.hasPrefix("app-missing-") { displayed.status = .appMissing }
            if state == "app-missing-failed" { displayed.portingFailure = .failed }
            // A failure that names its cause and fixes it from the page: wrong keys, and a build the Mac refused in the queue.
            if state == "failed-keys" {
                displayed.portingFailure = .failed
                displayed.portingFailureReason = PortingFailureReason(kind: .keysWrong, detail: "Fixture.nsp")
            }
            if state == "failed-refused" {
                L10n.setContext(fr)
                displayed.portingFailure = .failed
                displayed.portingFailureReason = .refused(NXLibraryError.environmentBlocked(
                    L10n.format("Not enough free space at %@: %@ available, %@ needed.%@", ["/Volumes/Jeux", "3 Go", "40 Go", ""]),
                    cause: .space).refusal)
            }
            if state.hasPrefix("failed-mod") || state == "failed-two-mods" || state == "queued-failed" {
                displayed.portingFailure = .failed
                let line = state == "failed-two-mods" ? twoModsLine : state.contains("unsure") ? cutLine : modLine
                displayed.portingFailureReason = PortingFailureClassifier.classify(log: line, keysPath: "", sourcePaths: [])
            }
            if state == "failed-keys-playable" {
                displayed.portingFailure = .failed
                displayed.portingFailureReason = PortingFailureReason(kind: .keysWrong, detail: "Fixture.nsp")
            }
            if state.contains("playable") { displayed.status = .built }
            vm.isBuilding = state.hasPrefix("porting-")
            vm.currentBuildGameID = vm.isBuilding ? game.id : nil
            vm.buildQueue = state.hasPrefix("queued-") ? [game.id] : []
            cloud.checkFailure = state.hasPrefix("offline-") ? .offline : nil
            cloud.update(game.id) {
                if state == "reference-files" {
                    displayed.cloudSourcesReferenceFolder = "fixture-reference"
                } else if ["offline-cache", "cache-only", "unchecked"].contains(state) {
                    $0.availability[.cache] = .nextStepFixture(.cloudOnly)
                } else if truthScenarios.contains(state) {
                    if state.hasSuffix("-after-download") { $0.completedItem = .sources }
                    if state == "porting-cloud-failed" { $0.issue = (.app, "Ancien envoi interrompu", true) }
                } else if !["offline-local", "local-files", "engine-blocked", "app-missing-files",
                            "app-missing-nothing", "app-missing-failed", "failed-keys", "failed-refused"].contains(state) {
                    $0.availability[.app] = .nextStepFixture(.cloudOnly)
                }
                $0.refreshing = state == "refreshing"
                if ["running", "verifying", "waiting", "queued"].contains(state) {
                    $0.action = .restore(.app)
                    $0.queued = state == "queued"
                    $0.progress = switch state {
                    case "running": .init(.downloading, kind: .app,
                        transfer: .init(bytesTransferred: 42_000_000, totalBytes: 100_000_000))
                    case "verifying": .init(.verifying, kind: .app, downloadComplete: true)
                    case "waiting": .init(.readyToInstall, kind: .app, downloadComplete: true)
                    default: nil
                    }
                }
            }
            if state == "reference-files" { cloud.remember { $0.referenceFiles.insert(game.id) } }
            L10n.setContext(player)
            let presentation = GameDetailPresentation(game: displayed, metadata: nil, totalPlaytime: 0, lastPlayed: nil)
            L10n.setContext(state.hasPrefix("failed-") ? player : en) // The view uses its own locale, not the previous global render's; a failure's cause is read at render time.
            for (width, height) in [(1120, 535), (700, 335)] {
                let scale = CGFloat(width) / 1120
                let screen = DetailsTopBlock(game: displayed, logo: nil,
                    presentation: presentation, isRunning: false, focusedPill: 0,
                    primaryEnabled: presentation.canPlay || (presentation.canRebuild && state != "engine-blocked"),
                    expanded: .constant(false),
                    onPrimary: {}, onSecondary: {}, onFavorite: {}, onHoverPill: { _ in },
                    pillSet: vm.portingPills(displayed).detailsPresentation(cloudOnly: cloud.downloadItem(for: displayed) != nil),
                    cloud: cloud, showsCloudPill: true, downloadEnabled: state != "blocked")
                    .environment(\.nxAppLocale, player)
                    .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: 1920 * scale, height: 1080 * scale)))
                try render("\(state)-\(width)", output, screen, size: .init(width: width, height: height))
            }
            if state.hasPrefix("app-missing-") || state.hasPrefix("failed-") || truthScenarios.contains(state) {
                L10n.setContext(player) // Spotlight reads the global locale, like the app after a language change.
                let spotlight = SpotlightGameInfoView(game: displayed, logo: nil,
                    presentation: .init(game: displayed, metadata: nil, totalPlaytime: 0, lastPlayed: nil),
                    isRunning: false, focusedPill: 0, onPill: { _ in }, onHoverPill: { _ in },
                    pillSet: vm.portingPills(displayed), cloud: cloud, showsCloudPill: true, downloadEnabled: true,
                    canCheckCloudSources: vm.canCheckCloudSources(for: displayed))
                try render("spotlight-\(state)-1120", output, spotlight.environment(\.nxAppLocale, player),
                           size: .init(width: 1120, height: 460))
                let collection = CollectionInfoView(game: displayed, logo: nil,
                    cloudOnly: cloud.downloadItem(for: displayed) != nil,
                    queued: vm.buildQueue.contains(displayed.id),
                    presentation: .init(game: displayed, metadata: nil, totalPlaytime: 0, lastPlayed: nil))
                try render("collection-\(state)-1120", output, collection.environment(\.nxAppLocale, player),
                           size: .init(width: 1120, height: 360))
                L10n.setContext(en)
            }
        }
        // A refused build, before (rebuilt from the old catalog text) and after: the cause in the title, the button that fixes it.
        L10n.setContext(fr)
        func noticeView(_ notice: SettingsNotice) -> some View {
            SeleneOverlay(style: .dialog, onOutside: {}) {
                SeleneChoiceDialog(title: notice.title, message: notice.message, answers: notice.answers,
                                   focus: .constant(notice.defaultAnswer), details: notice.choiceDetails, notes: notice.notes,
                                   notesScrollRequest: 0, onCancel: {}, onAnswer: { _ in })
            }
        }
        let tooLittle = L10n.format("Not enough free space at %@: %@ available, %@ needed.%@", ["/Volumes/Jeux", "3 Go", "40 Go", ""])
        let before = SettingsNotice(title: "Oort NX", message: "L’environnement de compilation est incomplet : " + tooLittle,
                                    retry: {}, actionTitle: "Open log")
        vm.settingsNotice = nil
        vm.showBuildRefusal(NXLibraryError.environmentBlocked(tooLittle, cause: .space).refusal)
        let after = vm.settingsNotice!
        precondition(after.title == "Espace disque insuffisant" && after.actionTitle == "Ouvrir Stockage", "The refusal must name its cause and its button")
        for (name, notice) in [("notice-before", before), ("notice-after", after)] {
            try render(name + "-fr", output, noticeView(notice).environment(\.nxAppLocale, fr)
                .environment(\.seleneCanvas, SeleneCanvas(size: .init(width: 1920, height: 1080))), size: .init(width: 1140, height: 480))
        }
        L10n.setContext(en)
        let status = SelenePillButton(title: "Play", focused: true) {}
        try render("shared-active", output, status.environment(\.nxAppLocale, fr), size: .init(width: 330, height: 90))
        try render("shared-download", output, SelenePillButton(title: "Download", focused: true, downloadFill: 0.42) {}
            .environment(\.nxAppLocale, fr), size: .init(width: 330, height: 90))
        precondition(cloud.archive === fixtureArchive, "The Details probe must keep its in-memory cloud")
        try checkNextStepText(output)
    }
'''


def main():
    output = Path(sys.argv[1] if len(sys.argv) > 1 else tempfile.mkdtemp(prefix="store-next-captures-")).resolve()
    output.mkdir(parents=True, exist_ok=True)
    text_checks = (Path(__file__).parent / "StoreNextStepText.swift").read_text()
    host = header() + SCENARIOS + text_render(render(), only='name.hasSuffix("-1120")') + text_checks + FIXTURES
    run_host(host, source(), save_model=True, capture=output, resources=(ICON,), package_name=package_name())


if __name__ == "__main__":
    main()
