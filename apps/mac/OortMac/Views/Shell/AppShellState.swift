import Foundation
import OortLibrary

/// Prepared before the shell enters SwiftUI's view graph. Model startup can
/// update AppKit and shared observable services; it must not run during a view's
/// StateObject creation while the prepared shell enters the view graph.
@MainActor
final class AppShellState {
    private let dockProgress: DockProgress
    let settings: AppSettingsStore
    let viewModel: AppViewModel
    let router: AppRouter
    let sources: CatalogSourcesModel
    let profiles: LocalProfileStore
    /// Made once: a view's `@State` default would run the store's start (reading files) at every view init.
    let playSessions = PlaySessionStore()
    let artwork = ArtworkStore()
    let igdb = IGDBSettings.shared
    /// The Mods card keeps its prepared cover across navigation; Spotlight observes it only while visible.
    let modStoreHost = ModStoreHost()
    /// "Welcome to Arcane" is up from the first frame, so the library never shows before it. Decided before save recovery starts; what it raises opens above.
    let opensWithWelcome: Bool

    init(settings: AppSettingsStore, catalog: CatalogDocument, repository: CatalogRepository) {
        self.settings = settings
        let name = NSFullUserName().trimmingCharacters(in: .whitespacesAndNewlines)
        let profiles = LocalProfileStore(settings: settings.settings,
                                         name: name.isEmpty ? L10n.text("Player") : String(name.prefix(32)))
        self.profiles = profiles
        let freshTour = !AppData.preferences.bool(forKey: AppViewModel.StorageKeys.setupCompleted)
            && (AppData.preferences.string(forKey: AppViewModel.StorageKeys.setupPage)
                .flatMap(FirstRunSetup.Page.init(rawValue:))?.isGuided ?? true)
        if freshTour, profiles.profiles.count == 1, profiles.active?.isLocked == false {
            settings.settings.profileStartup = .last
        }
        if freshTour, AppData.preferences.string(forKey: AppViewModel.StorageKeys.setupPage) == nil {
            settings.settings.checkAppUpdatesAtLaunch = false
            settings.settings.checkEngineAtLaunch = false
        }
        let startup = settings.settings.profileStartup
        let needsPicker = profiles.needsStartupPicker(startup)
        if profiles.active != nil, startup != startup.available(in: profiles.profiles) {
            settings.settings.profileStartup = .ask
        }
        if let look = profiles.active?.look, look != .init(settings.settings) {
            look.apply(to: &settings.settings)
        }
        AppDelegate.settingsStore = settings
        AppLocalization.shared.configure(settings.settings)
        ThemeStore.shared.apply(id: settings.settings.colorThemeID)
        ArtworkPicks.shared.separateMacAppIcons()
        let model = AppViewModel(settingsStore: settings, catalog: catalog, repository: repository, localProfiles: profiles)
        viewModel = model
        AppDelegate.cloudLibrary = model.cloudLibrary
        AppDelegate.activityOwner = model
        dockProgress = DockProgress(model)
        AppDelegate.showCloudQuit = { [weak model] in
            guard let model, !model.cloudQuitRequested else { return }
            model.dismissLaunchOverlay()
            model.porting.askToQuit()
        }
        AppDelegate.isBusy = { [weak model] in
            guard let model else { return false }
            return model.isBuilding || model.isUpdatingApp || model.hasActiveSaveOperations
        }
        let sources = CatalogSourcesModel(repository: repository, initialConfiguration: catalog.source(.steam) ?? .init(integration: .steam)) { [weak model] document in
            model?.applyCatalog(document)
        }
        self.sources = sources
        if let choice = settings.settings.launcherChoices.steamSource { sources.applySettingsChoice(choice) }
        let router = AppRouter(settings: settings)
        router.hasPendingSettings = { [weak settings] in settings?.draft?.hasChanges == true }
        AppDelegate.requestSettingsQuit = { [weak router] proceed in
            router?.requestSettingsDeparture(proceed) == true
        }
        router.setInitialRoute(AppRouter.initialRoute(for: settings.settings.startOn, last: settings.settings.lastHome))
        self.router = router
        opensWithWelcome = ArcaneWelcome.shouldShow(setupCompleted: model.setupCompleted,
                                                    shown: AppData.preferences.bool(forKey: AppViewModel.StorageKeys.onboardingNewsSeen),
                                                    hasPendingRecovery: false)
        model.isWelcomeOpen = opensWithWelcome
        model.profileOwnsInput = needsPicker
    }
}
