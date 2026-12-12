import SwiftUI
import OortLibrary

/// One dialog for manual checks, automatic offers and installation progress.
struct AppUpdateDialog: View {
    @ObservedObject var updater: AppUpdater
    let requirementNotes: [String]
    let blockedReason: String?
    var postAnnouncement: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }

    // Not private: the screen probes read what each state says.
    var primaryTitle: String {
        switch updater.state {
        case .available where updater.canInstallRelease: return L10n.text("Update")
        case .readyToInstall where updater.canInstallRelease: return L10n.text("Install")
        case .failed: return L10n.text("Retry")
        case .installed: return L10n.text("Quit Oort NX")
        case .needsNewerMacOS: return L10n.text("OK")
        default: return L10n.text("Close")
        }
    }
    private var canConfirm: Bool {
        switch updater.state {
        case .available, .readyToInstall: return !updater.canInstallRelease || blockedReason == nil
        default: return true
        }
    }
    var title: String {
        switch updater.state {
        case .checking: return L10n.text("Checking for updates")
        case .upToDate: return L10n.text("You’re up to date")
        case .available(let release): return L10n.format("Arcane %@", [String(describing: release.version)])
        case .readyToInstall: return L10n.text("Update ready to install")
        case .downloading: return L10n.text("Downloading update")
        case .verifying: return L10n.text("Verifying update")
        case .installing: return L10n.text("Installing update")
        case .failed: return L10n.text("Update unavailable")
        case .installed: return L10n.text("Update installed")
        case .needsNewerMacOS(let version, _, _): return L10n.format("Oort NX %@ needs a newer macOS", [version])
        default: return L10n.text("App updates")
        }
    }
    var message: String {
        switch updater.state {
        case .checking: return L10n.text("Looking for a new release…")
        case .upToDate: return L10n.format("You have Arcane %@. No newer release is available.", [String(describing: updater.currentVersion)])
        case .available:
            var lines = [L10n.format("You have %@.", [String(describing: updater.currentVersion)])]
            if updater.installation == .developer {
                lines.append(L10n.text("This development copy can check releases. Install a packaged release to use automatic updates."))
            } else if updater.installation == .readOnly {
                lines.append(L10n.text("Move Arcane to Applications before updating."))
            } else if let reason = blockedReason {
                lines.append(L10n.text(reason))
            } else { lines.append(L10n.text("Arcane restarts to finish.")) }
            return (lines + requirementNotes).joined(separator: "\n\n")
        case .readyToInstall:
            return ([blockedReason ?? L10n.text("Arcane restarts to finish.")] + requirementNotes).joined(separator: "\n\n")
        case .downloading(let progress): return L10n.format("%@%% · Download continues if you close this dialog.", [String(describing: Int((progress * 100).rounded()))])
        case .verifying: return L10n.text("Checking the download before installing.")
        case .installing: return L10n.text("Arcane will reopen automatically.")
        case .failed(let message): return message
        case .installed(let version): return L10n.format("Oort NX %@ is installed. Quit and open Oort NX again to finish.", [version])
        case .needsNewerMacOS(let version, let minimum, let running):
            return L10n.format("This Mac has macOS %@. Oort NX %@ needs macOS %@ or later. Nothing was downloaded, and your current version keeps working.",
                               [running, version, minimum])
        case .developer: return L10n.text("This development copy can check releases but cannot replace itself.")
        case .readOnly: return L10n.text("Move Arcane to Applications before updating.")
        default: return L10n.text("Updates are currently unavailable.")
        }
    }

    /// The notes of a release this Mac cannot open would only bury why.
    var showsNotes: Bool {
        if case .needsNewerMacOS = updater.state { return false }
        return true
    }

    /// Later puts off what is still to do: an offer, or the restart of an installed version.
    var cancelTitle: String {
        if case .installed = updater.state { return "Later" }
        return updater.offer == nil ? "Close" : "Later"
    }

    var body: some View {
        let notes = showsNotes ? updater.dialogNotes : ""
        SeleneConfirmDialog(title: title, message: message,
            confirmTitle: primaryTitle, cancelTitle: updater.dialogHasSecondaryButton ? L10n.text(cancelTitle) : nil,
            confirmEnabled: canConfirm, scrolls: !notes.isEmpty && updater.notesScrollEnd > 0,
            focus: $updater.offerFocus, onCancel: updater.later, onConfirm: updater.confirmDialog) {
                if case .checking = updater.state { ProgressView().padding(.top, SeleneTokens.Space.medium) }
                if !notes.isEmpty, let release = updater.dialogRelease {
                    Text(L10n.format("Release notes · %@", [String(describing: release.version)]))
                        .seleneFont(.text, .semibold)
                        .foregroundColor(SeleneTheme.ink60)
                        .padding(.top, SeleneTokens.Space.control)
                    SeleneDialogNotes(detail: notes, scrollRequest: updater.notesScroll) { updater.notesScrollEnd = $0 }
                }
            }
            .onChange(of: updater.state) { _, state in
                if case .needsNewerMacOS = state { postAnnouncement(message) }
            }
    }
}
