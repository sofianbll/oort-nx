import XCTest
@testable import OortLibrary

final class ReleaseNotesLayoutTests: XCTestCase {
    func testNotesKeepOneEntryPerLineSoScrollingByLineStillWorks() {
        let notes = "Intro.\n\n### Engine\n- Updated **nxnative** to `4a0551e4`.\n* Star item\n• Dot item\n  - Indented item"
        let lines = ReleaseNotesLayout.lines(notes)
        XCTAssertEqual(lines.count, notes.components(separatedBy: "\n").count)
        XCTAssertEqual(lines.map(\.kind), [.text, .blank, .heading, .item, .item, .item, .item])
        XCTAssertEqual(lines[2].text, "Engine")
        XCTAssertEqual(lines[3].text, "Updated **nxnative** to `4a0551e4`.", "inline Markdown stays for the dialog")
        XCTAssertEqual(lines[6].text, "Indented item")
    }

    func testOnlyAMarkerFollowedBySpaceMakesAnItem() {
        XCTAssertEqual(ReleaseNotesLayout.lines("-flag stays text").first?.kind, .text)
        XCTAssertEqual(ReleaseNotesLayout.lines("**Bold** line").first?.kind, .text)
        XCTAssertEqual(ReleaseNotesLayout.lines("#### Deep heading").first, .init(kind: .heading, text: "Deep heading"))
    }

    private let body = """
    ## En français

    Basé sur Arcane.

    ### En bref

    #### Corrigé

    - Jouer repart.

    ### Correctifs

    - Sur Mac, **Jouer** repart après un plantage.

    ## In English

    Based on Arcane.

    ### In short

    #### Fixed

    - Play works again.

    ### Fixed

    - On Mac, **Play** works again after a crash.
    """

    func testTheDialogKeepsTheDetailsInThePlayersLanguageEvenWhenThereIsASummary() {
        let french = ReleaseNotesLayout.content(body.replacingOccurrences(of: "\n", with: "\r\n"), language: .french)
        XCTAssertEqual(french.highlight, "Jouer repart.")
        XCTAssertTrue(french.details.hasSuffix("- Sur Mac, **Jouer** repart après un plantage."), french.details)
        XCTAssertFalse(french.details.contains("Based on Arcane.") || french.details.contains("- Jouer repart."))
        for language in AppLanguage.allCases where language != .french {
            let english = ReleaseNotesLayout.content(body, language: language)
            XCTAssertEqual(english.highlight, "Play works again.")
            XCTAssertTrue(english.details.hasSuffix("- On Mac, **Play** works again after a crash."), english.details)
            XCTAssertFalse(english.details.contains("Basé sur Arcane.") || english.details.contains("- Play works again."))
            XCTAssertEqual(english.englishFallback, language != .english && language != .automatic)
        }
    }

    func testAnEmptyOrDuplicateTranslationFallsBackToEnglish() {
        let english = "## In English\n\n### Fixed\n- Play works."
        let fallback = ReleaseNotesLayout.content("## En français\n\n### Corrigé\n\n" + english, language: .french)
        XCTAssertEqual(fallback.details, "### Fixed\n- Play works.")
        XCTAssertTrue(fallback.englishFallback)
        let duplicate = "## En français\n- Premier.\n## En français\n- Second.\n" + english
        XCTAssertEqual(ReleaseNotesLayout.content(duplicate, language: .french), fallback)
    }

    func testAnExampleInsideACodeBlockIsNotALanguageSection() {
        let notes = "```md\n## En français\n- An example.\n```\n" + body
        XCTAssertTrue(ReleaseNotesLayout.content(notes, language: .french).details.contains("Sur Mac"))
        let summary = "## In English\n### In short\n~~~md\n- Example.\n~~~\n- Actual change."
        XCTAssertEqual(ReleaseNotesLayout.content(summary, language: .english).highlight, "Actual change.")
    }

    func testWithoutASummaryTheDialogShowsTheNotesOfThePlayersLanguage() {
        let older = body.replacingOccurrences(of: "### En bref", with: "### Nouveautés")
            .replacingOccurrences(of: "### In short", with: "### Added")
        let french = ReleaseNotesLayout.content(older, language: .french).details
        XCTAssertTrue(french.hasPrefix("Basé sur Arcane."))
        XCTAssertTrue(french.hasSuffix("- Sur Mac, **Jouer** repart après un plantage."))
        XCTAssertFalse(french.contains("English") || french.contains("Based"))
        XCTAssertFalse(ReleaseNotesLayout.content(older, language: .spanish).details.contains("Basé"))
    }

    func testNotesWithoutLanguagesOrWithoutThePlayersStayWhole() {
        let older = "### En bref\r\n  - Un.\r\n\r\n### Fixed\r\n- One."
        let raw = ReleaseNotesLayout.content(older, language: .french)
        XCTAssertEqual(raw.details, older)
        XCTAssertNil(raw.highlight)
        XCTAssertEqual(ReleaseNotesLayout.content("## In English\n\n- One.", language: .french).details, "- One.")
        XCTAssertEqual(ReleaseNotesLayout.content("## En français\n\n- Un.", language: .english).details, "")
        XCTAssertEqual(ReleaseNotesLayout.content("## En français\n\n### En bref\n\n### Correctifs\n\n- Un.", language: .french).details,
                       "### En bref\n\n### Correctifs\n\n- Un.", "an empty summary hides nothing")
    }

    func testALanguageWithoutItemsIsStillThePlayersLanguage() {
        let notes = "## En français\n\n### À savoir\n\nPas essayé.\n\n## In English\n\n### Fixed\n\n- One."
        XCTAssertEqual(ReleaseNotesLayout.content(notes, language: .french).details, "### À savoir\n\nPas essayé.")
    }

    func testAnIndentedHeadingEndsTheSummary() {
        let notes = "## En français\n\n### En bref\n\n- Court.\n\n  ### Correctifs\n\n- Long."
        let french = ReleaseNotesLayout.content(notes, language: .french)
        XCTAssertEqual(french.highlight, "Court.")
        XCTAssertEqual(french.details, "### Correctifs\n\n- Long.")
    }

    func testSummaryOnlyKeepsTheOtherItemsAndNeverShowsMetadata() {
        let notes = "## In English\n### In short\n- First.\n- Second.\n<!-- nxlibrary-requires xcode=27.2 -->"
        let english = ReleaseNotesLayout.content(notes, language: .english)
        XCTAssertEqual(english.highlight, "First.")
        XCTAssertEqual(english.details, "- Second.")
    }

    func testAnotherPublishedLanguageWinsOverEnglishAndStopsAtTheNextLanguage() {
        let notes = "## Deutsch\n- Änderung.\n## Other language\n- No.\n## In English\n- Change."
        XCTAssertEqual(ReleaseNotesLayout.content(notes, language: .german).details, "- Änderung.")
        XCTAssertEqual(ReleaseNotesLayout.content(notes, language: .italian).details, "- Change.")
    }
}
