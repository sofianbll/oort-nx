import SwiftUI
import OortLibrary

/// A controller in Players: its player's number, portrait and name, its drawing, then its model and its battery. The
/// whole card is one button. A controller that is nobody's stays in the background, behind a dashed edge.
struct OortPlayerCard<Drawing: View>: View {
    let size: OortControllerCardSize
    let number: Int?
    let name: String
    let profile: LocalProfile?
    var isNobody = false
    let model: String
    let power: OortControllerPower
    var focused = false
    let action: () -> Void
    @ViewBuilder let drawing: () -> Drawing
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization

    var body: some View {
        let compact = size == .compact, radius = canvas.u(SeleneTokens.Radius.card)
        Button(action: action) {
            VStack(alignment: .leading, spacing: canvas.u(compact ? SeleneTokens.Space.small : SeleneTokens.Space.medium)) {
                HStack(spacing: canvas.u(compact ? SeleneTokens.Space.compact : SeleneTokens.Space.small)) {
                    OortPlayerNumber(number: number, compact: compact)
                    if !isNobody { OortPlayerPortrait(profile: profile, compact: compact) }
                    Text(verbatim: name)
                        .seleneFont(compact ? .row : .heading, isNobody ? .regular : .semibold)
                        .foregroundStyle(isNobody ? SeleneTheme.ink75 : SeleneTheme.ink)
                        .lineLimit(1)
                }
                // Nobody's card has no portrait, but its lines stay level with the others.
                .frame(minHeight: canvas.u(OortPlayerPortrait.size(compact: compact)))
                drawing()
                    .frame(maxWidth: .infinity)
                    .frame(height: canvas.u(size.playerDrawing * OortControllerView.height))
                    .opacity(isNobody ? SeleneTokens.Alpha.half : 1)
                HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                    Text(verbatim: model)
                        .seleneFont(compact ? .badge : .text)
                        .foregroundStyle(SeleneTheme.ink75)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    OortPowerBadge(power: power, link: nil)
                }
            }
            .padding(canvas.u(compact ? SeleneTokens.Space.medium : SeleneTokens.Space.large))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .modifier(Surface(dashed: isNobody, radius: radius))
            .seleneRowFocus(focused, radius: radius)
            .oortPadPress(focused)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(number.map { L10n.format("Player %lld", [$0], context: localization) } ?? name)
        .accessibilityValue([number == nil ? nil : name, model, OortPowerBadge.spoken(power: power, link: nil, context: localization)]
            .compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(L10n.text("Change player", context: localization))
    }

    private struct Surface: ViewModifier {
        let dashed: Bool
        let radius: CGFloat
        @Environment(\.seleneCanvas) private var canvas

        func body(content: Content) -> some View {
            if dashed {
                content.background {
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(SeleneTheme.glyph.opacity(SeleneTokens.Alpha.shade), style: .oortDashed(canvas))
                }
            } else {
                content.oortPanel(radius: radius)
            }
        }
    }
}

extension OortControllerCardSize {
    /// Smaller two by two: both rows fit under the title of Players without scrolling.
    var playerDrawing: CGFloat { self == .medium ? SeleneTokens.Space.playerDrawingMedium : drawing }
}

/// A player's portrait on a controller's card. A guest's disc takes a portrait's place: every card of a row is as tall.
struct OortPlayerPortrait: View {
    let profile: LocalProfile?
    var compact = false
    @Environment(\.seleneCanvas) private var canvas

    static func size(compact: Bool) -> CGFloat {
        compact ? SeleneTokens.Space.playerPortraitCompact : SeleneTokens.Space.playerPortrait
    }

    var body: some View {
        let size = Self.size(compact: compact)
        Group {
            if let profile {
                ProfilePortrait(profile: profile, size: size)
            } else {
                Image(systemName: "person.fill.questionmark")
                    .font(.system(size: canvas.u(size * 0.42)))
                    .foregroundStyle(SeleneTheme.ink)
            }
        }
        .frame(width: canvas.u(size), height: canvas.u(size))
        .background { if profile == nil { Circle().fill(SeleneTheme.ink.opacity(SeleneTokens.Alpha.faint)) } }
        .accessibilityHidden(true)
    }
}

extension StrokeStyle {
    /// The edge of a place nobody holds.
    static func oortDashed(_ canvas: SeleneCanvas) -> StrokeStyle {
        .init(lineWidth: canvas.u(SeleneTokens.Space.thinStroke),
              dash: [canvas.u(SeleneTokens.Space.tight), canvas.u(SeleneTokens.Space.hairline)])
    }
}
