import Foundation
@testable import OortLibrary
@testable import NxnativeAdapter

final class AppViewModel {
    let catalogRepository: CatalogRepository
    var personalizations = CatalogPersonalizations.empty
    var catalogBuildRecoveries = CatalogBuildRecoveries()
    var logs: [LogEntry] = []
    var alertMessage: String?
    var settingsNotice: SettingsNotice?
    var pendingNotice: (() -> Void)?
    var afterLaunchNotice: (() -> Void)?
    func presentAfterLaunchNotice() {
        guard settingsNotice == nil, let notice = afterLaunchNotice else { return }
        afterLaunchNotice = nil
        notice()
    }
    var isBuilding = false
    var router: AppRouter?
    init(_ repository: CatalogRepository) { catalogRepository = repository }
    func reportLibrarySaveFailure(_ error: Error) { alertMessage = error.localizedDescription }
    func showSettingsNotice(title: String, message: String, actionTitle: String = "Retry", cancelTitle: String = "Back", retry: (() -> Void)? = nil) {
        settingsNotice = SettingsNotice(title: title, message: message, retry: retry,
                                        actionTitle: actionTitle, cancelTitle: cancelTitle)
    }
    func applyCatalog(_ document: CatalogDocument) {}
    func presentInstallFailure(for: PortedGame, error: String) {}
    func refreshCloudLibrary(_ game: PortedGame) async {}
}
func require(_ ok: @autoclosure () -> Bool, _ message: String) throws {
    if !ok() { throw NSError(domain: "NoticeProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
func run() throws {
let root = FileManager.default.temporaryDirectory.appendingPathComponent("CatalogNotice-" + UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: root) }
let store = CatalogStore(directory: root)
var catalog = try store.loadOrMigrate()
let game = PortedGame(name: "Generated fixture", url: root.appendingPathComponent("Game.app"), platform: .macApp, sizeBytes: 1, modificationDate: Date())
catalog.games = [.init(nxnative: game)]
_ = try store.save(catalog, expectedRevision: catalog.revision)
let failing = CatalogStore(directory: root, publication: .init { _, _, _, _ in throw POSIXError(.ENOSPC) })
let model = AppViewModel(CatalogRepository(store: failing))
model.reportCatalogFailure(POSIXError(.ENOSPC))
try require(model.alertMessage == nil, "Catalog failure published legacy alert and can replace its Retry notice")
try require(model.settingsNotice?.retry != nil, "Catalog reload Retry missing")
_ = model.persistBuildOutcome(game)
try require(model.alertMessage == nil, "Build failure published legacy alert and can replace its save Retry")
try require(model.settingsNotice?.retry != nil, "Build save Retry missing")
try require(model.catalogBuildRecoveries[game.id] != nil, "Build recovery missing")
// Deliver a previously queued legacy alert after the retry notice exists.
model.alertMessage = "An earlier, unrelated alert"
let host = LegacyNoticeHost(viewModel: model)
host.deliver()
try require(model.settingsNotice?.retry != nil, "Queued legacy alert replaced the structured save Retry")
try require(model.alertMessage != nil, "Queued legacy alert was lost")
host.dismiss()
try require(model.alertMessage == nil, "Deferred legacy alert was not presented after dismissal")
try require(model.settingsNotice?.retry == nil, "Expected the deferred generic notice after dismissal")
// A launch's notice waits behind the open one, then comes before a queued alert.
model.afterLaunchNotice = { model.showSettingsNotice(title: "Launch", message: "") }
model.alertMessage = "Another alert"
host.deliver()
try require(model.settingsNotice?.title != "Launch" && model.afterLaunchNotice != nil, "The launch's notice replaced an open notice")
host.dismiss()
try require(model.settingsNotice?.title == "Launch", "The launch's notice was lost behind another notice")
try require(model.alertMessage != nil, "The queued alert replaced the launch's notice")
host.dismiss()
try require(model.alertMessage == nil, "The queued alert was lost behind the launch's notice")
var selected: [String] = []
let retry = SettingsNotice(title: "Retry?", message: "", retry: { selected.append("retry") })
try require(retry.choices == ["Back", "Retry"] && retry.initialFocus == 0, "The way back is on the left and focused unless the question says it is safe")
retry.runAnswer(retry.defaultAnswer)
try require(selected.isEmpty, "The default choice must not retry")
retry.runAnswer(.retry)
try require(selected == ["retry"], "The right choice should retry")
selected.removeAll()
let erase = SettingsNotice(title: "Delete?", message: "", retry: { selected.append("delete") }, actionTitle: "Delete", cancelTitle: "Cancel",
    alternatives: [("Archive", { selected.append("archive") })], primaryFirst: true, destructive: ["Delete"])
try require(erase.choices == ["Delete", "Cancel", "Archive"] && erase.initialFocus == 1, "A question never opens on what deletes")
let options = SettingsNotice(title: "Tile", message: "", retry: {}, actionTitle: "Choose", cancelTitle: "Back",
    alternatives: [("Remove", { selected.append("remove") })], primaryFirst: true, destructive: ["Remove"])
try require(options.choices == ["Remove", "Back", "Choose"] && options.initialFocus == 2 && options.destructiveIndexes == [0],
            "What removes stands apart on the far left")
options.runAnswer(.alternative(0))
try require(selected == ["remove"], "The destructive choice runs its own action")
selected.removeAll()
for title in ["Quit", "Restart"] {
    let power = SettingsNotice(title: title, message: "", cancelTitle: "Cancel",
        alternatives: [(title, { selected.append(title) })], destructive: [title])
    try require(power.choices == ["Cancel", title] && power.defaultAnswer == .back,
                "The power confirmation should initially focus Cancel")
    power.runAnswer(power.defaultAnswer)
    try require(selected.isEmpty, "The initial choice must not run a power action")
    power.runAnswer(.alternative(0))
    try require(selected == [title], "Only choosing the power action should run it")
    selected.removeAll()
}
model.settingsNotice = SettingsNotice(title: "Rebuild", message: "Different cache",
    retry: { selected.append("download") }, actionTitle: "Download", cancelTitle: "Cancel",
    alternatives: [("Local", { selected.append("local") }), ("Without", { selected.append("without") })], primaryFirst: true)
let notice = model.settingsNotice!
try require(notice.choices == ["Download", "Local", "Without", "Cancel"] && notice.initialFocus == 0 &&
            notice.answers.map(\.role) == [.primary, .secondary, .secondary, .back], "Download leads the vertical answers and takes focus")
notice.runAnswer(.back)
host.dismiss()
try require(selected.isEmpty, "Cancel should not start an action")
for answer: SettingsNotice.AnswerID in [.retry, .alternative(0), .alternative(1)] {
    model.settingsNotice = notice
    host.choose(answer)
}
try require(selected == ["download", "local", "without"], "Named answers should run the matching actions")
print("Catalog notice bridge preserves Retry, defers unrelated alerts, and routes Rebuild choices.")

}
do { try run() } catch { FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8)); exit(1) }
