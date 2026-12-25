import SwiftUI
import OortLibrary

/// Settings › Controllers and players: one card per connected controller, each with its live drawing, its player
/// and its battery, the keyboard, then the controller settings.
struct SettingsControllersSection: View {
    @ObservedObject var settings: SettingsEditor
    let onActions: ([SettingsRowAction]) -> Void
    let onViewControls: () -> Void
    /// The same screen, on the keyboard.
    var onViewKeys: () -> Void = {}
    var onOpenPlayers: ((Int?) -> Void)?
    var profiles: [LocalProfile] = []
    var activeProfile: LocalProfile?

    @ObservedObject var controller = GameControllerService.shared
    /// Its plan is read after the start: the cards take it when it comes.
    @ObservedObject var lights = ControllerPlayerLights.shared
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @Environment(\.seleneFocusedRowID) private var focusedRowID
    @Environment(\.seleneFocusedButton) private var focusedButton
    /// Cards lit once: identified, or just connected and given their player.
    @State private var lit: Set<String> = []
    @State private var known: Set<String>?
    private var draftDeadzone: Double { settings.settings.launcherChoices.controllerDeadzone ?? controller.legacyDeadzone }
    private var layout: GamepadLayout { .init(settings.settings) }

    /// One card: a controller, or the keyboard when it is a player of its own.
    private struct Card: Identifiable {
        let id: String
        let number: Int?
        let pad: ConnectedController?
    }

    private static let keyboardID = "keyboard"
    private static let addID = "controllerStatus", addRow = "Add a controller", keyboardRow = "Mac keyboard"
    private static func gridRow(_ index: Int) -> String { "controllerCards-\(index)" }

    private var plan: PlayerPlan? { settings.settings.launcherChoices.players ?? lights.plan }
    private var keyboardOwn: Bool { settings.settings.keyboardPlays == .ownPlayer }
    private var mac: MacKeyboardLayout { .current }

    private var cards: [Card] {
        let pads = controller.connectedControllers
        let numbers = ControllerPlayerNumbers.assign(pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) },
                                                     plan: plan, keyboardOwnsPlayerOne: keyboardOwn)
        let padCards = pads.map { Card(id: $0.id, number: numbers[$0.id], pad: $0) }
            .sorted { ($0.number ?? .max) < ($1.number ?? .max) }
        // Alone, or as its own player, the keyboard has a card; with player 1 it is a band under the cards.
        let keyboard = keyboardOwn || pads.isEmpty ? [Card(id: Self.keyboardID, number: 1, pad: nil)] : []
        return keyboard + padCards
    }

    private var size: OortControllerCardSize { .fitting(cards.count) }

    /// The cards row by row; in a two-by-two grid an odd card shares its row with the place to add one.
    private var rows: [[Card]] {
        let all = cards, columns = size.columns
        return stride(from: 0, to: all.count, by: columns).map { Array(all[$0..<min($0 + columns, all.count)]) }
    }

    private var fillsWithAdd: Bool { size == .medium && cards.count.isMultiple(of: 2) == false }
    /// The keyboard on its own takes one of the eight places.
    private var showsAdd: Bool {
        controller.connectedControllers.count + (keyboardOwn ? 1 : 0) < PlayerPlan.maximumPlayers
    }
    private var sharesRowWithAdd: Bool { fillsWithAdd && showsAdd }

    var body: some View {
        OortSettingsGroup {
            VStack(alignment: .trailing, spacing: canvas.u(SeleneTokens.Space.large)) {
                Text(verbatim: countLine)
                    .seleneFont(.badge, .semibold)
                    .foregroundStyle(SeleneTheme.ink60)
                grid
            }
            if showsAdd && !fillsWithAdd { addCard }
            if !keyboardOwn && !controller.connectedControllers.isEmpty { keyboardBand }

            SeleneCycleRow("The keyboard plays",
                           subtitle: "With player 1, or as player 1 on its own: the controllers then start at player 2.",
                           value: settings.settings.keyboardPlays.title, cycle: stepKeyboardPlays)
            SeleneButtonRow("Keys and buttons", subtitle: "Controllers and keyboard, in game", buttonTitle: "Open") {
                onViewControls()
            }

            SettingsSubheading(L10n.text("Library controls"))
            SeleneCycleRow("Controller layout", value: layout.title, cycle: stepLayout)
            SeleneCycleRow("On-screen keyboard", subtitle: "The letters of the keyboard you type on with a controller.",
                           value: MacKeyboardLayout.title(settings.settings.onScreenKeyboard), verbatimValue: true,
                           cycle: stepKeyboard)
            let pad = ConnectedPad(connected: controller.isGamepadConnected, brand: controller.activeBrand)
            SeleneRow("While browsing", subtitle: layout.guide(hasHome: controller.homeAccess.hasHome).filter {
                [.menu, .view, .y, .home].contains($0.prompt)
            }.map { $0.summary(style: settings.settings.buttonNames, pad: pad) }.joined(separator: "   |   "),
                      verbatimSubtitle: true) { EmptyView() }
            if controller.canOpenHomeSettings {
                SeleneButtonRow("Home Button Overrides", subtitle: controller.homeAccess.title,
                                buttonTitle: "Open System Settings", action: controller.openHomeSettings)
            } else {
                SeleneRow("Home Button Overrides", subtitle: controller.homeAccess.title) { EmptyView() }
            }
            OortSliderRow(title: "Stick navigation deadzone", subtitle: "Raise it if a stick drifts and moves on its own.",
                          value: Binding(get: { draftDeadzone }, set: setDeadzone), range: 0.10...0.80, step: 0.01,
                          displayValue: draftDeadzone.formatted(.number.precision(.fractionLength(2)).locale(L10n.context.formatLocale)))

            SettingsSubheading(L10n.text("In game"))
            if let onOpenPlayers {
                SeleneButtonRow("Players", buttonTitle: "Open") { onOpenPlayers(nil) }
            }
            SeleneCycleRow("Home button in games", subtitle: "Auto follows the controller layout.",
                           value: settings.settings.inGameHomeButton.title, cycle: stepHomeButton)
        }
        .animation(Motion.card(reduceMotion), value: cards.map(\.id))
        .onAppear {
            known = Set(cards.map(\.id))
            publishActions()
        }
        .onChange(of: cards.map(\.id)) { _, ids in
            // The screen's moment: a controller that arrives lights once with its player.
            let arrived = Set(ids).subtracting(known ?? [])
            known = Set(ids)
            for id in arrived { light(id) }
            publishActions()
        }
        .onChange(of: settings.settings.keyboardPlays) { publishActions() }
        // A card's action names its player: a new number, from Players or a plan, renews them.
        .onChange(of: cards.map(\.number)) { publishActions() }
        .onChange(of: controller.deadzone) { publishActions() }
        .onChange(of: controller.homeAccess) { publishActions() }
    }

    // MARK: Cards

    private var countLine: String {
        let pads = controller.connectedControllers.count
        if pads >= PlayerPlan.maximumPlayers { return L10n.format("%lld controllers · maximum", [pads], context: localization) }
        // Players, not cards: with every controller on one player, several cards are the same one.
        if keyboardOwn { return L10n.count("%lld players", Set(cards.compactMap(\.number)).count, context: localization) }
        return L10n.count("%lld controllers", pads, context: localization)
    }

    private var grid: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.large)) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack(alignment: .top, spacing: canvas.u(SeleneTokens.Space.large)) {
                    ForEach(Array(row.enumerated()), id: \.element.id) { column, card in
                        cardView(card, focused: focusedRowID == Self.gridRow(index) && focusedButton == column)
                            .transition(reduceMotion ? .opacity
                                        : .opacity.combined(with: .offset(y: canvas.u(SeleneTokens.Space.large))))
                    }
                    if index == rows.count - 1, fillsWithAdd, showsAdd {
                        addCard
                    }
                    // A short last row keeps the columns' width: no card stretches over a free place (T8).
                    ForEach(0..<max(0, size.columns - row.count - (index == rows.count - 1 && fillsWithAdd && showsAdd ? 1 : 0)),
                            id: \.self) { _ in
                        Color.clear.frame(maxWidth: .infinity, maxHeight: 1).accessibilityHidden(true)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .id("selene-row-\(Self.gridRow(index))")
            }
        }
    }

    @ViewBuilder private func cardView(_ card: Card, focused: Bool) -> some View {
        let player = playerName(card.number)
        if let pad = card.pad {
            let kind = ControllerShape.Kind(brand: pad.kind, name: pad.name ?? "")
            OortControllerCard(size: size, number: card.number, power: power(pad), link: pad.transport,
                               model: pad.name ?? L10n.text("Gamepad", context: localization), player: player.name,
                               portrait: player.profile, action: L10n.text("Change player", context: localization),
                               tool: L10n.text("Identify", context: localization), focused: focused,
                               lit: lit.contains(card.id), onAction: { changePlayer(card) }, onTool: { identify(card) }) {
                OortControllerView(live: controller.live(for: pad.id), kind: kind, width: size.drawing)
            }
        } else {
            OortControllerCard(size: size, number: card.number, power: .pluggedIn, model: keyboardTitle, player: player.name,
                               portrait: player.profile, action: L10n.text("Change player", context: localization),
                               tool: L10n.text("Keyboard: Keys", context: localization), focused: focused,
                               lit: lit.contains(card.id), onAction: { changePlayer(card) }, onTool: onViewKeys) {
                OortMacKeyboardDrawing(rows: keyRows, width: size.drawing)
            }
        }
    }

    private var addCard: some View {
        let inGrid = sharesRowWithAdd && focusedRowID == Self.gridRow(rows.count - 1) && focusedButton == rows.last?.count
        return OortAddControllerCard(focused: inGrid || focusedRowID == Self.addRow, fillsPlace: fillsWithAdd) {
            controller.refreshControllers()
        }
            .id("selene-row-\(Self.addRow)")
    }

    private var keyboardBand: some View {
        OortKeyboardBand(rows: keyRows, title: keyboardTitle,
                         detail: Self.keyboardLine(player: playerName(1).name, settings.settings.gameControls, mac: mac,
                                                   context: localization),
                         tool: L10n.text("Keyboard: Keys", context: localization), focused: focusedRowID == Self.keyboardRow,
                         onTool: onViewKeys)
            .id("selene-row-\(Self.keyboardRow)")
    }

    private var keyboardTitle: String { L10n.format("Mac keyboard · %@", [mac.family.title], context: localization) }

    private var keyRows: [[(name: String, plays: Bool)]] { Self.keyRows(settings.settings.gameControls, mac: mac) }

    /// The small keyboard and its line follow the player's own keys, as Keys and buttons shows them.
    static func keyRows(_ controls: GameControls, mac: MacKeyboardLayout) -> [[(name: String, plays: Bool)]] {
        let playing = Set(GameInput.allCases.map(controls.key(for:)))
        return GameKeys.rows.map { row in row.map { (mac.name($0), playing.contains($0)) } }
    }

    static func keyboardLine(player: String, _ controls: GameControls, mac: MacKeyboardLayout, context: AppLocale) -> String {
        func names(_ inputs: [GameInput]) -> String {
            inputs.map { KeysAndButtonsView.keyName(controls.key(for: $0), mac: mac, context: context) }.joined(separator: " ")
        }
        return L10n.format("Plays with player 1 (%@). %@ move, %@ are A and B.",
                           [player, names([.stickUp, .stickLeft, .stickDown, .stickRight]), names([.a, .b])], context: context)
    }

    private func power(_ pad: ConnectedController) -> OortControllerPower {
        pad.status.batteryLevel.map { .battery($0, charging: pad.status.isCharging) } ?? .unknown
    }

    /// The plan's profile at that place; without one, player 1 is who uses Oort now, the others are guests.
    private func playerName(_ number: Int?) -> (name: String, profile: LocalProfile?) {
        guard let profile = Self.profile(number, plan: plan, profiles: profiles, active: activeProfile) else {
            return (L10n.text("Guest", context: localization), nil)
        }
        return (profile.name, profile)
    }

    private static func profile(_ number: Int?, plan: PlayerPlan?, profiles: [LocalProfile], active: LocalProfile?) -> LocalProfile? {
        guard let number else { return nil }
        if let slot = plan?.slot(number) { return slot.profileID.flatMap { id in profiles.first { $0.id == id } } }
        return number == 1 ? active : nil
    }

    /// The controllers of Keys and buttons, numbered and named as the cards here.
    static func gamePads(_ settings: AppSettings, profiles: [LocalProfile], activeProfile: LocalProfile?) -> [KeysAndButtonsView.Pad] {
        let plan = settings.launcherChoices.players ?? ControllerPlayerLights.shared.plan
        return KeysAndButtonsView.Pad.connected(GameControllerService.shared.connectedControllers, plan: plan,
                                                keyboardOwnsPlayerOne: settings.keyboardPlays == .ownPlayer) {
            profile($0, plan: plan, profiles: profiles, active: activeProfile)?.name
        }
    }

    private func changePlayer(_ card: Card) {
        onOpenPlayers?(card.number)
    }

    private func identify(_ card: Card) {
        if card.pad != nil { controller.identify(card.id) }
        light(card.id)
    }

    private func light(_ id: String) {
        lit.insert(id)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(SeleneTokens.Motion.pulse))  // ignored: a cancelled wait only ends the glow early.
            lit.remove(id)
        }
    }

    // MARK: Actions

    private func publishActions() {
        let grid = rows.enumerated().map { index, row -> SettingsRowAction in
            // The place to add one is the last button of its row: Right reaches it.
            let add = index == rows.count - 1 && sharesRowWithAdd
            var buttons: [() -> Void] = row.dropFirst().map { card in { changePlayer(card) } }
            if add { buttons.append { controller.refreshControllers() } }
            return SettingsRowAction(id: Self.gridRow(index), title: Self.gridRow(index),
                              additionalButtons: buttons,
                              buttonIDs: row.map(\.id) + (add ? [Self.addID] : []),
                              alternate: (title: { column in
                                  guard row.indices.contains(column) else { return "Detect" }
                                  return row[column].pad == nil ? "Keyboard: Keys" : "Identify"
                              }, activate: { column in
                                  guard row.indices.contains(column) else { return controller.refreshControllers() }
                                  if row[column].pad == nil { onViewKeys() } else { identify(row[column]) }
                              }),
                              confirmTitle: { row.indices.contains($0) ? "Change player" : "Detect" }) { changePlayer(row[0]) }
        }
        var actions: [SettingsRowAction] = grid
        if showsAdd && !fillsWithAdd {
            actions.append(SettingsRowAction(id: Self.addID, title: Self.addRow, buttonIDs: [Self.addID],
                                             confirmTitle: { _ in "Detect" }) {
                controller.refreshControllers()
            })
        }
        if !keyboardOwn && !controller.connectedControllers.isEmpty {
            actions.append(SettingsRowAction(id: "keyboardKeys", title: Self.keyboardRow, activate: onViewKeys))
        }
        actions.append(.value("keyboardPlays", "The keyboard plays", cycle: stepKeyboardPlays))
        actions.append(SettingsRowAction(id: "layout", title: "Keys and buttons", activate: onViewControls))
        actions.append(.value("controllerLayout", "Controller layout", cycle: stepLayout))
        actions.append(.value("onScreenKeyboard", "On-screen keyboard", cycle: stepKeyboard))
        actions.append(.value("deadzone", "Stick navigation deadzone") { step in
            setDeadzone(min(0.80, max(0.10, (draftDeadzone * 100 + 5 * Double(step)).rounded() / 100)))
        })
        if let onOpenPlayers {
            actions.append(SettingsRowAction(id: "players", title: "Players") { onOpenPlayers(nil) })
        }
        actions.append(.value("inGameHomeButton", "Home button in games", cycle: stepHomeButton))
        if controller.canOpenHomeSettings {
            actions.append(SettingsRowAction(id: "systemHome", title: "Home Button Overrides", activate: controller.openHomeSettings))
        }
        onActions(actions)
    }

    private func setDeadzone(_ value: Double) {
        let unset = settings.store.settings.launcherChoices.controllerDeadzone == nil
        settings.settings.launcherChoices.controllerDeadzone = unset && value == controller.legacyDeadzone ? nil : value
    }

    private func stepHomeButton(_ step: Int) {
        settings.settings.inGameHomeButton = settings.settings.inGameHomeButton.stepped(step)
    }

    private func stepKeyboardPlays(_ step: Int) {
        settings.settings.keyboardPlays = settings.settings.keyboardPlays.stepped(step)
    }

    private func stepKeyboard(_ step: Int) {
        settings.settings.onScreenKeyboard = settings.settings.onScreenKeyboard.stepped(step)
    }

    private func stepLayout(_ step: Int) {
        let layouts = GamepadLayout.allCases
        let index = layouts.firstIndex(of: layout) ?? 0
        settings.settings.launcherChoices.gamepadLayout = layouts[(index + step % layouts.count + layouts.count) % layouts.count].rawValue
    }
}
