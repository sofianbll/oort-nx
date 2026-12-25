import XCTest
import OortLibrary
@testable import NxnativeAdapter

final class ControllerPromptTextTests: XCTestCase {
    override func tearDown() { L10n.setContext(AppLocale(language: .english, region: "US")) }

    private func lines(_ language: AppLanguage) -> [String] {
        L10n.setContext(AppLocale(language: language, region: nil))
        return LaunchService.controllerPromptText.components(separatedBy: "\n")
    }

    func testCardTextInEnglishAndFrench() {
        XCTAssertEqual(LaunchService.controllerPromptTextKey, "DM_CTRL_PROMPT_TEXT")
        XCTAssertEqual(lines(.english), ["{min} players wanted", "Press a button on each controller to join.",
                                         "Players: {joined} of {min}", "Done", "Cancel"])
        XCTAssertEqual(lines(.french), ["Joueurs nécessaires : {min}",
                                        "Appuie sur un bouton de chaque manette pour rejoindre la partie.",
                                        "Joueurs : {joined} sur {min}", "Terminé", "Annuler"])
    }

    func testEveryLanguageKeepsFiveLinesAndTheEngineTokens() {
        let english = lines(.english)
        for language in AppLanguage.allCases where language != .automatic {
            let text = lines(language)
            XCTAssertEqual(text.count, 5, "\(language)")
            guard text.count == 5 else { continue }
            XCTAssertTrue(text[0].contains("{min}"), "\(language)")
            XCTAssertTrue(text[2].contains("{min}") && text[2].contains("{joined}"), "\(language)")
            for (index, line) in text.enumerated() {
                XCTAssertFalse(line.isEmpty, "\(language)")
                XCTAssertLessThan(line.utf8.count, 256, "\(language)")
                if language != .english && index < 3 { XCTAssertNotEqual(line, english[index], "\(language)") }
            }
        }
    }

    func testFrenchTextReachesTheLauncher() {
        L10n.setContext(AppLocale(language: .french, region: nil))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSpoken-\(UUID())")
        let game = makeGame(in: root)
        let launcher = LaunchServiceTests.FakeLauncher()
        LaunchService(launcher: launcher).launch(
            appURL: game.url, environment: LaunchService.spoken(["DM_X": "1"], for: game, support: root)
        ) { XCTAssertTrue($0.accepted) }
        XCTAssertEqual(launcher.environment["DM_X"], "1")
        XCTAssertEqual(launcher.environment[LaunchService.controllerPromptTextKey], LaunchService.controllerPromptText)
        XCTAssertEqual(launcher.environment[LaunchService.quitTextKey], LaunchService.quitText(gameName: game.name))
    }

    func testPersonalTextIsNotMaskedByADefault() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSpokenEnv-\(UUID())")
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let game = makeGame(in: root)
        let support = root.appendingPathComponent("Library/Application Support/nxnative")
        let file = support.appendingPathComponent(title).appendingPathComponent("env.txt")
        let prompt = LaunchService.controllerPromptTextKey, quit = LaunchService.quitTextKey

        try write("# \(prompt)=commented\nDM_FPS_TARGET=30\n", to: file)
        XCTAssertNotNil(LaunchService.spoken([:], for: game, support: support)[prompt])

        try write(" \(prompt) = own\r\nDM_FPS_TARGET=30\n", to: file)
        let spoken = LaunchService.spoken(["HOME": root.path], for: game)
        XCTAssertNil(spoken[prompt])
        XCTAssertNotNil(spoken[quit])
        try write("\(quit)=\n", to: game.url.appendingPathComponent("Contents/Resources/dm/env.txt"))
        XCTAssertTrue(LaunchService.spoken([:], for: game, support: support).isEmpty)
        XCTAssertEqual(LaunchService.spoken([prompt: "given"], for: game, support: support), [prompt: "given"])

        let other = PortedGame(name: "Other", url: root.appendingPathComponent("Other.bundle"), platform: .macApp,
                               sizeBytes: 1, modificationDate: .now, titleId: "0100000000000002")
        XCTAssertEqual(Set(LaunchService.spoken([:], for: other, support: support).keys), [prompt, quit])
    }

    private let title = "0100000000000001"

    private func makeGame(in root: URL) -> PortedGame {
        PortedGame(name: "Still Harbor", url: root.appendingPathComponent("Game.bundle"), platform: .macApp,
                   sizeBytes: 1, modificationDate: .now, titleId: title)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
