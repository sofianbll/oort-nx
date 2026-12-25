import Foundation

/// What Reset group puts back in `AppSettings`, one section at a time. Preferences outside
/// `AppSettings` (theme applied, app icon, stick deadzone) are reset by the Settings screen
/// beside this; game folders, cloud saves and credentials are never reset.
public enum SettingsReset {
    public static func canReset(_ section: SettingsSection) -> Bool {
        switch section {
        case .startUp, .profileIdentity, .profileLook, .profileSecurity, .profileNextendo, .profileCards,
             .navigation, .spotlight, .soundMusic, .look, .controllers, .libraryGames, .library, .games, .cloudLibrary,
             .multiplayer:
            return true
        case .search, .changed, .sources, .storage, .engine, .keys, .cloudSaves, .portingStorage,
             .about, .console, .apiServices, .permissions:
            return false
        }
    }

    /// Asked before Reset group, on Cancel; nil where removing the code asks for the code itself.
    public static func question(_ section: SettingsSection, title: String) -> (title: String, message: String)? {
        let message: String
        switch section {
        case .profileSecurity: return nil
        case .profileIdentity: message = "The name, avatar and picture of this profile are replaced now."
        case .profileNextendo, .profileCards: message = "The change is made now."
        default: message = "Its settings go back to their defaults. Save to keep the change."
        }
        return (L10n.format("Reset %@?", [title]), L10n.text(message))
    }

    /// `settings` with the base's values of the section back at their defaults; everything else unchanged.
    /// Porting adds New games (`SettingsReset+Porting.swift`).
    public static func resetShared(_ section: SettingsSection, in settings: AppSettings) -> AppSettings {
        let defaults = AppSettings()
        var next = settings
        switch section {
        case .startUp:
            next.appLanguage = defaults.appLanguage
            next.appRegion = defaults.appRegion
            next.startOn = defaults.startOn
            next.restoreLastGame = defaults.restoreLastGame
            next.startInFullscreen = defaults.startInFullscreen
            next.checkAppUpdatesAtLaunch = defaults.checkAppUpdatesAtLaunch
            next.introAnimation = defaults.introAnimation
            next.profileStartup = defaults.profileStartup
        case .navigation:
            next.showButtonHints = defaults.showButtonHints
            next.buttonNames = defaults.buttonNames
            next.viewButtonSwitches = defaults.viewButtonSwitches
            next.showsTips = defaults.showsTips
        case .controllers:
            next.launcherChoices.gamepadLayout = defaults.launcherChoices.gamepadLayout
            next.inGameHomeButton = defaults.inGameHomeButton
            next.onScreenKeyboard = defaults.onScreenKeyboard
            next.keyboardPlays = defaults.keyboardPlays
            next.askWhoIsPlaying = defaults.askWhoIsPlaying
            next.gameControls = defaults.gameControls
        case .spotlight:
            next.visibleSpotlightCards = defaults.visibleSpotlightCards
            next.showsRecentBuilds = defaults.showsRecentBuilds
            next.startingTab = defaults.startingTab
            next.libraryTabs = defaults.libraryTabs
            next.platformCardInfo = defaults.platformCardInfo
            next.spotlightOrder = defaults.spotlightOrder
        case .soundMusic:
            next.interfaceSounds = defaults.interfaceSounds
            next.soundVolume = defaults.soundVolume
            next.soundPackID = defaults.soundPackID
            next.noteFigure = defaults.noteFigure
            next.noteOctave = defaults.noteOctave
            next.customNotes = defaults.customNotes
            next.placeNotes = defaults.placeNotes
            next.quietLaunch = defaults.quietLaunch
        case .profileLook:
            next.interfaceZoom = defaults.interfaceZoom
            next.colorThemeID = defaults.colorThemeID
            next.wallpaperID = defaults.wallpaperID
            next.settingsWallpaperID = defaults.settingsWallpaperID
            next.backgroundSizing = defaults.backgroundSizing
        case .look:
            next.keepWallpaperOnGames = defaults.keepWallpaperOnGames
            next.wallpaperBrightness = defaults.wallpaperBrightness
            next.backgroundShade = defaults.backgroundShade
            next.readableText = defaults.readableText
            next.animatedBackground = defaults.animatedBackground
            next.showClock = defaults.showClock
            next.reduceMotion = defaults.reduceMotion
        case .libraryGames:
            next.librarySort = defaults.librarySort
            next.launchStyle = defaults.launchStyle
            next.launchMotion = defaults.launchMotion
            next.launchShade = defaults.launchShade
            next.showsSessionCard = defaults.showsSessionCard
            next.removeUndoDelay = defaults.removeUndoDelay
            next.surprisePool = defaults.surprisePool
            next.tileBadgePosition = defaults.tileBadgePosition
        case .library:
            next.gameInboxEnabled = defaults.gameInboxEnabled
            next.refreshLibraryAtLaunch = defaults.refreshLibraryAtLaunch
            next.notifyPortingEnds = defaults.notifyPortingEnds
        case .cloudLibrary:
            next.showsCloudPlayIcon = defaults.showsCloudPlayIcon
            next.showsCloudDetailsLink = defaults.showsCloudDetailsLink
            next.cloudTileBadges = defaults.cloudTileBadges
        case .multiplayer:
            next.multiplayerVPN = defaults.multiplayerVPN
            next.multiplayerDefault = defaults.multiplayerDefault
            next.multiplayerLocalMode = defaults.multiplayerLocalMode
            next.multiplayerAdapter = defaults.multiplayerAdapter
            next.onlinePlayersDisplay = defaults.onlinePlayersDisplay
        case .profileIdentity, .profileSecurity, .profileNextendo, .profileCards,
             .games, .search, .changed, .sources, .storage, .engine, .keys, .cloudSaves,
             .portingStorage, .about, .console, .apiServices, .permissions:
            break
        }
        return next
    }
}
