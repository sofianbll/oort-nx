import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter
import Combine
import os

enum SettingsFocusArea { case sidebar, rows }

extension EnvironmentValues {
    @Entry var passiveSettingsArrival = false
}

/// Selene's settings screen (`SettingsScreen.cs`): groups on the left, the group's rows on the right.
struct SettingsView: View {
    private let initialSection: SettingsSection
    @ObservedObject var viewModel: AppViewModel
    @ObservedObject var setup: SetupModel
    var settings: AppSettingsStore
    @StateObject private var editor: SettingsEditor
    var router: AppRouter
    let artwork: ArtworkStore

    /// Opens the Search field when the player asks for it (`enterSection`).
    @State private var searchFieldRequest = 0
    @State private var searchQuery = ""
    @State private var navigation: OortSettingsStack<SettingsPage>
    @State private var requestedRowID: String?
    @State private var returnRowID: String?
    private var page: SettingsPage { navigation.current }
    private var section: SettingsSection? {
        let owner = focusedRow.flatMap { row in
            page.inlineSections.first { pageActions[$0]?.contains(where: { $0.id == row.id }) == true }
        }
        return owner ?? page.inlineSections.first
    }
    @State private var openedFromIntegrations: Bool
    @State private var showingControls = false
    /// The controllers' Keys open the guide on the game's keys; the palette's guide, on the library's.
    @State private var controlsInGame = false
    @State private var controlsOnKeyboard = false
    /// Opens the controls guide instead of focusing a row (`AppRouter.openSettings`).
    static let controlsGuideRowID = "controlsGuide"
    @State private var showingPlayers = false
    /// The player whose controller card opened Players.
    @State private var playersFocus: Int?
    @State private var cloudAssistant: CloudSetupAssistant.Entry?
    @State private var editingCloudReference = false
    private var showingCloudAssistant: Bool { cloudAssistant != nil || editingCloudReference }
    @State private var cloudAdvanced = false
    @State private var multiplayerAdvanced = false
    @State private var localePicker: LocalePickerMode?
    private enum PINAction { case set, change, remove }
    @State private var pinProfileID: UUID?
    @State private var pinAction: PINAction = .set
    @State private var firstPIN: String?
    @State private var editingProfileName = false
    private var profileDialogOpen: Bool { editingProfileName || pinProfileID != nil }
    private var overlayOwnsInput: Bool {
        showingControls || showingPlayers || localePicker != nil || showingCloudAssistant
            || viewModel.isEditingSteamGridDBKey || igdb.isEditing || profileDialogOpen
            || nextendo.isEditingClient || nextendo.friendToRemove != nil
    }
    @State private var focusArea: SettingsFocusArea = .sidebar
    @State private var rowFocus = FocusIndex()
    /// The button in focus inside the focused row: 0 its own, 1 a second one (Back to tested beside Update).
    @State private var rowButton = 0
    @State private var rowActions: [SettingsRowAction] = []
    /// The help that is open, and the focused row's when it has one (`I`).
    @State private var openHelp: String?
    @State private var focusedHelp: String?
    @State private var rowUndo: UndoOffers.Offer.ID?
    @State private var pageActions: [SettingsSection: [SettingsRowAction]] = [:]
    @State private var subjectActions: [SettingsRowAction] = []
    @State private var keyMonitor: Any?
    enum DraftAnswer: Hashable { case save, discard, keepEditing }
    @State private var decisionFocus = DraftAnswer.save
    @State private var decisionError: String?
    @State private var decisionScroll = 0
    @State private var savingPlayers = false
    @State private var originalToolchainOverride: Bool?
    @State private var originalDeadzone: Double?
    @State private var originalDockIcon: String?
    @State private var originalPaths = LauncherSettingsChoices()
    @Environment(\.seleneReduceMotion) private var environmentReduceMotion
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.seleneBackdropStyle) private var appBackdropStyle

    /// The app's backdrop with the Settings wallpaper (Settings → Look), which may be the app's own.
    private var settingsBackdropStyle: SeleneBackdropStyle {
        var style = appBackdropStyle
        let values = settings.presentation
        let id = WallpaperCatalog.settingsWallpaper(settingsID: values.settingsWallpaperID, appID: values.wallpaperID)
        style.wallpaperURL = theme.wallpaper(for: id)?.url
        return style
    }
    /// A palette change redraws the whole screen; selection and focus live here and survive it.
    @ObservedObject private var theme = ThemeStore.shared
    @ObservedObject private var igdb = IGDBSettings.shared
    @ObservedObject private var nextendo: NextendoSettings
    private let hasProfileAccount: Bool
    private let profiles: LocalProfileStore?
    @State private var nextendoRemovalFocus: SeleneConfirmButton = .cancel
    @State private var nextendoEngine: EngineSelection?
    private struct EngineSelection: Equatable {
        let path: String
        let commit: String?
    }
    private var engine: EngineSelection? {
        guard setup.isNxnativeValid, !setup.nxnativePath.isEmpty else { return nil }
        return EngineSelection(path: setup.nxnativePath, commit: setup.versions.selected.value)
    }
    private var supportsNextendo: Bool { nextendoEngine != nil && engine == nextendoEngine && viewModel.usesSharedNextendo }
    @Environment(\.nxAppLocale) private var localization

    init(initialSection: SettingsSection,
                viewModel: AppViewModel,
                settings: AppSettingsStore,
                router: AppRouter,
                artwork: ArtworkStore,
                profileAccount: NextendoSettings? = nil) {
        self.initialSection = initialSection
        self.viewModel = viewModel
        self.setup = viewModel.setup
        self.settings = settings
        _editor = StateObject(wrappedValue: SettingsEditor(settings))
        self.router = router
        self.artwork = artwork
        let account = profileAccount ?? viewModel.profileNextendo
        self.hasProfileAccount = account != nil
        _nextendo = ObservedObject(wrappedValue: account ?? .shared)
        profiles = viewModel.localProfiles
        _navigation = State(initialValue: SettingsPage.opening(initialSection))
        _openedFromIntegrations = State(initialValue: router.previousRoute == .integrations)
    }

    private var layout: some View {
        // What the profile cards show: the page redraws when a profile, the active one or the guest changes.
        let _ = (profiles?.profiles, profiles?.active, profiles?.failed)
        return VStack(spacing: 0) {
            OortSettingsShell(title: page.title(in: localization), onBack: navigation.canGoBack ? handleBack : nil) {
                SettingsSidebar(selection: navigation.root, isFocused: focusArea == .sidebar, query: $searchQuery,
                                searchFieldRequest: searchFieldRequest, onSelect: selectPage,
                                onSearchFocus: focusSearch, onSubmit: enterRows)
            } detail: {
                content.environment(\.oortRoomyRows, true)
            }
            SeleneHintsBar(left: [HintItem(.b, L10n.text("Back")) { handleBack() }] + helpHint, right: commandHints)
                // Save remains visible even while previewing a change that hides the hints.
                .environment(\.seleneShowButtonHints, hasPendingChanges || settings.presentation.showButtonHints)
                .seleneOverlaidHints(overlayOwnsInput)
        }
        .id(theme.palette.id)
        .background(SeleneBackdrop().environment(\.seleneBackdropStyle, settingsBackdropStyle))
    }

    private var observedLayout: some View {
        layout
        .onAppear {
            if let id = router.settingsRowID { showAdvanced(for: id) }
            if settings.draft == nil {
                let legacy = setup.legacyToolchainOverride
                originalToolchainOverride = legacy
                originalDeadzone = GameControllerService.shared.legacyDeadzone
                originalDockIcon = AppViewModel.legacyDockIcon
                originalPaths = currentPaths
                settings.beginDraft(fields: SettingsDraftFields.fields(profiles: profiles,
                    languages: viewModel.availableLanguages, legacyToolchainOverride: legacy,
                    steam: viewModel.catalogSnapshot.source(.steam), paths: originalPaths,
                    cloudEnabled: viewModel.cloudLibrary.preference.enabled, editor: editor))
            }
            installKeyMonitor()
        }
        .onChange(of: profiles?.active?.id) {
            cancelPIN()
            editingProfileName = false
        }
        .onAppear {
            if AppData.profile.isDevelopment {
                Logger(subsystem: "io.github.sofianbll.oortnx", category: "backdrop-transition")
                    .notice("Settings appeared, window settling: \(viewModel.isWindowSettling, privacy: .public)")
            }
        }
        .onDisappear(perform: removeKeyMonitor)
        .onDisappear { igdb.isEditing = false }
        .onDisappear { cloudAssistant = nil; editingCloudReference = false }
        .onReceive(viewModel.cloudLibrary.$recovery.dropFirst(openedFromIntegrations ? 1 : 0)) { action in
            guard let action, router.route == .settings(.cloudLibrary) else { return }
            switch action {
            case .reconnect: cloudAssistant = .credentials
            case .archiveFolder: cloudAssistant = .library
            case .sourceFolder: cloudAssistant = .sources
            }
            Task { @MainActor in viewModel.cloudLibrary.recovery = nil }
        }
        .onDisappear {
            if !openedFromIntegrations { nextendo.cancelBrowser() }
            nextendo.isEditingClient = false
            nextendo.friendToRemove = nil
        }
        .task(id: engine) {
            guard let selected = engine else { nextendoEngine = nil; return }
            let supported = await Task.detached {
                NextendoLaunch.engineSupportsSignIn(at: URL(fileURLWithPath: selected.path))
            }.value
            guard !Task.isCancelled, engine == selected else { return }
            nextendoEngine = supported ? selected : nil
        }
        .onChange(of: supportsNextendo) { _, supported in
            if !supported, section == .multiplayer { nextendo.isEditingClient = false }
        }
        .onChange(of: initialSection) { _, value in
            changePage(to: SettingsPage.opening(value))
            showingPlayers = false
        }
        .onDisappear(perform: dropRowUndo)
        .onChange(of: router.settingsRowID) { _, id in
            guard let id else { return }
            showingControls = false
            showingPlayers = false
            localePicker = nil
            if !page.inlineSections.contains(initialSection) { changePage(to: SettingsPage.opening(initialSection)) }
            showAdvanced(for: id)
            focusRequestedSetting()
        }
        .onChange(of: router.settingsDecision) {
            decisionFocus = .save
            decisionError = nil
            decisionScroll = 0
        }
        .onReceive(NotificationCenter.default.publisher(for: .nxSettingsGamepadAction)) { note in
            guard router.settingsDecision == nil, router.route == .settings(initialSection),
                  let action = note.object as? GamepadAction else { return }
            if showingPlayers {
                if action == .menu { router.isMenuPresented = true }
                return
            }
            handleGamepad(action)
        }
        .onReceive(NotificationCenter.default.publisher(for: .nxSettingsDecisionInput)) { note in
            guard router.settingsDecision != nil, router.route == .settings(initialSection),
                  let action = note.object as? GamepadAction else { return }
            handleGamepad(action)
        }
    }

    var body: some View {
        observedLayout
        .overlay {
            if viewModel.isEditingSteamGridDBKey {
                SteamGridDBKeyDialog(viewModel: viewModel, gamepad: .nxSettingsGamepadAction) { _ in
                    viewModel.isEditingSteamGridDBKey = false
                }
            }
        }
        .overlay {
            if igdb.isEditing {
                IGDBCredentialsDialog(model: igdb) { igdb.isEditing = false }
            }
        }
        .disabled(nextendo.isEditingClient)
        .accessibilityHidden(nextendo.isEditingClient)
        .overlay {
            if nextendo.isEditingClient {
                NextendoClientDialog(settings: editor) { nextendo.isEditingClient = false }
            }
        }
        .disabled(showingCloudAssistant)
        .accessibilityHidden(showingCloudAssistant)
        .overlay {
            if let cloudAssistant {
                CloudSetupAssistant(viewModel: viewModel, model: viewModel.cloudLibrary, entry: cloudAssistant) {
                    self.cloudAssistant = nil
                }
            }
            if editingCloudReference {
                CloudReferenceDialog(viewModel: viewModel) { editingCloudReference = false }
            }
        }
        .disabled(nextendo.friendToRemove != nil || profileDialogOpen)
        .accessibilityHidden(nextendo.friendToRemove != nil || profileDialogOpen)
        .overlay { profilePINOverlay }
        .overlay { profileNameOverlay }
        .overlay { nextendoRemovalOverlay }
        .opacity(showingControls ? 0.001 : 1)
        .allowsHitTesting(!showingControls)
        .accessibilityHidden(showingControls)
        .overlay {
            if showingControls {
                ControlsView(layout: GamepadLayout(editor.settings), inGame: controlsInGame, onKeyboard: controlsOnKeyboard,
                             controls: Binding(get: { editor.settings.gameControls }, set: { editor.settings.gameControls = $0 }),
                             pads: SettingsControllersSection.gamePads(editor.settings, profiles: profiles?.profiles ?? [],
                                                                       activeProfile: profiles?.active), canHandleInput: {
                    !router.isMenuPresented && !viewModel.showSetupCheck
                        && !viewModel.shellDialogOwnsInput && !viewModel.isWelcomeOpen && !NativeMenuCommands.shared.isTracking
                        && viewModel.settingsNotice == nil && viewModel.gameWithInstallFailure == nil
                }) { showingControls = false }
            }
        }
        .overlay {
            if let mode = localePicker {
                LocalePicker(mode: mode, settings: editor, canHandleInput: {
                    !router.isMenuPresented && !NativeMenuCommands.shared.isTracking
                        && !viewModel.showSetupCheck && !viewModel.shellDialogOwnsInput && !viewModel.isWelcomeOpen
                        && viewModel.settingsNotice == nil && NSApp.modalWindow == nil && router.settingsDecision == nil
                }) { localePicker = nil }
            }
        }
        .seleneOverlayOwnership(!showingPlayers)
        .overlay {
            if showingPlayers {
                viewModel.playersScreen(input: .nxSettingsGamepadAction, settingsEditor: editor,
                    hasSettingsDraft: hasPendingChanges, saveSettingsDraft: router.requestSettingsSave, focusPlayer: playersFocus,
                    canHandleInput: {
                    router.route == .settings(initialSection) && !router.isMenuPresented && !viewModel.showSetupCheck
                        && !viewModel.shellDialogOwnsInput && !viewModel.isWelcomeOpen
                        && !NativeMenuCommands.shared.isTracking && viewModel.settingsNotice == nil
                        && viewModel.gameWithInstallFailure == nil && viewModel.alertMessage == nil
                        && router.settingsDecision == nil
                }) { showingPlayers = false }
            }
        }
        .seleneOverlayOwnership(router.settingsDecision == nil)
        .overlay { decisionOverlay }
        .environment(\.seleneMinimumFont, 12)
        .onChange(of: overlayOwnsInput, initial: true) { _, active in
            reportOverlayInput(active)
        }
    }

    private func reportOverlayInput(_ active: Bool) {
        guard router.route == .settings(initialSection), router.settingsOverlayOwnsInput != active else { return }
        router.settingsOverlayOwnsInput = active
    }

    private var hasPendingChanges: Bool { settings.draft?.hasChanges == true }

    private var draftAnswers: [DialogAnswer<DraftAnswer>] {
        ActionBarOrder.sorted([DialogAnswer(.save, "Save", .primary),
                               DialogAnswer(.keepEditing, "Continue editing settings", .back),
                               DialogAnswer(.discard, "Discard changes", .destructive)],
                              role: \.role)
    }

    @ViewBuilder var decisionOverlay: some View {
        if router.settingsDecision != nil, let draft = settings.draft {
            SeleneOverlay(style: .profileRemoval, onOutside: { decide(.keepEditing) }) {
                SeleneChoiceDialog(title: "Unsaved settings",
                    message: decisionError ?? L10n.text("Review what will change before you save."),
                    answers: draftAnswers, focus: $decisionFocus, notes: SettingsDraftFields.summary(draft.changes),
                    notesScrollRequest: decisionScroll, onCancel: { decide(.keepEditing) }, onAnswer: decide)
                    .environment(\.seleneShowButtonHints, true)
            }
        }
    }

    #if DEBUG
    func oortProbeDecision(_ answer: DraftAnswer) { decide(answer) }
    func oortProbeInput(_ action: GamepadAction) { handleGamepad(action) }
    #endif

    private func decide(_ answer: DraftAnswer) {
        guard router.settingsDecision != nil, !savingPlayers else { return }
        switch answer {
        case .save:
            if let plan = settings.editingSettings.launcherChoices.players, plan != settings.settings.launcherChoices.players {
                savingPlayers = true
                Task { @MainActor in
                    defer { savingPlayers = false }
                    do {
                        guard try await viewModel.readPlayerPlan() == editor.originalPlayers else {
                            throw AppSettingsDraft.Failure.changedElsewhere
                        }
                        guard applyDraft() else { return }
                        await viewModel.acceptPlayerDraftGrants(editor.playerGrants, plan: plan)
                        editor.originalPlayers = plan
                        editor.playerGrants = []
                        finishDecision(proceed: true)
                    } catch { showDecisionError(error) }
                }
            } else if applyDraft() {
                finishDecision(proceed: true)
            }
        case .discard:
            settings.discardDraft()
            showingPlayers = false
            editor.resetPlayers()
            finishDecision(proceed: true)
        case .keepEditing:
            finishDecision(proceed: false)
        }
    }

    private func finishDecision(proceed: Bool) {
        decisionFocus = .save
        router.finishSettingsDecision(proceed: proceed)
    }

    private func applyDraft() -> Bool {
            do {
                let changes = Set(settings.draft?.changes.map(\.id) ?? [])
                if changes.contains("cloudLibraryEnabled"), let proposal = settings.editingSettings.launcherChoices.cloudActivation {
                    guard viewModel.canConfigureCloudLibrary,
                          viewModel.cloudLibrary.activationChoice(enabled: proposal.enabled) == proposal,
                          !proposal.enabled || !viewModel.cloudLibrary.needsDriveTool else {
                        throw AppSettingsDraft.Failure.changedElsewhere
                    }
                }
                if changes.contains(SteamSourceEntries.sourceID), let choice = settings.editingSettings.launcherChoices.steamSource,
                   try viewModel.catalogRepository.load().source(.steam)?.generation != choice.replaces {
                    throw AppSettingsDraft.Failure.changedElsewhere
                }
                if changes.contains("controllerDeadzone"), settings.settings.launcherChoices.controllerDeadzone == nil,
                   originalDeadzone != GameControllerService.shared.legacyDeadzone { throw AppSettingsDraft.Failure.changedElsewhere }
                if changes.contains("iconAppearance"), settings.settings.launcherChoices.dockIconAppearance == nil,
                   originalDockIcon != AppViewModel.legacyDockIcon { throw AppSettingsDraft.Failure.changedElsewhere }
                try validatePaths(changes)
                if settings.draft?.changes.contains(where: { $0.id == "toolchainOverride" }) == true {
                    guard ToolchainGateCopy.canChangeOverride(certified: setup.compatibilityReport?.ok,
                        overrideOn: setup.allowUntestedToolchain,
                        locked: viewModel.isBuilding || viewModel.isUpdatingApp || setup.isSwitchingEngine || changes.contains("engineFolder"),
                        newest: setup.usesNewestEngine) else {
                        decisionError = L10n.text("The toolchain setting is unavailable now. Your changes are still here.")
                        return false
                    }
                    if settings.settings.toolchainOverride == nil, originalToolchainOverride != setup.legacyToolchainOverride {
                        throw AppSettingsDraft.Failure.changedElsewhere
                    }
                }
                try settings.commitDraft()
                return true
            } catch {
                showDecisionError(error)
                return false
            }
    }

    private func showDecisionError(_ error: Error) {
        decisionError = L10n.text((error as? AppSettingsDraft.Failure)?.errorDescription
            ?? "Settings could not be saved. Your changes are still here.")
        SoundEffectService.shared.play(.error)
    }

    private var currentPaths: LauncherSettingsChoices {
        var paths = LauncherSettingsChoices()
        paths.gameAppsPath = viewModel.libraryFolder?.path
        paths.gameSourcesPath = viewModel.porting.gameFilesFolder?.path
        paths.enginePath = setup.nxnativePath
        return paths
    }

    private func validatePaths(_ changes: Set<String>) throws {
        let committed = settings.settings.launcherChoices
        let proposed = settings.editingSettings.launcherChoices
        let paths = currentPaths
        let checks: [(String, WritableKeyPath<LauncherSettingsChoices, String?>)] = [
            ("libraryFolder", \.gameAppsPath), ("gameFolder", \.gameSourcesPath), ("engineFolder", \.enginePath)
        ]
        for (id, key) in checks where changes.contains(id) {
            if committed[keyPath: key] == nil && originalPaths[keyPath: key] != paths[keyPath: key] {
                throw AppSettingsDraft.Failure.changedElsewhere
            }
            guard let path = proposed[keyPath: key], path.isEmpty || (path.hasPrefix("/") && path != "/"),
                  !viewModel.isBuilding, !viewModel.isUpdatingApp else { throw AppSettingsDraft.Failure.verification }
            if id == "engineFolder" {
                guard !setup.isSwitchingEngine, EngineLocation.isEngine(URL(fileURLWithPath: path)) else {
                    throw AppSettingsDraft.Failure.verification
                }
            } else if !path.isEmpty && !(id == "libraryFolder" && path == viewModel.defaultGameAppsPath) {
                var directory: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &directory), directory.boolValue else {
                    throw AppSettingsDraft.Failure.verification
                }
            }
        }
    }

    @ViewBuilder private var profilePINOverlay: some View {
        if let profile = profiles?.active, pinProfileID == profile.id {
            let title = switch pinAction {
            case .set: firstPIN == nil ? "Set profile code" : "Confirm profile code"
            case .change: "Enter current profile code"
            case .remove: "Remove profile code"
            }
            SeleneOverlay(style: .profileRemoval, onOutside: cancelPIN) {
                ProfilePINDialog(title: title, allowsTouchID: pinAction == .remove, input: .nxSettingsPINInput, onCancel: cancelPIN,
                                 onTouchID: { _ = savePIN(nil) }, onPIN: enterPIN)
                    .id(title)
            }
        }
    }

    @ViewBuilder private var profileNameOverlay: some View {
        if editingProfileName, let profiles, let profile = profiles.active {
            SeleneOverlay(style: .page) {
                ProfileEditorView(profile: profile, games: [], isNew: false, nameOnly: true,
                                  onCancel: { editingProfileName = false }) { draft in
                    guard var active = profiles.active, active.id == draft.id else { return false }
                    active.rename(to: draft.name)
                    guard profiles.update(active) else { return false }
                    editingProfileName = false
                    return true
                }
            }
        }
    }

    @ViewBuilder private var nextendoRemovalOverlay: some View {
        if hasProfileAccount, let friend = nextendo.friendToRemove {
            ZStack {
                SeleneTheme.scrim45.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { nextendo.friendToRemove = nil }
                SeleneConfirmDialog(title: L10n.text("Remove this friend?", context: localization), message: friend.name,
                                    confirmTitle: L10n.text("Remove friend", context: localization),
                                    cancelTitle: L10n.text("Cancel", context: localization), destructive: true, focus: $nextendoRemovalFocus,
                                    onCancel: { nextendo.friendToRemove = nil }, onConfirm: confirmNextendoRemoval)
            }
            .onAppear { nextendoRemovalFocus = .cancel }
        }
    }

    private var content: some View {
        let visiblePage = page
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
                    ForEach(visiblePage.inlineSections) { section in
                        if case .category(let category) = visiblePage, category == .integrations {
                            OortReadout(text: category.title(for: section, in: localization))
                                .accessibilityAddTraits(.isHeader)
                        }
                        sectionContent(section, page: visiblePage)
                    }
                    if case let .category(category) = visiblePage {
                        subjectRows(category)
                    }
                    if resettable {
                        OortSettingsGroup {
                            SeleneButtonRow(Self.resetRow, buttonTitle: "Reset", action: askToReset)
                        }
                    }
                }
                .id(visiblePage)
                .frame(maxWidth: .infinity, alignment: .leading)
                .environment(\.seleneFocusedRowID, focusArea == .rows ? focusedRow?.rowID : nil)
                .environment(\.seleneFocusedButton, rowButton)
                .environment(\.seleneOpenHelp, $openHelp)
                .onPreferenceChange(SeleneFocusedHelpKey.self) { row in MainActor.assumeIsolated { focusedHelp = row } }
                .padding(.bottom, canvas.u(SeleneTokens.Space.settingsInfoClearance))
            }
            .scrollIndicators(.hidden)
            .onChange(of: focusArea == .rows ? focusedRow?.rowID : nil) { _, rowID in
                openHelp = nil
                guard let rowID else { return }
                let id = "selene-row-\(rowID)"
                withAnimation(reduceMotion ? nil : SeleneTheme.quick) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    private func sectionContent(_ section: SettingsSection, page visiblePage: SettingsPage) -> some View {
        SettingsSectionContent(
            section: section,
            viewModel: viewModel,
            settings: editor,
            artwork: artwork,
            supportsNextendo: supportsNextendo,
            activeProfile: profiles?.active,
            profileNextendo: hasProfileAccount ? nextendo : nil,
            onEditProfileName: { editingProfileName = true },
            onProfilePIN: openPIN,
            onRemovePIN: { openPIN(removing: true) },
            onViewControls: { onKeyboard in
                controlsInGame = true
                controlsOnKeyboard = onKeyboard
                showingControls = true
            },
            onOpenPlayers: { playersFocus = $0; showingPlayers = true },
            onChooseLanguage: { localePicker = .language },
            onChooseRegion: { localePicker = .region },
            onOpenConsole: { router.openConsole() },
            onOpenIntegrations: { router.openIntegrations() },
            onOpenGroup: openGroup,
            searchQuery: searchQuery,
            cloudAdvanced: $cloudAdvanced,
            multiplayerAdvanced: $multiplayerAdvanced,
            onEditCloud: { cloudAssistant = viewModel.cloudLibrary.preference.remote == nil ? .account : .credentials },
            onEditCloudLibraryFolder: { cloudAssistant = .library },
            onEditCloudSources: { cloudAssistant = .sources },
            onEditCloudReference: { editingCloudReference = true },
            onActions: { actions in
                guard page == visiblePage else { return }
                pageActions[section] = actions
                updateActions()
            }
        )
        .environment(\.passiveSettingsArrival, openedFromIntegrations && section == initialSection)
        .environment(\.settingsRowChanges, pendingRows(in: section))
    }

    private var reduceMotion: Bool {
        settings.presentation.reduceMotion || environmentReduceMotion
    }

    private func subjectRows(_ category: SettingsCategory) -> some View {
        let visiblePage = page
        let subjects = category.subjects
        return OortSettingsGroup {
            ForEach(subjects) { subject in
                OortSettingsLink(id: subject.id, title: category.title(for: subject, in: localization),
                                 subtitle: subject.subtitle, value: subjectValue(subject)) {
                    openSubject(subject)
                }
            }
        }
        .onAppear {
            guard page == visiblePage else { return }
            subjectActions = subjects.map { subject in
                SettingsRowAction(id: subject.id, title: category.title(for: subject, in: localization),
                                  rowID: subject.id) { openSubject(subject) }
            }
            updateActions()
        }
    }

    private func subjectValue(_ subject: SettingsSection) -> String? {
        switch subject {
        case .profileNextendo: nextendo.accountName ?? L10n.text("No account linked")
        case .engine: seleneShort(setup.versions.selected.value)
        case .library: viewModel.libraryFolder?.lastPathComponent
        case .keys: L10n.text(setup.isProdKeysValid ? "Keys imported" : "No prod.keys imported")
        case .games: "\(L10n.text("Fullscreen")) · \(SettingsDraftFields.onOff(editor.settings.gameDefaults.fullscreen))"
        case .portingStorage: viewModel.storageUsage.map { seleneBytes($0.cacheBytes) }
        default: nil
        }
    }

    private func openSubject(_ subject: SettingsSection) {
        var next = navigation
        next.push(.subject(subject))
        changePage(to: next, returnFocus: subject.id)
    }

    private func pendingRows(in section: SettingsSection) -> [String: AppSettingsDraft.Change] {
        var rows: [String: AppSettingsDraft.Change] = [:]
        for change in settings.draft?.changes ?? [] {
            let marked = change.id == SteamSourceEntries.sourceID && section == .sources ? SteamSourceEntries.draftRows
                : [SettingsDraftFields.row(change.id, in: section)]
            for row in marked { rows[row] = change }
        }
        return rows
    }

    private var commandHints: [HintItem] {
        var hints = [HintItem(.lb, "Previous") { moveSection(by: -1) },
                     HintItem(.rb, "Next") { moveSection(by: 1) }]
        if focusArea == .rows, let alternate = focusedRow?.alternate {
            hints.append(HintItem(.x, L10n.text(alternate.title(rowButton))) { alternate.activate(rowButton) })
        } else if resettableRow != nil {
            hints.append(HintItem(.x, L10n.text("Reset this setting")) { reset() })
        } else if canResetSection {
            hints.append(HintItem(.x, L10n.text("Reset group")) { askToReset() })
        }
        if hasPendingChanges {
            hints.append(HintItem(.y, "Save", keyboard: .text("Y")) { router.requestSettingsSave() })
        }
        if focusArea == .sidebar {
            hints.append(HintItem(.a, L10n.text("Open")) { enterSection() })
        } else if let title = focusedRow?.confirmTitle?(rowButton) {
            hints.append(HintItem(.a, L10n.text(title)))
        } else if focusedRow?.cycle != nil {
            hints.append(HintItem(.a, L10n.text("Change")))
        } else if focusedRow?.isEnabled == true {
            hints.append(HintItem(.a, L10n.text("Select")))
        }
        return hints
    }

    private var helpHint: [HintItem] {
        guard focusedHelp != nil else { return [] }
        var help = HintItem(.navigate, openHelp == nil ? "Information" : "Close", keyboard: .text("I"), action: toggleHelp)
        help.keyboardOnly = true
        return [help]
    }

    private func toggleHelp() {
        guard let focusedHelp else { return }
        openHelp = openHelp == nil ? focusedHelp : nil
        SoundEffectService.shared.play(.focus)
    }

    private var focusedRow: SettingsRowAction? {
        rowActions.indices.contains(rowFocus.index) ? rowActions[rowFocus.index] : nil
    }

    private func updateActions() {
        // One focus slot per visible row; reset the button when an action appears or disappears.
        let previous = rowActions
        let reset = resettable ? [SettingsRowAction(id: "resetGroup", title: Self.resetRow, activate: askToReset)] : []
        let actions = page.inlineSections.flatMap { pageActions[$0] ?? [] } + subjectActions
        rowActions = SettingsRowAction.primaryActions(actions.isEmpty ? [] : actions + reset)
        let focus = SettingsRowAction.refocus(row: rowFocus.index, button: rowButton, rowsFocused: focusArea == .rows,
                                              from: previous, to: rowActions)
        rowFocus.index = focus.row
        rowButton = focus.button
        if rowActions.isEmpty, focusArea == .rows { focusArea = .sidebar }
        focusRequestedSetting()
    }

    private func focusRequestedSetting() {
        let externalID = page.inlineSections.contains(initialSection) ? router.settingsRowID : nil
        guard let id = requestedRowID ?? externalID else { return }
        if externalID == Self.controlsGuideRowID {
            controlsInGame = false
            controlsOnKeyboard = false
            showingControls = true
            router.takeSettingsRowFocus()
            return
        }
        let alias = (SettingsCatalog.all.first { $0.id == id }?.group ?? section).map { SettingsDraftFields.row(id, in: $0) }
        let place = SettingsRowAction.place(ofButton: id, in: rowActions)
        guard
              let index = place?.row ?? rowActions.firstIndex(where: {
                  $0.id == id || $0.rowID == id || (id == "cloudLibraryService" && $0.id == "cloudRecovery")
                      || $0.rowID == alias
              }) else { return }
        rowFocus.index = index
        rowButton = place?.button ?? 0
        focusArea = .rows
        requestedRowID = nil
        if externalID == id { router.takeSettingsRowFocus() }
    }

    private func openGroup(_ row: SettingDescriptor) {
        var next = navigation
        next.push(.subject(row.group))
        changePage(to: next, focus: row.id, returnFocus: row.id)
        showAdvanced(for: row.id)
        SoundEffectService.shared.play(.click)
    }

    /// A row folded under Advanced shows when it is the one asked for.
    private func showAdvanced(for id: String) {
        cloudAdvanced = SettingsCatalog.opensCloudAdvanced(id)
        multiplayerAdvanced = ["multiplayerLocalMode", "multiplayerAdapter", "nextendoClientID"].contains(id)
    }

    private func changePage(to next: OortSettingsStack<SettingsPage>, focus: String? = nil, returnFocus: String? = nil) {
        rowActions = []
        pageActions = [:]
        subjectActions = []
        rowFocus = FocusIndex()
        rowButton = 0
        requestedRowID = focus
        returnRowID = returnFocus
        focusArea = next.canGoBack ? .rows : .sidebar
        navigation = next
        cloudAdvanced = false
        multiplayerAdvanced = false
    }

    private func selectPage(_ page: SettingsPage) {
        NSApp.keyWindow?.makeFirstResponder(nil)
        if navigation.current == page {
            focusArea = .sidebar
            return
        }
        changePage(to: .init(page))
    }

    private func focusSearch() {
        guard page != .search, page != .changed else { return }
        changePage(to: .init(navigation.root == .changed ? .changed : .search))
    }

    /// A or Right on the sidebar. Search opens its field; every other section enters its rows.
    private func enterSection() {
        guard focusArea == .sidebar else { return }
        if page == .search {
            searchFieldRequest += 1
            SoundEffectService.shared.play(.focus)
        } else {
            enterRows()
        }
    }

    private func enterRows() {
        guard focusArea == .sidebar, !rowActions.isEmpty else { return }
        focusArea = .rows
        rowButton = 0
        SoundEffectService.shared.play(.focus)
    }

    private func leaveRows() {
        focusArea = .sidebar
        SoundEffectService.shared.play(.focus)
    }

    private static let resetRow = "Reset group"

    private var canResetSection: Bool {
        if focusArea == .rows, let row = focusedRow, subjectActions.contains(where: { $0.id == row.id }) { return false }
        return resettable
    }

    /// The page's group has something to reset: its last row does it, as X does.
    private var resettable: Bool {
        guard let section else { return false }
        if section == .profileSecurity { return profiles?.active?.isLocked == true && profiles?.guest == nil }
        if section == .profileNextendo { return hasProfileAccount }
        return SettingsReset.canReset(section)
    }

    /// The focused row's own setting, when it differs from its default. From the sidebar, or on a row already at its
    /// default, X resets the group as before.
    private var resettableRow: SettingDescriptor? {
        guard focusArea == .rows, let row = focusedRow, row.isEnabled,
              let setting = SettingsCatalog.all.first(where: { $0.id == row.id })
                ?? SettingsCatalog.all.first(where: { page.inlineSections.contains($0.group) && [row.rowID, row.title].contains($0.title) })
        else { return nil }
        switch setting.id {
        case "iconAppearance": return SettingsLookSection.iconMode(editor.settings.launcherChoices.dockIconAppearance ?? AppViewModel.legacyDockIcon) == .auto ? nil : setting
        case "controllerDeadzone": return abs(editedDeadzone - Self.defaultDeadzone) > 0.001 ? setting : nil
        default: return setting.reset != nil && setting.isChanged(editor.settings) ? setting : nil
        }
    }

    /// The draft it belongs to is gone with the screen.
    private func dropRowUndo() {
        // Its own offer only: a removal that waits behind it is not this draft's to end.
        if let rowUndo { viewModel.undoOffers.retract(rowUndo) }
    }

    private static let defaultDeadzone = 0.35
    private var editedDeadzone: Double {
        editor.settings.launcherChoices.controllerDeadzone ?? GameControllerService.shared.legacyDeadzone
    }

    private func reset() {
        guard let setting = resettableRow else { askToReset(); return }
        let before = editor.settings
        switch setting.id {
        case "iconAppearance": resetDockIcon()
        case "controllerDeadzone": resetDeadzone()
        default: setting.reset?(&editor.settings)
        }
        // A press out of habit is taken back in one gesture, as long as this draft is open.
        rowUndo = viewModel.undoOffers.offer(L10n.format("%@ is back to its default", [L10n.text(setting.title, context: localization)])) {
            switch setting.id {
            case "iconAppearance": editor.settings.launcherChoices.dockIconAppearance = before.launcherChoices.dockIconAppearance
            case "controllerDeadzone": editor.settings.launcherChoices.controllerDeadzone = before.launcherChoices.controllerDeadzone
            default: setting.copy?(before, &editor.settings)
            }
        }
        SoundEffectService.shared.play(.focus)
    }

    private func resetDockIcon() {
        let unset = settings.settings.launcherChoices.dockIconAppearance == nil
        editor.settings.launcherChoices.dockIconAppearance = unset && SettingsLookSection.iconMode(AppViewModel.legacyDockIcon) == .auto
            ? nil : AppIconAppearanceMode.auto.rawValue
    }

    private func resetDeadzone() {
        let unset = settings.settings.launcherChoices.controllerDeadzone == nil
        editor.settings.launcherChoices.controllerDeadzone = unset && GameControllerService.shared.legacyDeadzone == Self.defaultDeadzone
            ? nil : Self.defaultDeadzone
    }

    /// X resets no group by itself: it opens a sheet everywhere else, so a press out of habit must be taken back.
    private func askToReset() {
        guard canResetSection, let section else { return }
        guard let ask = SettingsReset.question(section, title: L10n.text(section.title, context: localization)) else {
            return resetSection(section)
        }
        viewModel.confirmSetting(ask.title, message: ask.message, action: "Reset", destructive: true) { resetSection(section) }
    }

    /// `SettingsReset` puts the section's `AppSettings` back in one assignment; the preferences
    /// kept outside it are reset here.
    private func resetSection(_ section: SettingsSection) {
        switch section {
        case .look: resetDockIcon()
        case .profileIdentity:
            if let profiles, var profile = profiles.active {
                profile.name = profile.defaultName
                profile.avatar = 0
                profile.portrait = nil
                saveProfileSetting(profile, in: profiles, notifying: viewModel)
            }
        case .profileSecurity:
            openPIN(removing: true)
        case .profileNextendo:
            if let profiles, var profile = profiles.active {
                profile.appearsOnline = nil
                profile.showsCurrentGame = nil
                saveProfileSetting(profile, in: profiles, notifying: viewModel)
            }
        case .profileCards:
            if let profiles, var profile = profiles.active {
                profile.pageCards = nil
                saveProfileSetting(profile, in: profiles, notifying: viewModel)
            }
        case .controllers: resetDeadzone()
        default:
            break
        }
        editor.settings = SettingsReset.reset(section, in: editor.settings)
        SoundEffectService.shared.play(.focus)
    }

    private func moveFocus(by delta: Int) {
        switch focusArea {
        case .sidebar:
            moveSection(by: delta)
        case .rows:
            let row = rowFocus.index
            rowFocus.move(by: delta, count: rowActions.count)
            // Here, not when the row under the focus changes: a card that moves up a row keeps its button.
            if rowFocus.index != row { rowButton = 0 }
        }
    }

    /// ZL and ZR: the first and last row, or category.
    private func jump(toEnd: Bool) {
        switch focusArea {
        case .sidebar:
            guard let page = toEnd ? SettingsPage.stops.last : SettingsPage.stops.dropFirst().first else { return }
            selectPage(page)
        case .rows:
            rowFocus.move(by: toEnd ? rowActions.count : -rowActions.count, count: rowActions.count)
            rowButton = 0
        }
        SoundEffectService.shared.play(.focus)
    }

    private func moveSection(by delta: Int) {
        guard !(NSApp.keyWindow?.firstResponder is NSText) else { return }
        if let next = SettingsPage.stops.stepped(from: navigation.root, delta) { selectPage(next) }
        SoundEffectService.shared.play(.focus)
    }

    private func moveSideways(_ delta: Int) {
        switch focusArea {
        case .sidebar:
            if delta > 0 { enterSection() }
        case .rows:
            if section == .cloudLibrary,
               focusedRow?.id == (delta > 0 ? "cloudLibraryFolder" : "cloudSourcesRoot"),
               let sibling = rowActions.firstIndex(where: { $0.id == (delta > 0 ? "cloudSourcesRoot" : "cloudLibraryFolder") }) {
                rowFocus.index = sibling
                rowButton = 0
                SoundEffectService.shared.play(.focus)
                return
            }
            if let cycle = focusedRow?.cycle, focusedRow?.isEnabled == true {
                cycle(delta)
                SoundEffectService.shared.play(.focus)
                return
            }
            let buttons = focusedRow?.isEnabled == true ? (focusedRow?.buttonCount ?? 1) : 1
            switch SettingsRowAction.sideways(from: rowButton, by: delta, buttons: buttons) {
            case .button(let index):
                rowButton = index
                SoundEffectService.shared.play(.focus)
            case .leaveRows:
                leaveRows()
            case .stay:
                break
            }
        }
    }

    /// Arrows, Return/Space, Esc and X, like the other screens' monitors. Typing in a field keeps its keys.
    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard router.route == .settings(initialSection),
                  !viewModel.shellDialogOwnsInput,
                  !viewModel.isWelcomeOpen,
                  !NativeMenuCommands.shared.isTracking,
                  !router.isMenuPresented,
                  !viewModel.showSetupCheck,
                  viewModel.alertMessage == nil, viewModel.settingsNotice == nil,
                  viewModel.gameWithInstallFailure == nil,
                  let window = event.window,
                  !window.isSheet,
                  window.attachedSheet == nil,
                  NSApp.modalWindow == nil else { return event }
            if router.settingsDecision != nil {
                guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return event }
                switch event.keyCode {
                case 123: handleGamepad(.navigateLeft)
                case 124: handleGamepad(.navigateRight)
                case 125: handleGamepad(.navigateDown)
                case 126: handleGamepad(.navigateUp)
                case 36, 49, 76: if !event.isARepeat { handleGamepad(.confirm) }
                case 53: handleGamepad(.cancel)
                default: return event
                }
                return nil
            }
            guard !showingControls, !showingPlayers, localePicker == nil, !viewModel.isEditingSteamGridDBKey,
                  !igdb.isEditing, !nextendo.isEditingClient, !showingCloudAssistant else { return event }
            if pinProfileID != nil {
                return ProfilePINDialog.handleKey(event, input: .nxSettingsPINInput)
            }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option])
            guard modifiers.isEmpty else { return event }
            let typing = window.firstResponder is NSText
            if editingProfileName {
                if typing && event.keyCode != 53 { return event }
                let key = event.charactersIgnoringModifiers?.lowercased()
                switch (event.keyCode, key) {
                case (51, _), (_, "x"): handleGamepad(.secondaryAction); return nil
                case (_, "y"): handleGamepad(.contextAction); return nil
                case (_, "+"), (_, "="): handleGamepad(.menu); return nil
                default: break
                }
            }
            let action: GamepadAction
            switch event.keyCode {
            case 126:
                if typing { return event }
                action = .navigateUp
            case 125:
                if typing {
                    // Down from the Search field goes to its results.
                    window.makeFirstResponder(nil)
                    enterRows()
                    return nil
                }
                action = .navigateDown
            case 123:
                if typing { return event }
                action = .navigateLeft
            case 124:
                if typing { return event }
                action = .navigateRight
            case 12, 14:
                if typing { return event }
                action = event.keyCode == 12 ? .tabPrevious : .tabNext
            case 36, 49, 76:
                if typing { return event }
                guard !event.isARepeat else { return nil }
                action = .confirm
            case 53:
                action = .cancel
            case 7:                                     // X
                if typing { return event }
                action = .secondaryAction
            case 34:                                    // I: the focused row's help
                if typing || focusedHelp == nil { return event }
                if !event.isARepeat { toggleHelp() }
                return nil
            case 16:                                    // Y
                if typing || !hasPendingChanges { return event }
                action = .contextAction
            default:
                return event
            }
            handleGamepad(action)
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func handleGamepad(_ action: GamepadAction) {
        if router.settingsDecision != nil {
            switch action {
            case .navigateLeft, .navigateRight:
                decisionFocus = ActionBarOrder.move(decisionFocus, by: action == .navigateLeft ? -1 : 1, in: draftAnswers.map(\.id))
            case .navigateUp: decisionScroll = max(0, decisionScroll - 1)
            case .navigateDown:
                decisionScroll = min(max(0, (settings.draft?.changes.count ?? 1) - 1), decisionScroll + 1)
            case .confirm: decide(decisionFocus)
            case .cancel: decide(.keepEditing)
            default: break
            }
            return
        }
        if pinProfileID != nil {
            NotificationCenter.default.post(name: .nxSettingsPINInput, object: action)
            return
        }
        if editingProfileName {
            NotificationCenter.default.post(name: .nxProfileInput, object: action)
            return
        }
        // The key dialog takes the controller while it is open.
        if viewModel.isEditingSteamGridDBKey || igdb.isEditing || nextendo.isEditingClient || showingCloudAssistant { return }
        if nextendo.friendToRemove != nil {
            switch action {
            case .navigateLeft, .navigateRight:
                nextendoRemovalFocus = action == .navigateLeft ? .left : .right
            case .confirm where nextendoRemovalFocus == .confirm: confirmNextendoRemoval()
            case .confirm, .cancel: nextendo.friendToRemove = nil
            default: break
            }
            return
        }
        if localePicker != nil {
            NotificationCenter.default.post(name: .nxLocalePickerGamepadAction, object: action)
            return
        }
        if showingControls {
            NotificationCenter.default.post(name: .nxControlsGamepadAction, object: action)
            return
        }
        switch action {
        case .navigateUp: moveFocus(by: -1)
        case .navigateDown: moveFocus(by: 1)
        case .navigateLeft: moveSideways(-1)
        case .navigateRight: moveSideways(1)
        case .tabPrevious: moveSection(by: -1)
        case .tabNext: moveSection(by: 1)
        case .jumpToStart: jump(toEnd: false)
        case .jumpToEnd: jump(toEnd: true)
        case .confirm:
            if focusArea == .sidebar {
                enterSection()
            } else if let row = focusedRow, row.isEnabled {
                if row.id != "soundPreview" { SoundEffectService.shared.play(.click) }
                row.press(button: rowButton)
            }
        case .cancel:
            handleBack()
        case .secondaryAction:
            if focusArea == .rows, let alternate = focusedRow?.alternate { alternate.activate(rowButton) } else { reset() }
        case .contextAction:
            router.requestSettingsSave()
        case .menu:
            router.isMenuPresented = true
        default:
            break
        }
    }

    private func confirmNextendoRemoval() {
        guard let friend = nextendo.friendToRemove else { return }
        nextendo.friendToRemove = nil
        nextendo.updateFriend(.remove(pid: friend.id), clientID: settings.settings.nextendoClientID ?? NextendoLaunch.buildClientID)
    }

    private func openPIN() { openPIN(removing: false) }

    private func openPIN(removing: Bool) {
        guard let profiles, profiles.guest == nil, let profile = profiles.active else { return }
        pinAction = removing ? .remove : profile.isLocked ? .change : .set
        pinProfileID = profile.id
    }

    private func cancelPIN() { pinProfileID = nil; firstPIN = nil }

    private func enterPIN(_ pin: String) -> String? {
        guard let profile = profiles?.active, profile.id == pinProfileID else { cancelPIN(); return nil }
        if pinAction != .set {
            guard profile.matchesPIN(pin) else { return "Incorrect code." }
            if pinAction == .remove { return savePIN(nil) }
            pinAction = .set
            return nil
        }
        guard let firstPIN else { self.firstPIN = pin; return nil }
        guard firstPIN == pin else { return "The codes do not match." }
        return savePIN(pin)
    }

    private func savePIN(_ pin: String?) -> String? {
        guard let profiles, var profile = profiles.active, profile.id == pinProfileID else { cancelPIN(); return nil }
        guard profile.setPIN(pin), profiles.update(profile) else { return "Your changes could not be saved. Try again." }
        cancelPIN()
        return nil
    }

    /// B or Esc: steps back one level. Typing in Search, it closes the field and stays on Search.
    private func handleBack() {
        if let window = NSApp.keyWindow, window.firstResponder is NSText {
            window.makeFirstResponder(nil)
            SoundEffectService.shared.play(.focus)
        } else if openHelp != nil {
            openHelp = nil
            SoundEffectService.shared.play(.focus)
        } else if navigation.canGoBack {
            var next = navigation
            next.goBack()
            changePage(to: next, focus: returnRowID)
        } else if focusArea == .rows {
            leaveRows()
        } else {
            router.back()
        }
    }
}
