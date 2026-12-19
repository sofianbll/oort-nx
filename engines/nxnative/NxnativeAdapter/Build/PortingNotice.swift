import Foundation
import OortLibrary

/// The notification at the end of a porting: only when Arcane is not the active app (a porting
/// being watched needs none), never for a cancel, and only while the setting is on.
public enum PortingNotice {
    public static func shouldNotify(success: Bool, cancelled: Bool, enabled: Bool, appActive: Bool) -> Bool {
        enabled && !appActive && !cancelled
    }

    /// A held build waits for the save operation or for the game to quit.
    public static func text(game: String, success: Bool, reason: PortingFailureReason?,
                            held: Bool = false, heldForSave: Bool = false) -> (title: String, body: String) {
        if success && heldForSave {
            return ("\(game) · \(L10n.text("Ready to install"))", L10n.text(PendingInstall.saveStageName))
        }
        if success { return ("\(game) is ready", held ? "It installs when you quit the game." : "Play it from your library.") }
        return ("\(game) did not port", (reason ?? PortingFailureReason(kind: .unknown)).title)
    }
}
