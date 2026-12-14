import Foundation

extension GameDetailPresentation {
    /// A Steam game's page facts, for the same About, activity and stats views as an nxnative game.
    /// Facts delivered for another AppID are ignored; personal fields win. Nothing nxnative is
    /// claimed: no engine, build, sources or save folder, and Play waits for the Steam launch step.
    public init(steamRecord game: CatalogGame, metadata: SteamMetadata?,
                overrides: [MetadataField: String] = [:],
                totalPlaytime: TimeInterval, lastPlayed: Date?, now: Date = Date(),
                sessions: [PlaySession] = [], libraryGames: [CatalogGame] = [],
                playtimeByGame: [UUID: TimeInterval] = [:], calendar: Calendar = .current) {
        let appID = game.steamGame?.appID
        let facts = metadata.flatMap { $0.appID == appID ? $0 : nil }
        title = game.name
        console = "Steam"
        eyebrow = ""
        description = overrides[.description] ?? facts?.description ?? ""
        descriptionIsEnglishFallback = false
        // Steam answers in the asked language or English without saying which; only text cached for another
        // asked language (an offline page) is named, as a Switch page names its store's language.
        let shownLanguage = facts.flatMap { $0.language == SteamMetadata.language(L10n.context.language) ? nil : SteamMetadata.code($0.language) }
        // Text cached for another language waits for Steam's answer before Wikipedia stands in.
        descriptionSettled = shownLanguage == nil
        descriptionExcerpt = nil
        descriptionIsExcerpt = false
        descriptionSource = nil
        if overrides[.description] != nil {
            descriptionLanguage = "custom"
            descriptionLanguageNote = nil
        } else if let shownLanguage, !description.isEmpty {
            descriptionLanguage = shownLanguage
            let name = L10n.context.formatLocale.localizedString(forLanguageCode: shownLanguage) ?? shownLanguage
            descriptionLanguageNote = L10n.format("Description in %@.", [name])
        } else {
            descriptionLanguage = nil
            descriptionLanguageNote = nil
        }
        genres = Self.steamGenres(for: game, metadata: metadata, override: overrides[.genres])
        // Steam's dates are display text in the store's language: shown as given, never re-parsed.
        let release = (overrides[.releaseDate] ?? facts?.releaseDate)?.trimmingCharacters(in: .whitespaces)
        released = release.flatMap { $0.isEmpty ? nil : $0 }
        releaseYear = release.flatMap { text in
            text.range(of: #"\b(?:19|20)\d{2}\b"#, options: .regularExpression).map { String(text[$0]) }
        }
        let developers = overrides[.developer].map { [$0] } ?? facts?.developers ?? []
        let publishers = overrides[.publisher].map { [$0] } ?? facts?.publishers ?? []
        developerLine = [developers, publishers]
            .map { $0.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
            .first { !$0.isEmpty }?.joined(separator: ", ")
        publisher = publishers.first
        let week = Activity.summary(sessions: sessions.filter { $0.gameID == game.id }, now: now, calendar: calendar)
        thisWeek = LibraryPresentation.duration(week.thisWeek)
        rank = Self.rank(id: game.id, name: game.name, total: totalPlaytime,
                         others: libraryGames.filter { !$0.isHidden }.map { ($0.id, $0.name) }, playtimes: playtimeByGame)
        playtime = LibraryPresentation.duration(totalPlaytime)
        self.lastPlayed = LibraryPresentation.relative(lastPlayed, now: now)
        neverPlayed = totalPlaytime <= 0 && lastPlayed == nil
        version = "—"
        size = "—"
        toolchainVerified = false
        toolchainNote = nil
        canPlay = false
        canRebuild = false
        sourcesDetached = false
        hasBaseSource = false
        storeURL = appID.flatMap { URL(string: "https://store.steampowered.com/app/\($0)/") }
        hltbURL = Self.hltbURL(for: game.name)
        appPath = game.steamGame?.firstAvailableInstallation?.primaryApplication?.url.path ?? ""
        savePath = ""
    }

    /// The genre chips can draw without building the page's rank, activity and details.
    public static func steamGenres(for game: CatalogGame, metadata: SteamMetadata?, override: String?) -> [String] {
        let facts = metadata.flatMap { $0.appID == game.steamGame?.appID ? $0 : nil }
        let names = override.map { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            ?? facts?.genres ?? []
        return GameGenre.list(names)
    }
}
