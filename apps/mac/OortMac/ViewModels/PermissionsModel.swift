import Foundation
import Combine
import os

/// What macOS says about notifications; read without asking.
enum NotificationStatus: Equatable { case notAsked, allowed, denied }

/// The answer to a read of one folder: the only way to know what macOS lets Oort NX open.
enum FolderAccess: Equatable { case allowed, denied, missing }

/// The answer to a read of the connection password. `absent` is not a refusal: there is nothing to read.
enum PasswordRead: Equatable { case read, refused, absent }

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

/// How long an ask waits before the row goes back to "not checked yet". A folder on a locked or network volume and a
/// locked keychain can block; a macOS prompt waits for the player, who gets longer.
struct PermissionsTimeouts {
    var folder: Duration = .seconds(10)
    var player: Duration = .seconds(30)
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
    var readDrivePassword: () async -> PasswordRead
    var open: (URL) -> Bool
}

/// Settings → Permissions: what macOS lets Oort NX do, row by row, and the asks it makes one at a time.
/// Nothing here runs on its own: a read of a state is silent, an ask only follows a press.
@MainActor
final class PermissionsModel: ObservableObject {
    /// A native request can outlast the page and the timed wait. Keep its slot until the source returns.
    @MainActor final class RequestSlot: ObservableObject {
        static let live = RequestSlot()
        @Published fileprivate(set) var isOccupied = false
    }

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

    /// `notNeeded` asks nothing: no external drive in use, no folder to read, no password to read.
    enum State: Equatable {
        case notAsked, allowed, denied, notNeeded, timedOut, partial, missing

        var canAsk: Bool { self == .notAsked || self == .timedOut }
    }

    @Published private(set) var states: [Row: State] = [:]
    @Published private(set) var checking: Row?
    @Published private(set) var missingFolders: [PermissionsFolder] = []
    @Published private var startedAsking = false
    var isAsking: Bool { startedAsking || requestSlot.isOccupied }
    /// The folders the game-folder and external-drive rows speak about, as paths to show.
    @Published private(set) var internalFolders: [PermissionsFolder] = []
    @Published private(set) var externalFolders: [PermissionsFolder] = []
    @Published private(set) var refusedFolders: [PermissionsFolder] = []

    private let sources: PermissionsSources
    private let timeouts: PermissionsTimeouts
    private let requestSlot: RequestSlot
    private var requestSlotChanges: AnyCancellable?
    /// A result that comes back after the folders changed is dropped.
    private var generation = 0
    private var job: Task<Void, Never>?
    /// The player was sent to System Settings from a row: the folder rows that were refused are to be checked again.
    private var sentToSettings = false

    init(sources: PermissionsSources, timeouts: PermissionsTimeouts = .init(), requestSlot: RequestSlot? = nil) {
        let requestSlot = requestSlot ?? RequestSlot()
        self.sources = sources
        self.timeouts = timeouts
        self.requestSlot = requestSlot
        requestSlotChanges = requestSlot.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }
        for row in Row.allCases { states[row] = .notAsked }
        loadFolders()
        resetFolderStates()
    }

    func state(_ row: Row) -> State { states[row] ?? .notAsked }
    func foldersNotFound(_ row: Row) -> [PermissionsFolder] {
        let folders = row == .gameFolders ? internalFolders : externalFolders
        return missingFolders.filter { folders.contains($0) }
    }

    /// The Google Drive row only exists when a connection is configured and its password is there to read.
    var showsDrive: Bool { sources.hasDriveConnection() && state(.googleDrive) != .notNeeded }

    /// Rows still refused: what is left to change in System Settings.
    var refused: [Row] { Row.allCases.filter { state($0) == .denied } }

    /// Rows an ask can still do something for.
    var missing: [Row] { Row.allCases.filter { state($0).canAsk && ($0 != .googleDrive || showsDrive) } }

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
        case .notAsked: state(.notifications) == .timedOut ? .timedOut : .notAsked
        case .allowed: .allowed
        case .denied: .denied
        }
    }

    /// The app is active again. Only what reads without asking is read: the notification state. A folder's state cannot be
    /// read without opening it, and opening it can make macOS ask (after a reset of the permission), so a refused folder
    /// row comes back to "not checked yet" only when the player was sent to System Settings from it, and is read on a press.
    func appBecameActive() async {
        guard !isAsking else { return }
        await refresh()
        guard sentToSettings else { return }
        sentToSettings = false
        let again = [Row.gameFolders, .externalDrives].filter { state($0) == .denied }
        for row in again { states[row] = .notAsked }
        if !again.isEmpty { refusedFolders = [] }
    }

    // MARK: Presses

    /// A press on a row's button: ask, check, or open System Settings after a refusal. Nil when an ask is running.
    @discardableResult
    func press(_ row: Row) -> Task<Void, Never>? {
        guard begin() else { return nil }
        let task = Task { [self] in
            defer { end() }
            await act(row)
        }
        job = task
        return task
    }

    /// A press on "Ask for everything missing".
    @discardableResult
    func pressAskAll() -> Task<Void, Never>? {
        guard begin() else { return nil }
        let task = Task { [self] in
            defer { end() }
            await chain()
        }
        job = task
        return task
    }

    /// The page is gone: stop the chain and ignore the answer, even if the native request is still open.
    func cancel() { job?.cancel() }

    func perform(_ row: Row) async {
        guard begin() else { return }
        defer { end() }
        await act(row)
    }

    /// Each macOS request in turn, in the order of the rows, waiting for each answer. What is already allowed,
    /// refused or not needed is skipped; a refusal does not stop the next row, and stays on its row.
    func askForEverythingMissing() async {
        guard begin() else { return }
        defer { end() }
        await chain()
    }

    func openSettings(_ pane: SystemSettingsPane) {
        sentToSettings = true
        if !sources.open(pane.url) { _ = sources.open(SystemSettingsPane.app) }
    }

    // MARK: Asking

    private func begin() -> Bool {
        guard !isAsking else { return false }
        startedAsking = true
        return true
    }

    private func end() {
        startedAsking = false
        job = nil
    }

    private func act(_ row: Row) async {
        if state(row) == .denied, let pane = row.pane {
            openSettings(pane)
            return
        }
        _ = await ask(row)
    }

    private func chain() async {
        for row in Row.allCases {
            if Task.isCancelled { return }
            guard state(row).canAsk, row != .googleDrive || showsDrive else { continue }
            guard await ask(row) else { return }
        }
    }

    private func resetFolderStates() {
        refusedFolders = []
        missingFolders = []
        states[.gameFolders] = internalFolders.isEmpty ? .notNeeded : .notAsked
        states[.externalDrives] = externalFolders.isEmpty ? .notNeeded : .notAsked
    }

    private func loadFolders() {
        let folders = sources.gameFolders()
        internalFolders = folders.filter { !sources.isRemovable($0.url) }
        externalFolders = folders.filter { sources.isRemovable($0.url) }
    }

    /// A refusal is an answer. Silence, cancellation or a changed folder stops the chain.
    private func ask(_ row: Row) async -> Bool {
        checking = row
        defer { checking = nil }
        switch row {
        case .notifications:
            let answer: Void? = await within(timeouts.player) { await self.sources.requestNotifications() }
            guard !Task.isCancelled else { return false }
            guard answer != nil else { states[row] = .timedOut; return false }
            await refresh()
        case .gameFolders: return await read(.gameFolders, internalFolders)
        case .externalDrives: return await read(.externalDrives, externalFolders)
        case .googleDrive:
            guard sources.hasDriveConnection() else { return true }
            let answer = await within(timeouts.player) { await self.sources.readDrivePassword() }
            guard !Task.isCancelled else { return false }
            switch answer {
            case .read?: states[.googleDrive] = .allowed
            case .refused?: states[.googleDrive] = .denied
            case .absent?: states[.googleDrive] = .notNeeded
            case nil: states[row] = .timedOut; return false
            }
        }
        return true
    }

    private func read(_ row: Row, _ folders: [PermissionsFolder]) async -> Bool {
        let started = generation
        var refused: [PermissionsFolder] = []
        var missing: [PermissionsFolder] = []
        var read = 0
        for folder in folders {
            let access = await within(timeouts.folder) { await self.sources.access(folder.url) }
            guard !Task.isCancelled, started == generation else { return false }
            switch access {
            case .allowed?: read += 1
            case .denied?: refused.append(folder)
            case .missing?: missing.append(folder)
            case nil:
                states[row] = .timedOut
                return false
            }
        }
        let others = refusedFolders.filter { folder in !folders.contains(folder) }
        refusedFolders = others + refused
        missingFolders = missingFolders.filter { !folders.contains($0) } + missing
        if !refused.isEmpty { states[row] = .denied }
        else if !missing.isEmpty { states[row] = read > 0 ? .partial : .missing }
        else { states[row] = read > 0 ? .allowed : .notNeeded }
        return true
    }

    // MARK: Waiting

    private struct Race<T> {
        var continuation: CheckedContinuation<T?, Never>?
        var tasks: [Task<Void, Never>] = []
        var done = false
    }

    /// The answer of `work`, or nil after `limit` or when the caller is cancelled. `work` is cancelled then, and its
    /// late answer is dropped. The wait never holds a thread: a source that blocks (a locked keychain, a network volume)
    /// runs on its own queue (`PermissionsSources+Live`).
    private func within<T>(_ limit: Duration, _ work: @escaping () async -> T) async -> T? {
        let race = OSAllocatedUnfairLock(initialState: Race<T>())
        @Sendable func finish(_ value: T?) {
            let (continuation, tasks) = race.withLock { state -> (CheckedContinuation<T?, Never>?, [Task<Void, Never>]) in
                defer { state.continuation = nil; state.tasks = []; state.done = true }
                return state.done ? (nil, []) : (state.continuation, state.tasks)
            }
            tasks.forEach { $0.cancel() }
            continuation?.resume(returning: value)
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                let finished = race.withLock { state -> Bool in
                    if !state.done { state.continuation = continuation }
                    return state.done
                }
                if finished { continuation.resume(returning: nil); return }
                let job = Task {
                    guard !Task.isCancelled, !requestSlot.isOccupied else { finish(nil); return }
                    requestSlot.isOccupied = true
                    let value = await work()
                    requestSlot.isOccupied = false
                    finish(value)
                }
                let timer = Task {
                    try? await Task.sleep(for: limit) // ignored: a cancelled sleep means the answer came first
                    finish(nil)
                }
                let late = race.withLock { state -> Bool in
                    if !state.done { state.tasks = [job, timer] }
                    return state.done
                }
                if late { job.cancel(); timer.cancel() }
            }
        } onCancel: {
            finish(nil)
        }
    }
}
