import AppKit
import OortLibrary

/// The one way out of Oort NX: a page in the browser, a folder or a file in the Finder, another app. Held to one place
/// (`scripts/check interface`, rule way-out) because nothing out there answers the controller: each exit names the app
/// it opens, and `OutsideReturn` brings the player back from that one. A game's launch is not a way out: Oort NX follows
/// it and comes back by itself (`GameFocus`).
enum OutsideOort {
    /// The page, the folder or the app at `url`, in what opens it.
    @discardableResult static func open(_ url: URL) -> Bool {
        withReturn { $0.sentOut(to: opener(of: url)) }
        let opened = NSWorkspace.shared.open(url)
        if !opened { withReturn { $0.reset() } }
        return opened
    }

    static func open(_ files: [URL], in app: URL) {
        withReturn { $0.sentOut(to: Bundle(url: app)?.bundleIdentifier) }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The files selected in the Finder.
    static func reveal(_ files: [URL]) {
        withReturn { $0.sentOut(to: "com.apple.finder") }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    /// A game just built that the library does not list yet: nothing takes the player out of it.
    static func launch(_ game: URL) {
        withReturn { $0.reset() }
        NSWorkspace.shared.open(game)
    }

    /// The player's browser, for a sign-in that opens it on its own.
    static var browser: String? { opener(of: AppIdentity.documentationPage) }

    /// The identifier of the app that opens `url`: an app opens itself.
    private static func opener(of url: URL) -> String? {
        let isApp = url.isFileURL && url.pathExtension == "app"
        guard let app = isApp ? url : NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        return Bundle(url: app)?.bundleIdentifier
    }

    /// Only UI calls can arm a return. Posting it later would race the actual opening.
    private static func withReturn(_ update: @MainActor (OutsideReturn) -> Void) {
        guard Thread.isMainThread else { return }
        MainActor.assumeIsolated { update(OutsideReturn.shared) }
    }
}
