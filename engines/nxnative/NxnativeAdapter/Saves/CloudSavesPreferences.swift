import Foundation
import OortLibrary

/// Writes the library's cloud saves folder into each game's preferences domain,
/// the key nxnative's Mac launcher reads at every start (docs/frontends.md).
public struct CloudSavesPreferences {
    /// Sets (`nil` removes) `cloudSaves.folder` in one domain.
    public var write: (_ path: String?, _ domain: String) throws -> Void
    public var fileManager: FileManager
    public var home: URL

    public init(write: @escaping (_ path: String?, _ domain: String) throws -> Void = CloudSavesPreferences.systemWrite,
                fileManager: FileManager = .default,
                home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.write = write
        self.fileManager = fileManager
        self.home = home
    }

    public static func systemWrite(_ path: String?, _ domain: String) throws {
        let app = domain as CFString
        let key = CloudSaves.preferenceKey as CFString
        CFPreferencesSetAppValue(key, path as CFString?, app)
        // Check the same effective preference that the game will read.
        guard CFPreferencesAppSynchronize(app), CFPreferencesCopyAppValue(key, app) as? String == path else {
            throw Failure.preferencesUnavailable
        }
    }

    public enum Failure: LocalizedError, Equatable {
        case iCloudDriveOff
        case folderUnavailable(String)
        case preferencesUnavailable

        public var errorDescription: String? {
            switch self {
            case .iCloudDriveOff:
                return L10n.text("iCloud Drive is not on for this Mac. Turn it on in System Settings › Apple Account › iCloud, or choose a folder.")
            case .folderUnavailable(let path):
                return L10n.format("Could not use %@ for cloud saves.", [String(describing: path)])
            case .preferencesUnavailable:
                return L10n.text("Your changes could not be saved. Try again.")
            }
        }
    }

    /// The folder to write, created when missing. Nil for Off.
    public func prepare(_ choice: CloudSaves) throws -> URL? {
        guard let folder = choice.folderURL(home: home) else { return nil }
        if choice == .iCloudDrive,
           !fileManager.fileExists(atPath: CloudSaves.iCloudDriveRoot(home: home).path) {
            throw Failure.iCloudDriveOff
        }
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            throw Failure.folderUnavailable(folder.path)
        }
        return folder
    }

    /// The whole library's choice changed: every game gets the folder, or loses
    /// the key for Off.
    public func apply(_ choice: CloudSaves, to domains: [String]) throws {
        let path = try prepare(choice)?.path
        for domain in Set(domains) { try write(path, domain) }
    }

    /// Remove any old folder before allowing local fallback. If that write fails, Play must not continue.
    /// A picked folder that is gone is refused, not recreated: it was moved, renamed or unmounted with its saves, and an
    /// empty one in its place would hide them.
    public func applyBeforeLaunch(_ choice: CloudSaves, domain: String) throws {
        let path: String?
        do {
            if case .folder = choice, let folder = choice.folderURL(home: home), !isFolder(folder) {
                throw Failure.folderUnavailable(folder.path)
            }
            path = try prepare(choice)?.path
        } catch {
            try writeBeforeLaunch(nil, domain: domain)
            throw error
        }
        try writeBeforeLaunch(path, domain: domain)
    }

    private func isFolder(_ url: URL) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func writeBeforeLaunch(_ path: String?, domain: String) throws {
        do { try write(path, domain) }
        catch { throw Failure.preferencesUnavailable }
    }
}
