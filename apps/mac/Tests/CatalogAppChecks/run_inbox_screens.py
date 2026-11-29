#!/usr/bin/env python3
"""Render and audit the real Inbox on shared Debug, using fake packages."""
from pathlib import Path
from audit_probe_host import run_host
from run_cloud_screens import capture_destination

HOST = r'''
import AppKit
@testable import NxnativeAdapter
@testable import OortMac
import CoreText
@testable import OortLibrary
import SwiftUI

@main struct InboxProbe {
    @MainActor static func main() async throws {
        // The harness passes a canonical HOME; Foundation's resolver shortens /private/var back to /var.
        let fixturePath = ProcessInfo.processInfo.environment["HOME"]!
        AppData.oortProbeHome.withLock { $0 = URL(fileURLWithPath: fixturePath, isDirectory: true) }
        assertFixtureHome()
        suppressProbeNotifications()
        let home = AppData.profile.home
        precondition(home.path == fixturePath, "Inbox needs the harness's literal canonical home")
        let output = home.appendingPathComponent("captures", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        precondition(CTFontManagerRegisterFontsForURL(home.appendingPathComponent("Selene/Fonts/MaterialIcons-Regular.ttf") as CFURL, .process, nil))
        MoonlightBackdrop.oortProbeStill = true
        GameInbox.oortProbeRead.withLock { $0 = { folder in
            if folder.lastPathComponent == "Inbox" {
                try Data().write(to: folder.appendingPathComponent(".probe-read"))
            }
        } }
        let locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)
        let support = AppData.supportRoot
        let settings = AppSettingsStore(fileURL: support.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        SoundEffectService.shared.bind(to: settings)
        let app = AppViewModel(settingsStore: settings,
                               catalog: .init(), repository: .init(store: .init(directory: support)))
        let model = app.gameInbox
        let router = AppRouter(settings: settings)
        router.openGameInbox()
        router.pressMenuIcon(.library)
        precondition(router.route == .gameInbox && router.menuSelection.entries.contains(.gameInbox))
        let view = GameInboxView(model: model, router: router, oortProbeStill: true)
        let root = GameInboxModel.gamesRoot
        app.showSetupCheck = true
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let rejected = support.appendingPathComponent("rejected.keys")
        try "# Empty key file".write(to: rejected, atomically: true, encoding: .utf8)
        app.setup.importKeys(from: rejected)
        let setup = app.setupCheck
        setup.oortProbeApply(SetupFacts(xcodeStatus: nil, metalVersion: nil, certifiedMetal: "1", allowUntested: false,
                               engine: .missing, engineFolder: support, pinnedCommit: app.setup.versions.reference,
                               runtimeProblem: nil, keys: .required, keysError: nil, libraryReadable: nil))
        precondition(setup.items.first { $0.id == .keys }?.inlineError == "Le fichier de clés ne contient pas de header_key. Choisis un autre fichier prod.keys.")
        precondition(app.settingsNotice == nil && !FileManager.default.fileExists(atPath: app.setup.managedKeysURL.path))
        try render("06-rejected-keys", page: SetupCheckView(viewModel: app, isFirstRun: true).oortProbeSnapshot(), to: output, locale: locale,
                   showsHints: false)
        app.showSetupCheck = false
        try render("01-empty", page: view.page, to: output, locale: locale)
        AppData.preferences.set(root.path, forKey: PortingModel.savedGameFolderKey)
        try FileManager.default.createDirectory(at: model.folder, withIntermediateDirectories: true)
        let title: UInt64 = 0x0100000000004000
        let files = try ["lunar-base.nsp", "lunar-update.nsz", "lunar-expansion.xci"].map { name in
            let url = model.folder.appendingPathComponent(name)
            try Data([1, 2, 3]).write(to: url)
            return url
        }
        model.refresh()
        let deadline = ContinuousClock.now + .seconds(5)
        while model.busy, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
        precondition(model.entries.count == files.count && model.entries.allSatisfy {
            $0.needsKeys && $0.destination == nil && $0.issue == "Clés manquantes : importe-les pour identifier ce fichier"
        })
        try render("07-inbox-missing-keys", page: view.page, to: output, locale: locale)
        let inputs = GameInbox.inputs(files)
        let metadata: [URL: PackageReading] = [
            files[0]: .contents([.init(kind: .base, titleId: title, version: 0)]),
            files[1]: .contents([.init(kind: .update, titleId: title + 0x800, version: 65536)]),
            files[2]: .contents([.init(kind: .dlc, titleId: title + 0x1001, version: 1)])
        ]
        func plan(_ readings: [URL: PackageReading]) -> [GameInbox.Entry] {
            GameInbox.plan(inputs: inputs, readings: readings, root: root) {
                $0 == title ? "Lunar Observatory" : "Far Side Expansion"
            }
        }
        model.oortProbeEntries(plan(metadata))
        precondition(model.entries.allSatisfy { $0.destination != nil })
        try render("02-three-files", page: view.page, to: output, locale: locale)
        model.oortProbeEntries(plan(metadata.filter { $0.key != files[2] }))
        precondition(model.entries.filter { $0.issue != nil }.count == 1)
        model.confirm(model.entries.filter { $0.destination != nil })
        let notice = app.settingsNotice!
        precondition(notice.choices == ["Cancel", "Sort and move to Trash"] &&
            notice.cancelIndex == 0 && notice.initialFocus == 0 && notice.destructiveIndexes == [1])
        let single = model.entries.filter { $0.destination != nil }[0]
        precondition(GameInboxModel.confirmation(for: [single]).title ==
            L10n.format("Move %@ to the Trash?", [single.source.lastPathComponent]))
        try render("03-ambiguous", page: view.page, to: output, locale: locale)
        try render("04-confirmation", page: ZStack {
            view.page.blur(radius: 20)
            Color.black.opacity(0.55)
            SeleneChoiceDialog(title: notice.title, message: notice.message, answers: notice.answers,
                focus: .constant(notice.defaultAnswer)) { _ in }
        }, to: output, locale: locale)
        let artwork = ArtworkStore()
        let spotlight = SpotlightView(viewModel: app, router: router, settings: settings,
                                      playSessions: PlaySessionStore(), runningGames: RunningGameMonitor(),
                                      artwork: artwork, storeHost: ModStoreHost())
        let readMarker = model.folder.appendingPathComponent(".probe-read")
        precondition(FileManager.default.fileExists(atPath: readMarker.path))
        try FileManager.default.removeItem(at: readMarker)
        let card = SpotlightItem.card(.inbox)
        router.openSettings(.library)
        settings.settings.gameInboxEnabled = false
        let coldRouter = AppRouter(settings: settings)
        coldRouter.navigate(to: .gameInbox)
        coldRouter.setInitialRoute(.gameInbox)
        precondition(coldRouter.route == .library)
        await model.updateAvailability()
        model.refresh()
        precondition(!model.busy && !FileManager.default.fileExists(atPath: readMarker.path), "Disabled Inbox read its directory")
        precondition(!router.menuSelection.entries.contains(.gameInbox))
        router.openGameInbox()
        precondition(router.route == .settings(.library))
        router.back()
        precondition(router.route == .library, "Back must not reopen the disabled Inbox")
        try render("06-settings-inbox-off", page: folders(app, settings), to: output, locale: locale)
        router.openSettings(.library)
        resetLibrary(app, settings, router, artwork)
        precondition(settings.settings.gameInboxEnabled)
        precondition(app.porting.gameFilesFolder?.path == root.path)
        await model.updateAvailability()
        precondition(FileManager.default.fileExists(atPath: readMarker.path), "Positive control for the read marker")
        precondition(spotlight.items.contains(card) && router.menuSelection.entries.contains(.gameInbox))
        try render("07-settings-inbox-on", page: folders(app, settings), to: output, locale: locale)
        try render("05-spotlight-card", page: VStack(alignment: .leading, spacing: 24) {
            SpotlightRowView(items: [card, .card(.addGame)], gamesByID: [:], selectedKey: card.key,
                isEmptyFilter: nil, artwork: artwork, cloud: app.cloudLibrary, showsCloudBadges: false,
                onSelect: { _ in }, onActivate: { _ in })
                .frame(height: 190)
            SpotlightCardInfoView(card: .inbox, gameCount: 0, installedCount: 0, poolLabel: "",
                activity: ActivitySummary(), topGames: [], focusedTop: nil, artwork: artwork, onTopGame: { _ in })
                .padding(.leading, 58)
        }.padding(.top, 90), to: output, locale: locale)
        settings.settings.gameInboxEnabled = false
        precondition(model.hasWaitingFiles && !spotlight.items.contains(card), "Stale availability must not show the card")
        try render("08-spotlight-inbox-off", page:
            SpotlightRowView(items: spotlight.items, gamesByID: [:], selectedKey: spotlight.items.first?.key,
                isEmptyFilter: nil, artwork: artwork, cloud: app.cloudLibrary, showsCloudBadges: false,
                onSelect: { _ in }, onActivate: { _ in })
                .frame(height: 190)
                .padding(.top, 90), to: output, locale: locale)
        router.pressMenuIcon(.library)
        if !router.menuSelection.isEntryOpen { router.openEntryMenu() }
        try render("09-library-menu-inbox-off", page:
            MenuOverlayView(router: router, cloudLibrary: app.cloudLibrary, hasBuildActivity: false,
                onSelect: { _ in }, onSelectPower: { _ in }, onTab: { _ in }).oortProbeSnapshot(), to: output, locale: locale)
        settings.settings.gameInboxEnabled = true
        try await checkSorting(app: app, files: files, view: view, output: output, locale: locale)
        print("Inbox: route, menu, Spotlight, disabled reads and settings verified offscreen.")
    }

    @MainActor static func resetLibrary(_ app: AppViewModel, _ settings: AppSettingsStore, _ router: AppRouter,
                                        _ artwork: ArtworkStore) {
        let view = SettingsView(initialSection: .library, viewModel: app, settings: settings, router: router, artwork: artwork)
        precondition(settings.draft == nil)
        settings.beginDraft(fields: SettingsDraftFields.fields(profiles: nil, languages: app.availableLanguages))
        let originalInbox = settings.settings.gameInboxEnabled
        let pending = router.hasPendingSettings
        defer { settings.endDraft(); router.hasPendingSettings = pending }
        router.hasPendingSettings = { [weak settings] in settings?.draft?.hasChanges == true }
        app.settingsNotice = nil
        let before = settings.editingSettings
        view.oortProbeInput(.secondaryAction)
        let notice = app.settingsNotice!
        precondition(notice.choices.count == 2 && notice.initialFocus == notice.cancelIndex)
        precondition(settings.editingSettings == before, "Nothing changes before the answer")
        app.settingsNotice = nil
        notice.runAnswer(notice.answers.first { $0.role == .destructive }!.id)
        precondition(settings.settings.gameInboxEnabled == originalInbox)
        view.oortProbeInput(.contextAction)
        precondition(router.settingsDecision == .save)
        view.oortProbeDecision(.save)
        precondition(router.settingsDecision == nil, "Reset must save the draft")
    }

    struct PackageFixture: CommandRunning {
        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult {
            let packages = try JSONSerialization.jsonObject(with: Data(arguments.last!.utf8)) as! [[Any]]
            let result = packages.indices.map { "package \($0)\ncontent Application 0100000000004000 0" }.joined(separator: "\n")
            return .init(status: 0, stdout: result, stderr: "")
        }
    }

    @MainActor static func checkSorting(app: AppViewModel, files: [URL], view: GameInboxView,
                                       output: URL, locale: AppLocale) async throws {
        let fm = FileManager.default
        let home = AppData.profile.home
        let model = app.gameInbox
        for file in files { try fm.removeItem(at: file) }
        let source = model.folder.appendingPathComponent("audit.nsp")
        try Data([1]).write(to: source)
        let file = try FileHandle(forWritingTo: source)
        try file.truncate(atOffset: 32 * 1024 * 1024)
        try file.close()
        let title = "0100000000004000"
        let game = PortedGame(name: "Lunar Observatory", url: home.appendingPathComponent("Fixture.app"),
                              platform: .macApp, sizeBytes: 0, modificationDate: .now, titleId: title)
        app.applyCatalog(try app.catalogRepository.mergeNXNative(scanned: [game], enableSource: true))
        model.oortProbeReader = EnginePackageReader(repo: home, toolchain: .resolve(runtime: nil, repo: home),
                                                    keys: home.appendingPathComponent("unused.keys"), developerDir: home,
                                                    runner: PackageFixture())
        let hashes = home.appendingPathComponent("audit-hashes")
        CloudArchiveInventory.oortProbeHash.withLock { $0 = { url in
            if url.lastPathComponent == "audit.nsp" {
                var reads = (try? Data(contentsOf: hashes)) ?? Data()
                reads.append(1)
                try reads.write(to: hashes)
            }
        } }
        let discovery = home.appendingPathComponent("audit-discovery")
        let proceed = home.appendingPathComponent("audit-continue")
        model.oortProbeBeforeDiscovery = {
            try Data().write(to: discovery)
            let deadline = ContinuousClock.now + .seconds(10)
            while !FileManager.default.fileExists(atPath: proceed.path) {
                guard ContinuousClock.now < deadline else { throw CocoaError(.fileReadUnknown) }
                try await Task.sleep(for: .milliseconds(10))
            }
        }
        func until(_ predicate: () -> Bool) async throws {
            let deadline = ContinuousClock.now + .seconds(10)
            while !predicate(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(10)) }
            guard predicate() else { throw CocoaError(.fileReadUnknown, userInfo: [NSDebugDescriptionErrorKey: "Inbox fixture timed out"]) }
        }
        func refresh() async throws {
            model.refresh()
            try await until { !model.busy }
        }
        try await refresh()
        let audited = model.entries.first { $0.source == source }
        guard let destination = audited?.destination else {
            preconditionFailure("No destination for synthetic package: \(audited?.issue ?? model.message ?? "no entry")")
        }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: destination)
        try await refresh()
        precondition(model.entries.first(where: { $0.source == source })?.duplicate == true)
        let firstCount = try Data(contentsOf: hashes).count
        precondition(firstCount == 1, "First duplicate review must read the source")
        try await refresh()
        var failures: [String] = []
        if try Data(contentsOf: hashes).count != firstCount {
            failures.append("Unchanged duplicate was hashed again during preview")
            FileHandle.standardError.write(Data((failures[0] + "\n").utf8))
        }
        // A changed destination invalidates the review even when its size is unchanged.
        let change = try FileHandle(forWritingTo: destination)
        try change.write(contentsOf: Data([2]))
        try change.close()
        try await refresh()
        precondition(model.entries.first(where: { $0.source == source })?.destination == nil)
        try fm.removeItem(at: destination)
        try fm.copyItem(at: source, to: destination)
        try await refresh()
        let proposal = model.entries.first { $0.source == source }!
        precondition(proposal.duplicate)
        app.settingsNotice = nil
        model.confirm([proposal])
        precondition(app.settingsNotice?.choices.count == 2, "Inbox did not confirm sorting")
        app.settingsNotice!.runAnswer(.retry)
        precondition(model.busy, model.message ?? "Inbox did not start sorting")
        try await until { fm.fileExists(atPath: discovery.path) || !model.busy }
        precondition(fm.fileExists(atPath: discovery.path), model.message ?? "Inbox worker did not reach the barrier")
        app.applyCatalog(try app.catalogRepository.updateNXNative(id: game.id) {
            $0.sources = [.init(url: source, kind: .base, titleId: title, versionString: "0", sizeBytes: 32 * 1024 * 1024)]
        })
        try Data().write(to: proceed)
        try await until { !model.busy }
        precondition(fm.fileExists(atPath: destination.path), "Sorting must finish and publish the copy")
        if !fm.fileExists(atPath: source.path) {
            failures.append("Original was sent to Trash after being linked to the game")
        }
        if !failures.isEmpty {
            FileHandle.standardError.write(Data(failures.joined(separator: "\n").utf8) + Data([10]))
            throw CocoaError(.fileWriteUnknown, userInfo: [NSDebugDescriptionErrorKey: failures.joined(separator: "\n")])
        }
        try render("10-linked-source-kept", page: view.page, to: output, locale: locale)
        print("Inbox audit: unchanged duplicate is not rehashed; newly linked source stays in place.")
    }

    @MainActor static func folders(_ app: AppViewModel, _ settings: AppSettingsStore) -> some View {
        VStack(alignment: .leading) {
            Text(SettingsSection.library.place)
                .seleneFont(.screen, .semibold)
                .foregroundStyle(SeleneTheme.ink)
            SettingsLibrarySection(viewModel: app, porting: app.porting, settings: SettingsEditor(settings), onActions: { _ in })
        }
        .frame(width: 820)
        .padding(.top, 38)
    }

    @MainActor static func render(_ name: String, page: some View, to output: URL, locale: AppLocale,
                                  showsHints: Bool = true) throws {
        let size = CGSize(width: 1344, height: 756)
        let canvas = SeleneCanvas(size: .init(width: size.width, height: size.height))
        let scene = ZStack(alignment: .top) {
            Rectangle().fill(SeleneTheme.baseGradient)
            page
            SeleneHintsBar(left: [HintItem(.b, L10n.text("Back"))],
                           right: [HintItem(.a, L10n.text("Select"))])
                .frame(maxHeight: .infinity, alignment: .bottom)
                .opacity(showsHints && ["01-empty", "02-three-files", "03-ambiguous"].contains(name) ? 1 : 0)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.seleneCanvas, canvas)
        .environment(\.nxAppLocale, locale)
        .environment(\.seleneReduceMotion, true)
        let renderer = ImageRenderer(content: scene)
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: output.appendingPathComponent("\(name).png"))
    }
}
'''


def main():
    run_host(HOST, save_model=True, capture=Path(capture_destination("inbox-probe-")).resolve())


if __name__ == "__main__":
    main()
