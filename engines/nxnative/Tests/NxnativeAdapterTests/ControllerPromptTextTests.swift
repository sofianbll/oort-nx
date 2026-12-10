import XCTest
import OortLibrary
@testable import NxnativeAdapter

final class ControllerPromptTextTests: XCTestCase {
    override func tearDown() { L10n.setContext(AppLocale(language: .english, region: "US")) }

    private let languages = AppLanguage.allCases.filter { $0 != .automatic }

    private func lines(_ language: AppLanguage) -> [String] {
        L10n.setContext(AppLocale(language: language, region: nil))
        return LaunchService.controllerPromptText.components(separatedBy: "\n")
    }

    /// The engine's own texts (dm/host/ctrl_prompt.h, cp_text_default): English changes nothing on the card.
    func testEnglishIsTheEnginesOwnText() {
        XCTAssertEqual(LaunchService.controllerPromptTextKey, "DM_CTRL_PROMPT_TEXT")
        XCTAssertEqual(lines(.english), ["{min} players wanted", "Press a button on each controller to join.",
                                         "Players: {joined} of {min}", "Done", "Cancel"])
    }

    func testFrenchCardSpeaksToThePlayer() {
        XCTAssertEqual(lines(.french), ["Joueurs attendus : {min}", "Appuie sur un bouton de chaque manette pour rejoindre la partie.",
                                        "Joueurs : {joined} sur {min}", "Terminé", "Annuler"])
    }

    /// The engine reads one text per line, replaces {min}, {max} and {joined}, keeps its own for an empty line and cuts at 255 bytes.
    func testEveryLanguageKeepsFiveLinesAndTheNumbersTheEngineFills() {
        L10n.setContext(AppLocale(language: .english, region: nil))
        let english = LaunchService.controllerPromptText.components(separatedBy: "\n")
        for language in languages {
            let text = lines(language)
            XCTAssertEqual(text.count, 5, "\(language)")
            guard text.count == 5 else { continue }
            XCTAssertTrue(text[0].contains("{min}"), "\(language) title")
            XCTAssertTrue(text[2].contains("{joined}") && text[2].contains("{min}"), "\(language) count")
            for (index, line) in text.enumerated() {
                XCTAssertFalse(line.isEmpty, "\(language) line \(index)")
                XCTAssertNil(line.rangeOfCharacter(from: .newlines), "\(language) line \(index)")
                XCTAssertLessThan(line.utf8.count, 256, "\(language) line \(index)")
            }
            if language != .english { for index in 0..<3 { XCTAssertNotEqual(text[index], english[index], "\(language) line \(index)") } }
        }
    }

    func testBothSpokenTextsAreSentAndThePlayersOwnValueStays() {
        L10n.setContext(AppLocale(language: .french, region: nil))
        let spoken = LaunchService.spoken(["DM_X": "1"], gameName: "Tomb")
        XCTAssertEqual(spoken["DM_X"], "1")
        XCTAssertEqual(spoken[LaunchService.controllerPromptTextKey], LaunchService.controllerPromptText)
        XCTAssertEqual(spoken[LaunchService.quitTextKey], LaunchService.quitText(gameName: "Tomb"))

        let own = LaunchService.spoken([LaunchService.controllerPromptTextKey: "own", LaunchService.quitTextKey: "mine"], gameName: "Tomb")
        XCTAssertEqual(own[LaunchService.controllerPromptTextKey], "own")
        XCTAssertEqual(own[LaunchService.quitTextKey], "mine")
    }

    func testEveryGameStartedFromOortGetsIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let launch = try String(contentsOf: root.appendingPathComponent("apps/mac/OortMac/ViewModels/AppViewModel+Launch.swift"), encoding: .utf8)
        XCTAssertTrue(launch.contains("LaunchService.spoken(environment, gameName: game.name)"))
        XCTAssertTrue(launch.contains("launchService.launch(appURL: native.url, environment: spoken,"))
    }
}
