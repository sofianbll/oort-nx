import AppKit
import OortLibrary

/// Brings Oort NX back when the player holds Menu on the controller in the app it sent them to (`ControllerReturn`),
/// and by itself once a sign-in in the browser has succeeded. The controller is heard in the background only meanwhile.
@MainActor final class OutsideReturn {
    static let shared = OutsideReturn()

    private var rule = ControllerReturn()
    private var signIns = 0
    private var timer: Timer?
    private var tokens: [NSObjectProtocol] = []

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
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
            // A hold begun in one app does not end in another.
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                              object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.letGo() }
            },
        ]
    }

    /// Oort NX is about to open `app`. With the keyboard or the mouse in hand, they bring it back.
    func sentOut(to app: String?) {
        guard let app, !tokens.isEmpty, GameControllerService.shared.controllerInHand else { return }
        change { $0.sentOut(to: app, at: Self.now) }
    }

    /// The sign-in opens the browser when it is ready, maybe after a question of macOS.
    func signInBegan() { signIns += 1 }

    /// A sign-in refused or given up leaves the player where they are.
    func signInEnded(_ succeeded: Bool) {
        signIns = max(0, signIns - 1)
        if succeeded, let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier, rule.isAway(in: front) { comeBack(from: front) }
    }

    private func lostFront() {
        if signIns > 0 { sentOut(to: OutsideOort.browser) }
        change { $0.lostFront(at: Self.now) }
    }

    private func change(_ update: (inout ControllerReturn) -> Void) {
        let listened = rule.place != nil
        update(&rule)
        let listens = rule.place != nil
        guard listens != listened else { return }
        GameControllerService.shared.listenInBackground(listens)
        if !listens { stopTimer() }
    }

    private func hear(_ button: ControllerButton, _ pressed: Bool) {
        guard button == .menu, rule.place != nil else { return }
        letGo()
        guard pressed else { return }
        rule.press(at: Self.now)
        let timer = Timer(timeInterval: ControllerReturn.holdTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.held() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func held() {
        stopTimer()
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        if rule.returns(at: Self.now, from: front), let front { comeBack(from: front) }
    }

    private func letGo() {
        stopTimer()
        rule.release()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    /// A request: macOS may keep the other app in front, and the player can hold the button again. The second try of
    /// `LibraryWindow` is for that app alone, never for one that came forward since.
    private func comeBack(from place: String) {
        LibraryWindow.comeForward { $0 != NSRunningApplication.current && $0.bundleIdentifier != place }
    }
}
