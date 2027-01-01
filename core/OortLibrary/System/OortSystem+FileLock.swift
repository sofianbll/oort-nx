import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension OortSystem {
    package struct FileLockBusy: Error {}

    /// Keeps another launcher from preparing the same profile at the same time.
    final class DirectoryLease: @unchecked Sendable {
        #if os(Windows)
        private let handle: HANDLE

        init(_ url: URL, ownerOnly: Bool = false, privateMode: Bool = true) throws {
            guard let entry = try persistentEntryIdentity(at: url), entry.isDirectory else { throw POSIXError(.ENOTDIR) }
            if ownerOnly { try Self.verifyOwner(url) }
            // Do not create anything in the original profile being copied.
            let home = FileManager.default.temporaryDirectory.appendingPathComponent("oort-profile-leases", isDirectory: true)
            try ensureDirectory(home)
            let file = home.appendingPathComponent("\(entry.device)-\(entry.inode).lock")
            handle = try withWindowsParents(of: file) { path in
                let raw = path.withCString(encodedAs: UTF16.self) {
                    CreateFileW($0, GENERIC_READ | DWORD(bitPattern: GENERIC_WRITE), 0, nil, DWORD(OPEN_ALWAYS),
                                DWORD(FILE_FLAG_OPEN_REPARSE_POINT), nil)
                }
                guard let raw, raw != INVALID_HANDLE_VALUE else {
                    let error = windowsError()
                    if error.code == .EAGAIN { throw FileLockBusy() }
                    throw error
                }
                var info = BY_HANDLE_FILE_INFORMATION()
                guard GetFileInformationByHandle(raw, &info), GetFileType(raw) == FILE_TYPE_DISK,
                      info.dwFileAttributes & DWORD(FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) == 0 else {
                    CloseHandle(raw)
                    throw POSIXError(.EINVAL)
                }
                return raw
            }
        }

        static func verifyOwner(_ url: URL) throws {
            try withWindowsParents(of: url) { path in
                let raw = path.withCString(encodedAs: UTF16.self) {
                    CreateFileW($0, DWORD(READ_CONTROL), DWORD(FILE_SHARE_READ), nil, DWORD(OPEN_EXISTING),
                                DWORD(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT), nil)
                }
                guard let raw, raw != INVALID_HANDLE_VALUE else { throw windowsError() }
                defer { CloseHandle(raw) }
                var file = BY_HANDLE_FILE_INFORMATION()
                guard GetFileInformationByHandle(raw, &file),
                      file.dwFileAttributes & DWORD(FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)
                        == DWORD(FILE_ATTRIBUTE_DIRECTORY) else { throw POSIXError(.ENOTDIR) }
                var owner: PSID?, security: PSECURITY_DESCRIPTOR?
                let result = GetSecurityInfo(raw, SE_FILE_OBJECT, DWORD(OWNER_SECURITY_INFORMATION), &owner,
                                             nil, nil, nil, &security)
                defer { if let security { LocalFree(security) } }
                guard result == DWORD(ERROR_SUCCESS), let owner else { throw windowsError(result) }
                try withWindowsUserSID { user in
                    guard EqualSid(owner, user) else { throw POSIXError(.EACCES) }
                }
            }
        }

        func claimPrivateChild(_ name: String, in root: URL) throws -> DirectoryLease {
            try DirectoryLease(root.appendingPathComponent(name, isDirectory: true), ownerOnly: true)
        }

        deinit { CloseHandle(handle) }
        #else
        private let fd: Int32

        convenience init(_ url: URL, ownerOnly: Bool = false, privateMode: Bool = true) throws {
            try self.init(open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC),
                          ownerOnly: ownerOnly, privateMode: privateMode)
        }

        private init(_ opened: Int32, ownerOnly: Bool, privateMode: Bool = true) throws {
            guard opened >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            if ownerOnly {
                var info = stat()
                guard fstat(opened, &info) == 0, info.st_uid == geteuid(), !privateMode || info.st_mode & 0o777 == 0o700 else {
                    close(opened)
                    throw POSIXError(.EACCES)
                }
            }
            if flock(opened, LOCK_EX | LOCK_NB) != 0 {
                let failure = errno
                close(opened)
                if failure == EWOULDBLOCK { throw FileLockBusy() }
                throw POSIXError(POSIXErrorCode(rawValue: failure) ?? .EIO)
            }
            fd = opened
        }

        func claimPrivateChild(_ name: String, in root: URL) throws -> DirectoryLease {
            try DirectoryLease(openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC), ownerOnly: true)
        }

        deinit { close(fd) }
        #endif
    }

    #if os(Windows)
    static func withWindowsUserSID<T>(_ body: (PSID) throws -> T) throws -> T {
        var token: HANDLE?
        guard OpenProcessToken(GetCurrentProcess(), DWORD(TOKEN_QUERY), &token), let token else { throw windowsError() }
        defer { CloseHandle(token) }
        var length: DWORD = 0
        _ = GetTokenInformation(token, TokenUser, nil, 0, &length)
        guard length > 0 else { throw windowsError() }
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(length), alignment: MemoryLayout<TOKEN_USER>.alignment)
        defer { buffer.deallocate() }
        guard GetTokenInformation(token, TokenUser, buffer, length, &length) else { throw windowsError() }
        let sid: PSID? = buffer.load(as: TOKEN_USER.self).User.Sid
        guard let sid else { throw POSIXError(.EINVAL) }
        return try body(sid)
    }
    #endif

    /// Exclusive until `body` returns or the process dies. The lock is an empty same-folder file, never a symlink.
    package static func withFileLock<T>(at url: URL, wait: Bool = true, _ body: () throws -> T) throws -> T {
        #if os(Windows)
        return try withWindowsParents(of: url) { path in
            let lock = path.withCString(encodedAs: UTF16.self) {
                CreateFileW($0, GENERIC_READ | DWORD(bitPattern: GENERIC_WRITE), DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE), nil,
                            DWORD(OPEN_ALWAYS), DWORD(FILE_FLAG_OPEN_REPARSE_POINT), nil)
            }
            guard let lock, lock != INVALID_HANDLE_VALUE else { throw windowsError() }
            defer { CloseHandle(lock) }
            var info = BY_HANDLE_FILE_INFORMATION()
            guard GetFileInformationByHandle(lock, &info), GetFileType(lock) == FILE_TYPE_DISK,
                  info.dwFileAttributes & DWORD(FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT) == 0 else {
                throw POSIXError(.EINVAL)
            }
            var range = OVERLAPPED()
            let flags = LOCKFILE_EXCLUSIVE_LOCK | (wait ? 0 : LOCKFILE_FAIL_IMMEDIATELY)
            guard LockFileEx(lock, DWORD(flags), 0, 1, 0, &range) else {
                let error = windowsError()
                if !wait && error.code == .EAGAIN { throw FileLockBusy() }
                throw error
            }
            defer { UnlockFileEx(lock, 0, 1, 0, &range) }
            return try body()
        }
        #else
        let fd = url.path.withCString {
            #if canImport(Darwin)
            Darwin.open($0, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
            #elseif canImport(Glibc)
            Glibc.open($0, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
            #else
            Musl.open($0, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
            #endif
        }
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard try observeDescriptor(fd).kind == .regular else { throw POSIXError(.EINVAL) }
        while flock(fd, LOCK_EX | (wait ? 0 : LOCK_NB)) != 0 {
            if !wait && errno == EWOULDBLOCK { throw FileLockBusy() }
            guard errno == EINTR else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        }
        defer { _ = flock(fd, LOCK_UN) }
        return try body()
        #endif
    }
}
