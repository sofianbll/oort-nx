import Foundation

/// The player each connected controller is before a game opens, for its card and its lights.
///
/// What the engine does at launch (`PlayersLaunch`, `pad_slots.h`). A controller the plan names by its own identity
/// keeps its place, which a game order reserves. A press that only confirmed it in Players is not an identity: the
/// launch ignores it, so it counts for nothing here. The others take the free places in the order they connected,
/// from player 2 when the keyboard is player 1 on its own (`DM_KBD_PLAYER=own`; the engine ignores it when the
/// controllers merge). With every controller on one player, they all are that player. Past eight players, a
/// controller has no number.
public enum ControllerPlayerNumbers {
    public static func assign(_ connected: [ConnectedPlayerController], plan: PlayerPlan?,
                              keyboardOwnsPlayerOne: Bool = false) -> [String: Int] {
        if let plan, plan.mode == .merge {
            return Dictionary(connected.map { ($0.id, plan.mergeTarget) }) { first, _ in first }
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
        var next = 1
        for pad in connected where numbers[pad.id] == nil {
            while taken.contains(next) { next += 1 }
            guard next <= PlayerPlan.maximumPlayers else { break }
            numbers[pad.id] = next
            taken.insert(next)
        }
        return numbers
    }
}
