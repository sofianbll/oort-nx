import AppKit

/// The one way out of Oort NX: a page in the browser, a folder or a file in the Finder, another app. Held to one place
/// (`scripts/check interface`, rule way-out) because nothing out there answers the controller. A game's launch is not a
/// way out: Oort NX follows it and comes back by itself (`GameFocus`).
enum OutsideOort {
    /// The page, the folder or the app at `url`, in what opens it.
    @discardableResult static func open(_ url: URL) -> Bool {
        NSWorkspace.shared.open(url)
    }

    static func open(_ files: [URL], in app: URL) {
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    /// The files selected in the Finder.
    static func reveal(_ files: [URL]) {
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }
}
