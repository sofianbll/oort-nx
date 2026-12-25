import XCTest
import OortLibrary
@testable import NxnativeAdapter

/// What a badge, a row, the mod's page and the band's filter show for each state.
final class ModTrialPresentationTests: XCTestCase {
    private let old = L10n.context
    private let day = Date(timeIntervalSince1970: 1_796_731_200) // 8 December 2026, noon UTC

    override func setUp() { L10n.setContext(AppLocale(language: .french, region: "FR")) }
    override func tearDown() { L10n.setContext(old) }

    func testFourWordsAndFourShapes() {
        XCTAssertEqual(ModTrialMark.allCases.map(\.title), ["Vérifié", "À revérifier", "Ne marche pas", "Pas essayé"])
        XCTAssertEqual(Set(ModTrialMark.allCases.map(\.icon)).count, 4, "no two states share a shape")
        XCTAssertEqual(ModTrialMark.verified.pageTitle, "Vérifié avec ta version")
        XCTAssertEqual([state(.verified), state(.needsRecheck), state(.notWorking), .untried(.never)].map(\.mark),
                       ModTrialMark.allCases)
    }

    func testARowSaysWhyItHasItsBadge() {
        XCTAssertEqual(state(.verified).reason(now: day), "Essayé le 8 décembre")
        XCTAssertEqual(state(.verified).reason(now: day.addingTimeInterval(40 * 86_400)), "Essayé le 8 décembre 2026")
        XCTAssertEqual(state(.notWorking).reason(now: day), "Essayé le 8 décembre, sans effet")
        XCTAssertEqual(state(.needsRecheck).reason(), "Le jeu est passé de 1.1.0 à 1.2.0 depuis ton essai")
        XCTAssertEqual(ModTrialState.needsRecheck(trial(), [.content, .engine], gameVersion: "1.2.0", otherModsChanged: false).reason(),
                       "Le mod a changé depuis ton essai")
        XCTAssertNil(ModTrialState.untried(.never).reason())
        XCTAssertEqual([state(.verified), state(.needsRecheck), state(.notWorking)].map(\.rowTitle),
                       ["Vérifié · 1.1.0", "À revérifier", "Ne marche pas"])
        for reason in [ModTrialState.Reason.unknownGameVersion, .unreadableMod, .unreadableTrials, .filesOnly(trial())] {
            XCTAssertNotNil(ModTrialState.untried(reason).reason(), "\(reason)")
        }
    }

    func testThePageSaysWhenWithWhichVersionAndWhichMods() {
        XCTAssertEqual(state(.verified).story(gameName: "Amber Station"),
                       ["Tu l’as vu marcher le 8 décembre 2026, avec Amber Station 1.1.0."])
        XCTAssertEqual(state(.notWorking).story(gameName: "Amber Station"),
                       ["Il ne marchait pas le 8 décembre 2026, avec Amber Station 1.1.0."])
        let others = ModTrialState.verified(trial(others: ["Hat", "Sky"]), otherModsChanged: true).story(gameName: "Amber Station")
        XCTAssertEqual(others.dropFirst(), ["Ces autres mods étaient actifs\u{a0}: Hat, Sky.", "Tes mods actifs ont changé depuis."])
        let changed = state(.needsRecheck).story(gameName: "Amber Station")
        XCTAssertEqual(changed, ["Tu l’as vu marcher le 8 décembre 2026, avec Amber Station 1.1.0.",
                                 "Le jeu est passé de 1.1.0 à 1.2.0 depuis ton essai."])
        XCTAssertEqual(ModTrialState.untried(.never).story(gameName: "Amber Station"), [])
        XCTAssertEqual(GameBananaGameVersion.one("1.2.0").sentence, "L’auteur le prévoit pour la 1.2.0.")
        XCTAssertTrue(GameBananaGameVersion.range("1.1.0", "1.2.0").sentence.contains("1.1.0 à 1.2.0"))
    }

    func testAPageUpdatedAfterTheTrialAsksAgain() {
        XCTAssertEqual(state(.verified).against(updated: day.addingTimeInterval(-60)).mark, .verified)
        XCTAssertEqual(state(.verified).against(updated: day.addingTimeInterval(60)).mark, .needsRecheck)
        XCTAssertEqual(state(.notWorking).against(updated: day.addingTimeInterval(60)).mark, .needsRecheck)
        XCTAssertEqual(ModTrialState.untried(.never).against(updated: .distantFuture), .untried(.never))
    }

    func testTheFilterKeepsOnlyWhatIsVerifiedWithTheInstalledVersion() {
        let names = ["Off", "Old", "Bad", "New", "Reading", "Other", "Good"]
        let mods = names.map { mod($0, on: $0 != "Off") }
        var trials = ModsBandTrials()
        trials.installed = ["Off": .untried(.never), "Old": state(.needsRecheck), "Bad": state(.notWorking),
                            "New": .untried(.never), "Good": state(.verified)]
        trials.removed = [7: state(.verified), 8: state(.verified), 9: state(.notWorking)]
        let online = [available(6), available(7), available(8, updated: day.addingTimeInterval(60)), available(9), available(10)]
        let records = [10: ModRecord(folderName: "Good", isOn: true, gameBananaModID: 10)]
        func tiles(_ mods: [LocalMod], _ online: [AvailableMod]) -> [ModsBandTile] {
            trials.tiles(mods: mods, records: records, available: online, status: [.wrongGame], canSearch: true)
        }
        XCTAssertEqual(tiles(mods, online), ModsBandLayout.tiles(installed: 7, available: [6, 7, 8, 9, 10], status: [.wrongGame], canSearch: true),
                       "All changes nothing")
        XCTAssertNil(trials.badge(of: "Good"), "nothing is said while the trials are read")
        XCTAssertNil(trials.badge(of: online[4], record: records[10]), "nor of a page")
        trials.isRead = true
        XCTAssertEqual(trials.badge(of: "Good")?.mark, .verified)
        XCTAssertNil(trials.badge(of: online[0], record: nil), "never tried, not installed: no badge")
        XCTAssertEqual(trials.badge(of: online[4], record: records[10])?.mark, .verified)
        trials.verifiedOnly = true
        XCTAssertEqual(tiles(mods, online), [.installed(6), .manage, .available(7), .available(10)],
                       "past the fifth mod too, never one whose page or game changed")
        trials.isRead = false
        XCTAssertEqual(tiles(mods, online).count, 4, "read again, the filter keeps its tiles and the focus its place")
        XCTAssertEqual(tiles(Array(mods.prefix(4)), []), [.manage, .status(.allMods)], "an empty filter leads back to All")
    }

    func testTheFilterCanAlwaysBeLeft() {
        var trials = ModsBandTrials()
        XCTAssertFalse(trials.canFilter(mods: [], available: []), "nothing to sort")
        XCTAssertTrue(trials.canFilter(mods: [mod("Skin")], available: []))
        XCTAssertTrue(trials.canFilter(mods: [], available: [available(6)]))
        trials.verifiedOnly = true
        XCTAssertTrue(trials.canFilter(mods: [], available: []), "the last mod is gone, the filter is still on")
    }

    func testAReasonThatHoldsForTheWholeGameIsSaidOnce() {
        var trials = ModsBandTrials()
        trials.isRead = true
        XCTAssertNil(trials.refusal)
        trials.installed = ["Good": state(.verified), "Gone": .untried(.unreadableMod)]
        XCTAssertNil(trials.refusal, "one unreadable mod does not stop the others")
        XCTAssertEqual(trials.reason(of: "Gone"), ModTrialState.untried(.unreadableMod).reason())
        for reason in [ModTrialState.Reason.unknownGameVersion, .unreadableTrials] {
            trials.installed = ["Good": .untried(reason), "Other": .untried(reason)]
            XCTAssertEqual(trials.refusal, ModTrialState.untried(reason).reason())
            XCTAssertNil(trials.reason(of: "Good"), "not repeated on each row")
        }
    }

    func testAnAnswerOnlineThatChangesNoBadgeIsSaid() {
        var trials = ModsBandTrials()
        trials.isRead = true
        trials.installed = ["Both": state(.verified), "Skin": state(.verified)]
        trials.answeredOnline = ["Both"]
        XCTAssertEqual(trials.reason(of: "Both", now: day), "Essayé le 8 décembre · Essayé en ligne, sans son code.")
        XCTAssertEqual(trials.reason(of: "Skin", now: day), "Essayé le 8 décembre")
    }

    func testAnAnswerIsRefusedWhenThePlayerCannotHaveSeenTheMod() {
        func refusal(_ mod: LocalMod, _ state: ModTrialState? = .untried(.never), rebuild: Bool = false, online: Bool = false) -> String? {
            ModTrialQuestion.refusal(for: mod, state: state, needsRebuild: rebuild, online: online)
        }
        let file = mod("File"), code = mod("Code", files: false, code: true), both = mod("Both", code: true)
        for one in [file, code, both] {
            XCTAssertNil(refusal(one))
            XCTAssertNil(refusal(one, nil), "while it is being read too")
            XCTAssertNil(refusal(one, state(.notWorking)), "an answer can be changed")
        }
        XCTAssertNotNil(refusal(mod("Off", on: false)))
        XCTAssertNil(refusal(file, rebuild: true, online: true))
        XCTAssertNotNil(refusal(code, rebuild: true))
        XCTAssertNotNil(refusal(both, rebuild: true))
        XCTAssertNotNil(refusal(code, online: true))
        XCTAssertNil(refusal(both, online: true), "its files are on")
        XCTAssertEqual(refusal(file, .untried(.unknownGameVersion)), ModTrialState.untried(.unknownGameVersion).reason())
        XCTAssertNotNil(refusal(file, .untried(.unreadableTrials)))
    }

    // MARK: - Fixture

    private func trial(works: Bool = true, others: [String] = []) -> ModTrial {
        ModTrial(folderName: "Skin", gameBananaModID: 7, content: ModFingerprint(files: "one", code: nil), gameVersion: "1.1.0",
                 engine: nil, otherMods: others, date: day, works: works, online: false)
    }

    private func state(_ mark: ModTrialMark) -> ModTrialState {
        switch mark {
        case .verified: .verified(trial(), otherModsChanged: false)
        case .needsRecheck: .needsRecheck(trial(), [.gameVersion], gameVersion: "1.2.0", otherModsChanged: false)
        case .notWorking: .notWorking(trial(works: false), otherModsChanged: false)
        case .untried: .untried(.never)
        }
    }

    private func mod(_ name: String, on: Bool = true, files: Bool = true, code: Bool = false) -> LocalMod {
        let folder = URL(fileURLWithPath: "/mods/\(name)")
        return LocalMod(folderName: name, folder: folder, romfs: files ? folder : nil, exefs: code ? folder : nil, isOn: on)
    }

    private func available(_ id: Int, updated: Date = .distantPast) -> AvailableMod {
        AvailableMod(id: id, rank: id, name: "Mod \(id)", author: "A", avatarURL: nil, images: [], thumbnailURL: nil, version: "",
                     updated: updated, pageURL: URL(string: "https://gamebanana.com/mods/\(id)")!, description: "", likes: 0,
                     downloads: 0, files: [])
    }
}
