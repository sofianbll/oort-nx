#if DEBUG
import AppKit
import Darwin
import Foundation
import NxnativeAdapter
import OortLibrary
import SwiftUI

// Compiled only in the scratch Debug build on a disposable runner.
@main @MainActor enum ParcoursFixture {
    static var settingsFocus: String?
    static var removalFocus: String?
    static var removeRowFocused = false
    fileprivate static var session: ParcoursSession?

    static func main() throws {
        let env = ProcessInfo.processInfo.environment
        let bundleID = Bundle.main.bundleIdentifier ?? ""
        let sha = Bundle.main.object(forInfoDictionaryKey: "NXLibraryBuildCommit") as? String ?? ""
        guard env["GITHUB_ACTIONS"] == "true", env["RUNNER_ENVIRONMENT"] == "github-hosted",
              let path = env["HOME"], env["OORT_HEADLESS_INPUT"] == "1",
              bundleID == "org.example.oort.parcours-fixture", !sha.isEmpty else {
            reject("runner, bundle or silent fixture environment")
        }
        mark("entry pid=\(ProcessInfo.processInfo.processIdentifier) bundle=\(bundleID) sha=\(sha) activation=\(NSRunningApplication.current.activationPolicy.rawValue)")
        if CommandLine.arguments.contains("--parcours-launchservices") {
            guard let binary = Bundle.main.executableURL?.path,
                  let sandbox = env["OORT_PARCOURS_SANDBOX"],
                  let accountHome = env["OORT_PARCOURS_ACCOUNT_HOME"] else {
                reject("LaunchServices sandbox parameters missing")
            }
            let args = ["/usr/bin/sandbox-exec", "-D", "ACCOUNT_HOME=\(accountHome)",
                        "-D", "PACKAGE=\(Bundle.main.bundlePath)", "-D", "FIXTURE=\(path)", "-p", sandbox, binary]
            var pointers = args.map { strdup($0) }
            guard pointers.allSatisfy({ $0 != nil }) else { reject("could not prepare sandbox arguments") }
            pointers.append(nil)
            mark("entering sandbox after LaunchServices")
            execv("/usr/bin/sandbox-exec", &pointers)
            reject("sandbox exec failed: \(errno)")
        }
        let home = canonical(URL(fileURLWithPath: path, isDirectory: true))
        let temporary = canonical(FileManager.default.temporaryDirectory)
        guard home.lastPathComponent.hasPrefix("audit-probe-parcours-"), home.path.hasPrefix(temporary.path + "/") else {
            reject("fixture home \(home.path) is outside the Foundation temporary directory \(temporary.path)")
        }
        let trash = canonical(home.appendingPathComponent("Corbeille", isDirectory: true))
        guard let requestedTrash = env["OORT_TRASH"],
              canonical(URL(fileURLWithPath: requestedTrash, isDirectory: true)).path == trash.path else {
            reject("OORT_TRASH does not resolve to the fixture Trash")
        }
        AppData.oortProbeHome.withLock { $0 = home }
        guard AppData.integrationFixtureHome == home, AppData.profile.home == home, AppData.profile.isDevelopment else {
            reject("AppData did not select the synthetic Debug profile")
        }
        let appTrash = try OortSystem.trashFolder(for: home)
        guard canonical(appTrash).path == trash.path else {
            reject("Oort did not select the fixture Trash")
        }
        mark("synthetic Debug home=\(home.path) trash=\(trash.path)")
        MacPlatformServices.register()
        SeleneFonts.register()
        let fixture = try ParcoursSession(home: home)
        session = fixture
        let pid = ProcessInfo.processInfo.processIdentifier
        try Data("\(pid)\n".utf8).write(to: home.appendingPathComponent("fixture.pid"), options: .atomic)
        if CommandLine.arguments.contains("--parcours-headless") {
            runOffscreen(fixture)
            return
        }
        mark("fixture seeded; calling SwiftUI App.main")
        ParcoursApp.main()
    }

    static func mark(_ message: String) {
        FileHandle.standardOutput.write(Data("[parcours] \(message)\n".utf8))
    }

    private static func canonical(_ url: URL) -> URL {
        url.resolvingSymlinksInPath().standardizedFileURL
    }

    static func reject(_ reason: String) -> Never {
        FileHandle.standardError.write(Data("Parcours refused to start: \(reason).\n".utf8))
        exit(1)
    }

    private static func runOffscreen(_ fixture: ParcoursSession) {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let size = CGSize(width: 1280, height: 800)
        let frame = CGRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        ParcoursKeys.hostWindow = window
        let view = AppShellView(state: fixture.shell, trialUpdater: fixture.updater)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = frame
        window.contentView = host
        let capture = fixture.home.appendingPathComponent("offscreen.png")
        fixture.offscreenCapture = {
            try IntegrationFixtureView.captureWindow(host, size: size, to: capture, mounted: window)
            let tree = Self.accessibilityTree(host)
            try JSONEncoder().encode(tree).write(to: fixture.home.appendingPathComponent("offscreen.ax.json"), options: .atomic)
        }
        Task { @MainActor in
            do {
                try IntegrationFixtureView.captureWindow(host, size: size, to: capture, mounted: window)
                guard !window.isVisible, GameControllerService.shared.onAction != nil else {
                    reject("off-screen view was not mounted with production input")
                }
                try Data("mounted\n".utf8).write(to: fixture.home.appendingPathComponent("offscreen-ready"), options: .atomic)
                await fixture.serve()
            } catch {
                reject("off-screen host: \(error)")
            }
        }
        app.run()
    }

    private struct OffscreenAX: Encodable {
        let depth: Int
        let role: String
        let text: [String]
        let actions: [String]
        let enabled: Bool
    }

    private static func accessibilityTree(_ root: NSObject) -> [OffscreenAX] {
        var result: [OffscreenAX] = []
        func visit(_ object: NSObject, depth: Int) {
            guard depth < 30, result.count < 600 else { return }
            func value(_ key: String) -> Any? {
                object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
            }
            let text = ["accessibilityLabel", "accessibilityTitle", "accessibilityValue", "accessibilityHelp"]
                .compactMap { value($0) as? String }.filter { !$0.isEmpty }
            let role = value("accessibilityRole") as? String ?? "?"
            let actions = role == "AXButton" && object.responds(to: NSSelectorFromString("accessibilityPerformPress")) ? ["AXPress"] : []
            result.append(.init(depth: depth, role: role, text: text, actions: actions,
                                enabled: value("accessibilityEnabled") as? Bool ?? true))
            for child in value("accessibilityChildren") as? [NSObject] ?? [] { visit(child, depth: depth + 1) }
        }
        visit(root, depth: 0)
        return result
    }
}

@MainActor enum ParcoursKeys {
    private struct Monitor {
        let token = UUID()
        let handle: (NSEvent) -> NSEvent?
    }

    static weak var hostWindow: NSWindow?
    private static var monitors: [Monitor] = []

    static func add(matching mask: NSEvent.EventTypeMask, _ handle: @escaping (NSEvent) -> NSEvent?) -> Any? {
        guard hostWindow != nil else { return NSEvent.addLocalMonitorForEvents(matching: mask, handler: handle) }
        let monitor = Monitor(handle: mask.contains(.keyDown) ? handle : { $0 })
        monitors.append(monitor)
        return monitor.token
    }

    static func remove(_ token: Any) {
        if let id = token as? UUID { monitors.removeAll { $0.token == id } }
        else { NSEvent.removeMonitor(token) }
    }

    static func window(for event: NSEvent) -> NSWindow? {
        hostWindow ?? event.window
    }

    static func press(_ name: String, in window: NSWindow) throws {
        let codes: [String: UInt16] = ["left": 123, "right": 124, "up": 126, "down": 125,
                                       "confirm": 36, "cancel": 53, "secondary": 51]
        guard let code = codes[name],
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                          windowNumber: window.windowNumber, context: nil, characters: "",
                                          charactersIgnoringModifiers: "", isARepeat: false, keyCode: code) else {
            throw CocoaError(.featureUnsupported)
        }
        var pending = GameControllerService.shared.monitorHand(event)
        for monitor in monitors {
            guard let next = pending else { return }
            pending = monitor.handle(next)
        }
    }
}

private struct ParcoursApp: App {
    private let fixture = ParcoursFixture.session!

    var body: some Scene {
        Window("Oort NX · Séance Parcours", id: "parcours") {
            AppShellView(state: fixture.shell, trialUpdater: fixture.updater)
                .onAppear {
                    ParcoursFixture.mark("content appeared active=\(NSApp.isActive) windows=\(NSApp.windows.map(\.windowNumber))")
                    NSApp.activate()
                }
                .task { await fixture.serve() }
        }
        .defaultSize(width: 1280, height: 800)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

@MainActor private final class ParcoursSession {
    let shell: AppShellState
    let updater = AppUpdater()
    let home: URL
    let games: [PortedGame]
    let permissions: PermissionsModel
    var offscreenCapture: (() throws -> Void)?
    private let replies = Replies()
    private let activityID = UUID()
    private var requestID = ""
    private var vm: AppViewModel { shell.viewModel }
    private var router: AppRouter { shell.router }
    private static let witness = Data("Témoin fictif Parcours\n".utf8)

    private final class Replies {
        var permissionRequests = 0
        var permissionAllowed = false
        var refreshRequests = 0
    }

    init(home: URL) throws {
        self.home = home
        let files = FileManager.default
        let data = AppData.supportRoot
        let apps = home.appendingPathComponent("Apps")
        try files.createDirectory(at: apps, withIntermediateDirectories: true)
        try files.createDirectory(at: data, withIntermediateDirectories: true)
        try Self.witness.write(to: home.appendingPathComponent("Témoin.txt"))
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        settings.settings.appLanguage = .french
        settings.settings.interfaceSounds = false
        settings.settings.introAnimation = false
        settings.settings.reduceMotion = true
        settings.settings.notifyPortingEnds = false
        settings.settings.refreshLibraryAtLaunch = false
        settings.settings.checkAppUpdatesAtLaunch = false
        settings.settings.checkEngineAtLaunch = false
        settings.settings.profileStartup = .last
        settings.settings.launcherChoices.gameAppsPath = apps.path
        _ = LocalProfileStore(settings: settings.settings, name: "Parcours fictif")
        let defaults = AppData.preferences
        defaults.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)
        defaults.set(true, forKey: AppViewModel.StorageKeys.onboardingFreshProfile)
        defaults.set(true, forKey: AppViewModel.StorageKeys.onboardingNewsSeen)
        defaults.set(true, forKey: "Oort.ControllerHomeNoticeSeen")
        PreferencesAdoption.acknowledgeNotice(defaults)

        let seededGames = try ["Jardin solaire", "Îlot de papier", "Rallye lunaire",
                               "Phare de brume", "Port de minuit"].enumerated().map { index, name in
            let bundle = apps.appendingPathComponent(name + ".app")
            var game = PortedGame(name: name, url: bundle, platform: .macApp, sizeBytes: 1_000,
                                  modificationDate: .now, titleId: String(format: "010000000000%04X", index + 1))
            game.status = index < 2 ? .notBuilt : index == 2 ? .built : .appMissing
            if index < 3 { game.portingFailure = .cancelled }
            if index == 0 || index == 2 {
                let log = home.appendingPathComponent("Compilation interrompue – \(index).txt")
                try Data("Journal fictif : compilation interrompue.\n".utf8).write(to: log)
                game.lastAttemptLogPath = log.path
            }
            if index == 2 {
                try files.createDirectory(at: bundle, withIntermediateDirectories: true)
                try Self.witness.write(to: bundle.appendingPathComponent("Témoin.txt"))
            }
            return game
        }
        games = seededGames
        let repository = CatalogRepository(store: .init(directory: data))
        let catalogue = try repository.mergeNXNative(scanned: seededGames, enableSource: true)
        shell = AppShellState(settings: settings, catalog: catalogue, repository: repository,
                              registerNotifications: false)
        let missingFolder = home.appendingPathComponent("Sources fictives absentes")
        permissions = PermissionsModel(sources: .init(
            notificationStatus: { [replies] in replies.permissionAllowed ? .allowed : .notAsked },
            requestNotifications: { [replies] in
                replies.permissionRequests += 1
                do { try await Task.sleep(for: .seconds(3)) }
                catch { return } // A closed request must not publish the simulated answer.
                replies.permissionAllowed = true
            },
            gameFolders: { [.init(url: apps, isAppsFolder: true), .init(url: missingFolder, isAppsFolder: false)] },
            access: { $0 == apps ? .allowed : .missing },
            isRemovable: { _ in false }, hasDriveConnection: { false },
            readDrivePassword: { .absent }, open: { _ in false }
        ))
        SettingsPermissionsSection.oortProbeModel = permissions
        let cloud = vm.cloudLibrary
        let backend = RcloneStorageBackend(remote: ":local:", root: home.path, executable: URL(fileURLWithPath: "/usr/bin/false")) { _, _, _ in
            .init(status: 1, stdout: "", stderr: "")
        }
        cloud.triedAutomaticImport = true
        cloud.oortProbeInstallArchives(.init(backend: backend))
        cloud.remember { known in
            known.personalApps.formUnion(games.suffix(2).map(\.id))
        }
    }

    /// Fixture setup and observation only; keyboard actions are posted by the runner driver.
    func serve() async {
        let input = home.appendingPathComponent("request")
        let output = home.appendingPathComponent("state.json")
        while !Task.isCancelled {
            if let request = try? String(contentsOf: input, encoding: .utf8) { // ignored: no request before the driver writes one
                let fields = request.split(separator: " ", maxSplits: 1)
                if fields.count == 2, fields[0] != requestID {
                    do {
                        try arrange(String(fields[1]))
                        requestID = String(fields[0])
                        try JSONEncoder().encode(snapshot()).write(to: output, options: .atomic)
                    } catch {
                        FileHandle.standardError.write(Data("Parcours fixture: \(error)\n".utf8))
                        NSApp.terminate(nil)
                        return
                    }
                }
            }
            do { try await Task.sleep(for: .milliseconds(50)) }
            catch { return }
        }
    }

    private func arrange(_ command: String) throws {
        if command.hasPrefix("key-") {
            guard let window = ParcoursKeys.hostWindow else { throw CocoaError(.featureUnsupported) }
            try ParcoursKeys.press(String(command.dropFirst(4)), in: window)
            return
        }
        switch command {
        case "read": return
        case "capture":
            guard let offscreenCapture else { throw CocoaError(.featureUnsupported) }
            try offscreenCapture()
        case "left", "right", "up", "down", "confirm", "cancel", "secondary":
            let buttons: [String: GamepadAction] = [
                "left": .navigateLeft, "right": .navigateRight, "up": .navigateUp, "down": .navigateDown,
                "confirm": .confirm, "cancel": .cancel, "secondary": .secondaryAction,
            ]
            guard ParcoursKeys.hostWindow != nil || (NSApp.isActive && NSApp.keyWindow != nil),
                  let route = GameControllerService.shared.onAction,
                  let action = buttons[command] else { throw CocoaError(.featureUnsupported) }
            route(action)
        case "e17":
            vm.showSettingsNotice(.identifierMoved { [router] in router.openSettings(.permissions) })
        case "build-0", "build-1", "build-2":
            let index = Int(command.suffix(1))!
            router.openSpotlightDetails(games[index].id, returningTo: nil)
        case "activity":
            let refresh = LibraryRefresh(parts: [.apps, .cloud])
            vm.libraryRefresh.preview(refresh)
            let failure = CloudLibraryFailure.volumeFull("Stockage fictif")
            let entry = CloudTransferQueue.Entry(id: games[3].id, action: .restore(.app))
            vm.recordActivity(activityID, job: .cloud(entry), name: games[3].name,
                              outcome: .failed(failure.transferDetail(context: L10n.context)))
            vm.cloudLibrary.update(entry.id) { $0.transferFailure = failure; $0.failedTransferID = activityID }
            router.isMenuPresented = true
            router.pressMenuIcon(.activityCenter)
            var focus = ActivityCenterFocus()
            focus.selected = .refresh(refresh.id)
            router.activityCenterFocus = focus
        case "result":
            let rows: [CloudImportResult.Row] = [
                .init(id: .title("0100000000000001"), name: "Jardin solaire", state: .existing, inLibrary: true),
                .init(id: .title("0100000000000002"), name: "Îlot de papier", state: .unreadableRecord, inLibrary: true),
                .init(id: .folder("Port de minuit"), name: "Port de minuit", state: .ambiguousFiles, inLibrary: false),
            ]
            vm.showCloudImportResult(.init(rows: rows)) { [weak self] in
                guard let self else { return }
                replies.refreshRequests += 1
                vm.showSettingsNotice(title: "Reprise fictive demandée", message: "Seule la fiche illisible a demandé une reprise.")
            }
        case "recovery":
            vm.showCloudFailure(.unavailable, title: "", structured: true) {}
        case "removal", "late-removal":
            let game = games[command == "removal" ? 3 : 4]
            router.showDetail(game.id)
            vm.openGameOptions(game, from: .details)
        case "late-file":
            let bundle = games[4].url
            let contents = bundle.appendingPathComponent("Contents")
            try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "org.example.parcours-witness"],
                                               format: .xml, options: 0).write(to: contents.appendingPathComponent("Info.plist"))
            try Self.witness.write(to: bundle.appendingPathComponent("Témoin.txt"))
        case "update":
            try updateOffer()
        case "finish-transfer":
            vm.cloudLibrary.libraryMove = nil
        default: throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func updateOffer() throws {
        let plan = try JSONDecoder().decode(CloudDriveFolders.MovePlan.self, from: Data(
            #"{"source":"Départ fictif","games":1,"bytes":1000,"remote":"fixture","entries":[]}"#.utf8))
        vm.cloudLibrary.libraryMove = .init(id: UUID(), request: .init(plan: plan, destination: "Arrivée fictive"), fraction: 0.4)
        let notes = "## En français\n### En bref\n- Notes fictives.\n### Correctifs\n"
            + (1...24).map { "- Repère \($0) : une ligne des notes de mise à jour fictives." }.joined(separator: "\n")
            + "\n- FIN DES NOTES DE LA SÉANCE."
        let data = try JSONEncoder().encode(FixtureRelease(body: notes))
        guard let release = AppUpdate.parseRelease(data, repository: "oort-nx-fixture/never-publish", successor: nil) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        updater.offer = release
        updater.notesScroll = 0
        updater.offerFocus = .cancel
        updater.oortProbeState(.available(release), runningVersion: "0.6.3")
    }

    private struct FixtureRelease: Encodable {
        var tag_name = "v0.6.4"
        let body: String
        var assets = [Asset()]

        struct Asset: Encodable {
            var name = "Oort-NX-0.6.4.zip"
            var size = 16
            var browser_download_url = "https://github.com/oort-nx-fixture/never-publish/releases/download/v0.6.4/Oort-NX-0.6.4.zip"
            var digest = "sha256:" + String(repeating: "0", count: 64)
        }
    }

    private func snapshot() -> [String: String] {
        let spotlight = vm.spotlight
        let selected = games.first { $0.id == spotlight.selectedGameID }
        let activity = router.activityCenterFocus?.selected
        let activityName: String
        switch activity {
        case .refresh: activityName = "refresh"
        case .result(let id) where id == activityID: activityName = "cloud-failure"
        default: activityName = ""
        }
        let available: Bool
        if case .available = updater.state { available = true } else { available = false }
        return [
            "request": requestID,
            "windowNumber": String(NSApp.keyWindow?.windowNumber ?? 0),
            "profile": shell.profiles.active?.name ?? "",
            "visibleGames": vm.visibleCatalogGames.map(\.name).sorted().joined(separator: "|"),
            "route": String(describing: router.route),
            "notice": vm.settingsNotice?.title ?? "",
            "alert": vm.alertMessage ?? "",
            "noticeFocus": String(describing: vm.settingsNoticeAnswer),
            "permission": String(describing: permissions.state(.notifications)),
            "permissionChecking": String(permissions.checking == .notifications),
            "permissionRequests": String(replies.permissionRequests),
            "settingsFocus": ParcoursFixture.settingsFocus ?? "",
            "selectedGame": selected?.name ?? "",
            "spotlightFocus": String(describing: spotlight.focus),
            "pill": String(spotlight.pillIndex),
            "activityFocus": activityName,
            "menuOpen": String(router.isMenuPresented),
            "refreshRunning": String(vm.libraryRefresh.current?.isRunning == true),
            "resultRow": String(vm.cloudImportResultRow),
            "refreshRequests": String(replies.refreshRequests),
            "removalFocus": ParcoursFixture.removalFocus ?? "",
            "removeRowFocused": String(ParcoursFixture.removeRowFocused),
            "updateOffered": String(updater.offer != nil),
            "updateAvailable": String(available),
            "updateEnabled": String(updater.dialogConfirmEnabled),
            "updateFocus": updater.offerFocus == .cancel ? "later" : "update",
            "scroll": String(updater.notesScroll),
            "scrollEnd": String(updater.notesScrollEnd),
        ]
    }
}
#endif
