import XCTest
@testable import OortMac

/// The notice about a Home button that macOS keeps, with made-up accesses: no controller, no window.
final class ControllerHomeNoticeTests: XCTestCase {
    private let suite = "ControllerHomeNoticeTests-\(UUID().uuidString)"

    override func tearDown() {
        UserDefaults.standard.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    /// Uses a controller once per access, as the shell does, and counts the notices. Each call is a new launch.
    private func notices(_ accesses: [ControllerHomeAccess]) throws -> Int {
        let notice = ControllerHomeNotice(preferences: try XCTUnwrap(UserDefaults(suiteName: suite)))
        return accesses.filter { access in
            guard notice.isDue(access) else { return false }
            notice.markSeen()
            return true
        }.count
    }

    func testLosingAGrantedHomeSaysItOncePerLoss() throws {
        XCTAssertEqual(try notices([.system, .launcher, .system, .system]), 2)
        XCTAssertEqual(try notices([.launcher, .launcher, .system, .system]), 1, "A second loss")
    }

    func testHomeLostWhileOortWasClosedSaysItAtTheNextUse() throws {
        XCTAssertEqual(try notices([.system, .launcher]), 1)
        XCTAssertEqual(try notices([.unavailable, .system, .system]), 1)
        XCTAssertEqual(try notices([.system]), 0, "Not at every launch")
    }

    /// Apple's action was kept: reconnecting, reading the setting again or another pad without Home changes nothing.
    func testHomeNeverGrantedSaysItOnlyOnce() throws {
        XCTAssertEqual(try notices([.system, .system, .disconnected, .unavailable, .system, .noHome, .system]), 1)
        XCTAssertEqual(try notices([.unavailable, .system]), 0, "The next launch")
    }
}
