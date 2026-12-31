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
        /// An answer is also kept by its profile, at once.
        var remembers = true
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
    /// Opened by « Change player »: the setting that stops the question does not stop that one.
    private(set) var isOnDemand = false
    private var plan: PlayerPlan?
    private var looking = false
    /// Connected beside another controller, for as long as they stay on.
    private var joined: Set<String> = []
    /// Connected and not looked at yet, the first one too.
    private var arrived: Set<String> = []
    /// On since the last time no controller was, by identity: one of them that is back was only off for a moment.
    private var seen: Set<String> = []
    private var returned: Set<String> = []
    /// Where the open question reads and writes: a Settings draft, or the app's own plan.
    private var opened: Source?
    /// The place it had when its question opened. Player 1's controller may fall asleep meanwhile: a new player who
    /// moved up would take player 1's place in the plan.
    private var openedAt: Int?
    /// The controllers that were on then.
    private var present: [ConnectedPlayerController] = []

    var pad: ConnectedController? { pads.first { $0.id == asked } }
    var isAboutKeyboard: Bool { asked == Self.keyboardID }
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
        if isAboutKeyboard { return 1 }
        guard let pad = connected.first(where: { $0.id == asked }) else { return place }
        let profile: UUID? = switch choice {
        case .profile(let id): id
        case .newProfile: UUID() // somebody Oort does not know yet
        case .guest: nil
        }
        // As the cards were when it opened: player 1's controller may be asleep since.
        let asleep = present.filter { pad in !connected.contains { $0.id == pad.id || $0.stableID != nil && $0.stableID == pad.stableID } }
        return PlayerPlan.cardNumber(of: profile, taking: pad, place: place, among: asleep + connected, in: plan,
                                     active: store?.active?.id, keyboardOwnsPlayerOne: keyboard)
    }

    func update(_ pads: [ConnectedController]) {
        let before = Set(self.pads.map(\.id))
        self.pads = pads
        let live = Set(pads.map(\.id))
        waiting.removeAll { !live.contains($0) }
        let new = pads.dropFirst().map(\.id).filter { !before.contains($0) }
        waiting += new
        joined = joined.intersection(live).union(new)
        arrived = arrived.intersection(live).union(live.subtracting(before))
        returned = returned.intersection(live)
            .union(pads.filter { !before.contains($0.id) && seen.contains($0.stableID ?? $0.id) }.map(\.id))
        seen = pads.isEmpty ? [] : seen.union(pads.map { $0.stableID ?? $0.id })
        // A name being typed survives its controller falling asleep.
        if let asked, !isAboutKeyboard, !live.contains(asked), step == .choose, !saving { close() }
    }

    /// Looks at the next controller; true when its question opened. `room` is asked again once the plan is read.
    func openNext(room: () -> Bool) async -> Bool {
        guard asked == nil, !looking, room(), let source, let id = waiting.first else { return false }
        looking = true
        defer { looking = false }
        let store = source.profiles()
        var plan: PlayerPlan?
        do {
            let new = arrived, read = try await source.read()
            plan = read?.withoutGuests(of: connected.filter { new.contains($0.id) })
            // Their other controller is still in their hands: until the answer, it is the one that counts.
            // Also when Oort never asks.
            plan = PlayerPlan.goingOn(beside: id, among: connected, joined: joined, back: returned.contains(id), in: plan,
                                      active: store?.active?.id, keyboardOwnsPlayerOne: keyboard) ?? plan
            if let plan, plan != read { try await source.write(plan) }
            arrived.subtract(new)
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
            if let next = PlayerPlan.taking(pad, by: profile, among: connected, joined: joined, in: plan,
                                            active: store?.active?.id, keyboardOwnsPlayerOne: keyboard) {
                // ignored: the profile still knows its controller; the next connection tries again.
                try? await source.write(next)
            }
            return false
        case .ask(let suggested):
            if let guest = PlayerPlan.joining(id, among: connected, joined: joined, in: plan, active: store?.active?.id,
                                              keyboardOwnsPlayerOne: keyboard) {
                // ignored: the answer, or the next connection, tries again.
                do { try await source.write(guest); plan = guest } catch {}
            }
            guard room(), connected.contains(where: { $0.id == id }) else { return false }
            isOnDemand = false
            return source.asks() && open(id, plan, from: source, focus: suggested.map(Choice.profile))
        }
    }

    /// « Change player »: opens the question about that controller, or `keyboardID`, whoever holds it and whatever
    /// « Ask who is playing » says. `source` is kept until it closes. False when it cannot open; nothing changed then.
    func ask(about id: String, from source: Source? = nil) async -> Bool {
        guard asked == nil, !looking, let source = source ?? self.source else { return false }
        looking = true
        defer { looking = false }
        let plan: PlayerPlan?
        // ignored: Players, which asks, says that the setup cannot be read.
        do { plan = try await source.read() } catch { return false }
        let store = source.profiles(), pad = connected.first { $0.id == id }
        guard pad != nil || id == Self.keyboardID else { return false }
        waiting.removeAll { $0 == id }
        let seat = ControllerSeat.all(connected, plan: plan, profiles: store?.profiles ?? [], active: store?.active,
                                      keyboardOwnsPlayerOne: source.keyboardOwnsPlayerOne()).first { $0.id == id }
        let holder: LocalProfile? = switch seat?.holder {
        case .profile(let profile): profile
        case .guest: nil
        case .nobody: pad.flatMap { store?.profiles(knowing: $0).first }
        case nil: PlayerPlan.profile(at: 1, in: plan?.now(store?.active?.id, among: connected, keyboardOwnsPlayerOne: true),
                                     profiles: store?.profiles ?? [], active: store?.active)
        }
        isOnDemand = true
        return open(id, plan, from: source, focus: holder.map { .profile($0.id) } ?? (seat?.holder == .nobody ? nil : .guest))
    }

    /// False when nobody can take it: a ninth controller beside eight guests.
    private func open(_ id: String, _ plan: PlayerPlan?, from source: Source, focus: Choice?) -> Bool {
        (self.plan, opened, asked) = (plan, source, id)
        present = connected
        openedAt = present.first { $0.id == id }.flatMap {
            PlayerPlan.number(of: nil, taking: $0, among: present, in: plan, active: store?.active?.id, keyboardOwnsPlayerOne: keyboard)
        }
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
            if pad == nil, !isAboutKeyboard { close() }
        }
    }

    private func answer(_ id: UUID?, pin: String? = nil) {
        let pad = connected.first { $0.id == asked }
        guard let source = opened, pad != nil || isAboutKeyboard else { return close() }
        let active = store?.active?.id
        let next = if let pad {
            PlayerPlan.taking(pad, by: id, place: place, among: connected, joined: joined, in: plan, active: active,
                              keyboardOwnsPlayerOne: keyboard)
        } else {
            PlayerPlan.takingKeyboard(by: id, among: connected, in: plan, active: active)
        }
        saving = true
        Task {
            defer { saving = false }
            do {
                if let next {
                    try await source.write(next)
                    plan = next
                }
                // Before the unlock: it counts only for the profile as it is then, and this changes the profile.
                if let id, let pad, source.remembers {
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
