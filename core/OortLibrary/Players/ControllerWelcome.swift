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
        let numbers = ControllerPlayerNumbers.assign(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        // With every controller on one player, there is nobody to tell apart.
        guard connected.count > 1, plan?.mode != .merge, let number = numbers[id],
              let pad = connected.first(where: { $0.id == id }) else { return .nothing }
        let slot = plan?.slot(number)
        // While the plan says nothing of player 1, that is who uses Oort now.
        if number == 1, slot == nil { return .nothing }
        if let key = pad.stableID, !key.isEmpty, slot?.controller?.stableID == key,
           let holder = slot?.profileID, profiles.contains(where: { $0.id == holder }) { return .nothing }
        let taken = PlayerPlan.seated(beside: id, among: connected, plan: plan,
                                      keyboardOwnsPlayerOne: keyboardOwnsPlayerOne, active: active)
        let free = knowing.filter { taken[$0.id] == nil }
        if knowing.count == 1, let only = free.first, !only.isLocked { return .returns(only.id) }
        return .ask(free.first?.id)
    }
}

extension PlayerPlan {
    /// The players the other controllers, or the keyboard on its own, already hold, with their numbers.
    public static func seated(beside id: String, among connected: [ConnectedPlayerController], plan: PlayerPlan?,
                              keyboardOwnsPlayerOne: Bool, active: UUID?) -> [UUID: Int] {
        var held = Set(ControllerPlayerNumbers.assign(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
            .filter { $0.key != id }.values)
        if keyboardOwnsPlayerOne { held.insert(1) }
        var players: [UUID: Int] = [:]
        for number in held.sorted() {
            let slot = plan?.slot(number)
            guard let holder = slot == nil && number == 1 ? active : slot?.profileID, players[holder] == nil else { continue }
            players[holder] = number
        }
        return players
    }

    /// The plan once that player, or a guest (nil), holds the controller at the place it has; nil when nothing is to
    /// be saved. A guest is never tied to a controller, and one without an identity of its own is never reserved.
    public static func giving(_ controller: ConnectedPlayerController, to profile: UUID?, at number: Int,
                              in plan: PlayerPlan?) throws -> PlayerPlan? {
        let key = controller.stableID.flatMap { $0.isEmpty ? nil : $0 }
        guard let profile else {
            guard var next = plan, next.slot(number)?.profileID != nil else { return nil }
            try next.set(PlayerSlot(), at: number)
            return next
        }
        // In order: the engine's own rule when there is no plan, so an answer changes nothing else at launch.
        var next = plan ?? PlayerPlan(mode: .inOrder)
        for (place, old) in next.slots where place != number {
            var slot = old
            if key != nil, slot.controller?.stableID == key { slot.controller = nil }
            if slot.profileID == profile { slot.profileID = nil }
            if slot != old { try next.set(slot, at: place) }
        }
        let kept = next.slot(number)?.controller.flatMap { $0.stableID == key ? $0 : nil }
        try next.set(PlayerSlot(profileID: profile, controller: key.map {
            kept ?? RememberedPlayerController(stableID: $0, modelKey: controller.modelKey)
        }), at: number)
        return next == plan ? nil : next
    }
}
