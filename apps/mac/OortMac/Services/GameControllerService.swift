import Foundation
import AppKit
import Carbon.HIToolbox
import Combine
import OortLibrary

extension SelenePoint {
    init(_ point: CGPoint) { self.init(x: point.x, y: point.y) }
}

final class GameControllerService: ObservableObject {
    static let shared = GameControllerService()

    enum AssignmentEvent: Equatable { case button(String), cancelled, timedOut }
    private struct Assignment {
        let token: UUID
        let receive: (AssignmentEvent) -> Void
        var cancelling = false
    }
    private var assignment: Assignment?
    private var assignmentTimer: Timer?
    private struct ButtonWait {
        let token: UUID
        let connectionID: String
        let buttons: Set<ControllerButton>
        let timer: Timer
        let receive: (ControllerButton?) -> Void
    }
    private var buttonWait: ButtonWait?
    private var playerJoining: (owner: UUID, consume: (String) -> Bool)?
    private var joiningHID: ObjectIdentifier?

    @Published var isGamepadConnected: Bool = false
    @Published var activeControllerName: String = "No Gamepad Connected"
    @Published var activeBrand: GamepadBrand = .generic
    /// Reported glyphs (including system remapping); the brand supplies missing glyphs.
    @Published var buttonSymbols: [PromptButton: String] = [:]
    /// The last thing used, shared by every prompt: a button, a key, a click or a real move of the mouse.
    @Published private(set) var inputInHand = InputInHand()
    /// The controller the prompts name, or none while the keyboard or the mouse leads.
    var padInHand: ConnectedPad { ConnectedPad(connected: controllerInHand, brand: activeBrand) }
    var pointerInHand: Bool { inputInHand.device == .pointer }
    var controllerInHand: Bool { inputInHand.usesController(connected: isGamepadConnected) }
    @Published private(set) var menuHoldStartedAt: TimeInterval?
    /// What the hold will do, for the ring that fills while it lasts.
    @Published private(set) var holdAction: GamepadAction?
    @Published private(set) var connectedControllers: [ConnectedController] = []
    @Published private(set) var homeAccess: ControllerHomeAccess = .disconnected
    var canOpenHomeSettings: Bool { (gcSource as? GCControllerSource)?.canOpenHomeSettings == true }
    func openHomeSettings() { (gcSource as? GCControllerSource)?.openHomeSettings() }
    private let buttonPresses = PassthroughSubject<String, Never>()
    var controllerButtonPresses: AnyPublisher<String, Never> { buttonPresses.eraseToAnyPublisher() }
    private let activity = PassthroughSubject<Void, Never>()
    var controllerActivity: AnyPublisher<Void, Never> { activity.eraseToAnyPublisher() }

    var onAction: ((GamepadAction) -> Void)?
    var onPadUse: (() -> Bool)?
    /// Menu pressed or released while another app is in front (`OutsideReturn`).
    var onAwayMenu: ((Bool) -> Void)?
    private var awayMenuPad: ObjectIdentifier?
    var layout = GamepadLayout.arcane {
        didSet { if layout != oldValue { resetInput() } }
    }
    var isBrowsing: () -> Bool = { false }
    /// A notice shows and its keys can be reached.
    var showsNotice: () -> Bool = { false }

    private let deadzoneKey = "NXNative_ControllerDeadzone"
    @Published private(set) var deadzone: Float = 0.35
    var legacyDeadzone: Double {
        guard let preferences, preferences.object(forKey: deadzoneKey) != nil else { return 0.35 }
        return min(max(preferences.double(forKey: deadzoneKey), 0.10), 0.80)
    }
    func useDeadzone(_ value: Double?) {
        let next = Float(min(max(value ?? legacyDeadzone, 0.10), 0.80))
        if next != deadzone { deadzone = next }
    }

    private var isAppActive = true
    private var repeats = DirectionRepeat()
    private var repeatTimer: Timer?

    private let gcSource: ControllerSource
    private let hidSource: ControllerSource
    private let preferences: UserDefaults?
    private var gcPads: [ObjectIdentifier: ControllerIdentity] = [:]
    /// The pad last pressed leads; until one is, the first that macOS lists.
    private var lastUsed: ObjectIdentifier?
    private var gcPad: ControllerIdentity? {
        if let lastUsed, let pad = gcPads[lastUsed] { return pad }
        return gcSource.preferredID.flatMap { gcPads[$0] }
    }
    private var roster = ControllerRoster()
    /// GameController views drawn on the HID card of a pad of the same model (`pairForDrawing`).
    private var drawnOn: [ObjectIdentifier: ObjectIdentifier] = [:]
    private var lastPress: (id: ObjectIdentifier, fromHID: Bool, time: TimeInterval, crowded: Bool)?
    private var visibleControllers: [ControllerRoster.Entry] = []
    /// Each connected controller's own hands, by connection, once something draws it (`live(for:)`).
    private var lives: [String: ControllerLive] = [:]
    private var sleeping = false
    private var statusTimer: Timer?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private struct HIDPad {
        let identity: ControllerIdentity
        var admission: ControllerArbitration.HID
    }
    private var hidPads: [HIDPad] = []
    private var eligibleHID: [ControllerIdentity] = []
    private var fallbackTimer: Timer?
    private var activePad: ControllerIdentity?
    private var inputGeneration = 0
    private var handMonitor: Any?
    /// Tracked apart so that a moving pointer publishes only when the hand really changes.
    private var hand = InputInHand()

    private struct PendingHold {
        let binding: GamepadLayout.Binding
        var detector = HoldDetector()
    }
    private var holds: [ControllerButton: PendingHold] = [:]
    private var holdTimers: [ControllerButton: Timer] = [:]
    private var settingsHoldButton: ControllerButton?

    private convenience init() {
        #if DEBUG
        if AppData.integrationFixtureHome != nil || ProcessInfo.processInfo.environment["OORT_HEADLESS_INPUT"] == "1" {
            self.init(gcSource: EmptyControllerSource(), hidSource: EmptyControllerSource())
            return
        }
        #endif
        self.init(gcSource: GCControllerSource(), hidSource: HIDControllerSource(), preferences: AppData.preferences)
    }

    // Fakes pass no preferences and never initialize AppKit or enumerate hardware.
    init(gcSource: ControllerSource, hidSource: ControllerSource, preferences: UserDefaults? = nil) {
        self.gcSource = gcSource
        self.hidSource = hidSource
        self.preferences = preferences
        if preferences != nil {
            useDeadzone(nil)
            isAppActive = NSApplication.shared.isActive
            observe(NotificationCenter.default, NSApplication.didBecomeActiveNotification) { service in
                service.awayMenuPad = nil
                service.isAppActive = true
                service.refreshControllers()
            }
            observe(NotificationCenter.default, NSApplication.didResignActiveNotification) { $0.lostFront() }
            let workspace = NSWorkspace.shared.notificationCenter
            observe(workspace, NSWorkspace.willSleepNotification) { $0.suspendControllers() }
            observe(workspace, NSWorkspace.didWakeNotification) { $0.resumeControllers() }
            watchHand()
        }
        gcSource.onEvent = { [weak self] in self?.handle($0, fromHID: false) }
        (gcSource as? GCControllerSource)?.onHomeAccess = { [weak self] access in
            guard let self else { return }
            self.homeAccess = access
            self.resetInput()
        }
        hidSource.onEvent = { [weak self] in self?.handle($0, fromHID: true) }
        gcSource.start()
        hidSource.start()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         _ action: @escaping (GameControllerService) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { action(self) }
        }
        observers.append((center, token))
    }

    func lostFront() {
        isAppActive = false
        finishAssignment(event: .cancelled)
        finishButtonWait(answer: .some(nil))
        resetInput()
        let lives = Array(lives.values)
        onMain { lives.forEach { $0.reset() } }
    }

    func listenInBackground(_ on: Bool) {
        if !on { awayMenuPad = nil }
        gcSource.listenInBackground(on)
    }

    private func awayMenu(_ pressed: Bool, from id: ObjectIdentifier) {
        // A release from a different controller cannot end this hold.
        if pressed {
            guard onAwayMenu != nil, awayMenuPad == nil, activePad?.id == id else { return }
            awayMenuPad = id
        } else {
            guard awayMenuPad == id else { return }
            awayMenuPad = nil
        }
        onAwayMenu?(pressed)
    }

    /// Installed before the screen monitors so they share device tracking and confirmation repeat filtering.
    private func watchHand() {
        let events: NSEvent.EventTypeMask = [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
                                             .mouseMoved]
        handMonitor = NSEvent.addLocalMonitorForEvents(matching: events) { [weak self] event in
            guard let self else { return event }
            return self.monitorHand(event)
        }
    }

    func monitorHand(_ event: NSEvent) -> NSEvent? {
        handUsed(event)
        guard event.type == .keyDown, event.isARepeat else { return event }
        let responder = event.window?.firstResponder
        switch Int(event.keyCode) {
        case kVK_Return, kVK_ANSI_KeypadEnter:
            // Return is ordinary text only in a multiline editor.
            return (responder as? NSTextView)?.isFieldEditor == false ? event : nil
        case kVK_Space:
            return responder is NSText ? event : nil
        default:
            return event
        }
    }

    func handUsed(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            PointerAnchor.location = SelenePoint(NSEvent.mouseLocation)
            useHand { $0.keyPressed() }
        case .mouseMoved:
            let distance = hypot(event.deltaX, event.deltaY)
            useHand { $0.pointerMoved(by: distance, at: event.timestamp) }
        case .scrollWheel:
            // Momentum keeps arriving after the fingers have left.
            if event.momentumPhase.isEmpty, event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0 { useHand { $0.pointerUsed() } }
        default: useHand { $0.pointerUsed() }
        }
    }

    private func useHand(_ change: (inout InputInHand) -> Void) {
        change(&hand)
        if hand.device != inputInHand.device { inputInHand = hand }
    }

    deinit {
        if let handMonitor { NSEvent.removeMonitor(handMonitor) }
        for (center, token) in observers { center.removeObserver(token) }
        statusTimer?.invalidate()
        fallbackTimer?.invalidate()
        assignmentTimer?.invalidate()
    }

    /// Lease the input before it is turned into menu, Home, View or navigation actions.
    func waitForAssignment(timeout: TimeInterval = 12, receive: @escaping (AssignmentEvent) -> Void) -> (() -> Void)? {
        guard assignment == nil, isAppActive, !sleeping else { return nil }
        let token = UUID()
        resetInput()
        assignment = .init(token: token, receive: receive)
        let timer = Timer(timeInterval: timeout, repeats: false) { [weak self] _ in
            self?.finishAssignment(token, event: .timedOut)
        }
        RunLoop.main.add(timer, forMode: .common)
        assignmentTimer = timer
        return { [weak self] in self?.finishAssignment(token) }
    }

    /// The next button of one controller, among those a screen can use. Until it comes no controller moves the menus, so
    /// B can be the answer too. Nil when it gave up: too long, the controller or Oort left.
    func waitForButton(on connectionID: String, among buttons: Set<ControllerButton>, timeout: TimeInterval = 12,
                       receive: @escaping (ControllerButton?) -> Void) -> (() -> Void)? {
        guard buttonWait == nil, assignment == nil, isAppActive, !sleeping,
              visibleControllers.contains(where: { $0.connectionID == connectionID }) else { return nil }
        let token = UUID()
        resetInput()
        let timer = Timer(timeInterval: timeout, repeats: false) { [weak self] _ in self?.finishButtonWait(token, answer: .some(nil)) }
        RunLoop.main.add(timer, forMode: .common)
        buttonWait = .init(token: token, connectionID: connectionID, buttons: buttons, timer: timer, receive: receive)
        return { [weak self] in self?.finishButtonWait(token) }
    }

    /// `answer` is `.some(nil)` when the wait gave up; without one the screen itself stopped it and hears nothing.
    private func finishButtonWait(_ token: UUID? = nil, answer: ControllerButton??  = .none) {
        guard let waiting = buttonWait, token == nil || token == waiting.token else { return }
        buttonWait = nil
        waiting.timer.invalidate()
        resetInput()
        if let answer { waiting.receive(answer) }
    }

    private func takeForButtonWait(_ id: ObjectIdentifier, _ input: ControllerInputChange, fromHID: Bool) {
        guard let waiting = buttonWait, case let .button(button, true) = input, waiting.buttons.contains(button),
              card(of: id, fromHID: fromHID)?.connectionID == waiting.connectionID else { return }
        // The rest of the same report still belongs to the wait.
        DispatchQueue.main.async { [weak self] in self?.finishButtonWait(waiting.token, answer: button) }
    }

    /// Only the visible Players page may claim the first press of an unassigned pad.
    func watchPlayerJoining(_ consume: @escaping (String) -> Bool) -> () -> Void {
        let owner = UUID()
        playerJoining = (owner, consume)
        return { [weak self] in
            if self?.playerJoining?.owner == owner { self?.playerJoining = nil }
        }
    }

    private func finishAssignment(_ token: UUID? = nil, event: AssignmentEvent? = nil) {
        guard let waiting = assignment, token == nil || token == waiting.token else { return }
        assignment = nil
        assignmentTimer?.invalidate()
        assignmentTimer = nil
        resetInput()
        if let event { waiting.receive(event) }
    }

    @discardableResult
    func identify(_ connectionID: String) -> Bool {
        guard !sleeping,
              let entry = visibleControllers.first(where: { $0.connectionID == connectionID }) else { return false }
        if let id = entry.secondaryGCID, gcSource.identify(id) { return true }
        return source(for: entry).identify(entry.controller.id)
    }

    func suspendControllers() {
        guard !sleeping else { return }
        sleeping = true
        if let awayMenuPad { awayMenu(false, from: awayMenuPad) }
        finishAssignment(event: .cancelled)
        finishButtonWait(answer: .some(nil))
        roster.suspend()
        drawnOn.removeAll()
        lastPress = nil
        gcPads.removeAll()
        lastUsed = nil
        hidPads.removeAll()
        selectController()
        resetInput()
        gcSource.stop()
        hidSource.stop()
        updateRoster()
    }

    func resumeControllers() {
        guard sleeping else { return }
        sleeping = false
        gcSource.start()
        hidSource.start()
    }

    func refreshControllers() {
        guard !sleeping else { return }
        gcSource.refresh()
        hidSource.start()
        selectController()
        updateRoster()
    }

    private func handle(_ event: ControllerSourceEvent, fromHID: Bool) {
        guard !sleeping else { return }
        switch event {
        case let .connected(identity, claimedByGC):
            roster.connect(identity, isHID: fromHID, claimedByGC: claimedByGC)
            if fromHID {
                if identity.supportsNavigation && !hidPads.contains(where: { $0.identity.id == identity.id }) {
                    hidPads.append(HIDPad(identity: identity,
                                          admission: .init(name: identity.name, claimedByGC: claimedByGC,
                                                           connectedAt: ProcessInfo.processInfo.systemUptime)))
                }
            } else if identity.supportsNavigation {
                gcPads[identity.id] = identity
            }
        case let .disconnected(id):
            lastPress = nil
            if !isAppActive { awayMenu(false, from: id) }
            roster.disconnect(id)
            if lastUsed == id { lastUsed = nil }
            if fromHID {
                hidPads.removeAll { $0.identity.id == id }
            } else {
                gcPads.removeValue(forKey: id)
            }
        case let .trigger(id, button, value):
            draw(id, fromHID: fromHID) { $0.pull(button, value) }
            if activePad?.id == id, isAppActive { onLive { $0.pull(button, value) } }
            return
        case let .input(id, input):
            guard isAppActive else {
                if case let .button(.menu, pressed) = input { awayMenu(pressed, from: id) }
                return
            }
            if !fromHID, case .button(_, true) = input { pairForDrawing(id, fromHID: false) }
            draw(id, fromHID: fromHID) { $0.receive(input) }
            if buttonWait != nil { return takeForButtonWait(id, input, fromHID: fromHID) }
            if let waiting = assignment {
                if case let .button(button, true) = input {
                    if button == .b, id == activePad?.id {
                        assignment?.cancelling = true
                        // HID delivers the raw press before the mapped changes in the same report.
                        DispatchQueue.main.async { [weak self] in self?.finishAssignment(waiting.token, event: .cancelled) }
                    } else if !fromHID { queueAssignment(id, fromHID: false) }
                }
                return
            }
            if !fromHID, case .button(_, true) = input {
                emitButtonPress(id)
                if consumePlayerJoining(id, fromHID: false) { return }
            }
            if fromHID, joiningHID == id { return }
            if activePad?.id != id, !fromHID, Self.takesOver(input) { takeOver(id) }
            if activePad?.id == id { handleInput(input) }
            return
        case let .buttonPressed(id):
            guard isAppActive else { return }
            if fromHID { pairForDrawing(id, fromHID: true) }
            if buttonWait != nil { return }
            if assignment != nil { queueAssignment(id, fromHID: fromHID) }
            else {
                emitButtonPress(id)
                if consumePlayerJoining(id, fromHID: fromHID), fromHID {
                    // HID sends mapped changes synchronously after the raw press in the same report.
                    joiningHID = id
                    DispatchQueue.main.async { [weak self] in self?.joiningHID = nil }
                } else if fromHID, activePad?.id != id, eligibleHID.contains(where: { $0.id == id }) {
                    // Its mapped changes start with the next report: this press only wakes it.
                    takeOver(id)
                }
            }
            return
        }
        selectController()
        updateRoster()
    }

    /// A press, or a stick pushed right over: a second pad lying on the sofa never takes the menus.
    private static func takesOver(_ input: ControllerInputChange) -> Bool {
        switch input {
        case let .button(_, pressed): pressed
        case let .leftStick(stick), let .rightStick(stick): (stick * stick).sum() >= 0.64
        }
    }

    private func takeOver(_ id: ObjectIdentifier) {
        guard isAppActive else { return }
        lastUsed = id
        gcSource.prefer(id)
        selectController()
    }

    private func queueAssignment(_ id: ObjectIdentifier, fromHID: Bool) {
        guard let waiting = assignment, let entry = visibleControllers.first(where: {
            $0.controller.id == id || (!fromHID && $0.secondaryGCID == id)
        }),
        // For a proven pair use the GC activity once, not its duplicate HID event.
        !fromHID || entry.secondaryGCID == nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.assignment?.token == waiting.token, self.assignment?.cancelling == false,
                  self.visibleControllers.contains(where: { $0.connectionID == entry.connectionID }) else { return }
            self.finishAssignment(waiting.token, event: .button(entry.connectionID))
        }
    }

    private func emitButtonPress(_ id: ObjectIdentifier) {
        guard isAppActive,
              let entry = visibleControllers.first(where: { $0.controller.id == id }) else { return }
        buttonPresses.send(entry.connectionID)
    }

    private func consumePlayerJoining(_ id: ObjectIdentifier, fromHID: Bool) -> Bool {
        guard isAppActive, let playerJoining,
              let entry = visibleControllers.first(where: {
                  $0.controller.id == id || (!fromHID && $0.secondaryGCID == id)
              }),
              // A proven pair uses the GC event so the same press cannot navigate after joining.
              !fromHID || entry.secondaryGCID == nil else { return false }
        return playerJoining.consume(entry.connectionID)
    }

    private func source(for entry: ControllerRoster.Entry) -> ControllerSource { entry.isHID ? hidSource : gcSource }

    /// What a connected controller's hands are doing, for its own drawing. Every controller is read, not only the one
    /// that navigates; nothing here moves the focus.
    @MainActor func live(for connectionID: String) -> ControllerLive {
        if let live = lives[connectionID] { return live }
        let live = ControllerLive()
        lives[connectionID] = live
        return live
    }

    /// Each pad draws from one source, so two calibrations never fight over its sticks: GameController when it reads
    /// the whole pad, HID otherwise. Of most pads GameController knows, HID only says that a button was pressed.
    private func draw(_ id: ObjectIdentifier, fromHID: Bool, _ change: @escaping @MainActor (ControllerLive) -> Void) {
        guard isAppActive, !lives.isEmpty, let entry = card(of: id, fromHID: fromHID),
              let live = lives[entry.connectionID] else { return }
        onMain { change(live) }
    }

    /// The card this source is the one to read, as `draw` says; nil when the other source reads it.
    private func card(of id: ObjectIdentifier, fromHID: Bool) -> ControllerRoster.Entry? {
        let card = drawnOn[id] ?? id
        guard let entry = visibleControllers.first(where: { $0.controller.id == card || $0.secondaryGCID == card }) else { return nil }
        let view = entry.isHID ? entry.secondaryGCID : entry.controller.id
        let hasGameController = view.map { gcPads[$0] != nil } ?? drawnOn.values.contains(entry.controller.id)
        return fromHID != hasGameController ? entry : nil
    }

    /// Of two pads of the same model, nothing says which GameController view is which HID card (`ControllerRoster`): a
    /// press both sources report together pairs them, for the drawing and nothing else. A later press corrects it.
    private func pairForDrawing(_ id: ObjectIdentifier, fromHID: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let last = lastPress, now - last.time < 0.05 else {
            lastPress = (id, fromHID, now, crowded: false)
            return
        }
        // Two pads pressed at once say nothing: the next press alone will.
        guard last.fromHID != fromHID, !last.crowded else {
            lastPress = (id, fromHID, now, crowded: last.crowded || last.id != id)
            return
        }
        lastPress = nil
        let (gc, hid) = fromHID ? (last.id, id) : (id, last.id)
        guard drawnOn[gc] != hid, let pad = gcPads[gc], !visibleControllers.contains(where: {
            $0.controller.id == gc || $0.secondaryGCID == gc
        }), visibleControllers.contains(where: {
            $0.controller.id == hid && $0.secondaryGCID == nil && $0.controller.modelKey == pad.modelKey
        }), !hidPads.contains(where: { $0.identity.id == hid }) else { return }
        let wrong = drawnOn[gc]
        drawnOn = drawnOn.filter { $0.value != hid }
        drawnOn[gc] = hid
        letGo(visibleControllers.filter { $0.controller.id == hid || $0.controller.id == wrong })
    }

    /// Cards read from another view than before drop what that one held: its releases no longer reach them.
    private func letGo(_ entries: [ControllerRoster.Entry]) {
        for entry in entries {
            if let live = lives[entry.connectionID] { onMain { live.reset() } }
        }
    }

    /// Lights each controller's player number (`ControllerPlayerNumbers`), by connection; no number turns them off.
    /// Only while Oort is in front: in a game, the engine lights them itself. A pad read only through HID has no
    /// lights here, as the launcher sends it no output report.
    func showPlayerNumbers(_ numbers: [String: Int]) {
        guard isAppActive, !sleeping else { return }
        var shown: Set<ObjectIdentifier> = []
        for entry in visibleControllers {
            guard let id = entry.isHID ? entry.secondaryGCID : entry.controller.id else { continue }
            gcSource.showPlayer(id, numbers[entry.connectionID])
            shown.insert(id)
        }
        // A pad that a second one of its model made impossible to tell apart drops the number it had.
        for id in gcPads.keys where !shown.contains(id) { gcSource.showPlayer(id, nil) }
    }

    private func updateRoster() {
        let visible = roster.visible
        let before = Dictionary(visibleControllers.map { ($0.connectionID, $0.secondaryGCID) }) { first, _ in first }
        let links = drawnOn
        drawnOn = links.filter { gc, hid in
            gcPads[gc] != nil && !visible.contains { $0.controller.id == gc }
                && visible.contains { $0.controller.id == hid && $0.secondaryGCID == nil }
        }
        letGo(visible.filter { entry in
            guard let was = before[entry.connectionID] else { return false }
            let id = entry.controller.id
            return was != entry.secondaryGCID || (links.values.contains(id) && !drawnOn.values.contains(id))
        })
        visibleControllers = visible
        let present = Set(visible.map(\.connectionID))
        lives = lives.filter { present.contains($0.key) }
        if let buttonWait, !present.contains(buttonWait.connectionID) { finishButtonWait(answer: .some(nil)) }
        hidSource.observe(Set(visible.filter(\.isHID).map(\.controller.id)))
        let current = roster.snapshot(visible) { entry in
            let primary = source(for: entry).status(entry.controller.id)
            guard let id = entry.secondaryGCID else { return primary }
            let secondary = gcSource.status(id)
            return ControllerStatus(batteryLevel: primary.batteryLevel ?? secondary.batteryLevel,
                                    isCharging: primary.isCharging ?? secondary.isCharging,
                                    canIdentifyWithLights: primary.canIdentifyWithLights || secondary.canIdentifyWithLights,
                                    canIdentifyWithRumble: primary.canIdentifyWithRumble || secondary.canIdentifyWithRumble)
        }
        if connectedControllers != current { connectedControllers = current }
        if current.isEmpty {
            statusTimer?.invalidate()
            statusTimer = nil
        } else if statusTimer == nil {
            let timer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in self?.updateRoster() }
            RunLoop.main.add(timer, forMode: .common)
            statusTimer = timer
        }
    }

    private func selectController() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        let now = ProcessInfo.processInfo.systemUptime
        let gcNames = gcPads.values.compactMap(\.name)
        var eligible: [ControllerIdentity] = []
        var deadline: TimeInterval?
        for index in hidPads.indices {
            switch hidPads[index].admission.admission(gcNames: gcNames, at: now) {
            case .gameController: break
            case .hid: eligible.append(hidPads[index].identity)
            case let .wait(until): deadline = min(deadline ?? until, until)
            }
        }
        eligibleHID = eligible
        if let deadline {
            let timer = Timer(timeInterval: max(0, deadline - now), repeats: false) { [weak self] _ in
                self?.refreshControllers()
            }
            RunLoop.main.add(timer, forMode: .common)
            fallbackTimer = timer
        }
        if let pad = eligible.first(where: { $0.id == lastUsed }), hidSource.select(pad.id) { return setActive(pad) }
        switch ControllerArbitration.preferred(hasGameController: gcPad != nil, hasHID: !eligible.isEmpty) {
        case .gameController:
            hidSource.select(nil)
            setActive(gcPad)
            return
        case .hid:
            if let activePad, eligible.contains(activePad) { return }
            setActive(eligible.first { hidSource.select($0.id) })
        case .wait, nil:
            hidSource.select(nil)
            setActive(nil)
        }
    }

    private func setActive(_ pad: ControllerIdentity?) {
        if activePad?.id != pad?.id {
            resetInput()
        }
        guard activePad != pad else { return }
        activePad = pad
        isGamepadConnected = pad != nil
        activeControllerName = pad.map { $0.name ?? L10n.text("Gamepad") } ?? "No Gamepad Connected"
        activeBrand = pad?.brand ?? .generic
        buttonSymbols = pad?.symbols ?? [:]
    }

    /// Sources report on the main thread; a late one waits its turn rather than stopping the app.
    private func onLive(_ change: @escaping @MainActor (ControllerLive) -> Void) {
        onMain { change(.shared) }
    }

    private func onMain(_ change: @escaping @MainActor () -> Void) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { change() }
        } else {
            DispatchQueue.main.async { change() }
        }
    }

    private func handleInput(_ input: ControllerInputChange) {
        guard isAppActive else { return }
        onLive { $0.receive(input) }
        switch input {
        case let .leftStick(stick): move(repeats.stick(stick, deadzone: deadzone, from: .leftStick))
        case let .rightStick(stick): move(repeats.stick(stick, deadzone: deadzone, from: .rightStick))
        case let .button(button, pressed):
            if let direction = Self.directions[button] {
                if pressed {
                    move(repeats.press(direction, from: .pad) ? direction : nil)
                } else {
                    repeats.release(direction, from: .pad)
                    move(nil)
                }
                return
            }
            if pressed { activity.send(()) }
            guard let binding = binding(for: button) else { return }
            if binding.release || holds[button] != nil {
                handleHold(binding, pressed: pressed)
            } else if pressed {
                triggerAction(binding.tap)
            }
        }
    }

    private func binding(for button: ControllerButton) -> GamepadLayout.Binding? {
        layout.binding(button, browsing: isBrowsing()).map { showsNotice() ? GamepadLayout.noticeBinding(over: $0) : $0 }
    }

    private static let directions: [ControllerButton: ControllerDirection] = [.up: .up, .down: .down, .left: .left, .right: .right]

    private static func action(_ direction: ControllerDirection) -> GamepadAction {
        switch direction {
        case .up: .navigateUp
        case .down: .navigateDown
        case .left: .navigateLeft
        case .right: .navigateRight
        }
    }

    /// Moves now when a direction is new, then keeps moving while something is held.
    private func move(_ direction: ControllerDirection?) {
        if let direction {
            activity.send(())
            triggerAction(Self.action(direction))
        }
        guard repeats.current != nil else {
            repeatTimer?.invalidate()
            repeatTimer = nil
            return
        }
        // A stick sends many values: only a new direction, or the end of one, starts the wait again.
        if direction != nil || repeatTimer == nil { scheduleRepeat() }
    }

    private func scheduleRepeat() {
        repeatTimer?.invalidate()
        let timer = Timer(timeInterval: repeats.nextDelay, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.repeatTimer = nil
            guard self.isAppActive, let direction = self.repeats.tick() else { return self.repeats.reset() }
            self.triggerAction(Self.action(direction))
            self.scheduleRepeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        repeatTimer = timer
    }

    private func handleHold(_ binding: GamepadLayout.Binding, pressed: Bool) {
        let button = binding.button
        let now = ProcessInfo.processInfo.systemUptime
        guard pressed else {
            var pending = holds.removeValue(forKey: button)
            stopHoldTimer(button)
            let gesture = pending?.detector.release(at: now)
            // The notice left between the press and the release: the tap is still the screen's own.
            let outlived = pending?.binding.hold == .notice && binding.hold == nil && gesture == .tap
            guard pending?.binding.tap == binding.tap, pending?.binding.hold == binding.hold || outlived else { return }
            let action = gesture.flatMap { $0 == .tap ? binding.tap : binding.hold }
            if let action { triggerAction(action) }
            return
        }
        guard holds[button] == nil else { return }
        var pending = PendingHold(binding: binding)
        pending.detector.press(at: now)
        holds[button] = pending
        guard let action = binding.hold else { return }
        settingsHoldButton = button
        holdAction = action
        menuHoldStartedAt = now
        let timer = Timer(timeInterval: HoldDetector.defaultThreshold, repeats: false) { [weak self] _ in
            guard let self, self.holds[button]?.detector.tick(at: ProcessInfo.processInfo.systemUptime) != nil else { return }
            self.stopHoldTimer(button)
            if self.binding(for: button)?.hold == action {
                self.triggerAction(action)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        holdTimers[button] = timer
    }

    private func stopHoldTimer(_ button: ControllerButton) {
        holdTimers.removeValue(forKey: button)?.invalidate()
        if settingsHoldButton == button {
            settingsHoldButton = nil
            menuHoldStartedAt = nil
            holdAction = nil
        }
    }

    private func resetInput() {
        inputGeneration += 1
        holds.removeAll()
        for button in holdTimers.keys { stopHoldTimer(button) }
        repeats.reset()
        repeatTimer?.invalidate()
        repeatTimer = nil
        onLive { $0.reset() }
    }

    private func triggerAction(_ action: GamepadAction) {
        useHand { $0.controllerUsed(at: ProcessInfo.processInfo.systemUptime) }
        if preferences != nil { PointerAnchor.location = SelenePoint(NSEvent.mouseLocation) }
        let generation = inputGeneration
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isAppActive, self.inputGeneration == generation else { return }
            if self.onPadUse?() != true { self.onAction?(action) }
        }
    }
}

#if DEBUG
/// Headless captures never touch the Mac's controller inventory or Home overrides.
final class EmptyControllerSource: ControllerSource {
    var onEvent: ((ControllerSourceEvent) -> Void)?
    /// The controllers a screen asked to identify, for the probes.
    private(set) var identified: [ObjectIdentifier] = []
    func start() {}
    func stop() {}
    func identify(_ id: ObjectIdentifier) -> Bool {
        identified.append(id)
        return true
    }
}
#endif
