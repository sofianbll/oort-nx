import AppKit
import SwiftUI
@testable import OortMac
import OortLibrary
@testable import NxnativeAdapter

/// Keep the actual observing surface mounted. Only Setup's observations and the catalogue are fixtures.
@MainActor func engineRouteProbe(bank: URL, output: URL) throws {
    struct Page: Decodable { let screens: [Screen] }
    let routes = try JSONDecoder().decode([String: [Page]].self, from: Data(contentsOf: bank))
    let locale = AppLocale(language: .english, region: "US")
    let size = CGSize(width: 1440, height: 900)
    for (route, built) in [("firstBuild", false), ("withGame", true)] {
        let root = AppData.supportRoot.appendingPathComponent(route)
        let repository = CatalogRepository(store: .init(directory: root))
        let settings = AppSettingsStore(fileURL: root.appendingPathComponent("settings.json"))
        settings.settings.interfaceSounds = false
        settings.settings.checkEngineAtLaunch = false
        settings.settings.refreshLibraryAtLaunch = false
        var game = PortedGame(name: "Fixture", url: root.appendingPathComponent("Fixture.app"), platform: .macApp,
                              sizeBytes: 0, modificationDate: .now, titleId: "0100000000001000")
        game.status = .built
        let catalog = CatalogDocument(sources: [.init(integration: .nxnative, isEnabled: true)],
                                      games: built ? [.init(nxnative: game)] : [])
        let app = AppViewModel(settingsStore: settings, catalog: catalog, repository: repository, registerNotifications: false)
        let setup = app.setup, router = AppRouter(), trace = TraceBox()
        let sources = CatalogSourcesModel(repository: repository, initialConfiguration: .init(integration: .steam)) { _ in }
        router.openSettings(.sources)
        var actions: [SettingsRowAction] = []
        let section = SettingsSourcesSection(viewModel: app, settings: SettingsEditor(settings),
                                             onOpenIntegrations: router.openIntegrations, onActions: { actions = $0 })
            .environment(sources)
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.contentView = nil }
        window.contentView = NSHostingView(rootView: section)
        func settle() {
            for _ in 0..<10 {
                RunLoop.main.run(until: Date().addingTimeInterval(0.025))
                window.contentView?.layoutSubtreeIfNeeded()
            }
        }
        settle()
        guard let entry = actions.first(where: { $0.id == "integrations" && $0.isEnabled }) else {
            preconditionFailure("Settings › Sources must offer All integrations")
        }
        entry.activate()
        precondition(router.route == .integrations)
        let view = IntegrationSurface(router: router, sources: sources, app: app, setup: setup, cloud: app.cloudLibrary,
                                      settings: settings, igdb: .shared, nextendo: nil, isBar: false)
            .environment(\.screenTrace, true)
            .onPreferenceChange(ScreenTraceKey.self) { parts in MainActor.assumeIsolated { trace.pieces = parts } }
            .environment(\.nxAppLocale, locale)
            .environment(\.seleneCanvas, SeleneCanvas(size: .init(size)))
            .environment(\.seleneReduceMotion, true)
            .environment(\.colorScheme, .dark)
            .frame(width: size.width, height: size.height)
        let host = NSHostingView(rootView: view)
        host.frame.size = size
        window.contentView = host
        func key(_ code: UInt16) {
            NotificationCenter.default.post(name: .nxIntegrationsAction, object: ScreenView.keyAction(code)!)
            settle()
        }
        window.layoutIfNeeded()
        settle()
        for _ in 0..<8 where router.integrationFocus != .switchGames { key(125) }
        precondition(router.integrationFocus == .switchGames)
        key(36)
        key(126) // Store link.manage, including when it is the only control.
        precondition(router.integrationAction == "link.manage")
        let folder = root.appendingPathComponent("engine")
        let keys = KeyStore(directory: root)
        func checkKeysDestination() {
            key(36)
            precondition(router.route == .settings(.keys) && router.settingsRowID == "keys")
            let destination = SettingsView(initialSection: .keys, viewModel: app, settings: settings,
                                          router: router, artwork: ArtworkStore()).environment(sources)
            window.contentView = NSHostingView(rootView: destination)
            settle()
            precondition(router.settingsRowID == nil, "Settings must consume the requested key row")
            precondition(!OortFilePickerPresentation.shared.isOpen && window.attachedSheet == nil)
            for _ in 0..<3 where router.route == .settings(.keys) {
                NotificationCenter.default.post(name: .nxSettingsGamepadAction, object: GamepadAction.cancel)
                settle()
            }
            precondition(router.route == .integrations)
            window.contentView = host
            settle()
            precondition(router.integrationDetail == .switchGames)
            precondition(trace.pieces.contains { $0.kind == .pill && $0.focused == true && $0.text == "Open key settings" })
        }
        let pages = routes[route]!
        precondition(pages.count == 5)
        for (index, stage) in ["absent", "detected", "missing", "checking", "ready"].enumerated() {
            switch stage {
            case "detected":
                try FileManager.default.createDirectory(at: folder.appendingPathComponent("scripts"), withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: folder.appendingPathComponent("dm"), withIntermediateDirectories: true)
                try Data().write(to: folder.appendingPathComponent("scripts/build_ipa_from_nsp.py"))
                setup.isNxnativeValid = EngineLocation.isEngine(folder)
                setup.observedEngine = .verified(setup.versions.expected)
                setup.localKeyStatus = keys.readStatus()
                precondition(setup.localKeyStatus == .required)
            case "missing":
                setup.environmentStatus = .init(repoURL: folder, metalVersion: "33000.1", xcodeVersion: "Xcode 27",
                                                tools: [], issues: ["missing fixture build tool"])
                setup.compatibilityReport = .init(ok: false, checks: [.init(id: "python", title: "", status: .block, detail: "")], metal: .same)
            case "checking":
                setup.localKeyStatus = .available(applicationGenerations: 1)
                setup.environmentStatus?.issues = []
                setup.compatibilityReport = .init(ok: true, checks: [], metal: .same)
                setup.isCheckingEnvironment = true
            case "ready": setup.isCheckingEnvironment = false
            default: break
            }
            settle()
            precondition(router.route == .integrations && router.integrationDetail == .switchGames && !window.isVisible)
            let screen = pages[index].screens.first { $0.id == "integrations.switchGames" }!
            let status = screen.nodes.compactMap(\.status).first!
            precondition(trace.pieces.contains { $0.kind == .dot && $0.text == status.text.key && $0.tone == status.tone }, stage)
            for node in screen.blocks[1].items ?? [] where node.kind == .text {
                precondition(trace.pieces.contains { $0.text == node.text?.key }, "\(stage): \(node.text!.key)")
            }
            let action = stage == "detected" ? "Open key settings" : "Open engine settings"
            precondition(trace.pieces.filter { $0.kind == .pill && $0.focused == true }.map(\.text) == [action], stage)
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: output.appendingPathComponent("engine-\(route)-\(stage).png"))
            if stage == "detected" {
                checkKeysDestination()
                try Data("# synthetic\n".utf8).write(to: keys.keyURL)
                setup.localKeyStatus = keys.readStatus()
                precondition(setup.localKeyStatus == .invalid(.missingHeaderKey))
                settle()
                precondition(trace.pieces.contains { $0.text == KeyIssue.missingHeaderKey.message })
                checkKeysDestination()
                try FileManager.default.removeItem(at: keys.keyURL)
                setup.localKeyStatus = keys.readStatus()
            }
            if stage == "missing" || stage == "ready" {
                key(36)
                precondition(router.route == .settings(.engine) && router.settingsRowID == (stage == "missing" ? "engineStatus" : "engineFolder"))
                router.back()
                settle()
                precondition(router.integrationDetail == .switchGames)
            }
            print("ok Mac engine-\(route)-\(stage): \(status.text.key), settings focused")
        }
        key(53)
        precondition(router.integrationDetail == nil && router.integrationFocus == .switchGames)
        if built {
            key(36)
            key(125)
            precondition(router.integrationAction == "next.browse")
            key(36)
            precondition(router.route == .library && router.takeIntegrationLibraryPlatform() == .nxnative)
        } else {
            key(53)
            precondition(router.route == .settings(.sources))
        }
    }
}
