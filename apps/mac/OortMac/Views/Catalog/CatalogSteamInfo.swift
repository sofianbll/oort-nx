import SwiftUI
import AppKit
import OortLibrary

/// A Steam game's head in the same Selene layout as an nxnative one: the shared
/// logo area, the Play/Options/favorite positions, the stats line and (in Collection) the genre
/// chips. Play follows `SteamPlayCoordinator`: Resume while the game runs, Cancel while
/// waiting for Steam, Try again after a failure, with a one-line note above the pills.
/// Options opens `CatalogOptionsView`.
struct CatalogSteamInfo: View {
    let game: CatalogGame
    let totalPlaytime: TimeInterval
    let lastPlayed: Date?
    /// Collection shows no pills, like its nxnative column.
    var collection = false
    var focused: Int? = nil
    var onAction: (Int) -> Void = { _ in }
    var onHover: (Int) -> Void = { _ in }
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    private var fields = SteamPersonalizations.shared.metadata
    private var picks = SteamPersonalizations.shared.artwork
    @ObservedObject private var facts = SteamGameFacts.shared
    @ObservedObject private var player = SteamPlayCoordinator.shared
    @ObservedObject private var logos = SteamLogoCache.shared
    private var metadata: SteamMetadata? { facts.metadata(for: game) }

    private var presentation: LibraryPresentation {
        let key = game.personalizationReference.key
        var overrides: [MetadataField: String] = [:]
        for field in MetadataField.allCases { overrides[field] = fields.value(titleID: key, field: field) }
        return LibraryPresentation(game: game, steamMetadata: metadata, overrides: overrides,
                                   totalPlaytime: totalPlaytime, lastPlayed: lastPlayed)
    }
    private var currentLogoKey: String { "\(game.id)|\(picks.revision)" }

    var body: some View {
        let presentation = presentation
        CatalogPageHead(game: game, logo: logos.logo(for: currentLogoKey), stats: SeleneStatsRow(presentation: presentation),
                        collection: collection) {
            actions
        } below: {
            // Spotlight places the genres in their own block under the head, as for nxnative games.
            if collection, !presentation.genres.isEmpty {
                SpotlightGenreChips(genres: presentation.genres).padding(.top, canvas.u(SeleneTokens.Space.panel))
            }
        }
        .task(id: "\(game.id)|\(localization.language.rawValue)") {
            await facts.load(game, language: localization.language)
        }
        .task(id: currentLogoKey) {
            await logos.load(game, key: currentLogoKey, picks: picks)
        }
    }

    @ViewBuilder
    private var actions: some View {
        if let note = playNote {
            Text(note)
                .seleneFont(.text, .semibold)
                .foregroundColor(SeleneTheme.ink75)
                .padding(.leading, canvas.u(collection ? 0 : 4))
                .padding(.top, canvas.u(SeleneTokens.Space.panel))
        }
        if !collection {
            GamePrimaryActions(primaryTitle: primaryTitle,
                               isFavorite: game.isFavorite, focused: focused,
                               primaryEnabled: primaryEnabled,
                               primaryWaveDots: primaryWaveDots,
                               onAction: onAction, onHover: onHover)
                .padding(.leading, canvas.u(SeleneTokens.Space.seam)).padding(.top, canvas.u(SeleneTokens.Space.control))
        }
    }

    private var phase: SteamPlayState.Phase { player.phase(of: game) }
    private var primaryEnabled: Bool {
        if case .idle = phase { return downloading ? SteamPlayCoordinator.steamClientURL != nil : player.canPlay(game) }
        return true
    }

    /// Steam is still installing the game: "Downloading" with the dots, as a Switch game's "Porting", in place of
    /// Play; it opens Steam's Downloads.
    private var downloading: Bool { player.isDownloading(game) }

    /// The pill says the download is under way, with the porting pill's dots, only while it can open Steam.
    private var primaryWaveDots: Bool {
        guard case .idle = phase, downloading else { return false }
        return SteamPlayCoordinator.steamClientURL != nil
    }

    private var primaryTitle: String {
        switch phase {
        case .running: return L10n.text("Resume")
        case .starting: return L10n.text("Cancel")
        case .failed: return L10n.text("Try again")
        case .idle:
            if downloading { return L10n.text("Downloading") }
            return player.canPlay(game) ? L10n.text("Play") : L10n.text("Unavailable")
        }
    }

    private var playNote: String? {
        switch phase {
        case .starting:
            return player.mayNeedSteam(game) ? L10n.text("Steam may need you. Check Steam, the game starts after.")
                                             : L10n.text("Waiting for Steam to start the game…")
        case .failed(.clientMissing): return L10n.text("Steam is not installed on this Mac.")
        case .failed(.handoffRejected): return L10n.text("Steam did not receive the request. Try again.")
        case .failed(.notStarted): return L10n.text("The game did not start. Check Steam, then try again.")
        case .failed(.unavailable): return L10n.text("Refresh the Steam source or check the installation in Steam.")
        case .idle:
            // The pill and the tile already say it; only a missing Steam needs a word.
            if downloading {
                return SteamPlayCoordinator.steamClientURL != nil ? nil : L10n.text("Steam is not installed on this Mac.")
            }
            return player.canPlay(game) ? nil : L10n.text("Refresh the Steam source or check the installation in Steam.")
        case .running: return nil
        }
    }
}

/// The head of a page nxnative does not build, for a Steam game and an app of this Mac: the shared logo area, the
/// source's actions, the stats line, then what the source adds, all arriving like an nxnative head.
struct CatalogPageHead<Actions: View, Below: View>: View {
    let game: CatalogGame
    var logo: NSImage? = nil
    let stats: SeleneStatsRow
    var collection = false
    @ViewBuilder let actions: Actions
    @ViewBuilder let below: Below
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneReduceMotion) private var reduceMotion
    @State private var shown = true
    @State private var restShown = true
    @State private var slid = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Spotlight moves only the logo and fades the rest in after it; Collection moves the whole column
            // (`SpotlightGameInfoView`, `CollectionInfoView`).
            GameLogoArea(title: game.name, logo: logo, collection: collection)
                .offset(x: collection || slid ? 0 : canvas.u(SpotlightGameInfoView.logoSlideDistance))
                .opacity(collection || shown ? 1 : 0)
            VStack(alignment: .leading, spacing: 0) {
                actions
                stats
                    .padding(.leading, canvas.u(collection ? 0 : 4)).padding(.top, canvas.u(collection ? 28 : 26))
                below
            }
            .opacity(collection || restShown ? 1 : 0)
        }
        .frame(width: collection ? nil : canvas.u(900), alignment: .leading)
        .frame(maxWidth: collection ? .infinity : nil, alignment: .topLeading)
        .opacity(!collection || shown ? 1 : 0)
        .offset(x: !collection || slid ? 0 : canvas.u(CollectionInfoView.slideDistance))
        .onAppear { reveal() }
        .onChange(of: game.id) { reveal() }
    }

    /// The nxnative head's arrival, motion for motion: in Spotlight the logo holds, then fades and slides while
    /// the pills and stats fade in after it; in Collection the whole column fades and slides. Reduce motion
    /// keeps the fades and drops the slides.
    private func reveal() {
        #if DEBUG
        if CollectionInfoView.oortProbeAtRest { return }
        #endif
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { shown = false; restShown = false; slid = reduceMotion }
        DispatchQueue.main.async {
            if collection {
                withAnimation(CollectionInfoView.fade) { shown = true; restShown = true }
                if !reduceMotion { withAnimation(CollectionInfoView.slide) { slid = true } }
            } else {
                withAnimation(SpotlightGameInfoView.logoFade) { shown = true }
                withAnimation(SpotlightGameInfoView.restMotion) { restShown = true }
                if !reduceMotion { withAnimation(SpotlightGameInfoView.logoSlide) { slid = true } }
            }
        }
    }
}

/// Decoded Steam logos, kept like nxnative ones (`GameArtLoader`): a game seen before shows its logo from the
/// first frame of its arrival, and a logo that lands later fades in over its title.
@MainActor
final class SteamLogoCache: ObservableObject {
    static let shared = SteamLogoCache()
    private let logos = NSCache<NSString, NSImage>()
    /// Bumped (animated) when a logo lands, so heads reading it redraw.
    @Published private var tick = 0

    func logo(for key: String) -> NSImage? {
        _ = tick
        return logos.object(forKey: key as NSString)
    }

    /// `key` names the game and the player's picks revision, so a new pick loads again.
    func load(_ game: CatalogGame, key: String, picks: SteamPersonalizationStore) async {
        guard logos.object(forKey: key as NSString) == nil else { return }
        let request = SteamArtworkRequest(game: game, role: .logo)
        var url = request.localURL(picks: picks)
        if url == nil, let id = request.appID { url = await SteamMetadataService.shared.image(appID: id, slot: .logo) }
        guard !Task.isCancelled, let url else { return }
        // Decoded off the main thread like an nxnative logo: a lazily decoded file cost the frame that drew it.
        let image = await GameArtLoader.decodeLogo(at: url)
        guard !Task.isCancelled, let image else { return }
        logos.setObject(image, forKey: key as NSString)
        withAnimation(SeleneTheme.arrival) { tick += 1 }
    }
}
