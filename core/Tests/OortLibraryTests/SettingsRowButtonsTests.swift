import XCTest
@testable import OortLibrary

/// A row with two buttons (Update and Back to tested): Left and Right move between them, A presses the one in focus.
final class SettingsRowButtonsTests: XCTestCase {
    func testRightMovesToTheSecondButtonAndStopsThere() {
        XCTAssertEqual(SettingsRowAction.sideways(from: 0, by: 1, buttons: 2), .button(1))
        XCTAssertEqual(SettingsRowAction.sideways(from: 1, by: 1, buttons: 2), .stay)
    }

    func testLeftReturnsToTheFirstButtonThenLeavesTheRows() {
        XCTAssertEqual(SettingsRowAction.sideways(from: 1, by: -1, buttons: 2), .button(0))
        XCTAssertEqual(SettingsRowAction.sideways(from: 0, by: -1, buttons: 2), .leaveRows)
    }

    func testOneButtonRowKeepsLeftToLeave() {
        XCTAssertEqual(SettingsRowAction.sideways(from: 0, by: -1, buttons: 1), .leaveRows)
        XCTAssertEqual(SettingsRowAction.sideways(from: 0, by: 1, buttons: 1), .stay)
    }

    func testConfirmPressesTheButtonInFocus() {
        var pressed: [String] = []
        let row = SettingsRowAction(id: "newest", title: "Newest engine",
                                    secondary: (title: "Back to tested", activate: { pressed.append("back") })) {
            pressed.append("update")
        }
        XCTAssertEqual(row.buttonCount, 2)
        row.press(button: 1)
        row.press(button: 0)
        row.press(button: 5)
        XCTAssertEqual(pressed, ["back", "update", "update"])
    }

    func testThirdAccountButtonCanBeFocusedAndPressed() {
        var pressed: [String] = []
        let row = SettingsRowAction(id: "nextendo", title: "Nextendo",
                                    secondary: ("Check status", { pressed.append("check") }),
                                    additionalButtons: [{ pressed.append("sign out") }]) { pressed.append("copy") }
        XCTAssertEqual(row.buttonCount, 3)
        XCTAssertEqual(SettingsRowAction.sideways(from: 1, by: 1, buttons: row.buttonCount), .button(2))
        XCTAssertEqual(SettingsRowAction.sideways(from: 2, by: 1, buttons: row.buttonCount), .stay)
        row.press(button: 2)
        row.press(button: 1)
        row.press(button: 0)
        XCTAssertEqual(pressed, ["sign out", "check", "copy"])
    }

    /// Eight controllers in two rows, the last one in focus: the first one leaves, every card moves up one place.
    func testAButtonIsFoundWhereverItsRowPutsIt() {
        func rows(_ ids: [String]) -> [SettingsRowAction] {
            stride(from: 0, to: ids.count, by: 4).map { start in
                let row = Array(ids[start..<min(start + 4, ids.count)])
                return SettingsRowAction(id: "cards-\(start)", title: "cards", additionalButtons: row.dropFirst().map { _ in {} },
                                         buttonIDs: row) {}
            }
        }
        let pads = (1...8).map { "pad \($0)" }
        let before = SettingsRowAction.place(ofButton: "pad 8", in: rows(pads))
        XCTAssertEqual(before?.row, 1)
        XCTAssertEqual(before?.button, 3)
        let after = SettingsRowAction.place(ofButton: "pad 8", in: rows(Array(pads.dropFirst())))
        XCTAssertEqual(after?.row, 1)
        XCTAssertEqual(after?.button, 2)
        XCTAssertEqual(SettingsRowAction.place(ofButton: "pad 5", in: rows(Array(pads.dropFirst())))?.row, 0)
        XCTAssertNil(SettingsRowAction.place(ofButton: "pad 1", in: rows(Array(pads.dropFirst()))))
    }
}
