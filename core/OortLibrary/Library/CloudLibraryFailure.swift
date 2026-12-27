import Foundation

/// Safe cloud recovery information. Never retain rclone output: OAuth errors can contain secrets.
public enum CloudLibraryFailure: LocalizedError, Hashable, Sendable {
    case offline, authentication, folderMissing, quotaFull, macFull, queueNotSaved, unavailable, requiresDrive, incomplete, scopeChanged
    /// Google asked to slow down (403 `userRateLimitExceeded` or `rateLimitExceeded`, 429): wait, then retry.
    case rateLimited
    /// The same, once Oort has retried a read `rateLimitAttempts` times: one more try is scheduled
    /// (`CloudRateLimitRetry`). A write is never repeated, so it stays `rateLimited`.
    case rateLimitedAfterRetries
    case volumeFull(String)
    case referenceOverlap

    public enum Action: Equatable, Sendable {
        case retry, reconnect, chooseFolder, manageDriveStorage, freeMacStorage, changeConnection, dismiss

        public var titleKey: String {
            switch self {
            case .retry: return "Retry"
            case .reconnect: return "Reconnect"
            case .chooseFolder: return "Choose a folder"
            case .manageDriveStorage: return "Manage Google storage"
            case .freeMacStorage: return "Open Storage"
            case .changeConnection: return "Change connection"
            case .dismiss: return "Close"
            }
        }
    }

    public var action: Action {
        switch self {
        case .offline, .unavailable, .incomplete, .rateLimited, .rateLimitedAfterRetries: return .retry
        case .authentication: return .reconnect
        case .folderMissing, .scopeChanged, .referenceOverlap: return .chooseFolder
        case .quotaFull: return .manageDriveStorage
        case .macFull, .volumeFull: return .freeMacStorage
        case .requiresDrive: return .changeConnection
        case .queueNotSaved: return .dismiss
        }
    }

    public var messageKey: String {
        switch self {
        case .offline: return "Offline. Google Drive is unreachable."
        case .authentication: return "Google Drive sign-in expired or was revoked."
        case .folderMissing: return "Cloud folder not found."
        case .quotaFull: return "Google Drive is full."
        case .macFull, .volumeFull: return "Not enough space on this Mac."
        case .queueNotSaved: return "The cloud queue could not be saved. Transfers continue, but may not resume after quitting."
        // Unknown to Oort: what the player can do is try again, then read the log; rclone is not theirs to check.
        case .unavailable: return "Google Drive did not answer as expected. Try again. If it happens again, open the log."
        // Retried a few times already, longer each time (rateLimitDelay): what is left is to wait.
        case .rateLimited: return "Google Drive is limiting access for now. Try again in a few minutes."
        // The key for screens that show it as it is (Settings): no number in it. The notice reads `rateLimitMessage`,
        // which says how many tries were made and, while one is scheduled, when the next one runs.
        case .rateLimitedAfterRetries:
            return "Google Drive is limiting access for now. Try again in a few minutes."
        case .requiresDrive: return "Choose a Google Drive connection configured directly in rclone."
        case .incomplete: return "The cloud check is incomplete. Previous results were kept."
        case .scopeChanged: return "The Google Drive account or folder changed. Check the cloud settings."
        case .referenceOverlap: return "Choose a personal folder outside the followed reference. Neither can contain the other."
        }
    }

    public func message(context: AppLocale = L10n.context) -> String {
        if case .volumeFull(let name) = self {
            return L10n.format("Not enough space on %@.", [name], context: context)
        }
        if self == .rateLimitedAfterRetries { return Self.rateLimitMessage(nextTry: nil, context: context) }
        return L10n.text(messageKey, context: context)
    }

    public var errorDescription: String? { message() }

    public var noticeTitleKey: String {
        switch self {
        case .offline: "Offline"
        case .authentication: "Sign-in required"
        case .folderMissing: "Cloud folder not found"
        case .quotaFull: "Google storage full"
        case .macFull, .volumeFull: "Destination drive full"
        case .queueNotSaved: "Resume not guaranteed"
        case .unavailable: "Unexpected response from Drive"
        case .requiresDrive: "Unsupported connection"
        case .incomplete: "Partly refreshed"
        case .scopeChanged: "Account or folder changed"
        case .rateLimited, .rateLimitedAfterRetries: "Temporary Drive limit"
        case .referenceOverlap: "Folders overlap"
        }
    }

    public func noticeBody(context: AppLocale = L10n.context) -> [String] {
        switch self {
        case .unavailable: [L10n.text("Try again. If it happens again, open the log.", context: context)]
        case .queueNotSaved: [
            L10n.text("Oort NX could not save the transfer queue.", context: context),
            L10n.text("Transfers continue while Oort NX stays open.", context: context)
        ]
        default: [transferDetail(context: context)]
        }
    }

    public func transferDetail(context: AppLocale = L10n.context) -> String {
        switch self {
        case .macFull: L10n.text("The destination drive is full.", context: context)
        case .volumeFull(let name): L10n.format("The destination drive “%@” is full.", [name], context: context)
        default: message(context: context)
        }
    }

    /// An unknown failure also offers the log, where its details are.
    public var offersLog: Bool { self == .unavailable }

    /// Settings → Cloud library: the connection's status after a check that failed.
    public var connectionStatusKey: String {
        switch self {
        case .offline: return "Offline"
        case .authentication: return messageKey
        // Drive answered: the row under the account says what the check could not read.
        case .incomplete: return "Connection OK"
        case .folderMissing, .quotaFull, .macFull, .queueNotSaved, .unavailable, .rateLimited, .rateLimitedAfterRetries, .requiresDrive,
             .scopeChanged, .volumeFull, .referenceOverlap:
            return "Connection status unavailable"
        }
    }

    /// A game's page, when the cloud cannot be read: the cause and, offline, what to do next.
    public func pageLine(context: AppLocale = L10n.context) -> String {
        let cause = message(context: context).trimmingCharacters(in: CharacterSet(charactersIn: ".。"))
        guard self == .offline else { return cause }
        return cause + " · " + L10n.text("Refresh once you are back online", context: context)
    }

    package static func diskFull(at destination: URL?) -> Self {
        guard var url = destination, url.isFileURL else { return .macFull }
        while true {
            if let name = (try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]))?.volumeLocalizedName,
               !name.isEmpty { return .volumeFull(name) }
            let parent = url.deletingLastPathComponent()
            guard parent.path != url.path, !parent.path.isEmpty else { return .macFull }
            url = parent
        }
    }

    package static func localWriteFailure(_ error: Error, at destination: URL?) -> Self? {
        let ns = error as NSError
        let location = (ns.userInfo[NSFilePathErrorKey] as? String).flatMap {
            $0.hasPrefix("/") ? URL(fileURLWithPath: $0) : nil
        } ?? destination
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(POSIXErrorCode.ENOSPC.rawValue)
            || ns.domain == NSCocoaErrorDomain && ns.code == CocoaError.fileWriteOutOfSpace.rawValue {
            return diskFull(at: location)
        }
        return (ns.userInfo[NSUnderlyingErrorKey] as? Error).flatMap { localWriteFailure($0, at: location) }
    }

    /// Attempts the caller makes after a rate limit, spaced by `rateLimitDelay`.
    package static let rateLimitAttempts = 4

    /// Seconds to wait before retry number `attempt` (0-based): `base` doubled each time, at most `cap`, plus up to one
    /// second of `jitter`. Nil once the attempts are spent. Google gives no duration, only "use exponential backoff"
    /// (Drive API guide "Resolve errors").
    package static func rateLimitDelay(attempt: Int, base: TimeInterval = 2, cap: TimeInterval = 60,
                                       jitter: Double = .random(in: 0..<1)) -> TimeInterval? {
        guard (0..<rateLimitAttempts).contains(attempt) else { return nil }
        return min(cap, base * pow(2, Double(attempt))) + min(max(jitter, 0), 1)
    }

    /// Runs a read of Drive again, `rateLimitAttempts` times at most with `rateLimitDelay` between, while Google refuses
    /// it for its rate limit; then `rateLimitedAfterRetries`. Only for a read: a write must never come through here.
    package static func retryingRateLimit<Result: Sendable>(pause: @Sendable (TimeInterval) async throws -> Void,
                                                            _ read: @Sendable () async throws -> Result) async throws -> Result {
        var attempt = 0
        while true {
            do { return try await read() }
            catch CloudLibraryFailure.rateLimited {
                guard let delay = rateLimitDelay(attempt: attempt) else { throw CloudLibraryFailure.rateLimitedAfterRetries }
                attempt += 1
                try await pause(delay)
            }
        }
    }

    /// After Oort's own retries of a read: how many, and the time of the scheduled try in the Mac's clock format
    /// (« 21:47 », « 9:47 PM »), or « Try again later » once that try has run.
    public static func rateLimitMessage(nextTry: Date?, context: AppLocale = L10n.context,
                                        clock: Locale = .autoupdatingCurrent) -> String {
        let tries = rateLimitAttempts.formatted(.number.locale(context.formatLocale))
        guard let nextTry else {
            return L10n.format("Google Drive is limiting access for now. Oort NX already tried %@ more times. Try again later.",
                               [tries], context: context)
        }
        let time = nextTry.formatted(.dateTime.hour().minute().locale(clockLocale(context, system: clock)))
        return L10n.format("Google Drive is limiting access for now. Oort NX already tried %@ more times. Next try at %@.",
                           [tries, time], context: context)
    }

    /// The app's language with the Mac's choice of a 12- or 24-hour clock (System Settings → Date & Time).
    package static func clockLocale(_ context: AppLocale, system: Locale) -> Locale {
        var components = Locale.Components(locale: context.formatLocale)
        components.hourCycle = system.hourCycle
        return Locale(components: components)
    }

    /// The Google code of a rate limit in `text` (lowercased rclone output), nothing else of it.
    private static func rateLimitCode(in text: String) -> String? {
        func has(_ markers: String...) -> Bool { markers.contains { text.contains($0) } }
        if has("userratelimitexceeded", "user rate limit exceeded") { return "userRateLimitExceeded" }
        if has("ratelimitexceeded", "rate_limit_exceeded", "rate limit exceeded") { return "rateLimitExceeded" }
        if has("error 429", "429 too many requests", "status code: 429", #""code": 429"#) { return "429" }
        return nil
    }

    private static func journalRateLimit(_ code: String) {
        OortSystem.logError(subsystem: AppDataProfile.identifier, category: "cloud", "Google Drive rate limit: \(code)")
    }

    /// `log` receives the rate-limit code only; the output itself is never written, it can hold OAuth secrets.
    package static func rclone(_ stderr: String, status: Int32, listingFolder: Bool = false,
                               log: (String) -> Void = journalRateLimit) -> Self? {
        let text = stderr.lowercased()
        func contains(_ markers: String...) -> Bool { markers.contains { text.contains($0) } }
        if contains("invalid_grant", "token expired", "token has expired", "token is expired", "token has been revoked",
                    "token revoked", "error 401", "401 unauthorized", "status code: 401", #"\"code\": 401"#) {
            return .authentication
        }
        if contains("storagequotaexceeded", "storage quota", "drive is full") { return .quotaFull }
        if let code = rateLimitCode(in: text) {
            log(code)
            return .rateLimited
        }
        if text.contains("403"), text.contains("quota"), !contains("downloadquota", "daily limit", "dailyquota") {
            return .quotaFull
        }
        if contains("no space left on device", "no space left", "enospc") { return .macFull }
        if contains("no such host", "network is unreachable", "network is down", "no route to host", "host is down",
                    "not connected to the internet", "connection refused", "connection reset",
                    "i/o timeout", "context deadline exceeded", "tls handshake timeout",
                    "temporary failure in name resolution", "error 502", "error 503", "error 504") {
            return .offline
        }
        if contains("error 403", "403 forbidden") { return .unavailable }
        if listingFolder && (status == 3 || status == 4 || text.contains("directory not found")) { return .folderMissing }
        return nil
    }
}
