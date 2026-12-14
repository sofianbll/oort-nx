#if DEBUG
import AppKit
import Foundation
import NxnativeAdapter
import OortLibrary

/// Replaces input/output at the controller-source boundary, never uses GameController or IOKit.
final class ParcoursControllers {
    static let shared = ParcoursControllers()

    final class Source: ControllerSource {
        var onEvent: ((ControllerSourceEvent) -> Void)?
        var devices: [ObjectIdentifier: String] = [:]
        var identified = ""
        var numbers: [String: Int] = [:]
        var refreshes = 0
        var preferredID: ObjectIdentifier? { devices.first { $0.value == "Pro fictive" }?.key }

        func start() {}
        func stop() {}
        func refresh() { refreshes += 1 }
        func status(_ id: ObjectIdentifier) -> ControllerStatus {
            devices[id] == "Xbox fictive"
            ? .init(batteryLevel: 0.57, isCharging: true, canIdentifyWithRumble: true)
            : .init(canIdentifyWithLights: devices[id] == "Pro fictive")
        }
        func identify(_ id: ObjectIdentifier) -> Bool {
            identified = devices[id] ?? ""
            return identified != "Lic Pro Controller"
        }
        func showPlayer(_ id: ObjectIdentifier, _ number: Int?) {
            if let name = devices[id] { numbers[name] = number }
        }
    }

    private final class Handle {}
    private let handles = (0..<8).map { _ in Handle() }
    let gc = Source()
    let hid = Source()
    var previewAncestry: EngineAncestry?
    private var previewOrder = ""

    private var service: GameControllerService { .shared }

    @MainActor func arrange(_ command: String, shell: AppShellState, game: PortedGame) async throws {
        switch command {
        case "pads-settings": shell.router.openSettings(.controllers)
        case "pads-keys": shell.router.openSettings(.controllers, rowID: "keyboardKeys")
        case "pads-keyboard": shell.router.openSettings(.controllers, rowID: "keyboardPlays")
        case "pads-players": shell.router.openSettings(.controllers, rowID: "players")
        case "pads-pro": connect(0, "Pro fictive", .nintendoSwitch, .bluetooth)
        case "pads-xbox": connect(1, "Xbox fictive", .xbox, .usb)
        case "pads-powera": connect(2, "Lic Pro Controller", .nintendoSwitch, .usb, source: hid)
        case "pads-four": connect(3, "DualSense fictive", .playstation, .bluetooth)
        case "pads-eight":
            for index in 4..<8 { connect(index, "Manette fictive \(index + 1)", .xbox, .bluetooth) }
        case "pads-remove-pro":
            gc.onEvent?(.disconnected(ObjectIdentifier(handles[0])))
            gc.devices[ObjectIdentifier(handles[0])] = nil
        case "pads-move-pro":
            let id = ObjectIdentifier(handles[0])
            gc.onEvent?(.input(id, .leftStick(.init(0.4, 0.25))))
            gc.onEvent?(.input(id, .button(.zl, true)))
        case "pads-pull-xbox":
            gc.onEvent?(.trigger(ObjectIdentifier(handles[1]), .zr, 0.55))
        case "pads-game-busy":
            shell.viewModel.runningGameCount = 1
            gc.numbers.removeAll()
        case "pads-game-ended":
            shell.viewModel.runningGameCount = 0
        case "pads-azerty": shell.settings.settings.onScreenKeyboard = .azerty
        case "pads-search": shell.router.isSearchPresented = true
        case "pads-diag-y", "pads-diag-a", "pads-diag-right", "pads-diag-left":
            let buttons: [String: ControllerButton] = [
                "pads-diag-y": .y, "pads-diag-a": .a, "pads-diag-right": .right, "pads-diag-left": .left,
            ]
            guard let button = buttons[command] else { throw CocoaError(.featureUnsupported) }
            let id = ObjectIdentifier(handles[0])
            gc.onEvent?(.input(id, .button(button, true)))
            gc.onEvent?(.input(id, .button(button, false)))
        case "pads-bad-plan":
            let plan = AppData.supportRoot.appendingPathComponent("players.json")
            try Data("{".utf8).write(to: plan, options: .atomic)
        case "pads-preview":
            try await preview(shell: shell, game: game)
        default: throw CocoaError(.fileReadCorruptFile)
        }
    }

    private func connect(_ index: Int, _ name: String, _ brand: GamepadBrand, _ link: ControllerTransport,
                         source: Source? = nil) {
        let source = source ?? gc
        let id = ObjectIdentifier(handles[index])
        source.devices[id] = name
        source.onEvent?(.connected(.init(id: id, name: name, brand: brand, stableID: "fixture-\(index)",
                                        transport: link)))
    }

    private struct KnownEngine: CommandRunning, Sendable {
        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult {
            .init(status: 0, stdout: "", stderr: "")
        }
    }

    @MainActor private func preview(shell: AppShellState, game: PortedGame) async throws {
        let bundle = game.url
        let executable = HomeMenu.hostExecutable(in: bundle)
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: executable)
        let plist = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "org.example.parcours-witness",
            "DMTitleID": game.titleId ?? "",
            "DMCommit": String(repeating: "a", count: 40),
        ], format: .xml, options: 0)
        try plist.write(to: bundle.appendingPathComponent("Contents/Info.plist"))
        var plan = PlayerPlan(mode: .inOrder)
        try plan.set(.init(controller: .init(stableID: "fixture-0", modelKey: "pro fictive")), at: 1)
        shell.settings.settings.launcherChoices.players = plan
        shell.settings.settings.keyboardPlays = .ownPlayer
        previewAncestry = .init(runner: KnownEngine(), engineFolder: bundle)
        let status = await shell.viewModel.playerLaunchStatus(for: game)
        previewOrder = status?.controllerOrder[1] == .incompatibleKeyboardSlot ? "clavier-au-joueur-1" : "autre"
        shell.router.showDetail(game.id)
        shell.viewModel.openGameOptions(game, from: .details)
    }

    @MainActor func snapshot(settings: AppSettingsStore, router: AppRouter) -> [String: String] {
        let pads = service.connectedControllers
        let numbers = ControllerPlayerNumbers.assign(pads.map {
            .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey)
        }, plan: settings.settings.launcherChoices.players, keyboardOwnsPlayerOne: settings.settings.keyboardPlays == .ownPlayer)
        var state = [
            "uptime": String(ProcessInfo.processInfo.systemUptime),
            "keyboardPlays": settings.settings.keyboardPlays.rawValue,
            "keyboardDraft": settings.editingSettings.keyboardPlays.rawValue,
            "settingsDecision": String(router.settingsDecision != nil),
            "searchOpen": String(router.isSearchPresented),
            "keyboardOpen": String(OortKeyboardPresentation.shared.isOpen),
            "textFieldFocused": String((NSApp.keyWindow?.firstResponder as? NSTextView)?.isEditable == true),
            "controllerInHand": String(service.controllerInHand),
            "keyboardText": OortKeyboardPresentation.shared.text,
            "controllerFocus": ParcoursFixture.controllerFocus,
            "playersFocus": ParcoursFixture.playersFocus,
            "padCount": String(pads.count),
            "padIDs": pads.map(\.id).joined(separator: "|"),
            "gcIdentify": gc.identified, "hidIdentify": hid.identified, "refreshes": String(gc.refreshes),
            "previewOrder": previewOrder,
            "keyNames": MacKeyboardLayout.current.names(GameKeys.leftStick, separator: ""),
            "keyboardLayout": OortKeyboardPresentation.shared.layout.title,
        ]
        for pad in pads {
            guard let name = pad.name else { continue }
            let live = service.live(for: pad.id)
            state["left-\(name)"] = String(live.left.x)
            state["button-\(name)"] = String(live.held.contains(.zl))
            state["trigger-\(name)"] = String(live.triggers[.zr] ?? 0)
            state["number-\(name)"] = numbers[pad.id].map(String.init) ?? ""
            state["lights-\(name)"] = gc.numbers[name].map(String.init) ?? ""
        }
        return state
    }
}
#endif
