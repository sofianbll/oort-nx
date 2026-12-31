import SwiftUI
import OortLibrary

/// Settings › Controllers and players: one card per connected controller, each with its live drawing, its player
/// and its battery, the keyboard, then the controller settings.
struct SettingsControllersSection: View {
    @ObservedObject var settings: SettingsEditor
    let onActions: ([SettingsRowAction]) -> Void
    let onViewControls: () -> Void
    var onOpenPlayers: () -> Void = {}
    /// Takes a card's id.
    var onChangePlayer: (String) -> Void = { _ in }
    var onEveryControllerIsPlayerOne: (Bool) -> Void = { _ in }
    var onResetPlayers: () -> Void = {}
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

    private static let addID = "controllerStatus", addRow = "Add a controller", keyboardRow = "Mac keyboard"
    private static func gridRow(_ index: Int) -> String { "controllerCards-\(index)" }

    /// The draft's plan, or the saved one.
    private var plan: PlayerPlan? { settings.settings.launcherChoices.players ?? lights.plan }
    private var keyboardOwn: Bool { settings.settings.keyboardPlays == .ownPlayer }
    private var mac: MacKeyboardLayout { .current }

    /// The keyboard that plays with player 1's controller is a band under the cards.
    private var cards: [PlayerCard] {
        PlayerCard.all(controller.connectedControllers, plan: plan, profiles: profiles, active: activeProfile,
                       keyboardOwnsPlayerOne: keyboardOwn)
    }

    private var size: OortControllerCardSize { .fitting(cards.count) }

    /// The cards row by row; in a two-by-two grid an odd card shares its row with the place to add one.
    private var rows: [[PlayerCard]] {
        let all = cards, columns = size.columns
        return stride(from: 0, to: all.count, by: columns).map { Array(all[$0..<min($0 + columns, all.count)]) }
    }

    private var fillsWithAdd: Bool { size == .medium && cards.count.isMultiple(of: 2) == false }
    private var showsAdd: Bool { !cards.isFull }
    private var sharesRowWithAdd: Bool { fillsWithAdd && showsAdd }

    var body: some View {
        OortSettingsGroup {
            VStack(alignment: .trailing, spacing: canvas.u(SeleneTokens.Space.large)) {
                Text(verbatim: cards.countLine(keyboardOwnsPlayerOne: keyboardOwn, localization))
                    .seleneFont(.badge, .semibold)
                    .foregroundStyle(SeleneTheme.ink60)
                grid
            }
            if showsAdd && !fillsWithAdd { addCard }
            if !keyboardOwn && !controller.connectedControllers.isEmpty { keyboardBand }

            SeleneCycleRow("The keyboard plays",
                           subtitle: "With player 1, or as player 1 on its own: the controllers then start at player 2.",
                           value: settings.settings.keyboardPlays.title, cycle: stepKeyboardPlays)
            SeleneCycleRow("Ask who is playing", value: settings.settings.askWhoIsPlaying.title, cycle: stepAsk)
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
            SeleneButtonRow("Players", buttonTitle: "Open", action: onOpenPlayers)
            SeleneToggleRow("All controllers on player 1", isOn: Binding(get: { everyControllerIsPlayerOne },
                                                                         set: onEveryControllerIsPlayerOne))
            SeleneButtonRow("Reset players", buttonTitle: "Reset", action: onResetPlayers)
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
        .onChange(of: controller.deadzone) { publishActions() }
        .onChange(of: controller.homeAccess) { publishActions() }
    }

    // MARK: Cards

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

    private func cardView(_ card: PlayerCard, focused: Bool) -> some View {
        OortControllerCard(size: size, number: card.number, power: card.power, link: card.pad?.transport,
                           model: card.model(localization), player: card.name(localization),
                           portrait: card.profile, action: L10n.text("Change player", context: localization),
                           tool: L10n.text(card.pad == nil ? "Keyboard: Keys" : "Identify", context: localization), focused: focused,
                           lit: lit.contains(card.id), onAction: { onChangePlayer(card.id) },
                           onTool: { if card.pad == nil { onViewControls() } else { identify(card.id) } }) {
            if let pad = card.pad {
                OortControllerView(live: controller.live(for: pad.id), kind: .init(brand: pad.kind, name: pad.name ?? ""),
                                   width: size.drawing)
            } else {
                OortMacKeyboardDrawing(rows: OortMacKeyboardDrawing.gameKeys, width: size.drawing)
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
        let name = cards.first { $0.number == 1 }?.name(localization) ?? L10n.text("Guest", context: localization)
        return OortKeyboardBand(rows: OortMacKeyboardDrawing.gameKeys,
                                title: L10n.format("Mac keyboard · %@", [mac.family.title], context: localization),
                                detail: L10n.format("Plays with player 1 (%@). %@ move, %@ are A and B.",
                                                    [name, mac.names(GameKeys.leftStick), mac.names([GameKeys.a, GameKeys.b])],
                                                    context: localization),
                                tool: L10n.text("Keyboard: Keys", context: localization), focused: focusedRowID == Self.keyboardRow,
                                onTool: onViewControls)
            .id("selene-row-\(Self.keyboardRow)")
    }

    private var everyControllerIsPlayerOne: Bool { plan?.everyControllerIsPlayerOne == true }

    private func identify(_ id: String) {
        controller.identify(id)
        light(id)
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
            var buttons: [() -> Void] = row.dropFirst().map { card in { onChangePlayer(card.id) } }
            if add { buttons.append { controller.refreshControllers() } }
            return SettingsRowAction(id: Self.gridRow(index), title: Self.gridRow(index),
                              additionalButtons: buttons,
                              buttonIDs: row.map(\.id) + (add ? [Self.addID] : []),
                              alternate: (title: { column in
                                  guard row.indices.contains(column) else { return "Detect" }
                                  return row[column].pad == nil ? "Keyboard: Keys" : "Identify"
                              }, activate: { column in
                                  guard row.indices.contains(column) else { return controller.refreshControllers() }
                                  if row[column].pad == nil { onViewControls() } else { identify(row[column].id) }
                              }),
                              confirmTitle: { row.indices.contains($0) ? "Change player" : "Detect" }) { onChangePlayer(row[0].id) }
        }
        var actions: [SettingsRowAction] = grid
        if showsAdd && !fillsWithAdd {
            actions.append(SettingsRowAction(id: Self.addID, title: Self.addRow, buttonIDs: [Self.addID],
                                             confirmTitle: { _ in "Detect" }) {
                controller.refreshControllers()
            })
        }
        if !keyboardOwn && !controller.connectedControllers.isEmpty {
            actions.append(SettingsRowAction(id: "keyboardKeys", title: Self.keyboardRow, activate: onViewControls))
        }
        actions.append(.value("keyboardPlays", "The keyboard plays", cycle: stepKeyboardPlays))
        actions.append(.value("askWhoIsPlaying", "Ask who is playing", cycle: stepAsk))
        actions.append(SettingsRowAction(id: "layout", title: "Keys and buttons", activate: onViewControls))
        actions.append(.value("controllerLayout", "Controller layout", cycle: stepLayout))
        actions.append(.value("onScreenKeyboard", "On-screen keyboard", cycle: stepKeyboard))
        actions.append(.value("deadzone", "Stick navigation deadzone") { step in
            setDeadzone(min(0.80, max(0.10, (draftDeadzone * 100 + 5 * Double(step)).rounded() / 100)))
        })
        actions.append(SettingsRowAction(id: "players", title: "Players", activate: onOpenPlayers))
        actions.append(SettingsRowAction(id: "everyControllerIsPlayerOne", title: "All controllers on player 1") {
            onEveryControllerIsPlayerOne(!everyControllerIsPlayerOne)
        })
        actions.append(SettingsRowAction(id: "resetPlayers", title: "Reset players", activate: onResetPlayers))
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

    private func stepAsk(_ step: Int) {
        settings.settings.askWhoIsPlaying = settings.settings.askWhoIsPlaying.stepped(step)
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
