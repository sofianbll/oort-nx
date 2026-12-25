#!/usr/bin/env python3
"""Verify Players input and capture real Selene views with synthetic profiles and pads."""
import os
from pathlib import Path
import shutil
import sys
import tempfile

from audit_probe_host import ROOT, run_host

HOST = r'''
import AppKit
import NxnativeAdapter
import CoreText
import SwiftUI
@testable import OortMac
import OortLibrary

final class PlayersFixtureSource: ControllerSource {
    var onEvent: ((ControllerSourceEvent) -> Void)?
    var preferredID: ObjectIdentifier?
    func start() {}
    func stop() {}
    func select(_ id: ObjectIdentifier?) -> Bool { id != nil }
}

final class HomeSettingsFixture: ControllerHomeSettings {
    var update: ((ControllerHomeAccess) -> Void)?
    var opens = 0
    func observe(_ update: @escaping (ControllerHomeAccess) -> Void) -> () -> Void {
        self.update = update
        return { self.update = nil }
    }
    func open() { opens += 1 }
}

@MainActor final class PlayersFixture {
    var plan: PlayerPlan?
    var presses: ((GameControllerService.AssignmentEvent) -> Void)?
    var identified: [String] = []
    var failRead = false
    var failWrite = false
    var profiles = [
        LocalProfile(name: "Alex", avatar: 2, look: .init(.init())),
        LocalProfile(name: "Camille", avatar: 6, look: .init(.init())),
        LocalProfile(name: "Sam", avatar: 8, look: .init(.init())),
    ]

    init() { precondition(profiles[1].setPIN("2468")) }

    func screen() async -> PlayersScreenModel {
        let model = PlayersScreenModel(session: PlayersScreenSession(), read: {
            if self.failRead { throw CocoaError(.fileReadCorruptFile) }
            return self.plan
        }, write: {
            if self.failWrite { throw CocoaError(.fileWriteNoPermission) }
            self.plan = $0
        }, unlock: { id, pin, plan in
            plan == self.plan && self.profiles.contains { $0.id == id && $0.matchesPIN(pin) }
        }, profiles: { self.profiles }, identify: { self.identified.append($0); return true }, leaseCapture: { action in
            self.presses = action
            return { self.presses = nil }
        })
        await model.load()
        return model
    }
}

@main struct PlayersProbe {
    static let stage = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PLAYERS_STAGE"]!, isDirectory: true)
    static let known = ConnectedController(id: "connection-a", name: "Pro Controller", kind: .nintendoSwitch,
        modelKey: "pro controller", identity: .hardware("opaque-a"),
        status: .init(batteryLevel: 0.82, isCharging: false, canIdentifyWithLights: true))
    static let xbox = ConnectedController(id: "connection-b", name: "Xbox Wireless Controller", kind: .xbox,
        modelKey: "xbox wireless controller", identity: .hardware("opaque-b"), status: .init(batteryLevel: 0.57))
    static let twinA = ConnectedController(id: "twin-a", name: "DualSense", kind: .playstation,
        modelKey: "dualsense", identity: .sameModelCannotTellApart, status: .init(canIdentifyWithRumble: true))
    static let twinB = ConnectedController(id: "twin-b", name: "DualSense", kind: .playstation,
        modelKey: "dualsense", identity: .sameModelCannotTellApart, status: .init())

    @MainActor static func main() async throws {
        assertFixtureHome()
        let homeSettings = HomeSettingsFixture()
        var homeAccess = ControllerHomeAccess.disconnected
        let disconnectedSource = GCControllerSource(homeSettings: homeSettings)
        disconnectedSource.openHomeSettings()
        precondition(homeSettings.opens == 0)
        _ = observeControllerHome(homeSettings, hasHome: false) { homeAccess = $0 }
        precondition(homeAccess == .noHome && homeSettings.update == nil)
        let stop = observeControllerHome(homeSettings, hasHome: true) { homeAccess = $0 }
        precondition(homeAccess == .unavailable)
        homeSettings.update?(.system)
        precondition(homeAccess == .system && !homeAccess.hasHome)
        homeSettings.update?(.launcher)
        precondition(homeAccess.hasHome)
        stop()
        precondition(homeSettings.update == nil)
        if ProcessInfo.processInfo.environment["PLAYERS_PARENTS_ONLY"] == "1" {
            suppressProbeNotifications()
        }
        NSApplication.shared.setActivationPolicy(.prohibited)
        let home = AppData.profile.home.resolvingSymlinksInPath()
        let resources = Bundle.main.resourceURL!.resolvingSymlinksInPath()
        precondition(resources == home || resources.path.hasPrefix(home.path + "/"))
        let selene = resources.appendingPathComponent("Selene", isDirectory: true)
        try FileManager.default.createDirectory(at: selene, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: stage.appendingPathComponent("palettes.json"),
                                         to: selene.appendingPathComponent("palettes.json"))
        let font = stage.appendingPathComponent("MaterialIcons.ttf")
        precondition(CTFontManagerRegisterFontsForURL(font as CFURL, .process, nil))
        if ProcessInfo.processInfo.environment["PLAYERS_PARENTS_ONLY"] == "1" {
            try checkParents()
            try await checkPalettes()
            return
        }
        try await checkInput()
        try await checkGridInput()
        let fixture = PlayersFixture()
        let alex = fixture.profiles[0].id
        let camille = fixture.profiles[1].id
        let sam = fixture.profiles[2].id
        var one = PlayerPlan()
        try one.set(.init(profileID: alex, controller: .init(stableID: known.stableID, modelKey: known.modelKey)), at: 1)
        var four = one
        try four.set(.init(profileID: camille, controller: .init(stableID: xbox.stableID, modelKey: xbox.modelKey)), at: 2)
        try four.set(.init(profileID: sam), at: 3)
        try four.set(.init(), at: 4)
        var twins = one
        try twins.set(.init(controller: .init(modelKey: twinA.modelKey)), at: 2)
        var merged = four
        merged.mode = .merge
        try merged.setMergePlayer(2)
        var old = one
        old.mode = .inOrder
        var eight = four
        for number in 5...8 { try eight.set(.init(), at: number) }
        let sizes: [(String, CGSize)] = [("large", .init(width: 1440, height: 810)),
                                        ("etroit", .init(width: 800, height: 640))]
        let oldNote = "This game's app is too old: rebuild it to keep the order."
        let detailsOnly = ProcessInfo.processInfo.environment["PLAYERS_DETAILS_ONLY"] == "1"
        let languages: [(AppLanguage, String)] = [(.english, "US"), (.french, "FR"), (.italian, "IT"),
            (.german, "DE"), (.spanish, "ES"), (.portugueseBrazil, "BR"), (.chineseSimplified, "CN")]
        for (language, region) in languages {
            let locale = AppLocale(language: language, region: region)
            L10n.setContext(locale)
            for key in ["Empty place", "Choose the destination place.", "Choose a profile for offline or local play.",
                        "Give all controllers", "Free this place", "Press a button on a free controller to join."] {
                precondition((L10n.text(key, context: locale) == key) == (language == .english),
                             "Missing Players copy: \(language.rawValue) \(key)")
            }
            if language != .english && language != .french {
                guard !detailsOnly else { continue }
                fixture.plan = eight
                let model = await fixture.screen()
                model.updatePads([known, xbox])
                model.focus = .player(1)
                try render(PlayersScreen(model: model, onClose: {}),
                           name: "\(language.rawValue)-etroit-17-huit", size: sizes[1].1, locale: locale)
                continue
            }
            for (label, size) in sizes {
                let prefix = "\(language.rawValue)-\(label)"
                let states: [(String, PlayerPlan?, [ConnectedController])] = [
                    ("01-vide", nil, []), ("02-un", one, [known]), ("03-quatre", four, [known, xbox]),
                    ("04-jumelles", twins, [known, twinA, twinB]), ("05-perdue", one, []),
                    ("06-verrouille", four, [known, xbox]), ("07-modes", four, [known, xbox]),
                    ("08-ordre", old, [known]), ("09-rejoindre", one, [known]),
                    ("10-fusion", merged, [known, xbox]), ("11-ancien", old, [known]),
                    ("12-fusion-ancien", merged, [known, xbox]), ("13-appuyer", twins, [known, twinA, twinB]),
                    ("14-cible-fusion", merged, [known, xbox]), ("15-reset", four, [known, xbox]),
                    ("16-actions", four, [known, xbox]),
                    ("17-huit", eight, [known, xbox]),
                ]
                for (name, plan, pads) in states {
                    if detailsOnly && !["02-un", "03-quatre", "13-appuyer"].contains(name) { continue }
                    fixture.plan = plan
                    let model = await fixture.screen()
                    model.updatePads(pads)
                    model.showsGameLimits = ["10-fusion", "12-fusion-ancien", "14-cible-fusion"].contains(name)
                    model.supportsExtendedMerge = model.showsGameLimits && name != "12-fusion-ancien"
                    switch name {
                    case "06-verrouille":
                        model.open(.profiles(2), focus: .profile(camille))
                        model.select(.profile(camille))
                        precondition(model.pin != nil)
                    case "07-modes":
                        model.focus = .mode(.merge)
                    case "08-ordre", "11-ancien":
                        model.focus = .player(1)
                    case "09-rejoindre":
                        model.updatePads([known, xbox])
                        precondition(model.joinController(xbox.id))
                        await settled(model)
                        precondition(model.joinedPlayer == 2)
                    case "13-appuyer":
                        model.open(.player(2), focus: .assign)
                        model.select(.assign)
                        precondition(model.capturePlayer == 2)
                    case "14-cible-fusion":
                        model.focus = .player(6)
                    case "15-reset":
                        model.select(.reset)
                    case "16-actions":
                        model.focus = .player(1)
                    case "17-huit":
                        model.focus = .player(8)
                    default: break
                    }
                    let notes = name == "11-ancien" ? [1: oldNote] : [:]
                    try render(PlayersScreen(model: model, onClose: {}, orderNotes: notes),
                               name: "\(prefix)-\(name)", size: size, locale: locale)
                    model.endCapture()
                }
                if detailsOnly { continue }
                let settings = AppSettingsStore(fileURL: AppData.supportRoot.appendingPathComponent("settings.json"))
                let controller = GameControllerService(gcSource: PlayersFixtureSource(), hidSource: PlayersFixtureSource())
                try render(VStack(alignment: .leading) {
                    Text(verbatim: L10n.text("Controllers")).seleneFont(.screen)
                    SettingsControllersSection(settings: SettingsEditor(settings), onActions: { _ in }, onViewControls: {}, onOpenPlayers: { _ in },
                                               controller: controller)
                }.padding().frame(maxWidth: 700).environment(\.seleneMinimumFont, 12),
                name: "\(prefix)-voisin-manettes", size: size, locale: locale)
            }
        }
        if !detailsOnly { try await captureBeforePlay(fixture, plan: four, languages: languages) }
        try await checkBeforePlay()
        // Last: it makes an app, with its preferences.
        try checkSettingsOpensPlayers()
        try await checkPlayAsksWhoPlays()
    }

    static let powerA = ConnectedController(id: "connection-c", name: "PowerA NANO", kind: .nintendoSwitch,
        modelKey: "powera nano", identity: .hardware("opaque-c"), status: .init())

    /// The card before a game, on fixed controllers. `known` false is a game that keeps no order.
    @MainActor static func beforePlay(_ fixture: PlayersFixture, _ pads: [ConnectedController], keepsOrder: Bool = true,
                                      keyboardOwn: Bool = false,
                                      answer: @escaping (PlayersBeforePlayModel.Answer) -> Void = { _ in }) -> PlayersBeforePlayModel {
        PlayersBeforePlayModel(gameName: "Solar Garden", plan: fixture.plan, keyboardOwnsPlayerOne: keyboardOwn,
                               profiles: fixture.profiles, active: fixture.profiles[0], pads: pads,
                               recognize: { $0.map { .init(id: $0.id, stableID: keepsOrder ? $0.stableID : nil, modelKey: $0.modelKey) } },
                               save: { plan in
                                   if fixture.failWrite { throw CocoaError(.fileWriteNoPermission) }
                                   fixture.plan = plan
                               }, answer: answer)
    }

    @MainActor static func settled(_ model: PlayersBeforePlayModel) async {
        let deadline = ContinuousClock.now + .seconds(20)
        while model.saving && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) } // ignored: only cancellation
        precondition(!model.saving, "The order was still saving after 20 s")
    }

    /// The approved picture's content (three controllers, a guest third), then the states it does not show.
    @MainActor static func captureBeforePlay(_ fixture: PlayersFixture, plan: PlayerPlan,
                                             languages: [(AppLanguage, String)]) async throws {
        var plan = plan
        try plan.set(.init(controller: .init(stableID: powerA.stableID, modelKey: powerA.modelKey)), at: 3)
        plan.remove(at: 4)
        fixture.plan = plan
        let wide = CGSize(width: 1440, height: 810), narrow = CGSize(width: 800, height: 640)
        for (language, region) in languages {
            let locale = AppLocale(language: language, region: region)
            L10n.setContext(locale)
            for key in ["Who plays %@?", "Player 1 leads the game's menus. Press A on a line to change its place.", "Change the order"] {
                precondition((L10n.text(key, context: locale) == key) == (language == .english),
                             "Missing copy: \(language.rawValue) \(key)")
            }
            func shot(_ model: PlayersBeforePlayModel, _ name: String, _ size: CGSize) throws {
                try render(SeleneOverlay(style: .dialog) { PlayersBeforePlayCardView(model: model, live: { _ in ControllerLive() }) },
                           name: "\(language.rawValue)-e5-\(name)", size: size, locale: locale)
            }
            let card = beforePlay(fixture, [known, xbox, powerA])
            if language == .english || language == .french {
                try shot(card, "avant-de-jouer", wide)
                card.handle(.confirm)
                precondition(card.picked == known.id)
                try shot(card, "deplacer", wide)
                card.handle(.cancel)
                let old = beforePlay(fixture, [known, xbox], keepsOrder: false)
                old.handle(.confirm)
                old.handle(.navigateDown)
                old.handle(.confirm)
                precondition(old.message != nil)
                try shot(old, "ordre-refuse", wide)
            }
            try shot(card, "etroit", narrow)
        }
    }

    @MainActor static func checkBeforePlay() async throws {
        let f = PlayersFixture()
        let alex = f.profiles[0], camille = f.profiles[1]
        var answers: [PlayersBeforePlayModel.Answer] = []
        func card(_ pads: [ConnectedController], keepsOrder: Bool = true, keyboardOwn: Bool = false) -> PlayersBeforePlayModel {
            answers = []
            return beforePlay(f, pads, keepsOrder: keepsOrder, keyboardOwn: keyboardOwn) { answers.append($0) }
        }
        func names(_ model: PlayersBeforePlayModel) -> [String?] { model.lines.map { $0.profile?.name } }

        // No plan yet: who uses Oort is player 1, the other is a guest, and Play keeps what is shown without saving it.
        let first = card([known, xbox])
        precondition(first.lines.map(\.number) == [1, 2] && names(first) == ["Alex", nil] && first.focus == .line(known.id))
        first.handle(.menu)
        first.handle(.menu)
        guard case .play(let shown?, let lines)? = answers.first, answers.count == 1 else {
            preconditionFailure("Play must answer once, with the order shown")
        }
        precondition(shown.slot(1)?.controller?.stableID == known.stableID && shown.slot(2)?.controller?.stableID == xbox.stableID)
        precondition(lines.map(\.id) == [known.id, xbox.id] && f.plan == nil)

        // A on a line, then A on its new place: the person goes with their controller, and Players knows it too.
        let traded = card([known, xbox])
        traded.handle(.confirm)
        precondition(traded.picked == known.id)
        traded.handle(.menu)
        precondition(answers.isEmpty, "Play waits for the place")
        traded.handle(.navigateDown)
        traded.handle(.navigateDown)
        precondition(traded.focus == .line(xbox.id), "A line being moved only goes to a line")
        traded.handle(.confirm)
        await settled(traded)
        precondition(traded.lines.map(\.id) == [xbox.id, known.id] && names(traded) == [nil, "Alex"])
        precondition(traded.focus == .line(known.id) && traded.picked == nil)
        precondition(f.plan?.slot(2)?.profileID == alex.id && f.plan?.slot(2)?.controller?.stableID == known.stableID)
        traded.handle(.navigateDown)
        precondition(traded.focus == .play)
        traded.handle(.navigateRight)
        precondition(traded.focus == .change)
        traded.handle(.confirm)
        precondition(traded.picked == known.id, "Change the order moves the last line")
        traded.handle(.cancel)
        precondition(traded.picked == nil && answers.isEmpty, "B leaves the move first")
        traded.handle(.cancel)
        traded.handle(.menu)
        precondition(answers == [.back], "B goes back once; a stale Play cannot launch")

        // Not saved: the lines stay, and the card says so.
        let saved = f.plan
        f.failWrite = true
        let full = card([known, xbox])
        full.perform(.line(xbox.id))
        full.perform(.line(known.id))
        await settled(full)
        precondition(full.message == "The player setup could not be saved." && full.lines.map(\.id) == [xbox.id, known.id] && f.plan == saved)
        f.failWrite = false

        // A game that keeps no order, or controllers nothing tells apart: nothing is promised or saved.
        for model in [card([known, xbox], keepsOrder: false), card([twinA, twinB])] {
            let before = model.lines
            model.perform(.line(before[0].id))
            model.perform(.line(before[1].id))
            precondition(model.message == "The game cannot keep the order for this controller." && !model.saving && model.lines == before)
        }
        precondition(f.plan == saved)

        // The keyboard on its own is player 1: the controllers start at 2.
        f.plan = nil
        precondition(card([known, xbox], keyboardOwn: true).lines.map(\.number) == [2, 3])

        // A controller leaves during the move, then another one joins.
        var plan = PlayerPlan()
        try plan.set(.init(profileID: camille.id, controller: .init(stableID: xbox.stableID, modelKey: xbox.modelKey)), at: 1)
        f.plan = plan
        let live = card([known, xbox])
        precondition(names(live) == ["Camille", nil] && live.focus == .line(xbox.id))
        live.handle(.confirm)
        live.update([known])
        precondition(live.picked == nil && live.focus == .line(known.id) && live.lines.count == 1)
        live.update([known, powerA])
        precondition(live.lines.count == 2)
        print("Before Play: lines, trade, Back, Play once, failed save, unknown order, keyboard and unplugging")
    }

    /// Through the app: nothing with one controller, the players then the buttons with two, in the order chosen.
    @MainActor static func checkPlayAsksWhoPlays() async throws {
        let (vm, _, _, game) = fixtureApp()
        var answers: [(refusal: PlayRefusal?, lines: [PlayersBeforePlayModel.Line]?)] = []
        func ask() -> Bool { vm.showsPlayers(before: game) { refusal, _, lines in answers.append((refusal, lines)) } }
        func waitFor(_ done: () -> Bool) async {
            let deadline = ContinuousClock.now + .seconds(20)
            while !done(), ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) } // ignored: only cancellation
            precondition(done(), "The card before Play did not settle")
        }
        vm.connectedControllers = { [known] }
        precondition(!ask() && vm.launchCard == nil && vm.launchingGameId == nil, "One controller asks nothing")

        vm.connectedControllers = { [known, xbox] }
        precondition(ask() && vm.launchingGameId == game.id, "A second Play waits for the answer")
        await waitFor { vm.launchCard != nil }
        precondition(vm.shellDialogOwnsInput && vm.launchCard is PlayersBeforePlayModel)
        vm.launchCard?.handle(.cancel)
        precondition(answers.count == 1 && answers[0].refusal == .notStarted && vm.launchCard == nil && vm.launchingGameId == nil)

        precondition(ask())
        await waitFor { vm.launchCard != nil }
        vm.launchCard?.handle(.menu)
        precondition(answers.count == 2 && answers[1].refusal == nil && vm.launchCard == nil)
        let lines = answers[1].lines ?? []
        precondition(lines.map(\.id) == [known.id, xbox.id])

        // The buttons card then has its tabs in that order, not the order the controllers connected.
        let reversed = [PlayersBeforePlayModel.Line(number: 1, profile: nil, pad: xbox),
                        PlayersBeforePlayModel.Line(number: 2, profile: lines[0].profile, pad: known)]
        precondition(vm.showsGameButtons(before: .init(nxnative: game), seated: reversed) { _ in })
        guard let buttons = vm.launchCard as? GameButtonsModel else { preconditionFailure("Your buttons did not open") }
        precondition(buttons.tabs.map(\.id) == [xbox.id, known.id] && buttons.tabs[0].player == L10n.text("Guest"))
        buttons.handle(.cancel)

        // With every controller on one player, there is no order to show.
        try await vm.savePlayerPlan(PlayerPlan(mode: .merge))
        precondition(ask())
        await waitFor { answers.count == 3 }
        precondition(answers[2].refusal == nil && answers[2].lines == nil && vm.launchCard == nil)
        print("Before Play: one controller, Back, Play, the buttons after the players, and merged controllers")
    }

    @MainActor static func settled(_ model: PlayersScreenModel) async {
        // Saving finishes off the main actor: wait for it itself, up to 20 s on a slow runner.
        let deadline = ContinuousClock.now + .seconds(20)
        while model.saving && ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        precondition(!model.saving, "The Players plan was still saving after 20 s")
    }

    /// The service hands every controller action to the main queue: a block queued after it runs after them all.
    @MainActor static func mainQueueDrained() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }

    @MainActor static func checkInput() async throws {
        let f = PlayersFixture()
        let m = await f.screen()
        var closed = 0
        let screen = PlayersScreen(model: m, onClose: { closed += 1 })
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: false, keyCode: code)!
            precondition(screen.handleKey(event) == nil)
        }
        // Keep checking the original model contract independent of the grid's navigation.
        func confirm() { if let row = m.focusedRow { m.select(row) } }
        precondition(m.rows == [.modes, .add] && m.focusedRow == .modes)
        m.move(1)
        precondition(m.focusedRow == .add)
        m.move(-1)
        precondition(m.focusedRow == .modes)
        m.move(1)
        precondition(m.focusedRow == .add)
        confirm()
        await settled(m)
        precondition(m.focusedRow == .player(1) && f.plan?.slot(1) == .init())
        m.move(1)
        confirm()
        await settled(m)
        precondition(m.focusedRow == .player(2))
        confirm()
        precondition(m.focusedRow == .profiles)
        m.move(1)
        precondition(m.focusedRow == .assign)
        m.updatePads([twinA, twinB])
        confirm()
        precondition(m.capturePlayer == 2 && m.hasIdenticalPads)
        screen.handleController(.profiles)
        screen.handleController(.cancel)
        precondition(m.capturePlayer == 2 && closed == 0)
        f.presses?(.button(twinB.id))
        await settled(m)
        precondition(m.capturePlayer == nil && m.connectedPad(2)?.id == twinB.id)
        precondition(f.plan?.slot(2)?.controller?.stableID == nil && f.plan?.slot(2)?.controller?.modelKey == twinB.modelKey)
        m.updatePads([twinA])
        precondition(m.resolution.slots[2] == .needsConfirmation([twinA.id]))
        confirm()
        precondition(!m.rows.contains(.identify))
        m.select(.assign)
        f.presses?(.timedOut)
        precondition(m.capturePlayer == nil && m.message != nil)
        m.select(.assign)
        key(53)
        precondition(m.capturePlayer == nil && f.presses == nil)
        m.select(.assign)
        f.presses?(.cancelled)
        precondition(m.capturePlayer == nil)
        m.select(.assign)
        f.presses?(.button(twinA.id))
        await settled(m)
        m.select(.player(2))
        m.select(.identify)
        precondition(f.identified == [twinA.id])
        m.select(.profiles)
        let locked = f.profiles[1]
        m.select(.profile(locked.id))
        precondition(m.pin != nil && m.submitPIN("1234") == "Incorrect code.")
        precondition(m.submitPIN("2468") == nil)
        await settled(m)
        precondition(m.access(for: 2) == .ready(locked))
        m.select(.player(2))
        m.select(.swap)
        m.select(.swapWith(1))
        await settled(m)
        precondition(m.connectedPad(1)?.id == twinA.id && m.access(for: 1) == .locked)
        m.select(.player(2))
        m.select(.remove)
        await settled(m)
        precondition(m.numbers == [1])
        m.select(.modes)
        precondition(m.rows == [.mode(.inOrder), .mode(.pressToJoin), .mode(.merge)])
        m.move(1)
        confirm()
        await settled(m)
        m.showsGameLimits = true
        m.select(.mergeTarget)
        precondition(m.rows == [.target(1)])
        m.supportsExtendedMerge = true
        precondition(m.rows.count == 8)
        m.select(.target(8))
        await settled(m)
        precondition(f.plan?.mergeTarget == 8)
        m.supportsExtendedMerge = false
        precondition(m.mergeTarget == 1 && f.plan?.mergeTarget == 8)
        m.select(.reset)
        precondition(m.confirmsReset && m.resetFocus == .cancel)
        screen.handleController(.confirm)
        precondition(!m.confirmsReset && !m.numbers.isEmpty)
        m.select(.reset)
        key(124)
        precondition(m.resetFocus == .confirm, "Right selects Reset; the question opens on Cancel")
        screen.handleController(.confirm)
        await settled(m)
        precondition(m.numbers.isEmpty && m.plan.mode == .pressToJoin)
        f.failWrite = true
        m.select(.add)
        await settled(m)
        precondition(m.numbers.isEmpty && m.message != nil)
        f.failRead = true
        await m.load()
        precondition(m.rows == [.retry] && m.focusedRow == .retry)
        screen.handleController(.cancel)
        precondition(closed == 1)
        // "Change player" on the third card: the grid waits on place 3, empty, and A gives that one a player, not the
        // first free place.
        let g = PlayersFixture()
        var saved = PlayerPlan()
        try saved.set(.init(profileID: g.profiles[0].id), at: 2)
        g.plan = saved
        let n = await g.screen()
        let third = PlayersScreen(model: n, onClose: {})
        n.pendingFocus = .player(3)
        await n.load()
        precondition(third.gridFocus == .player(3) && n.nextNumber == 1, "Change player left the card's number")
        third.handleController(.confirm)
        precondition(n.page == .profiles(3))
        n.select(.profile(nil))
        await settled(n)
        precondition(n.numbers == [2, 3])
        print("Players: original plan API, capture, twins, identify, PIN, swap, removal, merge and failure handling")
    }

    @MainActor static func checkGridInput() async throws {
        let fixture = PlayersFixture()
        let model = await fixture.screen()
        let view = PlayersScreen(model: model, onClose: { preconditionFailure("The joining press must not close Players") })
        func key(_ code: UInt16, flags: NSEvent.ModifierFlags = []) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: false, keyCode: code)!
            precondition(view.handleKey(event) == nil)
        }
        key(48)
        precondition(view.gridFocus == .mode(.merge))
        key(48, flags: .shift)
        precondition(view.gridFocus == .mode(.pressToJoin))
        key(125)
        precondition(view.gridFocus == .player(2))
        key(123)
        key(36)
        precondition(view.profilePlayer == 1)
        key(124)
        key(36)
        await settled(model)
        precondition(fixture.plan?.slot(1)?.profileID == fixture.profiles[0].id && view.gridFocus == .player(1))

        let gc = PlayersFixtureSource()
        let hid = PlayersFixtureSource()
        let controller = GameControllerService(gcSource: gc, hidSource: hid)
        let first = NSObject(), second = NSObject()
        let firstID = ObjectIdentifier(first), secondID = ObjectIdentifier(second)
        gc.preferredID = firstID
        gc.onEvent?(.connected(.init(id: firstID, name: "Connected GC pad", brand: .xbox)))
        hid.onEvent?(.connected(.init(id: secondID, name: "Connected HID pad", brand: .nintendoSwitch,
                                     stableID: "synthetic-pad")))
        let pads = controller.connectedControllers
        precondition(pads.count == 2)
        model.updatePads(pads)
        var navigated: [GamepadAction] = []
        controller.onAction = { navigated.append($0) }
        let release = controller.watchPlayerJoining(model.joinController)
        defer { release() }
        gc.onEvent?(.input(firstID, .button(.a, true)))
        hid.onEvent?(.buttonPressed(secondID))
        await settled(model)
        precondition(model.connectedPad(1)?.id == pads.first(where: { $0.name == "Connected GC pad" })?.id)
        precondition(model.connectedPad(2)?.id == pads.first(where: { $0.name == "Connected HID pad" })?.id)
        precondition(model.joinedPlayer == 2 && view.gridFocus == .player(1) && navigated.isEmpty)
        gc.onEvent?(.input(firstID, .button(.a, false)))
        gc.onEvent?(.input(firstID, .button(.a, true)))
        await mainQueueDrained()
        precondition(navigated == [.confirm], "A press after joining must reach navigation once, got \(navigated)")

        view.handleController(.secondaryAction)
        precondition(view.isMoving && view.gridFocus == .swapWith(1))
        view.handleController(.navigateDown)
        view.handleController(.confirm)
        await settled(model)
        precondition(fixture.plan?.slot(1) == nil && view.gridFocus == .player(5))
        precondition(model.connectedPad(5)?.name == "Connected GC pad")
        key(16)
        await settled(model)
        precondition(fixture.plan?.slot(5) == nil && fixture.plan?.slot(2) != nil)
        model.focus = .mode(.merge)
        key(36)
        await settled(model)
        precondition(model.plan.mode == .merge && model.mergeTarget == 1)
        model.focus = .player(8)
        key(119)
        precondition(model.mergeTarget == 1)
        model.supportsExtendedMerge = true
        key(119)
        await settled(model)
        precondition(model.mergeTarget == 8 && view.gridFocus == .player(8))
        model.selectMode(.inOrder)
        await settled(model)
        model.focus = .player(6)
        key(119)
        await settled(model)
        precondition(model.plan.mode == .merge && model.mergeTarget == 6, "One card action changes mode and recipient")

        let ambiguous = PlayersFixture()
        var remembered = PlayerPlan()
        try remembered.set(.init(controller: .init(modelKey: twinA.modelKey)), at: 1)
        ambiguous.plan = remembered
        let ambiguousModel = await ambiguous.screen()
        ambiguousModel.updatePads([twinA, twinB])
        precondition(ambiguousModel.joinController(twinB.id))
        await settled(ambiguousModel)
        precondition(ambiguousModel.connectedPad(2)?.id == twinB.id && ambiguousModel.plan.slot(1) == remembered.slot(1))
        precondition(ambiguousModel.resolution.slots[1] == .needsConfirmation([twinA.id]))

        let onlyHID = GameControllerService(gcSource: PlayersFixtureSource(), hidSource: hid)
        hid.onEvent?(.connected(.init(id: secondID, name: "HID only", brand: .generic, stableID: "synthetic-pad")))
        onlyHID.onAction = { navigated.append($0) }
        let stopHID = onlyHID.watchPlayerJoining { _ in true }
        hid.onEvent?(.buttonPressed(secondID))
        hid.onEvent?(.input(secondID, .button(.b, true)))
        await mainQueueDrained()
        precondition(navigated == [.confirm], "HID input after a consumed join must not become Back, got \(navigated)")
        stopHID()
        hid.onEvent?(.input(secondID, .button(.b, true)))
        await mainQueueDrained()
        precondition(navigated == [.confirm, .cancel], "Outside Players, the same HID input is Back, got \(navigated)")
        withExtendedLifetime([first, second]) {}
        print("Players: eight places, horizontal/vertical focus, joining without navigation, moving to an empty place and direct merge target")
    }

    @MainActor static func checkPalettes() async throws {
        let model = await PlayersFixture().screen()
        let locale = AppLocale(language: .french, region: "FR")
        let palettes = ThemeStore.shared.palettes
        precondition(palettes.count > 20 && palettes.contains(where: { $0.mode == .light }))
        let size = CGSize(width: 800, height: 450)
        for palette in palettes {
            ThemeStore.shared.apply(id: palette.id)
            let sample = try [Color.white, Color.black].map { backdrop in
                try withHost(ZStack {
                    backdrop
                    PlayersScreen(model: model, onClose: {})
                }, size: size, locale: locale) { host in
                    let file = palette.mode == .light && backdrop == .white ? "palette-\(palette.id)-clair" : nil
                    let image = try capture(host, file)
                    return Data(bytes: image.bitmapData!, count: image.bytesPerRow * image.pixelsHigh)
                }
            }
            precondition(sample[0] == sample[1], "Players backdrop leaks with palette \(palette.id)")
        }
        ThemeStore.shared.apply(id: SelenePaletteCatalog.defaultID)
        print("Players: identical rendering over white and black with all \(palettes.count) bundled palettes")
    }

    /// Players is really on screen, or not. It says its place for the sounds while it is there; bright pixels alone
    /// would take the screen it opens from for it.
    @MainActor static func confirmPlayers(open: Bool, from parent: String) {
        // Two seconds at most for a window that is never shown.
        for _ in 0..<60 where (SoundEffectService.shared.openPlace == .players) != open {
            RunLoop.main.run(until: Date().addingTimeInterval(0.035))
        }
        precondition((SoundEffectService.shared.openPlace == .players) == open,
                     "Players \(open ? "did not open" : "is open") from \(parent)")
    }

    /// Settings › Controllers › Players, by its row: the page gains and loses rows, so a count of them means nothing.
    @MainActor static func openPlayersFromSettings(_ host: NSView, _ router: AppRouter) throws {
        router.openSettings(.controllers, rowID: "players")
        try capture(host, nil)
        // A controller's card opens Players too: the focus must be on the row.
        precondition(router.settingsRowID == nil, "Settings did not find the Players row")
        confirmPlayers(open: false, from: "Settings, before its row is pressed")
        send(.nxSettingsGamepadAction, .confirm)
        try capture(host, nil)
        confirmPlayers(open: true, from: "Settings")
    }

    @MainActor static func checkSettingsOpensPlayers() throws {
        let locale = AppLocale(language: .english, region: "US")
        L10n.setContext(locale)
        let (vm, settings, router, _) = fixtureApp()
        router.openSettings(.controllers)
        try withHost(SettingsView(initialSection: .controllers, viewModel: vm, settings: settings, router: router,
                                  artwork: ArtworkStore()),
                     size: CGSize(width: 1440, height: 810), locale: locale) { host in
            try openPlayersFromSettings(host, router)
            send(.nxSettingsGamepadAction, .cancel)
            try capture(host, nil)
            confirmPlayers(open: false, from: "Settings, after Back")
        }
        print("Players: Settings opens it and Back leaves it")
        try checkPadUnplugged(vm, settings, router, locale: locale)
    }

    /// The real Settings with eight fake controllers, the last card chosen, then the first controller unplugs: X, which
    /// identifies the chosen card's controller, says which card is chosen.
    @MainActor static func checkPadUnplugged(_ vm: AppViewModel, _ settings: AppSettingsStore, _ router: AppRouter,
                                             locale: AppLocale) throws {
        let service = GameControllerService.shared
        guard let source = Mirror(reflecting: service).children.first(where: { $0.label == "gcSource" })?.value
            as? EmptyControllerSource else { preconditionFailure("The probe reads this Mac's controllers") }
        let pads = (1...8).map { _ in NSObject() }
        for (index, pad) in pads.enumerated() {
            source.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: "Pad \(index + 1)", brand: .xbox)))
        }
        defer { for pad in pads { source.onEvent?(.disconnected(ObjectIdentifier(pad))) } }
        precondition(service.connectedControllers.count == 8)
        router.openSettings(.controllers, rowID: service.connectedControllers[7].id)
        try withHost(SettingsView(initialSection: .controllers, viewModel: vm, settings: settings, router: router,
                                  artwork: ArtworkStore()),
                     size: CGSize(width: 1440, height: 810), locale: locale) { host in
            try capture(host, nil)
            precondition(router.settingsRowID == nil, "Settings did not find the controller's card")
            let last = ObjectIdentifier(pads[7])
            send(.nxSettingsGamepadAction, .secondaryAction)
            precondition(source.identified == [last], "X did not identify the chosen card's controller")
            source.onEvent?(.disconnected(ObjectIdentifier(pads[0])))
            for _ in 0..<4 { try capture(host, nil) }
            send(.nxSettingsGamepadAction, .secondaryAction)
            precondition(source.identified == [last, last], "The choice left its card when another controller unplugged")
        }
        print("Players: a controller unplugs, the chosen card stays chosen")
    }

    @MainActor static func send(_ input: Notification.Name, _ actions: GamepadAction...) {
        for action in actions {
            NotificationCenter.default.post(name: input, object: action)
            RunLoop.main.run(until: Date().addingTimeInterval(0.035))
        }
    }

    /// An app on synthetic data, with one game.
    @MainActor static func fixtureApp() -> (AppViewModel, AppSettingsStore, AppRouter, PortedGame) {
        suppressProbeNotifications()
        let settings = AppSettingsStore(fileURL: AppData.supportRoot.appendingPathComponent("settings.json"))
        settings.settings.checkEngineAtLaunch = false
        settings.settings.refreshLibraryAtLaunch = false
        settings.settings.animatedBackground = false
        let profiles = LocalProfileStore(directory: AppData.supportRoot, settings: settings.settings, name: "Alex")
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)
        AppData.preferences.set(AppData.supportRoot.appendingPathComponent("Apps").path,
                                forKey: AppViewModel.StorageKeys.savedLibraryFolder)
        let game = PortedGame(name: "Sunny Coast", url: AppData.supportRoot.appendingPathComponent("Fixture.app"),
                              platform: .macApp, sizeBytes: 0, modificationDate: .now, titleId: "0100000000000001")
        let vm = AppViewModel(settingsStore: settings,
                              catalog: .init(sources: [.init(integration: .nxnative, isEnabled: true)],
                                             games: [.init(nxnative: game)]),
                              repository: .init(store: .init(directory: AppData.supportRoot)), localProfiles: profiles)
        return (vm, settings, AppRouter(settings: settings), game)
    }

    @MainActor static func checkParents() throws {
        let locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)
        let (vm, settings, router, game) = fixtureApp()
        let artwork = ArtworkStore()
        let size = CGSize(width: 1440, height: 810)
        func wallpaper(_ name: String, _ colors: [[UInt8]]) throws -> (String, URL) {
            let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 68,
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
            for y in 0..<68 {
                let color = colors[(y / 14) % colors.count]
                for x in 0..<120 {
                    let offset = y * image.bytesPerRow + x * 4
                    for channel in 0..<4 { image.bitmapData![offset + channel] = color[channel] }
                }
            }
            let url = stage.appendingPathComponent(name + ".png")
            try image.representation(using: .png, properties: [:])!.write(to: url)
            return (try ThemeStore.shared.importWallpaper(from: url), url)
        }
        let bright = try wallpaper("fixture-sunny", [[87, 193, 230, 255], [255, 223, 122, 255],
                                                       [247, 245, 236, 255], [106, 191, 143, 255]])
        let dark = try wallpaper("fixture-dark", [[0, 0, 0, 255]])
        let gameResources = game.url.appendingPathComponent("Contents/Resources/dm")
        try FileManager.default.createDirectory(at: gameResources, withIntermediateDirectories: true)
        let info = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "local.fixture.players", "DMSettings": []
        ], format: .xml, options: 0)
        try info.write(to: game.url.appendingPathComponent("Contents/Info.plist"))
        try Data("""
                 {"game":"0100000000000001","settings":[
                   {"env":"DM_FPS_HOLD","kind":"toggle","section":"Performance","label":"Hold frames when late",
                    "default":"on","on":"on","off":"off"}
                 ]}
                 """.utf8).write(to: gameResources.appendingPathComponent("launcher.json"))
        let sessions = PlaySessionStore()
        let running = RunningGameMonitor()
        let storeHost = ModStoreHost()
        vm.homeSeen = true
        vm.spotlight.select(.game(game.id))

        for (name, fixture) in [("clair", bright), ("sombre", dark)] {
            settings.settings.settingsWallpaperID = fixture.0
            settings.settings.wallpaperID = fixture.0
            let backdrop = SeleneBackdropStyle(palette: ThemeStore.shared.palette, wallpaperURL: fixture.1,
                                               animated: false, brightness: .bright)
            router.openSettings(.controllers)
            let players = try withHost(SettingsView(initialSection: .controllers, viewModel: vm, settings: settings,
                                                      router: router, artwork: artwork),
                                       size: size, locale: locale, backdrop: backdrop) { host in
                let input = Notification.Name.nxSettingsGamepadAction
                try capture(host, "reglages-\(name)")
                try openPlayersFromSettings(host, router)
                let players = try capture(host, "reglages-\(name)-joueurs")
                confirmForeground(players, from: "Settings")
                send(input, .cancel)
                confirmPlayers(open: false, from: "Settings, after Back")
                if name == "clair" {
                    router.openSettings(.controllers, rowID: "layout")
                    try capture(host, nil)
                    send(input, .confirm)
                    try capture(host, "reglages-clair-disposition")
                    send(input, .cancel)
                }
                return players
            }
            if name == "clair" {
                for (id, label) in [("appLanguage", "langue"), ("appRegion", "region")] {
                    router.openSettings(.startUp, rowID: id)
                    try withHost(SettingsView(initialSection: .startUp, viewModel: vm, settings: settings,
                                              router: router, artwork: artwork),
                                 size: size, locale: locale, backdrop: backdrop) { host in
                        send(.nxSettingsGamepadAction, .confirm)
                        _ = try capture(host, "reglages-clair-\(label)")
                    }
                }
                for (section, label) in [(SettingsSection.profileIdentity, "nom"), (.profileSecurity, "code")] {
                    router.openSettings(section, rowID: section == .profileIdentity ? "profileName" : "profileLock")
                    _ = try withHost(SettingsView(initialSection: section, viewModel: vm, settings: settings,
                                                  router: router, artwork: artwork),
                                     size: size, locale: locale, backdrop: backdrop) { host in
                        send(.nxSettingsGamepadAction, .confirm)
                        try capture(host, "reglages-clair-profil-\(label)")
                    }
                }
                router.openSettings(.apiServices)
                try withHost(SettingsView(initialSection: .apiServices, viewModel: vm, settings: settings,
                                          router: router, artwork: artwork),
                             size: size, locale: locale, backdrop: backdrop) { host in
                    vm.isEditingSteamGridDBKey = true
                    try capture(host, "reglages-clair-steamgriddb")
                    vm.isEditingSteamGridDBKey = false
                    precondition(IGDBSettings.shared.credentials == nil, "The fixture must not load credentials")
                    IGDBSettings.shared.isEditing = true
                    try capture(host, "reglages-clair-igdb")
                    IGDBSettings.shared.isEditing = false
                }
                router.openSettings(.cloudLibrary)
                _ = try withHost(ZStack {
                    SettingsView(initialSection: .cloudLibrary, viewModel: vm, settings: settings, router: router, artwork: artwork)
                        .seleneOverlayOwnership(false)
                    CloudReferenceDialog(viewModel: vm, onClose: {})
                }, size: size, locale: locale, backdrop: backdrop) { host in
                    try capture(host, "reglages-clair-bibliotheque-reference")
                }
                router.openSettings(.cloudSaves)
                try withHost(CloudSavesSettingsFixture(viewModel: vm, settings: settings, router: router, artwork: artwork),
                             size: size, locale: locale, backdrop: backdrop) { host in
                    send(.nxSettingsGamepadAction, .navigateRight, .confirm)
                    // The choice stays in the draft: nothing is written before Save.
                    precondition(vm.settingsNotice == nil)
                    try capture(host, "reglages-clair-sauvegardes-cloud")
                }
            }
            router.navigate(to: .library)
            if name == "clair" {
                for (layout, hasHome, name): (GamepadLayout, Bool, String) in [
                    (.oort, true, "jeu-clair-spotlight"),
                    (.arcane, true, "spotlight-arcane"),
                    (.oort, false, "spotlight-oort-apple"),
                ] {
                    settings.settings.launcherChoices.gamepadLayout = layout.rawValue
                    _ = try withHost(ZStack {
                        SeleneBackdrop().still(true)
                        SpotlightView(viewModel: vm, router: router, settings: settings, playSessions: sessions,
                                      runningGames: running, artwork: artwork, storeHost: storeHost)
                            .environment(\.controllerHomeAvailable, hasHome)
                            .environment(\.seleneButtonNames, .nintendo)
                    }, size: size, locale: locale, backdrop: backdrop) { host in
                        try capture(host, name)
                    }
                }
                settings.settings.launcherChoices.gamepadLayout = GamepadLayout.oort.rawValue
                for (name, tabs, played, menu): (String, [LibraryFilter], LibraryPlayed, Bool) in [
                    ("onglets-4", LibraryFilter.defaultTabs, .any, false),
                    ("onglets-favoris-avant", [.all, .favorites, .installed, .cloud], .any, false),
                    ("onglets-favoris-premier", [.favorites, .all, .installed, .cloud], .any, false),
                    ("onglets-3", [.all, .installed, .cloud], .any, false),
                    ("onglets-6", LibraryFilter.allCases, .any, false),
                    ("onglets-filtre", LibraryFilter.defaultTabs, .notPlayed, false),
                    ("onglets-panneau", LibraryFilter.defaultTabs, .any, true),
                ] {
                    settings.settings.libraryTabs = tabs
                    vm.librarySelection.query.played = played
                    _ = try withHost(ZStack {
                        SeleneBackdrop().still(true)
                        SpotlightView(viewModel: vm, router: menu ? AppRouter(settings: settings) : router, settings: settings, playSessions: sessions,
                                      runningGames: running, artwork: artwork, storeHost: storeHost)
                            .environment(\.controllerHomeAvailable, true)
                            .environment(\.seleneButtonNames, .nintendo)
                    }, size: size, locale: locale, backdrop: backdrop) { host in
                        let input = Notification.Name.nxSpotlightGamepadAction
                        if menu { try capture(host, nil); send(input, .rightStickPress) }
                        try capture(host, name)
                    }
                }
                settings.settings.libraryTabs = LibraryFilter.defaultTabs
                vm.librarySelection.query.played = .any
            }
            vm.gameForSettingsSheet = game
            let options = try withHost(ZStack {
                SeleneBackdrop().still(true)
                SpotlightView(viewModel: vm, router: router, settings: settings, playSessions: sessions,
                              runningGames: running, artwork: artwork, storeHost: storeHost)
                    .blur(radius: SeleneOverlayStyle.options.backdropBlur)
                    .seleneOverlayOwnership(false)
                GameOptionsView(viewModel: vm, game: game, origin: .spotlight, onClose: {}, onShowBuild: {}, onMove: {})
            }, size: size, locale: locale, backdrop: backdrop) { host in
                let input = Notification.Name.nxGameOptionsGamepadAction
                try capture(host, "jeu-\(name)-options")
                // The quick panel opens on Players; All settings is its last row.
                send(input, .confirm)
                let players = try capture(host, "jeu-\(name)-joueurs")
                confirmForeground(players, from: "Game Options")
                confirmPlayers(open: true, from: "Game Options")
                send(input, .cancel)
                if name == "clair" {
                    for _ in 0..<12 { send(input, .navigateDown) }
                    send(input, .confirm)
                    try capture(host, "jeu-clair-tous-les-reglages")
                }
                return players
            }
            vm.gameForSettingsSheet = nil
            if name == "clair" {
                let steam = CatalogGame(steam: .init(appID: 2147483000, name: "Sunny Coast (Steam)"))
                _ = try withHost(ZStack {
                    SeleneBackdrop().still(true)
                    SpotlightView(viewModel: vm, router: router, settings: settings, playSessions: sessions,
                                  runningGames: running, artwork: artwork, storeHost: storeHost)
                        .seleneOverlayOwnership(false)
                    CatalogOptionsView(viewModel: vm, game: steam, origin: .spotlight, onClose: {}, onMove: {})
                }, size: size, locale: locale, backdrop: backdrop) { host in
                    try capture(host, "jeu-clair-options-steam")
                }
                _ = try withHost(ZStack {
                    SeleneBackdrop().still(true)
                    SpotlightView(viewModel: vm, router: router, settings: settings, playSessions: sessions,
                                  runningGames: running, artwork: artwork, storeHost: storeHost)
                        .seleneOverlayOwnership(false)
                    CloudLibraryPanel(viewModel: vm, model: vm.cloudLibrary, game: game)
                }, size: size, locale: locale, backdrop: backdrop) { host in
                    try capture(host, "jeu-clair-bibliotheque-cloud")
                }
            }
            for (parent, image) in [("reglages", players), ("jeu", options)] {
                // Sample unoccupied canvas on both sides, outside the foreground page's content.
                let edge = [(32, 300), (1400, 180), (1400, 620)]
                let pixels = edge.flatMap { x, y in
                    Array(UnsafeBufferPointer(start: image.bitmapData! + y * image.bytesPerRow + x * 4, count: 4))
                }
                if name == "clair" {
                    referencePixels[parent] = pixels
                } else if pixels != referencePixels[parent] {
                    fputs("Players still shows the \(parent) backdrop\n", stderr)
                    leaks = true
                }
            }
        }
        if leaks { exit(1) }
        print("Players: real Controllers and Game Options routes hide both bright and dark backdrops")
    }

    @MainActor static var referencePixels: [String: [UInt8]] = [:]
    @MainActor static var leaks = false

    @MainActor static func confirmForeground(_ image: NSBitmapImageRep, from parent: String) {
        let bytes = image.bitmapData!
        // The title, controls and cards must be present, not merely a full-screen blank scrim.
        for (x, y, width, height) in [(32, 65, 130, 70), (48, 180, 700, 70), (48, 250, 1200, 155)] {
            let bright = (y..<(y + height)).reduce(into: 0) { count, row in
                for column in x..<(x + width) where bytes[row * image.bytesPerRow + column * 4] > 200 {
                    count += 1
                }
            }
            precondition(bright > 100, "Players foreground missing when opened from \(parent)")
        }
    }

    @MainActor static func render<V: View>(_ view: V, name: String, size: CGSize, locale: AppLocale) throws {
        try withHost(ZStack { SeleneBackdrop().still(true); view }, size: size, locale: locale) { host in
            _ = try capture(host, name)
        }
    }

    @MainActor static let sources = CatalogSourcesModel(
        repository: CatalogRepository(store: .init(directory: stage.appendingPathComponent("fixture-sources"))),
        initialConfiguration: .init(integration: .steam)) { _ in }

    @MainActor static func withHost<V: View, Result>(_ view: V, size: CGSize, locale: AppLocale,
        backdrop: SeleneBackdropStyle = .init(), _ inspect: (NSView) throws -> Result) rethrows -> Result {
        let host = NSHostingView(rootView: view.environment(sources).environmentObject(AppUpdater())
            .environment(\.nxAppLocale, locale)
            .environment(\.seleneReduceMotion, true).environment(\.seleneBackdropStyle, backdrop).seleneCanvasRoot())
        host.frame.size = size
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        window.layoutIfNeeded()
        return try inspect(host)
    }

    @MainActor @discardableResult static func capture(_ host: NSView, _ name: String?) throws -> NSBitmapImageRep {
        for _ in 0..<6 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.025))
            host.layoutSubtreeIfNeeded()
        }
        precondition(host.window?.isVisible == false)
        let size = host.bounds.size
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        host.cacheDisplay(in: host.bounds, to: image)
        if let name {
            try image.representation(using: .png, properties: [:])!.write(to: stage.appendingPathComponent(name + ".png"))
        }
        return image
    }
}

/// The shell's usual choice card over the actual Settings row, without starting the shell's services.
struct CloudSavesSettingsFixture: View {
    @ObservedObject var viewModel: AppViewModel
    let settings: AppSettingsStore
    let router: AppRouter
    let artwork: ArtworkStore

    var body: some View {
        SettingsView(initialSection: .cloudSaves, viewModel: viewModel, settings: settings, router: router, artwork: artwork)
            .seleneOverlayOwnership(viewModel.settingsNotice == nil)
                .overlay {
                if let notice = viewModel.settingsNotice {
                    SeleneOverlay(style: .dialog) {
                        SeleneChoiceDialog(title: notice.title, message: notice.message, answers: notice.answers,
                                           focus: $viewModel.settingsNoticeAnswer,
                                           details: notice.choiceDetails, onCancel: { viewModel.settingsNotice = nil }, onAnswer: { _ in })
                    }
                }
            }
    }
}
'''

if __name__ == "__main__":
    args = sys.argv[1:]
    details_only = "--details-only" in args
    parents_only = "--parents-only" in args
    if parents_only:
        args.remove("--parents-only")
        os.environ["PLAYERS_PARENTS_ONLY"] = "1"
    if details_only:
        args.remove("--details-only")
        os.environ["PLAYERS_DETAILS_ONLY"] = "1"
    # CI names the folder it keeps as an artifact; by hand, it is the argument.
    output = args[0] if len(args) == 1 else os.environ.get("OORT_PLAYERS_CAPTURES")
    output = Path(output).resolve() if output else None
    with tempfile.TemporaryDirectory(prefix="players-screen-", dir="/private/tmp") as stage:
        stage = Path(stage)
        shutil.copyfile(ROOT / "design/Selene/Fonts/MaterialIcons-Regular.ttf", stage / "MaterialIcons.ttf")
        shutil.copyfile(ROOT / "design/Selene/palettes.json", stage / "palettes.json")
        os.environ["PLAYERS_STAGE"] = str(stage)
        try:
            # No sound, and no controller of this Mac.
            run_host(HOST, save_model=True, environment={"OORT_HEADLESS_INPUT": "1"})
        finally:
            captures = sorted(p for p in stage.glob("*.png") if not p.name.startswith("fixture-"))
            if output:
                output.mkdir(parents=True, exist_ok=True)
                for capture in captures:
                    shutil.copyfile(capture, output / capture.name)
        assert parents_only or len(captures) == (12 if details_only else 90), len(captures)
        print(f"Rendered {len(captures)} captures" + (f": {output}" if output else ""))
