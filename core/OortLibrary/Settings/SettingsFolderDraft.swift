import Foundation

/// A folder chosen in Settings and not saved yet. Its row shows it marked "not saved"; the buttons that act on a
/// folder (Reveal, Re-check, Library refresh) still act on the saved one, so they look dim and a press says
/// "Save first." instead of acting on the folder the row does not show.
public struct SettingsFolderDraft: Equatable, Sendable {
    public let isPending: Bool

    public init(draft: String?, saved: String?) {
        isPending = draft != saved
    }

    /// The mark beside the folder's path while it is not saved.
    public func mark(context: AppLocale = L10n.context) -> String? {
        isPending ? "· " + L10n.text("not saved", context: context) : nil
    }

    /// What a press on a dim button says while the folder is not saved.
    public static let saveFirstKey = "Save first."
}
