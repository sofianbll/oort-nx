import AppKit

/// The one way out of Oort NX: a page in the browser, a folder or a file in the Finder, another app. Held to one place
/// (`scripts/check interface`, rule way-out) because nothing out there answers the controller: each exit names the app
/// it opens, and `OutsideReturn` brings the player back from that one. A game's launch is not a way out: Oort NX follows
/// it and comes back by itself (`GameFocus`).
enum OutsideOort {
    /// The page, the folder or the app at `url`, in what opens it.
    @discardableResult static func open(_ url: URL) -> Bool {
        leave(for: opener(of: url))
        return NSWorkspace.shared.open(url)
    }

    static func open(_ files: [URL], in app: URL) {
        leave(for: Bundle(url: app)?.bundleIdentifier)
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The files selected in the Finder.
    static func reveal(_ files: [URL]) {
        leave(for: "com.apple.finder")
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    /// A game just built that the library does not list yet: nothing takes the player out of it.
    static func launch(_ game: URL) {
        NSWorkspace.shared.open(game)
    }

    /// The player's browser, for a sign-in that opens it on its own.
    static var browser: String? { URL(string: "https://example.com").flatMap { opener(of: $0) } }

    /// The identifier of the app that opens `url`: an app opens itself.
    private static func opener(of url: URL) -> String? {
        let isApp = url.isFileURL && url.pathExtension == "app"
        guard let app = isApp ? url : NSWorkspace.shared.urlForApplication(toOpen: url) else { return nil }
        return Bundle(url: app)?.bundleIdentifier
    }

    /// Told before, not after: the other app may come forward at once.
    private static func leave(for app: String?) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { OutsideReturn.shared.sentOut(to: app) }
        } else {
            DispatchQueue.main.async { OutsideReturn.shared.sentOut(to: app) }
        }
    }
}
