import OortLibrary
import SwiftUI

/// A person to choose, in a centered row: a portrait, or a dashed place for somebody without one yet, over a name and
/// a short note. The caller wraps it in its button.
struct OortPersonTile: View {
    var profile: LocalProfile?
    /// What the dashed place shows without a profile.
    var symbol = "plus"
    let title: String
    var note: String?
    var focused = false
    /// Already chosen elsewhere: dimmed, with a note that says where.
    var taken = false
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion

    /// Canvas units, shared with the row that lays the tiles out.
    static let face = SeleneTokens.Space.controllerDrawingMedium * 0.4
    static let width = face + 2 * SeleneTokens.Space.control

    var body: some View {
        VStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            Group {
                if let profile { ProfilePortrait(profile: profile, size: Self.face) } else { place }
            }
            .overlay {
                if focused {
                    Circle().strokeBorder(SeleneTheme.ink, lineWidth: canvas.u(SeleneTokens.Space.strongStroke))
                        .padding(-canvas.u(SeleneTokens.Space.badge))
                }
            }
            .scaleEffect(focused && !reduceMotion ? 1.06 : 1)
            VStack(spacing: canvas.u(SeleneTokens.Space.hairline)) {
                Text(verbatim: title).seleneFont(.row, .semibold).foregroundStyle(SeleneTheme.ink)
                Text(verbatim: note ?? " ").seleneFont(.badge).foregroundStyle(SeleneTheme.ink60)
            }
            .lineLimit(1)
        }
        // In a small window the letters stop shrinking before the portrait does: the tile widens for them, up to a point.
        .frame(minWidth: canvas.u(Self.width), maxWidth: canvas.u(Self.width * 1.4))
        .fixedSize(horizontal: true, vertical: false)
        .contentShape(Rectangle())
        .opacity(taken ? SeleneTokens.Alpha.half : 1)
        .animation(Motion.focus(reduceMotion), value: focused)
    }

    private var place: some View {
        Circle().fill(SeleneTheme.ink.opacity(SeleneTokens.Alpha.faint))
            .overlay(Circle().strokeBorder(SeleneTheme.ink.opacity(SeleneTokens.Alpha.shade),
                                           style: StrokeStyle(lineWidth: canvas.u(SeleneTokens.Space.focusStroke),
                                                              dash: [canvas.u(SeleneTokens.Space.badge), canvas.u(SeleneTokens.Space.tight)])))
            .overlay {
                Image(systemName: symbol)
                    .font(.system(size: canvas.u(SeleneTokens.Space.group), weight: .medium))
                    .foregroundStyle(SeleneTheme.ink)
                    .accessibilityHidden(true)
            }
            .frame(width: canvas.u(Self.face), height: canvas.u(Self.face))
    }
}
