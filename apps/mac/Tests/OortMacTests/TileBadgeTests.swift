import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// The corner of a tile says one thing at a time. 26 December 2026: « Ready » stood over a game that was building; it was
/// the end of its files' download.
final class TileBadgeTests: XCTestCase {
    private let english = AppLocale(language: .english, region: "US")

    private func says(_ look: PortingTileLook, _ state: CloudLibraryState?, _ work: GameWork? = nil) -> String? {
        CloudLibraryTileBadge(state: state, look: look, work: work).markText(context: english)
    }

    /// What VoiceOver reads on the cloud button beside Play, Porting or Cancel.
    private func reads(_ state: CloudLibraryState, _ work: GameWork? = nil) -> String? {
        CloudLibraryPill(indicator: .init(state: state), isWorking: work != nil, focused: false) {}
            .valueText(context: english)
    }

    private let atRest: [PortingTileLook] = [.normal, .engineUpdate, .toDownload, .toBuild, .toDownloadFiles, .unchecked, .missing]

    private var oldFailure: CloudLibraryState {
        var state = CloudLibraryState()
        state.issue = (.app, "Interrupted", true)
        return state
    }

    private var finishedDownload: CloudLibraryState {
        var state = CloudLibraryState()
        state.completedItem = .sources
        return state
    }

    private var movingDownload: CloudLibraryState {
        var state = CloudLibraryState()
        state.action = .downloadSources
        state.progress = .init(.downloading, transfer: .init(bytesTransferred: 1, totalBytes: 4))
        return state
    }

    /// A game that waits its turn keeps the art of a game at rest; only its mark says what it does.
    func testAGameInTheQueueSaysOnlyThat() {
        for look in atRest {
            for state in [nil, oldFailure, finishedDownload] {
                XCTAssertEqual(says(look, state, .queued), "Queued", "\(look)")
            }
            XCTAssertEqual(says(look, movingDownload, .queued), "In progress", "the download its build waits for")
        }
    }

    /// Between its last step and the new app, a build has no art of its own.
    func testAnInstallingBuildLeavesTheTileSilent() {
        for look in atRest { XCTAssertNil(says(look, oldFailure, .porting), "\(look)") }
    }

    func testTheCloudButtonDoesNotSpeakForABuild() {
        for work in [GameWork.porting, .queued] {
            XCTAssertNil(reads(finishedDownload, work), "« Ready » beside « Porting »")
            XCTAssertNil(reads(oldFailure, work))
            XCTAssertNil(reads(.init(), work))
            XCTAssertEqual(reads(movingDownload, work), "In progress")
        }
        XCTAssertEqual(reads(finishedDownload), "Not checked yet", "the end of a transfer is not the cloud's state either")
        XCTAssertEqual(reads(oldFailure), "Cloud operation failed")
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
