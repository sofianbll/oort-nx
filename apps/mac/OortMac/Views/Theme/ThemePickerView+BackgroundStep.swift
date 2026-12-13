import SwiftUI
import AppKit
import UniformTypeIdentifiers
import OortLibrary

/// The background step: its tabs, the background and source tiles, their previews, credits and labels.
extension ThemePickerView {
    // MARK: - Background step

    var backgroundStep: some View {
        let list = backgrounds
        let focused = focusedBackground
        let gridWidth = CGFloat(ThemePickerState.backgroundColumns) * 226
        // Keep the grid and the preview inside the stage, including the focus ring and window gutters.
        let available = canvas.scale > 0 ? CGFloat(canvas.size.width) / canvas.scale : 0
        let previewWidth = min(820, max(SeleneTokens.Space.medium,
            available - gridWidth - SeleneTokens.Space.group - 2 * SeleneTokens.Space.chromeGutter))
        return ZStack(alignment: .top) {
            if let browse = browser.state {
                header(browse.source.title, Self.about(browse.source))
            } else {
                header(L10n.text("Choose your background"), L10n.text("Behind the menus and the home when no game is selected."))
            }
            HStack(alignment: .top, spacing: canvas.u(SeleneTokens.Space.group)) {
                if let browse = browser.state {
                    OnlineBrowsePanel(state: browse, loading: browser.loading, failed: browser.failed,
                                      downloadingID: transfer.itemID, progress: transfer.progress,
                                      downloaded: Set(theme.wallpapers.map(\.id)),
                                      searchText: $searchText, searchFocused: $searchFocused,
                                      onSubmit: submitSearch, onChip: tapChip, onTile: tapTile)
                } else {
                VStack(alignment: .leading, spacing: 0) {
                    tabs
                        .padding(.bottom, canvas.u(SeleneTokens.Space.control))
                    Text(L10n.text(ThemeBackgrounds.group(focused, tab: state.tab)))
                        .seleneFont(.badge, .semibold)
                        .foregroundColor(SeleneTheme.ink75)
                        .padding(.leading, canvas.u(SeleneTokens.Space.small))
                        .padding(.bottom, canvas.u(SeleneTokens.Space.small))
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            grid(count: list.count, columns: ThemePickerState.backgroundColumns) { index in
                                backgroundTile(list[index], focused: index == state.backgroundIndex,
                                               inUse: list[index] == inUse)
                                    .id(index)
                                    .onTapGesture { tap(index) }
                            }
                            .padding(.vertical, canvas.u(SeleneTokens.Space.small))
                        }
                        .scrollIndicators(.hidden)
                        .frame(width: canvas.u(gridWidth), height: canvas.u(500))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                                     .init(color: .black, location: 1 - 150 / 500),
                                                     .init(color: .clear, location: 1)],
                                             startPoint: .top, endPoint: .bottom))
                        .onChange(of: state.backgroundIndex) { _, index in
                            withAnimation(reduceMotion ? nil : SeleneTheme.quick) {
                                proxy.scrollTo(index - index % ThemePickerState.backgroundColumns, anchor: .center)
                            }
                        }
                    }
                }
                }
                VStack(alignment: .leading, spacing: 0) {
                    ThemePreview(palette: theme.palette, wallpaperURL: previewURL(focused), games: games, width: previewWidth,
                                 videoURL: previewVideo, shade: settings.settings.backgroundShade,
                                 animated: settings.settings.animatedBackground)
                    Text(creditLine(focused) ?? " ")
                        .seleneFont(.text)
                        .foregroundColor(SeleneTheme.ink75)
                        .lineLimit(1)
                        .padding(.top, canvas.u(SeleneTokens.Space.medium))
                        .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
                    OortItemActions(hints: rightHints, deletes: [.y])
                        .padding(.top, canvas.u(SeleneTokens.Space.medium))
                }
            }
            .padding(.top, canvas.u(SeleneTokens.Space.stageDrop))
        }
        .task(id: videoToPreview(focused)) {
            previewVideo = nil
            guard let url = videoToPreview(focused) else { return }
            // Only once the focus rests: moving through the grid streams nothing.
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            previewVideo = url
        }
    }

    /// The video the preview plays for the focus: an online item's small loop, or a video of yours or a download.
    private func videoToPreview(_ choice: ThemeBackgroundChoice) -> URL? {
        guard !reduceMotion, settings.settings.animatedBackground else { return nil }
        if let browse = browser.state { return browse.focusedItem?.previewURL }
        guard case .wallpaper(let id) = choice, let wallpaper = theme.wallpaper(for: id),
              wallpaper.kind == .video else { return nil }
        return wallpaper.url
    }

    /// Wallpapers | Live, between the shoulder badges, as on the home.
    var tabs: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
            SelenePromptBadge(button: .lb, height: 26).accessibilityHidden(true)
            OortTabs(items: BackgroundTab.allCases.map { .init(id: $0, title: $0 == .wallpapers ? L10n.text("Wallpapers") : L10n.text("Live")) },
                     selected: state.tab, select: switchTab(to:))
            SelenePromptBadge(button: .rb, height: 26).accessibilityHidden(true)
        }
        .padding(.leading, canvas.u(SeleneTokens.Space.tight))
    }

    /// The line under a source's name while browsing it.
    static func about(_ source: BackgroundSourceID) -> String {
        switch source {
        case .wallhaven: return L10n.text("Safe for work, 2K and up. Every picture belongs to its owner.")
        case .danbooru: return L10n.text("General rating only, 2K and up. Every picture belongs to its artist.")
        case .motionbgs: return L10n.text("Looping live wallpapers in 4K and HD. Every video belongs to its owner.")
        case .steam: return L10n.text("Animated profile backgrounds, made by the games' studios for Steam.")
        }
    }

    /// The focused online item's thumbnail while browsing, else the focused tile's wallpaper.
    private func previewURL(_ choice: ThemeBackgroundChoice) -> URL? {
        if let browse = browser.state {
            return browse.focusedItem?.thumbnailURL ?? theme.wallpaper(for: settings.settings.wallpaperID)?.url
        }
        return wallpaperURL(choice)
    }

    /// Under the preview: the online item, or a download's credit.
    private func creditLine(_ choice: ThemeBackgroundChoice) -> String? {
        if let browse = browser.state {
            guard let item = browse.focusedItem else { return nil }
            var parts = [item.source.title, item.title]
            if let author = item.author { parts.append(L10n.format("art by %@", [String(describing: author)])) }
            parts.append("\(item.width) × \(item.height)")
            return parts.joined(separator: " · ")
        }
        if case .wallpaper(let id) = choice, let credit = theme.credits[id] { return credit.line }
        return nil
    }

    private func wallpaperURL(_ choice: ThemeBackgroundChoice) -> URL? {
        switch choice {
        case .theme: return theme.wallpaper(for: nil)?.url
        case .none: return nil
        case .add: return theme.wallpaper(for: settings.settings.wallpaperID)?.url
        case .wallpaper(let id): return theme.wallpaper(for: id)?.url
        case .online: return theme.wallpaper(for: settings.settings.wallpaperID)?.url
        }
    }

    /// The tile of the background in use, marked even when focus is elsewhere.
    private var inUse: ThemeBackgroundChoice? {
        ThemeBackgrounds.inUse(settings.settings.wallpaperID, tab: state.tab,
                               themeID: theme.palette.id, wallpapers: theme.wallpapers)
    }

    private func backgroundTile(_ choice: ThemeBackgroundChoice, focused: Bool, inUse: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: canvas.u(SeleneTokens.Radius.content), style: .continuous)
        return ZStack(alignment: .bottomLeading) {
            Rectangle().fill(SeleneTheme.baseGradient)
            switch choice {
            case .theme:
                if let url = theme.wallpaper(for: nil)?.url { WallpaperThumb(url: url) }
                tileLabel(label(choice))
            case .none:
                if state.tab == .live {
                    MoonlightBackdrop(accent: SeleneTheme.backgroundLight, ink: SeleneTheme.ink, moving: false, asImage: true,
                                      surface: SeleneTheme.moonlightSurface)
                }
                tileLabel(label(choice))
            case .add:
                SeleneTheme.glassSolid
                VStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                    MaterialIconView(.add, size: 34).foregroundColor(SeleneTheme.ink)
                    Text(state.tab == .live ? L10n.text("Add your video…") : L10n.text("Add your own…")).seleneFont(.text).foregroundColor(SeleneTheme.ink90)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .wallpaper(let id):
                if let url = theme.wallpaper(for: id)?.url { WallpaperThumb(url: url) }
                if state.tab == .live {
                    MaterialIconView(.play, size: 22)
                        .foregroundColor(SeleneTheme.artInk)
                        .padding(canvas.u(SeleneTokens.Space.compact))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .oortShadow(.text)
                }
            case .online(let source):
                sourceTile(source)
            }
            if inUse {
                // The theme's accent: a thin inner border and a check in the corner.
                MaterialIconView(.check, size: 18)
                    .foregroundColor(SeleneTheme.glyph)
                    .padding(canvas.u(SeleneTokens.Space.hairline))
                    .background(Circle().fill(SeleneTheme.artShade.opacity(SeleneTokens.Alpha.veil)))
                    .padding(canvas.u(SeleneTokens.Space.compact))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: canvas.u(204), height: canvas.u(115))
        .clipShape(shape)
        .overlay(shape.strokeBorder(inUse ? SeleneTheme.glyph : SeleneTheme.ink15,
                                    lineWidth: inUse ? canvas.u(2.5) : 1))
        .modifier(TileFocus(focused: focused, radius: 12, scale: 1.06))
        .padding(.horizontal, canvas.u(SeleneTokens.Space.small))
        .padding(.top, canvas.u(SeleneTokens.Space.small))
        .padding(.bottom, canvas.u(SeleneTokens.Space.line))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label(choice))
        .accessibilityValue(inUse ? L10n.text("In use") : "")
        .accessibilityAddTraits(focused ? [.isButton, .isSelected] : .isButton)
    }

    private func sourceTile(_ source: BackgroundSourceID) -> some View {
        ZStack {
            SeleneTheme.glassSolid
            VStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                MaterialIconView(.language, size: 30).foregroundColor(SeleneTheme.ink)
                Text(source.title).seleneFont(.text, .semibold).foregroundColor(SeleneTheme.ink)
                Text(L10n.text("Browse online")).seleneFont(.badge).foregroundColor(SeleneTheme.ink60)
            }
        }
    }

    private func tileLabel(_ text: String) -> some View {
        Text(text)
            .seleneFont(.text)
            .foregroundColor(SeleneTheme.artInk)
            .padding(.horizontal, canvas.u(SeleneTokens.Space.small))
            .padding(.top, canvas.u(SeleneTokens.Space.hairline))
            .padding(.bottom, canvas.u(SeleneTokens.Space.tight))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(SeleneTheme.artShade.opacity(SeleneTokens.Alpha.muted))
    }

    private func label(_ choice: ThemeBackgroundChoice) -> String {
        switch choice {
        case .theme: return L10n.text("Theme's own")
        case .none: return state.tab == .live ? L10n.text("Moonlight") : L10n.text("None")
        case .add: return state.tab == .live ? L10n.text("Add your video") : L10n.text("Add your own")
        case .wallpaper(let id): return theme.wallpaperTitle(for: id)
        case .online(let source): return L10n.format("Browse %@", [String(describing: source.title)])
        }
    }
}
