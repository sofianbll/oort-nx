import SwiftUI
import OortLibrary

/// A short written fact: a genre, a version, a state. `art` sits on an image, `accent` is the one that matters most of
/// a group, `tone` carries a state's colour with its word.
struct OortTag: View {
    enum Preset { case quiet, panel, art, accent }

    @Environment(\.seleneCanvas) private var canvas
    let text: String
    var icon: MaterialIcon? = nil
    /// An SF Symbol, for what the Material set does not draw: a battery, a link, a player's number.
    var symbol: String? = nil
    var preset: Preset = .quiet
    var tone: Color? = nil
    /// The icon's own color, the word keeping the preset's: a state over art stays readable.
    var iconTone: Color? = nil
    var monospaced = false

    var body: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.hairline)) {
            if let icon { MaterialIconView(icon, size: SeleneTokens.Space.medium).foregroundStyle(iconTone ?? ink) }
            if let symbol { Image(systemName: symbol).seleneFont(.badge, .semibold).accessibilityHidden(true) }
            Text(verbatim: text).seleneFont(.badge, .semibold, design: monospaced ? .monospaced : .default)
        }
        .lineLimit(1)
        .foregroundStyle(ink)
        .padding(.horizontal, canvas.u(SeleneTokens.Space.small))
        .padding(.vertical, canvas.u(SeleneTokens.Space.hairline))
        .background(Capsule().fill(fill))
    }

    private var ink: Color { tone ?? (preset == .art ? SeleneTheme.artInk : SeleneTheme.ink90) }

    private var fill: Color {
        if let tone { return tone.opacity(SeleneTokens.Alpha.soft) }
        return switch preset {
        case .quiet: SeleneTheme.ink15
        case .panel: SeleneTheme.scrim45
        case .art: SeleneTheme.artShade.opacity(SeleneTokens.Alpha.muted)
        case .accent: SeleneTheme.glyph.opacity(SeleneTokens.Alpha.mist)
        }
    }
}
