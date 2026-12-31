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
    var asked: [String] = []
    var failRead = false
    var keyboardAlone = false
    var profiles: [LocalProfile]
    let store: LocalProfileStore

    init() {
        let folder = AppData.supportRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        store = LocalProfileStore(directory: folder, settings: AppSettings(), name: "Alex")
        var alex = store.active!
        alex.avatar = 2
        for profile in [alex, LocalProfile(name: "Camille", avatar: 6, look: .init(.init())),
                        LocalProfile(name: "Sam", avatar: 8, look: .init(.init()))] { precondition(store.update(profile)) }
        profiles = store.profiles
        precondition(profiles.map(\.name) == ["Alex", "Camille", "Sam"] && store.active?.id == alex.id)
    }

    func screen(_ pads: [ConnectedController] = []) async -> PlayersScreenModel {
        let model = PlayersScreenModel(source: .init(read: {
            if self.failRead { throw CocoaError(.fileReadCorruptFile) }
            return self.plan
        }, write: { _ in preconditionFailure("Players writes nothing: the question does") }, unlock: { _, _, _ in false },
           profiles: { self.store }, asks: { true }, keyboardOwnsPlayerOne: { self.keyboardAlone }),
                                       askWhoPlays: { self.asked.append($0) })
        model.update(pads)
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
    static let dualSense = ConnectedController(id: "connection-d", name: "DualSense Wireless Controller", kind: .playstation,
        modelKey: "dualsense wireless controller", identity: .hardware("opaque-d"), status: .init(batteryLevel: 0.34))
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
        let fixture = PlayersFixture()
        let alex = fixture.profiles[0].id
        let camille = fixture.profiles[1].id
        let sam = fixture.profiles[2].id
        var one = PlayerPlan()
        try one.set(.init(profileID: alex, controller: .init(stableID: known.stableID, modelKey: known.modelKey)), at: 1)
        var four = one
        try four.set(.init(profileID: camille, controller: .init(stableID: xbox.stableID, modelKey: xbox.modelKey)), at: 2)
        // Alex took the DualSense and put the Pro Controller down: it is nobody's.
        let three = [known, xbox, dualSense].map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        let changed = PlayerPlan.taking(three[2], by: alex, among: three, in: four, active: alex)!
        try four.set(.init(profileID: sam), at: 3)
        try four.set(.init(), at: 4)
        var merged = four
        merged.mode = .merge
        let eight = [known, xbox] + (3...8).map {
            ConnectedController(id: "pad-\($0)", name: "DualSense Wireless Controller", kind: .playstation,
                                modelKey: "dualsense wireless controller", identity: .hardware("opaque-\($0)"),
                                status: .init(batteryLevel: 0.1 * Float($0)))
        }
        let sizes: [(String, CGSize)] = [("large", .init(width: 1440, height: 810)),
                                        ("etroit", .init(width: 800, height: 640))]
        let languages: [(AppLanguage, String)] = [(.english, "US"), (.french, "FR"), (.italian, "IT"),
            (.german, "DE"), (.spanish, "ES"), (.portugueseBrazil, "BR"), (.chineseSimplified, "CN")]
        for (language, region) in languages {
            let locale = AppLocale(language: language, region: region)
            L10n.setContext(locale)
            for key in ["Nobody", "Turn on a controller to add a player.", "All controllers on player 1", "Change player"] {
                precondition((L10n.text(key, context: locale) == key) == (language == .english),
                             "Missing Players copy: \(language.rawValue) \(key)")
            }
            if language != .english && language != .french {
                fixture.plan = four
                try render(PlayersScreen(model: await fixture.screen(eight), onClose: {}, live: { _ in ControllerLive() }),
                           name: "\(language.rawValue)-etroit-05-huit", size: sizes[1].1, locale: locale)
                continue
            }
            for (label, size) in sizes {
                let prefix = "\(language.rawValue)-\(label)"
                let states: [(String, PlayerPlan?, [ConnectedController])] = [
                    ("01-aucune", nil, []), ("02-une", one, [known]), ("03-deux", four, [known, xbox]),
                    ("04-personne", changed, [known, xbox, dualSense]), ("05-huit", four, eight),
                    ("06-toutes-joueur-1", merged, [known, xbox]), ("07-illisible", four, [known, xbox]),
                    ("08-clavier-a-part", nil, [known, xbox]), ("09-trois", four, Array(eight.prefix(3))),
                    ("10-quatre", four, Array(eight.prefix(4))), ("11-sept-et-clavier-a-part", nil, Array(eight.prefix(7))),
                ]
                for (name, plan, pads) in states {
                    fixture.plan = plan
                    fixture.failRead = name == "07-illisible"
                    fixture.keyboardAlone = name.hasSuffix("clavier-a-part")
                    try render(PlayersScreen(model: await fixture.screen(pads), onClose: {}, live: { _ in ControllerLive() }),
                               name: "\(prefix)-\(name)", size: size, locale: locale)
                }
                fixture.failRead = false
                fixture.keyboardAlone = false
                let settings = AppSettingsStore(fileURL: AppData.supportRoot.appendingPathComponent("settings.json"))
                let controller = GameControllerService(gcSource: PlayersFixtureSource(), hidSource: PlayersFixtureSource())
                try render(VStack(alignment: .leading) {
                    Text(verbatim: L10n.text("Controllers")).seleneFont(.screen)
                    SettingsControllersSection(settings: SettingsEditor(settings), onActions: { _ in }, onViewControls: {}, controller: controller)
                }.padding().frame(maxWidth: 700).environment(\.seleneMinimumFont, 12),
                name: "\(prefix)-voisin-manettes", size: size, locale: locale)
            }
        }
        try captureBeforePlay(languages: languages)
        // Last: it makes an app, with its preferences.
        try checkSettingsOpensPlayers()
        try await checkPlayerRows()
        try await checkPlayAsksWhoPlays()
    }

    static let powerA = ConnectedController(id: "connection-c", name: "PowerA NANO", kind: .nintendoSwitch,
        modelKey: "powera nano", identity: .hardware("opaque-c"), status: .init())

    /// The card before a game, on fixed controllers. `PlayersBeforePlayModelTests` holds its rules.
    @MainActor static func beforePlay(_ fixture: PlayersFixture, _ pads: [ConnectedController]) -> PlayersBeforePlayModel {
        PlayersBeforePlayModel(gameName: "Solar Garden", plan: fixture.plan, keyboardOwnsPlayerOne: fixture.keyboardAlone,
                               profiles: fixture.profiles, active: fixture.profiles[0], pads: pads, answer: { _ in })
    }

    /// The approved picture's content (two players), then the states it does not show.
    @MainActor static func captureBeforePlay(languages: [(AppLanguage, String)]) throws {
        let fixture = PlayersFixture()
        let alex = fixture.profiles[0]
        var two = PlayerPlan()
        try two.set(.init(profileID: alex.id, controller: .init(stableID: known.stableID)), at: 1)
        try two.set(.init(profileID: fixture.profiles[1].id, controller: .init(stableID: xbox.stableID)), at: 2)
        let wide = CGSize(width: 1440, height: 810), narrow = CGSize(width: 800, height: 640)
        let eight = [known, xbox, powerA] + (4...8).map {
            ConnectedController(id: "pad-\($0)", name: "DualSense", kind: .playstation, modelKey: "dualsense",
                                identity: .hardware("opaque-\($0)"), status: .init(batteryLevel: 0.4))
        }
        for (language, region) in languages {
            let locale = AppLocale(language: language, region: region)
            L10n.setContext(locale)
            for key in ["Who plays %@?", "%@, press a button first in the game to be player 1."] {
                precondition((L10n.text(key, context: locale) == key) == (language == .english),
                             "Missing copy: \(language.rawValue) \(key)")
            }
            func shot(_ model: PlayersBeforePlayModel, _ name: String, _ size: CGSize) throws {
                try render(SeleneOverlay(style: .dialog) { PlayersBeforePlayCardView(model: model, live: { _ in ControllerLive() }) },
                           name: "\(language.rawValue)-e5-\(name)", size: size, locale: locale)
            }
            fixture.plan = two
            if language == .english || language == .french {
                try shot(beforePlay(fixture, [known, xbox]), "deux", wide)
                fixture.keyboardAlone = true
                try shot(beforePlay(fixture, [known, xbox]), "provisoire-cas-4-clavier-joueur-1", wide)
                fixture.keyboardAlone = false
                try shot(beforePlay(fixture, eight), "huit", wide)
                try shot(PlayersBeforePlayModel(gameName: "Solar Garden", plan: two, keyboardOwnsPlayerOne: false, profiles: fixture.profiles,
                                                active: alex, waitsForPress: false, pads: [known, xbox], answer: { _ in }),
                         "provisoire-cas-13-ancienne-version-du-jeu", wide)
                // The last players do not fit: Down brings them.
                let long = beforePlay(fixture, eight)
                try withHost(ZStack {
                    SeleneBackdrop().still(true)
                    SeleneOverlay(style: .dialog) { PlayersBeforePlayCardView(model: long, live: { _ in ControllerLive() }) }
                }, size: wide, locale: locale) { host in
                    let top = try capture(host, nil).tiffRepresentation
                    for _ in 1...3 { long.handle(.navigateDown); try capture(host, nil) }
                    let bottom = try capture(host, "\(language.rawValue)-e5-huit-bas")
                    precondition(bottom.tiffRepresentation != top, "Down must scroll the players")
                }
                fixture.profiles[0].name = "Alexandrine-Maximilienne de La Rochefoucauld"
                try shot(beforePlay(fixture, [known, xbox]), "nom-long", narrow)
                fixture.profiles[0].name = alex.name
                try shot(beforePlay(fixture, [known]), "provisoire-cas-14-un-seul-joueur-restant", wide)
                try shot(beforePlay(fixture, eight), "huit-etroit", narrow)
                try fixture.plan?.set(.init(controller: .init(stableID: known.stableID)), at: 1)
                try shot(beforePlay(fixture, [known, xbox]), "provisoire-cas-7-joueur-1-invite", wide)
                fixture.plan = two
            }
            try shot(beforePlay(fixture, [known, xbox]), "etroit", narrow)
        }
    }

    /// Through the app: nothing with one controller, the players then the buttons with two, in the same order.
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

        // The buttons card then has its tabs in that order, not the order the controllers connected. A controller that is
        // nobody's has no line, so no player's name.
        let reversed = [PlayersBeforePlayModel.Line(number: 1, profile: nil, pad: xbox)]
        precondition(vm.showsGameButtons(before: .init(nxnative: game), seated: reversed) { _ in })
        guard let buttons = vm.launchCard as? GameButtonsModel else { preconditionFailure("Your buttons did not open") }
        precondition(buttons.tabs.map(\.id) == [xbox.id, known.id] && buttons.tabs.map(\.player) == [L10n.text("Guest"), nil])
        buttons.handle(.cancel)

        // Alex put the Xbox controller down: with one player left, there is nobody to tell apart.
        let pads = [known, xbox].map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        let player = UUID()
        let before = PlayerPlan.taking(pads[1], by: player, among: pads, in: nil, active: player)
        try await vm.savePlayerPlan(PlayerPlan.taking(pads[0], by: player, among: pads, in: before, active: player)!)
        precondition(ask())
        await waitFor { answers.count == 3 }
        precondition(answers[2].refusal == nil && answers[2].lines == nil && vm.launchCard == nil)
        answers.removeLast()

        // With every controller on player 1, there is nobody to tell apart either.
        try await vm.savePlayerPlan(PlayerPlan(mode: .merge))
        precondition(ask())
        await waitFor { answers.count == 3 }
        precondition(answers[2].refusal == nil && answers[2].lines == nil && vm.launchCard == nil)
        print("Before Play: one controller, Back, Play, the buttons after the players, and merged controllers")
    }

    /// The keys and the controller on the real view; `PlayersScreenTests` holds the rules of the cards.
    @MainActor static func checkInput() async throws {
        let f = PlayersFixture()
        let m = await f.screen([known, xbox, dualSense])
        var closed = 0
        let screen = PlayersScreen(model: m, onClose: { closed += 1 })
        func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], held: Bool = false) {
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: held, keyCode: code)!
            precondition(screen.handleKey(event) == nil)
        }
        precondition(m.focus == known.id)
        key(48)
        precondition(m.focus == xbox.id, "Tab goes card by card")
        key(48, .shift)
        key(124)
        key(36)
        key(36, held: true)
        precondition(f.asked == [xbox.id], "Return asks once who plays with the chosen controller")
        key(123)
        key(49)
        precondition(f.asked == [xbox.id, known.id])
        screen.handleController(.secondaryAction)
        screen.handleController(.rightStickPress)
        precondition(f.asked.count == 2 && closed == 0, "The old actions of the places are gone")
        f.failRead = true
        await m.load()
        screen.handleController(.confirm)
        f.failRead = false
        let deadline = ContinuousClock.now + .seconds(20)
        while !m.readable, ContinuousClock.now < deadline { screen.handleController(.confirm); try await Task.sleep(for: .milliseconds(5)) }
        precondition(m.readable && f.asked.count == 2, "A on Retry reads the plan again")
        key(53)
        screen.handleController(.cancel)
        precondition(closed == 2)
        print("Players: keys, controller, Change player, Retry and Back")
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

    /// The cards, one of them nobody's, then « All controllers on player 1 » in the real Settings, in French and in English.
    @MainActor static func checkPlayerRows() async throws {
        guard let source = Mirror(reflecting: GameControllerService.shared).children.first(where: { $0.label == "gcSource" })?.value
            as? EmptyControllerSource else { preconditionFailure("The probe reads this Mac's controllers") }
        let pads = [NSObject(), NSObject()]
        for (pad, name) in zip(pads, ["Pro Controller", "Xbox Wireless Controller"]) {
            source.onEvent?(.connected(ControllerIdentity(id: ObjectIdentifier(pad), name: name,
                                                          brand: name.hasPrefix("Pro") ? .nintendoSwitch : .xbox, stableID: name)))
        }
        let connected = GameControllerService.shared.connectedControllers.map {
            ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey)
        }
        defer { for pad in pads { source.onEvent?(.disconnected(ObjectIdentifier(pad))) } }
        for (language, region) in [(AppLanguage.french, "FR"), (.english, "US")] {
            let locale = AppLocale(language: language, region: region), prefix = "\(language.rawValue)-reglages"
            L10n.setContext(locale)
            let (vm, settings, router, _) = fixtureApp()
            func page(_ row: String, _ run: (NSView) async throws -> Void) async throws {
                router.openSettings(.controllers, rowID: row)
                let host = window(SettingsWithNotice(section: .controllers, viewModel: vm, settings: settings, router: router,
                                                     artwork: ArtworkStore()),
                                  size: CGSize(width: 1440, height: 810), locale: locale)
                defer { host.window?.contentView = nil }
                try capture(host, nil)
                try await run(host)
            }
            /// The rows read the saved plan first, then the page follows.
            func settled(_ what: String, _ done: () -> Bool) async throws {
                let deadline = ContinuousClock.now + .seconds(20)
                while !done(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(5)) }
                precondition(done(), what)
            }
            let found = window(ZStack(alignment: .topLeading) {
                SeleneBackdrop().still(true)
                SettingsSearchSection(cloudLibrary: vm.cloudLibrary, supportsNextendo: false, hasProfileAccount: false, onOpenGroup: { _ in },
                                      query: L10n.text("All controllers on player 1"), onActions: { _ in }).padding(40)
            }, size: CGSize(width: 1440, height: 810), locale: locale)
            try capture(found, "\(prefix)-recherche")
            found.window?.contentView = nil
            // Who uses Oort took the second controller: the first one is nobody's.
            let active = vm.localProfiles!.active!.id
            settings.settings.launcherChoices.players = PlayerPlan.taking(connected[1], by: active, among: connected, in: nil, active: active)
            try await page(connected[1].id) { try capture($0, "\(prefix)-cartes") }
            try await page("everyControllerIsPlayerOne") { host in
                try capture(host, "\(prefix)-interrupteur-eteint")
                precondition(settings.draft?.hasChanges == false)
                send(.nxSettingsGamepadAction, .confirm)
                try await settled("A did not turn the switch on") {
                    settings.editingSettings.launcherChoices.players?.everyControllerIsPlayerOne == true
                }
                try capture(host, "\(prefix)-interrupteur-allume")
                send(.nxSettingsGamepadAction, .navigateDown, .confirm)
                try await settled("Reset players did not ask") { vm.settingsNotice != nil }
                try capture(host, "\(prefix)-reinitialiser")
                vm.settingsNotice = nil
                settings.discardDraft()
            }
        }
        print("Players: the cards and the switch of Settings, with a controller")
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
                try withHost(SettingsWithNotice(section: .cloudSaves, viewModel: vm, settings: settings, router: router, artwork: artwork),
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
                    SteamOptionsView(viewModel: vm, game: steam, origin: .spotlight, onClose: {}, onMove: {})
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
        let host = window(view, size: size, locale: locale, backdrop: backdrop)
        defer { host.window?.contentView = nil }
        return try inspect(host)
    }

    /// A window that is never shown, kept while it holds its view.
    @MainActor static var windows: [NSWindow] = []
    @MainActor static func window<V: View>(_ view: V, size: CGSize, locale: AppLocale,
                                           backdrop: SeleneBackdropStyle = .init()) -> NSView {
        let host = NSHostingView(rootView: view.environment(sources).environmentObject(AppUpdater())
            .environment(\.nxAppLocale, locale)
            .environment(\.seleneReduceMotion, true).environment(\.seleneBackdropStyle, backdrop).seleneCanvasRoot())
        host.frame.size = size
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.layoutIfNeeded()
        windows = windows.filter { $0.contentView != nil } + [window]
        return host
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
struct SettingsWithNotice: View {
    let section: SettingsSection
    @ObservedObject var viewModel: AppViewModel
    let settings: AppSettingsStore
    let router: AppRouter
    let artwork: ArtworkStore

    var body: some View {
        SettingsView(initialSection: section, viewModel: viewModel, settings: settings, router: router, artwork: artwork)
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
    parents_only = "--parents-only" in args
    if parents_only:
        args.remove("--parents-only")
        os.environ["PLAYERS_PARENTS_ONLY"] = "1"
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
        assert parents_only or len(captures) >= 64, len(captures)
        print(f"Rendered {len(captures)} captures" + (f": {output}" if output else ""))
