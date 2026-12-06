import Foundation
import OortLibrary

/// What a build refused before it started says: the cause as a title, what to do, and the one button that does it.
/// The same words reach the alert, the game's page and the activity line, so a refusal reads like a failure of the engine.
public struct BuildRefusal: Equatable, Sendable {
    public var title: String
    public var what: String
    public var next: String?
    public var action: PortingFailureAction

    public init(title: String, what: String, next: String? = nil, action: PortingFailureAction = .none) {
        self.title = title
        self.what = what
        self.next = next
        self.action = action
    }

    /// The refusal of a failure reason Arcane recognised, with its own button.
    public init(_ reason: PortingFailureReason, game: String) {
        self.init(title: reason.title, what: reason.what(game: game), next: reason.next, action: reason.action)
    }

    /// One text for places that show a sentence: the cause, then what to do.
    public var message: String { next.map { "\(what) \($0)" } ?? what }
}
