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
        let plan = plan?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        // With every controller on one player, there is nobody to tell apart.
        guard connected.count > 1, plan?.mode != .merge, let pad = connected.first(where: { $0.id == id }) else { return .nothing }
        // nil: nobody's, so it is asked about.
        let number = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)[id]
        let slot = number.flatMap { plan?.slot($0) }
        // While the plan says nothing of player 1, or nothing of their controller, that is who uses Oort now.
        if number == 1, slot == nil || slot?.answeredBy != nil && slot?.profileID == active && slot?.controller == nil
            && slot?.setAside == nil { return .nothing }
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
        let numbers = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let players = connected.filter { $0.id != id }.map { pad in
            numbers[pad.id].flatMap { plan.holder(of: pad, at: $0, active: active) }
        }
        return Set((players + [keyboardOwnsPlayerOne ? plan.holder(at: 1, active: active) : nil]).compactMap { $0 })
    }

    /// The plan once these controllers connect: whoever was a guest with one last time may be somebody else today.
    public func withoutGuests(of arrived: [ConnectedPlayerController]) -> PlayerPlan {
        var next = self
        for (number, slot) in slots where slot.profileID == nil {
            guard let key = slot.controller?.stableID, arrived.contains(where: { $0.identity == key }) else { continue }
            next.slots[number]?.controller = nil
        }
        return next
    }

    /// The plan once a controller that is to be asked about joins the others: a guest's until somebody says otherwise.
    /// nil when its place is somebody's, or it is nobody's.
    /// shortcut: beside player 1, at the place of somebody who is away, it is not written: once player 1's goes off too, it
    /// carries their name. Write who is there when a controller goes off, if that is met.
    public static func joining(_ id: String, among connected: [ConnectedPlayerController], joined: Set<String> = [],
                               in plan: PlayerPlan?, active: UUID?, keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan? {
        let now = plan?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let numbers = ControllerPlayerNumbers.places(connected, plan: now, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        guard let pad = connected.first(where: { $0.id == id }), let number = numbers[id] else { return nil }
        var place: Int?
        if now.holder(at: number, active: active) != nil {
            // Player 1 is away, and this is not a controller of theirs: a guest does not carry their name, the others move up.
            guard number == 1, now?.everyControllerIsPlayerOne != true, pad.identity != nil, let one = now?.slot(1),
                  !one.keeps(pad) else { return nil }
            place = (2...maximumPlayers).first { (now?.slot($0) ?? PlayerSlot()) == PlayerSlot() && !numbers.values.contains($0) }
            guard place != nil else { return nil }
        }
        return taking(pad, by: nil, place: place, among: connected, joined: joined, in: plan, active: active,
                      keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    /// The plan once a controller connects at the place of somebody who plays with another one meanwhile: they go on
    /// with that one, and the controller that connects is nobody's until it is asked about. nil when that is not so.
    /// `back` is for one that was only off for a moment: the one that nobody was named for is then somebody else's.
    public static func goingOn(beside id: String, among connected: [ConnectedPlayerController], joined: Set<String> = [],
                               back: Bool = false, in plan: PlayerPlan?, active: UUID?,
                               keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan? {
        let others = connected.filter { $0.id != id }
        let before = plan?.now(active, among: others, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let places = ControllerPlayerNumbers.places(others, plan: before, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        guard let plan = plan?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne), plan.mode != .merge,
              let number = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)[id],
              let slot = plan.slot(number), let player = slot.profileID, connected.first(where: { $0.id == id }).map(slot.keeps) == true,
              let other = others.first(where: { slot.controller?.stableID != $0.identity && slot.keeps($0) })
                  ?? others.first(where: { pad in
                      // Player 1 with a controller that is not kept for them.
                      !back && places[pad.id] == 1 && !joined.contains(pad.id) && before.holder(at: 1, active: active) == player
                  }) else { return nil }
        var next = taking(other, by: player, among: connected, in: plan, active: active, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        // Nobody answered: who is player 1 stays as it was said.
        if number == 1 { next?.slots[1]?.answeredBy = slot.answeredBy }
        return next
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

    /// The plan once that player, or a guest (nil), takes the keyboard that plays on its own, always player 1; nil when
    /// nothing is to be saved. The controller they played with is nobody's.
    public static func takingKeyboard(by profile: UUID?, among connected: [ConnectedPlayerController], in plan: PlayerPlan?,
                                      active: UUID?) -> PlayerPlan? {
        let plan = plan?.now(active, among: connected, keyboardOwnsPlayerOne: true)
        guard plan.holder(at: 1, active: active) != profile else { return nil }
        var next = plan ?? PlayerPlan(mode: .inOrder)
        var slot = PlayerSlot(profileID: profile)
        slot.answeredBy = active
        if let profile {
            var down: [RememberedPlayerController] = []
            for (number, old) in next.slots.sorted(by: { $0.key < $1.key }) where old.profileID == profile {
                down += [old.controller].compactMap { $0 } + (old.setAside ?? [])
                next.remove(at: number)
            }
            slot.setAside = down.isEmpty ? nil : down
        }
        try? next.set(slot, at: 1) // ignored: place 1 always exists
        return next
    }
}
