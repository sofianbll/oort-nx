import Foundation
#if os(Windows)
import WinSDK
import ucrt
#elseif canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

extension OortSystem {
    package enum FileKind: Equatable, Sendable { case regular, directory, link, other }

    package struct FileObservation: Equatable, Sendable {
        package let kind: FileKind
        let volume: UInt64
        let fileID: UInt64
        let size: Int64
        let modified: FileTime
        let changed: FileTime
    }

    struct DirectoryListing {
        let names: [String]
        let complete: Bool
        let observation: FileObservation
    }

    static func withCheckedParents<T>(of url: URL, _ body: () throws -> T) throws -> T {
        #if os(Windows)
        try withWindowsParents(of: url) { _ in try body() }
        #else
        try body()
        #endif
    }

    static func makePrivateDirectory(_ url: URL, allowingExisting: Bool = false) throws {
        do {
            #if os(Windows)
            try withWindowsParents(of: url) { path in
                guard path.withCString(encodedAs: UTF16.self, { CreateDirectoryW($0, nil) }) else { throw windowsError() }
            }
            #else
            guard mkdir(url.path, 0o700) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            #endif
        } catch let error as POSIXError where allowingExisting && error.code == .EEXIST {
            guard try observeFile(at: url)?.kind == .directory else { throw POSIXError(.ENOTDIR) }
        }
    }

    /// Create a new scratch directory whose descendants inherit access for its owner and the system only.
    static func makeCredentialDirectory(_ url: URL) throws {
        #if os(Windows)
        try withWindowsParents(of: url) { path in
            let owner = try withWindowsUserSID { user -> String in
                var text: PWSTR?
                guard ConvertSidToStringSidW(user, &text), let text else { throw windowsError() }
                defer { LocalFree(text) }
                return String(decodingCString: text, as: UTF16.self)
            }
            var descriptor: PSECURITY_DESCRIPTOR?
            // The default owner of an elevated process can be the Administrators group.
            let valid = "O:\(owner)D:P(A;OICI;FA;;;\(owner))(A;OICI;FA;;;SY)".withCString(encodedAs: UTF16.self) {
                ConvertStringSecurityDescriptorToSecurityDescriptorW($0, DWORD(SDDL_REVISION_1), &descriptor, nil)
            }
            guard valid, let descriptor else { throw windowsError() }
            defer { LocalFree(descriptor) }
            var security = SECURITY_ATTRIBUTES()
            security.nLength = DWORD(MemoryLayout<SECURITY_ATTRIBUTES>.size)
            security.lpSecurityDescriptor = descriptor
            guard path.withCString(encodedAs: UTF16.self, { CreateDirectoryW($0, &security) }) else { throw windowsError() }
        }
        #else
        try makePrivateDirectory(url)
        #endif
    }

    static func temporaryPrivateDirectory(in parent: URL, prefix: String) throws -> URL {
        #if os(Windows)
        let url = parent.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try makePrivateDirectory(url)
        return url
        #else
        var template = parent.appendingPathComponent(prefix + "XXXXXX").path.utf8CString
        return try template.withUnsafeMutableBufferPointer { buffer in
            guard let path = mkdtemp(buffer.baseAddress!) else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return URL(fileURLWithPath: String(cString: path), isDirectory: true)
        }
        #endif
    }

    static func synchronizeDirectory(_ url: URL) throws {
        #if os(Windows)
        // Publication flushes the staged file and uses a write-through rename. Win32 has no directory fsync.
        guard try observeFile(at: url)?.kind == .directory else { throw POSIXError(.ENOTDIR) }
        #else
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        guard fsync(fd) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #endif
    }

    static func publishFile(_ staged: URL, at destination: URL, replacing: Bool) throws {
        #if os(Windows)
        try renameEntry(staged, destination, mode: replacing ? .replace : .noReplace)
        #else
        if replacing { try renameEntry(staged, destination, mode: .replace) }
        else { try linkFile(staged, to: destination) }
        #endif
    }

    static func linkFile(_ url: URL, to destination: URL) throws {
        #if os(Windows)
        try withWindowsParents(of: url) { source in
            try withWindowsParents(of: destination) { target in
                let linked = source.withCString(encodedAs: UTF16.self) { existing in
                    target.withCString(encodedAs: UTF16.self) { CreateHardLinkW($0, existing, nil) }
                }
                guard linked else { throw windowsError() }
            }
        }
        #else
        guard link(url.path, destination.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #endif
    }

    static func canonicalLocalFile(_ url: URL, directory: Bool) -> URL? {
        guard url.isFileURL, (url.host(percentEncoded: false) ?? "").isEmpty else { return nil }
        #if os(Windows)
        guard let entry = try? observeFile(at: url), entry.kind != .link else { return nil }
        return url.standardizedFileURL
        #else
        guard let path = realpath(url.path, nil) else { return nil }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: directory)
        #endif
    }

    static func portableLinkTarget(_ url: URL, files: FileManager) throws -> String {
        #if os(Windows)
        let handle = try openObservation(url, access: DWORD(FILE_READ_ATTRIBUTES))
        defer { CloseHandle(handle) }
        var info = FILE_ATTRIBUTE_TAG_INFO()
        guard GetFileInformationByHandleEx(handle, FileAttributeTagInfo, &info, DWORD(MemoryLayout.size(ofValue: info))),
              info.ReparseTag == DWORD(truncatingIfNeeded: IO_REPARSE_TAG_SYMLINK) else { throw LibraryMove.Failure.unsafeFile }
        #endif
        return try files.destinationOfSymbolicLink(atPath: url.path)
    }

    static func absoluteFilePath(_ path: String) -> URL? {
        #if os(Windows)
        let name = path.replacingOccurrences(of: "\\", with: "/")
        let native = name.first == "/" && name.dropFirst(2).first == ":" ? String(name.dropFirst()) : name
        let drive = Array(native.utf8.prefix(3))
        let local = drive.count == 3 && ((65...90).contains(drive[0]) || (97...122).contains(drive[0]))
            && drive[1] == 58 && drive[2] == 47
        let unc = native.hasPrefix("//") && !native.hasPrefix("//./") && !native.hasPrefix("//?/")
        guard !native.utf16.contains(0), local || unc else { return nil }
        return URL(fileURLWithPath: native)
        #else
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
        #endif
    }

    /// The removal journal uses these field names and numeric file types even off Unix.
    struct PersistentEntryIdentity: Codable, Hashable {
        let device: Int64
        let inode: UInt64
        let type: UInt32
        let birthSeconds: Int
        let birthNanoseconds: Int
        var isDirectory: Bool { type == 0o040000 }
    }

    static func persistentEntryIdentity(at url: URL) throws -> PersistentEntryIdentity? {
        #if os(Windows)
        do {
            let handle = try openObservation(url, access: DWORD(FILE_READ_ATTRIBUTES))
            defer { CloseHandle(handle) }
            var info = BY_HANDLE_FILE_INFORMATION()
            guard GetFileInformationByHandle(handle, &info) else { throw windowsError() }
            let attributes = info.dwFileAttributes
            let type: UInt32
            if attributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) != 0 { type = 0o120000 }
            else if attributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0 { type = 0o040000 }
            else if GetFileType(handle) == FILE_TYPE_DISK { type = 0o100000 }
            else { throw POSIXError(.EINVAL) }
            let birth = windowsFileTime(Int64(info.ftCreationTime.dwHighDateTime) << 32 | Int64(info.ftCreationTime.dwLowDateTime))
            return .init(device: Int64(info.dwVolumeSerialNumber),
                         inode: UInt64(info.nFileIndexHigh) << 32 | UInt64(info.nFileIndexLow), type: type,
                         birthSeconds: birth.seconds, birthNanoseconds: birth.nanoseconds)
        } catch let error as POSIXError where error.code == .ENOENT { return nil }
        #else
        var info = stat()
        if lstat(url.path, &info) != 0 {
            if errno == ENOENT { return nil }
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let birth = born(info, at: url.path)
        return .init(device: Int64(truncatingIfNeeded: info.st_dev), inode: UInt64(truncatingIfNeeded: info.st_ino),
                     type: UInt32(info.st_mode & mode_t(S_IFMT)),
                     birthSeconds: birth?.seconds ?? 0, birthNanoseconds: birth?.nanoseconds ?? 0)
        #endif
    }

    static func removeEmptyDirectory(_ url: URL) -> Bool {
        #if os(Windows)
        return (try? withWindowsParents(of: url) { path in
            if try observeFile(at: url)?.kind != .directory { return false }
            return path.withCString(encodedAs: UTF16.self) { RemoveDirectoryW($0) }
        }) ?? false
        #else
        return rmdir(url.path) == 0
        #endif
    }

    static func restrictDirectoryToOwner(_ url: URL) throws {
        #if os(Windows)
        // The application data folder supplies the ACL; don't set a POSIX mode through Foundation.
        guard try observeFile(at: url)?.kind == .directory else { throw InstallationFileReadError.unsafeFile }
        #else
        let fd = open(url.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(fd) }
        var status = stat()
        guard fstat(fd, &status) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard status.st_uid == geteuid() else { throw InstallationFileReadError.unsafeFile }
        if status.st_mode & 0o7777 != 0o700, fchmod(fd, 0o700) != 0 {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        #endif
    }

    static func removeFile(_ url: URL) throws {
        #if os(Windows)
        try withWindowsParents(of: url) { path in
            guard path.withCString(encodedAs: UTF16.self, { DeleteFileW($0) }) else { throw windowsError() }
        }
        #else
        guard unlink(url.path) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #endif
    }

    package static func ensureDirectory(_ url: URL, files: FileManager = .default) throws {
        #if os(Windows)
        if let found = try observeFile(at: url) {
            guard found.kind == .directory else { throw POSIXError(.ENOTDIR) }
            return
        }
        let parent = url.deletingLastPathComponent()
        guard parent != url else { throw POSIXError(.ENOENT) }
        try ensureDirectory(parent, files: files)
        try withWindowsParents(of: url) { path in
            if !path.withCString(encodedAs: UTF16.self, { CreateDirectoryW($0, nil) }) {
                let error = windowsError()
                guard error.code == .EEXIST else { throw error }
            }
            guard try observeFile(at: url)?.kind == .directory else { throw POSIXError(.ENOTDIR) }
        }
        #else
        try files.createDirectory(at: url, withIntermediateDirectories: true)
        #endif
    }

    #if os(Windows)
    /// Foundation's file URL path may start with `/C:`. Win32 needs the drive prefix, or a UNC path.
    static func windowsPath(_ url: URL) -> String {
        let path = url.path.replacingOccurrences(of: "/", with: "\\")
        if let host = url.host, !host.isEmpty, host != "localhost" { return "\\\\" + host + path }
        if path.first == "\\", path.dropFirst(2).first == ":" { return String(path.dropFirst()) }
        return path
    }

    static func windowsError(_ code: DWORD = GetLastError()) -> POSIXError {
        switch code {
        case DWORD(ERROR_FILE_NOT_FOUND), DWORD(ERROR_PATH_NOT_FOUND): POSIXError(.ENOENT)
        case DWORD(ERROR_ACCESS_DENIED): POSIXError(.EACCES)
        case DWORD(ERROR_ALREADY_EXISTS), DWORD(ERROR_FILE_EXISTS): POSIXError(.EEXIST)
        case DWORD(ERROR_LOCK_VIOLATION), DWORD(ERROR_SHARING_VIOLATION): POSIXError(.EAGAIN)
        case DWORD(ERROR_DISK_FULL), DWORD(ERROR_HANDLE_DISK_FULL): POSIXError(.ENOSPC)
        default: POSIXError(.EIO)
        }
    }

    /// Keep the checked ancestors open without delete sharing; a junction must not redirect an edit or a scan.
    static func withWindowsParents<T>(of url: URL, _ body: (String) throws -> T) throws -> T {
        let path = windowsPath(url)
        let segments = path.split(separator: "\\").map(String.init)
        let root: String, names: ArraySlice<String>
        if path.hasPrefix("\\\\"), segments.count >= 2,
           !segments[0].isEmpty, ![".", "?", ".."].contains(segments[0]) {
            root = "\\\\" + segments[0...1].joined(separator: "\\") + "\\"
            names = segments.dropFirst(2)
        } else if let drive = segments.first, drive.count == 2, drive.last == ":", path.hasPrefix(drive + "\\"),
                  drive.first?.isASCII == true, drive.first?.isLetter == true {
            root = drive + "\\"
            names = segments.dropFirst()
        } else {
            throw POSIXError(.EINVAL)
        }
        guard url.isFileURL, !path.utf16.contains(0), names.allSatisfy({ name in
            !name.hasSuffix(".") && !name.hasSuffix(" ") &&
            !name.unicodeScalars.contains { $0.value < 32 || "<>:\"|?*".unicodeScalars.contains($0) }
        }) else {
            throw POSIXError(.EINVAL)
        }
        var prefix = root
        var held: [HANDLE] = []
        defer { for handle in held.reversed() { CloseHandle(handle) } }
        for name in names.dropLast() {
            prefix += name
            let handle = prefix.withCString(encodedAs: UTF16.self) {
                CreateFileW($0, DWORD(FILE_READ_ATTRIBUTES), DWORD(FILE_SHARE_READ), nil, DWORD(OPEN_EXISTING),
                            DWORD(FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT), nil)
            }
            guard let handle, handle != INVALID_HANDLE_VALUE else { throw windowsError() }
            held.append(handle)
            guard try observation(handle).kind == .directory else { throw POSIXError(.ENOTDIR) }
            prefix += "\\"
        }
        return try body(path)
    }

    private static func observation(_ handle: HANDLE) throws -> FileObservation {
        var info = BY_HANDLE_FILE_INFORMATION()
        guard GetFileInformationByHandle(handle, &info) else { throw windowsError() }
        var times = FILE_BASIC_INFO()
        guard GetFileInformationByHandleEx(handle, FileBasicInfo, &times, DWORD(MemoryLayout<FILE_BASIC_INFO>.size)) else {
            throw windowsError()
        }
        let kind: FileKind
        if info.dwFileAttributes & DWORD(FILE_ATTRIBUTE_REPARSE_POINT) != 0 { kind = .link }
        else if info.dwFileAttributes & DWORD(FILE_ATTRIBUTE_DIRECTORY) != 0 { kind = .directory }
        else { kind = GetFileType(handle) == FILE_TYPE_DISK ? .regular : .other }
        return .init(kind: kind, volume: UInt64(info.dwVolumeSerialNumber),
                     fileID: UInt64(info.nFileIndexHigh) << 32 | UInt64(info.nFileIndexLow),
                     size: Int64(bitPattern: UInt64(info.nFileSizeHigh) << 32 | UInt64(info.nFileSizeLow)),
                     modified: windowsFileTime(times.LastWriteTime.QuadPart),
                     changed: windowsFileTime(times.ChangeTime.QuadPart))
    }

    private static func windowsFileTime(_ ticks: Int64) -> FileTime {
        let sinceEpoch = ticks - 116_444_736_000_000_000
        let remainder = sinceEpoch % 10_000_000
        return .init(seconds: Int(sinceEpoch / 10_000_000) - (remainder < 0 ? 1 : 0),
                     nanoseconds: Int((remainder < 0 ? remainder + 10_000_000 : remainder) * 100))
    }

    private static func openObservation(_ url: URL, access: DWORD, followingLinks: Bool = false,
                                        share: DWORD = DWORD(FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE)) throws -> HANDLE {
        let flags = FILE_FLAG_BACKUP_SEMANTICS | (followingLinks ? 0 : FILE_FLAG_OPEN_REPARSE_POINT)
        func openPath(_ path: String) throws -> HANDLE {
            let handle = path.withCString(encodedAs: UTF16.self) {
                CreateFileW($0, access, share, nil, DWORD(OPEN_EXISTING), DWORD(flags), nil)
            }
            guard let handle, handle != INVALID_HANDLE_VALUE else { throw windowsError() }
            return handle
        }
        if followingLinks { return try openPath(windowsPath(url)) }
        return try withWindowsParents(of: url, openPath)
    }

    private static func preserveWindowsDACL(from original: URL, on staged: URL) throws {
        let source = try openObservation(original, access: DWORD(READ_CONTROL) | DWORD(FILE_READ_ATTRIBUTES))
        defer { CloseHandle(source) }
        let target = try openObservation(staged, access: DWORD(WRITE_DAC) | DWORD(FILE_READ_ATTRIBUTES))
        defer { CloseHandle(target) }
        guard try observation(source).kind == .regular, try observation(target).kind == .regular else {
            throw POSIXError(.EINVAL)
        }
        var acl: PACL?, descriptor: PSECURITY_DESCRIPTOR?
        let read = GetSecurityInfo(source, SE_FILE_OBJECT, DWORD(DACL_SECURITY_INFORMATION), nil, nil, &acl, nil, &descriptor)
        defer { if let descriptor { LocalFree(descriptor) } }
        guard read == DWORD(ERROR_SUCCESS) else { throw windowsError(read) }
        // Never pass a null ACL: SetSecurityInfo would grant everyone full access.
        guard let acl, let descriptor else { throw POSIXError(.EACCES) }
        var control: SECURITY_DESCRIPTOR_CONTROL = 0
        var revision: DWORD = 0
        guard GetSecurityDescriptorControl(descriptor, &control, &revision) else { throw windowsError() }
        let protection = control & SECURITY_DESCRIPTOR_CONTROL(SE_DACL_PROTECTED) != 0
            ? DWORD(truncatingIfNeeded: PROTECTED_DACL_SECURITY_INFORMATION)
            : DWORD(truncatingIfNeeded: UNPROTECTED_DACL_SECURITY_INFORMATION)
        let written = SetSecurityInfo(target, SE_FILE_OBJECT, DWORD(DACL_SECURITY_INFORMATION) | protection, nil, nil, acl, nil)
        guard written == DWORD(ERROR_SUCCESS) else { throw windowsError(written) }
    }

    package static func observeFile(at url: URL, followingLinks: Bool = false) throws -> FileObservation? {
        do {
            let handle = try openObservation(url, access: DWORD(FILE_READ_ATTRIBUTES), followingLinks: followingLinks)
            defer { CloseHandle(handle) }
            return try observation(handle)
        } catch let error as POSIXError where error.code == .ENOENT { return nil }
    }

    static func observeFile(_ file: FileHandle) throws -> FileObservation {
        try observation(file._handle)
    }

    static func openReadOnlyNoFollow(_ url: URL) throws -> FileHandle {
        let handle = try openObservation(url, access: GENERIC_READ)
        do {
            guard try observation(handle).kind == .regular else { throw POSIXError(.EINVAL) }
            return try ownFileHandle(handle, flags: _O_RDONLY)
        } catch {
            CloseHandle(handle)
            throw error
        }
    }

    static func ownFileHandle(_ handle: HANDLE, flags: Int32) throws -> FileHandle {
        let fd = _open_osfhandle(Int(bitPattern: handle), flags | _O_BINARY | _O_NOINHERIT)
        guard fd >= 0 else { throw POSIXError(.EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func createPrivateFile(_ url: URL) throws -> FileHandle {
        try withWindowsParents(of: url) { path in
            let raw = path.withCString(encodedAs: UTF16.self) {
                CreateFileW($0, DWORD(bitPattern: GENERIC_WRITE), 0, nil, DWORD(CREATE_NEW), DWORD(FILE_ATTRIBUTE_NORMAL), nil)
            }
            guard let raw, raw != INVALID_HANDLE_VALUE else { throw windowsError() }
            do { return try ownFileHandle(raw, flags: _O_WRONLY) }
            catch {
                CloseHandle(raw)
                _ = path.withCString(encodedAs: UTF16.self) { DeleteFileW($0) }
                throw error
            }
        }
    }

    static func listDirectory(_ url: URL, atMost limit: Int, cancelled: () -> Bool) throws -> DirectoryListing {
        try withWindowsParents(of: url) { _ in try listWindowsDirectory(url, atMost: limit, cancelled: cancelled) }
    }

    private static func listWindowsDirectory(_ url: URL, atMost limit: Int,
                                             cancelled: () -> Bool) throws -> DirectoryListing {
        // FindFirstFile takes a path instead of a handle. Keep the directory open without delete sharing while it runs.
        let folder = try openObservation(url, access: DWORD(FILE_READ_ATTRIBUTES), share: DWORD(FILE_SHARE_READ))
        defer { CloseHandle(folder) }
        let before = try observation(folder)
        guard before.kind == .directory else { throw POSIXError(.ENOTDIR) }
        let pattern = windowsPath(url.appendingPathComponent("*"))
        var item = WIN32_FIND_DATAW()
        let search = pattern.withCString(encodedAs: UTF16.self) { FindFirstFileW($0, &item) }
        guard let search, search != INVALID_HANDLE_VALUE else {
            let error = GetLastError()
            guard error == DWORD(ERROR_FILE_NOT_FOUND) else { throw windowsError(error) }
            return .init(names: [], complete: true, observation: before)
        }
        defer { FindClose(search) }
        var names: [String] = []
        repeat {
            if cancelled() { throw CancellationError() }
            let name = withUnsafeBytes(of: &item.cFileName) {
                String(decoding: $0.bindMemory(to: UInt16.self).prefix(while: { $0 != 0 }), as: UTF16.self)
            }
            if name == "." || name == ".." { continue }
            guard names.count < limit else { return .init(names: names, complete: false, observation: before) }
            names.append(name)
        } while FindNextFileW(search, &item)
        let error = GetLastError()
        guard error == DWORD(ERROR_NO_MORE_FILES) else { throw windowsError(error) }
        return .init(names: names, complete: true, observation: before)
    }
    #else
    private static func observation(_ status: stat) -> FileObservation {
        let kind: FileKind
        switch status.st_mode & mode_t(S_IFMT) {
        case mode_t(S_IFREG): kind = .regular
        case mode_t(S_IFDIR): kind = .directory
        case mode_t(S_IFLNK): kind = .link
        default: kind = .other
        }
        return .init(kind: kind, volume: UInt64(truncatingIfNeeded: status.st_dev),
                     fileID: UInt64(truncatingIfNeeded: status.st_ino), size: Int64(status.st_size),
                     modified: modified(status), changed: changed(status))
    }

    package static func observeFile(at url: URL, followingLinks: Bool = false) throws -> FileObservation? {
        var info = stat()
        let result = followingLinks ? stat(url.path, &info) : lstat(url.path, &info)
        if result == 0 { return observation(info) }
        if errno == ENOENT { return nil }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    static func observeDescriptor(_ fd: Int32) throws -> FileObservation {
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return observation(info)
    }

    static func observeFile(_ file: FileHandle) throws -> FileObservation { try observeDescriptor(file.fileDescriptor) }

    static func openReadOnlyNoFollow(_ url: URL) throws -> FileHandle {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func createPrivateFile(_ url: URL) throws -> FileHandle {
        let fd = url.path.withCString {
            #if canImport(Darwin)
            Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            #elseif canImport(Glibc)
            Glibc.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            #else
            Musl.open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            #endif
        }
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func listDirectory(_ url: URL, atMost limit: Int, cancelled: () -> Bool) throws -> DirectoryListing {
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | O_DIRECTORY)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        guard let directory = fdopendir(fd) else {
            let error = errno
            close(fd)
            throw POSIXError(POSIXErrorCode(rawValue: error) ?? .EIO)
        }
        defer { closedir(directory) }
        let before = try observeDescriptor(fd)
        guard before.kind == .directory else { throw POSIXError(.ENOTDIR) }
        var names: [String] = []
        while true {
            if cancelled() { throw CancellationError() }
            errno = 0
            guard let entry = readdir(directory) else {
                guard errno == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
                return .init(names: names, complete: true, observation: before)
            }
            let length = nameLength(entry)
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: UInt8.self, capacity: length) {
                    String(bytes: UnsafeBufferPointer(start: $0, count: length), encoding: .utf8)
                }
            }
            guard let name, !name.isEmpty else { throw InstallationFileReadError.invalidText }
            if name == "." || name == ".." { continue }
            guard names.count < limit else { return .init(names: names, complete: false, observation: before) }
            names.append(name)
        }
    }
    #endif

    /// All callers agree about the meaning of an existing destination. Copy-and-delete is not a rename.
    package static func renameEntry(_ from: URL, _ to: URL, mode: RenameMode) throws {
        #if os(Windows)
        guard mode != .swap else { throw Unsupported(operation: "atomic exchange") }
        try withWindowsParents(of: from) { origin in
            try withWindowsParents(of: to) { target in
                let replaced = mode == .replace ? try observeFile(at: to) : nil
                if let replaced {
                    guard replaced.kind == .regular else { throw POSIXError(.EINVAL) }
                    try preserveWindowsDACL(from: to, on: from)
                    guard try observeFile(at: to) == replaced else { throw InstallationFileReadError.sourceChanged }
                }
                let flags = MOVEFILE_WRITE_THROUGH | (replaced != nil ? MOVEFILE_REPLACE_EXISTING : 0)
                let moved = origin.withCString(encodedAs: UTF16.self) { source in
                    target.withCString(encodedAs: UTF16.self) { MoveFileExW(source, $0, DWORD(flags)) }
                }
                guard moved else { throw windowsError() }
            }
        }
        #else
        guard rename(from.path, to.path, mode) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        #endif
    }
}
