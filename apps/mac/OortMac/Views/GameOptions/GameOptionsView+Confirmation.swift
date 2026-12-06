import SwiftUI
import AppKit
import OortLibrary

/// Confirmation: the overlay, its copy, asking, dismissing and running the confirmed action.
extension GameOptionsView {
    // MARK: - Confirmation

    func confirmOverlay(_ target: ConfirmTarget) -> some View {
        let copy = confirmCopy(target)
        return SeleneOverlay(style: .dialog, onOutside: dismissConfirm) {
            SeleneConfirmDialog(title: copy.title,
                                message: copy.message,
                                confirmTitle: copy.confirm,
                                destructive: true,
                                focus: $confirmFocus,
                                onCancel: dismissConfirm,
                                onConfirm: runConfirm)
        }
    }

    private func confirmCopy(_ target: ConfirmTarget) -> (title: String, message: String, confirm: String) {
        switch target {
        case .removeGame:
            // Read again: a build may have made an app or a cache since the panel opened.
            let copy = GameRemovalCopy(gameName: current.name, plan: viewModel.removalPlan(for: current))
            return (copy.title, copy.message, copy.confirmTitle)
        case .removeSources:
            return (L10n.text("Delete game files and build cache?"),
                    viewModel.sourceRemovalSummary(for: current),
                    "Delete")
        }
    }

    func askConfirm(_ target: ConfirmTarget) {
        confirmFocus = .cancel
        confirm = target
    }

    func dismissConfirm() {
        guard confirm != nil else { return }
        confirm = nil
        confirmFocus = .cancel
    }

    func runConfirm() {
        guard let target = confirm else { return }
        confirm = nil
        confirmFocus = .cancel
        SoundEffectService.shared.play(.click)
        switch target {
        case .removeSources:
            viewModel.removeSources(for: current)
            onClose()
        case .removeGame:
            viewModel.deletePortedGame(current)
            onClose()
        }
    }
}
