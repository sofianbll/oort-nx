import Foundation
import CryptoKit
import Darwin
import OortLibrary

public enum BuildOutputInstaller {
    private static let installLock = NSLock()

    fileprivate typealias Entry = OortSystem.RecordedEntry

    public struct DestinationExpectation: Codable, Equatable, Sendable {
        fileprivate let identity: Entry?
        static let vacant = Self(identity: nil)

        /// Also after a restart: a waiting build is saved with the library.
        func isStill(at url: URL) -> Bool { matches(entry(url.standardizedFileURL)) }

        /// Whether the app at `url` can be the one that was at the destination. In doubt it can: nothing is deleted then.
        func mayBe(at url: URL) -> Bool {
            guard let identity else { return false }
            guard let found = entry(url.standardizedFileURL) else { return true }
            return identity.mayBe(found)
        }

        fileprivate func matches(_ found: Entry?) -> Bool {
            var volumes = OortSystem.RecordedVolumes()
            return volumes.matches(found, identity)
        }
    }

    public static func expectedDestination(at url: URL) -> DestinationExpectation {
        DestinationExpectation(identity: entry(url.standardizedFileURL))
    }
    /// Read again by the next attempt, possibly after a restart: compare it through `RecordedVolumes` only.
    private struct Receipt: Codable {
        var version = 1
        let sourcePath: String
        let source: Entry
        let previous: Entry?
        let copied: Bool
        var prepared: Entry?
    }

    /// The app's CFBundleShortVersionString, if it has one.
    public static func version(of app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appendingPathComponent("Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        return info["CFBundleShortVersionString"] as? String
    }

    private static let codesign = URL(fileURLWithPath: "/usr/bin/codesign")

    static func signatureArguments(for app: URL) -> [String] { ["--verify", "--deep", "--strict", app.path] }

    static func checkSignature(_ app: URL) throws -> CommandResult {
        try SystemCommandRunner().run(codesign, signatureArguments(for: app), environment: nil, currentDirectory: nil)
    }

    public static func signAdHoc(_ app: URL) throws {
        let signing = try SystemCommandRunner().run(codesign, ["--force", "--deep", "--sign", "-", app.path],
                                                    environment: nil, currentDirectory: nil)
        guard signing.status == 0 else { throw BuildInstallError.invalidApp(signing.stderr) }
        let verification = try checkSignature(app)
        guard verification.status == 0 else { throw BuildInstallError.invalidApp(verification.stderr) }
    }

    public static func install(tempApp: URL, finalApp: URL,
                               fileManager: FileManager = .default, requiresExistingParent: Bool = false,
                               expectedDestination: DestinationExpectation? = nil) throws {
        try install(tempApp: tempApp, finalApp: finalApp, fileManager: fileManager,
                    requiresExistingParent: requiresExistingParent, expectedDestination: expectedDestination, io: BuildInstallIO())
    }

    internal static func install(tempApp: URL, finalApp: URL, fileManager: FileManager = .default,
                                 requiresExistingParent: Bool = false, expectedDestination: DestinationExpectation? = nil,
                                 io: BuildInstallIO) throws {
        installLock.lock()
        defer { installLock.unlock() }
        let source = tempApp.standardizedFileURL
        let destination = finalApp.standardizedFileURL
        guard source.path != destination.path,
              !source.path.hasPrefix(destination.path + "/"),
              !destination.path.hasPrefix(source.path + "/") else {
            throw BuildInstallError.invalidApp(tempApp.path)
        }
        let parent = destination.deletingLastPathComponent()
        let key = SHA256.hash(data: Data(destination.path.utf8)).map { String(format: "%02x", $0) }.joined()
        let state = parent.appendingPathComponent(".nxlibrary-install-\(key).json")
        let copy = parent.appendingPathComponent(".nxlibrary-incoming-\(key).app")
        guard source != copy else { throw BuildInstallError.invalidApp(tempApp.path) }
        let saved = try readReceipt(state, fileManager)
        if let saved, saved.sourcePath == source.path {
            var volumes = OortSystem.RecordedVolumes()
            let currentSource = entry(source), current = entry(destination)
            let sameAttempt = currentSource == nil || volumes.matches(currentSource, saved.source)
                || volumes.matches(currentSource, saved.previous)
            if sameAttempt {
                if let prepared = saved.prepared, volumes.matches(current, prepared) {
                    try cleanup(saved, source: source, destination: destination, copy: copy, fileManager: fileManager)
                    return
                }
                guard volumes.matches(current, saved.previous) else {
                    throw BuildInstallError.replaceFailed("The destination changed since this installation started.")
                }
                if let prepared = saved.prepared, expectedDestination?.matches(current) != false,
                   volumes.matches(entry(saved.copied ? copy : source), prepared) {
                    try publish(saved, source: source, destination: destination, copy: copy,
                                fileManager: fileManager, io: io)
                    return
                }
            }
        }

        try validateApp(source, fileManager)
        guard let sourceID = entry(source) else { throw BuildInstallError.invalidApp(tempApp.path) }
        let previous = entry(destination)
        if let expectedDestination, !expectedDestination.matches(previous) {
            let reason = expectedDestination == .vacant
                ? "Move the app at the destination before retrying. This build cannot replace it safely."
                : "Restore the original app at the destination before retrying. This build cannot replace a different app."
            throw BuildInstallError.replaceFailed(reason)
        }
        if previous != nil, !fileManager.fileExists(atPath: destination.appendingPathComponent("Contents/Info.plist").path) {
            throw BuildInstallError.replaceFailed("refusing to replace a non-app item at \(destination.path)")
        }
        guard sourceID != previous else { throw BuildInstallError.invalidApp(tempApp.path) }
        if requiresExistingParent {
            if let problem = GameAppDestination.folderProblem(at: parent, fileManager: fileManager) {
                throw BuildInstallError.replaceFailed(problem)
            }
        } else {
            try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        let copied = try !io.sameVolume(source, parent)
        // Only a recorded cross-volume preparation owns the reserved incoming path.
        if let waiting = entry(copy) {
            guard let saved, saved.copied else {
                throw BuildInstallError.replaceFailed("An unrecognized incoming app is already at the destination.")
            }
            // Before `prepared` is recorded, only our own partial copy can be there. After it, the replaced app can.
            var volumes = OortSystem.RecordedVolumes()
            if let prepared = saved.prepared, !volumes.matches(waiting, prepared) {
                try preservePrevious(copy, beside: destination, fileManager: fileManager)
            } else {
                try fileManager.removeItem(at: copy)
            }
        }
        var receipt = Receipt(sourcePath: source.path, source: sourceID, previous: previous,
                              copied: copied, prepared: copied ? nil : sourceID)
        // Keep one small receipt per destination, including after success. It
        // survives build-folder cleanup before the library record is saved.
        try writeReceipt(receipt, to: state)
        if copied {
            do {
                try fileManager.copyItem(at: source, to: copy)
                try validateApp(copy, fileManager)
                guard let prepared = entry(copy) else { throw BuildInstallError.invalidApp(copy.path) }
                receipt.prepared = prepared
                try writeReceipt(receipt, to: state)
            } catch {
                try? fileManager.removeItem(at: copy)
                throw error
            }
        }
        try publish(receipt, source: source, destination: destination, copy: copy,
                    fileManager: fileManager, io: io)
    }

    private static func publish(_ receipt: Receipt, source: URL, destination: URL, copy: URL,
                                fileManager: FileManager, io: BuildInstallIO) throws {
        let incoming = receipt.copied ? copy : source
        var volumes = OortSystem.RecordedVolumes()
        guard let prepared = receipt.prepared, volumes.matches(entry(incoming), prepared),
              volumes.matches(entry(destination), receipt.previous) else {
            throw BuildInstallError.replaceFailed("The app changed since this installation started.")
        }
        try io.publish(incoming, destination, receipt.previous != nil)
        try io.afterPublish()
        try cleanup(receipt, source: source, destination: destination, copy: copy, fileManager: fileManager)
    }

    private static func cleanup(_ receipt: Receipt, source: URL, destination: URL, copy: URL,
                                fileManager: FileManager) throws {
        let old = receipt.copied ? copy : source
        var volumes = OortSystem.RecordedVolumes()
        if let previous = receipt.previous, volumes.matches(entry(old), previous) {
            try preservePrevious(old, beside: destination, fileManager: fileManager)
        }
        if receipt.copied, volumes.matches(entry(source), receipt.source) {
            try? fileManager.removeItem(at: source)
        }
    }

    private static func preservePrevious(_ old: URL, beside destination: URL, fileManager: FileManager) throws {
        // Leave the previous app outside the build's disposable folder even if Trash refuses it.
        let staging = destination.deletingLastPathComponent().appendingPathComponent(".arcane-previous-\(UUID())")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { _ = rmdir(staging.path) }
        let archived = staging.appendingPathComponent(destination.lastPathComponent)
        try fileManager.moveItem(at: old, to: archived)
        try? OortSystem.trash(archived)
    }

    private static func entry(_ url: URL) -> Entry? { try? Entry(at: url) }

    private static func validateApp(_ url: URL, _ fileManager: FileManager) throws {
        guard fileManager.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path) else {
            throw BuildInstallError.invalidApp(url.path)
        }
    }

    private static func readReceipt(_ url: URL, _ fileManager: FileManager) throws -> Receipt? {
        guard fileManager.fileExists(atPath: url.path) else { return nil }
        guard let size = try fileManager.attributesOfItem(atPath: url.path)[.size] as? NSNumber,
              size.intValue <= 64 * 1024,
              let data = try? Data(contentsOf: url),
              let receipt = try? JSONDecoder().decode(Receipt.self, from: data), receipt.version == 1 else {
            throw BuildInstallError.replaceFailed("The previous installation state could not be read.")
        }
        return receipt
    }

    private static func writeReceipt(_ receipt: Receipt, to url: URL) throws {
        try JSONEncoder().encode(receipt).write(to: url, options: .atomic)
        let file = open(url.path, O_RDONLY | O_NOFOLLOW)
        guard file >= 0 else { throw BuildInstallError.replaceFailed("Could not persist the installation state.") }
        defer { close(file) }
        guard fsync(file) == 0 else { throw BuildInstallError.replaceFailed("Could not persist the installation state.") }
    }
}
