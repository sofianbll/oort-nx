import XCTest
@testable import OortLibrary

/// The empty Activity center says what is going on and offers one action (F4, 0.6.4).
final class ActivityIdleTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testNothingRunningLeavesOneFocusedAction() {
        XCTAssertEqual(ActivityCenterFocus.shown(ActivityCenterFocus.rows(isBuilding: false)), [.idle])
        XCTAssertEqual(ActivityCenterFocus().current(in: [.idle]), .idle)
        var focus = ActivityCenterFocus()
        focus.selected = .build(UUID())
        XCTAssertEqual(focus.current(in: [.idle]), .idle, "a finished build hands the focus to the idle action")
        XCTAssertFalse(ActivityCenterFocus.Row.idle.canCancel(isCancellingBuild: false))
        XCTAssertEqual(ActivityCenterFocus.shown([.undo]), [.undo])
        // A task arrives while the idle action is chosen: it takes the focus, not `.close`.
        var chosen = ActivityCenterFocus()
        chosen.selected = .idle
        let build = UUID()
        XCTAssertEqual(chosen.current(in: [.build(build)]), .build(build))
    }

    func testTheLastGameOfTheProfileIsResumed() {
        let old = L10n.context
        defer { L10n.setContext(old) }
        L10n.setContext(AppLocale(language: .french, region: "FR"))
        let solar = UUID(), coral = UUID(), never = UUID()
        let played: [UUID: Date] = [solar: now.addingTimeInterval(-2 * 86_400 - 600), coral: now.addingTimeInterval(-9 * 86_400)]
        let idle = ActivityIdle(games: [(coral, "Coral Station"), (solar, "Solar Garden"), (never, "Tidal Atlas")],
                                lastPlayed: { played[$0] }, savesUpToDate: true)
        XCTAssertEqual(idle.lastGame?.id, solar)
        XCTAssertEqual(idle.title, "Rien en cours.")
        XCTAssertEqual(idle.detail(now: now), "Ta dernière partie : Solar Garden, il y a 2 j.")
        XCTAssertEqual(idle.actionKey, "Resume %@")
        XCTAssertEqual(idle.actionArguments, ["Solar Garden"])
        XCTAssertEqual(idle.action, "Reprendre Solar Garden")
        XCTAssertEqual(idle.footer, "Sauvegardes à jour. Aucune compilation en attente.")
        let offline = ActivityIdle(games: [(solar, "Solar Garden")], lastPlayed: { played[$0] }, savesUpToDate: false)
        XCTAssertNil(offline.footer, "without the cloud connected and idle, nothing is said of the saves")
    }

    func testTheFirstDaySaysWhatShowsHere() {
        let old = L10n.context
        defer { L10n.setContext(old) }
        L10n.setContext(AppLocale(language: .english, region: "US"))
        let idle = ActivityIdle(games: [(UUID(), "Solar Garden")], lastPlayed: { _ in nil }, savesUpToDate: true)
        XCTAssertNil(idle.lastGame)
        XCTAssertEqual(idle.detail(now: now), "Builds, downloads and cloud copies show here.")
        XCTAssertEqual(idle.action, "Add a game")
        XCTAssertNil(idle.footer)
    }
}
