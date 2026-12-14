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

    // MARK: Focus when the rows change (a controller unplugs)

    /// Controller cards `perRow` to a row, as the Controllers page lays them out.
    private func cards(_ ids: [String], perRow: Int = 4) -> [SettingsRowAction] {
        stride(from: 0, to: ids.count, by: perRow).map { start in
            let row = Array(ids[start..<min(start + perRow, ids.count)])
            return SettingsRowAction(id: "cards-\(start)", title: "cards", additionalButtons: row.dropFirst().map { _ in {} },
                                     buttonIDs: row) {}
        }
    }

    private func pads(_ numbers: ClosedRange<Int>) -> [String] { numbers.map { "pad \($0)" } }

    private func refocus(_ row: Int, _ button: Int, from old: [SettingsRowAction], to new: [SettingsRowAction],
                         rowsFocused: Bool = true) -> SettingsRowAction.Focus {
        SettingsRowAction.refocus(row: row, button: button, rowsFocused: rowsFocused, from: old, to: new)
    }

    func testEightControllersToSevenKeepTheChosenCard() {
        let before = cards(pads(1...8)), after = cards(pads(2...8))
        // Pad 8 is the last card of the second row; once pad 1 is gone it is the third.
        XCTAssertEqual(refocus(1, 3, from: before, to: after), .init(row: 1, button: 2))
        // Pad 3 is the third card of the first row; it becomes the second.
        XCTAssertEqual(refocus(0, 2, from: before, to: after), .init(row: 0, button: 1))
    }

    func testThreeCardsToTwoMoveTheChosenCardToTheFirstRow() {
        let before = cards(pads(1...3), perRow: 2), after = cards(pads(2...3), perRow: 2)
        XCTAssertEqual(refocus(1, 0, from: before, to: after), .init(row: 0, button: 1))
        XCTAssertEqual(refocus(0, 1, from: before, to: after), .init(row: 0, button: 0))
    }

    func testChosenCardGoneFallsBackToTheFirstButtonOfItsRow() {
        // Pad 5 starts the second row and unplugs: that row is now pads 6 to 8, and the first of them has the focus.
        let before = cards(pads(1...8)), after = cards(pads(1...8).filter { $0 != "pad 5" })
        XCTAssertEqual(refocus(1, 0, from: before, to: after), .init(row: 1, button: 0))
        // Pad 7, in the middle of that row, unplugs while it is chosen.
        let withoutSeven = cards(pads(1...8).filter { $0 != "pad 7" })
        XCTAssertEqual(refocus(1, 2, from: before, to: withoutSeven), .init(row: 1, button: 0))
    }

    func testRowElsewhereIsUntouched() {
        let before = cards(pads(1...8)), after = cards(pads(1...7))
        // The first row has the same four cards: the choice has not moved.
        XCTAssertEqual(refocus(0, 2, from: before, to: after), .init(row: 0, button: 2))
        XCTAssertEqual(refocus(1, 1, from: before, to: after), .init(row: 1, button: 1))
    }

    func testTwoButtonRowWhereOneButtonDisappears() {
        func row(_ buttons: [String]) -> [SettingsRowAction] {
            [SettingsRowAction(id: "engine", title: "engine", additionalButtons: buttons.dropFirst().map { _ in {} },
                               buttonIDs: buttons) {}]
        }
        // The second button is chosen and the first goes: it is the only one left, so the first.
        XCTAssertEqual(refocus(0, 1, from: row(["update", "back"]), to: row(["back"])), .init(row: 0, button: 0))
        // The second button is chosen and it goes: back to the first.
        XCTAssertEqual(refocus(0, 1, from: row(["update", "back"]), to: row(["update"])), .init(row: 0, button: 0))
        // Nothing changes: it stays where it is.
        XCTAssertEqual(refocus(0, 1, from: row(["update", "back"]), to: row(["update", "back"])), .init(row: 0, button: 1))
    }

    func testRowThatLeavesClampsToTheLastRow() {
        let before = cards(pads(1...12)), after = cards(pads(1...8))
        XCTAssertEqual(refocus(2, 3, from: before, to: after), .init(row: 1, button: 0))
    }

    func testEmptyListsAndFocusOutsideTheRows() {
        let rows = cards(pads(1...8))
        XCTAssertEqual(refocus(1, 3, from: rows, to: []), .init(row: 0, button: 0))
        XCTAssertEqual(refocus(0, 0, from: [], to: []), .init(row: 0, button: 0))
        XCTAssertEqual(refocus(0, 0, from: [], to: rows), .init(row: 0, button: 0))
        // The sidebar has the focus: the row index stays (inside the new list), and no button is carried over.
        XCTAssertEqual(refocus(1, 3, from: rows, to: cards(pads(2...8)), rowsFocused: false), .init(row: 1, button: 0))
    }
}
