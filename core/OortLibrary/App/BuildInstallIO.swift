import Foundation

public enum BuildInstallError: Error, LocalizedError {
    case invalidApp(String)
    case replaceFailed(String)
    public var errorDescription: String? {
        switch self {
        case .invalidApp(let p): return L10n.format("The built app is invalid: %@", [String(describing: p)])
        case .replaceFailed(let m): return L10n.format("Could not replace the app: %@", [String(describing: m)])
        }
    }
}

/// Filesystem boundary for failure and cross-volume tests. Public: the engine adapter and the Mac app's update both
/// install through it.
public struct BuildInstallIO {
    public init() {}
    public var sameVolume: (URL, URL) throws -> Bool = { source, parent in
        guard let sourceInfo = try? OortSystem.observeFile(at: source, followingLinks: true),
              let parentInfo = try? OortSystem.observeFile(at: parent, followingLinks: true) else {
            throw BuildInstallError.replaceFailed("Could not inspect the destination volume.")
        }
        return sourceInfo.volume == parentInfo.volume
    }
    public var publish: (URL, URL, Bool) throws -> Void = { source, destination, replacing in
        do { try OortSystem.renameEntry(source, destination, mode: replacing ? .swap : .noReplace) }
        catch { throw BuildInstallError.replaceFailed(error.localizedDescription) }
    }
    public var afterPublish: () throws -> Void = {}
}
