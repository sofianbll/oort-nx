import XCTest
import OortLibrary
import NxnativeAdapter

final class GamePadNxnativeTests: XCTestCase {
    func testEveryPlaceHasOneMatch() {
        for pad in [ConnectedPad.xbox, .playstation, .nintendo, .other] {
            let matches = GamePad.nxnative.matches(on: pad)
            XCTAssertEqual(Set(matches.map(\.place)), Set(GamePad.Place.allCases))
            XCTAssertEqual(Set(matches.map(\.place)).count, matches.count)
            XCTAssertEqual(Set(matches.map(\.button)).count, matches.count)
            XCTAssertEqual(Set(matches.map(\.held)).count, matches.count)
        }
        XCTAssertEqual(GamePad.nxnative.matches(on: .none), [])
    }

    func testXboxReadsTheSwitchByPlace() {
        XCTAssertEqual(letters(on: .xbox), [
            "B": "A", "A": "B", "Y": "X", "X": "Y", "LB": "L", "RB": "R", "LT": "ZL", "RT": "ZR",
            "LSB": "L3", "RSB": "R3", "Menu": "+", "View": "−", "↑": "↑", "↓": "↓", "←": "←", "→": "→",
        ])
        XCTAssertEqual(letters(on: .other), letters(on: .xbox))
    }

    func testPlayStationReadsTheSwitchByPlace() {
        XCTAssertEqual(letters(on: .playstation), [
            "○": "A", "✕": "B", "△": "X", "□": "Y", "L1": "L", "R1": "R", "L2": "ZL", "R2": "ZR",
            "L3": "L3", "R3": "R3", "Options": "+", "Create": "−", "↑": "↑", "↓": "↓", "←": "←", "→": "→",
        ])
    }

    func testNintendoUsesTheSameFaces() {
        let faces: [GamePad.Place: ControllerButton] = [.east: .a, .south: .b, .north: .x, .west: .y]
        for match in GamePad.nxnative.matches(on: .nintendo) {
            XCTAssertEqual(match.held, match.game)
            if let button = faces[match.place] { XCTAssertEqual(match.button, button) }
        }
    }

    private func letters(on pad: ConnectedPad) -> [String: String] {
        GamePad.nxnative.matches(on: pad).reduce(into: [:]) { $0[$1.held] = $1.game }
    }
}
