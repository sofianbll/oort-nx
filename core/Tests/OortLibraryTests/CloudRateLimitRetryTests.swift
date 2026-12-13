import XCTest
@testable import OortLibrary

/// Google Drive still limits access after Oort's own retries: one more try five minutes later, and the notice gives
/// its time in the Mac's clock format (F5, 0.6.4).
final class CloudRateLimitRetryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testOneTryFiveMinutesLaterThenNoMore() {
        var retry = CloudRateLimitRetry()
        XCTAssertEqual(retry.failed(at: now), now.addingTimeInterval(300))
        XCTAssertEqual(retry.nextTry, now.addingTimeInterval(300))
        retry.run(at: now.addingTimeInterval(300))
        XCTAssertNil(retry.nextTry)
        XCTAssertNil(retry.failed(at: now.addingTimeInterval(340)), "the scheduled try failed too: nothing else is scheduled")
        XCTAssertEqual(retry.failed(at: now.addingTimeInterval(3_600)), now.addingTimeInterval(3_900),
                       "a later rate limit gets its own try")
    }

    /// A try that worked leaves no memory: a limit two minutes later gets its own try (PR #60 review).
    func testALaterLimitAfterASuccessfulTryGetsItsOwnTry() {
        var retry = CloudRateLimitRetry()
        _ = retry.failed(at: now)
        retry.run(at: now.addingTimeInterval(300))
        XCTAssertEqual(retry.failed(at: now.addingTimeInterval(420)), now.addingTimeInterval(720))
    }

    func testTryNowOrCancelDropsTheScheduledTry() {
        var retry = CloudRateLimitRetry()
        _ = retry.failed(at: now)
        retry.cancel()
        XCTAssertNil(retry.nextTry)
        XCTAssertEqual(retry.failed(at: now.addingTimeInterval(20)), now.addingTimeInterval(320),
                       "the player's own try is not the scheduled one: its failure schedules one again")
    }

    /// What Refresh and Import read goes through the rclone server: it gets the same budget of tries as a command
    /// (PR #60 review, C1), and any other failure comes out at once.
    func testAServerReadRetriesTheRateLimitThenReportsHowManyTries() async throws {
        final class Count: @unchecked Sendable { var reads = 0; var pauses: [TimeInterval] = [] }
        let count = Count()
        do {
            _ = try await CloudLibraryFailure.retryingRateLimit(pause: { count.pauses.append($0) }) {
                count.reads += 1
                throw CloudLibraryFailure.rateLimited
            } as String
            XCTFail("a lasting rate limit must reach the caller")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .rateLimitedAfterRetries) }
        XCTAssertEqual(count.reads, CloudLibraryFailure.rateLimitAttempts + 1)
        XCTAssertEqual(count.pauses.count, CloudLibraryFailure.rateLimitAttempts)
        let later = Count()
        let value = try await CloudLibraryFailure.retryingRateLimit(pause: { _ in }) {
            later.reads += 1
            if later.reads < 3 { throw CloudLibraryFailure.rateLimited }
            return "listed"
        }
        XCTAssertEqual(value, "listed")
        let other = Count()
        do {
            _ = try await CloudLibraryFailure.retryingRateLimit(pause: { other.pauses.append($0) }) {
                other.reads += 1
                throw CloudLibraryFailure.offline
            } as String
            XCTFail("another failure is not retried")
        } catch { XCTAssertEqual(error as? CloudLibraryFailure, .offline) }
        XCTAssertEqual(other.reads, 1)
        XCTAssertTrue(other.pauses.isEmpty)
    }

    /// Settings shows `messageKey` as it is (PR #60 review, C2): no key may carry a placeholder.
    func testNoMessageKeyCarriesAPlaceholder() {
        let all: [CloudLibraryFailure] = [.offline, .authentication, .folderMissing, .quotaFull, .macFull, .queueNotSaved,
                                          .unavailable, .requiresDrive, .incomplete, .scopeChanged, .rateLimited,
                                          .rateLimitedAfterRetries, .referenceOverlap, .volumeFull("Games")]
        for failure in all { XCTAssertFalse(failure.messageKey.contains("%"), "\(failure): \(failure.messageKey)") }
    }

    func testTheNoticeGivesTheTimeOfTheScheduledTry() throws {
        var parts = DateComponents()
        parts.year = 2026; parts.month = 12; parts.day = 9; parts.hour = 21; parts.minute = 42
        let failedAt = try XCTUnwrap(Calendar.current.date(from: parts))
        var retry = CloudRateLimitRetry()
        let next = retry.failed(at: failedAt)
        var day = Locale.Components(identifier: "fr_FR")
        day.hourCycle = .zeroToTwentyThree
        var clock12 = Locale.Components(identifier: "en_US")
        clock12.hourCycle = .oneToTwelve
        let french = AppLocale(language: .french, region: "FR"), english = AppLocale(language: .english, region: "US")
        XCTAssertEqual(CloudLibraryFailure.rateLimitMessage(nextTry: next, context: french, clock: Locale(components: day)),
                       "Google Drive limite l’accès pour le moment. Oort NX a déjà réessayé 4 fois. Prochain essai à 21:47.")
        let twelve = CloudLibraryFailure.rateLimitMessage(nextTry: next, context: english, clock: Locale(components: clock12))
            .replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{00A0}", with: " ")
        XCTAssertEqual(twelve, "Google Drive is limiting access for now. Oort NX already tried 4 more times. Next try at 9:47 PM.")
        XCTAssertTrue(CloudLibraryFailure.rateLimitMessage(nextTry: next, context: english, clock: Locale(components: day))
            .hasSuffix("Next try at 21:47."), "an English app on a 24-hour Mac")
        XCTAssertEqual(CloudLibraryFailure.rateLimitedAfterRetries.message(context: french),
                       "Google Drive limite l’accès pour le moment. Oort NX a déjà réessayé 4 fois. Réessaie plus tard.")
    }
}
