import SwiftUI
import AppKit
import OortLibrary

/// General → Permissions: what macOS lets Oort NX do, one row each, and one button that asks for what is missing.
/// The words say the state; the button is the next step. Nothing is asked until a button is pressed.
struct SettingsPermissionsSection: View {
    typealias Row = PermissionsModel.Row
    private typealias Status = (String, MaterialIcon, Color)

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
            OortReadout(text: L10n.text("See what this Mac allows. Oort NX only asks when you choose to."))
            OortSettingsGroup { askRow }
            SettingsSubheading("Permissions")
            OortSettingsGroup {
                notifications
                gameFolders
                externalDrives
                if model.showsDrive { googleDrive }
            }
            SettingsSubheading("System settings")
            OortSettingsGroup { homeButton }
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
    private var askRow: some View {
        let status: Status = if model.checking != nil { ("In progress", .sync, SeleneTheme.statusCloud) }
        else if model.states.values.contains(.timedOut) { ("Check timed out", .info, SeleneTheme.untested) }
        else if model.canAskAll { ("Not started", .schedule, SeleneTheme.ink60) }
        else { ("Nothing to request", .info, SeleneTheme.ink60) }
        let subtitle = if model.checking != nil { "Answer the current request to continue." }
        else if model.states.values.contains(.timedOut) { "The requests stopped. Retry from the affected row." }
        else if model.canAskAll { "Shows the requests one at a time. Each row says what to do next." }
        else { "No requests pending." }
        return line(Self.askID, title: "Ask for everything missing", subtitle: L10n.text(subtitle),
                    state: status, button: model.canAskAll ? "Ask" : nil, action: askAll)
    }

    // MARK: Rows

    private var notifications: some View {
        row(.notifications, title: "Notifications", subtitle: notificationsText, icon: .notifications, ask: "Allow")
    }

    private var notificationsText: String {
        if model.checking == .notifications { return L10n.text("Answer the request in macOS.") }
        switch model.state(.notifications) {
        case .denied: return L10n.text("You can allow them in System Settings.")
        case .timedOut: return L10n.text("macOS did not answer in time. You can ask again.")
        default: return L10n.text("When a build finishes.")
        }
    }

    private var gameFolders: some View {
        row(.gameFolders, title: "Game folders", subtitle: folderText(.gameFolders), icon: .folder, ask: "Check")
    }

    private func folderText(_ row: Row) -> String {
        if model.checking == row { return L10n.text("Oort NX is opening the configured folders.") }
        let folders = row == .gameFolders ? model.internalFolders : model.externalFolders
        switch model.state(row) {
        case .notAsked, .allowed: return describe(folders) + "."
        case .denied:
            return L10n.format("macOS denied access to %@.", [describe(model.refusedFolders.filter { folders.contains($0) })])
        case .notNeeded:
            return L10n.text(row == .gameFolders ? "There are no game folders to read." : "No games use a configured external drive.")
        case .timedOut: return L10n.text("The folder did not respond. Check that it is available.")
        case .partial, .missing: return L10n.format("Not found: %@.", [describe(model.foldersNotFound(row))])
        }
    }

    private var externalDrives: some View {
        row(.externalDrives, title: "External drives", subtitle: folderText(.externalDrives), icon: .storage, ask: "Check")
    }

    private var googleDrive: some View {
        row(.googleDrive, title: "Google Drive connection", subtitle: googleDriveText, icon: .key, ask: "Check")
    }

    private var googleDriveText: String {
        if model.checking == .googleDrive { return L10n.text("Answer the keychain request if it appears.") }
        switch model.state(.googleDrive) {
        case .allowed: return L10n.text("Oort NX can read the keychain password.")
        case .denied: return L10n.text("If macOS asks again, allow it to read the password.")
        case .timedOut: return L10n.text("The keychain did not answer in time. Try again.")
        default: return L10n.text("Check that Oort NX can read the keychain password.")
        }
    }

    private var homeButton: some View {
        let status: Status = switch controller.homeAccess {
        case .system: ("Handled by macOS", .info, SeleneTheme.untested)
        case .launcher: ("Available in Oort NX", .done, SeleneTheme.statusOK)
        case .disconnected, .noHome: (controller.homeAccess.title, .info, SeleneTheme.ink60)
        case .unavailable: (controller.homeAccess.title, .info, SeleneTheme.untested)
        }
        let subtitle = switch controller.homeAccess {
        case .system: "Add Oort NX to Home Button Overrides."
        case .launcher: "The Home button can open Oort NX controls."
        case .disconnected: "Connect a controller to check its Home button."
        case .noHome: "This controller has no Home button available."
        case .unavailable: "Oort NX cannot open the setting for this controller."
        }
        return line(Self.homeID, title: "Controller Home button", subtitle: L10n.text(subtitle), icon: .gamepad,
                    state: status, button: controller.canOpenHomeSettings ? "Open System Settings" : nil,
                    action: controller.openHomeSettings)
    }

    static let homeID = "controllerHomeButton"

    private func row(_ row: Row, title: String, subtitle: String, icon: MaterialIcon, ask: String) -> some View {
        line(Self.rowID(row), title: title, subtitle: subtitle, icon: icon, state: status(row),
             button: buttonTitle(row, ask: ask)) { press(row) }
    }

    @ViewBuilder private func line(_ id: String, title: String, subtitle: String, icon: MaterialIcon? = nil,
                                   state: Status, button: String?, action: @escaping () -> Void) -> some View {
        let status = OortTag(text: L10n.text(state.0), icon: state.1, tone: state.2)
        if let button, !model.isAsking {
            SeleneButtonRow(title, id: id, subtitle: subtitle, verbatimSubtitle: true,
                            icon: icon, status: status, buttonTitle: button, action: action)
        } else {
            SeleneRow(title, id: id, subtitle: subtitle, verbatimSubtitle: true, icon: icon, status: status) { EmptyView() }
        }
    }

    private func status(_ row: Row) -> Status {
        if model.checking == row {
            return (row == .notifications ? "Request open" : "Checking", .sync, SeleneTheme.statusCloud)
        }
        switch model.state(row) {
        case .notAsked: return (row == .notifications ? "Not requested" : "Not checked yet", .schedule, SeleneTheme.ink60)
        case .allowed:
            let key = switch row {
            case .notifications: "Notifications allowed"
            case .googleDrive: "Read verified"
            case .gameFolders, .externalDrives: "Checked"
            }
            return (key, .done, SeleneTheme.statusOK)
        case .denied:
            let key = switch row {
            case .notifications: "Notifications denied"
            case .googleDrive: "Read denied"
            case .gameFolders, .externalDrives: "Access denied"
            }
            return (key, .close, SeleneTheme.danger)
        case .notNeeded: return ("Not needed", .info, SeleneTheme.ink60)
        case .timedOut: return ("Check timed out", .info, SeleneTheme.untested)
        case .partial: return ("Partly checked", .info, SeleneTheme.untested)
        case .missing: return ("Folder not found", .info, SeleneTheme.untested)
        }
    }

    /// The next step of a row: nothing once allowed or when it does not apply, System Settings after a refusal,
    /// the ask or the check otherwise.
    private func buttonTitle(_ row: Row, ask: String) -> String? {
        switch model.state(row) {
        case .notNeeded: nil
        case .allowed: row == .notifications ? nil : "Check"
        case .denied: row.pane == nil ? "Check" : "Open System Settings"
        case .notAsked, .timedOut, .partial, .missing: ask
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
        guard !model.isAsking else { onActions([]); return }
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
