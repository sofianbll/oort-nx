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
    enum SoundPackContents {
        case archive(Data), folder([String: Data])
    }

    static func soundPackContents(at url: URL) throws -> SoundPackContents {
        #if os(Windows)
        guard let entry = try? observeFile(at: url) else { throw SoundPackError.unavailable }
        if entry.kind == .directory {
            return try withCheckedParents(of: url.appendingPathComponent(".held")) {
                let listing = try listDirectory(url, atMost: SoundPack.maxFiles, cancelled: { false })
                guard listing.complete else { throw SoundPackError.size }
                var files: [String: Data] = [:], remaining = SoundPack.limit
                for name in listing.names {
                    guard SoundPack.validFile(name), files[name] == nil else { throw SoundPackError.layout }
                    let member = url.appendingPathComponent(name)
                    let bytes = try readSoundPackFile(member, maximum: min(remaining, SoundPack.maxBytes(name)), singleLink: true)
                    files[name] = bytes
                    remaining -= bytes.count
                }
                guard try observeFile(at: url) == listing.observation else { throw SoundPackError.unavailable }
                return .folder(files)
            }
        }
        guard entry.kind == .regular, url.pathExtension.lowercased() == "oortsound" else { throw SoundPackError.layout }
        return .archive(try readSoundPackFile(url, maximum: SoundPack.limit))
        #else
        let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { throw SoundPackError.unavailable }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0 else { throw SoundPackError.unavailable }
        if info.st_mode & S_IFMT == S_IFDIR { return .folder(try readSoundPackFolder(fd)) }
        guard url.pathExtension.lowercased() == "oortsound" else { throw SoundPackError.layout }
        return .archive(try readSoundPackFile(fd, maximum: SoundPack.limit))
        #endif
    }

    #if os(Windows)
    private static func readSoundPackFile(_ url: URL, maximum: Int, singleLink: Bool = false) throws -> Data {
        guard let handle = try? openReadOnlyNoFollow(url) else { throw SoundPackError.layout }
        defer { try? handle.close() }
        var info = BY_HANDLE_FILE_INFORMATION()
        guard GetFileInformationByHandle(handle._handle, &info), !singleLink || info.nNumberOfLinks == 1 else {
            throw SoundPackError.layout
        }
        let size = UInt64(info.nFileSizeHigh) << 32 | UInt64(info.nFileSizeLow)
        guard size <= UInt64(maximum) else { throw SoundPackError.size }
        let bytes = try handle.read(upToCount: Int(size) + 1) ?? Data()
        guard bytes.count == size else { throw SoundPackError.size }
        return bytes
    }
    #else
    private static func readSoundPackFolder(_ fd: Int32) throws -> [String: Data] {
        let copy = dup(fd)
        guard copy >= 0 else { throw SoundPackError.unavailable }
        guard let directory = fdopendir(copy) else {
            close(copy)
            throw SoundPackError.unavailable
        }
        defer { closedir(directory) }
        var files: [String: Data] = [:], remaining = SoundPack.limit
        while true {
            errno = 0
            guard let entry = readdir(directory) else {
                if errno != 0 { throw SoundPackError.unavailable }
                break
            }
            let length = nameLength(entry)
            let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                String(decoding: $0.prefix(length), as: UTF8.self)
            }
            if name == "." || name == ".." { continue }
            guard SoundPack.validFile(name), files[name] == nil else { throw SoundPackError.layout }
            guard files.count < SoundPack.maxFiles else { throw SoundPackError.size }
            var info = stat()
            guard fstatat(fd, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw SoundPackError.layout
            }
            let item = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard item >= 0 else { throw SoundPackError.layout }
            defer { close(item) }
            let data = try readSoundPackFile(item, maximum: min(remaining, SoundPack.maxBytes(name)), singleLink: true)
            remaining -= data.count
            files[name] = data
        }
        return files
    }

    private static func readSoundPackFile(_ fd: Int32, maximum: Int, singleLink: Bool = false) throws -> Data {
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              !singleLink || info.st_nlink == 1 else { throw SoundPackError.layout }
        guard (0...Int64(maximum)).contains(Int64(info.st_size)) else { throw SoundPackError.size }
        var bytes = Data(count: Int(info.st_size) + 1)
        let count = try bytes.withUnsafeMutableBytes { buffer in
            var used = 0
            while used < buffer.count {
                let step = read(fd, buffer.baseAddress!.advanced(by: used), buffer.count - used)
                if step < 0, errno == EINTR { continue }
                guard step >= 0 else { throw SoundPackError.unavailable }
                if step == 0 { break }
                used += step
            }
            return used
        }
        guard count == info.st_size else { throw SoundPackError.size }
        bytes.removeLast()
        return bytes
    }
    #endif
}
