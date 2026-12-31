import Foundation

/// The player each connected controller is before a game opens, for its card and its lights.
///
/// What the engine does at launch (`PlayersLaunch`, `pad_slots.h`). A controller the plan names by its own identity
/// keeps its place, which a game order reserves. A press that only confirmed it in Players is not an identity: the
/// launch ignores it, so it counts for nothing here. The others take the free places in the order they connected,
/// from player 2 when the keyboard is player 1 on its own (`DM_KBD_PLAYER=own`; the engine ignores it when the
/// controllers merge). With every controller on one player, they all are that player. Past eight players, a
/// controller has no number. Somebody is always player 1 (`PlayerPlan.inEffect`).
public enum ControllerPlayerNumbers {
    public static func assign(_ connected: [ConnectedPlayerController], plan: PlayerPlan?,
                              keyboardOwnsPlayerOne: Bool = false) -> [String: Int] {
        let playing = playing(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return places(playing, plan: plan?.inEffect(for: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne),
                      keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    /// The connected controllers somebody plays with, in the same order: without the ones their player put down.
    static func playing(_ connected: [ConnectedPlayerController], plan: PlayerPlan?,
                        keyboardOwnsPlayerOne: Bool) -> [ConnectedPlayerController] {
        let numbers = places(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return connected.filter { numbers[$0.id] != nil }
    }

    /// The places as the plan keeps them, even when nobody is player 1: where an answer about a player is written.
    public static func places(_ connected: [ConnectedPlayerController], plan: PlayerPlan?,
                       keyboardOwnsPlayerOne: Bool = false) -> [String: Int] {
        if let plan, plan.mode == .merge {
            return Dictionary(connected.map { ($0.id, 1) }) { first, _ in first }
        }
        var numbers: [String: Int] = [:]
        var taken: Set<Int> = keyboardOwnsPlayerOne ? [1] : []
        if let plan {
            let slots = plan.resolveControllers(connected).slots
            for number in slots.keys.sorted() {
                guard case .connected(let id) = slots[number], !taken.contains(number), numbers[id] == nil else { continue }
                numbers[id] = number
                taken.insert(number)
            }
        }
        // A controller its player put down is nobody's, unless the other one is away: then it plays for that place.
        var down: [Int: [String]] = [:]
        // Who took the keyboard on its own put theirs down too; a controller kept for place 1 is from before the keyboard.
        for (number, slot) in plan?.slots ?? [:] where !(keyboardOwnsPlayerOne && number == 1 && slot.controller != nil) {
            let keys = Set((slot.setAside ?? []).compactMap(\.stableID))
            let ids = connected.filter { numbers[$0.id] == nil && $0.identity.map(keys.contains) == true }.map(\.id)
            guard let first = ids.first else { continue }
            down[number] = ids
            if slot.controller != nil, taken.insert(number).inserted { numbers[first] = number }
        }
        let resting = Set(down.values.joined())
        var next = 1
        for pad in connected where numbers[pad.id] == nil && !resting.contains(pad.id) {
            while taken.contains(next) { next += 1 }
            guard next <= PlayerPlan.maximumPlayers else { break }
            numbers[pad.id] = next
            taken.insert(next)
        }
        // The other one had no identity to look for: its place is still free, so it is away.
        for (number, ids) in down where taken.insert(number).inserted { numbers[ids[0]] = number }
        return numbers
    }
}

extension PlayerPlan {
    /// The plan as a game opened now follows it. When every connected controller is kept for a place after the first,
    /// nobody would be player 1. One controller, as player 2's the day after, is then who uses Oort now. Several keep
    /// their players, who all move up. The plan itself keeps every place for the next time.
    public func inEffect(for connected: [ConnectedPlayerController], keyboardOwnsPlayerOne: Bool = false) -> PlayerPlan {
        guard mode != .merge, !keyboardOwnsPlayerOne, !connected.isEmpty else { return self }
        let held = ControllerPlayerNumbers.places(connected, plan: self).values.sorted()
        guard held.first != 1 else { return self }
        var plan = self
        for number in slots.keys where number != 1 || connected.count > 1 { plan.remove(at: number) }
        if connected.count > 1 {
            for (index, number) in held.enumerated() {
                try? plan.set(slots[number] ?? PlayerSlot(), at: index + 1) // ignored: a place is always 1 to 8
            }
        }
        return plan
    }
}
