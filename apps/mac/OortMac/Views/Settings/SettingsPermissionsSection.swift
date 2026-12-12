import SwiftUI
import AppKit
import OortLibrary

/// General → Permissions: what macOS lets Oort NX do, one row each, and one button that asks for what is missing.
/// The words say the state; the button is the next step. Nothing is asked until a button is pressed.
struct SettingsPermissionsSection: View {
    typealias Row = PermissionsModel.Row

    @StateObject private var model: PermissionsModel
    @ObservedObject private var controller = GameControllerService.shared
    let onActions: ([SettingsRowAction]) -> Void

    init(viewModel: AppViewModel, settings: SettingsEditor, onActions: @escaping ([SettingsRowAction]) -> Void) {
        #if DEBUG
        let made = Self.oortProbeModel ?? PermissionsModel(sources: .live(viewModel: viewModel, settings: settings), requestSlot: .live)
        #else
        let made = PermissionsModel(sources: .live(viewModel: viewModel, settings: settings), requestSlot: .live)
        #endif
        _model = StateObject(wrappedValue: made)
        self.onActions = onActions
    }

    #if DEBUG
    /// For the screen probes: a model on fixtures, so the page never reads the real notification center, folders or keychain.
    @MainActor static var oortProbeModel: PermissionsModel?
    #endif

    var body: some View {
        VStack(alignment: .leading, spacing: SeleneTokens.Space.large) {
            OortReadout(text: L10n.text("What macOS lets Oort NX do on this Mac. Change refused folder and notification permissions in System Settings. If you have a Google Drive connection, check the keychain on its own row."))
            OortSettingsGroup {
                askRow
                SettingsSubheading("Permissions")
                notifications
                gameFolders
                externalDrives
                if model.showsDrive { googleDrive }
                SettingsSubheading("System settings")
                homeButton
            }
        }
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await model.appBecameActive() }
        }
        .onDisappear { model.cancel() }
        .onAppear(perform: publishActions)
        .onChange(of: model.states) { publishActions() }
        .onChange(of: model.isAsking) { publishActions() }
        .onChange(of: controller.homeAccess) { publishActions() }
    }

    static let askID = "askPermissions"

    /// With nothing left to ask there is no button: the row only says what it does.
    @ViewBuilder private var askRow: some View {
        let title = L10n.text("Ask for everything missing")
        let subtitle = L10n.text("Shows the requests one at a time. Each row says what to do next.")
        if model.isAsking || model.canAskAll {
            SeleneButtonRow(title, id: Self.askID, subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true,
                            buttonTitle: model.isAsking ? "Asking…" : "Ask", action: askAll)
        } else {
            SeleneRow(title, id: Self.askID, subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true) { EmptyView() }
        }
    }

    // MARK: Rows

    private var notifications: some View {
        line(.notifications, title: "Notifications", subtitle: notificationsText, button: buttonTitle(.notifications, ask: "Allow"))
    }

    private var notificationsText: String {
        switch model.state(.notifications) {
        case .notAsked, .notNeeded: L10n.text("Not asked yet · Says when a build ends.")
        case .allowed: L10n.text("Allowed · Says when a build ends.")
        case .denied: L10n.text("Refused · Says when a build ends. Change it in System Settings.")
        }
    }

    private var gameFolders: some View {
        line(.gameFolders, title: "Game folders", subtitle: gameFoldersText, button: buttonTitle(.gameFolders, ask: "Check"))
    }

    private var gameFoldersText: String {
        switch model.state(.gameFolders) {
        case .notAsked: L10n.format("Not checked yet · %@.", [describe(model.internalFolders)])
        case .allowed: L10n.format("Allowed · %@.", [describe(model.internalFolders)])
        case .denied: L10n.format("Refused · %@. Change it in System Settings.", [describe(model.refusedFolders.filter { model.internalFolders.contains($0) })])
        case .notNeeded: L10n.text("Not needed · No game folder to read.")
        }
    }

    private var externalDrives: some View {
        line(.externalDrives, title: "External drives", subtitle: externalDrivesText, button: buttonTitle(.externalDrives, ask: "Allow"))
    }

    private var externalDrivesText: String {
        switch model.state(.externalDrives) {
        case .notAsked: L10n.text("Not asked yet · Needed only for games on an external drive.")
        case .allowed: L10n.text("Allowed · Games on an external drive can be read.")
        case .denied: L10n.text("Refused · Games on an external drive cannot be read. Change it in System Settings.")
        case .notNeeded: L10n.text("Only for games on an external drive.")
        }
    }

    private var googleDrive: some View {
        line(.googleDrive, title: "Google Drive connection", subtitle: googleDriveText, button: "Check")
    }

    private var googleDriveText: String {
        switch model.state(.googleDrive) {
        case .notAsked, .notNeeded: L10n.text("Not checked yet · Oort NX reads its connection password in your keychain.")
        case .allowed: L10n.text("Allowed · Oort NX reads its connection password in your keychain.")
        case .denied: L10n.text("Refused · Oort NX could not read its connection password. Select Check. If macOS asks, choose Always Allow.")
        }
    }

    @ViewBuilder private var homeButton: some View {
        let title = L10n.text("Controller Home button")
        let subtitle = controller.homeAccess == .system
            ? L10n.text("Opens Apple’s overlay · Add Oort NX to Home Button Overrides to use it here.")
            : L10n.text(controller.homeAccess.title)
        if controller.canOpenHomeSettings {
            SeleneButtonRow(title, id: Self.homeID, subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true,
                            buttonTitle: "Open System Settings", action: controller.openHomeSettings)
        } else {
            SeleneRow(title, id: Self.homeID, subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true) { EmptyView() }
        }
    }

    static let homeID = "controllerHomeButton"

    /// A row with a button when there is a next step, and a plain row when there is none.
    @ViewBuilder private func line(_ row: Row, title: String, subtitle: String, button: String?) -> some View {
        if let button {
            SeleneButtonRow(L10n.text(title), id: Self.rowID(row), subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true,
                            buttonTitle: button) { press(row) }
        } else {
            SeleneRow(L10n.text(title), id: Self.rowID(row), subtitle: subtitle, verbatimTitle: true, verbatimSubtitle: true) { EmptyView() }
        }
    }

    /// The next step of a row: nothing once allowed or when it does not apply, System Settings after a refusal,
    /// the ask or the check otherwise.
    private func buttonTitle(_ row: Row, ask: String) -> String? {
        switch model.state(row) {
        case .notNeeded: nil
        case .allowed: row == .notifications ? nil : "Check"
        case .denied: row.pane == nil ? "Check" : "Open System Settings"
        case .notAsked: ask
        }
    }

    /// The folders as the Settings show them: the sources folder by its path, the Game apps folder by its name.
    private func describe(_ folders: [PermissionsFolder]) -> String {
        let paths = folders.filter { !$0.isAppsFolder }.map { ($0.url.path as NSString).abbreviatingWithTildeInPath }
        let hasApps = folders.contains { $0.isAppsFolder }
        switch (paths.isEmpty, hasApps) {
        case (false, true): return L10n.format("%@ and the Game apps folder", [paths.joined(separator: ", ")])
        case (false, false): return paths.joined(separator: ", ")
        case (true, _): return L10n.text("The Game apps folder")
        }
    }

    // MARK: Actions

    static func rowID(_ row: Row) -> String {
        switch row {
        case .notifications: "permissionNotifications"
        case .gameFolders: "permissionGameFolders"
        case .externalDrives: "permissionExternalDrives"
        case .googleDrive: "permissionGoogleDrive"
        }
    }

    private func press(_ row: Row) { model.press(row) }
    private func askAll() { model.pressAskAll() }

    private func publishActions() {
        var actions: [SettingsRowAction] = [.init(id: Self.askID, title: "Ask for everything missing", rowID: Self.askID,
                                                     isEnabled: model.canAskAll, activate: askAll)]
        let rows: [(Row, String, Bool)] = [(.notifications, "Notifications", true), (.gameFolders, "Game folders", true),
                                           (.externalDrives, "External drives", true),
                                           (.googleDrive, "Google Drive connection", model.showsDrive)]
        for (row, title, shown) in rows where shown && buttonTitle(row, ask: "Check") != nil {
            actions.append(.init(id: Self.rowID(row), title: title, rowID: Self.rowID(row)) { press(row) })
        }
        if controller.canOpenHomeSettings {
            actions.append(.init(id: Self.homeID, title: "Controller Home button", rowID: Self.homeID, activate: controller.openHomeSettings))
        }
        onActions(actions)
    }
}
