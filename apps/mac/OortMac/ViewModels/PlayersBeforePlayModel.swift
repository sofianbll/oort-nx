import Combine
import OortLibrary
import SwiftUI

/// A card shown between Play and the game. Only one is open at a time, and it owns every input.
@MainActor protocol LaunchCard: AnyObject {
    func handle(_ action: GamepadAction)
}

extension GameButtonsModel: LaunchCard {}

/// Who plays which place, before a game with two controllers or more. A trade is for the game about to open: nothing is
/// saved. It answers once; it never opens the game itself.
@MainActor final class PlayersBeforePlayModel: ObservableObject, LaunchCard {
    struct Line: Identifiable, Equatable {
        /// nil: the game seats this controller itself, so the card names nobody for it.
        let number: Int?
        let profile: LocalProfile?
        let pad: ConnectedController
        var id: String { pad.id }
    }

    enum Focus: Hashable { case line(String), play, change }
    /// Play carries the order for this launch, nil when there is nothing to keep, and the lines that were shown.
    enum Answer: Equatable { case play(PlayerPlan?, [Line]), back }

    let gameName: String
    private let saved: PlayerPlan?
    private let profiles: [LocalProfile]
    private let active: LocalProfile?
    private let keyboardOwnsPlayerOne: Bool
    /// The controllers the game will tell apart, by id.
    private let recognized: ([ConnectedController]) -> Set<String>
    private var answer: ((Answer) -> Void)?
    private var watches: [AnyCancellable] = []

    private var pads: [ConnectedController]
    /// The lines and what Play sends both come from this one value: the game gets the order on screen.
    @Published private(set) var seating: PlayerSeating
    /// The lines each line can trade with. A trade the game would not keep is not offered.
    private(set) var trades: [String: Set<String>] = [:]
    @Published private(set) var focus: Focus = .play
    /// The line being moved, until its new place is chosen.
    @Published private(set) var picked: String?
    /// The last line under the focus: Change the order starts with it.
    private var line: String?

    init(gameName: String, plan: PlayerPlan?, keyboardOwnsPlayerOne: Bool, profiles: [LocalProfile], active: LocalProfile?,
         pads: [ConnectedController], recognized: @escaping ([ConnectedController]) -> Set<String>,
         answer: @escaping (Answer) -> Void) {
        self.gameName = gameName
        self.saved = plan
        self.keyboardOwnsPlayerOne = keyboardOwnsPlayerOne
        self.profiles = profiles
        self.active = active
        self.pads = pads
        self.recognized = recognized
        self.answer = answer
        seating = PlayerSeating([], recognized: [], plan: plan)
        seat(seated(by: plan))
        line = lines.first?.id
        if canChange, let line { focus = .line(line) }
    }

    /// For as long as the card is open: the controllers that come and go, each scan that tells which ones the game
    /// recognizes, and the plan on screen for the controllers' lights.
    func follow(_ controllers: some Publisher<[ConnectedController], Never>, scans: some Publisher<Void, Never>,
                lights: @escaping (PlayerPlan?) -> Void) {
        watches = [
            controllers.dropFirst().sink { [weak self] in self?.update($0) },
            scans.sink { [weak self] in if let self { update(pads) } },
            $seating.map(\.source).removeDuplicates().sink(receiveValue: lights),
        ]
    }

    var lines: [Line] { lines(of: seating) }
    var canChange: Bool { !trades.isEmpty }

    private func lines(of seating: PlayerSeating) -> [Line] {
        seating.seats.compactMap { seat in
            pads.first { $0.id == seat.controllerID }.map { pad in
                Line(number: seat.number, profile: seat.number.flatMap {
                    PlayerPlan.profile(at: $0, in: seating.followed, profiles: profiles, active: active)
                }, pad: pad)
            }
        }
    }

    private func seated(by plan: PlayerPlan?) -> PlayerSeating {
        PlayerSeating(pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) },
                      recognized: recognized(pads), plan: plan, keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }

    private func seat(_ next: PlayerSeating) {
        let ids = next.seats.map(\.controllerID)
        trades = ids.reduce(into: [:]) { trades, id in
            let others = ids.filter { next.trading(id, with: $0) != nil }
            if !others.isEmpty { trades[id] = Set(others) }
        }
        seating = next
    }

    /// A trade lasts as long as the controllers it was made with: a place one of them leaves would be nobody's, player 1
    /// first.
    func update(_ pads: [ConnectedController]) {
        let left = !Set(self.pads.map(\.id)).isSubset(of: pads.map(\.id))
        self.pads = pads
        seat(seated(by: left ? saved : seating.source))
        let live = Set(lines.map(\.id))
        if let picked, trades[picked] == nil { self.picked = nil }
        if line.map(live.contains) != true { line = lines.first?.id }
        if case .line(let id) = focus, !live.contains(id) { focus = line.map(Focus.line) ?? .play }
        if focus == .change, !canChange { focus = .play }
    }

    /// Whether A does something on this line: move it, or give its place to the one being moved.
    func canChoose(_ id: String) -> Bool {
        guard let picked else { return trades[id] != nil }
        return picked == id || trades[picked]?.contains(id) == true
    }

    /// The pointer reaches a line or a button; a line being moved only goes where it can trade.
    func point(at target: Focus) {
        if case .line(let id) = target { select(id) } else if picked == nil { focus = target }
    }

    func handle(_ action: GamepadAction) {
        switch action {
        case .navigateUp: step(-1)
        case .navigateDown: step(1)
        case .navigateLeft: if focus == .change { focus = .play }
        case .navigateRight: if focus == .play, canChange { focus = .change }
        case .confirm: perform(focus)
        case .menu, .menuHold: perform(.play)
        case .cancel: if picked != nil { picked = nil } else { finish(.back) }
        default: break
        }
    }

    func perform(_ choice: Focus) {
        guard answer != nil else { return }
        switch choice {
        case .play:
            guard picked == nil else { return }
            finish(.play(seating.plan, lines))
        case .change:
            guard picked == nil,
                  let first = line.flatMap({ trades[$0] == nil ? nil : $0 }) ?? lines.first(where: { trades[$0.id] != nil })?.id
            else { return }
            pick(first)
        case .line(let id):
            guard let picked else { return pick(id) }
            guard canChoose(id) else { return }
            self.picked = nil
            if picked != id { trade(picked, with: id) }
            select(picked)
        }
    }

    private func select(_ id: String) {
        guard lines.contains(where: { $0.id == id }), picked == nil || canChoose(id) else { return }
        line = id
        focus = .line(id)
    }

    private func pick(_ id: String) {
        guard trades[id] != nil else { return }
        select(id)
        picked = id
    }

    private func step(_ by: Int) {
        let ids = lines.map(\.id).filter { picked == nil || canChoose($0) }
        guard case .line(let id) = focus, let index = ids.firstIndex(of: id) else {
            if by < 0, let last = ids.last { select(last) }
            return
        }
        if ids.indices.contains(index + by) { select(ids[index + by]) }
        else if by > 0, picked == nil { focus = .play }
    }

    /// Trades that cancel out are no trade: the game gets what it would have got.
    private func trade(_ id: String, with other: String) {
        guard let next = seating.trading(id, with: other, active: active?.id) else { return }
        let untouched = seated(by: saved)
        seat(lines(of: next) == lines(of: untouched) ? untouched : next)
    }

    private func finish(_ result: Answer) {
        let notify = answer
        answer = nil
        watches = []
        notify?(result)
    }
}
