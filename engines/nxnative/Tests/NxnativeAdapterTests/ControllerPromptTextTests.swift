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
        XCTAssertEqual(lines(.french), ["Joueurs nécessaires : {min}", "Appuie sur un bouton de chaque manette pour rejoindre la partie.",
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

    private let title = "0100000000000001"

    private func makeGame(in root: URL) -> PortedGame {
        PortedGame(name: "Tomb", url: root.appendingPathComponent("Game.app"), platform: .macApp, sizeBytes: 1,
                   modificationDate: Date(), titleId: title)
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// What the game receives from Oort: both texts, with the five lines, reaching the process the launcher opens.
    func testTheLauncherReceivesBothTexts() throws {
        L10n.setContext(AppLocale(language: .french, region: nil))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSpoken-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let game = makeGame(in: root)
        let launcher = LaunchServiceTests.FakeLauncher()
        LaunchService(launcher: launcher).launch(
            appURL: game.url, environment: LaunchService.spoken(["DM_X": "1"], for: game, support: root.appendingPathComponent("support"))
        ) { XCTAssertTrue($0.accepted) }
        XCTAssertEqual(launcher.environment["DM_X"], "1")
        XCTAssertEqual(launcher.environment[LaunchService.controllerPromptTextKey]?.components(separatedBy: "\n").count, 5)
        XCTAssertEqual(launcher.environment[LaunchService.controllerPromptTextKey], LaunchService.controllerPromptText)
        XCTAssertEqual(launcher.environment[LaunchService.quitTextKey], LaunchService.quitText(gameName: "Tomb"))
    }

    /// The launcher (dm/mac/launcher.c) keeps a variable that is already set, so a text the game's env.txt sets is not sent.
    func testALineOfTheGamesEnvFileIsNotHidden() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("NXSpokenEnv-\(UUID())")
        defer { try? FileManager.default.removeItem(at: root) }
        let support = root.appendingPathComponent("support")
        let game = makeGame(in: root)
        let prompt = LaunchService.controllerPromptTextKey, quit = LaunchService.quitTextKey

        try write("# \(prompt)=commented\nDM_FPS_TARGET=30\n", to: support.appendingPathComponent("\(title)/env.txt"))
        var spoken = LaunchService.spoken([:], for: game, support: support)
        XCTAssertNotNil(spoken[prompt], "a comment and another key change nothing")
        XCTAssertNotNil(spoken[quit])

        try write(" \(prompt) = own\r\nDM_FPS_TARGET=30\n", to: support.appendingPathComponent("\(title)/env.txt"))
        spoken = LaunchService.spoken([:], for: game, support: support)
        XCTAssertNil(spoken[prompt], "the data folder's env.txt sets it")
        XCTAssertNotNil(spoken[quit])

        try write("\(quit)=mine\n", to: game.url.appendingPathComponent("Contents/Resources/dm/env.txt"))
        spoken = LaunchService.spoken([:], for: game, support: support)
        XCTAssertNil(spoken[prompt])
        XCTAssertNil(spoken[quit], "so does the app's env.txt")
        XCTAssertEqual(spoken.count, 0)

        let other = PortedGame(name: "Other", url: root.appendingPathComponent("Other.app"), platform: .macApp, sizeBytes: 1,
                               modificationDate: Date(), titleId: "0100000000000002")
        XCTAssertEqual(Set(LaunchService.spoken([:], for: other, support: support).keys), [prompt, quit], "another game keeps both")
        XCTAssertEqual(LaunchService.spoken([prompt: "given"], for: other, support: support)[prompt], "given", "what the caller gives stays")
    }

    func testEveryGameStartedFromOortGetsIt() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let launch = try String(contentsOf: root.appendingPathComponent("apps/mac/OortMac/ViewModels/AppViewModel+Launch.swift"), encoding: .utf8)
        XCTAssertTrue(launch.contains("LaunchService.spoken(environment, for: game)"))
        XCTAssertTrue(launch.contains("launchService.launch(appURL: native.url, environment: spoken,"))
    }
}
