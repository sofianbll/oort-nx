import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter

final class DetailsReviewFixTests: XCTestCase {
    /// Play on a game not built yet builds it when its sources are there; the page has no Build button any more.
    func testPrimaryStepBuildsAnUnbuiltGameWithSources() {
        func game(_ status: GameStatus, app: Bool) -> PortedGame {
            var game = PortedGame(name: "Synthetic", url: URL(fileURLWithPath: app ? "/Applications/Synthetic.app" : "/workspace/Synthetic"),
                                  platform: .macApp, sizeBytes: 0, modificationDate: .distantPast)
            game.status = status
            return game
        }
        XCTAssertEqual(GameLifecycle(game: game(.built, app: true), filesHere: false).primary, .play)
        XCTAssertEqual(GameLifecycle(game: game(.notBuilt, app: false), filesHere: true).primary, .build)
        XCTAssertEqual(GameLifecycle(game: game(.notBuilt, app: false), filesHere: false, fetchesSources: true).primary, .build)
        // Nothing can make it playable: the main button attaches the sources instead of refusing with a sound.
        XCTAssertEqual(GameLifecycle(game: game(.notBuilt, app: false), filesHere: false).primary, .attachSources)
        XCTAssertEqual(GameLifecycle(game: game(.appMissing, app: true), filesHere: false).primary, .attachSources)
    }

    /// A folder or volume name is read once per URL, not on every render (a sleeping disk would block each time).
    @MainActor
    func testDisplayNameCacheResolvesEachURLOnce() {
        var calls: [String] = []
        let cache = DisplayNameCache { url in calls.append(url.path); return url.path == "/a" ? "A" : nil }
        XCTAssertEqual(cache.name(for: URL(fileURLWithPath: "/a")), "A")
        XCTAssertEqual(cache.name(for: URL(fileURLWithPath: "/a")), "A")
        XCTAssertNil(cache.name(for: URL(fileURLWithPath: "/b")))
        XCTAssertNil(cache.name(for: URL(fileURLWithPath: "/b")))
        XCTAssertEqual(calls, ["/a", "/b"])
    }
}
