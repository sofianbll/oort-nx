import XCTest
import OortLibrary
@testable import OortMac

/// Real layouts macOS ships, read whether this Mac uses them or not.
final class MacKeyboardLayoutTests: XCTestCase {
    func testAFrenchMacPlaysWithZQSD() throws {
        let french = try XCTUnwrap(MacKeyboardLayout(id: "com.apple.keylayout.French"))
        XCTAssertEqual(french.family, .azerty)
        XCTAssertEqual(french.names(GameKeys.leftStick), "Z Q S D")
        // The number row keeps its small é, è, ç; a letter is printed as a capital.
        XCTAssertEqual([19, 26, 25, 12].map(french.printed), ["é", "è", "ç", "A"])
        XCTAssertEqual(french.names([GameKeys.l, GameKeys.r, GameKeys.zl, GameKeys.zr]), "A E W C")
        XCTAssertEqual(french.names([GameKeys.a, GameKeys.b, GameKeys.x, GameKeys.y]), "J K U I")
    }

    func testAUSMacKeepsTheEnginesNames() throws {
        let us = try XCTUnwrap(MacKeyboardLayout(id: "com.apple.keylayout.US"))
        XCTAssertEqual(us.family, .qwerty)
        XCTAssertEqual(us.names(GameKeys.leftStick), "W A S D")
        XCTAssertEqual(us.names([GameKeys.l, GameKeys.r, GameKeys.zl, GameKeys.zr]), "Q E Z C")
    }

    func testAGermanMacSwapsZAndY() throws {
        let german = try XCTUnwrap(MacKeyboardLayout(id: "com.apple.keylayout.German"))
        XCTAssertEqual(german.family, .qwertz)
        XCTAssertEqual(german.name(GameKeys.zl), "Y")
    }
}
