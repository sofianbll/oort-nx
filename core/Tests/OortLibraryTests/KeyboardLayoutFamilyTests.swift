import XCTest
@testable import OortLibrary

final class KeyboardLayoutFamilyTests: XCTestCase {
    /// What the keys at the US places of A, Q, W, Y and Z type on three Macs.
    private let macs: [KeyboardLayoutFamily: [UInt16: String]] = [
        .qwerty: [0: "a", 12: "q", 13: "w", 16: "y", 6: "z", 1: "s", 2: "d"],
        .azerty: [0: "q", 12: "a", 13: "z", 16: "y", 6: "w", 1: "s", 2: "d"],
        .qwertz: [0: "a", 12: "q", 13: "w", 16: "z", 6: "y", 1: "s", 2: "d"],
    ]

    func testTheFamilyComesFromWhatTheKeysType() {
        for (family, keys) in macs {
            XCTAssertEqual(KeyboardLayoutFamily.detect { keys[$0] }, family)
        }
        // A layout that types nothing usable (Dvorak, a missing layout) keeps the US letters.
        XCTAssertEqual(KeyboardLayoutFamily.detect { _ in nil }, .qwerty)
        XCTAssertEqual(KeyboardLayoutFamily.detect { [12: "'", 13: ",", 16: "f"][$0] }, .qwerty)
    }

    func testGameKeysAreNamedByWhatTheMacPrintsAtTheirPlace() {
        let azerty = macs[.azerty]!
        XCTAssertEqual(GameKeys.names(GameKeys.leftStick) { azerty[$0] }, "Z Q S D")
        XCTAssertEqual(GameKeys.name(GameKeys.l) { azerty[$0] }, "A")
        XCTAssertEqual(GameKeys.name(GameKeys.zl) { azerty[$0] }, "W")
        XCTAssertEqual(GameKeys.names(GameKeys.leftStick, typed: { macs[.qwerty]![$0] }, separator: " · "), "W · A · S · D")
        XCTAssertEqual(GameKeys.name(GameKeys.zl) { macs[.qwertz]![$0] }, "Y")
        // Nothing, a control character or two letters fall back to the US name.
        XCTAssertEqual(GameKeys.name(GameKeys.a) { _ in nil }, "J")
        XCTAssertEqual(GameKeys.name(GameKeys.b) { _ in "\u{10}" }, "K")
        XCTAssertEqual(GameKeys.name(GameKeys.x) { _ in "ab" }, "U")
    }

    func testTheChoiceCyclesAndFollowsTheMacOnlyWhenAsked() {
        XCTAssertEqual(OnScreenKeyboardChoice.likeTheMac.family(mac: .azerty), .azerty)
        XCTAssertEqual(OnScreenKeyboardChoice.qwerty.family(mac: .azerty), .qwerty)
        XCTAssertEqual(OnScreenKeyboardChoice.likeTheMac.stepped(-1), .qwertz)
        XCTAssertEqual(OnScreenKeyboardChoice.qwertz.stepped(1), .likeTheMac)
    }

    func testSettingsWithoutTheChoiceFollowTheMac() throws {
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.onScreenKeyboard, .likeTheMac)
        var settings = decoded
        settings.onScreenKeyboard = .azerty
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(again.onScreenKeyboard, .azerty)
    }
}
