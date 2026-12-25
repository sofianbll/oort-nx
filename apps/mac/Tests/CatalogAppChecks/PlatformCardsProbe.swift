import AppKit
import SwiftUI
@testable import OortLibrary
import NxnativeAdapter
@testable import OortMac

@main
@MainActor struct PlatformCardsProbe {
    static var locale = AppLocale(language: .french, region: "FR")

    static func main() throws {
        assertFixtureHome()
        suppressProbeNotifications()
        NSApplication.shared.setActivationPolicy(.prohibited)
        // SwiftUI builds the tree VoiceOver reads only when an assistive client asks: `topBar` is that client.
        (NSApp as NSObject).perform(NSSelectorFromString("accessibilitySetValue:forAttribute:"), with: true, with: "AXEnhancedUserInterface")
        SpotlightView.platformSettleClock = Screen.clock
        AppData.preferences.register(defaults: [AppViewModel.StorageKeys.setupCompleted: true])
        L10n.setContext(locale)
        SeleneFonts.register()
        let root = AppData.profile.home
        let output = root.appendingPathComponent("captures", isDirectory: true)
        let frames = output.appendingPathComponent("frames", isDirectory: true)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let wallpaper = root.appendingPathComponent("Clair.png")
        try picture(.init(width: 1440, height: 810), [.white, .cyan, .yellow]).write(to: wallpaper)
        let samples = try games(in: root)
        func id(_ name: String) -> UUID? { samples.first { $0.name == name }?.id }
        precondition(L10n.count("%lld games", 1, context: locale) == "1 jeu")
        precondition(L10n.count("%lld games", 3, context: locale) == "3 jeux")

        // The same 18 games in both languages: the ribbon open on All, then its last card chosen.
        for (code, language) in [("fr", locale), ("en", AppLocale(language: .english, region: "US"))] {
            locale = language
            L10n.setContext(language)
            let shelf = try switchGames((1...16).map { String(format: "Orbite %02d", $0) }, in: root) + samples.filter(isMac)
            let fixture = try Screen(shelf, root: root, wallpaper: wallpaper, name: "cartes-\(code)", size: .init(width: 1440, height: 810))
            fixture.press(.confirm)
            fixture.advance(0.6)
            try fixture.save("cartes-\(code)-1-tout", to: output)
            for _ in 0..<3 { fixture.press(.navigateDown) }
            fixture.press(.confirm)
            fixture.advance(0.6)
            try fixture.save("cartes-\(code)-2-mac", to: output)
        }
        locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)

        for (name, size, reduced) in [
            ("grand", CGSize(width: 1440, height: 810), false),
            ("étroit", CGSize(width: 780, height: 650), true)
        ] {
            let fixture = try Screen(samples, root: root, wallpaper: wallpaper, name: name, size: size, reduced: reduced)
            precondition(fixture.profiles.active != nil && fixture.app.visibleCatalogGames.count == 5)
            fixture.press(.jumpToEnd)
            precondition(fixture.app.spotlight.selectedGameID != nil,
                         "Closed input: alert \(String(describing: fixture.app.alertMessage)), notice \(String(describing: fixture.app.settingsNotice?.title)), locked \(fixture.app.profileOwnsInput)")
            fixture.press(.jumpToStart)
            try fixture.save("\(name)-fermé", to: output)
            fixture.press(.confirm)
            precondition(fixture.app.spotlight.selectedKey == SpotlightItem.platform.key)
            fixture.press(.navigateRight)   // Only Up/Down, A and B affect the open card.
            precondition(fixture.app.spotlight.selectedKey == SpotlightItem.platform.key)
            fixture.press(.navigateDown)    // Switch
            fixture.advance(0.24)           // Still images show the landed rail.
            try fixture.save("\(name)-ouvert-switch", to: output)
            fixture.press(.navigateDown)    // Mac, the last card: Steam has none
            fixture.advance(0.24)
            try fixture.save("\(name)-ouvert-mac", to: output)
            precondition(fixture.profiles.active?.spotlightPlatform == nil)
            fixture.press(.cancel)          // B leaves the choice as it was.
            precondition(fixture.profiles.active?.spotlightPlatform == nil)
            fixture.press(.confirm)
            for _ in 0..<2 { fixture.press(.navigateDown) }
            fixture.advance(0.24)
            fixture.press(.confirm)
            precondition(fixture.profiles.active?.spotlightPlatform == .macShortcut,
                         "Closing should save Mac; saved: \(String(describing: fixture.profiles.active?.spotlightPlatform)), failure: \(fixture.profiles.failed)")
            precondition(fixture.app.spotlight.selectedKey == SpotlightItem.platform.key)
            try fixture.save("\(name)-fermé-mac", to: output)
            fixture.press(.jumpToEnd)
            precondition(fixture.app.spotlight.selectedGameID == id("Signal Boréal"), "Mac holds the Steam game with a Mac app")
            try fixture.save("\(name)-fiche-mac", to: output)
            fixture.press(.jumpToStart)
            for _ in 0..<3 { fixture.press(.tabNext, settle: 0.06) }   // Favorites
            precondition(fixture.app.librarySelection.query.filter == .favorites)
            try fixture.save("\(name)-filtre-vide", to: output)
            fixture.press(.jumpToEnd)
            precondition(fixture.app.spotlight.selectedKey == SpotlightItem.card(.addGame).key)
            fixture.press(.jumpToStart)
            fixture.press(.confirm)
            fixture.press(.navigateUp, settle: 0)
            fixture.press(.confirm)     // Close before the debounce; Switch is committed immediately.
            precondition(fixture.profiles.active?.spotlightPlatform == .nxnative)
            precondition(fixture.app.spotlight.selectedKey == SpotlightItem.platform.key)

            fixture.app.applyCatalog(fixture.document(samples.filter { $0.integration != .nxnative }))
            fixture.advance()
            for _ in 0..<3 { fixture.press(.tabPrevious, settle: 0.06) }
            fixture.press(.jumpToEnd)
            precondition(fixture.app.spotlight.selectedGameID != nil)
            precondition(fixture.profiles.active?.spotlightPlatform == .nxnative, "The fallback does not overwrite the preference")
        }

        var gaps: [String] = []
        for (code, language) in [("fr", locale), ("en", AppLocale(language: .english, region: "US")), ("de", AppLocale(language: .german, region: "DE"))] {
            locale = language
            L10n.setContext(language)
            gaps += try steamBar(code, samples, root: root, wallpaper: wallpaper, output: output)
        }
        locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)
        // Another player takes over while Spotlight is away: the filter was the previous one's.
        let players = try Screen(samples, root: root, wallpaper: wallpaper, name: "autre-joueur", size: .init(width: 1440, height: 810))
        let second = LocalProfile(name: "Deuxième", look: players.profiles.active!.look), first = players.profiles.active!.id
        precondition(players.profiles.update(second) && players.profiles.choose(second.id))
        precondition(players.profiles.rememberSpotlightPlatform(.nxnative, for: players.app.playProfile) && players.profiles.choose(first))
        players.choose(.steam)
        precondition(players.shown == .steam)
        players.leave()
        precondition(players.profiles.choose(second.id))
        players.reopen()
        players.press(.jumpToEnd)
        if players.shown != nil || players.app.spotlight.selectedGameID != id("Éclipse") {
            gaps.append("the previous player's Steam filter hides the next player's platform")
        }
        precondition(players.savedPlatform() == .nxnative)
        precondition(gaps.isEmpty, "\(gaps.count) gaps: " + gaps.joined(separator: "; "))

        for (code, language) in [("fr", locale), ("en", AppLocale(language: .english, region: "US"))] {
            locale = language
            L10n.setContext(language)
            try steamReached(code, samples, root: root, wallpaper: wallpaper, output: output)
            try steamFilter(code, samples, root: root, wallpaper: wallpaper, output: output)
        }
        // The longest words in the smallest window, at two zooms.
        locale = AppLocale(language: .german, region: "DE")
        L10n.setContext(locale)
        for collection in [false, true] {
            for zoom in [1, 1.25] {
                let name = "steam-de-étroit-\(collection ? "collection" : "spotlight")-\(Int(zoom * 100))"
                let narrow = try Screen(samples.filter { $0.integration != .steam }, root: root, wallpaper: wallpaper, name: name,
                                        size: .init(width: 780, height: 650), collection: collection, zoom: zoom)
                narrow.choose(.steam)
                narrow.press(.confirm)
                narrow.answer(.games(0))
                precondition(narrow.sources.status == .ready)
                try narrow.save(name, to: output)
            }
        }
        locale = AppLocale(language: .french, region: "FR")
        L10n.setContext(locale)

        // A profile saved on Steam by 0.6.4 opens on All with the filter; its value stays on disk until the player chooses.
        let earlier = try Screen(samples, root: root, wallpaper: wallpaper, name: "ancien-choix", size: .init(width: 780, height: 650),
                                 saved: .steam)
        earlier.press(.jumpToEnd)
        precondition(earlier.app.spotlight.selectedGameID == id("Station Boréale"), "A saved Steam choice must open on All")
        precondition(earlier.shown == .steam, "with Steam's games alone")
        try earlier.save("ancien-choix-steam", to: output)
        earlier.press(.jumpToStart)
        earlier.press(.confirm)
        earlier.press(.cancel)
        precondition(earlier.shown == .steam && earlier.savedPlatform() == .steam, "B must not rewrite the saved choice")
        earlier.choose(.played(.any))
        precondition(earlier.shown == nil && earlier.savedPlatform() == nil, "Leaving Steam must not come back at the next launch")
        for steam in [true, false] {
            let confirmed = try Screen(samples, root: root, wallpaper: wallpaper, name: "tout-confirmé-\(steam)", size: .init(width: 780, height: 650),
                                       saved: .steam, steam: steam)
            precondition(confirmed.savedPlatform() == .steam)
            confirmed.press(.confirm)
            confirmed.press(.confirm)
            precondition(confirmed.savedPlatform() == nil, "Confirming All replaces a Steam view saved by 0.6.4")
        }
        // Steam off: All without the filter, and the saved view waits for Steam.
        let without = try Screen(samples, root: root, wallpaper: wallpaper, name: "steam-éteint", size: .init(width: 780, height: 650),
                                 saved: .steam, steam: false)
        precondition(without.shown == nil && !without.app.showsSteamFilter)
        without.choose(.played(.notPlayed))
        without.choose(.played(.any))
        precondition(without.savedPlatform() == .steam, "Steam off must not erase the saved view")
        // Integrations › Steam › Open Steam games.
        let opened = try Screen(samples, root: root, wallpaper: wallpaper, name: "ouvrir-steam", size: .init(width: 780, height: 650),
                                saved: .nxnative, opens: .steam)
        opened.press(.jumpToEnd)
        precondition(opened.shown == .steam && opened.app.spotlight.selectedGameID == id("Station Boréale"), "Open Steam games shows them alone")
        // The ribbon previews a platform without the filter, B gives it back, and a chosen platform replaces it.
        opened.press(.jumpToStart)
        opened.press(.confirm)
        opened.press(.navigateDown)
        opened.press(.cancel)
        precondition(opened.shown == .steam, "B keeps the filter")
        opened.press(.confirm)
        opened.press(.navigateDown)
        opened.press(.confirm)
        precondition(opened.shown == nil && opened.savedPlatform() == .nxnative)
        // A search result outside Steam leaves the filter.
        opened.choose(.steam)
        opened.router.requestSpotlightSelect(id("Aurore")!)
        opened.advance()
        precondition(opened.shown == nil && opened.app.spotlight.selectedGameID == id("Aurore"))

        // A search result stays in Mac when it belongs there, and leaves for All when it has no card.
        let search = try Screen(samples, root: root, wallpaper: wallpaper, name: "recherche", size: .init(width: 780, height: 650),
                                saved: .macShortcut)
        for (name, last) in [("Signal Boréal", "Signal Boréal"), ("Station Boréale", "Station Boréale")] {
            search.router.requestSpotlightSelect(id(name)!)
            search.advance()
            precondition(search.app.spotlight.selectedGameID == id(name), "\(name) must be reachable from Mac")
            search.press(.jumpToEnd)
            precondition(search.app.spotlight.selectedGameID == id(last), "\(name) opened in the wrong scope")
        }
        precondition(search.savedPlatform() == .macShortcut)

        for (name, games) in [("sans-jeu", []), ("une-plateforme", samples.filter { $0.integration == .nxnative })] {
            let fixture = try Screen(games, root: root, wallpaper: wallpaper, name: name, size: .init(width: 780, height: 650))
            fixture.press(.confirm)
            fixture.press(.navigateDown)
            try fixture.save(name, to: output)
            fixture.press(.confirm)
            precondition(fixture.profiles.active?.spotlightPlatform == (games.isEmpty ? nil : .nxnative))
        }

        let video = try Screen(samples, root: root, wallpaper: wallpaper, name: "motion", size: .init(width: 960, height: 540))
        video.press(.confirm)
        var bitmaps: [NSBitmapImageRep] = []
        for index in 0..<43 {
            if index == 5 || index == 7 { video.press(.navigateDown, settle: 0) }
            if index == 25 { video.press(.navigateUp, settle: 0) }
            if index == 37 { video.press(.confirm, settle: 0) }
            video.advance(1.0 / 24)
            bitmaps.append(try video.bitmap())
        }
        for (index, bitmap) in bitmaps.enumerated() {
            try png(bitmap).write(to: frames.appendingPathComponent(String(format: "%02d.png", index)))
        }
        // The right edge holds a game of All. It changes only once the choice settles.
        func endOfRail(_ frame: Int) -> NSColor? {
            bitmaps[frame].colorAt(x: 550, y: 100)?.usingColorSpace(.sRGB)
        }
        precondition(endOfRail(4) != nil && endOfRail(4) == endOfRail(6),
                     "An intermediate cursor must not replace the covers")
        precondition(endOfRail(4) != endOfRail(24), "The settled choice must replace the covers")
        precondition(ButtonPrompts.keyboardKey(.vertical) == .text("↑ ↓"))
        print("Spotlight: mixed/empty/single source, modal input, separate filters, debounce then immediate close, removal fallback, saved Steam choice, search scope, Steam filter; French PNGs and video frames.")
    }

    /// The top bar with the avatar and the clock: Steam's state stays between the tabs and them, whatever it says.
    static func steamBar(_ code: String, _ samples: [CatalogGame], root: URL, wallpaper: URL, output: URL) throws -> [String] {
        var gaps: [String] = []
        for size in [CGSize(width: 1100, height: 700), CGSize(width: 1440, height: 810), CGSize(width: 1512, height: 982)] {
            for zoom in [1, 1.25] {
                let name = "barre-\(code)-\(Int(size.width))x\(Int(size.height))-\(Int(zoom * 100))"
                let screen = try Screen(samples, root: root, wallpaper: wallpaper, name: name, size: size, reduced: true, zoom: zoom, player: true)
                func check(_ status: CatalogSourceStatus) {
                    precondition(screen.sources.status == status && screen.app.steamShelf(screen.sources)?.pill.key != "Steam")
                    let (tab, pill, avatar, clock) = screen.topBar()
                    if pill.minX < tab.maxX || pill.maxX > avatar.minX || avatar.maxX > clock.minX || clock.maxX > screen.host.bounds.maxX {
                        gaps.append("\(name) \(status): tab \(tab), pill \(pill), avatar \(avatar), clock \(clock)")
                    }
                    if pill.width < pill.height * 4 { gaps.append("\(name) \(status): no room left for the words, \(pill)") }
                }
                screen.choose(.steam)
                check(.idle)
                screen.sources.refresh()
                screen.advance()
                check(.scanning)
                try screen.save(name, to: output)
                screen.sources.cancel()
                screen.answer(.games(0))
                check(.cancelled)
                for (answer, status) in [(Screen.Answer.partial, CatalogSourceStatus.partial), (.failure, .failed)] {
                    screen.sources.refresh()
                    screen.answer(answer)
                    check(status)
                }
            }
        }
        return gaps
    }

    /// The Steam filter in a panel taller than the window, after another screen, and from Integrations on another tab.
    static func steamReached(_ code: String, _ samples: [CatalogGame], root: URL, wallpaper: URL, output: URL) throws {
        var gaps: [String] = []
        func check(_ met: Bool, _ gap: String) { if !met { gaps.append(gap) } }
        let steam = samples.first { $0.name == "Station Boréale" }!.id

        // Reduced motion: an animated scroll does not advance in a window that is never shown.
        let large = try Screen(samples, root: root, wallpaper: wallpaper, name: "steam-125-\(code)",
                               size: .init(width: 1440, height: 810), reduced: true, zoom: 1.25)
        large.press(.rightStickPress)
        check(large.panelScroll?.top == true, "the panel opens on its first rows")
        for _ in 0..<12 { large.press(.navigateDown, settle: 0.02) }
        large.press(.confirm)
        large.press(.navigateDown)
        precondition(large.router.sortMenu == .steamReading)
        check(large.panelScroll?.end == true, "at 125 % the last row in focus is out of the panel")
        try large.save("steam-\(code)-15-panneau-125", to: output)
        large.press(.cancel)
        large.router.sortMenu = .steamReading
        large.advance()
        check(large.panelScroll?.end == true, "the panel opens away from its row in focus")
        for _ in 0..<12 { large.press(.navigateUp, settle: 0.02) }
        large.advance()
        check(large.panelScroll?.top == true, "the first row in focus is out of the panel")

        // The profile keeps Switch: the filter in force wins on the way back, and nothing is written.
        let back = try Screen(samples, root: root, wallpaper: wallpaper, name: "steam-retour-\(code)",
                              size: .init(width: 1440, height: 810), saved: .nxnative)
        back.choose(.steam)
        back.reopen()
        back.press(.jumpToEnd)
        check(back.shown == .steam && back.app.spotlight.selectedGameID == steam, "another screen loses the Steam filter")
        check(back.savedPlatform() == .nxnative, "the return rewrites the profile's platform")
        back.advance(1)   // The page lands before the still image.
        try back.save("steam-\(code)-16-retour", to: output)

        // Already on Steam but on Favorites: the panel and Integrations both go back to All. No saved platform here.
        let tab = try Screen(samples, root: root, wallpaper: wallpaper, name: "steam-favoris-\(code)", size: .init(width: 780, height: 650))
        tab.choose(.steam)
        tab.app.librarySelection.query.filter = .favorites
        tab.advance()
        tab.choose(.steam)
        check(tab.app.librarySelection.query.filter == .all, "choosing Steam again stays on Favorites")
        tab.app.librarySelection.query.filter = .favorites
        tab.router.openIntegrations()
        tab.router.browseIntegrationLibrary(.steam)
        tab.reopen()
        check(tab.app.librarySelection.query.filter == .all, "Open Steam games stays on Favorites")
        tab.press(.jumpToEnd)
        check(tab.shown == .steam && tab.app.spotlight.selectedGameID == steam, "Open Steam games shows none")
        precondition(gaps.isEmpty, "\(code): " + gaps.joined(separator: "; "))
    }

    /// Sort and filter › Steam, from its row in the panel to each state of the reading, in Spotlight then Collection.
    static func steamFilter(_ code: String, _ samples: [CatalogGame], root: URL, wallpaper: URL, output: URL) throws {
        let size = CGSize(width: 1440, height: 810)
        let others = try switchGames((1...16).map { String(format: "Orbite %02d", $0) }, in: root)
            + samples.filter { $0.integration == .macShortcut }
        let signal = samples.first { $0.name == "Signal Boréal" }!
        var hidden = signal
        hidden.setHidden(true)
        let screen = try Screen(others, root: root, wallpaper: wallpaper, name: "steam-\(code)", size: size)
        func save(_ name: String) throws { try screen.save("steam-\(code)-\(name)", to: output) }
        func shelf() -> SteamShelf { screen.app.steamShelf(screen.sources)! }

        // Steam is there without a game; the arrows reach it, one choice is checked.
        screen.press(.rightStickPress)
        for _ in 0..<12 { screen.press(.navigateDown, settle: 0.02) }
        precondition(screen.router.sortMenu == .steam, "Steam is the last row")
        screen.advance()
        try save("1-panneau")
        screen.press(.confirm)
        precondition(screen.shown == .steam && screen.router.sortMenu == .steam, "the panel stays open on the choice")
        screen.press(.navigateDown)
        precondition(screen.router.sortMenu == .steamReading)
        try save("2-panneau-choisi")
        screen.press(.confirm)
        precondition(screen.sources.status == .scanning && screen.router.sortMenu == .steamReading, "the row becomes Cancel under the focus")
        try save("3-panneau-lecture")
        screen.press(.cancel)
        precondition(screen.app.spotlight.focus == .steamReading, "the focus waits on the button beside the row")
        try save("4-lecture")

        // Cancel, then the late answer: nothing changes.
        screen.press(.confirm)
        precondition(screen.sources.status == .cancelled)
        screen.answer(.games(3))
        precondition(screen.sources.status == .cancelled && screen.sources.observedGameCount == 0 && screen.commits == 0,
                     "a late result must be ignored")
        precondition(screen.app.spotlight.focus == .steamReading)
        try save("5-annule")
        let answers: [(Screen.Answer, CatalogSourceStatus, String)] = [
            (.games(0), .ready, "6-zero"), (.partial, .partial, "7-partiel"), (.failure, .failed, "8-echec")]
        for (answer, status, name) in answers {
            screen.press(.confirm)
            precondition(screen.sources.status == .scanning && shelf().title.count == nil)
            screen.answer(answer)
            precondition(screen.sources.status == status, "\(screen.sources.status) after \(name)")
            precondition((shelf().title.count == 0) == (status == .ready), "only a complete reading says zero")
            precondition(screen.app.spotlight.focus == .steamReading, "a state must not take the focus")
            try save(name)
        }
        // Left goes back to the card, Right and Down return to the button.
        screen.press(.navigateLeft)
        precondition(screen.app.spotlight.focus == .row && screen.app.spotlight.selectedKey == SpotlightItem.platform.key)
        screen.press(.navigateRight)
        precondition(screen.app.spotlight.focus == .steamReading)
        screen.press(.navigateUp)
        screen.press(.navigateDown)
        precondition(screen.app.spotlight.focus == .steamReading)

        // The game found replaces the button; the focus stays on the card beside it.
        screen.press(.confirm)
        screen.afterScan = others + [signal]
        screen.answer(.games(1))
        precondition(screen.app.spotlight.focus == .row && screen.app.spotlight.selectedKey == SpotlightItem.platform.key)
        screen.press(.jumpToEnd)
        precondition(screen.app.spotlight.selectedGameID == signal.id, "Steam's row holds its games alone")
        screen.advance(1)   // The page lands before the still image.
        try save("9-resultat")
        screen.press(.rightStickPress)
        screen.router.sortMenu = .steamReading
        screen.advance()
        try save("9-resultat-panneau")
        screen.press(.cancel)
        precondition(screen.app.spotlight.selectedGameID == signal.id, "closing the panel keeps the game")
        screen.sources.refresh()
        screen.advance()
        precondition(screen.app.spotlight.selectedGameID == signal.id && shelf().pill.key != "Steam")
        try save("10-resultat-lecture")
        screen.answer(.partial)
        precondition(screen.app.spotlight.selectedGameID == signal.id)
        try save("11-resultat-partiel")

        // Hidden: neither a number nor a title, and the way to the library's settings.
        screen.sources.refresh()
        screen.afterScan = others + [hidden]
        screen.answer(.games(1))
        precondition(shelf().opensSettings && shelf().title.count == nil)
        screen.press(.jumpToStart)
        screen.press(.navigateRight)
        try save("12-masque")
        screen.press(.confirm)
        precondition(screen.router.route == .settings(.sources), "Open settings leads to the hidden Steam games")

        // Collection shares the filter, its states and its button.
        let collection = try Screen(others, root: root, wallpaper: wallpaper, name: "steam-collection-\(code)", size: size, collection: true)
        collection.press(.rightStickPress)
        for _ in 0..<12 { collection.press(.navigateDown, settle: 0.02) }
        precondition(collection.router.sortMenu == .steam)
        collection.press(.confirm)
        collection.press(.cancel)
        precondition(collection.shown == .steam)
        collection.press(.confirm)
        precondition(collection.sources.status == .scanning)
        collection.answer(.games(0))
        precondition(collection.sources.status == .ready)
        try collection.save("steam-\(code)-13-collection-zero", to: output)
        collection.afterScan = others + [signal]
        collection.press(.confirm)
        collection.answer(.games(1))
        precondition(collection.app.librarySelection.selectedGameID == signal.id)
        try collection.save("steam-\(code)-14-collection-resultat", to: output)

        // The source off: its filter, its game and its row leave at once.
        collection.app.applyCatalog(Screen.document(others + [signal], root: root, steam: false))
        collection.advance()
        precondition(collection.shown == nil && !collection.app.visibleCatalogGames.contains { $0.integration == .steam })
        collection.press(.rightStickPress)
        for _ in 0..<12 { collection.press(.navigateDown, settle: 0.02) }
        precondition(collection.router.sortMenu == .played(.played), "Steam off is not offered")
    }

    @MainActor final class Screen {
        /// What the next reading of Steam finds; it waits for `answer`.
        enum Answer: Sendable { case games(Int), partial, failure }

        let sources: CatalogSourcesModel
        private let desk = ScanDesk()
        private let collection: Bool
        /// The library once a reading is committed; nil leaves it as it is.
        var afterScan: [CatalogGame]?
        private(set) var commits = 0
        var shown: CatalogIntegration? { app.librarySelection.query.source }

        let app: AppViewModel
        let router: AppRouter
        let profiles: LocalProfileStore
        private let settings: AppSettingsStore
        let size: CGSize
        let host: NSHostingView<AnyView>
        let window: NSWindow
        private let root: URL
        private let view: () -> AnyView
        private static var played: NSHostingView<AnyView>?
        /// The app's models live as long as the process, as in the app: their tasks can outlast a screen.
        private static var apps: [AppViewModel] = []

        init(_ games: [CatalogGame], root: URL, wallpaper: URL, name: String, size: CGSize, reduced: Bool = false,
             saved: CatalogIntegration? = nil, steam: Bool = true, opens: CatalogIntegration? = nil,
             collection: Bool = false, zoom: Double = 1, player: Bool = false) throws {
            // Every mounted screen hears the presses: only the newest is played.
            Self.played?.rootView = AnyView(EmptyView())
            self.collection = collection
            self.root = root.appendingPathComponent(name, isDirectory: true)
            self.size = size
            settings = AppSettingsStore(fileURL: self.root.appendingPathComponent("settings.json"))
            settings.settings.interfaceSounds = false
            settings.settings.showClock = player
            settings.settings.gameInboxEnabled = false
            settings.settings.refreshLibraryAtLaunch = false
            settings.settings.checkEngineAtLaunch = false
            settings.settings.visibleSpotlightCards = [.addGame]
            settings.settings.librarySort = .name
            SoundEffectService.shared.bind(to: settings)
            profiles = LocalProfileStore(directory: self.root, settings: settings.settings, name: "Pilote")
            app = AppViewModel(settingsStore: settings, catalog: Self.document(games, root: root, steam: steam),
                               repository: .init(store: .init(directory: self.root)), localProfiles: profiles)
            // The source reads its own fixture: its commits only bring the games the scenario gives.
            let steamRoot = self.root.appendingPathComponent("Steam", isDirectory: true)
            let repository = CatalogRepository(store: .init(directory: self.root.appendingPathComponent("source", isDirectory: true)))
            let configuration = try repository.configureSource(.steam, enabled: steam, root: steamRoot).source(.steam)!
            let landed = Landing()
            sources = CatalogSourcesModel(repository: repository, initialConfiguration: configuration,
                                          scanner: { [desk] root, _ in try desk.scan(root) }) { _ in landed.commit?() }
            if let saved { precondition(profiles.rememberSpotlightPlatform(saved, for: app.playProfile)) }
            app.homeSeen = true
            app.showSetupCheck = false
            app.spotlight.select(.platform)
            router = AppRouter(settings: settings)
            router.setInitialRoute(collection ? .collection : .library)
            app.router = router
            if let opens {
                router.openIntegrations()
                router.browseIntegrationLibrary(opens)
            }
            view = { [app, router, settings, sources, profiles] in
                let screen = collection
                    ? AnyView(CollectionView(viewModel: app, router: router, settings: settings, playSessions: PlaySessionStore(),
                                             artwork: ArtworkStore()))
                    : AnyView(SpotlightView(viewModel: app, router: router, settings: settings, playSessions: PlaySessionStore(),
                                            runningGames: RunningGameMonitor(), artwork: ArtworkStore(), storeHost: ModStoreHost()))
                return AnyView(screen
                    .environment(sources)
                    .environment(\.nxAppLocale, locale)
                    .environment(\.profilePortrait, player ? profiles.active : nil)
                    .environment(\.seleneBackdropStyle, .init(palette: ThemeStore.shared.palette, wallpaperURL: wallpaper,
                                                              animated: false, brightness: .bright))
                    .environment(\.seleneReduceMotion, reduced)
                    .environment(\.seleneShowButtonHints, true)
                    .environment(\.seleneButtonNames, name == "grand" || name == "motion" ? .nintendo : .automatic)
                    .environment(\.colorScheme, .dark)
                    .seleneCanvasRoot(zoom: CGFloat(Double(ProcessInfo.processInfo.environment["OORT_ZOOM"] ?? "") ?? zoom))
                    .frame(width: size.width, height: size.height)
                    .id(UUID()))
            }
            host = NSHostingView(rootView: view())
            Self.played = host
            Self.apps.append(app)
            host.frame.size = size
            window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.layoutIfNeeded()
            landed.commit = { [weak self] in
                guard let self else { return }
                commits += 1
                if let afterScan { app.applyCatalog(document(afterScan)) }
            }
            advance()
        }

        /// Opens Sort and filter, chooses a row and closes the panel.
        func choose(_ item: LibraryMenuItem) {
            press(.rightStickPress)
            router.sortMenu = item
            press(.confirm)
            press(.cancel)
        }

        /// The screen comes back after another one: a new view on the same app, as the shell does.
        func reopen() {
            host.rootView = view()
            advance(0.8)
        }

        /// Another screen takes the place of this one.
        func leave() {
            host.rootView = AnyView(EmptyView())
            advance()
        }

        /// Where the top bar puts its last tab, Sort and filter, the avatar and the clock, as VoiceOver finds them.
        func topBar() -> (tab: CGRect, pill: CGRect, avatar: CGRect, clock: CGRect) {
            // SwiftUI's nodes answer the accessibility selectors without the Swift protocol.
            func read(_ node: NSObject, _ key: String) -> Any? {
                node.responds(to: NSSelectorFromString(key)) ? node.value(forKey: key) : nil
            }
            func nodes(_ node: NSObject) -> [NSObject] {
                [node] + ((read(node, "accessibilityChildren") as? [NSObject]) ?? []).flatMap(nodes)
            }
            let all = nodes(host).map { node in
                (words: ["accessibilityLabel", "accessibilityValue"].compactMap { read(node, $0) as? String },
                 frame: (read(node, "accessibilityFrame") as? NSValue)?.rectValue ?? .zero)
            }
            func only(_ what: String, _ matches: (String) -> Bool, beside other: CGRect? = nil) -> CGRect {
                let found = Set(all.filter { node in
                    node.words.contains(where: matches) && !node.frame.isEmpty && (other.map { node.frame.minY < $0.midY && node.frame.maxY > $0.midY } ?? true)
                }.map { [$0.frame.minX, $0.frame.minY, $0.frame.width, $0.frame.height] })
                precondition(found.count == 1, "\(what): \(found) in \(all)")
                let one = found.first!
                return CGRect(x: one[0], y: one[1], width: one[2], height: one[3])
            }
            let avatar = only("avatar", { $0 == profiles.active?.name })
            return (only("tab", { $0 == L10n.text(LibraryFilter.favorites.rawValue) }, beside: avatar),
                    only("pill", { $0 == L10n.text("Sort and filter") }, beside: avatar), avatar,
                    only("clock", { $0.range(of: #"^\d{1,2}:\d{2}"#, options: .regularExpression) != nil }, beside: avatar))
        }

        /// Whether the panel at the right edge stands at the top or at the end of its rows; nil when it has no scroll view.
        var panelScroll: (top: Bool, end: Bool)? {
            func scrolls(in view: NSView) -> [NSScrollView] {
                (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrolls)
            }
            let panel = scrolls(in: host).first { $0.convert($0.bounds, to: host).minX > size.width / 2 }
            guard let panel, let rows = panel.documentView else { return nil }
            let shown = panel.documentVisibleRect
            precondition(rows.isFlipped)
            return (shown.minY < rows.bounds.minY + 2, shown.maxY > rows.bounds.maxY - 2)
        }

        /// Ends the reading that waits and lets its result land.
        func answer(_ answer: Answer) {
            desk.answer(answer)
            advance(0.5)
            precondition(ScanDesk.unanswered == 0, "\(ScanDesk.unanswered) readings wait on a screen that is no longer played")
        }

        static func document(_ games: [CatalogGame], root: URL, steam: Bool = true) -> CatalogDocument {
            .init(sources: [.init(integration: .nxnative, isEnabled: true),
                            .init(integration: .steam, isEnabled: steam, rootURL: root),
                            .init(integration: .macShortcut, isEnabled: true)], games: games)
        }

        func document(_ games: [CatalogGame]) -> CatalogDocument { Self.document(games, root: root) }

        /// What a new launch would read.
        func savedPlatform() -> CatalogIntegration? {
            LocalProfileStore(directory: root, settings: settings.settings, name: "Pilote").active?.spotlightPlatform
        }

        func press(_ action: GamepadAction, settle: TimeInterval = 0.38) {
            NotificationCenter.default.post(name: collection ? .nxCollectionGamepadAction : .nxSpotlightGamepadAction, object: action)
            if settle > 0 { advance(settle) }
        }

        /// The preview's settle delay counts this time exactly, never the time a capture takes on a busy Mac.
        static let clock = ProbeClock()

        func advance(_ seconds: TimeInterval = 0.38) {
            let end = Date().addingTimeInterval(seconds)
            var counted: TimeInterval = 0
            repeat {
                _ = host.fittingSize
                host.layoutSubtreeIfNeeded()
                let start = Date()
                RunLoop.main.run(until: min(end, .now.addingTimeInterval(0.01)))
                let step = min(Date().timeIntervalSince(start), seconds - counted)
                counted += step
                Self.clock.advance(by: .seconds(step))
            } while Date() < end
            Self.clock.advance(by: .seconds(seconds - counted))
        }

        func bitmap() throws -> NSBitmapImageRep {
            precondition(!window.isVisible)
            guard let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: image)
            return image
        }

        func save(_ name: String, to folder: URL) throws {
            try png(bitmap()).write(to: folder.appendingPathComponent("\(name).png"))
        }
    }

    static func games(in root: URL) throws -> [CatalogGame] {
        let id = UUID()
        let macFile = root.appendingPathComponent("Atlas.app")
        let mac = try JSONDecoder().decode(MacShortcutRecord.self, from: JSONSerialization.data(withJSONObject: [
            "id": id.uuidString, "name": "Atlas", "bundleIdentifier": "local.synthetic.atlas",
            "url": macFile.absoluteString, "isFavorite": false, "isHidden": false
        ]))
        let macKey = "mac-\(id.uuidString.lowercased())"
        try ArtworkPicks.shared.save(picture(tile, [.orange, .black], symbol: "sun.max"), titleID: macKey, slot: .cover)
        // One Steam game never seen installed, one whose Mac app is recorded and whose disk is unplugged.
        let library = root.appendingPathComponent("Disque externe")
        let content = library.appendingPathComponent("steamapps/common/Signal")
        let app = content.appendingPathComponent("Signal.app")
        let application = try JSONDecoder().decode(CatalogNativeApplication.self, from: Data("""
            {"url": "\(app.absoluteString)", "executableURL": "\(app.appendingPathComponent("Contents/MacOS/Signal").absoluteString)",
             "bundleIdentifier": "local.synthetic.signal", "name": "Signal", "architectures": ["arm64"], "isDeclaredGame": true}
            """.utf8))
        return try switchGames(["Aurore", "Éclipse", "Secret"], in: root) + [
            steam(4_200_001, "Station Boréale", symbol: "sparkles"),
            steam(4_200_002, "Signal Boréal", symbol: "antenna.radiowaves.left.and.right", installations: [
                .init(libraryURL: library, contentURL: content, applications: [application], availability: .sourceUnavailable)
            ]),
            CatalogGame(record: mac, personalizationKey: macKey)
        ]
    }

    static let tile = CGSize(width: 256, height: 256)

    static func isMac(_ game: CatalogGame) -> Bool {
        game.integration == .macShortcut || game.steamGame?.installations.isEmpty == false
    }

    /// The first is a favourite; one named “Secret” is hidden.
    static func switchGames(_ names: [String], in root: URL) throws -> [CatalogGame] {
        try names.enumerated().map { index, name in
            var game = PortedGame(name: name, url: root.appendingPathComponent("\(name).app"), platform: .macApp,
                                  sizeBytes: 0, modificationDate: .now, titleId: String(format: "010000000000%04d", index))
            game.isFavorite = index == 0
            game.isHidden = name == "Secret"
            try ArtworkPicks.shared.save(picture(tile, [index == 0 ? .purple : .blue, .black], symbol: "moon.stars"),
                                        titleID: game.titleId!, slot: .icon)
            return CatalogGame(nxnative: game)
        }
    }

    static func steam(_ appID: UInt32, _ name: String, symbol: String,
                      installations: [SteamCatalogInstallation] = []) throws -> CatalogGame {
        var steam = SteamCatalogGame(appID: appID, name: name)
        steam.hasBeenRecognized = true
        steam.installations = installations
        let game = CatalogGame(steam: steam)
        try SteamPersonalizations.shared.artwork.save(fields: [:],
            images: [.icon: picture(tile, [.blue, .black], symbol: symbol)], automatic: [], titleID: game.personalizationReference.key)
        return game
    }

    static func picture(_ size: CGSize, _ colors: [Color], symbol: String? = nil) throws -> Data {
        let renderer = ImageRenderer(content: LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { if let symbol { Image(systemName: symbol).resizable().scaledToFit().padding(60).foregroundStyle(.white) } }
            .frame(width: size.width, height: size.height))
        guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
        return try png(NSBitmapImageRep(cgImage: image))
    }

    static func png(_ image: NSBitmapImageRep) throws -> Data {
        guard let data = image.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

@MainActor final class Landing { var commit: (() -> Void)? }

/// Steam's reader as the probe drives it: each reading waits off the main thread for one answer.
final class ScanDesk: @unchecked Sendable { // allowed: the lock guards its only mutable value
    // allowed: the source's scanner is synchronous, off the main thread
    private let lock = NSLock(), waiting = DispatchSemaphore(value: 0)
    private var next: PlatformCardsProbe.Screen.Answer?

    func answer(_ answer: PlatformCardsProbe.Screen.Answer) {
        lock.withLock { next = answer }
        waiting.signal()
    }

    private static let count = NSLock()
    nonisolated(unsafe) private static var open = 0   // allowed: read and written under `count`
    /// Readings that still wait, on every screen: each one holds a thread the next readings need.
    static var unanswered: Int { count.withLock { open } }

    func scan(_ root: URL) throws -> SteamLibrarySnapshot {
        Self.count.withLock { Self.open += 1 }
        waiting.wait()
        Self.count.withLock { Self.open -= 1 }
        switch lock.withLock({ next }) {
        case .games(let count): return snapshot(root, count)
        case .partial: return snapshot(root, 0, partial: true)
        case .failure, nil: throw CocoaError(.fileReadUnknown)
        }
    }

    private func snapshot(_ root: URL, _ count: Int, partial: Bool = false) -> SteamLibrarySnapshot {
        let games = (0..<count).map { index in
            let content = root.appendingPathComponent("steamapps/common/Jeu \(index)")
            let app = content.appendingPathComponent("Jeu.app")
            let native = NativeMacApplication(url: app, executableURL: app.appendingPathComponent("Contents/MacOS/Jeu"),
                                              bundleIdentifier: "local.synthetic.jeu\(index)", name: "Jeu \(index)",
                                              architectures: [.arm64], isDeclaredGame: true, fileObservations: [])
            return SteamGameObservation(appID: UInt32(4_300_000 + index), name: "Jeu \(index)", installationURL: content, libraryURL: root,
                                        reportedSizeBytes: 1, buildID: nil, nativeApps: [native], state: .nativeReady)
        }
        return .init(libraries: [.init(root: root, isReadable: true, isComplete: !partial)], games: games,
                     issues: partial ? [.init(url: root, appID: nil, reason: .invalidManifest)] : [])
    }
}

/// Time that passes only inside `Screen.advance`.
final class ProbeClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        let offset: Duration
        func advanced(by duration: Duration) -> Self { .init(offset: offset + duration) }
        func duration(to other: Self) -> Duration { other.offset - offset }
        static func < (a: Self, b: Self) -> Bool { a.offset < b.offset }
    }

    private let lock = NSLock()
    private var current = Instant(offset: .zero)
    private var sleepers: [(deadline: Instant, wake: CheckedContinuation<Void, Never>)] = []
    var now: Instant { lock.withLock { current } }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration? = nil) async throws {
        await withCheckedContinuation { wake in
            let due = lock.withLock {
                if deadline <= current { return true }
                sleepers.append((deadline, wake))
                return false
            }
            if due { wake.resume() }
        }
        try Task.checkCancellation()
    }

    func advance(by duration: Duration) {
        let due = lock.withLock {
            current = current.advanced(by: duration)
            let due = sleepers.filter { $0.deadline <= current }
            sleepers.removeAll { $0.deadline <= current }
            return due
        }
        due.forEach { $0.wake.resume() }
    }
}
