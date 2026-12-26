import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// The corner of a tile says one thing at a time. 26 December 2026: « Ready » stood over a game that was building; it was
/// the end of its files' download.
final class TileBadgeTests: XCTestCase {
    private let english = AppLocale(language: .english, region: "US")

    private func says(_ look: PortingTileLook, _ state: CloudLibraryState?) -> String? {
        CloudLibraryTileBadge(state: state, look: look).markText(context: english)
    }

    func testAFinishedDownloadDoesNotSpeakForTheGame() {
        var state = CloudLibraryState()
        state.completedItem = .sources
        let building = PortingTileLook.preparing(step: 1, count: 5, title: "", detail: "")
        XCTAssertNil(says(building, state), "the tile already draws the build")
        XCTAssertNil(says(.filling(0.4), state))
        XCTAssertEqual(says(.toBuild, state), "Not built yet")
        XCTAssertNil(says(.normal, state))
    }

    func testAnOldFailureWaitsForTheEndOfTheBuild() {
        var state = CloudLibraryState()
        state.issue = (.app, "Interrupted", true)
        XCTAssertEqual(says(.normal, state), "Cloud operation failed")
        XCTAssertNil(says(.filling(0.4), state))
    }

    func testATransferUnderWayIsStillShown() {
        var state = CloudLibraryState()
        state.action = .downloadSources
        state.queued = true
        XCTAssertNotNil(says(.toBuild, state))
        XCTAssertNotEqual(says(.toBuild, state), "Not built yet")
    }
}
