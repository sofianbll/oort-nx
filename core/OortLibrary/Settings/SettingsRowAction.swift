import Foundation

/// Primary and secondary actions share a row identity. Dynamic rows supply an
/// explicit identity; fixed settings keep their existing label-based identity.
public struct SettingsRowAction: Identifiable {
    public let id: String
    public let rowID: String
    public let title: String
    public let isEnabled: Bool
    public let cycle: ((Int) -> Void)?
    public let activate: () -> Void
    /// A second button on the row, such as Back to tested beside Update: Right moves the focus to it, Left back.
    public let secondary: (title: String, activate: () -> Void)?
    /// X on this row, given the focused button: Identify on a row of controller cards. Without it, X resets.
    public let alternate: (title: (Int) -> String, activate: (Int) -> Void)?
    /// What A does on the focused button, for the hints bar, when it says more than Select.
    public let confirmTitle: ((Int) -> String)?
    /// What each button is, left to right, for a row whose buttons come and go: the focus follows its controller's card.
    public let buttonIDs: [String]
    private let additionalButtons: [() -> Void]

    public init(id: String, title: String, rowID: String? = nil, isEnabled: Bool = true,
                cycle: ((Int) -> Void)? = nil, secondary: (title: String, activate: () -> Void)? = nil,
                additionalButtons: [() -> Void] = [], buttonIDs: [String] = [],
                alternate: (title: (Int) -> String, activate: (Int) -> Void)? = nil,
                confirmTitle: ((Int) -> String)? = nil,
                activate: @escaping () -> Void) {
        self.id = id
        self.rowID = rowID ?? title
        self.title = title
        self.isEnabled = isEnabled
        self.cycle = cycle
        self.activate = activate
        self.secondary = secondary
        self.alternate = alternate
        self.confirmTitle = confirmTitle
        self.additionalButtons = additionalButtons
        self.buttonIDs = buttonIDs
    }

    /// Where a button is now, by what it is (`buttonIDs`).
    public static func place(ofButton id: String, in rows: [SettingsRowAction]) -> (row: Int, button: Int)? {
        for (row, action) in rows.enumerated() {
            if let button = action.buttonIDs.firstIndex(of: id) { return (row, button) }
        }
        return nil
    }

    public struct Focus: Equatable {
        public var row: Int
        public var button: Int
        public init(row: Int, button: Int) { self.row = row; self.button = button }
    }

    /// Where the focus is once the rows change under it: the same row, and on it the same button, by what they are
    /// (`id`, `buttonIDs`) rather than by place. A controller that unplugs moves every card after it up one place; the
    /// chosen card stays chosen. A row or button that is gone, or a row whose buttons changed, falls back to its first.
    public static func refocus(row: Int, button: Int, rowsFocused: Bool,
                               from old: [SettingsRowAction], to new: [SettingsRowAction]) -> Focus {
        let oldRow = old.indices.contains(row) ? old[row] : nil
        let rowID = rowsFocused ? oldRow?.id : nil
        let buttonID = rowsFocused && oldRow?.buttonIDs.indices.contains(button) == true ? oldRow?.buttonIDs[button] : nil
        var index = row
        if let rowID, let moved = new.firstIndex(where: { $0.id == rowID }) { index = moved }
        index = new.isEmpty ? 0 : min(max(index, 0), new.count - 1)
        if let buttonID, let found = place(ofButton: buttonID, in: new) {
            return Focus(row: found.row, button: found.button)
        }
        let newRow = new.indices.contains(index) ? new[index] : nil
        let changed = buttonID != nil || rowID != newRow?.id || oldRow?.buttonCount != newRow?.buttonCount
        return Focus(row: index, button: changed ? 0 : button)
    }

    public static func value(_ id: String, _ title: String,
                             cycle: @escaping (Int) -> Void) -> SettingsRowAction {
        SettingsRowAction(id: id, title: title, cycle: cycle) { cycle(1) }
    }

    /// Buttons the focus can move between in this row.
    public var buttonCount: Int { (secondary == nil ? 1 : 2) + additionalButtons.count }

    /// Presses the focused button; an invalid index falls back to the primary action.
    public func press(button index: Int) {
        if index == 1, let secondary { secondary.activate(); return }
        guard index > 0, index < buttonCount else { activate(); return }
        additionalButtons[index - (secondary == nil ? 1 : 2)]()
    }

    public enum Sideways: Equatable { case button(Int), leaveRows, stay }

    /// Left and Right inside a row: between its buttons, and Left from the first one leaves the rows for the sidebar.
    public static func sideways(from index: Int, by delta: Int, buttons: Int) -> Sideways {
        let target = index + delta
        if target < 0 { return .leaveRows }
        return target < buttons && target != index ? .button(target) : .stay
    }

    public static func primaryActions(_ actions: [SettingsRowAction]) -> [SettingsRowAction] {
        var seen = Set<String>()
        return actions.filter { seen.insert($0.rowID).inserted }
    }
}
