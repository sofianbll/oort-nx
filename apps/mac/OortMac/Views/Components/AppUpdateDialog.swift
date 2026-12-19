import SwiftUI
import OortLibrary

/// One dialog for manual checks, automatic offers and installation progress.
struct AppUpdateDialog: View {
    @ObservedObject var updater: AppUpdater
    let blockedReason: AppUpdater.BlockedReason?
    var installedXcode: String? = nil
    var currentEngine: String? = nil
    var postAnnouncement: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    @Environment(\.seleneCanvas) private var canvas

    var primaryTitle: String {
        switch updater.state {
        case .available where updater.canInstallRelease: return L10n.text("Update the app")
        case .readyToInstall where updater.canInstallRelease: return L10n.text("Install")
        case .failed, .offline, .outOfSpace: return L10n.text("Retry")
        case .installed: return L10n.text("Quit Oort NX")
        case .needsNewerMacOS: return L10n.text("OK")
        default: return L10n.text("Close")
        }
    }
    var title: String {
        switch updater.state {
        case .checking: return L10n.text("Checking for updates…")
        case .upToDate: return L10n.text("You’re up to date")
        case .available: return L10n.text("Update available")
        case .readyToInstall: return L10n.text("Update ready to install")
        case .downloading: return L10n.text("Downloading update")
        case .verifying: return L10n.text("Verifying update")
        case .installing: return L10n.text("Installing update")
        case .failed: return L10n.text("Update unavailable")
        case .offline: return L10n.text("You’re offline")
        case .outOfSpace: return L10n.text("Not enough disk space")
        case .installed: return L10n.text("Update installed")
        case .needsNewerMacOS(let version, _, _): return L10n.format("Oort NX %@ needs a newer macOS", [version])
        default: return L10n.text("App updates")
        }
    }
    var message: String {
        switch updater.state {
        case .checking: return L10n.text("Looking for a new release…")
        case .upToDate: return L10n.format("You have Arcane %@. No newer release is available.", [String(describing: updater.currentVersion)])
        case .available(let release):
            return L10n.format("%@ installed → %@ available", [updater.currentVersion, release.version])
        case .readyToInstall: return L10n.text("Downloaded and verified.")
        case .downloading: return L10n.text("The download continues if you close this dialog.")
        case .verifying: return L10n.text("Checking the download before installing.")
        case .installing: return L10n.text("Arcane will reopen automatically.")
        case .failed(let message): return message
        case .offline: return L10n.text("Check your connection, then try again.")
        case .outOfSpace: return L10n.text("Your current version is unchanged.")
        case .installed: return L10n.text("Quit and reopen Oort NX to finish.")
        case .needsNewerMacOS(let version, let minimum, let running):
            return L10n.format("This Mac has macOS %@. Oort NX %@ needs macOS %@ or later. Nothing was downloaded, and your current version keeps working.",
                               [running, version, minimum])
        case .developer: return L10n.text("This development copy can check releases but cannot replace itself.")
        case .readOnly: return L10n.text("Move Arcane to Applications before updating.")
        default: return L10n.text("Updates are currently unavailable.")
        }
    }

    var showsNotes: Bool {
        switch updater.state {
        case .available, .installed, .upToDate: true
        default: false
        }
    }

    var notes: ReleaseNotesLayout.Content? {
        guard showsNotes, let release = updater.dialogRelease else { return nil }
        return ReleaseNotesLayout.content(release.notes, language: L10n.context.language)
    }

    var decisionStatus: String? {
        switch updater.state {
        case .available, .readyToInstall:
            if updater.installation == .developer {
                return L10n.text("This development copy can check releases. Install a packaged release to use automatic updates.")
            }
            if updater.installation == .readOnly { return L10n.text("Move Arcane to Applications before updating.") }
            if case .cloud = blockedReason { return L10n.text("Wait for it to finish before updating.") }
            return blockedReason?.shortLabel ?? L10n.text("Arcane restarts to finish.")
        case .offline: return L10n.format("You can keep using Oort NX %@.", [updater.currentVersion])
        case .outOfSpace: return L10n.text("Free up space, then try again.")
        default: return nil
        }
    }

    var cancelTitle: String {
        switch updater.state {
        case .available, .readyToInstall, .installed: "Later"
        default: "Close"
        }
    }

    var body: some View {
        let content = notes
        let hasDetails = content.map { !$0.details.isEmpty } == true
        let scrolls = hasDetails && updater.notesScrollEnd > 0
        let reasonBlocks = !updater.dialogConfirmEnabled
        let hasBack = updater.dialogHasSecondaryButton
        let canClose = primaryTitle == L10n.text("Close")
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.large)) {
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.line)) {
                Text(verbatim: title).seleneFont(.screen, .semibold)
                    .foregroundStyle(SeleneTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if case .installed(let version) = updater.state {
                    copy(L10n.format("%@ is installed.", [version]), ink: SeleneTheme.glyph)
                }
                if case .downloading(let fraction) = updater.state {
                    ProgressView(value: fraction) {
                        copy(fraction.formatted(.percent.precision(.fractionLength(0)).locale(L10n.context.formatLocale)),
                             ink: SeleneTheme.glyph)
                    }
                    .progressViewStyle(.linear)
                    .tint(SeleneTheme.focus)
                    .accessibilityLabel(title)
                }
                copy(message, ink: headlineInk)
                if case .checking = updater.state { ProgressView() }
                if let highlight = content?.highlight {
                    SeleneDialogNotes.inlineMarkdown(highlight)
                        .seleneFont(.row).foregroundStyle(SeleneTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            prerequisites
            if let content { releaseNotes(content) }
            if let decisionStatus {
                if case .cloud = blockedReason, reasonBlocks {
                    VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.tight)) {
                        Label {
                            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.tight)) {
                                copy(L10n.text("Cloud activity in progress"), ink: SeleneTheme.glyph)
                                copy(decisionStatus)
                            }
                        } icon: {
                            Image(systemName: "clock").foregroundStyle(SeleneTheme.glyph).accessibilityHidden(true)
                        }
                    }
                } else { copy(decisionStatus) }
            }
            OortActionBar(actions: buttons,
                          focused: AnyHashable(reasonBlocks ? SeleneConfirmButton.cancel : updater.offerFocus),
                          spread: hasBack) { id in
                if let button = id.base as? SeleneConfirmButton { updater.offerFocus = button }
            }
            .frame(maxWidth: .infinity, alignment: hasBack || canClose ? .leading : .center)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .modifier(SeleneDialogCard(width: hasDetails ? SeleneTokens.Space.transferMeasure : SeleneTokens.Space.sidePanel,
                                  cancelHint: hasBack || canClose ? HintItem(.b, cancelTitle, action: updater.later) : nil,
                                  scrollHint: scrolls ? HintItem(.vertical, "Scroll") : nil,
                                  confirmHint: reasonBlocks || canClose ? nil : HintItem(.a, "Select")))
        .frame(maxWidth: canvas.u(SeleneTokens.Space.transferMeasure))
        .accessibilityElement(children: .contain)
        .onChange(of: reasonBlocks, initial: true) { _, blocked in
            if blocked { _ = updater.moveOfferFocus(left: true) }
        }
        .onChange(of: content) { _, _ in
            updater.notesScroll = 0
        }
        .onChange(of: updater.state) { _, state in
            if case .needsNewerMacOS = state { postAnnouncement(message) }
        }
    }

    private var headlineInk: Color {
        if case .available = updater.state { return SeleneTheme.glyph }
        return SeleneTheme.ink82
    }

    private func copy(_ words: String, ink: Color = SeleneTheme.ink82) -> some View {
        Text(verbatim: words).seleneFont(.row).foregroundStyle(ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var prerequisites: some View {
        if case .available(let release) = updater.state {
            let engine = release.requirements.engineCommit
            let xcode = AppUpdate.xcodeNote(release.requirements, installedXcode: installedXcode)
            if let currentEngine, let engine, !engine.isEmpty, engine != currentEngine {
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.small)) {
                    Text(verbatim: L10n.text("nxnative engine")).seleneFont(.heading, .semibold)
                        .foregroundStyle(SeleneTheme.ink)
                        .accessibilityAddTraits(.isHeader)
                    copy(L10n.text("After restarting, open Setup to download it."))
                    copy(L10n.text("Games you already built keep their engine."))
                }
            }
            if let xcode { copy(xcode) }
        }
    }

    @ViewBuilder private func releaseNotes(_ content: ReleaseNotesLayout.Content) -> some View {
        if !content.details.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: L10n.text(content.englishFallback ? "Release notes in English" : "Release notes"))
                    .seleneFont(.heading, .semibold)
                    .foregroundStyle(SeleneTheme.ink)
                    .accessibilityAddTraits(.isHeader)
                SeleneDialogNotes(detail: content.details, scrollRequest: updater.notesScroll, showsScrollIndicator: true,
                                  onPointerScroll: { updater.notesScroll = $0 }, onScrollEnd: { updater.notesScrollEnd = $0 })
                .id(content.details)
            }
        } else if content.highlight == nil {
            HStack(spacing: canvas.u(SeleneTokens.Space.gap)) {
                Image(systemName: "doc.text").foregroundStyle(SeleneTheme.glyph).accessibilityHidden(true)
                copy(L10n.text("No notes for this version."))
            }
        } else if content.englishFallback {
            copy(L10n.text("Release notes in English"), ink: SeleneTheme.glyph)
        }
    }

    private var buttons: [OortActionBar.Action] {
        let confirm = OortActionBar.Action(id: SeleneConfirmButton.confirm, title: primaryTitle, role: .primary,
                                          enabled: updater.dialogConfirmEnabled, detail: nil, perform: updater.confirmDialog)
        guard updater.dialogHasSecondaryButton else { return [confirm] }
        return [.init(id: SeleneConfirmButton.cancel, title: cancelTitle, role: .back, perform: updater.later), confirm]
    }
}
