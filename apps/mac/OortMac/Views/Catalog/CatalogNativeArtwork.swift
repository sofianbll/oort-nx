import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter

/// Native-app artwork for non-nxnative entries, in the tile's layout role: a square
/// shows the app's own icon (or the player's pick), a portrait the cover. It never
/// asks Nintendo artwork services or writes the installed app.
struct CatalogNativeArtwork: View {
    let game: CatalogGame
    var role: LibraryArtworkRole = .cover
    /// The art's look (black and white while Steam installs the game).
    var look: PortingTileLook = .normal
    var cornerRadius: CGFloat = 12
    @Environment(\.seleneCanvas) private var canvas
    var body: some View {
        // No source label on the art: the page's Platform says Steam (maintainer's call, 15 Nov 2026).
        ZStack {
            SeleneTheme.glassSolid
            if let shortcut = game.macShortcut { MacShortcutArtwork(shortcut: shortcut, key: game.personalizationKey, role: role) }
            else { SteamArtwork(game: game, slot: role.slot) }
        }
        .portingLook(look, cornerRadius: canvas.u(cornerRadius))
        .accessibilityLabel(game.name)
    }
}

/// An app's own icon, as macOS gives it; nil once the app moved.
@MainActor enum MacAppIcon {
    static func image(_ shortcut: MacShortcutRecord) -> NSImage? {
        let key = "mac-icon|\(shortcut.url.path)|\(shortcut.bundleIdentifier)" as NSString
        if let icon = TileArtMemo.shared.object(forKey: key) { return icon }
        guard let url = shortcut.verifiedURL() else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: url.path)
        // macOS hands it over at 32 points, whose small picture a tile would enlarge: take its largest.
        if let largest = icon.representations.map(\.size).max(by: { $0.width < $1.width }) { icon.size = largest }
        TileArtMemo.store(icon, for: key)
        return icon
    }
}

private struct MacShortcutArtwork: View {
    let shortcut: MacShortcutRecord
    let key: String
    let role: LibraryArtworkRole
    @Environment(\.seleneCanvas) private var canvas
    private let picks = ArtworkPicks.shared
    @State private var image: NSImage?
    @State private var loadedKey: String?

    private var artKey: String { "mac|\(key)|\(role.rawValue)|\(picks.revision)" }
    private var fallback: NSImage? { MacAppIcon.image(shortcut) }

    var body: some View {
        ZStack {
            if let selected = loadedKey == artKey ? image : TileArtMemo.shared.object(forKey: artKey as NSString) {
                // An icon shows whole in its square, whatever its shape; a cover fills its box.
                Image(nsImage: selected).resizable().aspectRatio(contentMode: role == .square ? .fit : .fill)
            } else if let fallback {
                Image(nsImage: fallback).resizable().scaledToFit().padding(canvas.u(SeleneTokens.Space.control))
            } else {
                Image(systemName: "macwindow").resizable().scaledToFit().padding(canvas.u(SeleneTokens.Space.section))
            }
        }
        .clipped()
        .task(id: artKey) {
            let expected = artKey
            let decoded: NSImage? = if let url = picks.url(titleID: key, slot: role.slot) {
                await GameArtLoader.decode(at: url, maxPixelSize: 900)
            } else { nil }
            guard !Task.isCancelled else { return }
            if let decoded { TileArtMemo.store(decoded, for: expected as NSString) }
            image = decoded; loadedKey = expected
        }
    }
}

/// Where a Mac app tile's app is now, nil once it moved. It reads the app's files, so not on every draw.
@MainActor final class MacAppLink: ObservableObject {
    @Published private(set) var url: URL?
    private var gameID: UUID?

    init(_ game: CatalogGame?) { read(game) }

    func read(_ game: CatalogGame?) {
        gameID = game?.macShortcut == nil ? nil : game?.id
        url = game?.macShortcut?.verifiedURL()
    }

    func isMissing(_ game: CatalogGame) -> Bool { gameID == game.id && url == nil }
}

/// The page of an app of this Mac: a Steam game's head, with Open (or Locate the app once it moved) and Options,
/// then the description. It says only what the player's own choices hold (`MacAppPage`).
struct MacShortcutInfo: View {
    let game: CatalogGame
    let page: MacAppPage
    let actionTitle: String
    let isMissing: Bool
    var collection = false
    var focused: Int? = nil
    var canEdit = true
    /// Spotlight's page has risen: the whole description has its place.
    var expanded = false
    let onAction: (Int) -> Void
    var onHover: (Int) -> Void = { _ in }
    @Environment(\.seleneCanvas) private var canvas
    @State private var isOffline = false
    #if DEBUG
    /// A probe sets the connection instead of reading this Mac's.
    static var oortProbeOffline: Bool?
    #endif

    var body: some View {
        CatalogPageHead(game: game, stats: SeleneStatsRow(items: page.facts.map { .text($0.label, $0.value) }),
                        collection: collection) {
            HStack(spacing: canvas.u(SeleneTokens.Space.large)) {
                GamePrimaryActions(primaryTitle: actionTitle, primaryIcon: isMissing ? nil : .play,
                                   secondaryTitle: canEdit ? "Options" : nil, focused: focused,
                                   onAction: onAction, onHover: onHover)
                // The covers start right under the description: the sentence has no room there.
                if isOffline, collection { offline.help(offlineMessage).accessibilityHint(offlineMessage) }
            }
                .padding(.leading, canvas.u(collection ? 0 : SeleneTokens.Space.seam)).padding(.top, canvas.u(SeleneTokens.Space.control))
        } below: {
            if let description = page.description {
                Text(verbatim: description)
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink90)
                    .lineLimit(expanded ? 14 : 2)
                    .multilineTextAlignment(.leading)
                    .oortShadow(.text)
                    .padding(.leading, canvas.u(collection ? 0 : SeleneTokens.Space.seam)).padding(.top, canvas.u(SeleneTokens.Space.control))
            }
            // The app opens without a connection, and everything on its page is kept on this Mac.
            if isOffline, !collection {
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.seam)) {
                    offline
                    Text(verbatim: offlineMessage)
                        .seleneFont(.text)
                        .foregroundColor(SeleneTheme.ink90)
                        .fixedSize(horizontal: false, vertical: true)
                        .oortShadow(.text)
                }
                .accessibilityElement(children: .combine)
                .padding(.leading, canvas.u(SeleneTokens.Space.seam)).padding(.top, canvas.u(SeleneTokens.Space.control))
            }
        }
        .task {
            #if DEBUG
            if let probed = Self.oortProbeOffline { return isOffline = probed }
            #endif
            await ConnectivityWatcher.follow { isOffline = !$0 }
        }
    }

    private var offline: some View {
        Label(L10n.text("Offline"), systemImage: "wifi.slash")
            .seleneFont(.text, .semibold)
            .foregroundColor(SeleneTheme.ink90)
            .oortShadow(.text)
    }
    private var offlineMessage: String {
        L10n.format("The latest information and your local pictures stay visible. You can open %@.", [game.name])
    }
}
