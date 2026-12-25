import XCTest
@testable import OortLibrary

final class LaunchExitTests: XCTestCase {
    func testTheWayOutComesAfterAFewSecondsAndNamesWhatWorks() {
        XCTAssertEqual(LaunchExit.offer(elapsed: 0, appActive: true), .none)
        XCTAssertEqual(LaunchExit.offer(elapsed: 3.9, appActive: true), .none)
        XCTAssertEqual(LaunchExit.offer(elapsed: 4, appActive: true), .button)
        XCTAssertEqual(LaunchExit.offer(elapsed: 4, appActive: false), .click, "The game has the keys and the controller")
    }

    /// Every key under the launch screen stops at it, and the controller reaches it before anything else.
    func testTheShellHandsBackToTheLaunchScreen() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        func source(_ path: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent("apps/mac/OortMac/" + path), encoding: .utf8)
        }
        let model = try source("ViewModels/AppViewModel.swift")
        let start = try XCTUnwrap(model.range(of: "var shellDialogOwnsInput: Bool {"))
        let end = try XCTUnwrap(model[start.upperBound...].firstIndex(of: "}"))
        let ownership = model[start.upperBound..<end]
        XCTAssertTrue(ownership.contains("|| launchOverlay != nil"))
        XCTAssertTrue(ownership.contains("|| gameButtons != nil"))
        let routing = try source("Views/Shell/AppShellView+Startup.swift")
        let launch = try XCTUnwrap(routing.range(of: "if launch.offersExit, action == .cancel {"))
        let screens = try XCTUnwrap(routing.range(of: "if viewModel.cloudQuitRequested {"))
        XCTAssertLessThan(launch.lowerBound, screens.lowerBound)
        XCTAssertTrue(try source("Views/Shell/AppShellView+Input.swift").contains("if viewModel.launchOverlay != nil"))
    }
}
