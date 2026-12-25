import XCTest
@testable import OortLibrary

/// Which languages a person has read, and what the player is told of the others.
final class TranslationReviewTests: XCTestCase {
    func testEnglishAndFrenchAreReviewedAndTheOthersAreNot() {
        for language in AppLanguage.allCases where language != .automatic {
            XCTAssertEqual(TranslationReview.of(language), [.english, .french].contains(language) ? .reviewed : .ai, language.rawValue)
        }
    }

    func testTheFileNamesEveryLanguageOfTheAppAndNoOther() throws {
        let file = try XCTUnwrap(L10n.resources()?.url(forResource: "TranslationReview", withExtension: "json"))
        let states = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: file))
        XCTAssertEqual(Set(states.keys), Set(AppLanguage.allCases.map(\.rawValue)).subtracting(["auto"]))
        XCTAssertTrue(states.values.allSatisfy { TranslationReview(rawValue: $0) != nil }, "\(states)")
    }

    func testALanguageMissingOrWithAnUnknownStateCountsAsAI() {
        let states = TranslationReview.states(in: Data(#"{"en":"reviewed","de":"checked"}"#.utf8))
        XCTAssertEqual(TranslationReview.of(.english, in: states), .reviewed)
        XCTAssertEqual(TranslationReview.of(.german, in: states), .ai, "a state nobody defined")
        XCTAssertEqual(TranslationReview.of(.spanish, in: states), .ai, "a language the file does not name")
        for broken in ["", "[]", #"{"en":true}"#] {
            XCTAssertEqual(TranslationReview.of(.english, in: TranslationReview.states(in: Data(broken.utf8))), .ai, broken)
        }
    }

    func testChangingTheStateOfALanguageShowsOrHidesTheReport() {
        XCTAssertNotNil(TranslationReview.reportPage(for: .german, in: ["de": .ai]))
        XCTAssertNil(TranslationReview.reportPage(for: .german, in: ["de": .reviewed]))
        XCTAssertNotNil(TranslationReview.reportPage(for: .english, in: ["de": .reviewed]))
    }

    func testAutomaticFollowsTheLanguageShown() {
        func page(_ preferred: String) -> URL? {
            TranslationReview.reportPage(for: AppLocale(language: .automatic, region: nil, preferredLanguages: [preferred]).language)
        }
        XCTAssertNotNil(page("de-AT"))
        XCTAssertEqual(page("pt-PT"), TranslationReview.reportPage(for: .portugueseBrazil))
        XCTAssertNil(page("fr-CA"))
    }

    /// The repository, its form, a title and the language: nothing about the player or the computer.
    func testTheReportHoldsOnlyATitleAndTheLanguage() throws {
        for language in AppLanguage.allCases where TranslationReview.of(language) == .ai && language != .automatic {
            let page = try XCTUnwrap(TranslationReview.reportPage(for: language))
            XCTAssertEqual(page.absoluteString, "https://github.com/sofianbll/oort-nx/issues/new"
                + "?template=translation.yml&title=Translation%20error%20-%20\(language.rawValue)")
        }
    }
}
