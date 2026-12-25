import OortLibrary
import SwiftUI

struct GameButtonsCardView: View {
    @ObservedObject var model: GameButtonsModel
    var live: (String) -> ControllerLive = { GameControllerService.shared.live(for: $0) }
    @Environment(\.seleneCanvas) private var canvas
    @State private var readingPosition = ScrollPosition()
    @State private var readingOffset: CGFloat = 0
    @State private var scrolls = false

    var body: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            card.frame(maxWidth: .infinity, maxHeight: .infinity)
            SeleneHintsBar(left: [HintItem(.b, "Back")] + (scrolls ? [HintItem(.vertical, "Scroll")] : []),
                          right: hints, press: model.handle)
        }
        .padding(.top, canvas.u(SeleneTokens.Space.small))
    }

    private var hints: [HintItem] {
        if model.tabs.count > 1 { return [HintItem(.y, "Next player"), HintItem(.a, "Select")] }
        return [HintItem(.a, "Select")]
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.medium)) {
            ViewThatFits(in: .vertical) {
                contents.fixedSize(horizontal: false, vertical: true)
                scrollingContents
            }
            actions.layoutPriority(1)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SeleneDialogCard(width: SeleneTokens.Space.pageMeasure))
        .accessibilityElement(children: .contain)
    }

    private var scrollingContents: some View {
        ScrollView { contents }
            .scrollPosition($readingPosition)
            .onAppear { scrolls = true }
            .onDisappear { scrolls = false }
            .onChange(of: model.selected) { readingPosition.scrollTo(edge: .top) }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                max(0, scroll.contentOffset.y + scroll.contentInsets.top)
            } action: { _, offset in
                readingOffset = offset
            }
            .onReceive(model.readingScroll) { direction in
                readingPosition.scrollTo(y: max(0, readingOffset + direction * canvas.u(SeleneTokens.Space.questionMeasure / 2)))
            }
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.medium)) {
            Text(L10n.format("Your buttons in %@", [model.gameName]))
                .seleneFont(.screen)
                .foregroundStyle(SeleneTheme.ink)
                .accessibilityAddTraits(.isHeader)
            if let tab = model.tab {
                Text(introduction(tab))
                    .seleneFont(.row)
                    .foregroundStyle(SeleneTheme.ink75)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: canvas.u(SeleneTokens.Space.questionMeasure), alignment: .leading)
                if model.tabs.count > 1 {
                    SeleneSegmented(selection: Binding(get: { model.selected }, set: model.select),
                                    options: model.tabs.map { ($0.id, $0.title) })
                }
                OortControllerMap(kind: tab.kind, entries: tab.entries, live: live(tab.id))
                    .frame(maxWidth: .infinity)
                legend
                if tab.byPlace { mode }
                if tab.needsTranslation, let button = tab.rightButton {
                    Text(L10n.format("When the game says “A”, press the right button of the four (%@ on your controller). Same places as on a Switch.", [button]))
                        .seleneFont(.text)
                        .foregroundStyle(SeleneTheme.ink75)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var actions: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortButton(title: "Play", focused: model.focus == .play) { model.perform(.play) }
            OortButton(title: "Don’t show again for this controller", focused: model.focus == .stop,
                       preset: .compact) { model.perform(.stop) }
                .disabled(!model.canStop)
        }
    }

    private func introduction(_ tab: GameButtonsModel.Tab) -> String {
        guard tab.needsTranslation else { return L10n.text("Nothing to translate: this controller’s buttons are the game’s.") }
        guard let player = tab.player else {
            return L10n.format("This game shows the buttons of a Switch controller. Here is where they are on your %@ controller.",
                               [tab.controller])
        }
        return L10n.format("This game shows the buttons of a Switch controller. Here is where they are on %2$@’s %1$@ controller.",
                           [tab.controller, player])
    }

    private var legend: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.large)) {
            Text(L10n.text("grey: the button on your controller")).foregroundStyle(SeleneTheme.ink60)
            Text(L10n.text("white: the letter the game shows")).foregroundStyle(SeleneTheme.ink)
        }
        .seleneFont(.badge)
    }

    private var mode: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: canvas.u(SeleneTokens.Space.small)) { modeLabel; modePicker; modeReason }
                .fixedSize(horizontal: true, vertical: false)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.small)) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: canvas.u(SeleneTokens.Space.small)) { modeLabel; modePicker }
                        .fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.small)) { modeLabel; modePicker }
                }
                modeReason
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(L10n.text("By place (as on Switch)"))
    }

    private var modeLabel: some View {
        Text(L10n.text("For this game:")).seleneFont(.text, .semibold).foregroundStyle(SeleneTheme.ink)
    }

    private var modePicker: some View {
        SeleneSegmented(selection: .constant(0), options: [(0, L10n.text("By place (as on Switch)")), (1, L10n.text("By letter"))])
            .disabled(true)
            .accessibilityHidden(true)
    }

    private var modeReason: some View {
        Text(L10n.text("By letter: not available in this game yet."))
            .seleneFont(.badge)
            .foregroundStyle(SeleneTheme.ink60)
    }
}
