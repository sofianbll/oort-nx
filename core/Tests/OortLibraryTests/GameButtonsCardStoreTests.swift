import XCTest
@testable import OortLibrary

final class GameButtonsCardStoreTests: XCTestCase {
    private let game = UUID()
    private let players = [GameButtonsCard.Player(number: 1, model: "dualsense", needsTranslation: true),
                           GameButtonsCard.Player(number: 2, model: "xbox", needsTranslation: true)]

    private func defaults() throws -> UserDefaults {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("buttons-\(UUID())")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        return try XCTUnwrap(UserDefaults(suiteName: root.appendingPathComponent("prefs").path))
    }

    @MainActor func testWhatWasShownOrStoppedSurvivesReopening() async throws {
        let suite = try defaults()
        let store = GameButtonsCardStore(defaults: suite)
        XCTAssertEqual(store.card.players(toShowIn: game, among: players), [1, 2])
        store.markShown(game: game, model: "dualsense")
        store.stop(model: "xbox")
        let reopened = GameButtonsCardStore(defaults: suite)
        XCTAssertEqual(reopened.card.players(toShowIn: game, among: players), [])
        XCTAssertEqual(reopened.card.players(toShowIn: UUID(), among: players), [1])
    }

    @MainActor func testUnreadableContentShowsTheCardThenIsReplaced() async throws {
        let suite = try defaults()
        let store = GameButtonsCardStore(defaults: suite)
        let broken: [Any] = ["broken", 3, Data("{".utf8), Data(#"{"shown":{"xbox":["no"]},"stopped":[]}"#.utf8)]
        for value in broken {
            suite.set(value, forKey: GameButtonsCardStore.storageKey)
            XCTAssertEqual(store.card.players(toShowIn: game, among: players), [1, 2])
            store.markShown(game: game, model: "dualsense")
            XCTAssertEqual(store.card.players(toShowIn: game, among: players), [2])
        }
    }
}
