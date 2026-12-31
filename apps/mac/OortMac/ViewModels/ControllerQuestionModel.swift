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

    /// The card of the keyboard that plays on its own, beside the ids of the controllers.
    static let keyboardID = "keyboard"

    var source: Source?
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
    /// Where the open question reads and writes: a Settings draft, or the app's own plan.
    private var opened: Source?
    /// The number it had when its question opened. Player 1's controller may fall asleep meanwhile: a new player who
    /// moved up would take player 1's place in the plan.
    private var openedAt: Int?

    var pad: ConnectedController? { pads.first { $0.id == asked } }
    var isUnlocking: Bool { if case .unlock = step { true } else { false } }
    var profiles: [LocalProfile] { store?.profiles ?? [] }
    var choices: [Choice] { profiles.map { .profile($0.id) } + [.newProfile, .guest] }
    private var store: LocalProfileStore? { (opened ?? source)?.profiles() }
    private var keyboard: Bool { (opened ?? source)?.keyboardOwnsPlayerOne() == true }
    private var connected: [ConnectedPlayerController] {
        pads.map { .init(id: $0.id, stableID: $0.stableID, modelKey: $0.modelKey) }
    }
    private var place: Int? {
        guard let asked, let openedAt else { return nil }
        return PlayerPlan.place(from: openedAt, for: asked, among: connected, in: plan, keyboardOwnsPlayerOne: keyboard)
    }

    /// The number a new player gets with it.
    var number: Int? { number(of: .newProfile) }

    /// The number that answer gives; nil when there is no place left for it.
    func number(of choice: Choice) -> Int? {
        guard let pad = connected.first(where: { $0.id == asked }) else { return place }
        let profile: UUID? = if case .profile(let id) = choice { id } else { nil }
        return PlayerPlan.number(of: profile, taking: pad, place: place, among: connected, in: plan,
                                 active: store?.active?.id, keyboardOwnsPlayerOne: keyboard)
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
        let store = source.profiles()
        var plan: PlayerPlan?
        do {
            plan = try await source.read()
            // Their other controller is still in their hands: until the answer, it is the one that counts.
            if source.asks(), let kept = PlayerPlan.goingOn(beside: id, among: connected, in: plan, active: store?.active?.id,
                                                           keyboardOwnsPlayerOne: keyboard) {
                try await source.write(kept)
                plan = kept
            }
        } catch {
            // ignored: Players says that the setup cannot be read; an answer here could not be kept.
            waiting.removeAll { $0 == id }
            return false
        }
        guard room(), waiting.contains(id), let pad = connected.first(where: { $0.id == id }) else { return false }
        waiting.removeAll { $0 == id }
        switch ControllerWelcome.of(id, among: connected, plan: plan, keyboardOwnsPlayerOne: keyboard, profiles: profiles,
                                    knowing: store?.profiles(knowing: pad) ?? [], active: store?.active?.id) {
        case .nothing: return false
        case .returns(let profile):
            if let next = PlayerPlan.taking(pad, by: profile, among: connected, in: plan, active: store?.active?.id,
                                            keyboardOwnsPlayerOne: keyboard) {
                // ignored: the profile still knows its controller; the next connection tries again.
                try? await source.write(next)
            }
            return false
        case .ask(let suggested):
            return source.asks() && open(id, plan, from: source, focus: suggested.map(Choice.profile))
        }
    }

    /// « Change player »: opens the question about that controller, whoever holds it and whatever
    /// « Ask who is playing » says. `source` is kept until it closes. False when it cannot open; nothing changed then.
    func ask(about id: String, from source: Source? = nil) async -> Bool {
        guard asked == nil, !looking, let source = source ?? self.source else { return false }
        looking = true
        defer { looking = false }
        let plan: PlayerPlan?
        // ignored: Players, which asks, says that the setup cannot be read.
        do { plan = try await source.read() } catch { return false }
        let store = source.profiles()
        guard let pad = connected.first(where: { $0.id == id }) else { return false }
        waiting.removeAll { $0 == id }
        let seat = ControllerSeat.all(connected, plan: plan, profiles: store?.profiles ?? [], active: store?.active,
                                      keyboardOwnsPlayerOne: source.keyboardOwnsPlayerOne()).first { $0.id == id }
        let holder: LocalProfile? = switch seat?.holder {
        case .profile(let profile): profile
        case .guest, nil: nil
        case .nobody: store?.profiles(knowing: pad).first
        }
        return open(id, plan, from: source, focus: holder.map { .profile($0.id) } ?? (seat?.holder == .nobody ? nil : .guest))
    }

    /// False when nobody can take it: a ninth controller beside eight guests.
    private func open(_ id: String, _ plan: PlayerPlan?, from source: Source, focus: Choice?) -> Bool {
        (self.plan, opened, asked) = (plan, source, id)
        openedAt = number
        (step, message) = (.choose, nil)
        guard let first = choices.first(where: isFree) else {
            close()
            return false
        }
        self.focus = focus.flatMap { choices.contains($0) && isFree($0) ? $0 : nil } ?? first
        return true
    }

    func isFree(_ choice: Choice) -> Bool { number(of: choice) != nil }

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
        guard case .create = step, let store, store.update(profile) else { return false }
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
        guard let source = opened, let pad = connected.first(where: { $0.id == asked }) else { return close() }
        let next = PlayerPlan.taking(pad, by: id, place: place, among: connected, in: plan, active: store?.active?.id,
                                     keyboardOwnsPlayerOne: keyboard)
        saving = true
        Task {
            defer { saving = false }
            do {
                if let next {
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
        (asked, opened, openedAt) = (nil, nil, nil)
        step = .choose
        message = nil
    }
}
