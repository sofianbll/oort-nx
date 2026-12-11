import Combine
import Foundation
import OortLibrary

/// What a controller's hands are doing now: `shared` follows the one that navigates, and
/// `GameControllerService.live(for:)` gives each connected one its own. Apart from the service, so only what draws a
/// pad follows every stick value.
@MainActor final class ControllerLive: ObservableObject {
    static let shared = ControllerLive()

    @Published private(set) var held: Set<ControllerButton> = []
    @Published private(set) var left = SIMD2<Float>.zero
    @Published private(set) var right = SIMD2<Float>.zero
    /// How far ZL and ZR are pulled, from 0 to 1, when the controller says it.
    @Published private(set) var triggers: [ControllerButton: Float] = [:]
    /// True while something is held or still fading.
    @Published private(set) var awake = false
    private(set) var released: [ControllerButton: TimeInterval] = [:]
    private var rest: Task<Void, Never>?

    static let fade: TimeInterval = 0.36

    func receive(_ input: ControllerInputChange, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        switch input {
        case let .button(button, pressed):
            if pressed { held.insert(button) } else if held.remove(button) != nil { released[button] = now }
        case let .leftStick(stick): left = stick
        case let .rightStick(stick): right = stick
        }
        wake()
    }

    func pull(_ trigger: ControllerButton, _ value: Float) {
        let value = min(1, max(0, value))
        if value < 0.02 { triggers[trigger] = nil } else { triggers[trigger] = value }
        wake()
    }

    func reset() {
        held = []
        left = .zero
        right = .zero
        triggers = [:]
        released = [:]
        // Nothing is held nor fading any more: the drawing rests.
        rest?.cancel()
        if awake { awake = false }
    }

    /// 1 while held, then out.
    func light(_ button: ControllerButton, at now: TimeInterval) -> Double {
        if held.contains(button) { return 1 }
        guard let since = released[button].map({ now - $0 }), since < Self.fade else { return 0 }
        return 1 - since / Self.fade
    }

    private func wake() {
        awake = true
        rest?.cancel()
        guard held.isEmpty, left == .zero, right == .zero, triggers.isEmpty else { return }
        rest = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.fade + 0.1))
            guard !Task.isCancelled else { return }
            self?.awake = false
        }
    }
}

#if DEBUG
extension ControllerLive {
    /// A pad mid-press, for the gallery.
    static let sample: ControllerLive = {
        let live = ControllerLive()
        for button in [ControllerButton.a, .up, .zr] { live.receive(.button(button, true)) }
        live.receive(.leftStick(SIMD2(0.8, 0.4)))
        return live
    }()
}
#endif
