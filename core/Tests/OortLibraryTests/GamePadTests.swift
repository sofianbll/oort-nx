import XCTest
@testable import OortLibrary

final class GamePadTests: XCTestCase {
    @MainActor func testOnlyAnEngineThatDeclaresAPadHasOne() async {
        let pad = GamePad(buttons: [.init(.east, "A")])
        let engine = PlayEngine([Silent(), Declaring(gamePad: pad)],
                                directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        XCTAssertNil(engine.gamePad(for: .steam))
        XCTAssertEqual(engine.gamePad(for: .init(rawValue: "fixture")), pad)
        XCTAssertNil(engine.gamePad(for: .init(rawValue: "unknown")))
    }

    func testAPadOfAnotherConsoleKeepsItsOwnLetters() {
        let pad = GamePad(buttons: [.init(.south, "A"), .init(.west, "B")])
        XCTAssertEqual(pad.matches(on: .xbox).map(\.held), ["A", "X"])
        XCTAssertEqual(pad.matches(on: .xbox).map(\.game), ["A", "B"])
        XCTAssertFalse(pad.matches(on: .nintendo).filter { $0.held != $0.game }.isEmpty)
    }
}

@MainActor private struct Silent: PlayAdapter {
    let source = CatalogIntegration.steam
    func availability(of target: PlayTarget) -> PlayAvailability { .unavailable(.unsupportedSource) }
    func admit(_ target: PlayTarget, profile: PlayProfile, gesture: PlayGesture) -> PlayResult { .refused(.unsupportedSource) }
}

@MainActor private struct Declaring: PlayAdapter {
    let source = CatalogIntegration(rawValue: "fixture")
    let gamePad: GamePad?
    func availability(of target: PlayTarget) -> PlayAvailability { .unavailable(.unsupportedSource) }
    func admit(_ target: PlayTarget, profile: PlayProfile, gesture: PlayGesture) -> PlayResult { .refused(.unsupportedSource) }
}
