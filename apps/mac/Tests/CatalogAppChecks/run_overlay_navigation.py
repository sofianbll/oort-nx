#!/usr/bin/env python3
"""Verify Activity exits uncover their destination and a removal dialog owns accessibility."""
from audit_probe_host import run_host
from screen_host import package_name


run_host(r'''
import AppKit
import OortLibrary
import NxnativeAdapter
import SwiftUI
@testable import OortMac

@main @MainActor struct OverlayNavigationProbe {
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
        let backend = RcloneStorageBackend(remote: ":local:", root: home.path, executable: URL(fileURLWithPath: "/usr/bin/false")) {
            _, _, _ in .init(status: 1, stdout: "", stderr: "")
        }
        state.viewModel.cloudLibrary.oortProbeInstallArchives(.init(backend: backend))
        state.viewModel.cloudLibrary.remember { $0.personalApps.insert(game.id) }

        removal(state.viewModel, game: game)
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

    static func removal(_ model: AppViewModel, game: PortedGame) {
        let size = CGSize(width: 1440, height: 810)
        let locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)
        model.openGameOptions(game, from: .details)
        let options = GameOptionsView(viewModel: model, game: game, origin: .details,
                                      onClose: {}, onShowBuild: {}, onMove: {})
        expect(options.presentation.cloudOnlyRemoval, "Fixture has the cloud-only removal action")
        let root = options.frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
            .environment(\.seleneReduceMotion, true)
            .environment(\.nxAppLocale, locale)
            .environment(\.seleneCanvas, .init(size: .init(width: Double(size.width), height: Double(size.height))))
        let host = NSHostingView(rootView: root)
        host.frame.size = size
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; model.gameForSettingsSheet = nil }
        func settle() {
            window.layoutIfNeeded()
            for _ in 0..<12 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                host.layoutSubtreeIfNeeded()
            }
        }
        func send(_ action: GamepadAction) {
            NotificationCenter.default.post(name: .nxGameOptionsGamepadAction, object: action)
            settle()
        }
        let name = L10n.text("Remove from library", context: locale)
        let cancel = L10n.text("Cancel", context: locale)
        settle()
        let initial = buttonNames(in: host)
        expect(initial.filter { $0 == name }.count == 1, "Game Options exposes one removal action: \(initial)")
        send(.navigateDown) // Players → Favorite
        send(.navigateDown) // Favorite → Remove from library
        send(.confirm)
        let confirmation = buttonNames(in: host)
        let removalActions = confirmation.filter { $0 == name }.count
        expect(confirmation.contains(cancel), "Removal confirmation is open: \(confirmation)")
        expect(removalActions == 1, "Only the removal confirmation exposes the action (found \(removalActions)): \(confirmation)")
        send(.cancel)
        let returned = buttonNames(in: host)
        expect(!returned.contains(cancel) && returned.filter { $0 == name }.count == 1,
               "Cancel restores the removal row as the sole action")
        expect(!window.isVisible, "The probe never orders a window onscreen")
    }

    static func buttonNames(in object: NSObject) -> [String] {
        func value(_ key: String) -> Any? {
            object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
        }
        let label = (value("accessibilityLabel") as? String).flatMap { $0.isEmpty ? nil : $0 }
            ?? value("accessibilityTitle") as? String ?? ""
        let here = value("accessibilityRole") as? String == "AXButton" ? [label] : []
        let children = value("accessibilityChildren") as? [NSObject] ?? []
        return here + children.flatMap { buttonNames(in: $0) }
    }
}
''', save_model=True, environment={"OORT_HEADLESS_INPUT": "1"}, package_name=package_name())
