import SwiftUI
import OortLibrary

/// Selene's top bar (Main.xaml HubTopBarBackground + HomeNav.RenderFilterTabs):
/// 110 high, 64 side margins, LB · filter tabs · RB centered, profile avatar and clock on the right.
/// Shared by Spotlight and Collection.
struct SpotlightTopBar: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @Environment(\.nxAppLocale) private var locale
    @Environment(\.profilePortrait) private var profile
    @Environment(\.integrationBar) private var integrationBar

    let filter: LibraryFilter
    let sort: LibrarySort
    var tabs = LibraryFilter.defaultTabs
    var played = LibraryPlayed.any
    /// The Steam filter in force, in Steam's words.
    var steam: IntegrationWords? = nil
    /// Opens Sort and filter; its button is always there, the hint is not.
    var onFilters: (() -> Void)?
    var showClock: Bool = true
    var profileFocused = false
    /// The profile's Nextendo account: its presence dot shows while the profile is visible online.
    var nextendo: NextendoSettings? = nil
    var onSelect: (LibraryFilter) -> Void = { _ in }


    var body: some View {
        ZStack {
            HStack {
                integrationBar
                Spacer()
            }
            // Two sides of one width keep the tabs in the middle, whatever stands on the right.
            HStack(spacing: 0) {
                Color.clear.frame(height: 0)
                HStack(spacing: 0) {
                    badge(.lb)
                    OortTabs(items: LibraryFilter.tabs(tabs + [filter]).map { .init(id: $0, title: L10n.text($0.rawValue)) },
                             selected: filter, select: onSelect)
                    badge(.rb)
                }
                .layoutPriority(1)
                HStack(spacing: 0) {
                    // Its words are cut before they reach the avatar.
                    if let onFilters { activeFilter(onFilters) }
                    Spacer(minLength: canvas.u(SeleneTokens.Space.medium))
                    player.layoutPriority(1)
                }
                .frame(minWidth: 0, maxWidth: .infinity)
            }
        }
        .accessibilityValue(L10n.text(sort.title, context: locale))
        .padding(.horizontal, canvas.u(SeleneTokens.Space.chromeGutter))
        .frame(height: canvas.u(110))
    }

    /// Selene's order, right to left: the clock, then the profile's avatar just before it.
    private var player: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            if let profile { profileButton(profile) }
            if showClock {
                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour().minute())
                        .seleneFont(.heading)
                        .foregroundColor(SeleneTheme.ink)
                        .monospacedDigit()
                }
            }
        }
        .fixedSize()
    }

    private func profileButton(_ profile: LocalProfile) -> some View {
        Button(action: Self.openProfile) {
            ProfilePortrait(profile: profile, size: 44, ring: true)
                .overlay(alignment: .bottomTrailing) {
                    if let nextendo, profile.sharesPresence {
                        OnlineDot(nextendo: nextendo).offset(x: canvas.u(2), y: canvas.u(2))
                    }
                }
                .modifier(TileFocus(focused: profileFocused, radius: 22, scale: 1.1))
        }
        .buttonStyle(OortPressStyle())
        .accessibilityLabel(profile.name)
        .accessibilityHint(L10n.text("Open profile", context: locale))
        .accessibilityAddTraits(profileFocused ? .isSelected : [])
    }

    static func openProfile() { NotificationCenter.default.post(name: .nxOpenLocalProfile, object: nil) }

    /// Says why games are missing, and opens the panel that brings them back.
    private func activeFilter(_ open: @escaping () -> Void) -> some View {
        Button(action: open) {
            HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                MaterialIconView(.tune, size: 20)
                if steam != nil || played != .any {
                    Text(L10n.text(shown, context: locale)).seleneFont(.text, .medium).lineLimit(1)
                }
            }
            .foregroundStyle(SeleneTheme.ink)
            .padding(.horizontal, canvas.u(SeleneTokens.Space.medium))
            .padding(.vertical, canvas.u(SeleneTokens.Space.tight))
            .oortPanel(radius: canvas.u(SeleneTokens.Radius.hint) * 2, raised: true)
        }
        .buttonStyle(OortPressStyle())
        .padding(.leading, canvas.u(SeleneTokens.Space.small))
        .accessibilityLabel(L10n.text("Sort and filter", context: locale))
        .accessibilityValue(L10n.text(shown, context: locale))
    }

    private var shown: String { steam?.key ?? played.rawValue }

    private func badge(_ button: PromptButton) -> some View {
        SelenePromptBadge(button: button, height: 26)
            .padding(.horizontal, canvas.u(SeleneTokens.Space.compact))
            .accessibilityHidden(true)
    }
}

/// The presence dot on the avatar: green while Nextendo shares this profile as online.
private struct OnlineDot: View {
    @ObservedObject var nextendo: NextendoSettings
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        if nextendo.presenceShared == true {
            Circle().fill(SeleneTheme.statusOK)
                .frame(width: canvas.u(12), height: canvas.u(12))
                .overlay(Circle().strokeBorder(SeleneTheme.scrim, lineWidth: canvas.u(SeleneTokens.Space.focusStroke)))
                .accessibilityHidden(true)
        }
    }
}

/// Sort and filter, beside the games they change. A choice applies at once and the panel stays open.
struct LibrarySortMenu: View {
    /// The sort and the choice of Games shown.
    let query: LibraryQuery
    /// Steam's source is on.
    let offersSteam: Bool
    /// What Steam's reading says and offers, once Steam is chosen.
    let shelf: SteamShelf?
    let focused: LibraryMenuItem
    let choose: (LibraryMenuItem) -> Void
    let close: () -> Void
    @Environment(\.seleneCanvas) private var canvas

    var body: some View {
        ZStack(alignment: .trailing) {
            SeleneTheme.scrim45.contentShape(Rectangle()).onTapGesture(perform: close)
            OortSidePanel(title: L10n.text("Sort and filter"), focus: focused) {
                SettingsSubheading(L10n.text("Sort games"))
                // Every row is known by its item: the panel finds the one in focus.
                ForEach(LibrarySort.allCases.map(LibraryMenuItem.sort), id: \.self) { row($0) }
                SettingsSubheading(L10n.text("Games shown"))
                ForEach(LibraryMenuItem.gamesShown(steam: offersSteam, in: query), id: \.self) { row($0) }
            }
            .accessibilityAction(named: Text(L10n.text("Back")), close)
            VStack {
                Spacer()
                SeleneHintsBar(left: [HintItem(.b, "Back", action: close)],
                               right: [HintItem(.a, "Select", action: { choose(focused) })])
            }
        }
    }

    private func row(_ item: LibraryMenuItem) -> some View {
        let chosen = item.isChosen(in: query)
        // Its identity holds while its words follow the reading: the focus stays on it.
        let reading = item == .steamReading ? shelf : nil
        return Button { choose(item) } label: {
            SeleneOptionRow(icon: nil, title: L10n.text(reading?.button.key ?? item.title), about: reading?.title.text(), focused: item == focused) {
                if chosen { MaterialIconView(.check, size: 24).foregroundStyle(SeleneTheme.ink) }
            }
        }
        .buttonStyle(OortPressStyle())
        .containerValue(\.oortSettingsRow, true)
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    static func handle(_ action: GamepadAction, in options: [LibraryMenuItem], focused: inout LibraryMenuItem?,
                       choose: (LibraryMenuItem) -> Void) {
        guard let item = focused else { return }
        switch action {
        case .navigateUp, .navigateDown:
            var position = FocusIndex(index: options.firstIndex(of: item) ?? 0)
            position.move(by: action == .navigateUp ? -1 : 1, count: options.count)
            focused = options[position.index]
        case .confirm: choose(item)
        case .cancel, .rightStickPress, .menu: focused = nil
        default: break
        }
    }

    static func hint(_ sort: LibrarySort, action: @escaping () -> Void) -> HintItem {
        HintItem(.rs, "Sort and filter", hold: L10n.text(sort.title), action: action)
    }
}
