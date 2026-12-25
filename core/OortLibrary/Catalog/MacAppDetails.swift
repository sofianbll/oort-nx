import Foundation

/// What **Choose the information…** may ask about an app of this Mac. The page the player linked is read by its
/// address; any other source is asked by title, and only once the player chooses its row.
public struct MacAppLookup: Equatable, Sendable {
    public let query: CriticRatingQuery
    private let match: GameMatch?

    public init(title: String, match: GameMatch?) {
        query = CriticRatingQuery(name: match?.title ?? title, platform: .mac)
        self.match = match
    }

    public func page(_ source: GameMatchSource) -> URL? { match?.source == source ? match?.page : nil }

    /// `choices`: how many times the player chose the source's row since the screen opened.
    public func asks(_ source: GameMatchSource, choices: Int) -> Bool { page(source) != nil || choices > 0 }
}

/// What Options › Details and artwork says of an app of this Mac: each value the player kept, and where it came from.
public struct MacAppChoices: Equatable, Sendable {
    /// One line per value, those of the page first; nil while the player kept none.
    public let information: String?
    public let icon: String
    public let background: String

    @MainActor public init(key: String, picks: MetadataPicks = .shared, artwork: ArtworkPicks = .shared) {
        // Read so a screen redraws on each change: the table and the files behind them are not observed.
        _ = (picks.revision, artwork.revision)
        let lines = [MetadataField.releaseDate, .genres, .description, .developer, .publisher].compactMap { field -> String? in
            guard let value = picks.value(titleID: key, field: field) else { return nil }
            let source = Self.name(ofSource: picks.source(titleID: key, field: field))
            // A description is read on the page; here its source is enough.
            return L10n.format("%@: %@", [field.title, field == .description ? source : "\(Self.shown(value, field: field)) · \(source)"])
        }
        information = lines.isEmpty ? nil : lines.joined(separator: "\n")
        func picture(_ slot: ArtworkSlot, none: String) -> String {
            guard artwork.url(titleID: key, slot: slot) != nil else { return L10n.text(none) }
            return artwork.source(titleID: key, slot: slot) ?? L10n.text("your file, kept")
        }
        icon = L10n.format("Square tile · %@", [picture(.icon, none: "The Mac app’s own icon")])
        background = L10n.format("Panoramic background · %@", [picture(.background, none: "None")])
    }

    /// "LaunchBox · Apple Mac OS", as a value keeps it, in the player's words. Nil: they wrote it themselves.
    public static func name(ofSource source: String?) -> String {
        guard let source else { return L10n.text("your text, kept") }
        let parts = source.components(separatedBy: " · ")
        guard parts.count == 2 else { return source }
        return L10n.format(MetadataDatabase.windows.contains(parts[1]) ? "%@ (Windows edition)" : "%@ (Mac edition)", [parts[0]])
    }

    /// A value as the page writes it.
    public static func shown(_ value: String, field: MetadataField) -> String {
        switch field {
        case .releaseDate: MacAppPage.day(value, locale: L10n.context.formatLocale) ?? value
        case .genres: GameGenre.list(value.components(separatedBy: ",")).joined(separator: ", ")
        case .description, .developer, .publisher: value
        }
    }
}
