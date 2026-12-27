import XCTest
@testable import OortLibrary
@testable import NxnativeAdapter
@testable import OortMac

/// A finished job says how that job ended. « Ready » on a finished download read as the game's state while it was building.
@MainActor
final class ActivityResultTests: XCTestCase {
    private func ended(_ action: CloudLibraryAction, _ outcome: ActivityHistory.Outcome = .succeeded) -> String {
        ActivityCenterView.status(outcome, job: .cloud(.init(id: UUID(), action: action))).key
    }

    func testAFinishedDownloadIsDownloaded() {
        for action in [CloudLibraryAction.downloadSources, .restore(.app), .restore(.cache), .restoreBuildCache] {
            XCTAssertEqual(ended(action), "Activity: Downloaded")
            XCTAssertEqual(ended(action, .failed("")), "Download failed")
        }
        XCTAssertEqual(ended(.upload(.app)), "Uploaded")
        XCTAssertEqual(ended(.free([.app])), "Succeeded")
    }

    func testTheWordIsForOneDownloadInEveryLanguage() {
        let words: [AppLanguage: String] = [
            .english: "Downloaded", .french: "Téléchargé", .german: "Heruntergeladen", .spanish: "Descargado",
            .italian: "Scaricato", .portugueseBrazil: "Baixado", .chineseSimplified: "已下载",
        ]
        XCTAssertEqual(words.count, AppLanguage.allCases.count - 1, "automatic is no language")
        for (language, word) in words {
            XCTAssertEqual(L10n.text("Activity: Downloaded", context: AppLocale(language: language, region: "FR")), word)
        }
    }
}
