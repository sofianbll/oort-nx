import Foundation
import Observation

public enum AppRoute: Equatable {
    /// Spotlight, the home screen.
    case library
    /// The whole library as one grid (Selene's Collection).
    case collection
    case profile
    case profileCollection(ProfilePageCard)
    case integrations
    case detail(UUID)
    case settings(SettingsSection)
    case addGame
    case gameInbox
    case console

    /// Drawn over the screen it was opened from, which stays behind, blurred.
    public var isOverlay: Bool { self == .addGame || self == .console }
    public var isDetail: Bool { if case .detail = self { true } else { false } }
    public var isCollection: Bool {
        if case .profileCollection = self { return true }
        return self == .collection
    }
    public var isSettings: Bool {
        if case .settings = self { return true }
        return false
    }
}

public typealias IntegrationID = IntegrationCatalog.ID

/// A full-screen page covers lower UI layers while their shared background stays mounted.
public enum ShellBackdropCover: Equatable {
    case none, themePicker, welcome, setup

    public var priority: Double {
        switch self {
        case .none: return 0
        case .themePicker: return 1
        case .welcome: return 2.4
        case .setup: return 2.5
        }
    }

    public func covers(_ layer: Double) -> Bool { priority > layer }

    public static func resolve(setup: Bool, welcome: Bool, themePicker: Bool) -> Self {
        if setup { return .setup }
        if welcome { return .welcome }
        return themePicker ? .themePicker : .none
    }
}

/// A press on the control center, whatever device it came from.
public enum MenuStep { case left, right, up, down, previous, next, confirm, back }

/// What the shell runs after a `confirm`: the focused icon, card entry or Power pill.
public enum MenuOutcome: Equatable {
    case none
    case action(MenuAction)
    case entry(MenuEntry)
    case power(PowerAction)
}

@Observable
public final class AppRouter {
    public private(set) var route: AppRoute = .library {
        didSet {
            if !route.isSettings && settingsOverlayOwnsInput { settingsOverlayOwnsInput = false }
            leavePalette()
        }
    }
    public private(set) var isReturningFromBack = false
    private var menuPresented = false
    public var isMenuPresented: Bool {
        get { menuPresented }
        set {
            if newValue, !menuPresented,
               requestSettingsDeparture({ [weak self] in self?.isMenuPresented = true }) { return }
            menuPresented = newValue
            if newValue { leavePalette() }
        }
    }
    public var isSearchPresented = false {
        didSet { if isSearchPresented { leavePalette() } }
    }
    /// The command palette stands alone: it closes the menu and the search, and leaves with whatever it opens.
    private var palettePresented = false
    public var isPalettePresented: Bool {
        get { palettePresented }
        set {
            guard !newValue || !settingsOwnsInput else { return }
            palettePresented = newValue
            guard newValue else { return }
            closeMenu()
            isSearchPresented = false
            sortMenu = nil
        }
    }
    package var sortMenu: LibraryMenuItem?
    /// True while the full-screen screenshot viewer is open; the shell ignores its global shortcuts.
    public var isScreenshotViewerOpen = false
    public var menuSelection = MenuSelectionModel()
    /// The activity card replaces the control-center row while the menu still owns input.
    public var activityCenterFocus: ActivityCenterFocus?
    /// The menu's Theme screen (colors, then background) is open in place of its row.
    public var isThemePickerOpen = false
    /// A Spotlight item key waiting to be lifted for moving (see `requestSpotlightMove`).
    public var pendingSpotlightMove: String?
    /// A game id waiting for Spotlight to select it (Details' More like this).
    public var pendingSpotlightSelect: UUID?
    public var integrationBarFocused = false
    /// The home screens no longer draw the bar; without it, nothing may move focus to it.
    @ObservationIgnored public var showsIntegrationBar = false
    public var integrationFocus: IntegrationID?
    public private(set) var integrationDetail: IntegrationID?
    /// The focused node of the open detail (IntegrationScreen), by its identity.
    public var integrationAction: String?
    @ObservationIgnored private var integrationLibraryPlatform: CatalogIntegration?
    public private(set) var settingsRowID: String?
    public enum SettingsDecision: Equatable { case save, leave }
    public private(set) var settingsDecision: SettingsDecision? {
        didSet { if settingsDecision != nil { leavePalette() } }
    }
    public var settingsOverlayOwnsInput = false {
        didSet { if settingsOverlayOwnsInput { leavePalette() } }
    }
    public var settingsOwnsInput: Bool {
        route.isSettings && (settingsDecision != nil || settingsOverlayOwnsInput)
    }
    @ObservationIgnored public var hasPendingSettings: () -> Bool = { false }
    @ObservationIgnored private var afterSettingsDecision: (() -> Void)?

    /// Pause before changing route, history, menu, profile or quit. A second request can't replace the first.
    @discardableResult
    public func requestSettingsDeparture(_ proceed: @escaping () -> Void) -> Bool {
        guard case .settings = route, hasPendingSettings() else { return false }
        if settingsDecision == nil {
            afterSettingsDecision = proceed
            settingsDecision = .leave
        }
        return true
    }

    public func requestSettingsSave() {
        guard case .settings = route, hasPendingSettings(), settingsDecision == nil else { return }
        settingsDecision = .save
    }

    public func finishSettingsDecision(proceed: Bool) {
        let next = afterSettingsDecision
        afterSettingsDecision = nil
        settingsDecision = nil
        if proceed { next?() }
    }

    private func defersRoute(_ destination: AppRoute, _ proceed: @escaping () -> Void) -> Bool {
        if case .settings = destination { return false }
        return requestSettingsDeparture(proceed)
    }

    @ObservationIgnored private var history: [AppRoute] = []

    private func leavePalette() {
        if isPalettePresented { isPalettePresented = false }
    }
    @ObservationIgnored private var profileSpotlightKey: String?
    @ObservationIgnored private var inboxSetting: StoreObservation?

    public init(settings: AppSettingsStore? = nil) {
        var shown: Bool?
        inboxSetting = settings?.observe { [weak self, weak settings] _ in
            guard let self, let enabled = settings?.settings.gameInboxEnabled, enabled != shown else { return }
            shown = enabled
            self.menuSelection.gameInboxEnabled = enabled
            if !enabled {
                self.history.removeAll { $0 == .gameInbox }
                if self.route == .gameInbox {
                    if self.history.isEmpty { self.showLibrary() } else { self.back() }
                }
            }
        }
    }

    /// The route the app opens on for the Start on setting.
    public static func initialRoute(for startOn: StartScreen, last: StartScreen) -> AppRoute {
        switch startOn {
        case .spotlight: return .library
        case .collection: return .collection
        case .last: return last == .collection ? .collection : .library
        }
    }

    /// Opens on `route` with nothing to go back to.
    public func setInitialRoute(_ route: AppRoute) {
        guard route != .gameInbox || menuSelection.gameInboxEnabled else { return }
        guard !defersRoute(route, { [weak self] in self?.setInitialRoute(route) }) else { return }
        isReturningFromBack = false
        history.removeAll()
        integrationBarFocused = false
        settingsRowID = nil
        self.route = route
    }

    /// Left and Right move along the row. They do nothing while a card or the Power pills are open.
    public func moveMenu(by delta: Int) {
        guard !menuSelection.isSubmenuOpen else { return }
        menuSelection.move(by: delta)
    }

    /// Up and Down move the Power pills. They do nothing while the pills are closed.
    public func movePowerMenu(by delta: Int) {
        guard menuSelection.isPowerOpen else { return }
        menuSelection.movePower(by: delta)
    }

    /// Up and Down move the open card's entries. They do nothing while it is closed.
    public func moveEntryMenu(by delta: Int) { menuSelection.moveEntry(by: delta) }

    public func openPowerMenu() { menuSelection.openPower() }

    /// A press on Profile or Library: the card opens above its icon.
    public func openEntryMenu() { menuSelection.openEntries() }

    /// B on a card: closes it and leaves the menu open, the focus on its icon.
    public func closeEntryMenu() { menuSelection.closeEntries() }

    /// B on the Power pills: closes them and leaves the menu open.
    public func closePowerMenu() { menuSelection.closePower() }

    /// One press on the open control center, from the keyboard or a controller: moves the focus or closes
    /// the open panel, and says what the shell must run, as Selene's MenuScreen does.
    @discardableResult
    public func menuStep(_ step: MenuStep) -> MenuOutcome {
        switch step {
        case .left: moveMenu(by: -1)
        case .right: moveMenu(by: 1)
        case .up: movePowerMenu(by: -1); moveEntryMenu(by: -1)
        case .down: movePowerMenu(by: 1); moveEntryMenu(by: 1)
        case .previous, .next:
            let delta = step == .previous ? -1 : 1
            guard menuSelection.isSubmenuOpen || activityCenterFocus != nil else {
                moveMenu(by: delta)
                return .none
            }
            // Settings leaves the control center; only an explicit confirm opens it.
            let panels: [MenuAction] = [.profile, .library, .power, .activityCenter]
            if let index = panels.firstIndex(of: menuSelection.selected), panels.indices.contains(index + delta) {
                return .action(panels[index + delta])
            }
        case .confirm:
            if menuSelection.isPowerOpen { return .power(menuSelection.power) }
            if menuSelection.isEntryOpen { return .entry(menuSelection.entry) }
            return .action(menuSelection.selected)
        case .back:
            if activityCenterFocus != nil { activityCenterFocus = nil }
            else if menuSelection.isPowerOpen { closePowerMenu() }
            else if menuSelection.isEntryOpen { closeEntryMenu() }
            else { closeMenu() }
        }
        return .none
    }

    /// A press on a row icon, by pointer or by A: the focus lands on it, and its card or Power's pills open, or close
    /// when they were already open on it. The submenu of another icon closes first; the other icons hold none.
    public func pressMenuIcon(_ action: MenuAction) {
        activityCenterFocus = nil
        let wasFocused = menuSelection.selected == action
        menuSelection.selected = action
        switch action {
        case .profile, .library:
            closePowerMenu()
            if wasFocused, menuSelection.isEntryOpen { closeEntryMenu() } else { openEntryMenu() }
        case .power:
            closeEntryMenu()
            if wasFocused, menuSelection.isPowerOpen { closePowerMenu() } else { openPowerMenu() }
        case .settings, .activityCenter:
            closePowerMenu()
            closeEntryMenu()
        }
    }

    public func navigate(to route: AppRoute) {
        guard route != self.route, route != .gameInbox || menuSelection.gameInboxEnabled else { return }
        guard !defersRoute(route, { [weak self] in self?.navigate(to: route) }) else { return }
        isReturningFromBack = false
        integrationBarFocused = false
        settingsRowID = nil
        // Moving between sections is not a new visit to Settings.
        if !self.route.isSettings || !route.isSettings { history.append(self.route) }
        self.route = route
    }

    /// Asks Spotlight to select the item with this key and lift it for moving.
    /// Callers: a card's Y menu, and Game options' Move row.
    public func requestSpotlightMove(_ key: String) { pendingSpotlightMove = key }

    /// Asks Spotlight to select this game, switching to All games when the
    /// current filter hides it (the same path as Surprise me).
    public func requestSpotlightSelect(_ id: UUID) { pendingSpotlightSelect = id }

    /// The screen under Add game or the console: the one they were opened from (Spotlight when unknown).
    public var underlyingRoute: AppRoute {
        history.last { !$0.isOverlay } ?? .library
    }

    public func showDetail(_ id: UUID) { navigate(to: .detail(id)) }
    public func openSettings(_ section: SettingsSection = .startUp, rowID: String? = nil) {
        navigate(to: .settings(section))
        settingsRowID = rowID
    }
    public func takeSettingsRowFocus() { settingsRowID = nil }
    public func openIntegrations() {
        guard route != .integrations else { return }
        integrationDetail = nil
        integrationFocus = nil
        navigate(to: .integrations)
    }
    public func showIntegrationDetail(_ id: IntegrationID) {
        guard route == .integrations else { return }
        integrationFocus = id
        integrationDetail = id
        integrationAction = nil
    }
    public func backFromIntegration() {
        if integrationDetail != nil { integrationDetail = nil }
        else { back() }
    }
    public func browseIntegrationLibrary(_ platform: CatalogIntegration) {
        guard route == .integrations else { return }
        integrationLibraryPlatform = platform
        showLibrary()
    }
    public func takeIntegrationLibraryPlatform() -> CatalogIntegration? {
        defer { integrationLibraryPlatform = nil }
        return integrationLibraryPlatform
    }
    /// Only directional input or a return from the page can put focus on the home bar.
    public func stepIntegrationBar(_ step: MenuStep?, profileFocused: inout Bool, hasProfile: Bool) -> Bool {
        guard showsIntegrationBar, route == .library || route == .collection else { return false }
        if integrationBarFocused {
            switch step {
            case .confirm: openIntegrations(); return true
            case .right where hasProfile:
                integrationBarFocused = false; profileFocused = true; return true
            case .down, .back:
                integrationBarFocused = false; return true
            case .left, .right, .up: return true
            default: integrationBarFocused = false; return false
            }
        }
        if (profileFocused && step == .left) || (!hasProfile && step == .up) {
            profileFocused = false
            integrationBarFocused = true
            return true
        }
        return false
    }
    public func openAddGame() { navigate(to: .addGame) }
    public func openGameInbox() { navigate(to: .gameInbox) }
    public func openConsole() { navigate(to: .console) }
    public func openCollection() { navigate(to: .collection) }
    public var previousRoute: AppRoute? { history.last }

    public func openSpotlightDetails(_ id: UUID, returningTo selection: String?) {
        profileSpotlightKey = selection
        requestSpotlightSelect(id)
        navigate(to: .library)
    }

    public func takeProfileSpotlightKey() -> String? {
        defer { profileSpotlightKey = nil }
        return profileSpotlightKey
    }

    public func showLibrary() {
        guard !defersRoute(.library, { [weak self] in self?.showLibrary() }) else { return }
        isReturningFromBack = false
        history.removeAll()
        integrationBarFocused = false
        settingsRowID = nil
        route = .library
    }

    /// A game's page whose game is gone goes back to the screen it was opened from (Collection or Spotlight),
    /// past any other page that `isGone` says is gone too.
    public func leaveMissingDetail(isGone: (AppRoute) -> Bool = { _ in false }) {
        while let previous = history.last, isGone(previous) { history.removeLast() }
        if history.isEmpty { showLibrary() } else { back() }
    }

    public func back() {
        guard let previous = history.last else {
            isReturningFromBack = false
            return
        }
        guard !defersRoute(previous, { [weak self] in self?.back() }) else { return }
        history.removeLast()
        isReturningFromBack = true
        integrationBarFocused = showsIntegrationBar && route == .integrations && (previous == .library || previous == .collection)
        settingsRowID = nil
        route = previous
    }

    /// Closes the menu and any of its panels.
    public func closeMenu() {
        isMenuPresented = false
        isThemePickerOpen = false
        activityCenterFocus = nil
        menuSelection.closePower()
        menuSelection.closeEntries()
    }
}
