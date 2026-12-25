import Foundation

/// What the page of an app of this Mac says, in the order of the other games: platform, release date, genre,
/// description, screenshots. Every value is the player's own, kept by Oort NX: building the page asks no service and
/// reads nothing from the app. A shortcut has no play time, and a value nobody gave has no place on the page.
public struct MacAppPage: Equatable, Sendable {
    /// `label` is a catalog key.
    public struct Fact: Equatable, Sendable {
        public let label: String
        public let value: String
    }

    public let facts: [Fact]
    public let description: String?
    public let screenshots: [URL]

    public init(values: [MetadataField: String], screenshots: [URL] = [], context: AppLocale = L10n.context) {
        let date = DetailsFacts.text(values[.releaseDate]).map { Self.day($0, locale: context.formatLocale) ?? $0 }
        let genres = GameGenre.list((values[.genres] ?? "").split(separator: ",").map(String.init)).prefix(3)
        var facts = [Fact(label: "PLATFORM", value: L10n.text("Mac", context: context))]
        if let date { facts.append(.init(label: "Release date", value: date)) }
        if !genres.isEmpty { facts.append(.init(label: "Genres", value: genres.joined(separator: ", "))) }
        self.facts = facts
        self.description = DetailsFacts.text(values[.description])
        self.screenshots = screenshots
    }

    /// The page of a tile, from what the player chose for it.
    public init(game: CatalogGame, picks: MetadataPicks = .shared, artwork: ArtworkPicks = .shared) {
        // Read so a screen redraws on each change: the table and the files behind them are not observed.
        _ = (picks.revision, artwork.revision)
        let key = game.personalizationKey
        var values: [MetadataField: String] = [:]
        for field in MetadataField.allCases { values[field] = picks.value(titleID: key, field: field) }
        self.init(values: values, screenshots: artwork.macAppScreenshots(key: key))
    }

    /// What the page says without a connection. An app that moved, or that this profile cannot open, is not promised.
    public static func offlineMessage(name: String, canOpen: Bool, context: AppLocale = L10n.context) -> String {
        guard canOpen else { return L10n.text("The latest information and your local pictures stay visible.", context: context) }
        return L10n.format("The latest information and your local pictures stay visible. You can open %@.", [name], context: context)
    }

    /// "2024-06-14" written out in the player's language; nil for a date in any other form.
    static func day(_ raw: String, locale: Locale) -> String? {
        // A release date has no time zone: read and written in UTC.
        let utc = TimeZone(identifier: "UTC") ?? .current
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = utc
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: raw) else { return nil }
        let out = DateFormatter()
        out.locale = locale
        out.timeZone = utc
        out.dateStyle = .long
        out.timeStyle = .none
        return out.string(from: date)
    }
}
