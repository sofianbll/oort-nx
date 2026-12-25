import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter

/// The selected game's backdrop art and logo for a screen: loads them after a
/// 150 ms settle (a held stick does not load every game it passes) and
/// publishes the hero for `SeleneArtBackground` and `logoTick` so the screen
/// redraws when a logo lands in `GameArtLoader`'s cache. Shared by Spotlight,
/// Collection (and Details).
@MainActor
final class SeleneHeroArt: ObservableObject {
    @Published private(set) var image: NSImage?
    /// Changes whenever `image` does; drives the crossfade.
    @Published private(set) var key = "none"
    @Published private(set) var logoTick = 0

    /// Whether the art in hand is this game's.
    func shows(_ id: UUID) -> Bool { image != nil && HeroArtKey.belongs(key, to: id) }

    func heroTaskKey(_ game: PortedGame?, metadata: NintendoStoreMetadata?) -> String {
        guard let game else { return "none" }
        let remote = metadata?.headerImageURL ?? metadata?.imageURL
        return "hero|\(game.id)|\(remote?.absoluteString ?? "")|\(ArtworkPicks.shared.revision)"
    }

    func logoTaskKey(_ game: PortedGame?, metadata: NintendoStoreMetadata?) -> String {
        guard let game else { return "none" }
        return "logo|\(game.id)|\(metadata?.logoURL?.absoluteString ?? "")|\(ArtworkPicks.shared.revision)"
    }

    /// The cached logo; reading `logoTick` makes the caller's body depend on it.
    func logo(for game: PortedGame) -> NSImage? {
        _ = logoTick
        return GameArtLoader.shared.cachedLogo(for: game)
    }

    /// `current` re-reads the screen's selected game after each await.
    /// `settle` is the pause before loading; Collection waits longer so its logo leads.
    func loadHero(game: PortedGame?, current: () -> UUID?, metadata: NintendoStoreMetadata?,
                  artwork: ArtworkStore, personalizations: CatalogPersonalizations,
                  settle: UInt64 = 150_000_000, keepsWithoutGame: Bool = false) async {
        guard let game else {
            // Spotlight keeps the last game's art over a card, so coming back to that game needs no reload.
            if !keepsWithoutGame {
                image = nil
                key = "none"
            }
            return
        }
        // A new catalogue URL can arrive after the playable page has already shown its local fallback.
        let loadedFor = HeroArtKey.make(game.id, heroTaskKey(game, metadata: metadata))
        if key.hasPrefix(loadedFor) { return }
        try? await Task.sleep(nanoseconds: settle)
        guard !Task.isCancelled else { return }
        let loaded = await GameArtLoader.shared.hero(
            for: game, metadata: metadata, artwork: artwork, personalizations: personalizations)
        guard !Task.isCancelled, current() == game.id else { return }
        image = loaded
        key = loaded.map { loadedFor + "\(ObjectIdentifier($0).hashValue)" } ?? "none"
    }

    func catalogHeroTaskKey(_ game: CatalogGame?) -> String {
        guard let game, game.nxnativeGame == nil else { return "none" }
        if game.macShortcut != nil { return "mac-hero|\(game.id)|\(ArtworkPicks.shared.revision)" }
        return "steam-hero|\(game.id)|\(SteamPersonalizations.shared.artwork.revision)"
    }

    /// The hero of a game nxnative does not build, through the same image, key and crossfade as an nxnative one: for
    /// a Steam game the player's pick, else the automatic choice kept from last time, else a new one (`SteamBackdropChoice`:
    /// screen-shaped store art, LaunchBox's PC fan art, then the first screenshot, the library banner last). An app of
    /// this Mac has only the player's background; without one, no other game's art stays behind it. No game (or an
    /// nxnative one) leaves the image to `loadHero`.
    func loadCatalogHero(game: CatalogGame?, current: () -> UUID?, artwork: ArtworkStore,
                         settle: UInt64 = 150_000_000) async {
        guard let game, game.nxnativeGame == nil else { return }
        let isMacApp = game.macShortcut != nil
        let loadedFor = HeroArtKey.make(game.id, isMacApp ? "m\(ArtworkPicks.shared.revision)"
                                                          : "s\(SteamPersonalizations.shared.artwork.revision)")
        if key.hasPrefix(loadedFor) { return }
        let background = isMacApp ? ArtworkPicks.shared.url(titleID: game.personalizationKey, slot: .background) : nil
        if isMacApp, background == nil {
            image = nil
            key = "none"
            return
        }
        try? await Task.sleep(nanoseconds: settle)
        guard !Task.isCancelled else { return }
        let url: URL? = if isMacApp { background } else { await GameArtLoader.steamHeroURL(for: game, artwork: artwork) }
        guard !Task.isCancelled else { return }
        // Decoded off the main thread like an nxnative hero; a lazily decoded file cost its first frame 40–60 ms.
        let loaded: NSImage? = if let url { await GameArtLoader.decodeHero(at: url) } else { nil }
        guard !Task.isCancelled, current() == game.id else { return }
        image = loaded
        key = loaded.map { loadedFor + "\(ObjectIdentifier($0).hashValue)" } ?? "none"
    }

    func loadLogo(game: PortedGame?, metadata: NintendoStoreMetadata?,
                  artwork: ArtworkStore, personalizations: CatalogPersonalizations) async {
        guard let game, GameArtLoader.shared.cachedLogo(for: game) == nil else { return }
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard !Task.isCancelled else { return }
        let loaded = await GameArtLoader.shared.logo(
            for: game, metadata: metadata, artwork: artwork, personalizations: personalizations)
        guard loaded != nil, !Task.isCancelled else { return }
        withAnimation(SeleneTheme.arrival) { logoTick += 1 }
    }
}
