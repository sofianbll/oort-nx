import Foundation

public enum PlayerControllerMode: String, Codable, CaseIterable, Sendable {
    case inOrder, pressToJoin, merge
}

public enum PlayerProfileAccess: Equatable {
    case guest, missing, locked, ready(LocalProfile)
}

public struct PlayerSlot: Codable, Equatable, Sendable {
    public var profileID: UUID?
    public var controller: RememberedPlayerController?
    /// The controllers this player put down for another one: nobody's while somebody plays at this place. Absent, not
    /// empty, so a plan without one is saved as before.
    public internal(set) var setAside: [RememberedPlayerController]? = nil
    /// Who used Oort when the question put somebody at place 1. Absent from a plan of 0.6.3: its player 1 is taken for
    /// who used Oort then (`now`).
    public internal(set) var answeredBy: UUID? = nil

    public init(profileID: UUID? = nil, controller: RememberedPlayerController? = nil) {
        self.profileID = profileID
        self.controller = controller
    }

    /// A controller somebody else took is no longer one they put down.
    fileprivate mutating func forget(_ key: String?) {
        let aside = (setAside ?? []).filter { $0.stableID != key }
        setAside = aside.isEmpty ? nil : aside
    }

    public func profileAccess(in profiles: [LocalProfile], unlockedProfileIDs: Set<UUID> = []) -> PlayerProfileAccess {
        guard let profileID else { return .guest }
        guard let profile = profiles.first(where: { $0.id == profileID }) else { return .missing }
        guard !profile.isLocked || unlockedProfileIDs.contains(profileID) else { return .locked }
        return .ready(profile)
    }
}

public struct PlayerPlan: Equatable, Sendable {
    public enum InvalidSlot: Error, Equatable { case outOfRange(Int) }
    public static let maximumPlayers = 8
    public var mode: PlayerControllerMode
    public internal(set) var slots: [Int: PlayerSlot] = [:]

    public init(mode: PlayerControllerMode = .pressToJoin) { self.mode = mode }

    public func slot(_ number: Int) -> PlayerSlot? { slots[number] }

    public mutating func set(_ slot: PlayerSlot, at number: Int) throws {
        guard (1...Self.maximumPlayers).contains(number) else { throw InvalidSlot.outOfRange(number) }
        slots[number] = slot
    }

    public mutating func remove(at number: Int) { slots[number] = nil }

    /// Who plays at a place: the plan's profile there. While the plan says nothing of player 1, that is who uses Oort
    /// now; nil is a guest.
    public static func profile(at number: Int, in plan: PlayerPlan?, profiles: [LocalProfile],
                               active: LocalProfile?) -> LocalProfile? {
        guard let slot = plan?.slot(number) else { return number == 1 ? active : nil }
        return slot.profileID.flatMap { id in id == active?.id ? active : profiles.first { $0.id == id } }
    }

    /// The plan for who uses Oort now (`active`) and the controllers that are on. Player 1 as the question left them:
    /// - « me » was just who used Oort then, so whoever opened their own profile since takes that place, unless they play
    ///   with a controller kept for them elsewhere;
    /// - somebody else, whose controller is off, lends their name to nobody: the place is for who uses Oort, or a guest.
    public func now(_ active: UUID?, among connected: [ConnectedPlayerController], keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan {
        func isOn(_ slot: PlayerSlot) -> Bool { connected.contains(where: slot.keeps) }
        let alone = connected.count + (keyboardOwnsPlayerOne ? 1 : 0) < 2
        let others = slots.filter { $0.key != 1 && isOn($0.value) }.values
        let seated = active != nil && others.contains { $0.profileID == active }
        var plan = self
        // Nobody was named, and who uses Oort plays at their own place: they are not two players.
        if slots[1] == nil, seated, !alone, mode != .merge { plan.slots[1] = PlayerSlot() }
        // A plan of 0.6.3 does not say who used Oort then: the name at its place 1.
        guard let one = slots[1], let then = one.answeredBy ?? (active == nil ? nil : one.profileID),
              one.profileID != active || active == nil else { return plan }
        // With every controller on player 1, the answer is about the person, whatever is on.
        if mode != .merge, !isOn(one), one.controller != nil || alone && !others.isEmpty {
            plan.slots[1] = seated && !alone ? PlayerSlot() : nil
        } else if one.profileID == then, !seated {
            plan.slots[1]?.profileID = active
            plan.slots[1]?.answeredBy = active
            // Their own place, whose controllers are off, is this one today.
            for (number, slot) in slots where number != 1 && active != nil && slot.profileID == active {
                let off = [slot.controller].compactMap { $0 } + (slot.setAside ?? [])
                if !off.isEmpty { plan.slots[1]?.setAside = (one.setAside ?? []) + off }
                plan.slots[number] = nil
            }
        } else if one.profileID == then, alone, let own = slots.first(where: { $0.key != 1 && $0.value.profileID == active })?.key {
            // Every controller is player 1's, and only theirs is on: they trade places, each with their own.
            plan.slots[1] = slots[own]
            plan.slots[1]?.answeredBy = active
            plan.slots[own] = one
            plan.slots[own]?.answeredBy = nil
        }
        return plan
    }

    /// « All controllers on player 1 ».
    public var everyControllerIsPlayerOne: Bool { mode == .merge }

    /// The plan with that switch turned; nil when nothing is to be saved. The players and their controllers stay.
    public static func everyControllerIsPlayerOne(_ on: Bool, in plan: PlayerPlan?) -> PlayerPlan? {
        guard on != (plan?.everyControllerIsPlayerOne ?? false) else { return nil }
        var next = plan ?? PlayerPlan()
        next.mode = on ? .merge : .inOrder
        return next
    }

    /// The number on the card of this controller once that player, or a guest (nil), has taken it: what the question
    /// writes under each name. It is not always the place in the plan, as when player 1's controller is off.
    public static func cardNumber(of profile: UUID?, taking controller: ConnectedPlayerController, place: Int? = nil,
                                  among connected: [ConnectedPlayerController], in plan: PlayerPlan?, active: UUID?,
                                  keyboardOwnsPlayerOne: Bool = false) -> Int? {
        guard let number = number(of: profile, taking: controller, place: place, among: connected, in: plan, active: active,
                                  keyboardOwnsPlayerOne: keyboardOwnsPlayerOne) else { return nil }
        let next = taking(controller, by: profile, place: place, among: connected, in: plan, active: active,
                          keyboardOwnsPlayerOne: keyboardOwnsPlayerOne) ?? plan
        return ControllerPlayerNumbers.assign(
            connected, plan: next?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne),
            keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)[controller.id] ?? number
    }

    /// The place in the plan of that player, or a guest (nil), once they take this controller: their own when they already
    /// play, else the controller's, or the first free one for a controller that was nobody's. nil past eight players.
    /// `place` is the one the controller had when its question opened. A controller alone, or with every controller on
    /// player 1, is player 1's.
    public static func number(of profile: UUID?, taking controller: ConnectedPlayerController, place: Int? = nil,
                              among connected: [ConnectedPlayerController], in plan: PlayerPlan?, active: UUID?,
                              keyboardOwnsPlayerOne: Bool = false) -> Int? {
        if plan?.everyControllerIsPlayerOne == true { return 1 }
        let plan = plan?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let numbers = ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let held = Set(numbers.filter { $0.key != controller.id }.values).union(keyboardOwnsPlayerOne ? [1] : [])
        let own = place ?? (connected.count == 1 && !keyboardOwnsPlayerOne ? 1 : numbers[controller.id])
        if let profile {
            if plan.holder(at: 1, active: active) == profile, !held.contains(1) { return 1 }
            let playing = connected.filter { $0.id != controller.id }.compactMap { pad in
                numbers[pad.id].flatMap { plan.holder(of: pad, at: $0, active: active) == profile ? $0 : nil }
            }.min()
            // Player 1's own controller: its new player is player 1, or nobody would be.
            if let playing { return own == 1 ? 1 : playing }
        }
        return own ?? (1...maximumPlayers).first { !held.contains($0) }
    }

    /// The plan once that player, or a guest (nil), takes this controller; nil when nothing is to be saved. The player
    /// keeps their number (`number(of:taking:)`) and the controller they played with is nobody's. A guest keeps theirs
    /// until it connects again (`withoutGuests`). shortcut: a controller without an identity cannot be put down, it stays
    /// a guest's; remember the connection when such a controller is met. `joined` is the controllers that connected beside another one: a friend
    /// holds them, whoever they stood in for while player 1's was off.
    public static func taking(_ controller: ConnectedPlayerController, by profile: UUID?, place: Int? = nil,
                              among connected: [ConnectedPlayerController], joined: Set<String> = [], in plan: PlayerPlan?,
                              active: UUID?, keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan? {
        let saved = plan, plan = plan?.now(active, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        guard let number = number(of: profile, taking: controller, place: place, among: connected, in: plan, active: active,
                                  keyboardOwnsPlayerOne: keyboardOwnsPlayerOne) else { return nil }
        if plan?.everyControllerIsPlayerOne == true {
            if plan.holder(at: 1, active: active) == profile { return nil }
            if let next = plan?.trading(controller, for: profile, among: connected, active: active) { return next }
        }
        let key = controller.identity
        let start = plan ?? PlayerPlan(mode: .inOrder)
        var next = start
        var taken: RememberedPlayerController?
        var down: [RememberedPlayerController] = []
        for (at, old) in start.slots.sorted(by: { $0.key < $1.key }) {
            var slot = old
            slot.forget(key)
            let aside = slot.setAside ?? []
            if let key, old.controller?.stableID == key {
                taken = old.controller
                // That player goes back to one they put down. Without any, they play no more.
                slot.controller = aside.first
                slot.forget(aside.first?.stableID)
                if aside.isEmpty { (slot.profileID, slot.answeredBy) = (nil, nil) }
            }
            let mine = profile != nil && old.profileID == profile
            if mine, let controller = slot.controller { down.append(controller) }
            if mine || at == number {
                down += aside
                slot = PlayerSlot()
            }
            next.slots[at] = slot
        }
        // The controller they play with now, which the plan may not name.
        let numbers = ControllerPlayerNumbers.places(connected, plan: plan.apart, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        for pad in connected where pad.id != controller.id && profile != nil {
            guard let other = pad.identity, let at = numbers[pad.id], plan.holder(of: pad, at: at, active: active) == profile,
                  !joined.contains(pad.id) || start.slots[at]?.keeps(pad) == true else { continue }
            down.append(.init(stableID: other, modelKey: pad.modelKey))
        }
        var seen = Set([key].compactMap { $0 })
        down = down.filter { $0.stableID.map { seen.insert($0).inserted } ?? false }
        // A place the plan says nothing of is who uses Oort now: a guest there, or that player elsewhere, is written.
        // Beside somebody else, they are written too: they keep their name when that person opens their own profile.
        let first = connected.first { numbers[$0.id] == 1 && $0.id != controller.id && !joined.contains($0.id) }
        if start.slots[1] == nil, profile == nil ? number == 1 : profile == active && number != 1 {
            next.slots[1] = PlayerSlot()
            next.slots[1]?.answeredBy = active
        } else if start.slots[1] == nil, number != 1, let active, first != nil || keyboardOwnsPlayerOne,
                  !start.slots.values.contains(where: { $0.profileID == active }) {
            next.slots[1] = PlayerSlot(profileID: active, controller: first.flatMap { pad in
                pad.identity.map { .init(stableID: $0, modelKey: pad.modelKey) }
            })
            next.slots[1]?.answeredBy = active
        }
        // A guest's controller is kept too: when player 1's goes off, it does not take their place and their name.
        var slot = PlayerSlot(profileID: profile, controller: key.map {
            taken ?? RememberedPlayerController(stableID: $0, modelKey: controller.modelKey)
        })
        slot.setAside = down.isEmpty ? nil : down
        if number == 1 { slot.answeredBy = active }
        if slot != PlayerSlot() { next.slots[number] = slot }
        guard next != start else { return nil }
        // Player 1, whom the cards named beside who uses Oort, is now somebody else for sure.
        if let one = next.slots[1], (one.answeredBy ?? one.profileID) != nil, one.profileID != active { next.slots[1]?.answeredBy = active }
        // The player 1 of another day, whose controller is off, keeps it and their name at a free place.
        if var one = saved?.slots[1], let id = one.profileID, one.controller != start.slots[1]?.controller, id != profile,
           !next.slots.values.contains(where: { $0.profileID == id }),
           let free = (2...maximumPlayers).first(where: { next.slots[$0] == nil && !numbers.values.contains($0) }) {
            one.answeredBy = nil
            one.forget(key)
            next.slots[free] = one
        }
        return next
    }

    /// While every controller is player 1, a new player 1 trades places with the last one: once the switch is off, each
    /// still has their own controller. nil when this one is player 1's own, and nobody else has a place to trade.
    private func trading(_ controller: ConnectedPlayerController, for profile: UUID?,
                         among connected: [ConnectedPlayerController], active: UUID?) -> PlayerPlan? {
        let numbers = ControllerPlayerNumbers.places(connected, plan: apart)
        let own = profile.flatMap { id in slots.first { $0.value.profileID == id }?.key }
        guard let place = own ?? numbers[controller.id] ?? (2...Self.maximumPlayers).first(where: { slots[$0] == nil }),
              place != 1 else { return nil }
        func remembered(_ pad: ConnectedPlayerController?) -> RememberedPlayerController? {
            pad?.identity.map { .init(stableID: $0, modelKey: pad?.modelKey) }
        }
        var next = self
        if own == nil { for at in slots.keys { next.slots[at]?.forget(controller.identity) } }
        var last = next.slots[1] ?? PlayerSlot(profileID: active)
        // They may have a place of their own, whose controller is off.
        if slots.contains(where: { $0.key != 1 && $0.value.profileID == last.profileID }) { last = PlayerSlot() }
        if last.controller == nil { last.controller = remembered(connected.first { numbers[$0.id] == 1 && $0.id != controller.id }) }
        if let held = last.controller?.stableID { last.forget(held) }
        last.answeredBy = nil
        if last.controller == nil, last.setAside == nil { last = PlayerSlot() } // Without one, whoever comes next would carry their name.
        next.slots[place] = last
        var one = own.flatMap { slots[$0] } ?? PlayerSlot(profileID: profile, controller: profile == nil ? nil : remembered(controller))
        one.answeredBy = active
        next.slots[1] = one
        return next
    }
}

extension Optional where Wrapped == PlayerPlan {
    /// The player a place is kept for: who uses Oort now at place 1 while the plan says nothing of it; nil is a guest.
    func holder(at number: Int, active: UUID?) -> UUID? {
        guard let slot = self?.slot(number) else { return number == 1 ? active : nil }
        return slot.profileID
    }

    /// Who plays with that controller at its place. A place kept for a controller that is off does not lend its player's
    /// name to another one; place 1 does, for who uses Oort (`now` sees to the others, `joining` to a guest who arrives).
    func holder(of pad: ConnectedPlayerController, at number: Int, active: UUID?) -> UUID? {
        if number != 1, let slot = self?.slot(number), !slot.keeps(pad),
           slot.controller?.stableID != nil || slot.setAside != nil && pad.identity != nil { return nil }
        return holder(at: number, active: active)
    }

    /// The same places with each controller playing for its own player.
    fileprivate var apart: PlayerPlan? { self?.apart }
}

extension PlayerPlan {
    fileprivate var apart: PlayerPlan {
        var plan = self
        if mode == .merge { plan.mode = .inOrder }
        return plan
    }
}
