import XCTest
import OortLibrary
@testable import OortMac

@MainActor
final class LibraryRefreshCopyTests: XCTestCase {
    func testCloudFailureHasOnePartialStatusAndKeepsThePreviousResults() {
        var refresh = LibraryRefresh(parts: [.cloud])
        let french = AppLocale(language: .french, region: "FR")
        let cause = "Drive injoignable."
        refresh.end(.cloud, .stale(cause))
        XCTAssertEqual(LibraryRefreshModel.title(refresh, context: french), "Actualisation partielle")
        XCTAssertEqual(LibraryRefreshModel.detail(refresh, context: french), "Tes jeux restent affichés. \(cause)")
    }
}
