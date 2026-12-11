import Foundation
import OortLibrary

public enum CloudLibraryItem: String, Codable, CaseIterable, Hashable, Sendable {
    case app, cache, sources

    public init(_ kind: CloudArtifactKind) { self = kind == .app ? .app : .cache }
    public var artifact: CloudArtifactKind? {
        switch self {
        case .app: return .app
        case .cache: return .cache
        case .sources: return nil
        }
    }
}

public enum CloudLibraryAction: Codable, Equatable, Sendable {
    case upload(CloudArtifactKind? = nil)
    case free(Set<CloudLibraryItem>)
    case restore(CloudArtifactKind)
    case restoreBuildCache
    case uploadSources
    case downloadSources

    public var allowsPlay: Bool {
        self == .upload(.app) || self == .restore(.app)
    }

    package var supportsUserPause: Bool {
        self == .restore(.app) || self == .downloadSources
    }

    public func resumableFree(synchronized: Set<CloudLibraryItem>) -> Self? {
        guard case .free(let items) = self else { return nil }
        let remaining = items.intersection(synchronized)
        return remaining.isEmpty ? nil : .free(remaining)
    }
}

public enum CloudQuitDecision: Equatable {
    case quit, cancel, confirm, flush

    public static func resolve(isWorking: Bool = false, isBuilding: Bool = false, hasQueueWrites: Bool = false,
                               isQuitting: Bool = false, cleanupComplete: Bool = false,
                               relaunchScheduled: Bool = false) -> Self {
        if cleanupComplete { return .quit }
        if isQuitting { return .cancel }
        if isWorking || isBuilding { return relaunchScheduled ? .cancel : .confirm }
        return hasQueueWrites ? .flush : .quit
    }
}

/// Profile-local snapshot, with the interrupted operation at the head of the FIFO.
public final class CloudTransferQueue: Sendable {
    package struct RebuildSources: Codable, Equatable, Sendable {
        package let titleID: String
        package let registeredFiles: [GameFileItem]
        package let directory: String
        package let bytes: Int64
        package let referenceSelection: CloudGameSources.ArchivedSelection?
        package let referenceDate: Date?

        package init(titleID: String, registeredFiles: [GameFileItem], directory: String, bytes: Int64,
                     referenceSelection: CloudGameSources.ArchivedSelection? = nil, referenceDate: Date? = nil) {
            self.titleID = titleID
            self.registeredFiles = registeredFiles
            self.directory = directory
            self.bytes = bytes
            self.referenceSelection = referenceSelection
            self.referenceDate = referenceDate
        }
    }

    public struct Entry: Codable, Equatable, Sendable {
        public let id: UUID
        public let action: CloudLibraryAction
        package let token: UUID?
        package let storage: String?
        package let sourceReference: String?
        package let driveScope: CloudDriveScope?
        package let rebuildSources: RebuildSources?
        package let toolIdentity: String?
        package var approvedDestination: [String]?
        private var userPaused: Bool?

        package var isUserPaused: Bool {
            get { userPaused == true }
            set { userPaused = newValue ? true : nil }
        }

        public init(id: UUID, action: CloudLibraryAction) {
            self.init(id: id, action: action, token: nil, storage: nil)
        }

        package init(id: UUID, action: CloudLibraryAction, token: UUID?, storage: String?, sourceReference: String? = nil,
                     driveScope: CloudDriveScope? = nil, rebuildSources: RebuildSources? = nil,
                     toolIdentity: String? = nil) {
            self.id = id
            self.action = action
            self.token = token
            self.storage = storage
            self.sourceReference = sourceReference
            self.driveScope = driveScope
            self.rebuildSources = rebuildSources
            self.toolIdentity = toolIdentity
        }

        package func permitsTool(_ current: String?) -> Bool {
            current != nil && toolIdentity == current
        }
    }

    private let store: ActivityQueueFile<Entry>

    public init(file: URL = AppData.supportRoot.appendingPathComponent("cloud-transfer-queue.json")) {
        store = ActivityQueueFile(file: file)
    }

    public func load() async -> [Entry] {
        let entries = await store.load()
        // Reject inconsistent markers rather than replaying their entries as unpaused.
        return entries.enumerated().compactMap { index, entry in
            guard !entry.isUserPaused ||
                (index == 0 && entry.action.supportsUserPause && entry.token != nil && entry.storage != nil)
            else { return nil }
            return entry
        }
    }

    package static func waitsForConnection(after error: Error) -> Bool {
        if let failure = error as? CloudLibraryFailure { return [.offline, .unavailable, .rateLimited, .rateLimitedAfterRetries].contains(failure) }
        if let storage = error as? StorageBackendError {
            switch storage {
            case .backendUnavailable, .processFailed: return true
            default: return false
            }
        }
        if let network = error as? URLError {
            return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotFindHost,
                    .cannotConnectToHost, .dnsLookupFailed].contains(network.code)
        }
        return false
    }
    public func save(_ entries: [Entry], onFailure: @escaping @Sendable (CloudLibraryFailure) -> Void = { _ in }) {
        store.save(entries) { onFailure(.queueNotSaved) }
    }
    public func flush() async { await store.flush() }

    public static func restoring(_ entries: [Entry], gameIDs: Set<UUID>) -> [Entry] {
        var remaining = gameIDs
        var tokens = Set<UUID>()
        return entries.filter {
            guard remaining.contains($0.id), $0.token.map({ tokens.insert($0).inserted }) ?? true else { return false }
            remaining.remove($0.id)
            return true
        }
    }
}
