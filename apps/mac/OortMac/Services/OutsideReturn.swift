import AppKit
import OortLibrary

/// Brings Oort NX back when the player holds Menu on the controller in the app it sent them to (`ControllerReturn`),
/// and by itself once a sign-in in the browser has succeeded. The controller is heard in the background only meanwhile.
@MainActor final class OutsideReturn {
    static let shared = OutsideReturn()

    private var rule = ControllerReturn()
    private var signIn: (id: UUID, browser: String, browserOpenedExternally: Bool)?
    private var timer: Timer?
    private var tokens: [NSObjectProtocol] = []

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    func start() {
        guard tokens.isEmpty else { return }
        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        tokens = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.lostFront() }
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    if self?.rule.place != nil { self?.reset() }
                }
            },
            workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { self?.frontChanged(to: app?.bundleIdentifier) }
            },
            workspace.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reset() }
            },
        ]
    }

    /// Oort NX is about to open `app`. With the keyboard or the mouse in hand, they bring it back.
    func sentOut(to app: String?) {
        guard !tokens.isEmpty, NSApp?.isActive == true else { return }
        guard let app, GameControllerService.shared.controllerInHand else { reset(); return }
        if signIn?.browser != app { signIn = nil }
        change { $0.sentOut(to: app, at: Self.now) }
    }

    func signInBegan(browserOpenedExternally: Bool = false) -> UUID? {
        guard !tokens.isEmpty, NSApp?.isActive == true, GameControllerService.shared.controllerInHand,
              let browser = OutsideOort.browser else { return nil }
        let id = UUID()
        signIn = (id, browser, browserOpenedExternally)
        return id
    }

    /// A sign-in refused or given up leaves the player where they are.
    func signInEnded(_ id: UUID?, succeeded: Bool) {
        guard let signIn, signIn.id == id else { return }
        self.signIn = nil
        guard let front = NSWorkspace.shared.frontmostApplication,
              rule.returnsAfterSignIn(succeeded: succeeded, browser: signIn.browser, front: front.bundleIdentifier) else { return }
        comeBack(from: front)
    }

    private func lostFront() {
        // Only rclone opens the browser itself. Wait for the player to leave before starting the opening deadline.
        if let signIn, signIn.browserOpenedExternally, !rule.hasDestination {
            change { $0.sentOut(to: signIn.browser, at: Self.now) }
        }
    }

    private func frontChanged(to app: String?) {
        let hadDestination = rule.hasDestination
        change { $0.frontChanged(to: app, at: Self.now) }
        if hadDestination && !rule.hasDestination { signIn = nil }
    }

    func reset() {
        signIn = nil
        change { $0.cameBack() }
    }

    private func change(_ update: (inout ControllerReturn) -> Void) {
        let listened = rule.place != nil
        update(&rule)
        let listens = rule.place != nil
        guard listens != listened else { return }
        let controller = GameControllerService.shared
        controller.onAwayMenu = listens ? { [weak self] pressed in
            MainActor.assumeIsolated { self?.hearMenu(pressed) }
        } : nil
        controller.listenInBackground(listens)
        if !listens { stopTimer() }
    }

    private func hearMenu(_ pressed: Bool) {
        letGo()
        guard pressed, let front = NSWorkspace.shared.frontmostApplication, front.bundleIdentifier == rule.place else { return }
        rule.press(at: Self.now)
        let timer = Timer(timeInterval: ControllerReturn.holdTime, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.held() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func held() {
        stopTimer()
        if let front = NSWorkspace.shared.frontmostApplication,
           rule.returns(at: Self.now, from: front.bundleIdentifier) { comeBack(from: front) }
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
    private func comeBack(from app: NSRunningApplication) {
        LibraryWindow.comeForward { $0 != NSRunningApplication.current && $0 != app }
    }
}
