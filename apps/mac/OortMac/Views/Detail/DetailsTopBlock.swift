import SwiftUI
import AppKit
import OortLibrary
import NxnativeAdapter

/// The Details top block (Selene GameDetails `SeleneDetailsTop`): the logo (or
/// the name), the developer line, the Play or Build, Options and Favorite pills,
/// the stats row, the genre chips and the description. A 1060-wide column
/// placed at (110, 96) on the stage; every length is in Selene units.
struct DetailsTopBlock: View {
    @Environment(\.seleneCanvas) private var canvas
    @Environment(\.nxAppLocale) private var localization
    @Environment(\.leavingGameID) private var leavingGameID

    let game: PortedGame
    let logo: NSImage?
    let presentation: GameDetailPresentation
    /// The game is running: the primary pill reads Resume and the second reads Close Game.
    let isRunning: Bool
    /// Play was pressed and the launch screen has not come yet: the primary pill reads Starting…, dim.
    var isStarting = false
    /// The quiet "Cheats on" stat: cheats on and at least one switch on (CheatsModel.cheatsOn).
    var cheatsOn = false
    /// The focused pill, or nil when the block has no focus.
    let focusedPill: Int?
    /// Build is dim (no sources to build from) but still takes focus.
    let primaryEnabled: Bool
    /// Description expanded by "Read more" (the page passes wheel scrolling through meanwhile).
    @Binding var expanded: Bool
    var readMoreFocused = false
    /// Wikipedia's introduction for a short or foreign-language store text (`WikipediaAbout`).
    var wikipedia: WikipediaDescription? = nil
    let onPrimary: () -> Void
    let onSecondary: () -> Void
    let onFavorite: () -> Void
    let onHoverPill: (Int) -> Void
    /// The pills follow the porting (`PortingPills`); any pill press goes to `onPill`.
    let pillSet: PortingPills
    var hasBuildLog = false
    var needsSetupForRestart = false
    var etaText: String? = nil
    @ObservedObject var cloud: CloudLibraryModel
    let showsCloudPill: Bool
    var downloadEnabled = false
    /// What a blocked download waits for (`CloudChangeWait.downloadKey`), said under Download.
    var downloadWait: String? = nil
    var canCheckCloudSources = false
    var onPill: (Int) -> Void = { _ in }
    var onOpenLog: () -> Void = {}

    private static let textRole = SeleneTokens.Text.text.rawValue

    private static func descriptionHeight(_ canvas: SeleneCanvas) -> CGFloat { canvas.u(130) }

    /// Five lines, or fewer where the reading floor enlarges the text.
    private static func descriptionLines(_ canvas: SeleneCanvas) -> Int {
        min(5, canvas.wholeLines(textRole, in: descriptionHeight(canvas)))
    }

    /// Longer than its lines hold, the description gets a "Read more": a line holds about 104 characters at this
    /// width, fewer where the reading floor enlarges the text.
    static func readsMore(_ about: GameAboutDescription, canvas: SeleneCanvas) -> Bool {
        let perLine = 104 * canvas.u(textRole) / canvas.textPoints(textRole)
        return about.text.count > Int(perLine * CGFloat(descriptionLines(canvas))) || about.preview != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            logoArea
            if let developer = presentation.developerLine {
                Text(developer)
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink90)
                    .padding(.leading, canvas.u(SeleneTokens.Space.seam))
                    .padding(.top, canvas.u(SeleneTokens.Space.medium))
            }
            if pillSet.wasInterrupted {
                PortingPillCopy.interruption(playingCopy: game.isPlayableLocally, needsSetup: needsSetupForRestart,
                                            hasLog: hasBuildLog, offersDownload: downloadItem != nil)
                    .padding(.top, canvas.u(SeleneTokens.Space.titleGap))
            } else if case .failed = pillSet {
                Text(text("Porting failed"))
                    .seleneFont(.text, .semibold)
                    .foregroundColor(PortingPillCopy.softRed)
                    .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
                    .padding(.top, canvas.u(SeleneTokens.Space.titleGap))
            }
            if let reason = pillSet.unavailableReason, downloadItem == nil, storeNote == nil {
                Text(reason.title)
                    .seleneFont(.text, .semibold)
                    .foregroundColor(SeleneTheme.ink75)
                    .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
                    .padding(.top, canvas.u(SeleneTokens.Space.titleGap))
            }
            HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
                pills
                if showsCloudPill && (pillSet == .porting || pillSet.isFailed) { cloudPill }
            }
                .padding(.top, canvas.u(pillSet.isFailed ? 10 : 26))
            if downloadFill != nil,
               let bytes = CloudLibraryProgressView.bytesSummary(transferState.progress, context: localization) {
                Text(bytes).seleneFont(.text).monospacedDigit().foregroundColor(SeleneTheme.ink75)
                    .padding(.top, canvas.u(SeleneTokens.Space.small))
            } else if let active = transferState.activeItem, !transferState.queued, active != .sources,
                      downloadStatus == nil || active != downloadItem {
                CloudLibraryProgressView(progress: transferState.progress, showsBar: true)
                    .frame(maxWidth: canvas.u(SeleneTokens.Space.transferMeasure), alignment: .leading)
                    .padding(.top, canvas.u(SeleneTokens.Space.small))
            } else if !pillSet.isWorking, let issue = cloud.states[game.id]?.issue, issue.item != .sources {
                Text(issue.message).seleneFont(.text)
                    .foregroundColor((issue.failed ? CloudLibraryStatus.failed : .unknown).color)
                    .padding(.top, canvas.u(SeleneTokens.Space.small))
            }
            if let storeNote {
                Text(storeNote).seleneFont(.text).foregroundColor(SeleneTheme.ink90)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
                    .padding(.top, canvas.u(SeleneTokens.Space.small))
            }
            portingNote
                .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
                .padding(.top, canvas.u(SeleneTokens.Space.small))
            stats
                .padding(.top, canvas.u(SeleneTokens.Space.feature))
            if !presentation.genres.isEmpty {
                genres
                    .padding(.top, canvas.u(SeleneTokens.Space.titleGap))
            }
            description
                .padding(.top, canvas.u(SeleneTokens.Space.control))
        }
        .frame(width: canvas.u(1060), alignment: .topLeading)
        .oortShadow(.text)
    }

    // MARK: - Logo

    private var logoArea: some View {
        ZStack(alignment: .bottomLeading) {
            if let logo {
                Image(nsImage: logo)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: canvas.u(760), maxHeight: canvas.u(200), alignment: .bottomLeading)
                    .oortShadow(.text)
            } else {
                Text(game.name)
                    .seleneFont(.hero)
                    .foregroundColor(SeleneTheme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: canvas.u(1060), alignment: .leading)
            }
        }
        .frame(width: canvas.u(1060), height: canvas.u(200), alignment: .bottomLeading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(game.name)
        .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Pills

    @ViewBuilder private var portingNote: some View {
        switch pillSet {
        case .queued:
            EmptyView()
        case .porting:
            if let etaText {
                Text(etaText).seleneFont(.text).foregroundColor(SeleneTheme.ink75)
            }
        case .normalAfterFailure(.cancelled) where !hasBuildLog:
            EmptyView()
        case .normalAfterFailure(let failure):
            VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.tight)) {
                Button(action: onOpenLog) {
                    Text(failure == .cancelled ? text("Open log") : PortingPillCopy.lastFailure(failure, reason: game.portingFailureReason))
                        .seleneFont(.text).foregroundColor(SeleneTheme.ink60)
                }
                .buttonStyle(OortPressStyle())
                if failure == .failed, let next = game.portingFailureReason?.nextBesideLog {
                    Text(next).seleneFont(.text).foregroundColor(SeleneTheme.ink60)
                }
            }
        case .failed(let failure):
            if failure == .failed, let reason = game.portingFailureReason {
                VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.tight)) {
                    Text(reason.title).seleneFont(.text, .semibold).foregroundColor(SeleneTheme.ink75)
                    if !reason.next.isEmpty { Text(reason.next).seleneFont(.text).foregroundColor(SeleneTheme.ink60) }
                }
            }
        case .unavailable(let reason) where downloadItem == nil && storeNote == nil:
            Text(reason.detail).seleneFont(.text).foregroundColor(SeleneTheme.ink60)
        case .normal, .unavailable:
            if downloadItem != nil || storeNote != nil {
                EmptyView()
            } else if !canCheckCloudSources && !game.sources.isEmpty && !GameResourceState.sourcesAvailable(for: game) {
                Text(L10n.text("Game files not found · Rebuild unavailable")).seleneFont(.text).foregroundColor(SeleneTheme.ink60)
            } else if let note = GameResourceState.missingAppNote(for: game) {
                Text(note).seleneFont(.text).foregroundColor(SeleneTheme.ink82)
            } else if !game.isPlayableLocally {
                Text(L10n.text("Not built yet")).seleneFont(.text).foregroundColor(SeleneTheme.ink82)
            }
        }
    }

    @ViewBuilder private var pills: some View {
        switch pillSet {
        case .porting:
            SelenePillButton(title: L10n.text("Porting"), minWidth: 200, height: 52, horizontalPadding: 36,
                             focused: focusedPill == 0, waveDots: true) { onPill(0) }
                .seleneHover { onHoverPill(0) }
                .accessibilityLabel(L10n.text("Porting, show progress"))
        case .failed:
            HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
                ForEach(Array(pillSet.failedActions(reason: game.portingFailureReason, hasLog: hasBuildLog,
                                                    needsSetup: needsSetupForRestart).enumerated()), id: \.offset) { index, failedPill in
                    SelenePillButton(title: failedPill.title, minWidth: 200, height: 52, horizontalPadding: 36,
                                     focused: focusedPill == index,
                                     tint: failedPill == .delete ? PortingPillCopy.softRed : nil) { onPill(index) }
                        .seleneHover { onHoverPill(index) }
                        // What deletes stands apart.
                        .padding(.leading, failedPill == .delete ? canvas.u(SeleneTokens.Space.group) : 0)
                }
            }
        case .normal, .queued, .normalAfterFailure, .unavailable:
            normalPills
        }
    }

    private var normalPills: some View {
        HStack(spacing: canvas.u(SeleneTokens.Space.medium)) {
            Group {
                if pillSet == .queued {
                    SelenePillButton.buildQueue(minWidth: 200, focused: focusedPill == 0, action: onPrimary)
                } else if let downloadStatus {
                    if let downloadFill {
                        // Still a gauge during byte transfer; never a clickable or focused button.
                        SelenePillButton(title: downloadStatus, minWidth: 200, height: 52,
                                         horizontalPadding: 24, focused: false, downloadFill: downloadFill,
                                         passive: true, action: {})
                    } else {
                        HStack(spacing: canvas.u(SeleneTokens.Space.compact)) {
                            SeleneStatusMark(color: CloudLibraryStatus.pending.color, pulses: false)
                            Text(text(downloadStatus)).seleneFont(.text).foregroundColor(SeleneTheme.ink90)
                        }
                        .frame(minWidth: canvas.u(200), minHeight: canvas.u(52), alignment: .leading)
                    }
                } else {
                    SelenePillButton(title: isStarting ? "Starting…" : primaryTitle, minWidth: 200, height: 52,
                                     horizontalPadding: 36, focused: focusedPill == 0,
                                     enabled: !isStarting && !reconnects && leavingGameID != game.id, action: onPrimary)
                }
            }
            .seleneHover { if downloadStatus == nil { onHoverPill(0) } }
            titledPill(isRunning ? "Close Game" : "Options", index: 1, action: onSecondary)
            if showsCloudPill { cloudPill }
            let favorite = pillSet.count - 1 + (showsCloudPill ? 1 : 0)
            SelenePillButton(title: nil, icon: game.isFavorite ? .favorite : .favoriteBorder,
                             iconSize: 20, minWidth: 52, height: 52, horizontalPadding: 0,
                             focused: focusedPill == favorite, action: onFavorite)
                .seleneHover { onHoverPill(favorite) }
                .accessibilityLabel(game.isFavorite ? L10n.text("Remove from favorites") : L10n.text("Add to favorites"))
            if let repair = pillSet.repairPill(for: game.portingFailureReason) {
                titledPill(repair.title, index: favorite + 1) { onPill(favorite + 1) }
            }
        }
    }

    private func titledPill(_ title: String, index: Int, action: @escaping () -> Void) -> some View {
        SelenePillButton(title: title, minWidth: 200, height: 52, horizontalPadding: 36,
                         focused: focusedPill == index, action: action)
            .seleneHover { onHoverPill(index) }
    }

    private var cloudPill: some View {
        let index = pillSet.cloudIndex(hasLog: hasBuildLog)
        let indicator = CloudLibraryIndicator(state: cloud.states[game.id] ?? CloudLibraryState())
        return CloudLibraryPill(indicator: indicator, isWorking: pillSet.isWorking, focused: focusedPill == index,
                                showsTransferDot: false) { onPill(index) }
            .seleneHover { onHoverPill(index) }
    }

    private var primaryTitle: String {
        if isRunning { return "Resume" }
        if let downloadItem { return downloadItem == .app ? "Download app" : downloadItem.primaryDownloadTitle }
        if reconnects { return "Download" }
        let primary = GameLifecycle.observing(game, fetchesSources: canCheckCloudSources).primary
        if primary != .play && waitsForCloud { return "Refresh" }
        // Nothing can make it playable: the button attaches the sources, the line says what is missing.
        switch primary {
        case .play: return "Play"
        case .build: return "Build"
        case .attachSources: return "Attach sources…"
        }
    }

    private var downloadItem: CloudLibraryItem? {
        isRunning ? nil : cloud.downloadItem(for: game)
    }

    /// E06: Drive is not connected and the last listing had this game's app: Download stays, dim, and its press
    /// opens the cloud library to reconnect. Game files on this Mac keep Build first.
    static func reconnects(_ game: PortedGame, cloud: CloudLibraryModel, presentation: GameDetailPresentation,
                           running: Bool) -> Bool {
        !running && cloud.downloadItem(for: game) == nil && !presentation.canRebuild && cloud.appInCloudWhileDisconnected(game)
    }

    /// E08: a game imported from the cloud whose files the cloud has not listed yet: Refresh gets it.
    static func waitsForCloud(_ game: PortedGame, cloud: CloudLibraryModel) -> Bool {
        game.cloudImportPending == true && game.sources.isEmpty && !game.isPlayableLocally && cloud.downloadItem(for: game) == nil
    }

    private var reconnects: Bool { Self.reconnects(game, cloud: cloud, presentation: presentation, running: isRunning) }
    private var waitsForCloud: Bool { !isRunning && Self.waitsForCloud(game, cloud: cloud) }

    private var showsDownloadPill: Bool {
        downloadItem != nil && pillSet != .queued && pillSet != .porting && !pillSet.isFailed
    }

    private var transferState: CloudLibraryState { cloud.states[game.id] ?? CloudLibraryState() }

    static func canDownload(_ allowed: Bool, state: CloudLibraryState?) -> Bool {
        allowed && state?.action == nil && state?.refreshing != true
    }

    private var downloadStatus: String? {
        guard showsDownloadPill, let item = downloadItem else { return nil }
        guard !Self.canDownload(downloadEnabled, state: transferState) else { return nil }
        if transferState.activeItem == item {
            if transferState.queued { return "Queued" }
            if let progress = transferState.progress {
                if progress.phase == .readyToInstall { return "Waiting for the game to close…" }
                return CloudLibraryProgressView.phaseKey(progress)
            }
            return "Preparing cloud operation…"
        }
        if transferState.refreshing { return "Checking…" }
        return downloadWait ?? "Download unavailable"
    }

    private var downloadFill: Double? {
        guard showsDownloadPill, let item = downloadItem, case .running = transferState.transfer(for: item),
              let fill = CloudLibraryProgressView.downloadFill(transferState, item: item), fill < 1 else { return nil }
        return fill
    }

    private func text(_ key: String) -> String { L10n.text(key, context: localization) }

    private var storeNote: String? {
        guard game.platform == .macApp, game.titleId != nil,
              pillSet != .queued, pillSet != .porting, !pillSet.isFailed else { return nil }
        // Beside a failed rebuild, only what stopped it and how to get past it.
        if isRunning || presentation.canPlay { return pillSet == .normalAfterFailure(.failed) ? nil : text("App on this Mac") }
        let state = transferState
        let last = cloud.lastKnown
        let unverified = cloud.hasCloudReadFailure || state.failure != nil || state.referenceUnverified
        if let downloadItem {
            let key: String
            if downloadItem == .app {
                let personal = (state.copies[.app] ?? state.availability[.app])?.state == .cloudOnly
                    || last.personalApps.contains(game.id)
                let reference = state.referenceAvailability[.app]?.state == .cloudOnly || last.referenceApps.contains(game.id)
                key = reference ? (personal ? "App in both cloud libraries" : "App in the reference library") : "App in your cloud"
            } else {
                let reference = game.cloudSourcesReferenceFolder != nil || state.referenceSourceBytes != nil
                    || (last.referenceFiles.contains(game.id) && !last.personalFiles.contains(game.id))
                key = reference ? "Game files in the reference library" : "Game files in your cloud"
            }
            let stale = unverified || (downloadItem == .sources && (state.sourceFailure != nil || state.referenceSourcesUnverified))
            let origin = stale ? L10n.format("Last known location: %@", [text(key)], context: localization) : text(key)
            return downloadItem == .sources ? origin + " · " + text("Build after downloading") : origin
        }
        if presentation.canRebuild {
            let origin = GameResourceState.missingAppNote(for: game, context: localization) ?? text("Game files on this Mac")
            if !primaryEnabled { return origin + " · " + text("Check the engine before building") }
            return origin
        }
        if reconnects { return text("Google Drive is not connected") + " · " + text("Reconnect to download the app") }
        if unverified || state.sourceFailure != nil || state.referenceSourcesUnverified || cloud.startupFailure != nil {
            // The cause, not "Cloud unavailable": offline says when to refresh, an expired sign-in says so.
            let failure = cloud.startupFailure ?? cloud.checkFailure ?? cloud.connectionCheck?.failure
                ?? cloud.referenceCheck?.failure ?? state.failure ?? state.sourceFailure
            return failure?.pageLine(context: localization) ?? text("Cloud unavailable")
        }
        if waitsForCloud { return text("Waiting for the cloud") + " · " + text("Refresh the cloud library to get this game") }
        if cloud.archive != nil && !cloud.catalogChecked { return text("Cloud not verified") }
        if canCheckCloudSources { return nil }
        guard let reason = pillSet.unavailableReason else { return GameUnavailableReason.sourcesMissing.detail(in: localization) }
        return reason.title(in: localization) + " · " + reason.detail(in: localization)
    }

    // MARK: - Stats

    /// PLAYTIME · LAST PLAYED · RELEASED · CHEATS · PLATFORM, 28 either side of each rule; a game never played
    /// shows one PLAYTIME cell, « Not played yet » (`GameDetailPresentation.playStats`).
    private var stats: some View {
        var items = presentation.playStats(context: localization).map { SeleneStat.text(text($0.label), $0.value) }
        if let released = presentation.released {
            items.append(SeleneStat.text(text("RELEASED"), released))
        }
        if cheatsOn {
            items.append(SeleneStat.text(text("CHEATS"), text("On")))
        }
        items.append(SeleneStat(label: text("PLATFORM"), value: .platform(presentation.console)))
        return SeleneStatsRow(items: items, gap: 28, onlineTitleID: game.titleId, onlinePlace: .gamePage)
            .padding(.leading, canvas.u(SeleneTokens.Space.hairline))
    }

    // MARK: - Genres

    private var genres: some View {
        HStack(spacing: 0) {
            ForEach(Array(presentation.genres.prefix(6)), id: \.self) { genre in
                Text(genre)
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink90)
                    .padding(.horizontal, canvas.u(SeleneTokens.Space.small))
                    .padding(.vertical, canvas.u(SeleneTokens.Space.hairline))
                    .oortPanel(radius: canvas.u(SeleneTokens.Radius.badge))
                    .padding(.trailing, canvas.u(SeleneTokens.Space.compact))
                    .padding(.bottom, canvas.u(SeleneTokens.Space.compact))
            }
        }
        .padding(.leading, canvas.u(SeleneTokens.Space.seam))
    }

    // MARK: - Description

    @ViewBuilder
    private var description: some View {
        let about = presentation.aboutDescription(wikipedia: wikipedia, language: localization.language)
        let showingPreview = !expanded && about.preview != nil
        let note = about.note(showingPreview: showingPreview)
        let text = showingPreview ? about.preview ?? about.text : about.text
        VStack(alignment: .leading, spacing: canvas.u(SeleneTokens.Space.compact)) {
            if text.isEmpty {
                Text(self.text("No description for this game yet."))
                    .seleneFont(.text)
                    .foregroundColor(SeleneTheme.ink60)
            } else {
                // Keep the action clear of the fixed screenshot band, even with a source and language note.
                HStack(spacing: canvas.u(SeleneTokens.Space.small)) {
                    if let note {
                        Text(note).seleneFont(.text).foregroundColor(SeleneTheme.ink60)
                    }
                    if !showingPreview, let page = about.wikipediaPage {
                        WikipediaCredit(pageURL: page)
                    }
                    // Open, it keeps its way back even in a window that grew enough to hold it.
                    if expanded || Self.readsMore(about, canvas: canvas) {
                        Button(expanded ? L10n.text("Show less") : L10n.text("Read more")) { expanded.toggle() }
                            .buttonStyle(OortPressStyle())
                            .seleneFont(.text, .semibold)
                            .foregroundColor(SeleneTheme.glyph)
                            .seleneKeyRing(readMoreFocused)
                    }
                }
                let height = Self.descriptionHeight(canvas)
                if expanded {
                    ScrollView(.vertical, showsIndicators: false) {
                        descriptionText(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: height)
                } else {
                    descriptionText(text)
                        .lineLimit(Self.descriptionLines(canvas))
                        .frame(maxHeight: height, alignment: .top)
                        .clipped()
                }
            }
        }
        .padding(.leading, canvas.u(SeleneTokens.Space.seam))
        .frame(minWidth: canvas.u(700), maxWidth: canvas.u(1034), alignment: .leading)
    }

    private func descriptionText(_ text: String) -> some View {
        Text(text)
            .seleneFont(.text)
            .foregroundColor(SeleneTheme.ink90)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.leading)
    }
}
