import OortLibrary
import SwiftUI

/// Before a game with two controllers or more: one line per controller, in the order the game gives them.
struct PlayersBeforePlayCardView: View {
    @ObservedObject var model: PlayersBeforePlayModel
    var live: (String) -> ControllerLive = { GameControllerService.shared.live(for: $0) }
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @State private var hover = SeleneHoverFocus()

    var body: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            card.frame(maxWidth: .infinity, maxHeight: .infinity)
            SeleneHintsBar(left: [HintItem(.b, model.picked == nil ? "Back" : "Cancel")], right: hints, press: model.handle)
        }
        .padding(.top, canvas.u(SeleneTokens.Space.small))
    }

    private var hints: [HintItem] {
        if model.picked != nil { return [HintItem(.a, "Select")] }
        let play = HintItem(.menu, "Play", keyboard: .text("+"))
        guard case .line(let id) = model.focus else { return [HintItem(.a, "Select"), play] }
        return model.canChoose(id) ? [HintItem(.a, "Move"), play] : [play]
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.medium)) {
                Text(L10n.format("Who plays %@?", [model.gameName], context: localization))
                    .seleneFont(.screen)
                    .foregroundStyle(SeleneTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(guidance, id: \.self) { line in
                    Text(L10n.text(line, context: localization))
                        .seleneFont(.text)
                        .foregroundStyle(SeleneTheme.ink75)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .layoutPriority(1)
            ViewThatFits(in: .vertical) {
                lines.fixedSize(horizontal: false, vertical: true)
                scrollingLines
            }
            actions.layoutPriority(1)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SeleneDialogCard(width: SeleneTokens.Space.questionMeasure))
        .accessibilityElement(children: .contain)
        .animation(Motion.card(reduceMotion), value: model.lines.map(\.id))
        .onChange(of: model.lines.map { [$0.id, $0.number.map(String.init)] }) {
            announce(model.lines.map(spoken).joined(separator: ". "))
        }
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }

    private var guidance: [String] {
        if model.picked != nil { return ["Choose the destination place."] }
        return (model.canChange ? ["Player 1 leads the game's menus. Press A on a line to change its place."] : [])
            + (model.lines.contains { $0.number == nil } ? ["The game chooses the places of controllers without a number."] : [])
    }

    private var scrollingLines: some View {
        ScrollViewReader { proxy in
            ScrollView { lines }
                .onChange(of: model.focus, initial: true) { _, focus in
                    if case .line(let id) = focus { proxy.scrollTo(id) }
                }
        }
    }

    private var lines: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.small)) {
            ForEach(model.lines) { line in
                Button { model.perform(.line(line.id)) } label: { row(line) }
                    .buttonStyle(OortPressStyle())
                    .disabled(!model.canChoose(line.id))
                    .accessibilityLabel(spoken(line))
                    .accessibilityHint(!model.canChoose(line.id) ? ""
                                       : L10n.text(model.picked == nil ? "Move" : "Select", context: localization))
                    .accessibilityAddTraits(model.picked == line.id ? .isSelected : [])
                    .onHover { if hover.moved($0) { model.point(at: .line(line.id)) } }
                    .id(line.id)
            }
        }
        // The focus ring is drawn on the row's edge: a scroll view must not cut it.
        .padding(canvas.u(SeleneTokens.Space.seam))
    }

    private func row(_ line: PlayersBeforePlayModel.Line) -> some View {
        SeleneOptionRow(icon: nil, title: line.number == nil ? controller(line) : name(line),
                        about: line.number == nil ? nil : controller(line), focused: model.focus == .line(line.id),
                        enabled: model.picked == nil || model.canChoose(line.id), leading: AnyView(leading(line))) {
            OortControllerView(live: live(line.id), kind: .init(brand: line.pad.kind, name: line.pad.name ?? ""),
                               width: SeleneTokens.Space.controllerDrawingLine)
            if let level = line.pad.status.batteryLevel {
                OortPowerBadge(power: .battery(level, charging: line.pad.status.isCharging), link: nil)
            }
        }
    }

    private func leading(_ line: PlayersBeforePlayModel.Line) -> some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortPlayerNumber(number: line.number, lit: model.picked == line.id)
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

    private var actions: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            OortButton(title: "Play", focused: model.focus == .play) { model.perform(.play) }
                .onHover { if hover.moved($0) { model.point(at: .play) } }
            if model.canChange {
                OortButton(title: "Change the order", focused: model.focus == .change) { model.perform(.change) }
                    .onHover { if hover.moved($0) { model.point(at: .change) } }
            }
        }
        .disabled(model.picked != nil)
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
        let player = line.number.map { [L10n.format("Player %lld", [$0], context: localization), name(line)] } ?? []
        return (player + [controller(line), battery].compactMap { $0 }).joined(separator: ", ")
    }
}
