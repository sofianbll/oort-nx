import Foundation
import Synchronization

/// Immutable location policy. The build declares its profile; filenames and branch names do not select it.
public struct AppDataProfile: Sendable {
    public let home: URL
    public let isDevelopment: Bool
    public let isTrial2: Bool
    /// The release identifier this copy runs under; it names the release preferences domain.
    public let releaseIdentifier: String
    /// Oort NX's own identity: macOS ties permissions, preferences and updates to it.
    public static let identifier = "io.github.sofianbll.oortnx"
    /// The identity a later release takes. A copy has to know it beforehand: the installed app judges the update.
    public static let successorIdentifier = "app.oortnx.mac"
    /// What a release copy may be named. An update under any other identifier is not Oort NX.
    public static let releaseIdentifiers = [identifier, successorIdentifier]
    /// Arcane's, which Oort NX used up to 0.3.0. `LibraryMove` reads its folder and preferences once.
    public static let legacyIdentifier = "local.nxlibrary"
    /// Every identity this app has installed or runs under, to recognise another copy of itself.
    public static let appIdentifiers = releaseIdentifiers + [legacyIdentifier]
    private static let devIdentifier = identifier + ".dev"
    private static let trial2Identifier = devIdentifier + ".trial2"

    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser, isDevelopment: Bool, isTrial2: Bool = false,
                releaseIdentifier: String = identifier) {
        self.home = home
        self.isDevelopment = isDevelopment
        self.isTrial2 = isDevelopment && isTrial2
        self.releaseIdentifier = Self.releaseIdentifiers.contains(releaseIdentifier) ? releaseIdentifier : Self.identifier
    }
    /// Folders are built as folders (`isDirectory: true`), never by asking the disk, so a root is the same URL
    /// before and after it is created: equal to `file.deletingLastPathComponent()` on a fresh Mac too.
    public var stableSupportRoot: URL { home.appendingPathComponent("Library/Application Support/Oort NX", isDirectory: true) }
    /// Arcane's folder, where Oort NX kept its data up to 0.3.0.
    public var legacySupportRoot: URL { home.appendingPathComponent("Library/Application Support/NXLibrary", isDirectory: true) }
    public var supportRoot: URL {
        home.appendingPathComponent("Library/Application Support/" + folder, isDirectory: true)
    }
    public var cacheRoot: URL { home.appendingPathComponent("Library/Caches/" + folder, isDirectory: true) }
    private var folder: String { isTrial2 ? "Oort NX Dev Trial2" : isDevelopment ? "Oort NX Dev" : "Oort NX" }
    public var preferencesDomain: String {
        isTrial2 ? Self.trial2Identifier : isDevelopment ? Self.devIdentifier : releaseIdentifier
    }

    fileprivate static func isTrial2Identifier(_ identifier: String?) -> Bool { identifier == trial2Identifier }
    fileprivate static func isDevelopmentIdentifier(_ identifier: String?) -> Bool {
        identifier == devIdentifier || isTrial2Identifier(identifier)
    }
}

/// All app-owned stores use this composition-root policy, including their default initializers.
/// Game installations, their runtime preferences and saves are separate, explicitly operated-on resources.
public enum AppData {
    public static let profile = configuredProfile()
    private static func configuredProfile() -> AppDataProfile {
        #if DEBUG
        if let home = integrationFixtureHome { return AppDataProfile(home: home, isDevelopment: true) }
        #endif
        if AppDataProfile.isTrial2Identifier(Bundle.main.bundleIdentifier) {
            return AppDataProfile(isDevelopment: true, isTrial2: true)
        }
        return AppDataProfile(isDevelopment: Bundle.main.object(forInfoDictionaryKey: "NXLibraryDevelopmentProfile") as? Bool == true,
                              releaseIdentifier: Bundle.main.bundleIdentifier ?? AppDataProfile.identifier)
    }
    public static var supportRoot: URL { profile.supportRoot }
    public static var cacheRoot: URL { profile.cacheRoot }
    // Each packaged profile has its own bundle ID. Foundation already binds
    // standard preferences to that ID and rejects reopening it as a suite.
    public static var preferences: UserDefaults { configuredPreferences() }
    private static func configuredPreferences() -> UserDefaults {
        #if DEBUG
        if let fixturePreferences { return fixturePreferences }
        #endif
        return .standard
    }
    #if DEBUG
    static let oortProbeHome = Mutex<URL?>(nil)

    public static let integrationFixtureHome: URL? = {
        if let home = oortProbeHome.withLock({ $0 }) { return home }
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--integration-fixture") || arguments.contains("--render-integration-fixture") ||
                arguments.contains("--render-sound-fixture") || arguments.contains("--render-onboarding-fixture") ||
                arguments.contains("--oort-ui-gallery") || arguments.contains("--render-oort-ui-gallery") ||
                arguments.contains("--render-file-picker") || arguments.contains("--render-command-palette") ||
                arguments.contains("--render-keyboard") else { return nil }
        return newFixtureHome("oort-integrations")
    }()
    private static func newFixtureHome(_ name: String) -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID())", isDirectory: true)
        try! FileManager.default.createDirectory(at: home, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        return home
    }
    // UserDefaults is thread-safe (Apple's documentation) without being Sendable; the reference never changes.
    nonisolated(unsafe) private static let fixturePreferences: UserDefaults? = {
        let home: URL?
        let environment = ProcessInfo.processInfo.environment
        if environment["OORT_PROBE_PREFERENCES"] == "1" {
            // The shared host has a private home but need not run in the app's integration-fixture mode.
            let fixture = URL(fileURLWithPath: environment["HOME"]!, isDirectory: true)
            precondition(fixture.lastPathComponent.hasPrefix("audit-probe-")
                         && fixture.resolvingSymlinksInPath().path == FileManager.default.homeDirectoryForCurrentUser.resolvingSymlinksInPath().path)
            home = fixture
        } else if OortSystem.isTestProcess {
            // cfprefsd ignores HOME: on the standard domain, each run would read what the last one, in any checkout, left.
            home = newFixtureHome("oort-preferences")
        } else {
            home = integrationFixtureHome
        }
        return home.map { UserDefaults(suiteName: $0.appendingPathComponent("preferences").path)! }
    }()
    #endif
    public static func validateBuildIdentity(_ info: [String: Any]) throws {
        let development = info["NXLibraryDevelopmentProfile"] as? Bool == true
        let release = info["NXLibraryRelease"] as? Bool == true
        let identifier = info["CFBundleIdentifier"] as? String
        guard (development && !release && AppDataProfile.isDevelopmentIdentifier(identifier))
                || (release && !development && AppDataProfile.releaseIdentifiers.contains(identifier ?? "")) else {
            throw DevelopmentProfileError.invalidConfiguration
        }
    }
    /// The copy of the old folder, then the repair of a copy made before it moved its paths.
    static func adoptLegacyLibrary(_ profile: AppDataProfile, checks: [String: DevelopmentProfileImporter.Check],
                                   legacyPreferences: () throws -> [String: Any], preferences: () throws -> [String: Any],
                                   savePreferences: ([String: Any]) throws -> Void) throws {
        let old = profile.legacySupportRoot, new = profile.supportRoot
        _ = try LibraryMove(from: old, to: new).prepare(preferences: legacyPreferences, savePreferences: savePreferences)
        // Never holds the launch: the old paths still open, and a locked or unreadable file is tried again next time.
        do { try LibraryPathRepair(from: old, to: new).prepare(checks: checks, preferences: preferences, savePreferences: savePreferences) }
        catch {
            OortSystem.logError(subsystem: AppDataProfile.identifier, category: "Startup",
                                "Library path repair waits: \(String(describing: error))")
        }
    }
    /// `checks` validate the module's own files in the copy (Porting: `prepare()`).
    public static func prepare(checks: [String: DevelopmentProfileImporter.Check],
                               contents: DevelopmentProfileImporter.Contents = .legacy,
                               sanitizeLibrary: (URL) throws -> Void = { _ in }) throws {
        // An unmarked/mispackaged executable must not silently open the live profile.
        try validateBuildIdentity(Bundle.main.infoDictionary ?? [:])
        if !profile.isDevelopment {
            let defaults = preferences
            let savePreferences: (PreferencesAdoption.Domain) throws -> Void = { values in
                for (key, value) in values { defaults.set(value, forKey: key) }
                guard OortSystem.synchronizePreferences(domain: profile.preferencesDomain) else { throw LibraryMove.Failure.preferencesUnavailable }
            }
            try PreferencesAdoption.prepare(profile, read: { UserDefaults.standard.persistentDomain(forName: $0) ?? [:] },
                                            save: savePreferences)
            try adoptLegacyLibrary(profile, checks: checks, legacyPreferences: {
                UserDefaults.standard.persistentDomain(forName: AppDataProfile.legacyIdentifier) ?? [:]
            }, preferences: {
                UserDefaults.standard.persistentDomain(forName: profile.preferencesDomain) ?? [:]
            }, savePreferences: savePreferences)
        }
        // The trial's stable data copy is explicit; opening it never runs the legacy import.
        guard profile.isDevelopment, !profile.isTrial2 else { return }
        let defaults = preferences
        _ = try DevelopmentProfileImporter(checks: checks).prepare(profile: profile, contents: contents,
                                                                   sanitizeLibrary: sanitizeLibrary, sourcePreferences: {
            // The release copy's settings: under its new identifier once it has run there, else under the previous one.
            PreferencesAdoption.releaseSettings { UserDefaults.standard.persistentDomain(forName: $0) ?? [:] }
        }, savePreferences: { values in
            defaults.setPersistentDomain(values, forName: profile.preferencesDomain)
            guard OortSystem.synchronizePreferences(domain: profile.preferencesDomain) else {
                throw DevelopmentProfileError.preferencesUnavailable
            }
        })
    }
}

/// macOS names the preferences domain after the bundle identifier, so a release packaged as `app.oortnx.mac` starts
/// with an empty one. Its first launch copies what the previous domain holds and the new one lacks, except the update
/// choices, then marks the new domain. The previous domain is only read: the previous version keeps its settings and
/// stays the way back. An interrupted copy has no mark and is completed at the next launch.
public enum PreferencesAdoption {
    /// A preferences domain as UserDefaults gives it: a property list, not a type of ours.
    public typealias Domain = [String: Any] // allowed: UserDefaults persistent domains are untyped property lists
    static let marker = "Oort.PreferencesAdoptedFrom"
    /// Written with the mark: the shell says once that macOS may ask for its permissions again.
    public static let noticeKey = "Oort.NewIdentifierNoticePending"

    /// The values to copy into `current`; nil once `current` is marked.
    static func values(previous: Domain, current: Domain) -> Domain? {
        guard current[marker] == nil else { return nil }
        return previous.filter { key, _ in
            current[key] == nil && key != marker && !LibraryMove.skippedPreferences.contains(key) && !key.hasPrefix("com.apple.")
        }
    }

    /// Copies, then marks, in two saves: the mark is written only once the values are. Returns how many values were
    /// copied, nil when this profile has nothing to adopt.
    @discardableResult
    static func prepare(_ profile: AppDataProfile, read: (String) -> Domain,
                        save: (Domain) throws -> Void) throws -> Int? {
        let previous = read(AppDataProfile.identifier)
        // An empty previous domain is not marked: a fresh install costs one read per launch, and a domain read
        // empty by mistake is adopted later instead of being lost.
        guard !profile.isDevelopment, profile.preferencesDomain == AppDataProfile.successorIdentifier, !previous.isEmpty,
              let values = values(previous: previous, current: read(profile.preferencesDomain))
        else { return nil }
        if !values.isEmpty { try save(values) }
        try save([marker: AppDataProfile.identifier, noticeKey: true])
        return values.count
    }

    public static func hasPendingNotice(_ defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: noticeKey)
    }

    /// Only a response to the notice clears it.
    public static func acknowledgeNotice(_ defaults: UserDefaults) {
        defaults.removeObject(forKey: noticeKey)
    }

    /// The release copy's settings, for a development copy's first import.
    static func releaseSettings(read: (String) -> Domain) -> Domain {
        let current = read(AppDataProfile.successorIdentifier)
        return current.isEmpty ? read(AppDataProfile.identifier) : current.filter { $0.key != marker && $0.key != noticeKey }
    }
}
