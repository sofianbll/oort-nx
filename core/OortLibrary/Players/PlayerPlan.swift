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

    public init(profileID: UUID? = nil, controller: RememberedPlayerController? = nil) {
        self.profileID = profileID
        self.controller = controller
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
    public private(set) var mergePlayer: Int?
    public var mergeTarget: Int { mergePlayer ?? 1 }
    public private(set) var slots: [Int: PlayerSlot] = [:]

    public init(mode: PlayerControllerMode = .pressToJoin) { self.mode = mode }

    public func slot(_ number: Int) -> PlayerSlot? { slots[number] }

    public mutating func setMergePlayer(_ number: Int?) throws {
        if let number, !(1...Self.maximumPlayers).contains(number) { throw InvalidSlot.outOfRange(number) }
        mergePlayer = number == 1 ? nil : number
    }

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
        return slot.profileID.flatMap { id in profiles.first { $0.id == id } }
    }

    /// « All controllers on player 1 ».
    public var everyControllerIsPlayerOne: Bool { mode == .merge }

    /// The plan with that switch turned; nil when nothing is to be saved. The players and their controllers stay.
    public static func everyControllerIsPlayerOne(_ on: Bool, in plan: PlayerPlan?) -> PlayerPlan? {
        guard on != (plan?.everyControllerIsPlayerOne ?? false) else { return nil }
        var next = plan ?? PlayerPlan()
        next.mode = on ? .merge : .pressToJoin
        next.mergePlayer = nil
        return next
    }

    /// The number that player, or a guest (nil), has once they take this controller: their own when they already play,
    /// else the controller's, or the first free one for a controller that was nobody's. nil past eight players.
    /// `place` is the number the controller had when its question opened.
    public static func number(of profile: UUID?, taking controller: ConnectedPlayerController, place: Int? = nil,
                              among connected: [ConnectedPlayerController], in plan: PlayerPlan?, active: UUID?,
                              keyboardOwnsPlayerOne: Bool = false) -> Int? {
        let numbers = ControllerPlayerNumbers.places(connected, plan: plan.apart, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let held = Set(numbers.filter { $0.key != controller.id }.values).union(keyboardOwnsPlayerOne ? [1] : [])
        let own = place ?? numbers[controller.id]
        if let profile {
            if plan.holder(at: 1, active: active) == profile, !held.contains(1) { return 1 }
            let playing = numbers.filter { $0.key != controller.id }.values.sorted()
                .first { plan.holder(at: $0, active: active) == profile }
            // Player 1's own controller: its new player is player 1, or nobody would be.
            if let playing { return own == 1 ? 1 : playing }
        }
        return own ?? (1...maximumPlayers).first { !held.contains($0) }
    }

    /// The plan once that player, or a guest (nil), takes this controller; nil when nothing is to be saved. The player
    /// keeps their number (`number(of:taking:)`) and the controller they played with is nobody's. A guest is never tied
    /// to a controller. shortcut: a controller without an identity cannot be put down, it stays a guest's; remember the
    /// connection when such a controller is met.
    public static func taking(_ controller: ConnectedPlayerController, by profile: UUID?, place: Int? = nil,
                              among connected: [ConnectedPlayerController], in plan: PlayerPlan?, active: UUID?,
                              keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan? {
        guard let number = number(of: profile, taking: controller, place: place, among: connected, in: plan, active: active,
                                  keyboardOwnsPlayerOne: keyboardOwnsPlayerOne) else { return nil }
        let key = controller.identity
        let start = plan ?? PlayerPlan(mode: .inOrder)
        var next = start
        var taken: RememberedPlayerController?
        var down: [RememberedPlayerController] = []
        for (at, old) in start.slots.sorted(by: { $0.key < $1.key }) {
            var slot = old
            let aside = (old.setAside ?? []).filter { $0.stableID != key }
            slot.setAside = aside.isEmpty ? nil : aside
            if let key, old.controller?.stableID == key {
                taken = old.controller
                slot.controller = nil
                // Without another controller, that player plays no more.
                if aside.isEmpty { slot.profileID = nil }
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
            guard let other = pad.identity, let at = numbers[pad.id], plan.holder(at: at, active: active) == profile
            else { continue }
            down.append(.init(stableID: other, modelKey: pad.modelKey))
        }
        var seen = Set([key].compactMap { $0 })
        down = down.filter { $0.stableID.map { seen.insert($0).inserted } ?? false }
        // A place the plan says nothing of is who uses Oort now: a guest there, or that player elsewhere, is written.
        if start.slots[1] == nil, profile == nil ? number == 1 : profile == active && number != 1 { next.slots[1] = PlayerSlot() }
        var slot = PlayerSlot(profileID: profile, controller: profile == nil ? nil : key.map {
            taken ?? RememberedPlayerController(stableID: $0, modelKey: controller.modelKey)
        })
        slot.setAside = down.isEmpty ? nil : down
        if slot != PlayerSlot() { next.slots[number] = slot }
        return next == start ? nil : next
    }

    /// The plan that keeps each connected controller at the number it shows, so a game gets the order on screen.
    /// `trading` swaps two places, each person with their controller; `active` is then written down as player 1 when
    /// the plan named nobody there. A controller without an identity of its own is never reserved, nor is one left out
    /// of `recognized`, whatever place the plan remembers for it.
    public static func seating(_ connected: [ConnectedPlayerController], recognized: Set<String>? = nil,
                               numbers: [String: Int], in plan: PlayerPlan?,
                               trading: (Int, Int)? = nil, active: UUID? = nil) -> PlayerPlan {
        var next = plan ?? PlayerPlan(mode: .inOrder)
        let connectedKeys = Set(connected.compactMap(\.stableID))
        var remembered: [String: RememberedPlayerController] = [:]
        for (number, slot) in next.slots.sorted(by: { $0.key < $1.key }) {
            guard let controller = slot.controller, let key = controller.stableID, connectedKeys.contains(key) else { continue }
            if remembered[key] == nil { remembered[key] = controller }
            next.slots[number]?.controller = nil
        }
        if let (one, other) = trading {
            let first = next.slots[one] ?? PlayerSlot(profileID: one == 1 ? active : nil)
            next.slots[one] = next.slots[other] ?? PlayerSlot(profileID: other == 1 ? active : nil)
            next.slots[other] = first
        }
        for pad in connected where recognized?.contains(pad.id) != false {
            guard let key = pad.stableID, let shown = numbers[pad.id], (1...maximumPlayers).contains(shown) else { continue }
            let place = shown == trading?.0 ? trading?.1 ?? shown : shown == trading?.1 ? trading?.0 ?? shown : shown
            var slot = next.slots[place] ?? PlayerSlot()
            slot.controller = remembered[key] ?? RememberedPlayerController(stableID: key, modelKey: pad.modelKey)
            next.slots[place] = slot
        }
        return next
    }
}

extension Optional where Wrapped == PlayerPlan {
    /// The player a place is kept for: who uses Oort now at place 1 while the plan says nothing of it; nil is a guest.
    func holder(at number: Int, active: UUID?) -> UUID? {
        guard let slot = self?.slot(number) else { return number == 1 ? active : nil }
        return slot.profileID
    }

    /// The same places with each controller playing for its own player.
    fileprivate var apart: PlayerPlan? {
        guard var plan = self, plan.mode == .merge else { return self }
        plan.mode = .inOrder
        return plan
    }
}
