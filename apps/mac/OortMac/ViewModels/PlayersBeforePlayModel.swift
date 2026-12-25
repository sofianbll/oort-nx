import Combine
import OortLibrary
import SwiftUI

/// A card shown between Play and the game. Only one is open at a time, and it owns every input.
@MainActor protocol LaunchCard: AnyObject {
    func handle(_ action: GamepadAction)
}

extension GameButtonsModel: LaunchCard {}

/// Who plays which place, before a game with two controllers or more. It edits the shared player plan and answers
/// once; it never opens the game itself.
@MainActor final class PlayersBeforePlayModel: ObservableObject, LaunchCard {
    struct Line: Identifiable, Equatable {
        let number: Int
        let profile: LocalProfile?
        let pad: ConnectedController
        var id: String { pad.id }
    }

    enum Focus: Hashable { case line(String), play, change }
    /// Play carries the order for this launch, nil when there is nothing to keep, and the lines that were shown.
    enum Answer: Equatable { case play(PlayerPlan?, [Line]), back }

    let gameName: String
    private let profiles: [LocalProfile]
    private let active: LocalProfile?
    private let keyboardOwnsPlayerOne: Bool
    /// The controllers as the game will know them: one it cannot recognize has no identity.
    private let recognize: ([ConnectedController]) -> [ConnectedPlayerController]
    private let save: (PlayerPlan) async throws -> Void
    private var answer: ((Answer) -> Void)?
    /// Keeps the lines on the controllers connected now, for as long as the card lives.
    var watch: AnyCancellable?

    @Published private(set) var plan: PlayerPlan?
    @Published private(set) var pads: [ConnectedController]
    @Published private(set) var focus: Focus = .play
    /// The line being moved, until its new place is chosen.
    @Published private(set) var picked: String?
    @Published private(set) var message: String?
    @Published private(set) var saving = false
    /// The last line under the focus: Change the order starts with it.
    private var line: String?

    init(gameName: String, plan: PlayerPlan?, keyboardOwnsPlayerOne: Bool, profiles: [LocalProfile], active: LocalProfile?,
         pads: [ConnectedController], recognize: @escaping ([ConnectedController]) -> [ConnectedPlayerController],
         save: @escaping (PlayerPlan) async throws -> Void, answer: @escaping (Answer) -> Void) {
        self.gameName = gameName
        self.plan = plan
        self.keyboardOwnsPlayerOne = keyboardOwnsPlayerOne
        self.profiles = profiles
        self.active = active
        self.pads = pads
        self.recognize = recognize
        self.save = save
        self.answer = answer
        if let first = lines.first { select(first.id) }
    }

    private func numbers(_ plan: PlayerPlan?) -> [String: Int] {
        ControllerPlayerNumbers.assign(recognize(pads), plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    var lines: [Line] {
        let numbers = numbers(plan)
        return pads.compactMap { pad in
            numbers[pad.id].map {
                Line(number: $0, profile: PlayerPlan.profile(at: $0, in: plan, profiles: profiles, active: active), pad: pad)
            }
        }.sorted { $0.number < $1.number }
    }

    func update(_ pads: [ConnectedController]) {
        self.pads = pads
        let live = Set(lines.map(\.id))
        if let picked, !live.contains(picked) { self.picked = nil }
        if let line, !live.contains(line) { self.line = lines.first?.id }
        if case .line(let id) = focus, !live.contains(id) { focus = line.map(Focus.line) ?? .play }
    }

    /// The pointer reaches a line or a button; a line being moved only goes to a line.
    func point(at target: Focus) {
        guard !saving else { return }
        if case .line(let id) = target { select(id) } else if picked == nil { focus = target }
    }

    func handle(_ action: GamepadAction) {
        guard !saving else { return }
        switch action {
        case .navigateUp: step(-1)
        case .navigateDown: step(1)
        case .navigateLeft: if focus == .change { focus = .play }
        case .navigateRight: if focus == .play { focus = .change }
        case .confirm: perform(focus)
        case .menu, .menuHold: perform(.play)
        case .cancel: if picked != nil { picked = nil } else { finish(.back) }
        default: break
        }
    }

    func perform(_ choice: Focus) {
        guard answer != nil, !saving else { return }
        message = nil
        switch choice {
        case .play:
            guard picked == nil else { return }
            let seated = PlayerPlan.seating(recognize(pads), numbers: numbers(plan), in: plan)
            finish(.play(plan == nil && seated.slots.isEmpty ? nil : seated, lines))
        case .change:
            guard picked == nil, let line else { return }
            pick(line)
        case .line(let id):
            guard let picked else { return pick(id) }
            select(id)
            if picked == id { self.picked = nil } else { trade(picked, with: id) }
        }
    }

    private func select(_ id: String) {
        guard lines.contains(where: { $0.id == id }) else { return }
        line = id
        focus = .line(id)
    }

    private func pick(_ id: String) {
        select(id)
        if focus == .line(id) { picked = id }
    }

    private func step(_ by: Int) {
        let ids = lines.map(\.id)
        guard case .line(let id) = focus, let index = ids.firstIndex(of: id) else {
            if by < 0, let last = ids.last { select(last) }
            return
        }
        if ids.indices.contains(index + by) { select(ids[index + by]) }
        else if by > 0, picked == nil { focus = .play }
    }

    /// The order counts only if the game will play with it: otherwise nothing is saved and the lines stay.
    private func trade(_ id: String, with other: String) {
        let seats = recognize(pads)
        var wanted = numbers(plan)
        guard let one = wanted[id], let two = wanted[other] else { return }
        wanted[id] = two
        wanted[other] = one
        let next = PlayerPlan.seating(seats, numbers: numbers(plan), in: plan, trading: (one, two), active: active?.id)
        guard numbers(next) == wanted else {
            message = "The game cannot keep the order for this controller."
            picked = nil
            select(id)
            return
        }
        saving = true
        Task {
            do {
                try await save(next)
                plan = next
            } catch {
                message = "The player setup could not be saved."
            }
            saving = false
            picked = nil
            select(id)
        }
    }

    private func finish(_ result: Answer) {
        let notify = answer
        answer = nil
        watch = nil
        notify?(result)
    }
}
