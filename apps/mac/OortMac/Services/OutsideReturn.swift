import AppKit
import OortLibrary

/// Brings Oort NX back when the player holds Menu on the controller, from the page, the folder or the app it sent them
/// to (`ControllerReturn`), and by itself once a sign-in in the browser is over. The controller is heard in the
/// background only meanwhile; a game is never left.
@MainActor final class OutsideReturn {
    static let shared = OutsideReturn()

    private var rule = ControllerReturn()
    private var signIns = 0
    private var timer: Timer?
    private var tokens: [NSObjectProtocol] = []
    private var isGame: @MainActor (NSRunningApplication) -> Bool = { _ in false }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start(isGame: @escaping @MainActor (NSRunningApplication) -> Bool) {
        self.isGame = isGame
        guard tokens.isEmpty else { return }
        GameControllerService.shared.onAwayButton = { [weak self] button, pressed in
            MainActor.assumeIsolated { self?.hear(button, pressed) }
        }
        let center = NotificationCenter.default
        tokens = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lostFront() }
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.change { $0.cameBack() } }
            },
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                              object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.noteFront() }
            },
        ]
    }

    /// Oort NX is about to open something else. With the keyboard or the mouse in hand, they bring it back.
    func sentOut() {
        guard !tokens.isEmpty, GameControllerService.shared.controllerInHand else { return }
        change { $0.sentOut(at: Self.now) }
    }

    /// A sign-in opens the browser when it is ready, maybe after a question of macOS: until it ends, whatever takes
    /// the front is part of it.
    func signInBegan() { signIns += 1 }

    func signInEnded() {
        signIns = max(0, signIns - 1)
        guard let front = Self.front, rule.isAway(in: front.bundleIdentifier) else { return }
        comeBack(from: front)
    }

    /// The app in front, unless it is Oort NX.
    private static var front: NSRunningApplication? {
        guard let app = NSWorkspace.shared.frontmostApplication, app != NSRunningApplication.current else { return nil }
        return app
    }

    private func lostFront() {
        if signIns > 0 { sentOut() }
        change { $0.lostFront(at: Self.now) }
        noteFront()
    }

    private func noteFront() {
        guard rule.listens, let id = Self.front?.bundleIdentifier else { return }
        rule.cameForward(id)
    }

    private func change(_ update: (inout ControllerReturn) -> Void) {
        let listened = rule.listens
        update(&rule)
        guard rule.listens != listened else { return }
        GameControllerService.shared.listenInBackground(rule.listens)
        if !rule.listens { stopTimer() }
    }

    private func hear(_ button: ControllerButton, _ pressed: Bool) {
        guard button == .menu, rule.listens else { return }
        stopTimer()
        guard pressed else { return rule.release() }
        rule.press(at: Self.now)
        let timer = Timer(timeInterval: ControllerReturn.holdTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.held() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func held() {
        stopTimer()
        guard let front = Self.front, rule.returns(at: Self.now, from: front.bundleIdentifier) else { return }
        comeBack(from: front)
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// A request: macOS may keep the other app in front. The player can hold the button again.
    private func comeBack(from front: NSRunningApplication) {
        guard !isGame(front) else { return }
        LibraryWindow.comeForward(unlessFront: isGame)
    }
}
