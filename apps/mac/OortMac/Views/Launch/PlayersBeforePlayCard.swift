import OortLibrary
import SwiftUI

/// Before a game with two players or more: one line per player, and who has to press first to be player 1.
struct PlayersBeforePlayCardView: View {
    @ObservedObject var model: PlayersBeforePlayModel
    var live: (String) -> ControllerLive = { GameControllerService.shared.live(for: $0) }
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @State private var readingPosition = ScrollPosition()
    @State private var readingOffset: CGFloat = 0
    @State private var scrolls = false

    var body: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            card.frame(maxWidth: .infinity, maxHeight: .infinity)
            SeleneHintsBar(left: [HintItem(.b, "Back")] + (scrolls ? [HintItem(.vertical, "Scroll")] : []),
                           right: [HintItem(.a, "Play")], press: model.handle)
        }
        .padding(.top, canvas.u(SeleneTokens.Space.small))
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.medium)) {
                Text(L10n.format("Who plays %@?", [model.gameName], context: localization))
                    .seleneFont(.screen, .semibold)
                    .foregroundStyle(SeleneTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let guidance = model.guidance(in: localization) {
                    Text(verbatim: guidance)
                        .seleneFont(.row)
                        .foregroundStyle(SeleneTheme.ink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            ViewThatFits(in: .vertical) {
                lines.fixedSize(horizontal: false, vertical: true)
                scrollingLines
            }
            OortButton(title: "Play", focused: true) { model.handle(.confirm) }
                .layoutPriority(1)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SeleneDialogCard(width: SeleneTokens.Space.questionMeasure))
        .accessibilityElement(children: .contain)
        .animation(Motion.card(reduceMotion), value: model.lines.map(\.id))
        .onChange(of: model.lines.map { [$0.id, String($0.number)] }) {
            AccessibilityNotification.Announcement(model.lines.map(spoken).joined(separator: ". ")).post()
        }
    }

    private var scrollingLines: some View {
        ScrollView { lines }
            .scrollPosition($readingPosition)
            .onAppear { scrolls = true }
            .onDisappear { scrolls = false }
            .onScrollGeometryChange(for: CGFloat.self) { scroll in
                max(0, scroll.contentOffset.y + scroll.contentInsets.top)
            } action: { _, offset in
                readingOffset = offset
            }
            .onReceive(model.readingScroll) { direction in
                readingPosition.scrollTo(y: max(0, readingOffset + direction * canvas.u(SeleneTokens.Space.questionMeasure / 4)))
            }
    }

    private var lines: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            ForEach(model.lines) { line in
                row(line)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken(line))
            }
        }
    }

    private func row(_ line: PlayersBeforePlayModel.Line) -> some View {
        SeleneOptionRow(icon: nil, title: name(line), about: controller(line), focused: false, leading: AnyView(leading(line))) {
            OortControllerView(live: live(line.id), kind: .init(brand: line.pad.kind, name: line.pad.name ?? ""),
                               width: SeleneTokens.Space.controllerDrawingLine)
            if let level = line.pad.status.batteryLevel {
                OortPowerBadge(power: .battery(level, charging: line.pad.status.isCharging), link: nil)
            }
        }
    }

    private func leading(_ line: PlayersBeforePlayModel.Line) -> some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortPlayerNumber(number: line.number)
            if let profile = line.profile {
                ProfilePortrait(profile: profile, size: SeleneTokens.Space.playerPortrait)
            } else {
                Image(systemName: "person.crop.circle.badge.questionmark")
                    .font(.system(size: canvas.u(SeleneTokens.Space.playerPortraitCompact)))
                    .foregroundStyle(SeleneTheme.ink60)
                    .frame(width: canvas.u(SeleneTokens.Space.playerPortrait), height: canvas.u(SeleneTokens.Space.playerPortrait))
                    .accessibilityHidden(true)
            }
        }
    }

    private func name(_ line: PlayersBeforePlayModel.Line) -> String {
        line.profile?.name ?? L10n.text("Guest", context: localization)
    }

    private func controller(_ line: PlayersBeforePlayModel.Line) -> String {
        line.pad.name ?? L10n.text("Gamepad", context: localization)
    }

    private func spoken(_ line: PlayersBeforePlayModel.Line) -> String {
        let battery = line.pad.status.batteryLevel.map {
            OortPowerBadge.spoken(power: .battery($0, charging: line.pad.status.isCharging), link: nil, context: localization)
        }
        return [L10n.format("Player %lld", [line.number], context: localization), name(line), controller(line), battery]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
