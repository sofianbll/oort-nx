import Foundation

/// The library narrowed to Steam: what it says of Steam's reading, and what A asks. Decided once from the source's
/// facts, for Spotlight, Collection and the Sort and filter panel; the views draw it.
public struct SteamShelf: Equatable, Sendable {
    /// No Steam game is listed: the title, the lines and the button stand in for the games.
    public let isEmpty: Bool
    public let title: IntegrationWords
    public let lines: [IntegrationWords]
    /// Beside the tabs, where the filter in force shows.
    public let pill: IntegrationWords
    /// What the reading offers: Cancel while it runs, Refresh Steam otherwise.
    public let button: IntegrationWords
    public let request: IntegrationRequest
    /// Every Steam game is hidden: the empty shelf opens the library's settings, which list them.
    public let opensSettings: Bool

    public init(_ status: CatalogSourceStatus, listed: Int, hasHidden: Bool) {
        let state = SteamSourceEntries.state(status, found: listed)
        let scanning = status == .scanning
        isEmpty = listed == 0
        button = .init(scanning ? "Cancel" : "Refresh Steam")
        request = scanning ? .cancelSteamRefresh : .refreshSteam
        pill = isEmpty || status == .ready ? .init("Steam") : state.summary
        opensSettings = status == .ready && isEmpty && hasHidden
        if opensSettings {
            (title, lines) = (.init("No visible games"), [])
        } else if status == .ready {
            // Only a complete reading gives a number, zero included.
            title = .init("%lld Steam games detected", count: listed)
            lines = [.init("Check finished."),
                     .init("Only games installed in their Mac version show here, not Windows versions or games still to install.")]
        } else {
            (title, lines) = (state.summary, scanning ? [] : [state.detail])
        }
    }
}
