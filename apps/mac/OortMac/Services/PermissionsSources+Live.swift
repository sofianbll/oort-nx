import AppKit
import Darwin
import Foundation
import OortLibrary

/// The sources of Settings → Permissions on a real Mac. Reading a state asks nothing; each ask follows a press.
extension PermissionsSources {
    @MainActor static func live(viewModel: AppViewModel, settings: SettingsEditor) -> PermissionsSources {
        PermissionsSources(
            notificationStatus: { NotificationService.isAvailable ? await NotificationService.shared.status() : .notAsked },
            requestNotifications: { if NotificationService.isAvailable { _ = await NotificationService.shared.authorize() } },
            gameFolders: {
                let choices = settings.store.settings.launcherChoices
                var folders: [PermissionsFolder] = []
                let sources = choices.gameSourcesPath ?? viewModel.porting.gameFilesFolder?.path
                if let sources, !sources.isEmpty, sources != "/" {
                    folders.append(.init(url: URL(fileURLWithPath: sources), isAppsFolder: false))
                }
                if let apps = choices.gameAppsPath ?? viewModel.libraryFolder?.path {
                    folders.append(.init(url: URL(fileURLWithPath: apps), isAppsFolder: true))
                }
                return folders
            },
            access: { await readAccess($0) },
            isRemovable: { isRemovableVolume($0) },
            hasDriveConnection: { viewModel.cloudLibrary.preference.remote != nil },
            readDrivePassword: { await MacKeychainSecretStore.readPassword() },
            open: { NSWorkspace.shared.open($0) })
    }

    /// Opens the folder, which is what makes macOS ask for a protected one or a removable volume. `opendir` can block (a
    /// network volume, a prompt left open): it runs on its own queue, and the model stops waiting after its limit.
    static func readAccess(_ folder: URL) async -> FolderAccess {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                guard let directory = opendir(folder.path) else {
                    continuation.resume(returning: errno == EPERM || errno == EACCES ? .denied : .missing)
                    return
                }
                closedir(directory)
                continuation.resume(returning: .allowed)
            }
        }
    }

    /// A folder on an external disk, a card or a network volume. A path under /Volumes counts when the disk is gone.
    static func isRemovableVolume(_ folder: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIsInternalKey, .volumeIsRemovableKey]
        if let values = try? folder.resourceValues(forKeys: keys), let internalVolume = values.volumeIsInternal { // ignored: a gone folder falls back on its path
            return !internalVolume || values.volumeIsRemovable == true
        }
        return folder.resolvingSymlinksInPath().path.hasPrefix("/Volumes/")
    }
}
