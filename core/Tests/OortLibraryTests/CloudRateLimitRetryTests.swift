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

    func testTryNowOrCancelDropsTheScheduledTry() {
        var retry = CloudRateLimitRetry()
        _ = retry.failed(at: now)
        retry.cancel()
        XCTAssertNil(retry.nextTry)
        XCTAssertEqual(retry.failed(at: now.addingTimeInterval(20)), now.addingTimeInterval(320),
                       "the player's own try is not the scheduled one: its failure schedules one again")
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
