import Combine
import Foundation
import OortLibrary

/// « Who is playing with this controller? »: which controllers wait for it, the one asked about, and its answer. The
/// shell says when nothing else is on screen; this never opens by itself.
@MainActor final class ControllerQuestionModel: ObservableObject {
    enum Choice: Hashable { case profile(UUID), newProfile, guest }
    enum Step: Equatable { case choose, unlock(LocalProfile), create(LocalProfile) }

    /// The app's own plan, profiles and settings; tests give synthetic ones.
    struct Source {
        var read: () async throws -> PlayerPlan?
        var write: (PlayerPlan) async throws -> Void
        var unlock: (UUID, String, PlayerPlan) async throws -> Bool
        var profiles: () -> LocalProfileStore?
        var asks: () -> Bool
        var keyboardOwnsPlayerOne: () -> Bool
    }

    /// What `ask(about:)` takes for the keyboard that plays on its own.
    static let keyboardID = "keyboard"

    var source: Source?
    /// Where the open question reads and writes: a Settings draft, or the app's own plan.
    private var opened: Source?
    @Published private(set) var pads: [ConnectedController] = []
    /// Connected beside another controller and not looked at yet, in their order.
    @Published private(set) var waiting: [String] = []
    /// The connection the open question is about.
    @Published private(set) var asked: String?
    @Published private(set) var step = Step.choose
    @Published private(set) var focus = Choice.guest
    @Published private(set) var message: String?
    @Published private(set) var saving = false
    private var plan: PlayerPlan?
    private var looking = false

    var pad: ConnectedController? { pads.first { $0.id == asked } }
    var isUnlocking: Bool { if case .unlock = step { true } else { false } }
    var profiles: [LocalProfile] { source?.profiles()?.profiles ?? [] }
    var choices: [Choice] { profiles.map { .profile($0.id) } + [.newProfile, .guest] }
    private var connected: [ConnectedPlayerController] {
        pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
    }
    private var keyboard: Bool { source?.keyboardOwnsPlayerOne() == true }

    /// The place it had when its question opened. Player 1's controller may fall asleep meanwhile: a new player who
    /// moved up would take player 1's place in the plan.
    private var place: Int?

    /// Its place, or the next one when the plan names another connected controller there.
    var number: Int? {
        guard let asked else { return nil }
        guard let place else {
            return ControllerPlayerNumbers.places(connected, plan: plan, keyboardOwnsPlayerOne: keyboard)[asked]
        }
        let slots = plan?.resolveControllers(connected).slots ?? [:]
        return (place...PlayerPlan.maximumPlayers).first {
            if case .connected(let holder) = slots[$0] { holder == asked } else { true }
        }
    }

    /// The players who already hold another controller, with their numbers.
    var taken: [UUID: Int] {
        guard let asked else { return [:] }
        return PlayerPlan.seated(beside: asked, among: connected, plan: plan, keyboardOwnsPlayerOne: keyboard,
                                 active: source?.profiles()?.active?.id)
    }

    func update(_ pads: [ConnectedController]) {
        let before = Set(self.pads.map(\.id))
        self.pads = pads
        let live = Set(pads.map(\.id))
        waiting.removeAll { !live.contains($0) }
        waiting += pads.dropFirst().map(\.id).filter { !before.contains($0) }
        // A name being typed survives its controller falling asleep.
        if let asked, !live.contains(asked), step == .choose, !saving { close() }
    }

    /// Looks at the next controller; true when its question opened. `room` is asked again once the plan is read.
    func openNext(room: () -> Bool) async -> Bool {
        guard asked == nil, !looking, room(), let source, let id = waiting.first else { return false }
        looking = true
        defer { looking = false }
        let plan: PlayerPlan?
        do { plan = try await source.read() } catch {
            // ignored: Players says that the setup cannot be read; an answer here could not be kept.
            waiting.removeAll { $0 == id }
            return false
        }
        guard room(), waiting.contains(id), let pad = connected.first(where: { $0.id == id }) else { return false }
        waiting.removeAll { $0 == id }
        let store = source.profiles()
        let welcome = ControllerWelcome.of(id, among: connected, plan: plan, keyboardOwnsPlayerOne: keyboard, profiles: profiles,
                                           knowing: store?.profiles(knowing: pad) ?? [], active: store?.active?.id)
        self.plan = plan
        switch welcome {
        case .nothing: return false
        case .returns(let profile):
            asked = id
            defer { asked = nil }
            guard let number, let next = try? PlayerPlan.giving(pad, to: profile, at: number, in: plan) else { return false }
            // ignored: the profile still knows its controller; the next connection tries again.
            try? await source.write(next)
            return false
        case .ask(let suggested):
            guard source.asks() else { return false }
            asked = id
            place = number
            step = .choose
            message = nil
            focus = choices.first { $0 == suggested.map(Choice.profile) } ?? choices.first(where: isFree) ?? .guest
            return true
        }
    }

    /// « Change player »: opens the question about that controller, whoever holds it and whatever « Ask who is playing »
    /// says. `source` is kept until it closes. False when it cannot open; nothing changed then.
    func ask(about id: String, from source: Source? = nil) async -> Bool {
        guard asked == nil, !looking, let source = source ?? self.source else { return false }
        looking = true
        defer { looking = false }
        let plan: PlayerPlan?
        // ignored: Players, which asks, says that the setup cannot be read.
        do { plan = try await source.read() } catch { return false }
        guard connected.contains(where: { $0.id == id }) else { return false }
        waiting.removeAll { $0 == id }
        (self.plan, opened, asked) = (plan, source, id)
        place = number
        focus = choices.first(where: isFree) ?? .guest
        return true
    }

    func isFree(_ choice: Choice) -> Bool {
        if case .profile(let id) = choice { taken[id] == nil } else { true }
    }

    func point(at choice: Choice) {
        if step == .choose, !saving, isFree(choice) { focus = choice }
    }

    func handle(_ action: GamepadAction) {
        guard step == .choose else { return }
        switch action {
        case .navigateLeft: move(-1)
        case .navigateRight: move(1)
        case .confirm: choose(focus)
        case .cancel: back()
        default: break
        }
    }

    private func move(_ by: Int) {
        let free = choices.filter(isFree)
        guard !saving, let index = free.firstIndex(of: focus), free.indices.contains(index + by) else { return }
        focus = free[index + by]
    }

    func choose(_ choice: Choice) {
        guard asked != nil, step == .choose, !saving, isFree(choice) else { return }
        focus = choice
        message = nil
        switch choice {
        case .profile(let id):
            guard let profile = profiles.first(where: { $0.id == id }) else { return }
            if profile.isLocked { step = .unlock(profile) } else { answer(id) }
        case .newProfile: step = .create(.quick(look: .init(AppSettings())))
        case .guest: answer(nil)
        }
    }

    func submitPIN(_ code: String) -> String? {
        guard case .unlock(let asked) = step, let profile = profiles.first(where: { $0.id == asked.id }),
              profile.matchesPIN(code) else { return "Incorrect code." }
        step = .choose
        answer(profile.id, pin: code)
        return nil
    }

    func create(_ profile: LocalProfile) -> Bool {
        guard case .create = step, let store = source?.profiles(), store.update(profile) else { return false }
        step = .choose
        focus = .profile(profile.id)
        answer(profile.id)
        return true
    }

    /// B, Esc or a click outside: one step back, then Later. The controller is asked about again when it reconnects.
    func back() {
        guard !saving else { return }
        if step == .choose { close() } else {
            step = .choose
            if pad == nil { close() }
        }
    }

    private func answer(_ id: UUID?, pin: String? = nil) {
        guard let source = opened ?? source, let number, let pad = connected.first(where: { $0.id == asked }) else { return close() }
        saving = true
        Task {
            defer { saving = false }
            do {
                if let next = try PlayerPlan.giving(pad, to: id, at: number, in: plan) {
                    try await source.write(next)
                    plan = next
                }
                // Before the unlock: it counts only for the profile as it is then, and this changes the profile.
                if let id {
                    source.profiles()?.rememberController(pad, for: id, unlockedProfileIDs: pin == nil ? [] : [id])
                }
                if let id, let pin, let plan {
                    // ignored: refused, the profile stays locked and the game starts without its name.
                    _ = try? await source.unlock(id, pin, plan)
                }
                close()
            } catch {
                message = "The player setup could not be saved."
            }
        }
    }

    /// Without an answer, whatever its step.
    func close() {
        opened = nil
        asked = nil
        place = nil
        step = .choose
        message = nil
    }
}
