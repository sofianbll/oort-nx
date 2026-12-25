import Foundation
import XCTest
import OortLibrary

final class GameControlsTests: XCTestCase {
    private let engine = PlayerLaunchCapabilities(keyMap: true, padMap: true)

    private func launch(_ controls: GameControls, plan: PlayerPlan? = nil, capabilities: PlayerLaunchCapabilities? = nil,
                        taken: Set<String> = []) -> [String: String] {
        PlayerLaunchEnvironment.values(plan: plan, capabilities: capabilities ?? engine, networkMode: .automatic,
                                       envFileKeys: taken, controls: controls)
    }

    /// A key on A, two buttons traded, then the defaults again: what the engine receives at each step.
    func testAChangedKeyAndButtonReachTheLaunchAndResetTakesThemBack() {
        var controls = GameControls()
        XCTAssertEqual(launch(controls), [:])

        controls.setKey(4, for: .a) // H, free
        controls.move(.b, to: .a)
        XCTAssertEqual(launch(controls), ["DM_KEYMAP": "A=4", "DM_PAD_MAP": "A=B,B=A"])
        XCTAssertEqual(launch(controls, plan: .init(mode: .inOrder)), ["DM_KEYMAP": "A=4", "DM_PAD_MAP": "A=B,B=A"])

        controls.resetKeys()
        XCTAssertEqual(launch(controls), ["DM_PAD_MAP": "A=B,B=A"])
        controls.resetButtons()
        XCTAssertEqual(launch(controls), [:])
        XCTAssertEqual(controls, GameControls())
    }

    func testAnEngineThatCannotOrAGameWithItsOwnMapReceivesNothing() {
        var controls = GameControls()
        controls.setKey(4, for: .a)
        controls.move(.b, to: .a)
        XCTAssertEqual(launch(controls, capabilities: .init(pressToJoin: true, merge: true, nickname: true)), [:])
        XCTAssertEqual(launch(controls, capabilities: .init(keyMap: true)), ["DM_KEYMAP": "A=4"])
        XCTAssertEqual(launch(controls, taken: ["DM_KEYMAP"]), ["DM_PAD_MAP": "A=B,B=A"])
        XCTAssertEqual(launch(controls, taken: ["DM_KEYMAP", "DM_PAD_MAP"]), [:])
    }

    func testATakenKeyTradesPlacesSoNoFunctionIsLost() {
        var controls = GameControls()
        controls.setKey(GameKeys.b, for: .a)
        XCTAssertEqual(controls.keyMapValue, "A=40,B=38")
        controls.setKey(GameKeys.x, for: .a)
        XCTAssertEqual(controls.input(onKey: GameKeys.x), .a)
        XCTAssertEqual(Set(GameInput.allCases.map(controls.key(for:))).count, GameInput.allCases.count)
        controls.setKey(GameKeys.a, for: .a)
        controls.setKey(GameKeys.b, for: .b)
        controls.setKey(GameKeys.x, for: .x)
        XCTAssertNil(controls.keyMapValue, "Each function back on its own key leaves nothing to send")
    }

    /// Reads the value as `key_map_parse` does (nxnative `dm/host/input_map.h`): in order, one function per key.
    func testTheEngineReadsBackTheKeysOortShows() throws {
        var controls = GameControls()
        for (code, input) in [(40, GameInput.a), (4, .b), (38, .shake), (49, .plus), (13, .down)] {
            controls.setKey(UInt16(code), for: input)
        }
        var held = Dictionary(uniqueKeysWithValues: GameInput.allCases.map { ($0.defaultKey, $0) })
        for entry in try XCTUnwrap(controls.keyMapValue).split(separator: ",") {
            let parts = entry.split(separator: "=")
            let input = try XCTUnwrap(GameInput(rawValue: String(parts[0]))), code = try XCTUnwrap(UInt16(parts[1]))
            held = held.filter { $0.value != input }
            held[code] = input
        }
        for input in GameInput.allCases { XCTAssertEqual(held[controls.key(for: input)], input, input.rawValue) }
        XCTAssertEqual(held.count, GameInput.allCases.count)
    }

    func testChoicesSurviveASaveAndDamagedOnesReadAsTheDefaults() throws {
        var settings = AppSettings()
        settings.gameControls.setKey(GameKeys.b, for: .a)
        settings.gameControls.move(.x, to: .zr)
        let again = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings))
        XCTAssertEqual(again.gameControls, settings.gameControls)
        XCTAssertEqual(SettingsReset.resetShared(.controllers, in: again).gameControls, GameControls())

        for json in ["{}", #"{"gameControls":7}"#, #"{"gameControls":{"keys":{"A":40},"buttons":{"A":"B"}}}"#,
                     #"{"gameControls":{"keys":{"A":400,"Nope":4},"buttons":{"A":"Shake","Nope":"A"}}}"#] {
            let read = try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
            XCTAssertEqual(read.gameControls, GameControls(), json)
        }
    }
}
