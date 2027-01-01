import OortLibrary

/// Who plays with a connected controller, or with the keyboard. Settings › Controllers and Players show these same
/// cards, so they give the same number and the same name.
struct PlayerCard: Identifiable, Equatable {
    let id: String
    let number: Int?
    let holder: ControllerSeat.Holder
    /// nil for the keyboard.
    let pad: ConnectedController?

    /// The controllers in the order of their players. The keyboard has a card when it plays on its own, and when
    /// there is no controller; with player 1's controller it has none.
    static func all(_ pads: [ConnectedController], plan: PlayerPlan?, profiles: [LocalProfile], active: LocalProfile?,
                    keyboardOwnsPlayerOne: Bool) -> [PlayerCard] {
        let connected = pads.map { ConnectedPlayerController(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
        let plan = plan?.now(active?.id, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let seats = ControllerSeat.all(connected, plan: plan, profiles: profiles, active: active,
                                       keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let cards = seats.map { seat in
            PlayerCard(id: seat.id, number: seat.number, holder: seat.holder, pad: pads.first { $0.id == seat.id })
        }
        guard keyboardOwnsPlayerOne || pads.isEmpty else { return cards }
        let one = PlayerPlan.profile(at: 1, in: plan, profiles: profiles, active: active)
        return [.init(id: ControllerQuestionModel.keyboardID, number: 1, holder: one.map { .profile($0) } ?? .guest, pad: nil)] + cards
    }

    var profile: LocalProfile? { if case .profile(let profile) = holder { profile } else { nil } }

    var power: OortControllerPower {
        guard let pad else { return .pluggedIn }
        return pad.status.batteryLevel.map { .battery($0, charging: pad.status.isCharging) } ?? .unknown
    }

    func name(_ context: AppLocale) -> String {
        switch holder {
        case .profile(let profile): profile.name
        case .guest: L10n.text("Guest", context: context)
        case .nobody: L10n.text("Nobody", context: context)
        }
    }

    func model(_ context: AppLocale) -> String {
        guard let pad else { return L10n.format("Mac keyboard · %@", [MacKeyboardLayout.current.family.title], context: context) }
        return pad.name ?? L10n.text("Gamepad", context: context)
    }
}

extension [PlayerCard] {
    /// No player can be added: the keyboard on its own takes one of the eight places.
    var isFull: Bool { count >= PlayerPlan.maximumPlayers }

    func countLine(keyboardOwnsPlayerOne: Bool, _ context: AppLocale) -> String {
        let pads = filter { $0.pad != nil }.count
        if pads >= PlayerPlan.maximumPlayers { return L10n.format("%lld controllers · maximum", [pads], context: context) }
        // Players, not cards: with every controller on one player, several cards are the same one.
        if keyboardOwnsPlayerOne { return L10n.count("%lld players", Set(compactMap(\.number)).count, context: context) }
        return L10n.count("%lld controllers", pads, context: context)
    }
}
