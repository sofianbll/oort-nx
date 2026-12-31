import Combine
import OortLibrary
import SwiftUI

/// A card shown between Play and the game. Only one is open at a time, and it owns every input.
@MainActor protocol LaunchCard: AnyObject {
    func handle(_ action: GamepadAction)
}

extension GameButtonsModel: LaunchCard {}

/// Who plays, before a game with two players or more. The first to press in the game is player 1, so there is nothing to
/// arrange here. It answers once; it never opens the game itself.
@MainActor final class PlayersBeforePlayModel: ObservableObject, LaunchCard {
    struct Line: Identifiable, Equatable {
        let number: Int
        /// nil is a guest.
        let profile: LocalProfile?
        let pad: ConnectedController
        var id: String { pad.id }
    }

    /// Play carries what the game starts with and the lines that were shown.
    enum Answer: Equatable { case play(PlayerPlan, [Line]), back }

    let gameName: String
    /// Moves the lines up (-1) or down (1) when they do not all fit.
    let readingScroll = PassthroughSubject<CGFloat, Never>()
    @Published private(set) var lines: [Line] = []
    private var plan = PlayerPlan()
    /// This game gives player 1 to the first press (`PlayersLaunch.waitsForPress`).
    private let waitsForPress: Bool
    private let players: ([ConnectedPlayerController]) -> ([ControllerSeat], PlayerPlan)
    private var answer: ((Answer) -> Void)?
    private var watch: AnyCancellable?

    init(gameName: String, plan: PlayerPlan?, keyboardOwnsPlayerOne: Bool, profiles: [LocalProfile], active: LocalProfile?,
         waitsForPress: Bool = true, pads: [ConnectedController], answer: @escaping (Answer) -> Void) {
        self.waitsForPress = waitsForPress
        self.gameName = gameName
        self.answer = answer
        players = {
            (ControllerSeat.all($0, plan: plan, profiles: profiles, active: active, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne),
             .forGame(with: $0, plan: plan, profiles: profiles, active: active, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne))
        }
        update(pads)
    }

    /// For as long as the card is open: the controllers that come and go.
    func follow(_ controllers: some Publisher<[ConnectedController], Never>) {
        watch = controllers.dropFirst().sink { [weak self] in self?.update($0) }
    }

    /// Tells player 1 to press first; nil when nobody has to.
    func guidance(in context: AppLocale) -> String? {
        guard waitsForPress else { return nil }
        // Every controller can leave while the card is open.
        guard let first = lines.first, lines.count > 1 else { return nil } // Alone, they are player 1 without pressing first.

        let name = first.profile?.name
        // The keyboard on its own is player 1, whoever presses.
        guard first.number == 1 else { return nil }

        return name.map { L10n.format("%@, press a button first in the game to be player 1.", [$0], context: context) }
            ?? L10n.text("Press a button first in the game to be player 1.", context: context)
    }

    func update(_ pads: [ConnectedController]) {
        let (seats, plan) = players(pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) })
        self.plan = plan
        // A controller that is nobody's has no line.
        lines = seats.compactMap { seat in
            guard let number = seat.number, let pad = pads.first(where: { $0.id == seat.id }) else { return nil }
            guard case .profile(let profile) = seat.holder else { return Line(number: number, profile: nil, pad: pad) }
            return Line(number: number, profile: profile, pad: pad)
        }
    }

    func handle(_ action: GamepadAction) {
        switch action {
        case .navigateUp: readingScroll.send(-1)
        case .navigateDown: readingScroll.send(1)
        case .confirm, .menu, .menuHold: finish(.play(plan, lines))
        case .cancel: finish(.back)
        default: break
        }
    }

    private func finish(_ result: Answer) {
        let notify = answer
        answer = nil
        watch = nil
        notify?(result)
    }
}
