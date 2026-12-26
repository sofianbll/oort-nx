import XCTest
@testable import OortMac

/// The notice about a Home button that macOS keeps, with made-up accesses: no controller, no window.
final class ControllerHomeNoticeTests: XCTestCase {
    /// A path, not a name: a named suite leaves an empty file in the real Preferences folder, even once removed.
    private func launches() throws -> () throws -> ControllerHomeNotice {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("home-notice-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // ignored: macOS may still be writing the preferences; the folder is temporary
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let path = root.appendingPathComponent("prefs").path
        return { ControllerHomeNotice(preferences: try XCTUnwrap(UserDefaults(suiteName: path))) }
    }

    /// Uses a controller once per access, as the shell does with nothing else on screen, and counts the notices.
    private func notices(_ accesses: [ControllerHomeAccess], _ notice: ControllerHomeNotice) -> Int {
        accesses.filter { access in
            guard notice.isDue(access) else { return false }
            notice.markSeen()
            return true
        }.count
    }

    func testLosingAGrantedHomeSaysItOncePerLoss() throws {
        let launch = try launches()
        XCTAssertEqual(notices([.system, .launcher, .system, .system], try launch()), 2)
        XCTAssertEqual(notices([.launcher, .launcher, .system, .system], try launch()), 1, "A second loss")
    }

    func testHomeLostWhileOortWasClosedSaysItAtTheNextUse() throws {
        let launch = try launches()
        XCTAssertEqual(notices([.system, .launcher], try launch()), 1)
        XCTAssertEqual(notices([.unavailable, .system, .system], try launch()), 1)
        XCTAssertEqual(notices([.system], try launch()), 0, "Not at every launch")
    }

    /// Apple's action was kept: reconnecting, reading the setting again or another pad without Home changes nothing.
    func testHomeNeverGrantedSaysItOnlyOnce() throws {
        let launch = try launches()
        XCTAssertEqual(notices([.system, .system, .disconnected, .unavailable, .system, .noHome, .system], try launch()), 1)
        XCTAssertEqual(notices([.unavailable, .system], try launch()), 0, "The next launch")
    }

    func testAPadWithoutHomeSaysNothing() throws {
        let launch = try launches()
        XCTAssertEqual(notices([.disconnected, .noHome, .unavailable], try launch()), 0)
        XCTAssertEqual(notices([.system], try launch()), 1, "The notice is still owed to a pad with Home")
    }

    /// Another screen held the notice back, so the shell did not mark it seen.
    func testANoticeHeldBackWaitsForTheNextUse() throws {
        let launch = try launches()
        XCTAssertTrue(try launch().isDue(.system))
        XCTAssertTrue(try launch().isDue(.system), "The next use")
        XCTAssertEqual(notices([.system, .system], try launch()), 1, "Shown at last, then silent")
    }
}
