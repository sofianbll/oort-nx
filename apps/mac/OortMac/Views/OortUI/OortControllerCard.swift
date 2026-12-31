import SwiftUI
import OortLibrary

/// The card of one connected controller (or of the keyboard), composed by its corners: the player number at the top
/// left, the battery and the link at the top right, the drawing in the middle with its action on it, then the model
/// and the linked player, the card's main action. Its size follows how many cards share the grid (TAILLES T8).
struct OortControllerCard<Drawing: View>: View {
    let size: OortControllerCardSize
    let number: Int?
    let power: OortControllerPower
    var link: ControllerTransport?
    let model: String
    let player: String
    var portrait: LocalProfile?
    /// The card's main action, on the player's line: « Change player ».
    let action: String
    /// The action set on the drawing: « Identify », or « Keys » for the keyboard.
    let tool: String
    var focused = false
    /// Lit once: the controller was identified, or got its player.
    var lit = false
    let onAction: () -> Void
    let onTool: () -> Void
    @ViewBuilder var drawing: () -> Drawing
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.seleneReduceMotion) private var reduceMotion

    private var title: String {
        number.map { L10n.format("Player %lld", [$0], context: localization) } ?? L10n.text("No player", context: localization)
    }

    var body: some View {
        Group {
            if size == .wide { wideCard } else { gridCard }
        }
        .padding(canvas.u(size == .compact ? SeleneTokens.Space.medium : SeleneTokens.Space.large))
        .frame(maxWidth: .infinity, alignment: .leading)
        .oortPanel(radius: canvas.u(SeleneTokens.Radius.card))
        .overlay {
            RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.card), style: .continuous)
                .strokeBorder(SeleneTheme.focus, lineWidth: canvas.u(SeleneTokens.Space.focusStroke))
                .opacity(lit ? 1 : 0)
                .accessibilityHidden(true)
        }
        .animation(Motion.lit(reduceMotion), value: lit)
        // A compact card has no room for its tool: a right click gives it to the mouse.
        .contextMenu {
            Button(action, action: onAction)
            Button(tool, action: onTool)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel([title, model, player].joined(separator: ", "))
        // A compact card draws no button for its tool: VoiceOver gets it as an action of the card.
        .accessibilityActions { if size == .compact { Button(tool, action: onTool) } }
    }

    private var gridCard: some View {
        VStack(alignment: .leading, spacing: canvas.u(size == .compact ? SeleneTokens.Space.small : SeleneTokens.Space.medium)) {
            corners
            // The drawing's place has the same height in every card of a row, so the lines under it line up.
            drawing()
                .frame(maxWidth: .infinity)
                .frame(height: canvas.u(size.drawing * OortControllerView.height))
                .overlay(alignment: .bottomTrailing) {
                    if size != .compact { OortButton(title: tool, preset: .compact, action: onTool) }
                }
            foot
        }
    }

    private var wideCard: some View {
        HStack(alignment: .center, spacing: canvas.u(SeleneTokens.Space.section)) {
            drawing()
                .frame(width: canvas.u(size.drawing), height: canvas.u(size.drawing * OortControllerView.height))
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
                corners
                foot
                OortButton(title: tool, preset: .compact, action: onTool)
            }
        }
    }

    private var corners: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
            OortPlayerNumber(number: number, lit: lit, compact: size == .compact)
            Text(verbatim: title)
                .seleneFont(size == .compact ? .badge : .text, .semibold)
                .foregroundStyle(SeleneTheme.ink)
                .lineLimit(1)
                // Four cards in a row: "Joueur 4" beside "64 %" shrinks rather than loses its number.
                .minimumScaleFactor(0.8)
                // The card's label already says it: VoiceOver does not read it twice.
                .accessibilityHidden(true)
            Spacer(minLength: canvas.u(size == .compact ? SeleneTokens.Space.hairline : SeleneTokens.Space.compact))
            OortPowerBadge(power: power, link: link)
        }
    }

    private var modelLine: some View {
        Text(verbatim: model)
            .seleneFont(.badge, .semibold)
            .foregroundStyle(SeleneTheme.ink60)
            .lineLimit(1)
            .truncationMode(.middle)
            .accessibilityHidden(true)
    }

    private var portraitSize: CGFloat {
        size == .compact ? SeleneTokens.Space.playerPortraitCompact : SeleneTokens.Space.playerPortrait
    }

    /// The model, small, right over its player: one group, apart from the drawing.
    private var foot: some View {
        VStack(alignment: .leading, spacing: canvas.u(size == .compact ? SeleneTokens.Space.compact : SeleneTokens.Space.gap)) {
            modelLine
            playerLine
        }
    }

    private var playerLine: some View {
        Button(action: onAction) {
            HStack(spacing: canvas.u(SeleneTokens.Space.small)) {
                Group {
                    if let portrait {
                        ProfilePortrait(profile: portrait, size: portraitSize)
                    } else {
                        Image(systemName: "person.fill.questionmark")
                            .font(.system(size: canvas.u(portraitSize * 0.42)))
                            .foregroundStyle(SeleneTheme.ink)
                    }
                }
                // A guest's disc takes a portrait's place: every card of a row is as tall, its lines level (T8).
                .frame(width: canvas.u(portraitSize), height: canvas.u(portraitSize))
                .background { if portrait == nil { Circle().fill(SeleneTheme.ink.opacity(SeleneTokens.Alpha.faint)) } }
                .accessibilityHidden(true)
                Text(verbatim: player)
                    .seleneFont(size == .compact ? .row : .heading, .semibold)
                    .foregroundStyle(SeleneTheme.ink)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if size != .compact {
                    Text(verbatim: action).seleneFont(.text).foregroundStyle(SeleneTheme.ink75).lineLimit(1).layoutPriority(1)
                }
                MaterialIconView(.chevron, size: SeleneTokens.Space.medium)
                    .foregroundStyle(SeleneTheme.ink60)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, canvas.u(SeleneTokens.Space.small))
            .padding(.vertical, canvas.u(size == .compact ? SeleneTokens.Space.tight : SeleneTokens.Space.compact))
            .background(SeleneTheme.ink.opacity(focused ? SeleneTokens.Alpha.soft : SeleneTokens.Alpha.trace),
                        in: RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.row), style: .continuous))
            .seleneRowFocus(focused, radius: canvas.u(SeleneTokens.Radius.row))
            .oortPadPress(focused)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(player)
        .accessibilityHint(action)
    }
}

/// How big each card is, from how many share the grid (TAILLES T8).
enum OortControllerCardSize: CaseIterable {
    /// One card, alone on the whole width: the drawing beside the words.
    case wide
    /// Two cards.
    case large
    /// Three or four cards, two by two.
    case medium
    /// Five to eight cards, four a row: the action words go to the hints bar, the player and the battery stay.
    case compact

    static func fitting(_ count: Int) -> Self {
        switch count {
        case ...1: .wide
        case 2: .large
        case 3...4: .medium
        default: .compact
        }
    }

    var columns: Int {
        switch self {
        case .wide: 1
        case .large, .medium: 2
        case .compact: 4
        }
    }

    var drawing: CGFloat {
        switch self {
        case .wide: SeleneTokens.Space.controllerDrawingWide
        case .large: SeleneTokens.Space.controllerDrawingLarge
        case .medium: SeleneTokens.Space.controllerDrawingMedium
        case .compact: SeleneTokens.Space.controllerDrawingCompact
        }
    }
}

/// What a card says of a controller's power.
enum OortControllerPower: Equatable {
    case battery(Float, charging: Bool?)
    case unknown
    case pluggedIn
}

/// A player's number, round like a controller's lights.
struct OortPlayerNumber: View {
    let number: Int?
    var lit = false
    var compact = false
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        let size = canvas.u(compact ? SeleneTokens.Space.feature : SeleneTokens.Space.section)
        Text(verbatim: number.map(String.init) ?? "–")
            .seleneFont(compact ? .badge : .text, .bold)
            .foregroundStyle(lit ? SeleneTheme.onFocus : SeleneTheme.ink)
            .frame(width: size, height: size)
            .background(Circle().fill(lit ? SeleneTheme.focus : SeleneTheme.glyph.opacity(SeleneTokens.Alpha.shade)))
            .overlay(Circle().strokeBorder(SeleneTheme.glyph, lineWidth: canvas.u(SeleneTokens.Space.thinStroke)))
            .accessibilityHidden(true)
    }
}

/// Battery and link, small, in the card's corner: red under 20 %, a question mark when the controller does not say.
struct OortPowerBadge: View {
    let power: OortControllerPower
    let link: ControllerTransport?
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization

    var body: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.hairline)) {
            switch power {
            case let .battery(level, charging):
                let low = level < 0.2 && charging != true
                Image(systemName: Self.symbol(level, charging: charging))
                    .foregroundStyle(low ? SeleneTheme.dangerText : SeleneTheme.ink75)
                Text(verbatim: Double(level).formatted(.percent.precision(.fractionLength(0)).locale(localization.formatLocale)))
                    .foregroundStyle(low ? SeleneTheme.dangerText : SeleneTheme.ink75)
            case .unknown:
                Image(systemName: "battery.0percent").foregroundStyle(SeleneTheme.ink60)
                Text(verbatim: "?").foregroundStyle(SeleneTheme.ink60)
            case .pluggedIn:
                Text(L10n.text("Plugged in", context: localization)).foregroundStyle(SeleneTheme.ink60)
            }
            if let link {
                Image(systemName: Self.symbol(link))
                    .foregroundStyle(SeleneTheme.ink60)
            }
        }
        .seleneFont(.badge, .semibold)
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    static func symbol(_ link: ControllerTransport) -> String {
        link == .bluetooth ? "dot.radiowaves.left.and.right" : "cable.connector"
    }

    static func symbol(_ level: Float, charging: Bool?) -> String {
        if charging == true { return "battery.100percent.bolt" }
        return switch level {
        case ..<0.13: "battery.0percent"
        case ..<0.38: "battery.25percent"
        case ..<0.63: "battery.50percent"
        case ..<0.88: "battery.75percent"
        default: "battery.100percent"
        }
    }

    private var spoken: String { Self.spoken(power: power, link: link, context: localization) }

    /// What VoiceOver says of the corner: the level and whether it charges, or that the level is unknown, then the link.
    static func spoken(power: OortControllerPower, link: ControllerTransport?, context: AppLocale) -> String {
        let battery: String
        switch power {
        case let .battery(level, charging):
            let percent = Double(level).formatted(.percent.precision(.fractionLength(0)).locale(context.formatLocale))
            battery = L10n.format(charging == true ? "Battery: %@, charging" : "Battery: %@", [percent], context: context)
        case .unknown: battery = L10n.text("Battery level unknown", context: context)
        case .pluggedIn: battery = L10n.text("Plugged in", context: context)
        }
        guard let link else { return battery }
        return battery + ", " + (link == .bluetooth ? "Bluetooth" : "USB")
    }
}

/// The Mac's keyboard, small, with the keys that play lit: its letters are this Mac's (`GameKeys.rows`).
struct OortMacKeyboardDrawing: View {
    /// Each row's key names, by place.
    let rows: [[(name: String, plays: Bool)]]
    let width: CGFloat
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        let key = width / 11, gap = key * 0.14
        VStack(spacing: canvas.u(gap)) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: canvas.u(gap)) {
                    ForEach(rows[row].indices, id: \.self) { index in
                        let cap = rows[row][index]
                        Text(verbatim: cap.name)
                            .font(.system(size: canvas.u(key * 0.42), weight: .semibold))
                            .foregroundStyle(cap.plays ? SeleneTheme.ink : SeleneTheme.ink60)
                            .frame(width: canvas.u(key - gap), height: canvas.u(key - gap))
                            .background(RoundedRectangle(cornerRadius: canvas.u(key * 0.16), style: .continuous)
                                .fill(cap.plays ? SeleneTheme.glyph.opacity(SeleneTokens.Alpha.half) : SeleneTheme.panelHigh))
                            .overlay(RoundedRectangle(cornerRadius: canvas.u(key * 0.16), style: .continuous)
                                .strokeBorder(SeleneTheme.line, lineWidth: canvas.u(SeleneTokens.Space.thinStroke)))
                    }
                }
                .padding(.leading, canvas.u(key * 0.3 * CGFloat(row)))
            }
            RoundedRectangle(cornerRadius: canvas.u(key * 0.16), style: .continuous)
                .strokeBorder(SeleneTheme.lineStrong, lineWidth: canvas.u(SeleneTokens.Space.thinStroke))
                .frame(width: canvas.u(key * 4.6), height: canvas.u(key - gap))
        }
        .accessibilityHidden(true)
    }
}

/// The dashed place for one more controller: it says how to add one; A or a click looks again.
struct OortAddControllerCard: View {
    var focused = false
    /// In a free place of the grid, it is as tall as the card beside it.
    var fillsPlace = false
    let action: () -> Void
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization

    var body: some View {
        Button(action: action) {
            HStack(spacing: canvas.u(SeleneTokens.Space.large)) {
                // A whole controller: the Material gamepad is only its directional cross.
                Image(systemName: "gamecontroller")
                    .font(.system(size: canvas.u(SeleneTokens.Space.group), weight: .light))
                    .foregroundStyle(SeleneTheme.ink60)
                    .frame(width: canvas.u(SeleneTokens.Space.keyboardBannerDrawing * 0.5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.seam)) {
                    Text(L10n.text("Add a controller", context: localization)).seleneFont(.text, .semibold)
                        .foregroundStyle(SeleneTheme.ink)
                    Text(L10n.text("Press a button on it. Up to 8 players.", context: localization)).seleneFont(.text)
                        .foregroundStyle(SeleneTheme.ink75)
                }
                Spacer(minLength: 0)
            }
            .padding(canvas.u(SeleneTokens.Space.medium))
            .frame(maxHeight: fillsPlace ? .infinity : nil)
            // Only its edge and its words are drawn: the whole place takes the click.
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.card), style: .continuous)
                    .strokeBorder(SeleneTheme.lineStrong, style: StrokeStyle(lineWidth: canvas.u(SeleneTokens.Space.thinStroke),
                                                                             dash: [canvas.u(SeleneTokens.Space.tight),
                                                                                    canvas.u(SeleneTokens.Space.hairline)]))
            }
            .seleneRowFocus(focused, radius: canvas.u(SeleneTokens.Radius.card))
            .oortPadPress(focused)
        }
        .buttonStyle(.plain)
    }
}

/// The keyboard when it plays with player 1: a band under the cards, with its keys and how it plays.
struct OortKeyboardBand: View {
    let rows: [[(name: String, plays: Bool)]]
    let title: String
    let detail: String
    let tool: String
    var focused = false
    let onTool: () -> Void
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.large)) {
            OortMacKeyboardDrawing(rows: rows, width: SeleneTokens.Space.keyboardBannerDrawing)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.seam)) {
                Text(verbatim: title).seleneFont(.text, .semibold).foregroundStyle(SeleneTheme.ink)
                Text(verbatim: detail).seleneFont(.text).foregroundStyle(SeleneTheme.ink75)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            OortButton(title: tool, focused: focused, preset: .compact, action: onTool)
        }
        .padding(canvas.u(SeleneTokens.Space.medium))
        .oortPanel(radius: canvas.u(SeleneTokens.Radius.card))
        // Its button stays a button for VoiceOver: a combined element would swallow it.
        .accessibilityElement(children: .contain)
    }
}
