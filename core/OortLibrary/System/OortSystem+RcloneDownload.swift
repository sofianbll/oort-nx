import Foundation
#if os(Windows)
import WinSDK
#endif

extension OortSystem {
    static var commandPathSeparator: Character {
        #if os(Windows)
        ";"
        #else
        ":"
        #endif
    }

    #if os(Windows)
    static func windowsSystemTool(_ name: String) throws -> URL {
        var path = [WCHAR](repeating: 0, count: Int(MAX_PATH))
        let count = path.withUnsafeMutableBufferPointer { GetSystemDirectoryW($0.baseAddress, UINT($0.count)) }
        guard count > 0, Int(count) < path.count else { throw POSIXError(.ENOENT) }
        return URL(fileURLWithPath: String(decoding: path.prefix(Int(count)), as: UTF16.self), isDirectory: true)
            .appendingPathComponent(name)
    }
    #endif

    static var managedRcloneName: String {
        #if os(Windows)
        "rclone.exe"
        #else
        "rclone"
        #endif
    }

    /// The caller has checked the ZIP digest. Stream only the named member; never extract archive paths to disk.
    static func readRcloneArchiveMember(_ member: String, from archive: URL, into output: FileHandle) async throws -> Bool {
        let runner = SystemCommandRunner()
        #if os(Windows)
        // -n excludes descendants. Do not use --fast-read: later matches must not be silently ignored.
        let result = try await runner.runCancellable(windowsSystemTool("tar.exe"),
            ["-xOnf", windowsPath(archive), "--", member], environment: [:], output: output)
        #else
        let result = try await runner.runCancellable(URL(fileURLWithPath: "/usr/bin/unzip"),
            ["-p", archive.path, member], environment: [:], output: output)
        if result.status == 50 { throw POSIXError(.ENOSPC) } // Info-ZIP: disk full.
        #endif
        return result.status == 0
    }
}
