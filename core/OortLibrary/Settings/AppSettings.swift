import Foundation

public enum BackgroundShade: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case light, balanced, deep

    public var id: String { rawValue }
    public var label: String { L10n.text(rawValue.capitalized) }

    public var heroScrimOpacity: Double {
        switch self {
        case .light: return 0.20
        case .balanced: return 0.35
        case .deep: return 0.55
        }
    }

    /// Multiplies Selene's 0.3 left / bottom / top shades over the art.
    public var scrimMultiplier: Double {
        switch self {
        case .light: return 0.7
        case .balanced: return 1
        case .deep: return 1.6
        }
    }
}

/// Which home screen the app opens on (and which one was last used).
public enum StartScreen: String, Codable, CaseIterable, Sendable {
    case spotlight, collection, last
}

/// What stands beside Spotlight's platform card.
public enum PlatformCardInfo: String, Codable, CaseIterable, Sendable {
    case nameAndCount, name, none

    public var titleKey: String {
        switch self {
        case .nameAndCount: return "Name and number of games"
        case .name: return "Name only"
        case .none: return "None"
        }
    }
}

/// The corner of a cover that holds its badge. Nextendo's keeps the fourth.
public enum TileBadgePosition: String, Codable, CaseIterable, Sendable {
    case topRight, topLeft, bottomLeft

    public var titleKey: String {
        switch self {
        case .topRight: return "Top right"
        case .topLeft: return "Top left"
        case .bottomLeft: return "Bottom left"
        }
    }
}

public enum CloudTileBadges: String, Codable, CaseIterable, Sendable {
    case none, spotlight, collection, both

    public var showsOnSpotlight: Bool { self == .spotlight || self == .both }
    public var showsOnCollection: Bool { self == .collection || self == .both }

    public var titleKey: String {
        switch self {
        case .none: return "Cloud badges: None"
        case .spotlight: return "Home"
        case .collection: return "Collection"
        case .both: return "Both"
        }
    }

    public func stepped(_ step: Int) -> Self {
        let options = Self.allCases
        let index = options.firstIndex(of: self) ?? 0
        return options[(index + step % options.count + options.count) % options.count]
    }
}

/// Settings → Library → Games → Time to undo a removal: a removed game leaves the library when it is up, and Undo
/// brings it back until then. Off (« None » on screen) removes at once, without a notice, as Apple Mail's Undo send
/// delay Off. Not `none`, which `Optional` already names.
public enum RemovalUndoDelay: Int, Codable, CaseIterable, Equatable, Sendable {
    case off = 0, five = 5, ten = 10, twenty = 20, thirty = 30, minute = 60

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var title: String {
        switch self {
        case .off: return L10n.text("None")
        case .minute: return L10n.format("%@ min", ["1"])
        default: return L10n.format("%@ s", [String(rawValue)])
        }
    }

    public func stepped(_ step: Int) -> Self {
        let options = Self.allCases
        let index = options.firstIndex(of: self) ?? 0
        return options[(index + step % options.count + options.count) % options.count]
    }
}

/// How the background artwork is fitted to the window.
public enum BackgroundSizing: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case fill, fit, stretch

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .fill: return L10n.text("Fill")
        case .fit: return L10n.text("Fit")
        case .stretch: return L10n.text("Stretch")
        }
    }
}

/// How much light a wallpaper or live background keeps, left to right. Selene
/// draws it at an even 0.6; the default keeps that under the text on the left
/// and shows the picture at full light on the right.
public enum WallpaperBrightness: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case dim, balanced, bright

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .dim: return L10n.text("Dim")
        case .balanced: return L10n.text("Bright on the right")
        case .bright: return L10n.text("Bright")
        }
    }

    /// The opacity stops across the window (location 0 = left edge, 1 = right).
    public var stops: [(location: Double, opacity: Double)] {
        switch self {
        case .dim: return [(0, 0.6), (1, 0.6)]
        case .balanced: return [(0, 0.6), (0.3, 0.6), (0.75, 1), (1, 1)]
        case .bright: return [(0, 0.85), (0.35, 1), (1, 1)]
        }
    }

    /// The opacity at a point across the window, between its stops.
    public func opacity(at x: Double) -> Double {
        let stops = self.stops
        guard let after = stops.firstIndex(where: { $0.location >= x }) else { return stops.last!.opacity }
        guard after > 0 else { return stops[0].opacity }
        let (a, b) = (stops[after - 1], stops[after])
        let t = (x - a.location) / (b.location - a.location)
        return a.opacity + (b.opacity - a.opacity) * t
    }
}

/// What a game's launch screen shows while its window starts.
public enum LaunchStyle: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case artAndLogo, artOnly, logoOnBlack, minimal

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .artAndLogo: return L10n.text("Art and logo")
        case .artOnly: return L10n.text("Art only")
        case .logoOnBlack: return L10n.text("Logo on black")
        case .minimal: return L10n.text("Minimal")
        }
    }
}

/// Shading laid over the launch screen art.
public enum LaunchShade: String, Codable, CaseIterable, Identifiable, Equatable, Sendable {
    case none, soft, dark

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: return L10n.text("None")
        case .soft: return L10n.text("Soft")
        case .dark: return L10n.text("Dark")
        }
    }
}

public enum MultiplayerVPN: String, Codable, CaseIterable, Sendable {
    case none, zeroTier, tailscale, netBird

    public var label: String {
        switch self {
        case .none: return "None"
        case .zeroTier: return "ZeroTier"
        case .tailscale: return "Tailscale"
        case .netBird: return "NetBird"
        }
    }
}

public enum MultiplayerMode: String, Codable, CaseIterable, Sendable {
    case offline, local, online

    public var label: String {
        switch self {
        case .offline: return "Offline"
        case .local: return "Local"
        case .online: return "Online"
        }
    }
}

public enum MultiplayerLocalMode: String, Codable, CaseIterable, Sendable {
    case auto, lan, ldn

    public var label: String {
        switch self {
        case .auto: return "Automatic"
        case .lan: return "LAN"
        case .ldn: return "Local communication"
        }
    }
}

public enum InGameHomeButton: String, Codable, CaseIterable, Sendable {
    case auto, fullOverlay, quickAccess

    public var title: String {
        switch self {
        case .auto: "Auto"
        case .fullOverlay: "Short press = full overlay"
        case .quickAccess: "Short press = quick access"
        }
    }
}

/// Who the Mac's keyboard plays for in a game. On its own it is player 1 and the controllers follow from player 2
/// (nxnative `DM_KBD_PLAYER=own`); the engine has no other place for it.
public enum KeyboardPlays: String, Codable, CaseIterable, Sendable {
    case withPlayerOne, ownPlayer

    public var title: String {
        switch self {
        case .withPlayerOne: "With player 1"
        case .ownPlayer: "As its own player"
        }
    }

    public func stepped(_ step: Int) -> Self { step % 2 == 0 ? self : self == .withPlayerOne ? .ownPlayer : .withPlayerOne }

    /// The engine's option, set only when the player asked for it.
    public static let engineKey = "DM_KBD_PLAYER"
    public var engineValue: String? { self == .ownPlayer ? "own" : nil }
}

/// Settings › Controllers › Ask who is playing: when a controller that connects opens the question.
public enum AskWhoIsPlaying: String, Codable, CaseIterable, Sendable {
    case severalControllers, never

    public var title: String {
        switch self {
        case .severalControllers: "With several controllers"
        case .never: "Never"
        }
    }

    public func stepped(_ step: Int) -> Self { step % 2 == 0 ? self : self == .never ? .severalControllers : .never }
}

/// Launcher choices moved here from separate stores. Missing fields fall back to the older store.
public struct LauncherSettingsChoices: Codable, Equatable, Sendable {
    public init() {}
    public var gamepadLayout: String? = "oort"
    public var controllerDeadzone: Double?
    public var dockIconAppearance: String?
    public var steamSource: SteamSourceChoice?
    public var gameAppsPath: String?
    /// An empty path clears the legacy choice without forgetting that the player cleared it.
    public var gameSourcesPath: String?
    public var enginePath: String?
    public var cloudActivation: CloudLibraryActivation?
    public var players: PlayerPlan?
}

/// Desired source configuration and the exact catalog generation it may replace.
public struct SteamSourceChoice: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var root: URL
    public let replaces: UUID?
    public let generation: UUID

    public init(enabled: Bool, root: URL, replaces: UUID?, generation: UUID = UUID()) {
        self.enabled = enabled
        self.root = root
        self.replaces = replaces
        self.generation = generation
    }
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var launcherChoices = LauncherSettingsChoices()
    public var appLanguage: AppLanguage = .automatic
    public var appRegion: String? = nil
    public var inGameHomeButton: InGameHomeButton = .auto
    public var onScreenKeyboard: OnScreenKeyboardChoice = .likeTheMac
    public var keyboardPlays: KeyboardPlays = .withPlayerOne
    public var askWhoIsPlaying: AskWhoIsPlaying = .severalControllers
    public var gameControls = GameControls()
    public var multiplayerVPN: MultiplayerVPN = .none
    public var multiplayerDefault: MultiplayerMode = .offline
    public var multiplayerLocalMode: MultiplayerLocalMode = .auto
    public var multiplayerAdapter: String? = nil
    public var onlinePlayersDisplay = OnlinePlayersDisplay()
    public var backgroundShade: BackgroundShade
    public var readableText: Bool
    public var reduceMotion: Bool
    public var showButtonHints: Bool
    public var showClock: Bool
    public var restoreLastGame: Bool
    public var startInFullscreen: Bool
    public var checkEngineAtLaunch: Bool
    public var refreshLibraryAtLaunch: Bool
    public var gameInboxEnabled = true
    public var lastSelectedGameID: UUID?
    public var colorThemeID: String
    public var buttonNames: ButtonNameStyle
    /// The cards the released app knows too; the Mods card is kept apart (`showsModsCard`), so a version that does
    /// not know it still reads this list.
    public var spotlightCards: [SpotlightCard]
    public var showsModsCard: Bool
    public var showsRecentBuilds = true

    /// The cards in Spotlight's row, in their canonical order.
    public var visibleSpotlightCards: [SpotlightCard] {
        get { SpotlightCard.allCases.filter { $0 == .mods ? showsModsCard : spotlightCards.contains($0) } }
        set {
            spotlightCards = SpotlightCard.allCases.filter { $0 != .mods && newValue.contains($0) }
            showsModsCard = newValue.contains(.mods)
        }
    }
    public subscript(spotlightCard card: SpotlightCard) -> Bool {
        get { visibleSpotlightCards.contains(card) }
        set {
            var cards = visibleSpotlightCards.filter { $0 != card }
            if newValue { cards.append(card) }
            visibleSpotlightCards = cards
        }
    }
    public var spotlightOrder: [String]
    public var startingTab: LibraryFilter.RawValue
    public var libraryTabs = LibraryFilter.defaultTabs
    public var librarySort: LibrarySort
    public var surprisePool: SurprisePool
    public var showsCloudPlayIcon = true
    public var showsCloudDetailsLink = true
    public var cloudTileBadges: CloudTileBadges = .both
    public var tileBadgePosition: TileBadgePosition = .topRight
    public var platformCardInfo: PlatformCardInfo = .nameAndCount
    /// 1 is the designed size (`InterfaceZoom`).
    public var interfaceZoom: Double = 1
    public var startOn: StartScreen
    /// The home screen last shown: `.spotlight` or `.collection`.
    public var lastHome: StartScreen
    public var introAnimation: Bool
    public var profileStartup: ProfileStartup
    public var viewButtonSwitches: Bool
    /// A shortcut told once, when it would help (`Tips`).
    public var showsTips: Bool
    public var interfaceSounds: Bool
    public var soundVolume: Double
    public var soundPackID: String
    /// The notes the focus plays as it moves (`OortSynth.Figure`), their octave, and the player's own eight notes.
    public var noteFigure = OortSynth.Figure.rise
    public var noteOctave = 0
    public var customNotes: [Double] = []
    /// A place's own melody (`OortSynth.Place`), where it differs from the one above.
    public var placeNotes: [String: OortSynth.Melody] = [:]

    public func melody(_ place: OortSynth.Place?) -> OortSynth.Melody {
        place.flatMap { placeNotes[$0.rawValue] } ?? .init(figure: noteFigure, octave: noteOctave, custom: customNotes)
    }

    /// nil: the melody every place follows.
    public mutating func setMelody(_ melody: OortSynth.Melody, for place: OortSynth.Place?) {
        if let place { placeNotes[place.rawValue] = melody } else {
            noteFigure = melody.figure
            noteOctave = melody.octave
            customNotes = melody.custom
        }
    }
    public var quietLaunch: Bool
    /// Nil means the palette's default wallpaper.
    public var wallpaperID: String?
    public var backgroundSizing: BackgroundSizing
    public var animatedBackground: Bool
    public var wallpaperBrightness: WallpaperBrightness
    public var launchStyle: LaunchStyle
    public var launchMotion: Bool
    public var launchShade: LaunchShade
    /// A notification when a porting ends while Arcane is in the background.
    public var notifyPortingEnds: Bool
    /// Look for a newer Arcane release at launch, at most once a day.
    public var checkAppUpdatesAtLaunch: Bool
    /// The Settings screen's own wallpaper: nil is the same as the app's, `WallpaperCatalog.themeOwn` the theme's.
    public var settingsWallpaperID: String? = nil
    /// Spotlight and Collection keep the wallpaper instead of the focused game's art (the game page still shows it).
    public var keepWallpaperOnGames = false
    /// A card with this session's and the total playtime when a game closes.
    public var showsSessionCard = true
    /// How long Undo can bring a removed game back before it leaves the library.
    public var removeUndoDelay = RemovalUndoDelay.ten
    /// Steam starts silently and stays out of sight while a Steam game starts; it comes back if it needs the player.
    public var steamInBackground = true
    /// The one-time "Welcome to Arcane" screen was shown, or a first setup finished (new installs never see it).
    public var welcomeArcaneShown = false
    /// The modules' own settings, kept as written under `moduleKeys` (Porting reads them in
    /// `AppSettings+Porting.swift`).
    public var moduleValues: [String: CatalogJSON] = [:]
    /// The top-level keys the base keeps for the modules. Any other key it does not read is dropped, as a retired key
    /// may hold a secret (the old SteamGridDB key).
    public static let moduleKeys: Set<String> = ["gameDefaults", "cloudSaves", "cloudSavesPickedFolder", "nextendoClientID",
                                                 "gameDisplay", "gameDisplayOverrides", "toolchainOverride"]

    public init(backgroundShade: BackgroundShade = .balanced,
                readableText: Bool = true,
                reduceMotion: Bool = false,
                showButtonHints: Bool = true,
                showClock: Bool = true,
                restoreLastGame: Bool = true,
                startInFullscreen: Bool = false,
                checkEngineAtLaunch: Bool = true,
                refreshLibraryAtLaunch: Bool = true,
                lastSelectedGameID: UUID? = nil,
                colorThemeID: String = SelenePaletteCatalog.defaultID,
                buttonNames: ButtonNameStyle = .automatic,
                spotlightCards: [SpotlightCard] = [.surprise, .activity, .addGame],
                showsModsCard: Bool = true,
                spotlightOrder: [String] = [],
                startingTab: LibraryFilter.RawValue = "All games",
                librarySort: LibrarySort = .recent,
                surprisePool: SurprisePool = .installed,
                startOn: StartScreen = .spotlight,
                lastHome: StartScreen = .spotlight,
                introAnimation: Bool = true,
                profileStartup: ProfileStartup = .ask,
                viewButtonSwitches: Bool = true,
                showsTips: Bool = true,
                interfaceSounds: Bool = true,
                soundVolume: Double = 0.6,
                soundPackID: String = "oort",
                quietLaunch: Bool = true,
                wallpaperID: String? = nil,
                backgroundSizing: BackgroundSizing = .fill,
                animatedBackground: Bool = true,
                wallpaperBrightness: WallpaperBrightness = .balanced,
                launchStyle: LaunchStyle = .artAndLogo,
                launchMotion: Bool = true,
                launchShade: LaunchShade = .soft,
                notifyPortingEnds: Bool = true,
                checkAppUpdatesAtLaunch: Bool = true) {
        self.backgroundShade = backgroundShade
        self.readableText = readableText
        self.reduceMotion = reduceMotion
        self.showButtonHints = showButtonHints
        self.showClock = showClock
        self.restoreLastGame = restoreLastGame
        self.startInFullscreen = startInFullscreen
        self.checkEngineAtLaunch = checkEngineAtLaunch
        self.refreshLibraryAtLaunch = refreshLibraryAtLaunch
        self.lastSelectedGameID = lastSelectedGameID
        self.colorThemeID = colorThemeID
        self.buttonNames = buttonNames
        self.spotlightCards = spotlightCards.filter { $0 != .mods }
        self.showsModsCard = showsModsCard
        self.spotlightOrder = spotlightOrder
        self.startingTab = startingTab
        self.librarySort = librarySort
        self.surprisePool = surprisePool
        self.startOn = startOn
        self.lastHome = lastHome
        self.introAnimation = introAnimation
        self.profileStartup = profileStartup
        self.viewButtonSwitches = viewButtonSwitches
        self.showsTips = showsTips
        self.interfaceSounds = interfaceSounds
        self.soundVolume = soundVolume
        self.soundPackID = soundPackID
        self.quietLaunch = quietLaunch
        self.wallpaperID = wallpaperID
        self.backgroundSizing = backgroundSizing
        self.animatedBackground = animatedBackground
        self.wallpaperBrightness = wallpaperBrightness
        self.launchStyle = launchStyle
        self.launchMotion = launchMotion
        self.launchShade = launchShade
        self.notifyPortingEnds = notifyPortingEnds
        self.checkAppUpdatesAtLaunch = checkAppUpdatesAtLaunch
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case launcherChoices
        case appLanguage, appRegion, remotePlayMode
        case inGameHomeButton, onScreenKeyboard, keyboardPlays, askWhoIsPlaying, gameControls
        case multiplayerVPN, multiplayerDefault, multiplayerLocalMode, multiplayerAdapter, onlinePlayersDisplay
        case backgroundShade, readableText, reduceMotion, showButtonHints, showClock
        case restoreLastGame, checkEngineAtLaunch, refreshLibraryAtLaunch, lastSelectedGameID
        case gameInboxEnabled
        case startInFullscreen
        case colorThemeID, buttonNames
        case spotlightCards, showsModsCard, showsRecentBuilds, spotlightOrder, startingTab, libraryTabs, surprisePool
        case librarySort
        case showsCloudPlayIcon, showsCloudDetailsLink, cloudTileBadges, tileBadgePosition, platformCardInfo, interfaceZoom
        case startOn, lastHome
        case introAnimation, viewButtonSwitches, showsTips, interfaceSounds, soundVolume, quietLaunch, soundPackID, noteFigure, noteOctave, customNotes, placeNotes
        case showProfilePicker, profileStartup
        case wallpaperID, backgroundSizing, animatedBackground, wallpaperBrightness, launchStyle, launchMotion, launchShade
        case notifyPortingEnds, checkAppUpdatesAtLaunch
        case settingsWallpaperID, keepWallpaperOnGames, showsSessionCard, removeUndoDelay
        case steamInBackground
        case welcomeArcaneShown
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let choices = try container.decodeIfPresent(LauncherSettingsChoices.self, forKey: .launcherChoices) {
            launcherChoices = choices
        } else {
            launcherChoices.gamepadLayout = nil  // Profiles saved before layouts keep Arcane.
        }
        appLanguage = (try container.decodeIfPresent(String.self, forKey: .appLanguage)).flatMap(AppLanguage.init(rawValue:)) ?? .automatic
        appRegion = AppLocale.validRegion(try container.decodeIfPresent(String.self, forKey: .appRegion))
        inGameHomeButton = (try? container.decode(InGameHomeButton.self, forKey: .inGameHomeButton)) ?? .auto
        // ignored: a missing or unknown choice follows the Mac's own layout.
        onScreenKeyboard = (try? container.decode(OnScreenKeyboardChoice.self, forKey: .onScreenKeyboard)) ?? .likeTheMac
        // ignored: a missing or unknown choice keeps the engine's own way, the keyboard with player 1.
        keyboardPlays = (try? container.decode(KeyboardPlays.self, forKey: .keyboardPlays)) ?? .withPlayerOne
        // ignored: a missing or unknown choice asks from the second controller on.
        askWhoIsPlaying = (try? container.decode(AskWhoIsPlaying.self, forKey: .askWhoIsPlaying)) ?? .severalControllers
        // ignored: missing or damaged choices keep the engine's own keys and buttons.
        gameControls = (try? container.decode(GameControls.self, forKey: .gameControls)) ?? .init()
        multiplayerVPN = (try? container.decode(MultiplayerVPN.self, forKey: .multiplayerVPN))
            ?? ((try? container.decode(String.self, forKey: .remotePlayMode)) == "automatic" ? .zeroTier : .none)
        multiplayerDefault = (try? container.decode(MultiplayerMode.self, forKey: .multiplayerDefault)) ?? .offline
        multiplayerLocalMode = (try? container.decode(MultiplayerLocalMode.self, forKey: .multiplayerLocalMode)) ?? .auto
        multiplayerAdapter = try? container.decode(String.self, forKey: .multiplayerAdapter)
        onlinePlayersDisplay = (try? container.decode(OnlinePlayersDisplay.self, forKey: .onlinePlayersDisplay))
            ?? OnlinePlayersDisplay(legacy: try? container.decode(String.self, forKey: .onlinePlayersDisplay))
        self.backgroundShade = try container.decodeIfPresent(BackgroundShade.self, forKey: .backgroundShade) ?? .balanced
        self.readableText = try container.decodeIfPresent(Bool.self, forKey: .readableText) ?? true
        self.reduceMotion = try container.decodeIfPresent(Bool.self, forKey: .reduceMotion) ?? false
        self.showButtonHints = try container.decodeIfPresent(Bool.self, forKey: .showButtonHints) ?? true
        self.showClock = try container.decodeIfPresent(Bool.self, forKey: .showClock) ?? true
        self.restoreLastGame = try container.decodeIfPresent(Bool.self, forKey: .restoreLastGame) ?? true
        self.startInFullscreen = try container.decodeIfPresent(Bool.self, forKey: .startInFullscreen) ?? false
        self.checkEngineAtLaunch = try container.decodeIfPresent(Bool.self, forKey: .checkEngineAtLaunch) ?? true
        self.refreshLibraryAtLaunch = try container.decodeIfPresent(Bool.self, forKey: .refreshLibraryAtLaunch) ?? true
        self.gameInboxEnabled = try container.decodeIfPresent(Bool.self, forKey: .gameInboxEnabled) ?? true
        self.lastSelectedGameID = try container.decodeIfPresent(UUID.self, forKey: .lastSelectedGameID)
        self.colorThemeID = try container.decodeIfPresent(String.self, forKey: .colorThemeID) ?? SelenePaletteCatalog.defaultID
        self.buttonNames = try container.decodeIfPresent(ButtonNameStyle.self, forKey: .buttonNames) ?? .automatic
        let cards = try container.decodeIfPresent([String].self, forKey: .spotlightCards)?
            .compactMap(SpotlightCard.init(rawValue:)) ?? [.surprise, .activity, .addGame]
        self.spotlightCards = cards.filter { $0 != .mods }
        self.showsModsCard = try container.decodeIfPresent(Bool.self, forKey: .showsModsCard) ?? true
        self.showsRecentBuilds = try container.decodeIfPresent(Bool.self, forKey: .showsRecentBuilds) ?? true
        self.spotlightOrder = try container.decodeIfPresent([String].self, forKey: .spotlightOrder) ?? []
        self.startingTab = try container.decodeIfPresent(String.self, forKey: .startingTab) ?? "All games"
        // The tab the app opens on stays reachable when it came from before the tabs could be chosen.
        self.libraryTabs = LibraryFilter.tabs((try container.decodeIfPresent([String].self, forKey: .libraryTabs))?
            .compactMap(LibraryFilter.init(rawValue:)) ?? LibraryFilter.defaultTabs + [LibraryFilter(startingTab: startingTab)])
        self.librarySort = try container.decodeIfPresent(String.self, forKey: .librarySort)
            .flatMap(LibrarySort.init(rawValue:)) ?? .recent
        self.surprisePool = try container.decodeIfPresent(SurprisePool.self, forKey: .surprisePool) ?? .installed
        self.showsCloudPlayIcon = try container.decodeIfPresent(Bool.self, forKey: .showsCloudPlayIcon) ?? true
        self.showsCloudDetailsLink = try container.decodeIfPresent(Bool.self, forKey: .showsCloudDetailsLink) ?? true
        self.cloudTileBadges = (try container.decodeIfPresent(String.self, forKey: .cloudTileBadges))
            .flatMap(CloudTileBadges.init(rawValue:)) ?? .both
        self.tileBadgePosition = (try container.decodeIfPresent(String.self, forKey: .tileBadgePosition))
            .flatMap(TileBadgePosition.init(rawValue:)) ?? .topRight
        self.platformCardInfo = (try container.decodeIfPresent(String.self, forKey: .platformCardInfo))
            .flatMap(PlatformCardInfo.init(rawValue:)) ?? .nameAndCount
        self.interfaceZoom = Double(InterfaceZoom.clamped(CGFloat(try container.decodeIfPresent(Double.self, forKey: .interfaceZoom) ?? 1)))
        self.startOn = try container.decodeIfPresent(StartScreen.self, forKey: .startOn) ?? .spotlight
        self.lastHome = try container.decodeIfPresent(StartScreen.self, forKey: .lastHome) ?? .spotlight
        self.introAnimation = try container.decodeIfPresent(Bool.self, forKey: .introAnimation) ?? true
        self.profileStartup = try container.decodeIfPresent(ProfileStartup.self, forKey: .profileStartup)
            ?? (container.decodeIfPresent(Bool.self, forKey: .showProfilePicker) == false ? .last : .ask)
        self.viewButtonSwitches = try container.decodeIfPresent(Bool.self, forKey: .viewButtonSwitches) ?? true
        self.showsTips = try container.decodeIfPresent(Bool.self, forKey: .showsTips) ?? true
        self.interfaceSounds = try container.decodeIfPresent(Bool.self, forKey: .interfaceSounds) ?? true
        self.soundVolume = try container.decodeIfPresent(Double.self, forKey: .soundVolume) ?? 0.6
        self.soundPackID = (try? container.decode(String.self, forKey: .soundPackID)) ?? "selene"
        self.noteFigure = (try? container.decode(OortSynth.Figure.self, forKey: .noteFigure)) ?? .rise
        self.noteOctave = min(2, max(-2, (try? container.decode(Int.self, forKey: .noteOctave)) ?? 0))
        self.customNotes = (try? container.decode([Double].self, forKey: .customNotes)) ?? []
        self.placeNotes = (try? container.decode([String: OortSynth.Melody].self, forKey: .placeNotes)) ?? [:]
        self.quietLaunch = try container.decodeIfPresent(Bool.self, forKey: .quietLaunch) ?? true
        self.wallpaperID = try container.decodeIfPresent(String.self, forKey: .wallpaperID)
        self.backgroundSizing = try container.decodeIfPresent(BackgroundSizing.self, forKey: .backgroundSizing) ?? .fill
        self.wallpaperBrightness = try container.decodeIfPresent(WallpaperBrightness.self,
                                                                 forKey: .wallpaperBrightness) ?? .balanced
        self.animatedBackground = try container.decodeIfPresent(Bool.self, forKey: .animatedBackground) ?? true
        self.launchStyle = try container.decodeIfPresent(LaunchStyle.self, forKey: .launchStyle) ?? .artAndLogo
        self.launchMotion = try container.decodeIfPresent(Bool.self, forKey: .launchMotion) ?? true
        self.launchShade = try container.decodeIfPresent(LaunchShade.self, forKey: .launchShade) ?? .soft
        self.notifyPortingEnds = try container.decodeIfPresent(Bool.self, forKey: .notifyPortingEnds) ?? true
        self.checkAppUpdatesAtLaunch = try container.decodeIfPresent(Bool.self, forKey: .checkAppUpdatesAtLaunch) ?? true
        self.settingsWallpaperID = try container.decodeIfPresent(String.self, forKey: .settingsWallpaperID)
        self.keepWallpaperOnGames = try container.decodeIfPresent(Bool.self, forKey: .keepWallpaperOnGames) ?? false
        self.showsSessionCard = try container.decodeIfPresent(Bool.self, forKey: .showsSessionCard) ?? true
        // An unknown value (a newer version, a hand-edited file) reads as the default, never fails the whole file.
        self.removeUndoDelay = (try? container.decodeIfPresent(RemovalUndoDelay.self, forKey: .removeUndoDelay)).flatMap { $0 } ?? .ten
        self.steamInBackground = try container.decodeIfPresent(Bool.self, forKey: .steamInBackground) ?? true
        self.welcomeArcaneShown = try container.decodeIfPresent(Bool.self, forKey: .welcomeArcaneShown) ?? false
        let others = try decoder.container(keyedBy: ModuleKey.self)
        for key in others.allKeys where Self.moduleKeys.contains(key.stringValue) {
            moduleValues[key.stringValue] = try others.decode(CatalogJSON.self, forKey: key)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(launcherChoices, forKey: .launcherChoices)
        try c.encode(appLanguage, forKey: .appLanguage)
        try c.encodeIfPresent(appRegion, forKey: .appRegion)
        try c.encode(inGameHomeButton, forKey: .inGameHomeButton)
        try c.encode(onScreenKeyboard, forKey: .onScreenKeyboard)
        try c.encode(keyboardPlays, forKey: .keyboardPlays)
        try c.encode(askWhoIsPlaying, forKey: .askWhoIsPlaying)
        try c.encode(gameControls, forKey: .gameControls)
        try c.encode(backgroundShade, forKey: .backgroundShade)
        try c.encode(readableText, forKey: .readableText)
        try c.encode(reduceMotion, forKey: .reduceMotion)
        try c.encode(showButtonHints, forKey: .showButtonHints)
        try c.encode(showClock, forKey: .showClock)
        try c.encode(restoreLastGame, forKey: .restoreLastGame)
        try c.encode(checkEngineAtLaunch, forKey: .checkEngineAtLaunch)
        try c.encode(refreshLibraryAtLaunch, forKey: .refreshLibraryAtLaunch)
        try c.encode(gameInboxEnabled, forKey: .gameInboxEnabled)
        try c.encodeIfPresent(lastSelectedGameID, forKey: .lastSelectedGameID)
        try c.encode(startInFullscreen, forKey: .startInFullscreen)
        try c.encode(colorThemeID, forKey: .colorThemeID)
        try c.encode(buttonNames, forKey: .buttonNames)
        try c.encode(spotlightCards, forKey: .spotlightCards)
        try c.encode(showsModsCard, forKey: .showsModsCard)
        try c.encode(showsRecentBuilds, forKey: .showsRecentBuilds)
        try c.encode(spotlightOrder, forKey: .spotlightOrder)
        try c.encode(startingTab, forKey: .startingTab)
        try c.encode(libraryTabs.map(\.rawValue), forKey: .libraryTabs)
        try c.encode(librarySort, forKey: .librarySort)
        try c.encode(surprisePool, forKey: .surprisePool)
        try c.encode(multiplayerVPN, forKey: .multiplayerVPN)
        try c.encode(multiplayerDefault, forKey: .multiplayerDefault)
        try c.encode(multiplayerLocalMode, forKey: .multiplayerLocalMode)
        try c.encodeIfPresent(multiplayerAdapter, forKey: .multiplayerAdapter)
        try c.encode(onlinePlayersDisplay, forKey: .onlinePlayersDisplay)
        try c.encode(showsCloudPlayIcon, forKey: .showsCloudPlayIcon)
        try c.encode(showsCloudDetailsLink, forKey: .showsCloudDetailsLink)
        try c.encode(cloudTileBadges, forKey: .cloudTileBadges)
        try c.encode(tileBadgePosition, forKey: .tileBadgePosition)
        try c.encode(platformCardInfo, forKey: .platformCardInfo)
        try c.encode(interfaceZoom, forKey: .interfaceZoom)
        try c.encode(startOn, forKey: .startOn)
        try c.encode(lastHome, forKey: .lastHome)
        try c.encode(introAnimation, forKey: .introAnimation)
        try c.encode(profileStartup, forKey: .profileStartup)
        // Older Arcane copies can still respect the original on/off preference.
        try c.encode(profileStartup != .last, forKey: .showProfilePicker)
        try c.encode(viewButtonSwitches, forKey: .viewButtonSwitches)
        try c.encode(showsTips, forKey: .showsTips)
        try c.encode(interfaceSounds, forKey: .interfaceSounds)
        try c.encode(soundVolume, forKey: .soundVolume)
        try c.encode(soundPackID, forKey: .soundPackID)
        try c.encode(noteFigure, forKey: .noteFigure)
        try c.encode(noteOctave, forKey: .noteOctave)
        try c.encode(customNotes, forKey: .customNotes)
        try c.encode(placeNotes, forKey: .placeNotes)
        try c.encode(quietLaunch, forKey: .quietLaunch)
        try c.encodeIfPresent(wallpaperID, forKey: .wallpaperID)
        try c.encode(backgroundSizing, forKey: .backgroundSizing)
        try c.encode(animatedBackground, forKey: .animatedBackground)
        try c.encode(wallpaperBrightness, forKey: .wallpaperBrightness)
        try c.encode(launchStyle, forKey: .launchStyle)
        try c.encode(launchMotion, forKey: .launchMotion)
        try c.encode(launchShade, forKey: .launchShade)
        try c.encode(notifyPortingEnds, forKey: .notifyPortingEnds)
        try c.encode(checkAppUpdatesAtLaunch, forKey: .checkAppUpdatesAtLaunch)
        try c.encodeIfPresent(settingsWallpaperID, forKey: .settingsWallpaperID)
        try c.encode(keepWallpaperOnGames, forKey: .keepWallpaperOnGames)
        try c.encode(showsSessionCard, forKey: .showsSessionCard)
        try c.encode(removeUndoDelay, forKey: .removeUndoDelay)
        try c.encode(steamInBackground, forKey: .steamInBackground)
        try c.encode(welcomeArcaneShown, forKey: .welcomeArcaneShown)
        var others = encoder.container(keyedBy: ModuleKey.self)
        for (key, value) in moduleValues.sorted(by: { $0.key < $1.key }) where Self.moduleKeys.contains(key) {
            try others.encode(value, forKey: ModuleKey(key))
        }
    }

    private struct ModuleKey: CodingKey {
        let stringValue: String
        init(_ name: String) { stringValue = name }
        init?(stringValue: String) { self.stringValue = stringValue }
        var intValue: Int? { nil }
        init?(intValue: Int) { nil }
    }
}
