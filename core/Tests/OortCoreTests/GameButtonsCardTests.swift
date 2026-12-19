import XCTest
@testable import OortCore

final class GameButtonsCardTests: XCTestCase {
    private let game = UUID()
    private var card = GameButtonsCard()

    private func player(_ number: Int, _ model: String?, needsTranslation: Bool = true) -> GameButtonsCard.Player {
        .init(number: number, model: model, needsTranslation: needsTranslation)
    }

    func testShownTheFirstTimeOnlyForThisGameAndModel() {
        XCTAssertEqual(card.players(toShowIn: game, among: [player(1, "dualsense")]), [1])
        card.markShown(game: game, model: "dualsense")
        XCTAssertEqual(card.players(toShowIn: game, among: [player(1, "dualsense"), player(2, "xbox")]), [2])
        XCTAssertEqual(card.players(toShowIn: UUID(), among: [player(1, "dualsense")]), [1])
    }

    func testAStoppedModelIsSilentInEveryGameAndLeavesTheOthers() {
        card.stop(model: "dualsense")
        for game in [game, UUID()] {
            XCTAssertEqual(card.players(toShowIn: game, among: [player(1, "dualsense"), player(2, "xbox")]), [2])
        }
    }

    func testTwoPlayersWithTheSameModelGetATabEach() {
        XCTAssertEqual(card.players(toShowIn: game, among: [player(1, "xbox"), player(2, "xbox")]), [1, 2])
    }

    func testNoCardWithoutAKnownControllerOrAnythingToTranslate() {
        XCTAssertEqual(card.players(toShowIn: game, among: []), [])
        XCTAssertEqual(card.players(toShowIn: game, among: [player(1, nil), player(2, ""),
                                                           player(3, "pro controller", needsTranslation: false)]), [])
    }
}
