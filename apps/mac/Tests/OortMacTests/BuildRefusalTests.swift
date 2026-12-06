import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// A build the Mac refuses before it starts names its cause and offers the button that repairs it (0.6.2, C1).
final class BuildRefusalTests: XCTestCase {
    private let causes: [(NXLibraryError, PortingFailureAction)] = [
        (.missingKeys, .importKeys),
        (.invalidKeys(.missingHeaderKey), .importKeys),
        (.keyCheck(PortingFailureReason(kind: .keysWrong, detail: "a.nsp"), game: "Game"), .importKeys),
        (.engineMissing, .openEngineSettings),
        (.incompatibleToolchain("Engine commit differs"), .openEngineSettings),
        (.environmentBlocked("Xcode is missing.", cause: .setup), .openSetup),
        (.environmentBlocked("Not enough room.", cause: .space), .openStorage),
        (.environmentBlocked("The folder is read-only.", cause: .gameFolder), .openGameFolders),
        (.environmentBlocked("No folder support.", cause: .engine), .openEngineSettings),
        (.environmentBlocked("The app icon is being updated. Wait for it to finish."), .none),
        (.missingSources, .none),
        (.baseRequired, .none),
        (.missingTitleId, .none),
        (.noSelectedGame, .none),
        (.buildAlreadyRunning, .none),
    ]

    func testEveryRefusalNamesItsCauseAndItsButton() {
        for (error, action) in causes {
            let refusal = error.refusal
            XCTAssertFalse(refusal.title.isEmpty, "\(error)")
            XCTAssertFalse(refusal.what.isEmpty, "\(error)")
            XCTAssertEqual(refusal.action, action, "\(error)")
            XCTAssertEqual(refusal.action == .none, refusal.action.title == nil, "\(error)")
            XCTAssertFalse(refusal.message.contains("environment is incomplete"), "\(error)")
            XCTAssertFalse(refusal.message.contains("incomplete:"), "\(error)")
        }
    }

    func testTheEnvironmentPrefixIsGone() {
        let text = NXLibraryError.environmentBlocked("Xcode is missing.", cause: .setup).localizedDescription
        XCTAssertEqual(text, "Xcode is missing.")
    }

    func testEveryRefusalWithAButtonSaysWhatThatButtonDoes() {
        for (error, _) in causes where error.refusal.action != .none {
            let next = error.refusal.next
            XCTAssertNotNil(next, "\(error)")
            XCTAssertFalse(next?.isEmpty ?? true, "\(error)")
        }
    }

    func testAKeyCheckKeepsTheReasonOfTheEngineFailure() {
        let reason = PortingFailureReason(kind: .keysTooOld, detail: "21.0.0")
        let refusal = NXLibraryError.keyCheck(reason, game: "Game").refusal
        XCTAssertEqual(refusal.title, reason.title)
        XCTAssertEqual(refusal.what, reason.what(game: "Game"))
        XCTAssertEqual(refusal.next, reason.next)
    }
}
