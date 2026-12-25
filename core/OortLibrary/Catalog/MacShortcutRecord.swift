import Foundation

extension CatalogIntegration {
    public static let macShortcut = Self(rawValue: "macShortcut")
}

public enum MacShortcutError: Error, Equatable {
    case invalidApplication, differentApplication, alreadyLinked
}

/// A reference to an app explicitly chosen on this Mac, not a managed installation.
public struct MacShortcutRecord: CatalogSourceRecord, Sendable {
    public static let integration = CatalogIntegration.macShortcut
    public let id: UUID
    public let name: String
    public let bundleIdentifier: String
    public private(set) var url: URL
    public var isFavorite = false
    public var isHidden = false

    init(chosenURL: URL) throws {
        let app = try Self.readApplication(at: chosenURL)
        id = UUID()
        name = app.name
        bundleIdentifier = app.bundleID
        url = app.url
    }

    private static let keyPrefix = "mac-"
    var key: String { Self.keyPrefix + id.uuidString.lowercased() }
    /// Whether a personalization key belongs to an app of this Mac.
    static func isKey(_ key: String) -> Bool {
        key.hasPrefix(keyPrefix) && UUID(uuidString: String(key.dropFirst(keyPrefix.count))) != nil
    }

    public func validateRecord(personalizationKey: String) throws {
        guard personalizationKey == key, url.isFileURL, (url.host(percentEncoded: false) ?? "").isEmpty,
              OortSystem.absoluteFilePath(url.path) != nil, url.pathExtension.lowercased() == "app",
              url.standardized.path == url.path, !bundleIdentifier.isEmpty else {
            throw CatalogModelError.invalidRecord
        }
    }

    public func presence(sourceEnabled: Bool) -> CatalogRecordPresence {
        // This is the chosen reference, not live proof the app still exists. Play rechecks it at the OS boundary.
        .init(requiresReview: false, isDownloading: false, isListedNormally: sourceEnabled && !isHidden,
              launchTarget: nil, installations: [
                  .init(id: key, contentURL: url, applicationURL: url, executableURL: nil,
                        bundleIdentifier: bundleIdentifier, availability: .available, size: .unknown)
              ])
    }

    public var isInstalledForLibrary: Bool { FileManager.default.fileExists(atPath: url.path) }
    public var librarySearchTerms: [String] { [bundleIdentifier, url.deletingPathExtension().lastPathComponent] }

    public func verifiedURL() -> URL? {
        guard let app = try? Self.readApplication(at: url),
              app.url.path == url.path, app.bundleID == bundleIdentifier else { return nil }
        return app.url
    }

    mutating func relink(to chosenURL: URL) throws {
        let app = try Self.readApplication(at: chosenURL)
        guard app.bundleID == bundleIdentifier else { throw MacShortcutError.differentApplication }
        url = app.url
    }

    private static func readApplication(at chosenURL: URL) throws -> (url: URL, bundleID: String, name: String) {
        guard let app = OortSystem.canonicalAppFile(chosenURL, directory: true), app.pathExtension.lowercased() == "app",
              let plist = OortSystem.canonicalAppFile(app.appendingPathComponent("Contents/Info.plist"), directory: false),
              NativeMacApplication.isWithin(plist, root: app),
              let metadata = try? InstallationFileSnapshot.read(at: plist, maximumBytes: 1024 * 1024),
              let info = (try? PropertyListSerialization.propertyList(from: metadata.data, format: nil)) as? [String: Any],
              info["CFBundlePackageType"].map({ ($0 as? String) == "APPL" }) != false,
              let bundleID = info["CFBundleIdentifier"] as? String, !bundleID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let executable = info["CFBundleExecutable"] as? String,
              !executable.isEmpty, executable != ".", executable != "..", !executable.contains("/"),
              let binary = OortSystem.canonicalAppFile(app.appendingPathComponent("Contents/MacOS").appendingPathComponent(executable), directory: false),
              binary.path != app.path, NativeMacApplication.isWithin(binary, root: app),
              (try? OortSystem.observeFile(at: binary)?.kind) == .regular else { throw MacShortcutError.invalidApplication }
        let executableIsValid = OortSystem.checksMacExecutablePermission
            ? FileManager.default.isExecutableFile(atPath: binary.path)
            : (try? MacExecutableHeader.inspect(at: binary)) != nil
        guard executableIsValid else { throw MacShortcutError.invalidApplication }
        try metadata.verifyUnchanged()
        let name = ["CFBundleDisplayName", "CFBundleName"].lazy.compactMap { info[$0] as? String }
            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            ?? app.deletingPathExtension().lastPathComponent
        return (app, bundleID, name)
    }
}

extension CatalogGame {
    public var macShortcut: MacShortcutRecord? { record as? MacShortcutRecord }
}
