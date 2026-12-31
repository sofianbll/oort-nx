#!/usr/bin/env python3
"""« Who is playing with this controller? »: when it opens, what answers it and what it keeps, with made-up controllers.

The shell keeps these decisions in its own view: the probe compiles the shipped declarations in a small view, over the
real controller service with a made-up source. The window is never shown. Captures go to the folder given as argument,
or to OORT_PLAYERS_CAPTURES (CI keeps it as an artifact).
"""
import os
from pathlib import Path
import shutil
import sys
import tempfile

from audit_probe_host import ROOT, run_host
from screen_host import package_name

SHELL = "apps/mac/OortMac/Views/Shell/"
DECISIONS = (
    ("AppShellView.swift", "    var nativeDialogOwnsInput: Bool"),
    ("AppShellView+Input.swift", "    var leavesNoticesRoom: Bool"),
    ("AppShellView+Profiles.swift", "    var controllerQuestionTask: some View"),
    ("AppShellView+Profiles.swift", "    var leavesControllerQuestionRoom: Bool"),
    ("AppShellView+Profiles.swift", "    func askAboutControllers() async"),
    ("AppShellView+Profiles.swift", "    func changePlayer(of card: String"),
    ("AppShellView+Profiles.swift", "    func closeProfile()"),
    ("AppShellView+Profiles.swift", "    func postProfileAction("),
    ("AppShellView+Profiles.swift", "    func profileKey("),
)


def declaration(file, signature):
    source = (ROOT / SHELL / file).read_text(encoding="utf-8")
    start = source.index(signature)
    depth, end = 1, source.index("{", start) + 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


HOST = r'''
import AppKit
import Combine
import CoreText
import SwiftUI
@testable import OortMac
import OortLibrary
@testable import NxnativeAdapter

final class FakeSource: ControllerSource {
    var onEvent: ((ControllerSourceEvent) -> Void)?
    var statuses: [ObjectIdentifier: ControllerStatus] = [:]
    func start() {}
    func stop() {}
    func select(_ id: ObjectIdentifier?) -> Bool { true }
    func status(_ id: ObjectIdentifier) -> ControllerStatus { statuses[id] ?? .init() }
}

/// A made-up controller; its object is the connection.
final class Pad {
    let name: String, brand: GamepadBrand, key: String?, transport: ControllerTransport?, battery: Float?
    init(_ name: String, _ brand: GamepadBrand, key: String?, transport: ControllerTransport? = .bluetooth, battery: Float? = nil) {
        self.name = name; self.brand = brand; self.key = key; self.transport = transport; self.battery = battery
    }
    var id: ObjectIdentifier { ObjectIdentifier(self) }
}

/// What the shell holds.
@MainActor final class ShellState: ObservableObject {
    @Published var profileFlow: ProfileFlow?
    @Published var frontmost = true
    @Published var showsWelcome = false
    @Published var isCloseGameOpen = false
    let viewModel: AppViewModel
    let router = AppRouter()
    let question = ControllerQuestionModel()
    let source = FakeSource()
    let gamepad: GameControllerService
    let profiles: LocalProfileStore
    var plan: PlayerPlan?
    var asks = true
    var keyboardAlone = false
    var failWrite = false
    /// Nobody answered: the plan may keep who uses Oort and the guests, as the cards show them, but no other player.
    var namesNobody: Bool { plan?.slots.values.allSatisfy { $0.profileID == nil || $0.profileID == profiles.active?.id } ?? true }
    /// The app's own, with the plan in the settings: it decides which codes still count when a game starts.
    let library: PlayerPlanLibrary
    var key: ((NSEvent) -> NSEvent?)?

    init(viewModel: AppViewModel, profiles: LocalProfileStore, library: PlayerPlanLibrary) {
        self.viewModel = viewModel
        self.profiles = profiles
        self.library = library
        gamepad = GameControllerService(gcSource: source, hidSource: FakeSource())
        question.source = .init(read: { try await library.load(committed: self.plan) }, write: {
            if self.failWrite { throw CocoaError(.fileWriteNoPermission) }
            self.plan = $0
            _ = try await library.load(committed: $0)
        }, unlock: { id, pin, plan in
            precondition(plan == self.plan, "The code must open the plan that was saved")
            guard let profile = self.profiles.profiles.first(where: { $0.id == id }) else { return false }
            return try await library.authorize(profile, pin: pin, for: plan, committed: self.plan)
        }, profiles: viewModel.controllerQuestionSource.profiles, asks: { self.asks }, keyboardOwnsPlayerOne: { self.keyboardAlone })
    }

    /// What a game that starts now may show of a player.
    func accessAtLaunch(_ number: Int) async throws -> PlayerProfileAccess? {
        let launch = try await library.launchPlan(profiles: profiles.profiles, committed: plan)
        return launch.plan?.slot(number)?.profileAccess(in: profiles.profiles, unlockedProfileIDs: launch.unlocked)
    }

    func connect(_ pad: Pad) {
        source.statuses[pad.id] = .init(batteryLevel: pad.battery)
        source.onEvent?(.connected(ControllerIdentity(id: pad.id, name: pad.name, brand: pad.brand, stableID: pad.key,
                                                      transport: pad.transport)))
    }
    func disconnect(_ pad: Pad) { source.onEvent?(.disconnected(pad.id)) }
    var isAsking: Bool { profileFlow?.page == .controller }
    var profileName: String? {
        if case .profile(let id) = question.focus { profiles.profiles.first { $0.id == id }?.name } else { nil }
    }
}

struct ShellView: View {
    @ObservedObject var state: ShellState
    @ObservedObject var controllerQuestion: ControllerQuestionModel
    @ObservedObject var gamepad: GameControllerService
    @ObservedObject var filePicker = OortFilePickerPresentation.shared
    @ObservedObject var keyboard = OortKeyboardPresentation.shared
    @ObservedObject var nativeMenus = NativeMenuCommands.shared
    var viewModel: AppViewModel { state.viewModel }
    var router: AppRouter { state.router }
    var profileFlow: ProfileFlow? {
        get { state.profileFlow }
        nonmutating set { state.profileFlow = newValue }
    }
    var launcherIsFrontmost: Bool { state.frontmost }
    var showsWelcome: Bool { state.showsWelcome }
    var isCloseGameOpen: Bool { state.isCloseGameOpen }

    var body: some View {
        ZStack {
            SeleneBackdrop().still(true)
            if state.isAsking {
                ControllerQuestionView(model: controllerQuestion, live: { gamepad.live(for: $0) })
            }
        }
        .background { controllerQuestionTask }
        .onAppear {
            state.key = profileKey
            viewModel.askWhoPlays = changePlayer
        }
    }

    // DECISIONS
}

/// An element as VoiceOver meets it. SwiftUI's nodes answer the accessibility selectors without the Swift protocol.
@MainActor struct Spoken {
    let object: NSObject
    private func value(_ key: String) -> Any? {
        object.responds(to: NSSelectorFromString(key)) ? object.value(forKey: key) : nil
    }
    var label: String { (value("accessibilityLabel") as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (value("accessibilityTitle") as? String) ?? "" }
    var value: String { (value("accessibilityValue") as? String) ?? "" }
    var text: String { label.isEmpty ? value : label }
    var isEnabled: Bool { (value("accessibilityEnabled") as? Bool) ?? true }
    var frame: NSRect { (value("accessibilityFrame") as? NSValue)?.rectValue ?? .zero }
    var isButton: Bool { value("accessibilityRole") as? String == NSAccessibility.Role.button.rawValue }
    func press() -> Bool {
        let selector = NSSelectorFromString("accessibilityPerformPress")
        guard isEnabled, object.responds(to: selector) else { return false }
        typealias Press = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(object.method(for: selector), to: Press.self)(object, selector)
    }
    var all: [Spoken] { [self] + ((value("accessibilityChildren") as? [NSObject]) ?? []).flatMap { Spoken(object: $0).all } }
}

@main struct Check {
    static let stage = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PLAYERS_STAGE"]!, isDirectory: true)
    @MainActor static var window: NSWindow!

    @MainActor static func main() async throws {
        assertFixtureHome()
        suppressProbeNotifications()
        let home = AppData.profile.home.resolvingSymlinksInPath()
        let resources = Bundle.main.resourceURL!.resolvingSymlinksInPath()
        precondition(resources == home || resources.path.hasPrefix(home.path + "/"))
        let selene = resources.appendingPathComponent("Selene", isDirectory: true)
        try FileManager.default.createDirectory(at: selene, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: stage.appendingPathComponent("palettes.json"), to: selene.appendingPathComponent("palettes.json"))
        precondition(CTFontManagerRegisterFontsForURL(stage.appendingPathComponent("MaterialIcons.ttf") as CFURL, .process, nil))
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)

        // SwiftUI builds the tree that VoiceOver reads only when an assistive app asks for it.
        (NSApp as NSObject).perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")

        try await checkOpening()
        try await checkAnswers()
        try await checkOnePlayerEach()
        try await checkWholeWay()
        try await checkPlaces()
        try await checkNewProfileRetry()
        checkPortraits()
        try await checkPointer()
        try await checkCaptures()
        print("Controller question: opens for the second controller, waits for games and dialogs, answers to A, B, keys and pointer")
    }

    static let one = Pad("Pro Controller", .nintendoSwitch, key: "hid:one", battery: 0.82)
    static let two = Pad("Xbox Wireless Controller", .xbox, key: "hid:two", battery: 0.57)
    static let three = Pad("DualSense Wireless Controller", .playstation, key: nil, transport: .usb)
    static let reserved = Pad("DualSense Wireless Controller", .playstation, key: "hid:reserved")

    @MainActor static var made = 0
    @MainActor static var folder: URL { AppData.supportRoot.appendingPathComponent("question-\(made)", isDirectory: true) }

    /// Alex uses Oort; Camille and Sam have profiles; Camille's asks for a code.
    @MainActor static func shell(names: [String] = ["Camille", "Sam"], locked: String? = "Camille", size: CGSize = .init(width: 1440, height: 810),
                                 locale: AppLocale = .init(language: .english, region: "US")) throws -> ShellState {
        made += 1
        let data = folder
        try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        settings.settings.checkEngineAtLaunch = false
        settings.settings.refreshLibraryAtLaunch = false
        let profiles = LocalProfileStore(directory: data, settings: settings.settings, name: "Alex")
        for (index, name) in names.enumerated() {
            var profile = LocalProfile(name: name, avatar: 2 + 2 * index, look: profiles.active!.look)
            if name == locked { precondition(profile.setPIN("2468")) }
            precondition(profiles.update(profile))
        }
        let viewModel = AppViewModel(settingsStore: settings, catalog: .init(), repository: .init(store: .init(directory: data)),
                                     localProfiles: profiles)
        let state = ShellState(viewModel: viewModel, profiles: profiles,
                               library: .init(url: data.appendingPathComponent("players.json")))
        // As the shell does with every action of the controllers while the profile layer owns input.
        state.gamepad.onAction = { action in
            if viewModel.profileOwnsInput { NotificationCenter.default.post(name: .nxProfileInput, object: action) }
        }
        L10n.setContext(locale)
        // The screen before must not hear this one's controllers.
        if let old = window?.contentView as? NSHostingView<AnyView> {
            old.rootView = AnyView(EmptyView())
            old.layoutSubtreeIfNeeded()
            window.contentView = nil
        }
        let host = NSHostingView(rootView: AnyView(ShellView(state: state, controllerQuestion: state.question, gamepad: state.gamepad)
            .environment(\.nxAppLocale, locale).environment(\.seleneReduceMotion, true).seleneCanvasRoot()))
        host.frame.size = size
        window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.layoutIfNeeded()
        return state
    }

    @MainActor static func pass(_ seconds: Double = 0.03) async throws {
        try await Task.sleep(for: .seconds(seconds))
        window.contentView?.layoutSubtreeIfNeeded()
        precondition(!window.isVisible)
    }

    /// Up to 20 s on a slow runner; how long it took.
    @MainActor @discardableResult
    static func until(_ what: String, _ done: () -> Bool) async throws -> Duration {
        let start = ContinuousClock.now
        while !done() {
            precondition(ContinuousClock.now - start < .seconds(20), "Never happened: \(what)")
            try await pass(0.01)
        }
        return ContinuousClock.now - start
    }

    /// Long enough for the question to have opened, had it wanted to.
    @MainActor static func staysClosed(_ state: ShellState, _ why: String) async throws {
        try await pass(0.6)
        precondition(!state.isAsking && !state.viewModel.profileOwnsInput, "Asked \(why)")
    }

    @MainActor static func press(_ state: ShellState, _ pad: Pad, _ button: ControllerButton) async throws {
        state.source.onEvent?(.input(pad.id, .button(button, true)))
        state.source.onEvent?(.input(pad.id, .button(button, false)))
        try await pass()
    }

    @MainActor static func key(_ state: ShellState, _ code: UInt16, _ characters: String = "") async throws {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                     characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        precondition(state.key?(event) == nil, "Key \(code) was not taken")
        try await pass()
    }

    @MainActor static func checkOpening() async throws {
        var state = try shell()
        try await pass(0.1)
        state.connect(one)
        try await staysClosed(state, "about the only controller")
        state.connect(two)
        let wait = try await until("the question of the second controller") { state.isAsking }
        precondition(wait < .seconds(1), "The question took \(wait)")
        print("Opened \(wait) after the second controller")
        precondition(state.viewModel.profileOwnsInput && state.question.number == 2 && state.question.pad?.name == two.name)
        precondition(numbers(state) == ["Alex": 1, "Camille": 2, "Sam": 2], "Under each name, their number: \(numbers(state))")
        precondition(state.profileName == "Alex", "Who plays already can take this one")
        state.disconnect(two)
        try await until("the question leaving with its controller") { !state.isAsking }
        precondition(!state.viewModel.profileOwnsInput && state.namesNobody)

        // The setting turned off.
        state.asks = false
        state.connect(two)
        try await staysClosed(state, "with the setting off")
        state.disconnect(two)
        state.asks = true

        // Never over a game, a launch, a dialog, a panel, Settings or another app; it comes on the way back.
        let game = CatalogGame(steam: .init(appID: 2147483000, name: "Sunny Coast"))
        let covers: [(String, () -> Void, () -> Void)] = [
            ("over a game", { state.viewModel.runningGameCount = 1 }, { state.viewModel.runningGameCount = 0 }),
            ("over a starting game", { state.viewModel.launchingGameId = UUID() }, { state.viewModel.launchingGameId = nil }),
            ("over the launch screen", { state.viewModel.launchOverlay = LaunchOverlayState(game: .steam(game)) },
             { state.viewModel.launchOverlay = nil }),
            ("over a dialog", { state.isCloseGameOpen = true }, { state.isCloseGameOpen = false }),
            ("over a message", { state.viewModel.alertMessage = "Synthetic" }, { state.viewModel.alertMessage = nil }),
            ("over the welcome", { state.showsWelcome = true }, { state.showsWelcome = false }),
            ("over the menu", { state.router.isMenuPresented = true }, { state.router.closeMenu() }),
            ("over Settings", { state.router.openSettings(.controllers) }, { state.router.navigate(to: .library) }),
            ("while another app is in front", { state.frontmost = false }, { state.frontmost = true }),
            ("over the profile picker", { state.profileFlow = ProfileFlow(page: .picker); state.viewModel.profileOwnsInput = true },
             { state.profileFlow = nil; state.viewModel.profileOwnsInput = false }),
        ]
        for (name, cover, uncover) in covers {
            cover()
            state.connect(two)
            try await pass(0.6)
            precondition(!state.isAsking, "Asked \(name)")
            uncover()
            let back = try await until("the question after « \(name) »") { state.isAsking }
            precondition(back < .seconds(1), "The question took \(back) after « \(name) »")
            state.disconnect(two)
            try await until("the question leaving") { !state.isAsking }
        }
        // Gone before the game ended: nothing to ask on the way back.
        state.viewModel.runningGameCount = 1
        state.connect(two)
        try await pass(0.1)
        state.disconnect(two)
        state.viewModel.runningGameCount = 0
        try await staysClosed(state, "about a controller that left")

        // One player who knows it gets it back without a question; two do not.
        state = try shell()
        try await ask(state)
        let sam = state.profiles.profiles.first { $0.name == "Sam" }!
        let shown = state.gamepad.connectedControllers[1]
        let known = ConnectedPlayerController(id: shown.id, stableID: shown.stableID, modelKey: shown.modelKey)
        state.question.choose(.profile(sam.id))
        try await until("Sam's answer") { !state.isAsking }
        precondition(state.profiles.profiles(knowing: known).map(\.id) == [sam.id], "Sam's profile remembers the controller")
        state.disconnect(two)
        state.plan = nil
        state.connect(two)
        try await until("Sam's controller coming back") { state.plan?.slot(2)?.profileID == sam.id }
        try await staysClosed(state, "about a controller only Sam knows")
    }

    @MainActor static func ask(_ state: ShellState) async throws {
        try await pass(0.1)
        state.connect(one)
        state.connect(two)
        try await until("the question") { state.isAsking }
        try await pass(0.05)
    }

    @MainActor static func checkAnswers() async throws {
        // B on either controller: later. Nothing is kept, and the next connection asks again.
        var state = try shell()
        try await ask(state)
        try await press(state, two, .b)
        precondition(!state.isAsking && state.namesNobody && !state.viewModel.profileOwnsInput)
        try await staysClosed(state, "again without a new connection")
        state.disconnect(two)
        state.connect(two)
        try await until("the question at the next connection") { state.isAsking }

        // Right, right, then A: Guest and New profile are at the end.
        try await press(state, two, .left)
        precondition(state.profileName == "Alex")
        try await press(state, two, .right)
        try await press(state, two, .right)
        precondition(state.profileName == "Sam")
        try await press(state, two, .a)
        try await until("Sam's answer") { !state.isAsking }
        let sam = state.profiles.profiles.first { $0.name == "Sam" }!
        precondition(state.plan?.slot(2)?.profileID == sam.id && state.plan?.slot(2)?.controller?.stableID != nil)
        precondition(state.profiles.active?.name == "Alex", "The question never changes who uses Oort")

        // The keyboard: arrows, Return and Esc; a locked profile asks for its code first.
        state = try shell()
        try await ask(state)
        try await key(state, 124)
        try await key(state, 36, "\r")
        precondition(state.question.isUnlocking && state.isAsking && state.namesNobody, "A locked profile asks for its code")
        try await key(state, 53)
        precondition(!state.question.isUnlocking && state.isAsking, "Esc in the code goes back to the question")
        try await key(state, 36, "\r")
        precondition(state.question.submitPIN("1234") == "Incorrect code." && state.namesNobody)
        precondition(state.question.submitPIN("2468") == nil)
        try await until("Camille's answer") { !state.isAsking }
        let camille = state.profiles.profiles.first { $0.name == "Camille" }!
        precondition(state.plan?.slot(2)?.profileID == camille.id && camille.isLocked)
        precondition(camille.knownControllers?.count == 1, "The code lets Camille's profile remember the controller")
        let access = try await state.accessAtLaunch(2)
        precondition(access == .ready(camille), "The code must still count when the game starts: \(access.map { "\($0)".prefix(8) } ?? "nil")")
        state = try shell()
        try await ask(state)
        for _ in 0..<4 { try await key(state, 124) }
        precondition(state.question.focus == .guest)
        try await key(state, 49, " ")
        try await until("the guest's answer") { !state.isAsking }
        precondition(state.namesNobody && state.profiles.profiles.allSatisfy { $0.knownControllers?.isEmpty != false }, "A guest keeps nothing")
        state = try shell()
        try await ask(state)
        try await key(state, 53)
        precondition(!state.isAsking && state.namesNobody, "Esc: later")

        // A new player: the name only, then the controller is theirs.
        state = try shell()
        try await ask(state)
        state.question.choose(.newProfile)
        try await pass()
        guard case .create(var draft) = state.question.step else { fatalError("New profile asks for a name") }
        state.question.back()
        precondition(state.question.step == .choose && state.isAsking)
        state.question.choose(.newProfile)
        draft.name = "Nour"
        precondition(state.question.create(draft))
        try await until("Nour's answer") { !state.isAsking }
        precondition(state.plan?.slot(2)?.profileID == draft.id && state.profiles.active?.name == "Alex")

        // The same with nothing but the new player's controller: New profile, two letters, Done.
        OortKeyboardPresentation.shared.layoutChoice = .azerty
        state = try shell()
        try await ask(state)
        for button in [ControllerButton.right, .right, .right, .a] { try await press(state, two, button) }
        guard case .create(let shown) = state.question.step else { fatalError("The controller reaches New profile") }
        for button in [ControllerButton.menu, .a, .right, .a] { try await press(state, two, button) }
        precondition(state.isAsking && state.profiles.profiles.count == 3, "A profile needs a name, and Done")
        for button in [ControllerButton.down, .down, .down, .right, .right, .right, .right, .a] { try await press(state, two, button) }
        try await until("the new player's answer") { !state.isAsking }
        let created = state.profiles.profiles.last!
        precondition(created.id == shown.id && created.name == "az" && created.avatar == shown.avatar, "Created \(created.name)")
        precondition(state.plan?.slot(2)?.profileID == created.id && created.knownControllers?.count == 1)

        // A controller that falls asleep leaves its card, and the name typed on it.
        state = try shell()
        try await ask(state)
        state.question.choose(.newProfile)
        try await pass(0.1)
        func buttons() -> [String] { Spoken(object: window.contentView!).all.filter(\.isButton).map(\.label) }
        precondition(buttons().contains("Done") && !buttons().contains("Cancel"), "The card is one screen: \(buttons())")
        try await press(state, two, .a)
        state.disconnect(two)
        try await pass(0.1)
        precondition(buttons().contains("Done") && !buttons().contains("Cancel"), "The card must stay: \(buttons())")
        NotificationCenter.default.post(name: .nxProfileInput, object: GamepadAction.menu)
        try await until("the profile of the controller that left") { !state.isAsking }
        precondition(state.profiles.profiles.last?.name == "a" && state.namesNobody)

        // Not saved: the question stays, and says so.
        state = try shell(locked: nil)
        try await ask(state)
        state.failWrite = true
        try await press(state, two, .right)
        try await press(state, two, .a)
        try await until("the failure") { state.question.message != nil }
        precondition(state.isAsking && state.namesNobody && state.profiles.profiles.allSatisfy { $0.knownControllers?.isEmpty != false })
        state.failWrite = false
        try await press(state, two, .a)
        try await until("the second try") { !state.isAsking }
        precondition(state.plan?.slot(2)?.profileID != nil)
    }

    /// The number each name shows.
    @MainActor static func numbers(_ state: ShellState) -> [String: Int] {
        Dictionary(uniqueKeysWithValues: state.profiles.profiles.compactMap { profile in
            state.question.number(of: .profile(profile.id)).map { (profile.name, $0) }
        })
    }

    /// Who holds each connected controller, as Settings, Players and the launch say it.
    @MainActor static func seats(_ state: ShellState) -> [String: String] {
        let pads = state.gamepad.connectedControllers.map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        let seats = ControllerSeat.all(pads, plan: state.plan, profiles: state.profiles.profiles, active: state.profiles.active,
                                       keyboardOwnsPlayerOne: state.keyboardAlone)
        let given = seats.compactMap(\.number)
        precondition(Set(given).count == given.count, "A number twice: \(seats)")
        return Dictionary(uniqueKeysWithValues: seats.map { seat in
            let pad = pads.first { $0.id == seat.id }!
            let holder = switch seat.holder {
            case .profile(let profile): "\(seat.number!) \(profile.name)"
            case .guest: "\(seat.number!) guest"
            case .nobody: "nobody"
            }
            return (pad.stableID ?? pad.id, holder)
        })
    }

    @MainActor static func answer(_ state: ShellState, _ name: String) async throws {
        state.question.choose(.profile(state.profiles.profiles.first { $0.name == name }!.id))
        try await until("\(name)'s answer") { !state.isAsking }
    }

    /// « Change player », as the shell opens it.
    @MainActor static func change(_ state: ShellState, _ id: String, from source: ControllerQuestionModel.Source? = nil) async throws {
        state.viewModel.askWhoPlays!(id, source ?? state.question.source!)
        try await until("Change player") { state.isAsking }
        precondition(state.viewModel.profileOwnsInput && state.question.asked == id)
        try await pass(0.05)
    }

    // MARK: From the controller to the game

    /// Git that proves everything an engine commit is asked for: this game can show the names.
    struct EngineHistory: CommandRunning {
        func run(_ executable: URL, _ arguments: [String], environment: [String: String]?,
                 currentDirectory: URL?) throws -> CommandResult { .init(status: 0, stdout: "", stderr: "") }
    }

    /// An invented Switch game whose program knows the options about its players. It is never opened.
    @MainActor static func switchGame(_ app: AppViewModel) async throws -> PortedGame {
        let url = folder.appendingPathComponent("Solar Garden.app", isDirectory: true), title = "0100000000001000"
        let host = HomeMenu.hostExecutable(in: url)
        try FileManager.default.createDirectory(at: host.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("\0DM_PAD_PRESS_TO_JOIN\0DM_PAD_MERGE\0DM_NICK\0".utf8).write(to: host)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleIdentifier": "local.fixture.solar-garden", "CFBundlePackageType": "APPL",
                                                              "DMTitleID": title, "DMCommit": "123abcd"], format: .xml, options: 0)
            .write(to: url.appendingPathComponent("Contents/Info.plist"))
        app.setup.nxnativePath = folder.path
        AppViewModel.playerEngineProofs[folder.path] = EngineAncestry(runner: EngineHistory(), engineFolder: folder)
        await AppViewModel.warmPlayerEngines([url], path: folder.path)
        return PortedGame(name: "Solar Garden", url: url, platform: .macApp, sizeBytes: 1_000, modificationDate: .now, titleId: title)
    }

    /// A page of the app over the shell, on a window of its own that is never shown.
    @MainActor static func page(_ view: some View) -> NSWindow {
        let host = NSHostingView(rootView: AnyView(view.environment(\.seleneReduceMotion, true).seleneCanvasRoot()))
        host.frame.size = CGSize(width: 1440, height: 2400)
        let page = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        page.isReleasedWhenClosed = false
        page.contentView = host
        page.layoutIfNeeded()
        return page
    }

    /// Who plays with each controller in Settings › Controllers and in Players, read on their real cards: one same answer.
    @MainActor static func says(_ expected: [String], settings: NSWindow, players: NSWindow, _ when: String) async throws {
        func read(_ window: NSWindow) -> [Spoken] {
            window.contentView!.layoutSubtreeIfNeeded()
            return Spoken(object: window.contentView!).all
        }
        let models = [one.name, two.name]
        func number(_ title: String) -> String { title.hasPrefix("Player ") ? String(title.dropFirst(7)) : "–" }
        // Settings: « Player 1, Xbox Wireless Controller, Alex ». Players: « Player 1 », then « Alex, Xbox…, 57% ».
        func cards() -> [[String]] {
            [read(settings).map { $0.label.components(separatedBy: ", ") }.filter { $0.count > 1 && models.contains($0[$0.count - 2]) }
                .map { "\(number($0[0])) \($0.last!) · \($0[$0.count - 2])" },
             read(players).filter { card in card.isButton && models.contains { card.value.contains($0) } }.map { card in
                 let words = [card.label] + card.value.components(separatedBy: ", ")
                 let model = words.first(where: models.contains)!
                 return "\(number(card.label)) \(card.label.hasPrefix("Player ") ? words[1] : card.label) · \(model)"
             }]
        }
        let deadline = ContinuousClock.now + .seconds(20)
        while cards() != [expected, expected], ContinuousClock.now < deadline { try await pass(0.02) }
        precondition(cards() == [expected, expected], "\(when): Settings and Players say \(cards())")
    }

    /// Play, up to the launcher: the lines of the card before the game, and what the game receives about its players.
    @MainActor static func plays(_ app: AppViewModel, _ game: PortedGame) async throws -> (card: [String]?, game: [String: String]) {
        var answered = false, shown: PlayerPlan?, card: [String]?
        precondition(app.showsPlayers(before: game) { refusal, plan, _ in
            precondition(refusal == nil)
            (answered, shown) = (true, plan)
        })
        try await until("the card before the game") { answered || app.launchCard != nil }
        if let model = app.launchCard as? PlayersBeforePlayModel {
            card = model.lines.map { "\($0.number) \($0.profile?.name ?? "Guest") · \($0.pad.name ?? "")" }
            model.handle(.confirm)
        }
        precondition(answered && app.launchCard == nil)
        let players = await app.preparePlayers(for: game, titleID: game.titleId!, environment: ["DM_NETWORK": "offline"], shown: shown)
        players.discardPortraits()
        return (card, players.additions.filter { !$0.key.hasSuffix("_IMAGE") })
    }

    /// From a second controller that lights up to what the game receives: every screen gives the same number and the same
    /// name. The app's own plan and the shipped views; « Change player » goes through the shell, from Players and Settings.
    @MainActor static func checkWholeWay() async throws {
        let mine = "1 Alex · \(two.name)", put = "– Nobody · \(one.name)"
        let friends = ["1 Alex · \(one.name)", "2 Camille · \(two.name)"]
        for iChooseMyself in [true, false] {
            let state = try shell(names: ["Camille"], locked: nil), app = state.viewModel, store = app.settingsStore!
            state.question.source = app.controllerQuestionSource
            app.connectedControllers = { state.gamepad.connectedControllers }
            // The players of the last run, in the same file.
            try await app.savePlayerPlan(PlayerPlan(mode: .inOrder))
            let game = try await switchGame(app)
            let editor = SettingsEditor(store)
            store.beginDraft(fields: SettingsDraftFields.fields(profiles: state.profiles, languages: [], editor: editor))
            let settings = page(SettingsControllersSection(
                settings: editor, onActions: { _ in }, onViewControls: {}, onChangePlayer: { app.changePlayer(of: $0, in: editor) },
                onEveryControllerIsPlayerOne: { app.setEveryControllerIsPlayerOne($0, in: editor) },
                profiles: state.profiles.profiles, activeProfile: state.profiles.active, controller: state.gamepad))
            let model = PlayersScreenModel(source: app.playersSource(in: nil), askWhoPlays: { app.changePlayer(of: $0, in: nil) })
            let watch = state.gamepad.$connectedControllers.sink { model.update($0) }
            defer { watch.cancel() }
            let players = page(PlayersScreen(model: model, onClose: {}, live: { state.gamepad.live(for: $0) }))
            /// A on the card that says that name.
            func press(_ name: String, in page: NSWindow) {
                let card = Spoken(object: page.contentView!).all.first { $0.isButton && "\($0.label), \($0.value)".contains(name) }
                precondition(card?.press() == true, "No card says \(name)")
            }

            try await ask(state)
            try await answer(state, iChooseMyself ? "Alex" : "Camille")
            await model.load()
            try await says(iChooseMyself ? [mine, put] : friends, settings: settings, players: players, "After the question")
            if iChooseMyself {
                var play = try await plays(app, game)
                precondition(play.card == nil && play.game == ["DM_PAD_PRESS_TO_JOIN": "1", "DM_NICK": "Alex"], "One player: \(play)")

                // Change player in Players, on the controller I put down: Camille takes it.
                press("Nobody", in: players)
                try await until("the question from Players") { state.isAsking }
                precondition(state.question.pad?.name == one.name)
                try await answer(state, "Camille")
                await model.load()
                try await says([mine, "2 Camille · \(one.name)"], settings: settings, players: players, "Camille takes it in Players")
                play = try await plays(app, game)
                precondition(play.card == [mine, "2 Camille · \(one.name)"], "The card: \(play.card ?? [])")
                precondition(play.game == ["DM_PAD_PRESS_TO_JOIN": "1", "DM_NICK": "Alex", "DM_USER_2_NAME": "Camille"], "\(play.game)")
                continue
            }
            var play = try await plays(app, game)
            precondition(play.card == friends, "The card: \(play.card ?? [])")
            precondition(play.game == ["DM_PAD_PRESS_TO_JOIN": "1", "DM_NICK": "Alex", "DM_USER_2_NAME": "Camille"], "\(play.game)")

            // Change player in Settings, on Camille's card: it waits for Save.
            press("Camille", in: settings)
            try await until("the question from Settings") { state.isAsking }
            precondition(state.question.pad?.name == two.name && state.profileName == "Camille", "Who holds it now is offered")
            try await answer(state, "Alex")
            let saved = try await app.readPlayerPlan()
            precondition(saved?.slot(2)?.profileID == state.profiles.profiles[1].id && store.draft?.hasChanges == true, "Only Save writes it")
            try store.commitDraft()
            await model.load()
            try await says([mine, put], settings: settings, players: players, "I take it in Settings, then Save")

            // The switch: every card, no question before the game, and one player in it.
            app.setEveryControllerIsPlayerOne(true, in: editor)
            try await until("the switch") { editor.settings.launcherChoices.players?.everyControllerIsPlayerOne == true }
            try store.commitDraft()
            await model.load()
            try await says(["1 Alex · \(one.name)", mine], settings: settings, players: players, "All controllers on player 1")
            play = try await plays(app, game)
            precondition(play.card == nil && play.game == ["DM_PAD_MERGE": "1", "DM_NICK": "Alex"], "All on player 1: \(play)")
        }

        // Players as Settings and a game's options open it asks the shell too.
        let state = try shell(), input = Notification.Name("WholeWayPlayers")
        var asked: [String] = []
        try await pass(0.1)
        state.viewModel.askWhoPlays = { id, _ in asked.append(id) }
        let screen = page(state.viewModel.playersScreen(input: input, canHandleInput: { true }, onClose: {}))
        try await until("Players asking the shell") {
            screen.contentView?.layoutSubtreeIfNeeded()
            NotificationCenter.default.post(name: input, object: GamepadAction.confirm)
            return !asked.isEmpty
        }
        screen.contentView = nil
        print("Whole way: Settings, Players, the card and the game name the same players")
    }

    /// One controller, one player.
    @MainActor static func checkOnePlayerEach() async throws {
        // I choose myself: this controller is player 1, the other one is nobody's.
        var state = try shell(locked: nil)
        try await ask(state)
        try await press(state, two, .a)
        try await until("Alex's answer") { !state.isAsking }
        precondition(seats(state) == ["hid:two": "1 Alex", "hid:one": "nobody"], "\(seats(state))")

        // Nobody's controller comes back: Oort asks, offers Alex, and Later changes nothing.
        var before = state.plan
        state.disconnect(one)
        try await pass(0.1)
        state.connect(one)
        try await until("the question about nobody's controller") { state.isAsking }
        precondition(state.question.pad?.name == one.name && state.profileName == "Alex")
        precondition(numbers(state) == ["Alex": 1, "Camille": 2, "Sam": 2], "\(numbers(state))")
        try await press(state, one, .b)
        precondition(!state.isAsking && state.plan == before, "Later must change nothing")
        precondition(seats(state) == ["hid:two": "1 Alex", "hid:one": "nobody"], "\(seats(state))")

        // The Pro Controller alone plays for Alex, without a question. Then the Xbox lights up: who plays goes on.
        state.disconnect(two)
        try await staysClosed(state, "about the only controller")
        precondition(seats(state) == ["hid:one": "1 Alex"], "\(seats(state))")
        state.connect(two)
        try await until("the question about Alex's other controller") { state.isAsking }
        precondition(state.question.pad?.name == two.name && state.profileName == "Alex")
        precondition(seats(state) == ["hid:one": "1 Alex", "hid:two": "nobody"], "\(seats(state))")
        try await press(state, two, .b)
        precondition(seats(state) == ["hid:one": "1 Alex", "hid:two": "nobody"], "Later must change nothing: \(seats(state))")

        // I choose Camille: she is player 2, I do not move. She then takes another one, and stays player 2.
        state = try shell(locked: nil)
        try await ask(state)
        try await answer(state, "Camille")
        precondition(seats(state) == ["hid:one": "1 Alex", "hid:two": "2 Camille"], "\(seats(state))")
        state.connect(reserved)
        try await until("the question of the third controller") { state.isAsking }
        precondition(numbers(state) == ["Alex": 1, "Camille": 2, "Sam": 3], "\(numbers(state))")
        try await answer(state, "Camille")
        precondition(seats(state) == ["hid:one": "1 Alex", "hid:reserved": "2 Camille", "hid:two": "nobody"], "\(seats(state))")

        // Change player opens it for any controller, whatever the setting. Player 2 takes player 1's: the name says 1 first.
        state.asks = false
        try await change(state, state.gamepad.connectedControllers.first { $0.stableID == one.key }!.id)
        precondition(state.profileName == "Alex", "Who holds it now is offered")
        precondition(!spoken().contains { $0.hasPrefix("To stop asking") }, "Change player cannot be turned off")
        precondition(numbers(state)["Camille"] == 1, "\(numbers(state))")
        try await answer(state, "Camille")
        precondition(seats(state) == ["hid:one": "1 Camille", "hid:reserved": "nobody", "hid:two": "nobody"], "\(seats(state))")
        let missing = await state.question.ask(about: "gone")
        precondition(!missing && state.question.asked == nil)

        // From a draft: the draft changes, not what is saved.
        before = state.plan
        var draft = state.plan
        var source = state.question.source!
        source.read = { draft }
        source.write = { draft = $0 }
        try await change(state, state.gamepad.connectedControllers.first { $0.stableID == two.key }!.id, from: source)
        try await answer(state, "Sam")
        precondition(state.plan == before && draft?.slots.values.contains { $0.profileID == state.profiles.profiles[2].id } == true)

        // The keyboard on its own.
        state = try shell(locked: nil)
        state.keyboardAlone = true
        try await pass(0.1)
        state.connect(one)
        try await change(state, ControllerQuestionModel.keyboardID)
        precondition(spoken().contains("Who is playing on the keyboard?") && state.profileName == "Alex", "\(spoken())")
        precondition(numbers(state) == ["Alex": 1, "Camille": 1, "Sam": 1])
        state.connect(three)
        try await pass(0.1)
        precondition(state.isAsking, "A controller that comes does not close the keyboard's question")
        try await answer(state, "Camille")
        precondition(PlayerPlan.profile(at: 1, in: state.plan, profiles: state.profiles.profiles, active: state.profiles.active)?.name == "Camille")

        // A deleted profile knew it: asked about, like a new one.
        state = try shell(locked: nil)
        try await ask(state)
        try await answer(state, "Sam")
        state.disconnect(two)
        precondition(state.profiles.remove(state.profiles.profiles.first { $0.name == "Sam" }!.id))
        state.connect(two)
        try await until("the question after Sam was deleted") { state.isAsking }
        precondition(state.profileName == "Alex" && numbers(state) == ["Alex": 1, "Camille": 2], "\(numbers(state))")
        try await answer(state, "Camille")
        precondition(seats(state) == ["hid:one": "1 Alex", "hid:two": "2 Camille"], "\(seats(state))")

        // Two of the same model that macOS does not tell apart.
        state = try shell(locked: nil)
        try await pass(0.1)
        state.connect(three)
        state.connect(twin)
        try await until("the question about the twin") { state.isAsking }
        try await answer(state, "Camille")
        precondition(Set(seats(state).values) == ["1 Alex", "2 Camille"], "\(seats(state))")

        // Eight controllers, eight players; a ninth can only replace one that plays.
        state = try shell(names: party, locked: nil)
        try await pass(0.1)
        state.connect(many[0])
        for (index, name) in party.enumerated() {
            state.connect(many[index + 1])
            try await until("the question of controller \(index + 2)") { state.isAsking }
            precondition(numbers(state)[name] == index + 2, "\(name): \(numbers(state))")
            try await answer(state, name)
        }
        precondition(Set(seats(state).values) == Set((["Alex"] + party).enumerated().map { "\($0 + 1) \($1)" }), "\(seats(state))")
        state.connect(ninth)
        try await until("the question of the ninth controller") { state.isAsking }
        precondition(!state.question.isFree(.guest) && !state.question.isFree(.newProfile), "No ninth player")
        try await answer(state, "Alex")
        precondition(seats(state)["hid:ninth"] == "1 Alex" && seats(state)["hid:many0"] == "nobody", "\(seats(state))")
    }

    static let twin = Pad("DualSense Wireless Controller", .playstation, key: nil, transport: .usb)
    static let ninth = Pad("Xbox Wireless Controller", .xbox, key: "hid:ninth", battery: 0.4)
    static let party = ["Camille", "Sam", "Nour", "Maxime", "Lou", "Inès", "Noé"]
    static let many = (0..<8).map {
        Pad($0 == 0 ? "Pro Controller" : "Xbox Wireless Controller", $0 == 0 ? .nintendoSwitch : .xbox, key: "hid:many\($0)", battery: 0.57)
    }

    @MainActor static func spoken() -> [String] { Spoken(object: window.contentView!).all.map(\.text) }

    /// Others come and go while somebody answers: the question keeps its place, so nobody takes player 1's, and a
    /// player whose controller the plan names keeps theirs.
    @MainActor static func checkPlaces() async throws {
        for (planned, way, arrives) in [(false, "Sam", false), (false, "New profile", false), (true, "Sam", false),
                                        (true, "New profile", false), (true, "Camille's code", false), (true, "New profile", true)] {
            let name = "\(planned ? "with a plan" : "without a plan"), \(way)\(arrives ? ", and a reserved controller connects" : "")"
            let creates = way == "New profile", unlocks = way == "Camille's code"
            let state = try shell(locked: unlocks ? "Camille" : nil)
            let alex = state.profiles.active!, camille = state.profiles.profiles[1], sam = state.profiles.profiles[2]
            try await pass(0.1)
            state.connect(one)
            if planned {
                var plan = PlayerPlan(mode: .inOrder)
                try plan.set(.init(profileID: alex.id, controller: .init(stableID: one.key)), at: 1)
                if arrives { try plan.set(.init(profileID: camille.id, controller: .init(stableID: reserved.key)), at: 2) }
                state.plan = plan
            }
            state.connect(two)
            try await until("the question, \(name)") { state.isAsking }
            precondition(state.question.number == 2)
            let before = state.plan
            var player = sam.id, draft: LocalProfile?
            if creates {
                state.question.choose(.newProfile)
                guard case .create(let new) = state.question.step else { fatalError("New profile asks for a name") }
                (player, draft) = (new.id, new)
                draft?.name = "Nour"
                // The card is on screen, with its number, before the others come and go.
                try await pass(0.1)
            } else if unlocks {
                player = camille.id
                state.question.choose(.profile(camille.id))
            }
            if arrives { state.connect(reserved) }
            state.disconnect(one)
            try await pass(0.1)
            let place = arrives ? 3 : 2
            precondition(state.question.number == place, "Asked about controller \(place), \(name): now \(state.question.number ?? 0)")
            let shown = Spoken(object: window.contentView!).all.map(\.text).filter { $0.hasPrefix("New profile · ") }
            precondition(shown == (creates ? ["New profile · controller \(place)"] : []), "The card shows \(shown), \(name)")
            if let draft { precondition(state.question.create(draft)) }
            else if unlocks { precondition(state.question.submitPIN("2468") == nil) }
            else { state.question.choose(.profile(sam.id)) }
            try await until("the answer, \(name)") { !state.isAsking }
            precondition(state.plan?.slot(place)?.profileID == player, "The player must be number \(place), \(name)")
            for number in 1..<place {
                precondition(state.plan?.slot(number) == before?.slot(number), "Player \(number) must keep their place, \(name)")
            }
        }
    }

    /// The disk refuses the new profile, then takes it: Done must work again, over the same players.
    @MainActor static func checkNewProfileRetry() async throws {
        let state = try shell()
        try await ask(state)
        state.question.choose(.newProfile)
        guard case .create(var draft) = state.question.step else { fatalError("New profile asks for a name") }
        draft.name = "Nour"
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        let refused = state.question.create(draft)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
        precondition(!refused && state.isAsking && state.namesNobody)
        precondition(state.question.profiles.count == 3, "The players must stay after a refused write: \(state.question.profiles.count)")
        let saved = state.question.create(draft)
        precondition(saved, "Done must try again")
        try await pass(0.3)
        precondition(!state.isAsking && state.plan?.slot(2)?.profileID == draft.id, "The new player must hold the controller")
    }

    /// A name macOS does not know draws an empty circle.
    @MainActor static func checkPortraits() {
        let missing = ProfilePortrait.symbols.filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
        precondition(missing.isEmpty, "Portraits without a picture: \(missing)")
    }

    /// A hidden window receives no pointer events. What lies under the pointer is found by a hit test, as a click would,
    /// must be the button drawn there with nothing over it, and is pressed; false when it takes no press.
    @MainActor @discardableResult static func click(_ label: String) async throws -> Bool {
        let host = window.contentView!
        guard let drawn = Spoken(object: host).all.first(where: { $0.isButton && $0.label.contains(label) }) else {
            fatalError("No button \(label): \(Spoken(object: host).all.map(\.label))")
        }
        let point = NSPoint(x: drawn.frame.midX, y: drawn.frame.midY)
        guard let under = (host.accessibilityHitTest(point) as? NSObject).map(Spoken.init), under.isButton, under.label == drawn.label else {
            fatalError("Something covers \(label)")
        }
        let pressed = under.press()
        try await pass(0.1)
        return pressed
    }

    @MainActor static func checkPointer() async throws {
        var state = try shell()
        try await ask(state)
        try await click("Alex")
        try await until("the click on Alex") { !state.isAsking }
        precondition(seats(state) == ["hid:two": "1 Alex", "hid:one": "nobody"], "\(seats(state))")
        state = try shell()
        try await ask(state)
        try await click("Sam")
        try await until("the click on Sam") { !state.isAsking }
        precondition(state.plan?.slot(2)?.profileID == state.profiles.profiles.first { $0.name == "Sam" }?.id)
        state = try shell()
        try await ask(state)
        try await click("Later")
        try await until("the click on Later") { !state.isAsking }
        precondition(state.namesNobody)
    }

    @MainActor static func checkCaptures() async throws {
        let languages: [(AppLanguage, String)] = [(.english, "US"), (.french, "FR"), (.italian, "IT"), (.german, "DE"),
                                                  (.spanish, "ES"), (.portugueseBrazil, "BR"), (.chineseSimplified, "CN")]
        for (language, region) in languages {
            let locale = AppLocale(language: language, region: region), full = language == .english || language == .french
            for (label, size) in [("large", CGSize(width: 1440, height: 810)), ("etroit", .init(width: 800, height: 640))] where full || label == "etroit" {
                let prefix = "\(language.rawValue)-\(label)-e1"
                var state = try shell(names: ["Camille"], size: size, locale: locale)
                try await ask(state)
                try await capture("\(prefix)-01-question")
                guard full else { continue }
                state.question.choose(.profile(state.profiles.profiles.first { $0.name == "Camille" }!.id))
                try await capture("\(prefix)-02-code")
                state.question.back()
                state.question.choose(.newProfile)
                try await capture("\(prefix)-03-nouveau")

                // Every controller on player 1: each name is player 1.
                state = try shell(names: ["Camille", "Sam"], locked: nil, size: size, locale: locale)
                state.plan = PlayerPlan(mode: .merge)
                try await pass(0.1)
                state.connect(one)
                state.connect(two)
                try await pass(0.1)
                try await change(state, state.gamepad.connectedControllers[1].id)
                try await capture("\(prefix)-06-toutes-sur-le-joueur-1")

                state = try shell(names: ["Camille", "Sam", "Nour", "Maximilien-Alexandre", "Lou", "Inès"], size: size, locale: locale)
                try await ask(state)
                state.question.point(at: .guest)
                try await capture("\(prefix)-04-sept-profils")

                // Opened by Change player for a keyboard that plays on its own.
                state = try shell(names: ["Camille"], locked: nil, size: size, locale: locale)
                state.keyboardAlone = true
                try await pass(0.1)
                state.connect(one)
                try await change(state, ControllerQuestionModel.keyboardID)
                try await capture("\(prefix)-cas-2-clavier")
                state.question.choose(.newProfile)
                try await capture("\(prefix)-cas-2-nouveau")

                state = try shell(names: party, locked: nil, size: size, locale: locale)
                state.plan = PlayerPlan(mode: .inOrder)
                for (index, profile) in state.profiles.profiles.dropLast().enumerated() {
                    try state.plan!.set(.init(profileID: profile.id, controller: .init(stableID: many[index].key)), at: index + 1)
                }
                try await pass(0.1)
                for pad in many { state.connect(pad) }
                try await until("the question of the eighth controller") { state.isAsking }
                try await capture("\(prefix)-05-huit-manettes")

                // Opened by Change player, whatever the setting.
                state = try shell(names: ["Camille"], locked: nil, size: size, locale: locale)
                state.asks = false
                try await pass(0.1)
                state.connect(one)
                state.connect(two)
                try await staysClosed(state, "with the setting off")
                try await change(state, state.gamepad.connectedControllers[1].id)
                try await capture("\(prefix)-cas-1-changer-de-joueur")
            }
        }
    }

    /// Once the dialogs have faded in and out.
    @MainActor static func capture(_ name: String) async throws {
        try await pass(0.5)
        let host = window.contentView!
        host.layoutSubtreeIfNeeded()
        precondition(!window.isVisible)
        let size = host.bounds.size
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        host.cacheDisplay(in: host.bounds, to: image)
        try image.representation(using: .png, properties: [:])!.write(to: stage.appendingPathComponent(name + ".png"))
    }
}
'''

if __name__ == "__main__":
    # CI names the folder it keeps as an artifact; by hand, it is the argument.
    output = sys.argv[1] if len(sys.argv) == 2 else os.environ.get("OORT_PLAYERS_CAPTURES")
    output = Path(output).resolve() if output else None
    with tempfile.TemporaryDirectory(prefix="controller-question-", dir="/private/tmp") as stage:
        stage = Path(stage)
        shutil.copyfile(ROOT / "design/Selene/Fonts/MaterialIcons-Regular.ttf", stage / "MaterialIcons.ttf")
        shutil.copyfile(ROOT / "design/Selene/palettes.json", stage / "palettes.json")
        host = HOST.replace("// DECISIONS", "\n".join(declaration(*place) for place in DECISIONS))
        try:
            # No sound, and no controller of this Mac.
            run_host(host, save_model=True, environment={"OORT_HEADLESS_INPUT": "1", "PLAYERS_STAGE": str(stage)},
                     package_name=package_name())
        finally:
            captures = sorted(stage.glob("*.png"))
            if output:
                output.mkdir(parents=True, exist_ok=True)
                for capture in captures:
                    shutil.copyfile(capture, output / capture.name)
        assert len([capture for capture in captures if "-cas-" not in capture.name]) == 29, len(captures)
        print(f"Rendered {len(captures)} captures" + (f": {output}" if output else ""))
