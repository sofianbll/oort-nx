import Foundation
#if os(Windows)
import WinSDK
@testable import OortLibrary
#endif

enum NativeFileFixture {
    static func directoryURLSpelling(_ path: String) -> String {
        #if os(Windows)
        return URL(fileURLWithPath: path, isDirectory: true).absoluteString
        #else
        // Preserve the input spelling in fixtures that compare Unicode scalars.
        return "file://" + path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)! + "/"
        #endif
    }

    static func makeExecutable(at url: URL) throws {
        #if os(Windows)
        try FileManager.default.copyItem(at: OortSystem.windowsSystemTool("where.exe"), to: url)
        #else
        try Data().write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        #endif
    }

    static func setDirectoryListingDenied(_ denied: Bool, at url: URL) throws {
        #if os(Windows)
        guard let systemRoot = ProcessInfo.processInfo.environment.first(where: {
            $0.key.lowercased() == "systemroot"
        })?.value else { throw POSIXError(.ENOENT) }
        let command = Process()
        command.executableURL = URL(fileURLWithPath: systemRoot).appendingPathComponent("System32/icacls.exe")
        // Deny Everyone the right to list this directory, without changing attributes or child permissions.
        let everyone = "*S-1-1-0"
        command.arguments = [OortSystem.windowsPath(url), denied ? "/deny" : "/remove:d",
                             denied ? "\(everyone):(RD)" : everyone]
        try command.run()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { throw POSIXError(.EIO) }
        #else
        try FileManager.default.setAttributes([.posixPermissions: denied ? 0 : 0o700], ofItemAtPath: url.path)
        #endif
    }

    static func makeNonregularFile(at url: URL) throws {
        #if os(Windows)
        // A Windows named pipe cannot occupy an ordinary filesystem path.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        #else
        guard mkfifo(url.path, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        #endif
    }

    static func releaseBlockedReader(at url: URL) {
        #if !os(Windows)
        let writer = open(url.path, O_WRONLY | O_NONBLOCK)
        if writer >= 0 { close(writer) }
        #endif
    }

    static func withDirectoryLink(at url: URL, to target: URL, _ body: () throws -> Void) throws {
        #if os(Windows)
        let shell = ProcessInfo.processInfo.environment.first { $0.key.lowercased() == "comspec" }?.value ?? "C:\\Windows\\System32\\cmd.exe"
        let command = Process()
        command.executableURL = URL(fileURLWithPath: shell)
        let link = OortSystem.windowsPath(url)
        command.arguments = ["/d", "/c", "mklink", "/j", link, OortSystem.windowsPath(target)]
        try command.run()
        command.waitUntilExit()
        guard command.terminationStatus == 0 else { throw POSIXError(.EIO) }
        defer { _ = link.withCString(encodedAs: UTF16.self) { RemoveDirectoryW($0) } }
        #else
        try FileManager.default.createSymbolicLink(at: url, withDestinationURL: target)
        defer { try? FileManager.default.removeItem(at: url) }
        #endif
        try body()
    }

    static func testUnsupportedCopy(at url: URL, _ assertRejected: () throws -> Void) throws {
        #if os(Windows)
        let files = FileManager.default
        let target = files.temporaryDirectory.appendingPathComponent("junction-target-\(UUID())", isDirectory: true)
        try files.createDirectory(at: target, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: target) }
        try withDirectoryLink(at: url, to: target, assertRejected)
        #else
        try makeNonregularFile(at: url)
        defer { _ = unlink(url.path) }
        try assertRejected()
        #endif
    }
}
