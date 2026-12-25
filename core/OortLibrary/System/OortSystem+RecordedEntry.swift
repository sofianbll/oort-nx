import Foundation

extension OortSystem {
    /// A file or folder as named by a record that outlives a restart. Records of older versions hold only the
    /// device and the inode.
    package struct RecordedEntry: Codable, Equatable, Sendable {
        fileprivate let device: Int64
        fileprivate let inode: UInt64
        fileprivate let type: UInt32?
        fileprivate let birthSeconds: Int?
        fileprivate let birthNanoseconds: Int?

        /// Nil when nothing is there.
        package init?(at url: URL) throws {
            guard let entry = try persistentEntryIdentity(at: url) else { return nil }
            device = entry.device
            inode = entry.inode
            type = entry.type
            birthSeconds = entry.birthSeconds
            birthNanoseconds = entry.birthNanoseconds
        }

        /// Whether `found` can be this entry, whatever its volume's number and the version that recorded it. An inode
        /// alone can name another entry: use this to keep a file, and `RecordedVolumes` to act on one.
        package func mayBe(_ found: RecordedEntry) -> Bool { inode == found.inode }

        fileprivate var identity: PersistentEntryIdentity? {
            guard let type, let birthSeconds, let birthNanoseconds else { return nil }
            return .init(device: device, inode: inode, type: type,
                         birthSeconds: birthSeconds, birthNanoseconds: birthNanoseconds)
        }
    }

    /// A volume's device number can change at each start of the computer, and a record outlives a restart.
    /// An entry is recognised by its type, inode and creation date; entries recorded on one volume must still
    /// share one. Use one value for all the entries of a record.
    package struct RecordedVolumes {
        private var devices: [Int64: Int64] = [:] // recorded, then found

        package init() {}

        mutating func matches(_ found: PersistentEntryIdentity?, _ recorded: PersistentEntryIdentity) -> Bool {
            guard let found, found.type == recorded.type, found.inode == recorded.inode,
                  found.birthSeconds == recorded.birthSeconds,
                  found.birthNanoseconds == recorded.birthNanoseconds else { return false }
            // Without a creation date, an inode number alone could name another volume's entry.
            if recorded.birthSeconds == 0 && recorded.birthNanoseconds == 0 { return found.device == recorded.device }
            if let device = devices[recorded.device] { return found.device == device }
            devices[recorded.device] = found.device
            return true
        }

        /// Nothing recorded matches nothing found. An older record still needs its device number.
        package mutating func matches(_ found: RecordedEntry?, _ recorded: RecordedEntry?) -> Bool {
            guard let found, let recorded else { return found == nil && recorded == nil }
            guard let now = found.identity, let before = recorded.identity else {
                return found.device == recorded.device && found.inode == recorded.inode
            }
            return matches(now, before)
        }
    }
}
