#!/usr/bin/env python3
"""Verify that Activity exits uncover the destination on the real shell."""
from audit_probe_host import run_host
from screen_host import package_name


run_host(r'''
import AppKit
import OortLibrary
import NxnativeAdapter
@testable import OortMac

@main @MainActor struct ActivityNavigationProbe {
    static var failures = 0

    static func expect(_ condition: Bool, _ message: String) {
        print("\(condition ? "PASS" : "FAIL"): \(message)")
        if !condition { failures += 1 }
    }

    static func main() throws {
        suppressProbeNotifications()
        assertFixtureHome()
        let home = AppData.supportRoot
        let settings = AppSettingsStore(fileURL: home.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        settings.settings.appLanguage = .french
        settings.settings.refreshLibraryAtLaunch = false
        settings.settings.checkAppUpdatesAtLaunch = false
        settings.settings.checkEngineAtLaunch = false
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.onboardingFreshProfile)
        let repository = CatalogRepository(store: .init(directory: home))
        var game = PortedGame(name: "Fixture", url: home.appendingPathComponent("Fixture.app"),
                              platform: .macApp, sizeBytes: 1, modificationDate: .now, titleId: "0100000000000001")
        game.status = .appMissing
        let catalog = try repository.mergeNXNative(scanned: [game], enableSource: true)
        let state = AppShellState(settings: settings, catalog: catalog, repository: repository)
        activity(state, game: game)
        if failures > 0 { exit(1) }
    }

    static func activity(_ state: AppShellState, game: PortedGame) {
        let router = state.router
        let model = state.viewModel
        model.router = router
        let shell = AppShellView(state: state)
        func select(_ row: ActivityCenterFocus.Row, opens destination: AppRoute, _ name: String,
                    from source: AppRoute = .library) {
            router.setInitialRoute(source)
            router.isMenuPresented = true
            router.pressMenuIcon(.activityCenter)
            var focus = ActivityCenterFocus()
            focus.selected = row
            router.activityCenterFocus = focus
            shell.activityCenterInput(.confirm, router: router, viewModel: model)
            expect(router.route == destination, "\(name) reaches its destination")
            expect(!router.isMenuPresented && router.activityCenterFocus == nil, "\(name) uncovers the destination")
            router.closeMenu()
        }

        let cases: [(CloudLibraryFailure, SettingsSection)] = [
            (.volumeFull("Synthetic disk"), .portingStorage),
            (.authentication, .cloudLibrary), (.folderMissing, .cloudLibrary), (.requiresDrive, .cloudLibrary),
        ]
        for (failure, section) in cases {
            let id = UUID()
            let transfer = CloudTransferQueue.Entry(id: game.id, action: .restore(.app))
            model.recordActivity(id, job: .cloud(transfer), name: game.name, outcome: .failed(failure.transferDetail()))
            model.cloudLibrary.update(game.id) { $0.transferFailure = failure; $0.failedTransferID = id }
            select(.result(id), opens: .settings(section), "Transfer: \(failure.action.titleKey)")
            if failure == .requiresDrive {
                select(.result(id), opens: .settings(section), "Transfer when the destination is already open",
                       from: .settings(section))
            }

            var refresh = LibraryRefresh(parts: [.cloud])
            refresh.end(.cloud, .stale(failure.transferDetail()))
            model.libraryRefresh.preview(refresh, failure: failure)
            select(.refresh(refresh.id), opens: .settings(section), "Refresh: \(failure.action.titleKey)")
        }
        model.porting.previewBuild()
        select(.build(game.id), opens: .addGame, "Running compilation")
        model.buildQueue = [game.id]
        select(.queuedBuild(game.id), opens: .addGame, "Queued compilation")
    }

}
''', save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
