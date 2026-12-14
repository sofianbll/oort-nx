import Foundation

/// After a Drive read was refused for its rate limit and retried `CloudLibraryFailure.rateLimitAttempts` times, one
/// more try, five minutes later: the notice gives its time. Try now, closing the notice or quitting drops it; when
/// that try fails too the notice says « Try again later » and nothing else is scheduled. Google gives no duration
/// (Drive API guide "Resolve errors"), so five minutes is Oort's choice.
public struct CloudRateLimitRetry: Equatable, Sendable {
    public static let delay: TimeInterval = 5 * 60
    /// How long after it starts a limit still counts as the scheduled try's own failure.
    static let ownTryWindow: TimeInterval = 60

    /// The scheduled try, while one waits.
    public private(set) var nextTry: Date?
    /// When the scheduled try started: a failure soon after is its own.
    private var ranAt: Date?

    public init() {}

    /// A rate limit reached the player: the time of the one scheduled try, or nil when the scheduled try has just
    /// run and failed too.
    public mutating func failed(at now: Date) -> Date? {
        // The try's own four retries take at most about 34 s: a limit met after that is not its failure, it is a new one
        // (the try may have succeeded, and nothing tells it apart from a later limit).
        if let ranAt, now.timeIntervalSince(ranAt) < Self.ownTryWindow {
            self.ranAt = nil
            nextTry = nil
            return nil
        }
        ranAt = nil
        nextTry = now.addingTimeInterval(Self.delay)
        return nextTry
    }

    /// The scheduled try starts now.
    public mutating func run(at now: Date) {
        nextTry = nil
        ranAt = now
    }

    /// The player tried again, closed the notice, or quit.
    public mutating func cancel() {
        nextTry = nil
        ranAt = nil
    }
}
