import AppKit
import SwiftUI
import OortLibrary
import NxnativeAdapter
@testable import OortMac

@main
@MainActor struct PlatformCardsProbe {
    static var locale = AppLocale(language: .french, region: "FR")

    static func main() throws {
        assertFixtureHome()
        suppressProbeNotifications()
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

        // A profile saved on Steam by 0.6.4 opens on All, and looking without choosing keeps its value on disk.
        let earlier = try Screen(samples, root: root, wallpaper: wallpaper, name: "ancien-choix", size: .init(width: 780, height: 650),
                                 saved: .steam)
        earlier.press(.jumpToEnd)
        precondition(earlier.app.spotlight.selectedGameID == id("Station Boréale"), "A saved Steam choice must open on All")
        try earlier.save("ancien-choix-steam", to: output)
        earlier.press(.jumpToStart)
        earlier.press(.confirm)
        earlier.press(.confirm)
        precondition(earlier.savedPlatform() == .steam, "An untouched ribbon must not rewrite the saved choice")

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
        print("Spotlight: mixed/empty/single source, modal input, separate filters, debounce then immediate close, removal fallback, saved Steam choice, search scope; French PNGs and video frames.")
    }

    @MainActor final class Screen {
        let app: AppViewModel
        let router: AppRouter
        let profiles: LocalProfileStore
        private let settings: AppSettingsStore
        let size: CGSize
        let host: NSHostingView<AnyView>
        let window: NSWindow
        private let root: URL

        init(_ games: [CatalogGame], root: URL, wallpaper: URL, name: String, size: CGSize, reduced: Bool = false,
             saved: CatalogIntegration? = nil) throws {
            self.root = root.appendingPathComponent(name, isDirectory: true)
            self.size = size
            settings = AppSettingsStore(fileURL: self.root.appendingPathComponent("settings.json"))
            settings.settings.interfaceSounds = false
            settings.settings.showClock = false
            settings.settings.gameInboxEnabled = false
            settings.settings.refreshLibraryAtLaunch = false
            settings.settings.checkEngineAtLaunch = false
            settings.settings.visibleSpotlightCards = [.addGame]
            settings.settings.librarySort = .name
            SoundEffectService.shared.bind(to: settings)
            profiles = LocalProfileStore(directory: self.root, settings: settings.settings, name: "Pilote")
            app = AppViewModel(settingsStore: settings, catalog: Self.document(games, root: root),
                               repository: .init(store: .init(directory: self.root)), localProfiles: profiles)
            if let saved { precondition(profiles.rememberSpotlightPlatform(saved, for: app.playProfile)) }
            app.homeSeen = true
            app.showSetupCheck = false
            app.spotlight.select(.platform)
            router = AppRouter(settings: settings)
            router.setInitialRoute(.library)
            let view = SpotlightView(viewModel: app, router: router, settings: settings, playSessions: PlaySessionStore(),
                                     runningGames: RunningGameMonitor(), artwork: ArtworkStore(), storeHost: ModStoreHost())
                .environment(\.nxAppLocale, locale)
                .environment(\.seleneBackdropStyle, .init(palette: ThemeStore.shared.palette, wallpaperURL: wallpaper,
                                                          animated: false, brightness: .bright))
                .environment(\.seleneReduceMotion, reduced)
                .environment(\.seleneShowButtonHints, true)
                .environment(\.seleneButtonNames, name == "grand" || name == "motion" ? .nintendo : .automatic)
                .environment(\.colorScheme, .dark)
                .seleneCanvasRoot(zoom: CGFloat(Double(ProcessInfo.processInfo.environment["OORT_ZOOM"] ?? "") ?? 1))
                .frame(width: size.width, height: size.height)
            host = NSHostingView(rootView: AnyView(view))
            host.frame.size = size
            window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            window.layoutIfNeeded()
            advance()
        }

        static func document(_ games: [CatalogGame], root: URL) -> CatalogDocument {
            .init(sources: [.init(integration: .nxnative, isEnabled: true),
                            .init(integration: .steam, isEnabled: true, rootURL: root),
                            .init(integration: .macShortcut, isEnabled: true)], games: games)
        }

        func document(_ games: [CatalogGame]) -> CatalogDocument { Self.document(games, root: root) }

        /// What a new launch would read.
        func savedPlatform() -> CatalogIntegration? {
            LocalProfileStore(directory: root, settings: settings.settings, name: "Pilote").active?.spotlightPlatform
        }

        func press(_ action: GamepadAction, settle: TimeInterval = 0.38) {
            NotificationCenter.default.post(name: .nxSpotlightGamepadAction, object: action)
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
