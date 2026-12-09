import Foundation
import Combine

/// What macOS says about notifications; read without asking.
enum NotificationStatus: Equatable { case notAsked, allowed, denied }

/// The answer to a read of one folder: the only way to know what macOS lets Oort NX open.
enum FolderAccess: Equatable { case allowed, denied, missing }

/// The panes of System Settings a refusal is changed in. One table: these addresses are not documented by Apple
/// (OBS and Rectangle use the same), so `PermissionsModel` falls back on the System Settings app when one does not open.
enum SystemSettingsPane: Equatable {
    case notifications, filesAndFolders

    var url: URL {
        switch self {
        case .notifications: URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
        case .filesAndFolders: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!
        }
    }

    static let app = URL(fileURLWithPath: "/System/Applications/System Settings.app")
}

/// A folder the app reads for the games: the sources folder as a path, the Game apps folder as a name.
struct PermissionsFolder: Equatable {
    let url: URL
    let isAppsFolder: Bool
}

/// What the page reads and does outside the app: every one is replaced in a test, none runs at launch.
struct PermissionsSources {
    var notificationStatus: () async -> NotificationStatus
    /// The macOS request the app already makes for the end of a porting.
    var requestNotifications: () async -> Void
    /// The game folder and the Game apps folder that exist, as chosen in Settings.
    var gameFolders: () -> [PermissionsFolder]
    /// Lists the folder; this is what makes macOS ask for a protected one or a removable volume.
    var access: (URL) async -> FolderAccess
    var isRemovable: (URL) -> Bool
    /// An rclone connection is configured.
    var hasDriveConnection: () -> Bool
    /// Reads the connection password the way rclone does; the value never reaches the app.
    var readDrivePassword: () async -> Bool
    var open: (URL) -> Bool
}

/// Settings → Permissions: what macOS lets Oort NX do, row by row, and the asks it makes one at a time.
/// Nothing here runs on its own: a read of a state is silent, an ask only follows a press.
@MainActor
final class PermissionsModel: ObservableObject {
    enum Row: CaseIterable, Identifiable {
        case notifications, gameFolders, externalDrives, googleDrive

        var id: Self { self }

        /// Where a refusal is changed; the keychain asks again on a new read, so it has no pane.
        var pane: SystemSettingsPane? {
            switch self {
            case .notifications: .notifications
            case .gameFolders, .externalDrives: .filesAndFolders
            case .googleDrive: nil
            }
        }
    }

    /// `notNeeded` asks nothing: no external drive in use, or no folder to read.
    enum State: Equatable { case notAsked, allowed, denied, notNeeded }

    @Published private(set) var states: [Row: State] = [:]
    @Published private(set) var isAsking = false
    /// The folders the game-folder and external-drive rows speak about, as paths to show.
    @Published private(set) var internalFolders: [PermissionsFolder] = []
    @Published private(set) var externalFolders: [PermissionsFolder] = []
    @Published private(set) var refusedFolders: [PermissionsFolder] = []

    private let sources: PermissionsSources
    /// A result that comes back after the folders changed is dropped.
    private var generation = 0

    init(sources: PermissionsSources) {
        self.sources = sources
        for row in Row.allCases { states[row] = .notAsked }
        loadFolders()
        resetFolderStates()
    }

    func state(_ row: Row) -> State { states[row] ?? .notAsked }

    /// The Google Drive row only exists when a connection is configured.
    var showsDrive: Bool { sources.hasDriveConnection() }

    /// Rows still refused: what is left to change in System Settings.
    var refused: [Row] { Row.allCases.filter { state($0) == .denied } }

    /// Rows an ask can still do something for.
    var missing: [Row] { Row.allCases.filter { state($0) == .notAsked && ($0 != .googleDrive || showsDrive) } }

    var canAskAll: Bool { !isAsking && !missing.isEmpty }

    /// Reads what can be read without asking: the notification state, and which folders count where.
    func refresh() async {
        let before = (internalFolders, externalFolders)
        loadFolders()
        if before.0 != internalFolders || before.1 != externalFolders {
            generation += 1
            resetFolderStates()
        }
        let status = await sources.notificationStatus()
        states[.notifications] = switch status {
        case .notAsked: .notAsked
        case .allowed: .allowed
        case .denied: .denied
        }
    }

    /// Back from System Settings: a refusal may have been lifted. Folders ask nothing after a refusal, so this is
    /// silent; the keychain would ask again and the notification state is a plain read.
    func recheckRefusals() async {
        await refresh()
        for row in [Row.gameFolders, .externalDrives] where state(row) == .denied { await ask(row) }
    }

    /// The row's button: ask, check, or open System Settings after a refusal.
    func perform(_ row: Row) async {
        guard !isAsking else { return }
        if state(row) == .denied, let pane = row.pane {
            openSettings(pane)
            return
        }
        await ask(row)
    }

    /// Each macOS request in turn, in the order of the rows, waiting for each answer. What is already allowed,
    /// refused or not needed is skipped; a refusal does not stop the next row, and stays on its row.
    func askForEverythingMissing() async {
        guard !isAsking else { return }
        isAsking = true
        defer { isAsking = false }
        for row in Row.allCases where state(row) == .notAsked && (row != .googleDrive || showsDrive) {
            await ask(row)
        }
    }

    func openSettings(_ pane: SystemSettingsPane) {
        if !sources.open(pane.url) { _ = sources.open(SystemSettingsPane.app) }
    }

    private func resetFolderStates() {
        refusedFolders = []
        states[.gameFolders] = internalFolders.isEmpty ? .notNeeded : .notAsked
        states[.externalDrives] = externalFolders.isEmpty ? .notNeeded : .notAsked
    }

    private func loadFolders() {
        let folders = sources.gameFolders()
        internalFolders = folders.filter { !sources.isRemovable($0.url) }
        externalFolders = folders.filter { sources.isRemovable($0.url) }
    }

    private func ask(_ row: Row) async {
        switch row {
        case .notifications:
            await sources.requestNotifications()
            await refresh()
        case .gameFolders: await read(.gameFolders, internalFolders)
        case .externalDrives: await read(.externalDrives, externalFolders)
        case .googleDrive:
            guard sources.hasDriveConnection() else { return }
            states[.googleDrive] = await sources.readDrivePassword() ? .allowed : .denied
        }
    }

    private func read(_ row: Row, _ folders: [PermissionsFolder]) async {
        let started = generation
        var refused: [PermissionsFolder] = []
        var read = 0
        for folder in folders {
            switch await sources.access(folder.url) {
            case .allowed: read += 1
            case .denied: refused.append(folder)
            case .missing: break
            }
        }
        guard started == generation else { return }
        // A folder that is gone is not a refusal: it is left out, and a row with nothing to read asks nothing.
        states[row] = !refused.isEmpty ? .denied : read > 0 ? .allowed : .notNeeded
        let others = refusedFolders.filter { folder in !folders.contains(folder) }
        refusedFolders = others + refused
    }
}
