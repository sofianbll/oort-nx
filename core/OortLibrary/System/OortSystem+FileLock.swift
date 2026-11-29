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
    struct FileLockBusy: Error {}

    /// Keeps another launcher from preparing the same profile at the same time.
    final class DirectoryLease: @unchecked Sendable {
        #if os(Windows)
        private let handle: HANDLE

        init(_ url: URL) throws {
            guard let entry = try persistentEntryIdentity(at: url), entry.isDirectory else { throw POSIXError(.ENOTDIR) }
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

        deinit { CloseHandle(handle) }
        #else
        private let fd: Int32

        init(_ url: URL) throws {
            let opened = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard opened >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            if flock(opened, LOCK_EX | LOCK_NB) != 0 {
                let failure = errno
                close(opened)
                if failure == EWOULDBLOCK { throw FileLockBusy() }
                throw POSIXError(POSIXErrorCode(rawValue: failure) ?? .EIO)
            }
            fd = opened
        }

        deinit { close(fd) }
        #endif
    }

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
