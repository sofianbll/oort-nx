import Darwin
import Foundation

package enum SaveStoreLock {
    package enum Observation: Equatable {
        case notBlocking, cloudSend, inUse
    }

    package static func observe(titleID: String, app: URL, profile: SaveLocation?) -> Observation {
        let environment = NSWorkspaceLauncher.inheritedGameEnvironment()
        let home = URL(fileURLWithPath: environment["HOME"] ?? FileManager.default.homeDirectoryForCurrentUser.path)
        do {
            let location = try profile ?? SaveLocation.defaultLocation(titleID: titleID, home: home)
            let observation = observe(at: location)
            guard observation != .notBlocking else { return .notBlocking }
            if let info = ImportService.info(at: app), (info["DMTitleID"] as? String) != location.titleID { return .notBlocking }
            // A custom or unreadable DM_SAVE must not be mistaken for the default save.
            if profile == nil {
                _ = try SaveLocation.inspect(titleID: titleID, appURL: app, home: home, environment: environment,
                                             gameCloudFolder: nil, libraryCloudFolder: nil)
            }
            return observation
        } catch { return .notBlocking }
    }

    static func observe(at location: SaveLocation) -> Observation {
        // The device save shares the first account's lock; other users have their own.
        let stores: [SaveSlot] = [.account, .user2, .user3, .user4, .user5, .user6, .user7, .user8]
        var observation: Observation = .notBlocking
        for slot in stores {
            let lock = location.root.appendingPathComponent(slot.fileName + ".lock")
            guard isHeld(lock) == true else { continue }
            let send = location.root.appendingPathComponent(slot.fileName + ".send.lock")
            switch isHeld(send) {
            case false?: return .inUse
            case true?: observation = .cloudSend
            case nil: break
            }
        }
        return observation
    }

    /// Ask about the exclusive flock without taking one. Missing is free; other unknowns leave Play to the engine.
    private static func isHeld(_ file: URL) -> Bool? {
        let fd = open(file.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else { return errno == ENOENT ? false : nil }
        defer { close(fd) }
        var node = stat()
        var volume = statfs()
        guard fstat(fd, &node) == 0, node.st_mode & S_IFMT == S_IFREG,
              fstatfs(fd, &volume) == 0, volume.f_flags & UInt32(MNT_LOCAL) != 0
        else { return nil }
        var query = flock()
        query.l_type = Int16(F_RDLCK)
        query.l_whence = Int16(SEEK_SET)
        guard fcntl(fd, F_GETLK, &query) == 0 else { return nil }
        return query.l_type == Int16(F_WRLCK)
    }
}
