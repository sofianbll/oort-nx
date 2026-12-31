import Foundation

/// What a controller gets when it connects beside another one: nothing to ask, its only player back, or the question
/// « Who is playing with this controller? ».
public enum ControllerWelcome: Equatable, Sendable {
    case nothing
    case returns(UUID)
    /// With the player to offer first, when the controller suggests one.
    case ask(UUID?)

    /// `knowing` is `LocalProfileStore.profiles(knowing:)`. A locked profile is only offered: its code stays its own.
    public static func of(_ id: String, among connected: [ConnectedPlayerController], plan: PlayerPlan?,
                          keyboardOwnsPlayerOne: Bool, profiles: [LocalProfile], knowing: [LocalProfile],
                          active: UUID?) -> Self {
        // With every controller on one player, there is nobody to tell apart.
        guard connected.count > 1, plan?.mode != .merge, let pad = connected.first(where: { $0.id == id }) else { return .nothing }
        // nil: nobody's, so it is asked about.
        let number = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)[id]
        let slot = number.flatMap { plan?.slot($0) }
        // While the plan says nothing of player 1, that is who uses Oort now.
        if number == 1, slot == nil { return .nothing }
        if let slot, slot.keeps(pad), profiles.contains(where: { $0.id == slot.profileID }) { return .nothing }
        let playing = PlayerPlan.playing(beside: id, among: connected, plan: plan,
                                         keyboardOwnsPlayerOne: keyboardOwnsPlayerOne, active: active)
        let free = knowing.first { !playing.contains($0.id) }
        if knowing.count == 1, let free, !free.isLocked { return .returns(free.id) }
        return .ask((free ?? knowing.first)?.id)
    }
}

extension PlayerSlot {
    /// The plan gives this place to that very controller, or to the player who put it down for another one.
    func keeps(_ pad: ConnectedPlayerController) -> Bool {
        guard let key = pad.identity else { return false }
        return controller?.stableID == key || setAside?.contains { $0.stableID == key } == true
    }
}

extension PlayerPlan {
    /// The players the other controllers, or the keyboard on its own, already hold.
    static func playing(beside id: String, among connected: [ConnectedPlayerController], plan: PlayerPlan?,
                        keyboardOwnsPlayerOne: Bool, active: UUID?) -> Set<UUID> {
        var held = Set(ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
            .filter { $0.key != id }.values)
        if keyboardOwnsPlayerOne { held.insert(1) }
        return Set(held.compactMap { plan.holder(at: $0, active: active) })
    }

    /// The plan once a controller connects at the place of somebody who plays with another one meanwhile: they go on
    /// with that one, and the controller that connects is nobody's until it is asked about. nil when that is not so.
    public static func goingOn(beside id: String, among connected: [ConnectedPlayerController], in plan: PlayerPlan?,
                               active: UUID?, keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan? {
        guard let plan, plan.mode != .merge,
              let number = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)[id],
              let slot = plan.slot(number), let player = slot.profileID,
              let other = connected.first(where: { pad in
                  pad.id != id && slot.controller?.stableID != pad.identity && slot.keeps(pad)
              }) else { return nil }
        return taking(other, by: player, among: connected, in: plan, active: active, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    /// The number a question opened with, or the next one once the plan's own controller for that place is back.
    public static func place(from number: Int, for id: String, among connected: [ConnectedPlayerController],
                             in plan: PlayerPlan?, keyboardOwnsPlayerOne: Bool = false) -> Int? {
        var plan = plan
        // Each controller for its own player, also while they all play for player 1.
        plan?.mode = .inOrder
        let numbers = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return (number...maximumPlayers).first { place in
            !connected.contains { $0.id != id && numbers[$0.id] == place && plan?.slot(place)?.keeps($0) == true }
        }
    }
}
