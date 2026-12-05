import Foundation
import OortLibrary

/// The build advertises modes in the same settings contract the game launcher consumes.
public enum NextendoLaunch {
    public static let networkKey = "DM_NETWORK"
    public static let clientIDKey = "DM_NEXTENDO_CLIENT_ID"
    public static let loginDirectoryKey = "DM_NEXTENDO_LOGIN_DIR"
    public static let presenceKey = "DM_NEXTENDO_PRESENCE"

    public static func guestEnvironment() -> [String: String] { [networkKey: "offline", presenceKey: "0"] }

    public static func presenceEnvironment(profile: LocalProfile?, in app: URL) throws -> [String: String] {
        guard profile?.sharesCurrentGame != true else { return [:] }
        guard supports(presenceKey, in: app) else { throw NextendoError.presenceHost }
        return [presenceKey: "0"]
    }

    public static func tokenStore(profileID: UUID?, originalID: UUID?, root: URL = AppData.supportRoot) -> NextendoTokenStore {
        guard let profileID, profileID != originalID else { return .init() }
        return .init(directory: root.appendingPathComponent("profile-credentials", isDirectory: true)
            .appendingPathComponent(profileID.uuidString, isDirectory: true))
    }

    /// Prove the installed host knows the override, not just that the selected source checkout does.
    public static func supportsProfileLogin(in app: URL) -> Bool {
        supports(loginDirectoryKey, in: app)
    }

    private static func supports(_ key: String, in app: URL) -> Bool {
        let host = app.appendingPathComponent("Contents/MacOS/dmhost")
        guard let data = try? Data(contentsOf: host, options: .mappedIfSafe) else { return false }
        return data.range(of: Data((key + "\0").utf8)) != nil
    }

    public static func networkSetting(in settings: [LauncherSetting]) -> LauncherSetting? {
        settings.first { $0.env == networkKey && $0.kind == "choice" && $0.options?.isEmpty == false }
    }

    public static func requiresSignIn(setting: LauncherSetting?, mode: String?) -> Bool {
        (mode == "nextendo" || mode == "auto") && setting?.accepts("nextendo") == true
    }

    public static func environment(setting: LauncherSetting?, mode: String?, clientID: String?,
                                   tokenStore: NextendoTokenStore? = nil,
                                   sessionAvailable: (String) async throws -> Bool) async throws -> [String: String] {
        guard requiresSignIn(setting: setting, mode: mode) else { return [:] }
        guard let clientID, NextendoAuthorization.validClientID(clientID) else { throw NextendoError.clientID }
        guard try await sessionAvailable(clientID) else { throw NextendoError.signedOut }
        var environment = [clientIDKey: clientID]
        if let tokenStore { environment[loginDirectoryKey] = tokenStore.directory.path }
        return environment
    }

    /// Nextendo is never needed to play: a game whose check fails or runs late starts offline instead.
    public static let offlineEnvironment = [networkKey: "offline"]
    /// The longest Play waits for Nextendo; beyond it the game starts offline.
    public static let checkDeadline: Duration = .seconds(4)

    /// Runs the online check and returns its result, or the reason to start offline: any failure, or no answer
    /// within `deadline` (silent server, token held by another game). A late check keeps running unwatched,
    /// so a token rotation already sent still finishes; its result is dropped.
    public static func onlineOrOffline<T: Sendable>(within deadline: Duration = checkDeadline,
                                                    _ check: @escaping @Sendable () async throws -> T)
        async -> Result<T, NextendoError> {
        let first = FirstAnswer<T>()
        return await withCheckedContinuation { continuation in
            first.continuation = continuation
            let work = Task {
                do { first.answer(.success(try await check())) }
                catch { first.answer(.failure(error as? NextendoError ?? .service)) }
            }
            Task {
                try? await Task.sleep(for: deadline)
                if first.answer(.failure(.timeout)) { work.cancel() }
            }
        }
    }

    /// The online environment of one launch and the account it checked, or the reason to play offline: no network,
    /// a silent server, a token held by another game, a signed-out or expired account, or a host built before
    /// per-profile accounts or hidden presence. Validates access under the engine's lock, including credentials
    /// written by other frontends.
    public static func check(profile: LocalProfile?, app: URL, scoped: Bool, setting: LauncherSetting?, mode: String?,
                             clientID: String?, tokenStore: NextendoTokenStore, oauth: NextendoOAuth? = nil,
                             within deadline: Duration = checkDeadline)
        async -> Result<(environment: [String: String], account: String?), NextendoError> {
        let oauth = oauth ?? NextendoOAuth(store: tokenStore)
        return await onlineOrOffline(within: deadline) {
            let presence = try presenceEnvironment(profile: profile, in: app)
            if scoped, !supportsProfileLogin(in: app) { throw NextendoError.profileHost }
            var account: String?
            let online = try await environment(setting: setting, mode: mode, clientID: clientID, tokenStore: tokenStore) { client in
                account = try await oauth.accountName(clientID: client)
                return account != nil
            }
            return (environment: online.merging(presence) { _, policy in policy }, account: account)
        }
    }

    private final class FirstAnswer<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: CheckedContinuation<Result<T, NextendoError>, Never>?
        private var answered = false

        var continuation: CheckedContinuation<Result<T, NextendoError>, Never>? {
            get { lock.withLock { waiting } }
            set { lock.withLock { waiting = newValue } }
        }

        /// The first answer resumes the caller; true when this one was it.
        @discardableResult
        func answer(_ result: Result<T, NextendoError>) -> Bool {
            let resume: CheckedContinuation<Result<T, NextendoError>, Never>? = lock.withLock {
                guard !answered, let waiting else { return nil }
                answered = true
                self.waiting = nil
                return waiting
            }
            resume?.resume(returning: result)
            return resume != nil
        }
    }

    static let buildFlag = "--nextendo"

    static func engineSupportsBuild(at repo: URL) -> Bool {
        // Like EngineSourceCapabilities, inspect the selected checkout without executing it.
        guard let cli = try? String(contentsOf: repo.appendingPathComponent("scripts/build_ipa_from_nsp.py"), encoding: .utf8)
        else { return false }
        return cli.contains("'\(buildFlag)'") || cli.contains("\"\(buildFlag)\"")
    }

    public static func engineSupportsSignIn(at repo: URL) -> Bool {
        guard engineSupportsBuild(at: repo),
              let table = try? String(contentsOf: repo.appendingPathComponent("dm/games/settings.tsv"), encoding: .utf8)
        else { return false }
        return table.split(whereSeparator: \.isNewline).contains { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            return fields.count > 2 && fields[0] == "DM_NETWORK" && fields[1] == "choice"
                && fields[2].split(separator: ",").contains { $0.hasPrefix("nextendo=") }
        }
    }

    public static var buildClientID: String? {
        (Bundle.main.object(forInfoDictionaryKey: "DMNextendoClientID") as? String)
            .flatMap { NextendoAuthorization.validClientID($0) ? $0 : nil }
    }
}
