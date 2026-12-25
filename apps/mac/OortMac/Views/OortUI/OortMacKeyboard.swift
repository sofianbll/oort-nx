import SwiftUI
import OortLibrary

/// The Mac's whole keyboard, by place: each key that plays shows the button it presses.
struct OortMacKeyboard: View {
    struct Key: Identifiable, Equatable {
        let code: UInt16
        /// A mark for the keys that print no letter.
        var mark: String?
        var width = Self.unit
        /// The two arrows that share one place.
        var half = false
        var id: UInt16 { code }

        static let unit = 58.0

        init(_ code: UInt16, _ mark: String? = nil, _ width: Double = Self.unit, half: Bool = false) {
            self.code = code
            self.mark = mark
            self.width = width
            self.half = half
        }
    }

    /// What one key shows under its name: the button it presses, as it is written and as it is read aloud.
    struct Play: Equatable {
        let mark: String
        let spoken: String
    }

    static let space: UInt16 = 49
    static let height = 62.0, gap = 7.0
    /// They only change other keys: the engine never reads them alone.
    private static let modifiers: Set<UInt16> = [54, 55, 56, 57, 60]

    static func rows(iso: Bool) -> [[Key]] {
        func plain(_ codes: [UInt16]) -> [Key] { codes.map { Key($0) } }
        let home: [UInt16] = [0, 1, 2, 3, 5, 4, 38, 40, 37, 41, 39]
        let bottom: [UInt16] = [6, 7, 8, 9, 11, 45, 46, 43, 47, 44]
        return [
            plain([iso ? 10 : 50, 18, 19, 20, 21, 23, 22, 26, 28, 25, 29, 27, 24]) + [Key(51, "⌫", 90)],
            [Key(48, "⇥", 90)] + plain([12, 13, 14, 15, 17, 16, 32, 34, 31, 35, 33, 30]) + [iso ? Key(36, "↩") : Key(42)],
            [Key(57, "⇪", 105)] + plain(home) + [iso ? Key(42) : Key(36, "↩", 108)],
            [Key(56, "⇧", iso ? 74 : 139)] + plain(iso ? [50] + bottom : bottom) + [Key(60, "⇧", 106)],
            [Key(55, "⌘", 90), Key(space, nil, 420), Key(54, "⌘", 90), Key(123, "◀"),
             Key(126, "▲", half: true), Key(125, "▼", half: true), Key(124, "▶")],
        ]
    }

    /// The keys a function can move to: the ones drawn here, so the drawing always shows where it went.
    static func canPlay(_ code: UInt16, iso: Bool) -> Bool {
        !modifiers.contains(code) && rows(iso: iso).joined().contains { $0.code == code }
    }

    /// The nearest of `codes` that way: along the row, or in the closest row above or below.
    static func next(from code: UInt16, _ direction: ControllerDirection, among codes: Set<UInt16>, iso: Bool) -> UInt16? {
        var places: [UInt16: CGPoint] = [:]
        for (row, keys) in rows(iso: iso).enumerated() {
            var x = 0.0
            for key in keys {
                places[key.code] = CGPoint(x: x + key.width / 2, y: Double(row) + (key.half ? (key.code == 126 ? -0.25 : 0.25) : 0))
                // The up arrow stands on the down one.
                if !(key.half && key.code == 126) { x += key.width + gap }
            }
        }
        guard let from = places[code] else { return nil }
        let others = places.filter { codes.contains($0.key) && $0.key != code }.map { ($0.key, $0.value.x - from.x, $0.value.y - from.y) }
        switch direction {
        case .left: return others.filter { abs($0.2) < 0.4 && $0.1 < 0 }.max { $0.1 < $1.1 }?.0
        case .right: return others.filter { abs($0.2) < 0.4 && $0.1 > 0 }.min { $0.1 < $1.1 }?.0
        case .up, .down:
            let sign = direction == .up ? -1.0 : 1
            return others.filter { $0.2 * sign > 0.1 }.min { (abs($0.2), abs($0.1)) < (abs($1.2), abs($1.1)) }?.0
        }
    }

    let iso: Bool
    let name: (UInt16) -> String
    let play: (UInt16) -> Play?
    var held: Set<UInt16> = []
    var selected: UInt16?
    let onSelect: (UInt16) -> Void
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        VStack(alignment: .leading, spacing: canvas.u(Self.gap)) {
            let rows = Self.rows(iso: iso)
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: canvas.u(Self.gap)) {
                    ForEach(rows[index].filter { !$0.half || $0.code == 126 }) { key in
                        if key.half {
                            VStack(spacing: canvas.u(SeleneTokens.Space.seam)) {
                                ForEach(rows[index].filter(\.half)) { cap($0) }
                            }
                        } else {
                            cap(key)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private func cap(_ key: Key) -> some View {
        if let play = play(key.code) {
            Button { onSelect(key.code) } label: { face(key, play) }
                .buttonStyle(OortPressStyle())
                .accessibilityLabel(Text(verbatim: "\(title(key)), \(play.spoken)"))
                .accessibilityAddTraits(selected == key.code ? .isSelected : [])
        } else {
            face(key, nil).accessibilityHidden(true)
        }
    }

    private func title(_ key: Key) -> String { key.mark ?? name(key.code) }

    private func face(_ key: Key, _ play: Play?) -> some View {
        let lit = held.contains(key.code), chosen = selected == key.code
        let height = key.half ? (Self.height - SeleneTokens.Space.seam) / 2 : Self.height
        let shape = RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.row), style: .continuous)
        return VStack(spacing: canvas.u(SeleneTokens.Space.seam)) {
            Text(verbatim: title(key)).seleneFont(key.half ? .badge : .text, .semibold)
            if let play, !key.half {
                Text(verbatim: play.mark).seleneFont(.badge, .bold).foregroundStyle(lit ? SeleneTheme.ink : SeleneTheme.glyph)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .foregroundStyle(play == nil ? SeleneTheme.ink60 : SeleneTheme.ink)
        .frame(width: canvas.u(key.width), height: canvas.u(height))
        .background(shape.fill(lit ? SeleneTheme.focus.opacity(SeleneTokens.Alpha.shade)
                               : play == nil ? SeleneTheme.ink.opacity(SeleneTokens.Alpha.trace)
                               : SeleneTheme.glyph.opacity(SeleneTokens.Alpha.soft)))
        .overlay(shape.strokeBorder(lit || chosen ? SeleneTheme.focus
                                    : play == nil ? SeleneTheme.line : SeleneTheme.glyph.opacity(SeleneTokens.Alpha.veil),
                                    lineWidth: canvas.u(lit || chosen ? SeleneTokens.Space.focusStroke : SeleneTokens.Space.thinStroke)))
        .contentShape(shape)
    }
}
