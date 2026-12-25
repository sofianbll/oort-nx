import Foundation
import OortLibrary
import NxnativeAdapter

/// The game Change artwork and Change metadata personalize, whatever its source. nxnative
/// games keep their picks in `ArtworkPicks`/`MetadataPicks` and their Mac app icon flow;
/// Steam games keep theirs in `SteamPersonalizationStore` and never touch the installed app.
/// An app of this Mac keeps its picks where nxnative games do, never in the app: it has no store,
/// and nothing is asked about it before the player says so (`MacAppLookup`).
@MainActor
struct PersonalizationSubject {
    let id: UUID
    let name: String
    /// The picks' key: the nxnative personalization key, "steam-<appid>", or the Mac app tile's own.
    let key: String
    /// The nxnative game, for Switch sources (Title DB, GameTDB, Nintendo store) and the app icon.
    let ported: PortedGame?
    /// The Steam game, for Steam's own art and store facts.
    let steam: CatalogGame?
    /// The tile of an app of this Mac.
    let macApp: CatalogGame?

    init(_ game: PortedGame, viewModel: AppViewModel) {
        id = game.id; name = game.name; key = viewModel.personalizationKey(for: game)
        ported = game; steam = nil; macApp = nil
    }

    /// A game nxnative does not build: Steam's, or an app of this Mac.
    init(catalog game: CatalogGame) {
        id = game.id; name = game.name; key = game.personalizationReference.key
        ported = nil
        steam = game.macShortcut == nil ? game : nil
        macApp = game.macShortcut == nil ? nil : game
    }

    var titleId: String? { ported?.titleId }
    var steamAppID: UInt32? { steam?.steamGame?.appID }
    var platformKind: PlatformKind {
        if macApp != nil { return .mac }
        return steam != nil ? .steam : (ported?.isSwitch2 == true ? .switch2 : .switch1)
    }
    /// Whether a picture has a place on its screens: an app of this Mac shows no logo.
    func shows(_ slot: ArtworkSlot) -> Bool { macApp == nil || slot != .logo }

    /// Options says whether the title of an app of this Mac ever left it: called before each search by title.
    func titleLeaves() throws { if macApp != nil { try GameMatches.shared.noteSearch(key) } }

    private var steamArt: SteamPersonalizationStore { SteamPersonalizations.shared.artwork }
    private var steamFields: SteamPersonalizationStore { SteamPersonalizations.shared.metadata }

    // MARK: Artwork picks

    func artworkURL(_ slot: ArtworkSlot) -> URL? {
        steam != nil ? steamArt.url(titleID: key, slot: slot) : ArtworkPicks.shared.url(titleID: key, slot: slot)
    }

    /// `source`: the site it came from, said again in the Options of an app of this Mac.
    func saveArtwork(_ data: Data, slot: ArtworkSlot, source: String? = nil, viewModel: AppViewModel) throws {
        if steam != nil { try steamArt.save(fields: [:], images: [slot: data], automatic: [], titleID: key) }
        else { _ = try ArtworkPicks.shared.save(data, titleID: key, slot: slot, source: macApp == nil ? nil : source) }
        viewModel.undoOffers.retract(inOptionsOf: id)
    }

    func removeArtwork(_ slot: ArtworkSlot, viewModel: AppViewModel) throws {
        if steam != nil { try steamArt.save(fields: [:], images: [:], automatic: [slot], titleID: key) }
        else { ArtworkPicks.shared.remove(titleID: key, slot: slot) }
        viewModel.undoOffers.retract(inOptionsOf: id)
    }

    // MARK: Metadata picks

    func metadataPick(_ field: MetadataField) -> String? {
        steam != nil ? steamFields.value(titleID: key, field: field) : MetadataPicks.shared.value(titleID: key, field: field)
    }

    /// Keeps the player's value, or (nil) goes back to the store's, and to nothing for an app of this Mac.
    func pickMetadata(_ value: String?, field: MetadataField, source: String? = nil, viewModel: AppViewModel) throws {
        if steam != nil { try steamFields.save(fields: [field: value ?? ""], images: [:], automatic: [], titleID: key) }
        else if let ported { try viewModel.store.pickMetadata(value, field: field, for: ported) }
        else { try MetadataPicks.shared.set(value ?? "", titleID: key, field: field, source: source) }
        viewModel.undoOffers.retract(inOptionsOf: id)
    }
}

extension SteamMetadata {
    /// The store's value for a Change metadata field, as one line (genres comma-separated).
    func value(_ field: MetadataField) -> String? {
        let text: String?
        switch field {
        case .description: text = description
        case .genres: text = genres.joined(separator: ", ")
        case .developer: text = developers.joined(separator: ", ")
        case .publisher: text = publishers.joined(separator: ", ")
        case .releaseDate: text = releaseDate
        }
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
