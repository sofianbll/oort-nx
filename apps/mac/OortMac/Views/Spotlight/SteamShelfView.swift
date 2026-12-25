import SwiftUI
import OortLibrary

/// The library narrowed to Steam without a game to show: what its reading found or where it stands, and its button.
/// Beside Spotlight's row and in the middle of Collection.
struct SteamShelfView: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var locale

    let shelf: SteamShelf
    let focused: Bool
    /// Canvas units left beside it; its lines wrap rather than leave a small window.
    var room = SeleneTokens.Space.questionMeasure
    let press: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: canvas.u(SeleneTokens.Space.large)) {
            MaterialIconView(shelf.request == .cancelSteamRefresh ? .sync : .search, size: SeleneTokens.Space.group)
                .foregroundStyle(SeleneTheme.glyph)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.compact)) {
                Text(shelf.title.text(locale)).seleneFont(.heading, .semibold).foregroundStyle(SeleneTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(shelf.lines, id: \.key) { line in
                    Text(line.text(locale)).seleneFont(.row).foregroundStyle(SeleneTheme.ink75)
                }
                SelenePillButton(title: shelf.opensSettings ? "Open settings" : shelf.button.key, focused: focused,
                                 fillsOnFocus: false, action: press)
                    .padding(.top, canvas.u(SeleneTokens.Space.panel))
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: canvas.u(min(SeleneTokens.Space.questionMeasure, room)), alignment: .leading)
        .onChange(of: shelf.title) { _, title in AccessibilityNotification.Announcement(title.text(locale)).post() }
    }
}

extension IntegrationWords {
    /// In the app's language, with its plural.
    func text(_ context: AppLocale? = nil) -> String {
        count.map { L10n.count(key, $0, context: context) } ?? L10n.text(key, context: context ?? L10n.context)
    }
}
