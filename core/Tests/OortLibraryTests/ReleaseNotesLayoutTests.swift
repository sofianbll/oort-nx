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

    func testTheDialogShowsTheShortSummaryInThePlayersLanguage() {
        XCTAssertEqual(ReleaseNotesLayout.excerpt(body, language: .french), "#### Corrigé\n\n- Jouer repart.")
        for language in [AppLanguage.english, .german] {
            XCTAssertEqual(ReleaseNotesLayout.excerpt(body, language: language), "#### Fixed\n\n- Play works again.")
        }
        XCTAssertEqual(ReleaseNotesLayout.excerpt(body.replacingOccurrences(of: "\n", with: "\r\n"), language: .french),
                       "#### Corrigé\n\n- Jouer repart.", "GitHub's editor ends lines with CRLF")
    }

    func testWithoutASummaryTheDialogShowsTheNotesOfThePlayersLanguage() {
        let older = body.replacingOccurrences(of: "### En bref", with: "### Nouveautés")
            .replacingOccurrences(of: "### In short", with: "### Added")
        let french = ReleaseNotesLayout.excerpt(older, language: .french)
        XCTAssertTrue(french.hasPrefix("Basé sur Arcane."))
        XCTAssertTrue(french.hasSuffix("- Sur Mac, **Jouer** repart après un plantage."))
        XCTAssertFalse(french.contains("English") || french.contains("Based"))
        XCTAssertFalse(ReleaseNotesLayout.excerpt(older, language: .spanish).contains("Basé"))
    }

    func testNotesWithoutLanguagesOrWithoutThePlayersStayWhole() {
        XCTAssertEqual(ReleaseNotesLayout.excerpt("Fixes.\n\n- One.", language: .french), "Fixes.\n\n- One.")
        XCTAssertEqual(ReleaseNotesLayout.excerpt("## In English\n\n- One.", language: .french), "- One.")
        XCTAssertEqual(ReleaseNotesLayout.excerpt("## En français\n\n- Un.", language: .english), "## En français\n\n- Un.")
        XCTAssertEqual(ReleaseNotesLayout.excerpt("## En français\n\n### En bref\n\n### Correctifs\n\n- Un.", language: .french),
                       "### En bref\n\n### Correctifs\n\n- Un.", "an empty summary hides nothing")
    }

    func testALanguageWithoutItemsIsStillThePlayersLanguage() {
        let notes = "## En français\n\n### À savoir\n\nPas essayé.\n\n## In English\n\n### Fixed\n\n- One."
        XCTAssertEqual(ReleaseNotesLayout.excerpt(notes, language: .french), "### À savoir\n\nPas essayé.")
    }

    func testAnIndentedHeadingEndsTheSummary() {
        let notes = "## En français\n\n### En bref\n\n- Court.\n\n  ### Correctifs\n\n- Long."
        XCTAssertEqual(ReleaseNotesLayout.excerpt(notes, language: .french), "- Court.")
    }
}
