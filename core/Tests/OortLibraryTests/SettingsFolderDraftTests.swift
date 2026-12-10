import XCTest
@testable import OortLibrary

/// R3: a folder chosen and not saved is marked on its row, and the buttons that act on the saved folder refuse.
final class SettingsFolderDraftTests: XCTestCase {
    private let english = AppLocale(language: .english, region: "US")
    private let french = AppLocale(language: .french, region: "FR")

    func testAChosenFolderNotSavedIsMarkedOnItsRow() {
        let draft = SettingsFolderDraft(draft: "/Users/player/nxnative-2", saved: nil)
        XCTAssertTrue(draft.isPending)
        XCTAssertEqual(draft.mark(context: english), "· not saved")
        XCTAssertEqual(draft.mark(context: french), "· non enregistré")
    }

    func testASavedFolderHasNoMark() {
        XCTAssertNil(SettingsFolderDraft(draft: nil, saved: nil).mark(context: english))
        XCTAssertNil(SettingsFolderDraft(draft: "/Applications", saved: "/Applications").mark(context: english))
    }

    func testAPressOnADimButtonSaysSaveFirst() {
        XCTAssertEqual(L10n.text(SettingsFolderDraft.saveFirstKey, context: english), "Save first.")
        XCTAssertEqual(L10n.text(SettingsFolderDraft.saveFirstKey, context: french), "Enregistre d’abord.")
    }
}
