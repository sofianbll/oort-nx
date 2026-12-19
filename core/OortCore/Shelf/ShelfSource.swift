import Foundation

/// One entry returned by a read-only library source. Shortcuts and online documents are never followed.
public struct ShelfNode: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case folder, file, other }

    public let id: String
    public let name: String
    public let kind: Kind
    public let size: Int64?

    public init(id: String, name: String, kind: Kind, size: Int64? = nil) {
        self.id = id
        self.name = name
        self.kind = kind
        self.size = size
    }
}

public protocol ShelfSource: Sendable {
    var root: String { get }
    /// A complete listing within the selected root, or an error. Never a partial listing.
    func children(of folder: String) async throws(ShelfError) -> [ShelfNode]
    /// A bounded metadata range within the selected root. The provider must stop at the range's byte count.
    func read(_ file: ShelfNode, range: Range<Int64>) async throws(ShelfError) -> Data
}

/// Errors carry no address, identifier, or credential.
public enum ShelfError: Error, Equatable, Sendable {
    case sourceOff, cancelled, networkNotAllowed, offline, interrupted
    case signInNeeded, accessDenied, notFound, quotaExceeded, busy(retryAfter: Int?), server
    case badResponse, ambiguous, unsafeName, invalidManifest, unsigned, filesMissing
    case wrongSize, wrongDigest, noSpace(needed: Int64), localFile

    public var code: String {
        switch self {
        case .sourceOff: "sourceOff"
        case .cancelled: "cancelled"
        case .networkNotAllowed: "networkNotAllowed"
        case .offline: "offline"
        case .interrupted: "interrupted"
        case .signInNeeded: "signInNeeded"
        case .accessDenied: "accessDenied"
        case .notFound: "notFound"
        case .quotaExceeded: "quotaExceeded"
        case .busy: "busy"
        case .server: "server"
        case .badResponse: "badResponse"
        case .ambiguous: "ambiguous"
        case .unsafeName: "unsafeName"
        case .invalidManifest: "invalidManifest"
        case .unsigned: "unsigned"
        case .filesMissing: "filesMissing"
        case .wrongSize: "wrongSize"
        case .wrongDigest: "wrongDigest"
        case .noSpace: "noSpace"
        case .localFile: "localFile"
        }
    }

    var isTransient: Bool {
        switch self {
        case .interrupted, .server, .busy: true
        default: false
        }
    }
}

/// The caller supplies its wait so tests can run without a clock or a network.
public struct ShelfRetry: Sendable {
    public static let longestWait = 60
    public let attempts: Int
    let wait: @Sendable (Int) async throws(ShelfError) -> Void

    public init(attempts: Int = 4, wait: @escaping @Sendable (Int) async throws(ShelfError) -> Void) {
        self.attempts = max(1, attempts)
        self.wait = wait
    }

    public static let standard = Self { seconds throws(ShelfError) in
        do {
            try await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000 + UInt64.random(in: 0..<1_000_000_000))
        } catch { throw .cancelled }
    }

    public func run<T: Sendable>(_ body: @Sendable () async throws(ShelfError) -> T) async throws(ShelfError) -> T {
        for attempt in 1...attempts {
            guard !Task.isCancelled else { throw .cancelled }
            do throws(ShelfError) {
                let result = try await body()
                guard !Task.isCancelled else { throw .cancelled }
                return result
            } catch {
                guard error.isTransient, attempt < attempts else { throw error }
                var seconds = 1 << min(attempt - 1, 5)
                if case .busy(let asked?) = error {
                    guard asked <= Self.longestWait else { throw error }
                    seconds = max(seconds, asked)
                }
                try await wait(seconds)
            }
        }
        throw .server
    }
}

public protocol ShelfHasher {
    mutating func update(_ data: Data)
    func hex() -> String
}

/// Digests and signature verification are supplied by the caller, not by a platform SDK in the core.
public struct ShelfCrypto: Sendable {
    public let sha256: @Sendable () -> any ShelfHasher
    public let isSigned: @Sendable (_ message: Data, _ signature: Data) -> Bool

    public init(sha256: @escaping @Sendable () -> any ShelfHasher, isSigned: @escaping @Sendable (Data, Data) -> Bool) {
        self.sha256 = sha256
        self.isSigned = isSigned
    }

    public func digest(_ data: Data) -> String {
        var hasher = sha256()
        hasher.update(data)
        return hasher.hex()
    }
}
