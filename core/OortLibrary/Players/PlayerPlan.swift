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
