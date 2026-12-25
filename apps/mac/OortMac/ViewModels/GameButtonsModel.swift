import Combine
import OortLibrary
import SwiftUI

/// One tab per connected controller whose layout is known, with no authority to open a game itself.
@MainActor final class GameButtonsModel: ObservableObject {
    struct Tab: Identifiable {
        let id: String
        let controller: String
        let model: String?
        let kind: ControllerShape.Kind
        let matches: [GamePad.Match]
        var player: String?

        var title: String { [player, controller].compactMap { $0 }.joined(separator: " · ") }
        var needsTranslation: Bool { matches.contains { $0.held != $0.game } }
        /// The letters are at a Switch's places, until the player moves one.
        var byPlace: Bool { !matches.contains(where: \.moved) }
        var rightButton: String? { byPlace ? matches.first { $0.place == .east }?.held : nil }

        var entries: [OortControllerMap.Entry] {
            matches.compactMap { match in
                switch match.place {
                case .up, .down, .left, .right: nil
                case .leftStick where !match.moved: .init(button: match.button, name: match.held, title: L10n.text("Left stick"))
                case .rightStick where !match.moved: .init(button: match.button, name: match.held, title: L10n.text("Right stick"))
                default: .init(button: match.button, name: match.held, title: match.game)
                }
            }
        }
    }

    enum Choice { case play, stop }
    enum Answer: Equatable { case play, back }

    let gameName: String
    @Published private(set) var tabs: [Tab]
    @Published private(set) var selected: String
    @Published private(set) var focus = Choice.play
    let readingScroll = PassthroughSubject<CGFloat, Never>()
    private(set) var unseen: [String]
    private let stop: (String) -> Void
    private var answer: ((Answer) -> Void)?

    init(gameName: String, tabs: [Tab], unseen: [String],
         stop: @escaping (String) -> Void, answer: @escaping (Answer) -> Void) {
        self.gameName = gameName
        self.tabs = tabs
        self.unseen = unseen
        self.stop = stop
        self.answer = answer
        selected = unseen.first ?? tabs.first?.id ?? ""
    }

    var tab: Tab? { tabs.first { $0.id == selected } }
    var canStop: Bool { tab?.model != nil }

    /// An unknown layout or a single Joy-Con (which nxnative turns) has no reliable positional diagram.
    /// `controls` is what the game takes of the player's own buttons (`PlayersLaunch.received`).
    static func tabs(_ controllers: [ConnectedController], pad: GamePad, controls: GameControls = .init()) -> [Tab] {
        controllers.compactMap { controller in
            let kind = ControllerShape.Kind(brand: controller.kind, name: controller.name ?? "")
            guard controller.kind != .generic, kind != .joyConLeft, kind != .joyConRight else { return nil }
            let name = kind == .playstation && controller.name?.contains("DualSense") == true ? "DualSense" : kind.title
            return Tab(id: controller.id, controller: name, model: controller.modelKey, kind: kind,
                       matches: pad.matches(on: ConnectedPad(connected: true, brand: controller.kind), controls: controls))
        }
    }

    func name(_ names: [String: String]) {
        tabs = tabs.map { tab in
            var tab = tab
            tab.player = names[tab.id]
            return tab
        }
    }

    func select(_ id: String) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        selected = id
        if !canStop { focus = .play }
    }

    func handle(_ action: GamepadAction) {
        switch action {
        case .navigateUp: readingScroll.send(-1)
        case .navigateDown: readingScroll.send(1)
        case .navigateLeft: focus = .play
        case .navigateRight: if canStop { focus = .stop }
        case .tabPrevious: step(-1)
        case .tabNext, .contextAction: step(1)
        case .confirm: perform(focus)
        case .cancel: finish(.back)
        default: break
        }
    }

    func perform(_ choice: Choice) {
        guard answer != nil else { return }
        switch choice {
        case .play: finish(.play)
        case .stop:
            guard let model = tab?.model else { return }
            stop(model)
            unseen.removeAll { id in tabs.first { $0.id == id }?.model == model }
            if let next = unseen.first {
                select(next)
                focus = .play
            } else {
                finish(.play)
            }
        }
    }

    private func finish(_ result: Answer) {
        let notify = answer
        answer = nil
        notify?(result)
    }

    private func step(_ by: Int) {
        guard tabs.count > 1, let index = tabs.firstIndex(where: { $0.id == selected }) else { return }
        select(tabs[(index + by + tabs.count) % tabs.count].id)
    }
}
