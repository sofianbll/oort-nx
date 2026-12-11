import XCTest
@testable import OortLibrary

final class KeyboardPlaysTests: XCTestCase {
    func testMissingOrUnknownChoiceKeepsTheKeyboardWithPlayerOne() throws {
        for json in ["{}", #"{"keyboardPlays":"unknown"}"#] {
            let settings = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            XCTAssertEqual(settings.keyboardPlays, .withPlayerOne, json)
        }
    }

    func testOwnPlayerRoundTripsWithItsOriginalSavedValue() throws {
        struct SavedChoice: Decodable {
            let keyboardPlays: String
        }
        var settings = AppSettings()
        settings.keyboardPlays = .ownPlayer
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(KeyboardPlays.ownPlayer.rawValue, "ownPlayer")
        XCTAssertEqual(try JSONDecoder().decode(SavedChoice.self, from: data).keyboardPlays, "ownPlayer")
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data).keyboardPlays, .ownPlayer)
    }

    func testEngineOptionIsOnlySetForItsOwnPlayer() {
        XCTAssertEqual(KeyboardPlays.engineKey, "DM_KBD_PLAYER")
        XCTAssertEqual(KeyboardPlays.ownPlayer.engineValue, "own")
        XCTAssertNil(KeyboardPlays.withPlayerOne.engineValue)
    }

    func testSteppingAlternatesInBothDirections() {
        for step in [1, -1] {
            XCTAssertEqual(KeyboardPlays.withPlayerOne.stepped(step), .ownPlayer)
            XCTAssertEqual(KeyboardPlays.ownPlayer.stepped(step), .withPlayerOne)
        }
    }

    func testResettingControllersRestoresTheKeyboardDefault() {
        var settings = AppSettings()
        settings.keyboardPlays = .ownPlayer
        XCTAssertEqual(SettingsReset.resetShared(.controllers, in: settings).keyboardPlays, .withPlayerOne)
        XCTAssertEqual(SettingsReset.resetShared(.navigation, in: settings).keyboardPlays, .ownPlayer)
    }
}
