import Combine
import OortLibrary

/// Players: who plays with each connected controller. « Change player » asks the shell's question, which writes the plan.
@MainActor final class PlayersScreenModel: ObservableObject {
    private let source: ControllerQuestionModel.Source
    private let askWhoPlays: (String) -> Void
    @Published private(set) var loading = true
    @Published private(set) var readable = false
    @Published private var plan: PlayerPlan?
    @Published private var pads: [ConnectedController] = []
    @Published private var chosen: String?

    init(source: ControllerQuestionModel.Source, askWhoPlays: @escaping (String) -> Void) {
        self.source = source
        self.askWhoPlays = askWhoPlays
    }

    var keyboardOwnsPlayerOne: Bool { source.keyboardOwnsPlayerOne() }
    var cards: [PlayerCard] {
        guard readable else { return [] }
        let store = source.profiles().flatMap { $0.failed ? nil : $0 }
        return PlayerCard.all(pads, plan: plan, profiles: store?.profiles ?? [], active: store?.active,
                              keyboardOwnsPlayerOne: keyboardOwnsPlayerOne)
    }
    /// The chosen card, or the first one once its controller is off.
    var focus: String? {
        let cards = cards
        return (cards.first { $0.id == chosen } ?? cards.first)?.id
    }
    /// One card keeps the width it has beside another.
    var size: OortControllerCardSize { cards.count < 2 ? .large : .fitting(cards.count) }

    /// Under the title, one thing at a time: what is wrong, or how to add a player.
    func sentence(_ context: AppLocale) -> String {
        if loading { return L10n.text("Loading…", context: context) }
        if !readable { return L10n.text("The player setup could not be read. Nothing was changed.", context: context) }
        if plan?.everyControllerIsPlayerOne == true { return L10n.text("All controllers on player 1", context: context) }
        let add = L10n.text("Turn on a controller to add a player.", context: context)
        let cards = cards
        return cards.isFull ? cards.countLine(keyboardOwnsPlayerOne: keyboardOwnsPlayerOne, context) : add
    }

    func update(_ pads: [ConnectedController]) { self.pads = pads }

    /// At the start and after each question. A plan that cannot be read is said, never replaced.
    func load() async {
        defer { loading = false }
        do {
            plan = try await source.read()
            readable = true
        } catch {
            readable = false
        }
    }

    func point(at id: String) { chosen = id }

    func changePlayer(_ id: String) {
        guard readable else { return }
        chosen = id
        askWhoPlays(id)
    }

    /// Left and right stay on a row; down reaches a shorter last row.
    func move(_ action: GamepadAction) {
        let cards = cards, columns = size.columns
        guard let index = cards.firstIndex(where: { $0.id == focus }) else { return }
        let target = switch action {
        case .navigateLeft: index % columns == 0 ? index : index - 1
        case .navigateRight: index % columns == columns - 1 ? index : min(index + 1, cards.count - 1)
        case .navigateUp: index < columns ? index : index - columns
        case .navigateDown: index / columns == (cards.count - 1) / columns ? index : min(index + columns, cards.count - 1)
        default: index
        }
        chosen = cards[target].id
    }

    /// Tab, card by card.
    func step(_ by: Int) {
        let cards = cards
        guard let index = cards.firstIndex(where: { $0.id == focus }) else { return }
        chosen = cards[min(max(index + by, 0), cards.count - 1)].id
    }
}
