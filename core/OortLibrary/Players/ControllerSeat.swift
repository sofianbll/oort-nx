import Foundation

/// The player each connected controller is, with their name: the one answer that Settings, Players, the question, the
/// card before a game and the launch read, so that they all say the same.
public struct ControllerSeat: Equatable, Identifiable, Sendable {
    public enum Holder: Equatable, Sendable {
        case profile(LocalProfile), guest
        /// Its player put it down for another one, or eight others already play.
        case nobody
    }

    /// `ConnectedPlayerController.id`.
    public let id: String
    /// nil only for a controller that is nobody's.
    public let number: Int?
    public let holder: Holder

    /// Every connected controller once: the players by their number, then the controllers that are nobody's.
    /// `active` is who uses Oort now, player 1 while the plan names nobody there.
    public static func all(_ connected: [ConnectedPlayerController], plan: PlayerPlan?, profiles: [LocalProfile],
                           active: LocalProfile?, keyboardOwnsPlayerOne: Bool = false) -> [ControllerSeat] {
        let plan = plan?.now(active?.id, among: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let followed = plan?.inEffect(for: connected, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        let numbers = ControllerPlayerNumbers.assign(connected, plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
        return connected.map { pad in
            guard let number = numbers[pad.id] else { return ControllerSeat(id: pad.id, number: nil, holder: .nobody) }
            let player = followed.holder(of: pad, at: number, active: active?.id)
            let profile = player.flatMap { id in id == active?.id ? active : profiles.first { $0.id == id } }
            return ControllerSeat(id: pad.id, number: number, holder: profile.map(Holder.profile) ?? .guest)
        }
        .enumerated().sorted { ($0.element.number ?? .max, $0.offset) < ($1.element.number ?? .max, $1.offset) }.map(\.element)
    }
}
