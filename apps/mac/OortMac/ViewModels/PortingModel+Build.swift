import AppKit
import Foundation
import UniformTypeIdentifiers
import OortLibrary
import NxnativeAdapter

/// Starting a porting: the keys against the selection, adding the game, the build and its controls.
extension PortingModel {
    // MARK: - Keys against the selection
    /// Keys that are too old or do not open the game disable Add and port.
    var keyCheckBlocks: Bool { keyCheck?.blocks == true }

    /// Re-runs the check off the main thread when the keys file or the selected sources changed;
    /// a result that arrives after a newer change is dropped.
    func refreshKeyCheck() {
        let sources = selectedSources
        let files = KeyCheck.parts(sources.map { ($0.kind, $0.url) })
        guard SourceSelection.requiresKeys(sources), app.setup.isProdKeysValid, !files.isEmpty else {
            keyCheck = nil
            keyCheckToken = nil
            return
        }
        let keysURL = app.setup.managedKeysURL
        let modified = (try? FileManager.default.attributesOfItem(atPath: keysURL.path)[.modificationDate]) as? Date
        let token = ([String(modified?.timeIntervalSince1970 ?? 0)]
            + sources.map { "\($0.url.path)|\($0.sizeBytes)" }.sorted()).joined(separator: "\n")
        guard token != keyCheckToken else { return }
        keyCheckToken = token
        keyCheck = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let outcome = KeyCheck.run(keysURL: keysURL, files: files)
            guard let self else { return }
            await MainActor.run {
                guard self.keyCheckToken == token else { return }
                self.keyCheck = outcome
            }
        }
    }

    // MARK: - Build run
    private func buildScope(title: String, appURL: URL, registered: [URL], workspace: URL?) -> CloudWorkScope {
        let scratch = BuildScratch.choose(core: app.core, appFolder: appURL.deletingLastPathComponent(), existingWorkspace: workspace)
        return CloudWorkScope(title: title, urls: registered + [appURL, scratch.workspaces.appendingPathComponent(title.uppercased())])
    }

    private func buildScope(for game: PortedGame) -> CloudWorkScope {
        let workspace = game.workspacePath.map { URL(fileURLWithPath: $0) }
        return buildScope(title: game.titleId ?? "", appURL: finalAppURL(for: game),
                          registered: [game.url] + game.sources.map(\.url) +
                              [workspace, game.buildCachePath.map { URL(fileURLWithPath: $0) }].compactMap { $0 },
                          workspace: workspace)
    }

    private var selectedFolderWorkspace: URL? {
        guard selectedPackageURLs == nil, detectedGames.count == 1,
              let selectedGame, selectedSources.count == selectedGame.files.count,
              selectedSources.allSatisfy({ $0.layout == .package }) else { return nil }
        return selectedGameFolder
    }

    /// The title whose build runs or is being prepared: its files and library entry are in use.
    private var titleInProgress: String? {
        let id = app.currentBuildGameID ?? checkingCloudBuild?.id ?? (app.isBuilding ? activeBuildRequest?.gameID : nil)
        return app.libraryGames.first { $0.id == id }?.titleId
    }

    private var cloudUsesSelectedFiles: Bool {
        guard app.cloudLibrary.isWorking else { return false }
        guard let title = selectedGame?.titleId else { return true }
        let existing = selectedLibraryGame
        let workspace = existing?.workspacePath.map { URL(fileURLWithPath: $0) } ?? selectedFolderWorkspace
        return app.cloudLibrary.conflicts(with: buildScope(title: title, appURL: selectedBuildAppURL,
            registered: [existing?.url, workspace, existing?.buildCachePath.map { URL(fileURLWithPath: $0) }]
                .compactMap { $0 } + selectedSources.map(\.url), workspace: workspace))
    }

    /// Why the chosen game cannot be saved to the library now; nil when it can.
    var addBlocker: String? {
        if app.cloudLibrary.isChangingConnection { return L10n.text("Available after the cloud connection change.") }
        if let title = titleInProgress, selectedGame?.titleId?.caseInsensitiveCompare(title) == .orderedSame {
            return L10n.text("This game is being built. Wait for it to finish.")
        }
        if cloudUsesSelectedFiles { return L10n.text("A cloud operation is using this game's files. Wait for it to finish.") }
        return nil
    }

    /// Why Add and port cannot build, or queue, the chosen game; nil when it can.
    var buildBlocker: String? {
        if let addBlocker { return addBlocker }
        // While the engine changes, its checks wait for the build's turn.
        let switching = app.setup.isSwitchingEngine
        if !switching && !supportsSources(selectedSources) { return L10n.text("These sources need a newer engine.") }
        if selectedSourcesRequireKeys && !app.setup.isProdKeysValid { return L10n.text("Import prod.keys first.") }
        if keyCheckBlocks, let readiness = keyCheck?.readiness { return "\(readiness.title)." }
        if !switching {
            if !app.setup.isNxnativeValid { return L10n.text("The nxnative engine is missing. Open Setup.") }
            if !environmentCheckPending {
                if app.setup.environmentStatus?.canBuild != true { return L10n.text("Setup is not finished. Open Setup.") }
                if !app.setup.canPassToolchainGate {
                    // The gate's own words for its cause: the override for Metal, Setup for the engine's version.
                    if let hint = app.setup.toolchainGateSummary?.buildHint, !hint.isEmpty { return hint }
                    return L10n.text("The toolchain is not certified; enable the override in Settings.")
                }
            }
        }
        if isDiskSpaceLow { return L10n.text("Not enough disk space. Open Storage.") }
        return buildDestinationProblem
    }

    /// A build asked for now waits for its turn.
    var mustQueueBuild: Bool {
        !hasRestoredBuildQueue || app.isBuilding || app.isCheckingCloudBuild || app.setup.isSwitchingEngine
            || !app.buildQueue.isEmpty || app.isCleaningStorage || app.isUpdatingApp || environmentCheckPending
            || (app.cloudLibrary.archive != nil && !app.cloudLibrary.hasRestoredQueue)
    }

    var canStartBuild: Bool { canAddSelectedGame && buildBlocker == nil }

    func buildLogTail(_ url: URL, maxBytes: Int = 64 * 1024) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        let start = size > UInt64(maxBytes) ? size - UInt64(maxBytes) : 0
        try? handle.seek(toOffset: start)
        guard let data = try? handle.readToEnd() else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    #if DEBUG
    /// Feeds sample events through the same reducer as a real build, for
    /// SwiftUI previews and UI work without running nxnative.
    func previewBuild() {
        app.isBuilding = true
        self.buildState = .running
        self.buildWizardStep = 3
        app.currentBuildGameID = app.libraryGames.first?.id
        app.logs.removeAll()
        self.buildStages.removeAll()
        self.currentStageName = "Preparing build"
        self.currentStepName = ""
        self.progressFraction = 0
        self.etaSeconds = nil
        handleBuildEvent(.stage(k: 1, n: 8, name: "extract", step: "reading NSP"))
        handleBuildEvent(.stageEnd(name: "extract", ok: true, elapsed: 1.2, summary: L10n.text("done")))
        handleBuildEvent(.stage(k: 2, n: 8, name: "translate shaders", step: "metal"))
        handleBuildEvent(.progress(fraction: 0.34, done: 120, total: 350, unit: "MB", eta: 42))
        handleBuildEvent(.say("Sample event: this is the live build reducer."))
    }
    #endif

    /// Where Add game goes next: it stays (building, or refused), or returns to the library.
    enum AddOutcome: Equatable { case stays, saved, queued(UUID) }

    @discardableResult
    func addSelectedGame(buildNow: Bool = false) -> AddOutcome {
        guard buildNow ? canStartBuild : addBlocker == nil else { return .stays }
        guard let selection = self.selectedGame else {
            presentBuildError(NXLibraryError.noSelectedGame)
            return .stays
        }
        let files = self.selectedSources
        if buildNow, !files.allSatisfy({ FileManager.default.fileExists(atPath: $0.url.path) }) {
            guard let archive = app.cloudLibrary.archive, let existing = selectedLibraryGame,
                  app.canCheckCloudSources(for: existing),
                  Set(existing.sources.map(\.url)) == Set(files.map(\.url)) else {
                presentBuildError(NXLibraryError.missingSources)
                return .stays
            }
            // At its turn the queue asks before downloading the missing files, as for any build.
            if mustQueueBuild { return queueOutcome(for: existing) }
            let selectionID = selection.id
            requestCloudBuild(for: existing, archive: archive, extraArguments: [], onStarted: nil,
                              afterSourcesDownloaded: { [weak self] in
                guard let self, self.selectedGame?.id == selectionID, self.selectedSources == files else { return }
                self.addSelectedGame(buildNow: true)
            })
            return .stays
        }
        let sources = files.compactMap(Self.detectedSource(from:))
        // A NUP with no base game has only its updates: the selected one is taken as the whole game.
        guard SourceSelection.hasGame(files),
              let baseTitleId = UInt64(selection.titleId ?? "", radix: 16) else {
            presentBuildError(NXLibraryError.baseRequired)
            return .stays
        }
        var detected = DetectedGame(
            baseTitleId: baseTitleId,
            name: selection.name,
            base: sources.first(where: { $0.kind == .base }),
            updates: sources.filter { $0.kind == .update },
            dlcs: sources.filter { $0.kind == .dlc }
        )
        let customName = self.appName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !customName.isEmpty { detected.name = customName }
        do {
            let game = try addGame(
                detected: detected,
                selected: sources,
                folder: selectedFolderWorkspace,
                bundleId: self.bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? nil : self.bundleId.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            try saveReviewedSettings(for: game)
            app.librarySelection.selectedGameID = game.id
            app.logs.append(LogEntry(level: .success, message: L10n.format("Added %@ to the library.", [String(describing: game.name)])))
            if buildNow {
                startBuild(for: game)
                return app.buildQueue.contains(game.id) ? leaveDraft(.queued(game.id)) : .stays
            }
            return leaveDraft(.saved)
        } catch {
            presentBuildError(error)
            return .stays
        }
    }

    /// Existing titles start Review with their saved settings. The values the user confirms are the values used at the
    /// next launch.
    private func saveReviewedSettings(for game: PortedGame) throws {
        if let gameSettings = app.runtimeSettings.gameSettings(for: game) {
            try gameSettings.migrate()
            try gameSettings.apply(pendingRuntimeConfig, changedFrom: gameSettings.runtimeConfig())
        } else {
            try pendingRuntimeConfig.save(for: game)
        }
    }

    private func queueOutcome(for game: PortedGame) -> AddOutcome {
        do { try saveReviewedSettings(for: game) }
        catch {
            presentBuildError(error)
            return .stays
        }
        startBuild(for: game)
        return app.buildQueue.contains(game.id) ? leaveDraft(.queued(game.id)) : .stays
    }

    /// The draft is spent; a running build keeps its own state.
    private func leaveDraft(_ outcome: AddOutcome) -> AddOutcome {
        resetWizard()
        addGameSessionActive = false
        return outcome
    }

    @discardableResult
    func addGame(detected: DetectedGame, selected: [DetectedSource],
                        folder: URL?, bundleId: String? = nil) throws -> PortedGame {
        guard !app.cloudLibrary.isChangingConnection else { throw CloudArchiveError.busy }
        let selectedGame = DetectedGame(
            baseTitleId: detected.baseTitleId,
            name: detected.name,
            base: selected.first(where: { $0.kind == .base }),
            updates: selected.filter { $0.kind == .update },
            dlcs: selected.filter { $0.kind == .dlc }
        )
        guard selectedGame.hasGame else { throw NXLibraryError.baseRequired }
        let mode: WorkspaceMode = folder.map { .folder($0) } ?? .staged
        // Register the path without creating a workspace while the cloud gate still needs to run.
        let root = BuildScratch.choose(core: app.core, appFolder: app.gameAppsFolder).workspaces
        let titleId = String(format: "%016llX", detected.baseTitleId)
        let manager = WorkspaceManager(root: root)
        let existing = app.hasCloudLibrary ? app.libraryGames.first { $0.titleId?.caseInsensitiveCompare(titleId) == .orderedSame } : nil
        let workspace: Workspace
        if app.hasCloudLibrary {
            if let directory = existing?.workspacePath, let cache = existing?.buildCachePath {
                workspace = Workspace(directory: URL(fileURLWithPath: directory), buildCache: URL(fileURLWithPath: cache), links: [])
            } else {
                workspace = manager.plannedWorkspace(for: selectedGame, mode: mode)
            }
        } else {
            workspace = try manager.makeWorkspace(for: selectedGame, mode: mode)
        }
        let updateVersion = selected.filter { $0.kind == .update }
            .compactMap { $0.version }.max().map(String.init)

        var game = PortedGame(
            name: detected.name,
            url: existing.flatMap { $0.url.pathExtension.lowercased() == "app" ? $0.url : nil } ?? workspace.directory,
            platform: .macApp,
            sizeBytes: selectedGame.totalSizeBytes,
            modificationDate: Date(),
            bundleId: bundleId ?? "org.nxnative.\(titleId.lowercased())",
            titleId: titleId,
            versionString: updateVersion
        )
        game.sources = selected.map {
            GameFileItem(url: $0.url, kind: $0.kind,
                         titleId: String(format: "%016llX", $0.titleId),
                         versionString: $0.version.map(String.init),
                         sizeBytes: $0.sizeBytes, isSymlink: folder == nil, sourceLayout: $0.layout,
                         requiresTitleSelection: $0.requiresTitleSelection, nupProgram: $0.nupProgram)
        }
        game.workspacePath = workspace.directory.path
        game.buildCachePath = workspace.buildCache.path
        game.status = existing?.status ?? .notBuilt
        if let existing { game.toolchain = existing.toolchain; game.lastBuild = existing.lastBuild }
        game.settings = pendingRuntimeConfig

        if app.cloudLibrary.isWorking || checkingCloudBuildScope != nil {
            let scope = buildScope(for: game)
            guard !app.cloudLibrary.conflicts(with: scope), checkingCloudBuildScope?.overlaps(scope) != true else {
                throw CloudArchiveError.busy
            }
        }
        let catalog = try app.catalogRepository.mergeNXNative(scanned: [game], replacingSources: true, enableSource: true)
        app.applyCatalog(catalog)
        return catalog.nxnativeGames.first(where: { $0.titleId == titleId }) ?? game
    }

    /// A queued build starts in the background, without reopening the UI that requested it.
    /// `onQueued` runs when the build waits for another job or for the first environment check, so a panel can close
    /// and let the game's page show its queue pill.
    func startBuild(for game: PortedGame, extraArguments: [String] = [], onStarted: (() -> Void)? = nil,
                    onQueued: (() -> Void)? = nil) {
        // A build would refuse the removal that waits for its Undo time.
        guard app.undoOffers.pendingSubject != game.id else { return SoundEffectService.shared.play(.error) }
        lastBuildPress = .now
        submitBuild(for: game, extraArguments: extraArguments, onStarted: onStarted, onQueued: onQueued)
    }

    /// The first environment check has not finished: a build asked for now waits for it, and starts it.
    var environmentCheckPending: Bool { app.setup.isNxnativeValid && app.setup.environmentStatus == nil }

    func submitBuild(for game: PortedGame, extraArguments: [String], onStarted: (() -> Void)?,
                     onQueued: (() -> Void)? = nil,
                     withoutCache: Bool = false, preferLocalCache: Bool = false, request: BuildRequest? = nil) {
        let rebuild = game.url.pathExtension.lowercased() == "app" && game.cloudImportPending != true
        var request = request ?? BuildRequest(gameID: game.id, name: game.name, arguments: extraArguments,
                                              withoutCache: withoutCache, rebuild: rebuild || withoutCache)
        if preferLocalCache { request.preferLocalCache = true }
        guard !app.cloudLibrary.isQuitting, activeBuildRequest?.gameID != game.id,
              checkingCloudBuild?.id != game.id, !app.buildQueue.contains(game.id) else { return }
        if mustQueueBuild {
            if enqueueBuild(request) { onQueued?() }
            scheduleNextBuild()
            return
        }
        startBuildImmediately(for: game, request: request, onStarted: onStarted, queued: false)
    }

    /// Cancel takes the place of the button that asked for the build: the rest of a double click there must not press it.
    private func repeatsBuildPress() -> Bool {
        guard let last = lastBuildPress, ContinuousClock.now - last < .seconds(NSEvent.doubleClickInterval) else { return false }
        lastBuildPress = .now
        return true
    }

    func cancelQueuedBuild(_ id: UUID) {
        guard !repeatsBuildPress(), let request = pendingBuilds.remove(id) else { return }
        app.recordActivity(request.id, job: .build(request), name: request.name, outcome: .cancelled)
        publishBuildQueue()
        scheduleNextBuild()
    }

    func restoreBuildQueue(_ stored: [BuildRequest]) {
        let submitted = pendingBuilds.entries.map(\.value)
        for request in submitted { pendingBuilds.cancel(request.gameID) }
        for request in BuildRequest.restoring(stored) + submitted {
            enqueueBuild(request)
        }
        hasRestoredBuildQueue = true
        if !stored.isEmpty || !submitted.isEmpty { publishBuildQueue() }
        scheduleNextBuild()
    }

    func retryBuild(_ request: BuildRequest) -> Bool {
        // Only automatic resume is local-only. An explicit retry can ask to recover missing files.
        var retry = request
        retry.localSourcesOnly = false
        // A game waiting to leave the library is not built again from Activity either.
        guard app.undoOffers.pendingSubject != request.gameID else { return false }
        guard hasRestoredBuildQueue, !app.cloudLibrary.isQuitting, enqueueBuild(retry) else { return false }
        scheduleNextBuild()
        return true
    }

    @discardableResult
    private func enqueueBuild(_ request: BuildRequest) -> Bool {
        guard pendingBuilds.enqueue(request, id: request.gameID,
                                    activeID: activeBuildRequest?.gameID ?? checkingCloudBuild?.id) else { return false }
        publishBuildQueue()
        return true
    }

    func publishBuildQueue() {
        app.buildQueue = pendingBuilds.ids
        guard hasRestoredBuildQueue else { return }
        hasBuildQueueWrites = true
        buildQueueStore.save([activeBuildRequest].compactMap { $0 } + pendingBuilds.entries.map(\.value)) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                let message = L10n.text("The build queue could not be saved. Builds may not resume after quitting.")
                self.app.logs.append(LogEntry(level: .error, message: message))
                self.app.alertMessage = message
            }
        }
    }

    func scheduleNextBuild() {
        guard !app.buildQueue.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in self?.startNextBuild() }
    }

    private func startNextBuild() {
        guard hasRestoredBuildQueue, !app.isBuilding, !app.isCheckingCloudBuild, !app.isScanningLibrary,
              !app.setup.isSwitchingEngine,
              !app.cloudQuitRequested, !app.cloudLibrary.isQuitting,
              !app.cloudLibrary.isChangingConnection, !app.isCleaningStorage, !app.isUpdatingApp,
              app.settingsNotice == nil,
              app.cloudLibrary.archive == nil || app.cloudLibrary.hasRestoredQueue else { return }
        while !app.isBuilding && !app.isCheckingCloudBuild {
            var target: PortedGame?
            guard let first = pendingBuilds.entries.first?.value,
                  let entry = pendingBuilds.takeNext({ id in
                guard let game = app.libraryGames.first(where: { $0.id == id }) else { return .skip }
                guard !buildTitleBusy(game) else { return .wait }
                let sourcesAvailable = GameResourceState.sourcesAvailable(for: game)
                guard first.localSourcesOnly ? first.canResumeAutomatically(game)
                    : (sourcesAvailable || app.canCheckCloudSources(for: game)) else {
                    return .skip
                }
                if environmentCheckPending {
                    if !app.setup.isCheckingEnvironment { app.setup.refreshCompatibility() }
                    return .wait
                }
                target = game
                return .start
            }) else { return }
            guard let target else {
                let refusal = NXLibraryError.missingSources.refusal
                logSkippedBuild(entry.value.name, reason: refusal.what)
                app.recordActivity(entry.value.id, job: .build(entry.value), name: entry.value.name, outcome: .failed(refusal.what))
                recordRefusal(refusal, gameID: entry.value.gameID)
                publishBuildQueue()
                continue
            }
            startBuildImmediately(for: target, request: entry.value, onStarted: nil, queued: true)
        }
    }

    func logSkippedBuild(_ name: String, reason: String) {
        app.logs.append(LogEntry(level: .warning, message: L10n.format("Skipped build for %@: %@", [name, reason])))
    }

    private func buildTitleBusy(_ game: PortedGame) -> Bool {
        app.appIcon.appIconsInFlight.contains(game.id)
            || RunningGameMonitor.runningApplication(for: game) != nil
            || app.cloudLibrary.conflicts(with: buildScope(for: game))
            || app.savesAreBusy(for: game)
    }

    private func startBuildImmediately(for game: PortedGame, request: BuildRequest, onStarted: (() -> Void)?,
                                       queued: Bool) {
        activeBuildRequest = request
        publishBuildQueue()
        requestCloudBuild(for: game, archive: app.cloudLibrary.archive, extraArguments: request.arguments, onStarted: onStarted,
                          withoutCache: request.withoutCache, queuedName: queued ? request.name : nil,
                          request: request, canStart: queued ? { [weak self] target in
                guard let self else { return false }
                guard !self.buildTitleBusy(target) else {
                    self.activeBuildRequest = nil
                    self.pendingBuilds.retryFirst((request.gameID, request))
                    self.publishBuildQueue()
                    return false
                }
                return true
            } : nil)
    }

    /// Without a cloud library: the engine and the keys, then the build.
    @MainActor private func startLocalBuild(for game: PortedGame, extraArguments: [String], onStarted: (() -> Void)?,
                                            withoutCache: Bool, queuedName: String?, canStart: ((PortedGame) -> Bool)?) async {
        do {
            let inspection = try await inspectBuild(for: game)
            guard !app.cloudLibrary.isQuitting, canStart?(game) != false else { return }
            try beginBuild(for: game, inspection: inspection, extraArguments: extraArguments, withoutCache: withoutCache)
            onStarted?()
        } catch is CancellationError {
            finishActivityBuild(.cancelled)
        } catch {
            finishActivityBuild(.failed(error.localizedDescription))
            reportUnstartedBuild(error, queuedName: queuedName, gameID: game.id)
        }
    }

    private func reportUnstartedBuild(_ error: Error, queuedName: String?, gameID: UUID) {
        guard let queuedName else { return presentBuildError(error) }
        logSkippedBuild(queuedName, reason: error.localizedDescription)
        recordRefusal((error as? NXLibraryError)?.refusal, gameID: gameID)
    }

    /// A queued build has no screen to tell the player: the refusal's cause and button go on the game's page.
    func recordRefusal(_ refusal: BuildRefusal?, gameID: UUID) {
        guard let refusal, var game = app.libraryGames.first(where: { $0.id == gameID }) else { return }
        game.portingFailure = .failed
        game.portingFailureReason = .refused(refusal)
        _ = app.persistBuildOutcome(game)
    }

    func finishActivityBuild(_ outcome: ActivityHistory.Outcome) {
        guard let request = activeBuildRequest, !app.cloudLibrary.isQuitting else { return }
        app.recordActivity(request.id, job: .build(request), name: request.name, outcome: outcome)
        activeBuildRequest = nil
        publishBuildQueue()
    }

    /// Accepts a build: the game shows it from this turn on, then its checks run without holding the window.
    func requestCloudBuild(for game: PortedGame, archive: CloudGameArchive?, extraArguments: [String],
                           onStarted: (() -> Void)?, withoutCache: Bool = false,
                           queuedName: String? = nil, request: BuildRequest? = nil,
                           canStart: ((PortedGame) -> Bool)? = nil,
                           afterSourcesDownloaded: (() -> Void)? = nil) {
        guard !app.isCheckingCloudBuild else { return }
        let target = app.libraryGames.first(where: { $0.id == game.id }) ?? game
        do { try checkBuildIdle(for: target) }
        catch {
            if request != nil { finishActivityBuild(.failed(error.localizedDescription)) }
            reportUnstartedBuild(error, queuedName: queuedName, gameID: target.id)
            return
        }
        checkingCloudBuild = (target.id, buildScope(for: target))
        app.isCheckingCloudBuild = true
        cloudBuildCheckTask = Task { @MainActor in
            guard !Task.isCancelled else {
                if request != nil { finishActivityBuild(.cancelled) }
                finishCloudBuildCheck()
                return
            }
            if let afterSourcesDownloaded, GameResourceState.sourcesAvailable(for: target) {
                finishCloudBuildCheck()
                afterSourcesDownloaded()
                return
            }
            defer {
                if request?.id == activeBuildRequest?.id, request != nil, !app.isBuilding {
                    finishActivityBuild(Task.isCancelled ? .cancelled : .failed(L10n.text("Build needs your attention.")))
                }
                finishCloudBuildCheck()
            }
            guard let archive else {
                await startLocalBuild(for: target, extraArguments: extraArguments, onStarted: onStarted,
                                      withoutCache: withoutCache, queuedName: queuedName, canStart: canStart)
                return
            }
            await app.startCloudBuild(for: game, archive: archive, extraArguments: extraArguments,
                                      onStarted: onStarted, withoutCache: withoutCache,
                                      queuedName: queuedName, request: request, canStart: canStart,
                                      afterSourcesDownloaded: afterSourcesDownloaded)
        }
    }

    private func finishCloudBuildCheck() {
        cloudBuildCheckTask = nil
        checkingCloudBuild = nil
        app.isCheckingCloudBuild = false
        withdrawStopQuestions()
        scheduleNextBuild()
    }

    @discardableResult
    func cancelCloudBuildCheck(for id: UUID) -> Bool {
        guard checkingCloudBuild?.id == id, let cloudBuildCheckTask else { return false }
        if !repeatsBuildPress() { cloudBuildCheckTask.cancel() }
        return true
    }

    private func checkBuildIdle(for game: PortedGame) throws {
        guard !app.isBuilding else { throw NXLibraryError.buildAlreadyRunning }
        guard !app.setup.isSwitchingEngine else {
            throw NXLibraryError.environmentBlocked(L10n.text("The engine is changing. Wait for it to finish."))
        }
        guard RunningGameMonitor.runningApplication(for: game) == nil else { throw CloudArchiveError.busy }
        guard !app.cloudLibrary.isChangingConnection,
              !app.cloudLibrary.isWorking || !app.cloudLibrary.conflicts(with: buildScope(for: game)) else {
            throw CloudArchiveError.busy
        }
        guard !app.isCleaningStorage else { throw NXLibraryError.environmentBlocked(L10n.text("Storage is being cleaned. Wait for it to finish.")) }
        guard !app.isUpdatingApp else { throw NXLibraryError.environmentBlocked(L10n.text("The app is updating. Wait for it to finish.")) }
        guard !app.appIcon.appIconsInFlight.contains(game.id) else {
            throw NXLibraryError.environmentBlocked(L10n.text("The app icon is being updated. Wait for it to finish."))
        }
    }

    /// What the Mac, the engine and the keys answer about a build.
    struct BuildInspection {
        /// What was asked about: the answers are worth nothing for another engine folder or other game files.
        let checkout: String
        let sources: [GameFileItem]
        let developerDir: URL
        let workshop: Workshop
        let report: CompatibilityReport
        /// Nil when the game needs no keys, or none are imported.
        let keys: KeyCheck.Outcome?
    }

    /// Asked at build time: the engine tree, Metal compiler or CLI may have changed since the last Settings/launch
    /// check. Off the main thread: it runs git, xcrun and the engine's Python, and reads the game files.
    @MainActor func inspectBuild(for game: PortedGame) async throws -> BuildInspection {
        let target = app.libraryGames.first(where: { $0.id == game.id }) ?? game
        _ = try checkBuildInputs(for: target)
        let requiresKeys = SourceSelection.requiresKeys(target.sources)
        let checkout = app.setup.nxnativePath
        let developerDir = await Task.detached(priority: .userInitiated) { SetupModel.resolveDeveloperDir() }.value
        let engine = app.setup.engineAdapter(developerDir: developerDir, checkout: checkout, keys: requiresKeys ? app.setup.keysDirectory : nil)
        let toolchain = app.setup.engineToolchain
        let keysURL = app.setup.managedKeysURL
        let files = KeyCheck.parts(target.sources.map { ($0.kind, $0.url) })
        let inspection = await Task.detached(priority: .userInitiated) {
            let (workshop, report) = engine.compatibility(toolchain: toolchain)
            // Verify against the actual sources before extraction starts.
            var keys: KeyCheck.Outcome?
            if requiresKeys, case .available = workshop.localKeys { keys = KeyCheck.run(keysURL: keysURL, files: files) }
            return BuildInspection(checkout: checkout, sources: target.sources, developerDir: developerDir,
                                   workshop: workshop, report: report, keys: keys)
        }.value
        try Task.checkCancellation()
        return inspection
    }

    /// What refuses a build without asking the engine or opening the game files.
    private func checkBuildInputs(for target: PortedGame) throws -> EnvironmentStatus {
        try checkBuildIdle(for: target)
        if let request = activeBuildRequest, request.localSourcesOnly,
           !request.canResumeAutomatically(target) {
            throw NXLibraryError.missingSources
        }
        guard let titleId = target.titleId,
              UInt64(titleId, radix: 16) != nil else {
            throw NXLibraryError.missingTitleId
        }
        guard GameResourceState.sourcesAvailable(for: target) else {
            throw NXLibraryError.missingSources
        }
        if let problem = GameAppDestination.folderProblem(at: finalAppURL(for: target).deletingLastPathComponent()) {
            throw NXLibraryError.environmentBlocked(problem, cause: .gameFolder)
        }
        guard supportsSources(target.sources) else {
            throw NXLibraryError.environmentBlocked(L10n.text("These sources need an engine with extracted-folder or multi-title support."), cause: .engine)
        }
        guard SourceSelection.matchesNUPProgram(target.sources, titleID: titleId) else {
            throw NXLibraryError.environmentBlocked(L10n.text("The selected NUP program no longer matches this game. Choose the source again."))
        }
        if !SourceSelection.requiresKeys(target.sources) && !app.setup.engineSourceCapabilities.extractedFolders {
            throw NXLibraryError.environmentBlocked(L10n.text("This engine does not support extracted folders."), cause: .engine)
        }
        guard app.setup.isNxnativeValid else { throw NXLibraryError.engineMissing }
        guard let environmentStatus = app.setup.environmentStatus else {
            throw NXLibraryError.environmentBlocked(L10n.text("This Mac is still being checked. Try again in a moment."))
        }
        guard environmentStatus.canBuild else {
            throw NXLibraryError.environmentBlocked(environmentStatus.issues.joined(separator: " "), cause: .setup)
        }
        return environmentStatus
    }

    func beginBuild(for game: PortedGame, inspection: BuildInspection, extraArguments: [String] = [], verifiedCache: URL? = nil,
                    withoutCache: Bool = false, releaseCloudBuild: (() async -> Void)? = nil) throws {
        var target = app.libraryGames.first(where: { $0.id == game.id }) ?? game
        // Again: the game may have started, or its files or the engine changed, while the engine answered.
        let environmentStatus = try checkBuildInputs(for: target)
        guard inspection.checkout == app.setup.nxnativePath, inspection.sources == target.sources else { throw CloudArchiveError.busy }
        guard let titleId = target.titleId else { throw NXLibraryError.missingTitleId }
        // Snapshot the destination before any build work. Changing folders later cannot redirect this build.
        let finalApp = finalAppURL(for: target)
        let expectedDestination = BuildOutputInstaller.expectedDestination(at: finalApp)
        let reservedScope = buildScope(for: target)
        let requiresKeys = SourceSelection.requiresKeys(target.sources)
        let (workshop, report) = (inspection.workshop, inspection.report)
        if requiresKeys {
            switch workshop.localKeys {
            case .required: throw NXLibraryError.missingKeys
            case .invalid(let issue): throw NXLibraryError.invalidKeys(issue)
            case .available: break
            }
            if let keyOutcome = inspection.keys, keyOutcome.blocks, let reason = PortingFailureReason.from(keyOutcome) {
                throw NXLibraryError.keyCheck(reason, game: target.name)
            }
        }
        app.setup.compatibilityReport = report
        if !report.ok && !app.setup.allowUntestedToolchain {
            let reason = report.checks.filter { $0.status == .block }
                .map { "\($0.title): \($0.detail)" }.joined(separator: "; ")
            throw NXLibraryError.incompatibleToolchain(reason)
        }
        app.setup.environmentCheckGeneration = UUID()
        app.setup.isCheckingEnvironment = false
        let certified = report.ok && !app.setup.allowUntestedToolchain && !app.setup.usesNewestEngine
        activeBuildToolchain = ToolchainInfo(engineCommit: workshop.versions.expected,
            metalVersion: environmentStatus.metalVersion, xcodeVersion: environmentStatus.xcodeVersion,
            verified: certified,
            note: certified ? "Certified toolchain"
                : app.setup.usesNewestEngine ? "Newest engine, not yet tested by Arcane"
                : "Untested toolchain (explicit override)")

        let merged = try app.catalogRepository.mergeNXNative(scanned: [target], enableSource: true)
        app.applyCatalog(merged)
        guard let stored = merged.nxnativeGames.first(where: { $0.titleId == titleId }) else {
            throw NXLibraryError.missingSources
        }
        target = stored
        buildPreviousStatus = target.status

        let workspace: Workspace
        if !withoutCache, verifiedCache == nil, let path = target.buildCachePath {
            _ = try LocalBuildCache.readChain(ofCache: URL(fileURLWithPath: path))
        }
        let existingDirectory = target.workspacePath.map { URL(fileURLWithPath: $0) }
        let existingNames = Set(existingDirectory.flatMap {
            (try? FileManager.default.contentsOfDirectory(atPath: $0.path)) ?? []
        } ?? [])
        let expectedNames = target.sources.map { $0.url.lastPathComponent }
        let existingLinksOK = existingDirectory.map { directory in
            FileManager.default.fileExists(atPath: directory.path)
                && app.workspaceManager.brokenLinks(in: directory).isEmpty
                && expectedNames.allSatisfy { existingNames.contains($0) }
        } ?? false
        // On the app's drive when it can hold builds: the Mac's disk needs no room, the install is a rename.
        let scratch = BuildScratch.choose(core: app.core, appFolder: finalApp.deletingLastPathComponent(),
                                          existingWorkspace: existingDirectory)
        let managed = existingDirectory.map { BuildScratch.isManaged($0, core: app.core) } ?? false
        if let directory = existingDirectory, existingLinksOK, !managed,
           target.sources.allSatisfy({ source in
               source.layout == .package && (!app.hasCloudLibrary || !source.isSymlink) && source.url.resolvingSymlinksInPath()
                   == directory.appendingPathComponent(source.url.lastPathComponent).resolvingSymlinksInPath()
           }) {
            let cache = target.buildCachePath.map(URL.init(fileURLWithPath:))
                ?? directory.appendingPathComponent("\(titleId)_build")
            if !withoutCache && verifiedCache == nil {
                try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            }
            workspace = Workspace(directory: directory, buildCache: cache, links: [])
        } else {
            let detected = try detectedGame(from: target)
            workspace = try WorkspaceManager(root: scratch.workspaces).makeWorkspace(
                for: detected, mode: .staged, createCache: verifiedCache == nil && !withoutCache)
            if target.buildCachePath == nil {
                target.workspacePath = workspace.directory.path
                target.buildCachePath = workspace.buildCache.path
            }
        }

        do {
            app.applyCatalog(try app.catalogRepository.updateNXNative(id: target.id) {
                $0.workspacePath = target.workspacePath
                $0.buildCachePath = target.buildCachePath
            })
        } catch { app.reportCatalogFailure(error); throw error }

        let requiredDisk = SourceSelection.uniqueSize(target.sources) * 2 + 10_000_000_000
        var measured = Set<UInt64>()
        for volume in [workspace.directory, verifiedCache ?? workspace.buildCache, scratch.temp, finalApp.deletingLastPathComponent()] {
            if let device = BuildScratch.Volume.of(volume)?.device, !measured.insert(device).inserted { continue }
            if let free = freeBytes(at: volume), free < requiredDisk {
                let freeText = AppViewModel.formatBytes(free)
                let requiredText = AppViewModel.formatBytes(requiredDisk)
                let why = scratch.appDriveUnsupported
                    ? L10n.text(" The Game apps folder's drive can't hold build files (it needs APFS or Mac OS Extended), so the build uses this Mac's disk.")
                    : ""
                throw NXLibraryError.environmentBlocked(
                    L10n.format("Not enough free space at %@: %@ available, %@ needed.%@", [String(describing: volume.path), String(describing: freeText), String(describing: requiredText), String(describing: why)]),
                    cause: .space)
            }
        }

        let repo = URL(fileURLWithPath: app.setup.nxnativePath)
        let toolchain = app.setup.engineToolchain
        guard FileManager.default.isExecutableFile(atPath: toolchain.python.path) else {
            throw NXLibraryError.environmentBlocked(toolchain.isBundled
                ? L10n.text("The bundled Python is missing. Reinstall the app.")
                : L10n.text("The nxnative venv Python is missing."), cause: .setup)
        }

        let tempRoot = scratch.temp.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        var started = false
        defer { if !started { try? FileManager.default.removeItem(at: tempRoot) } }
        let tempApp = tempRoot.appendingPathComponent(finalApp.lastPathComponent)
        let logURL = app.core.appendingPathComponent("Logs").appendingPathComponent("\(titleId).log")
        try FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: logURL.path) {
            try OortSystem.trash(logURL)
        }

        let capabilities = app.setup.engineSourceCapabilities
        let codeMods: URL?
        do {
            codeMods = try BuildService.stageCodeMods(app.modStore(for: target), in: tempRoot,
                                                     engineSupportsMods: capabilities.codeMods)
        } catch let error as ModStoreError {
            throw NXLibraryError.environmentBlocked(AppViewModel.modMessage(error))
        }
        let stagedCodeMods = try codeMods.map { try FileManager.default.contentsOfDirectory(atPath: $0.path).sorted() }
        let movingCache = verifiedCache == nil && !withoutCache && target.buildCachePath.map {
            URL(fileURLWithPath: $0).standardizedFileURL.path != workspace.buildCache.standardizedFileURL.path
        } == true
        let workDir = withoutCache || movingCache ? tempRoot.appendingPathComponent("\(titleId)_build") : verifiedCache
        // A successful build without the old cache leaves its work folder as the game's cache.
        let cacheDestination = movingCache ? workspace.buildCache
            : withoutCache ? target.buildCachePath.map(URL.init(fileURLWithPath:)) ?? workspace.buildCache : nil
        // With --work-dir alone nxnative can still copy a profile from the old cache.
        let freshProfile = withoutCache || movingCache ? workDir.map { ["--profile-out", $0.appendingPathComponent("profile").path] } ?? [] : []
        let command = BuildCommandBuilder.make(
            repo: repo,
            toolchain: toolchain,
            workspace: workspace.directory,
            workDir: workDir,
            keys: requiresKeys ? app.setup.managedKeysURL : nil,
            output: tempApp,
            developerDir: inspection.developerDir,
            appName: target.name,
            bundleId: target.bundleId ?? "org.nxnative.\(titleId.lowercased())",
            language: app.runtimeSettings.loadRuntimeConfig(for: target).languageForBuild,
            titleId: capabilities.titleSelection ? titleId : nil,
            programIndex: SourceSelection.programIndex(for: target.sources, titleID: titleId,
                                                       nupPrograms: capabilities.nupPrograms),
            packageVersion: capabilities.titleSelection
                ? SourceSelection.packageVersion(for: target.sources, stagedSelection: !workspace.links.isEmpty) : nil,
            allowUntestedToolchain: app.setup.allowUntestedToolchain,
            nextendoClientID: app.settingsStore?.settings.nextendoClientID ?? NextendoLaunch.buildClientID,
            codeModsFolder: codeMods,
            extraArguments: extraArguments + freshProfile
        )
        lastPortingCommand = [command.executable.path] + command.arguments

        stopStageElapsedTimer()
        buildStartedAt = Date()
        buildTempDirectory = tempRoot
        app.buildLogURL = logURL
        currentBuildCacheURL = workDir ?? workspace.buildCache
        activeCloudBuildScope = reservedScope
        isPollingPipelineArchive = false
        if !keepsDraft(against: titleId) { self.buildWizardStep = 3 }
        buildOutcomeGameID = nil
        app.currentBuildGameID = target.id
        app.lastBuildGameID = target.id
        app.isBuilding = true
        // The request belongs to an accepted porting, never to startup or Steam-only use.
        NotificationService.shared.requestAuthorization()
        self.isCancellingBuild = false
        self.isInstallingBuild = false
        self.buildState = .running
        self.buildError = nil
        self.portingFailureReason = nil
        app.lastError = nil
        self.buildSuccessPath = nil
        self.buildHeldGameID = nil
        self.progressFraction = 0
        self.currentStageName = "Preparing build"
        self.currentStepName = ""
        self.stageIndex = 0
        self.totalStages = 0
        self.etaSeconds = nil
        self.buildStages.removeAll()
        app.portingProgress = PortingProgress()
        app.frontGameID = target.id
        app.logs.append(LogEntry(level: .info,
                             message: L10n.format("Build started for %@ (%@).", [String(describing: target.name), String(describing: titleId)])))
        app.logs.append(LogEntry(level: .info,
                             message: L10n.format("Workspace: %@", [String(describing: workspace.directory.path)])))
        app.logs.append(LogEntry(
            level: .info,
            message: report.ok
                ? L10n.text("Toolchain gate: certified.")
                : L10n.text("Toolchain gate: overridden; this build will be recorded as untested.")
        ))

        let service = BuildService()
        buildService = service
        started = true

        func run(_ command: BuildCommand) {
            let nextendoRequested = command.environment[NextendoLaunch.clientIDKey] != nil
            service.start(
                command: command,
                logURL: logURL,
                tempApp: tempApp,
                finalApp: finalApp,
                expectedDestination: expectedDestination,
                // Replacing the app under its running game can crash it: the new app waits for the game to quit.
                holdInstall: { [target] in RunningGameMonitor.runningApplication(for: target) != nil },
                acquireInstall: { [weak self, target] in try self?.app.requireSaveInstallLease(for: target) },
                onInstalling: { [weak self, weak service] in
                    DispatchQueue.main.async {
                        guard let self, let service, self.buildService === service else { return }
                        self.stopStageElapsedTimer()
                        self.isInstallingBuild = true
                        self.withdrawStopQuestions()
                    }
                },
                eventHandler: { [weak self, weak service] event in
                    DispatchQueue.main.async {
                        guard let service, self?.buildService === service else { return }
                        self?.handleBuildEvent(event)
                    }
                },
                completion: { [weak self, weak service] result in
                    Task { @MainActor in
                        guard let self, let service, self.buildService === service else {
                            if let releaseCloudBuild { await releaseCloudBuild() }
                            return
                        }
                        if !self.isCancellingBuild, let offline = command.retryWithoutNextendo(after: result) {
                            self.restartWithoutNextendo(log: logURL)
                            run(offline)
                            return
                        }
                        await self.finishBuild(result, gameID: target.id,
                                               finalApp: finalApp, tempDir: tempRoot,
                                               adoptingCache: workDir.flatMap { work in cacheDestination.map { (work, $0) } },
                                               relocatedCache: movingCache,
                                               nextendoRequested: nextendoRequested, stagedCodeMods: stagedCodeMods,
                                               releaseCloudBuild: releaseCloudBuild)
                    }
                }
            )
        }
        run(command)
    }

    /// Nextendo stopped the build: one discreet line, the first log kept beside the new one, and the stages start over.
    private func restartWithoutNextendo(log: URL) {
        let aside = log.deletingPathExtension().appendingPathExtension("nextendo.log")
        if FileManager.default.fileExists(atPath: aside.path) { try? OortSystem.trash(aside) }
        try? FileManager.default.moveItem(at: log, to: aside)
        let note = L10n.text("Nextendo unavailable: building for offline and local play.")
        app.logs.append(LogEntry(level: .warning, message: note))
        buildStages.removeAll()
        progressFraction = 0
        stageIndex = 0
        totalStages = 0
        etaSeconds = nil
        app.portingProgress = PortingProgress()
        currentStageName = "Preparing build"
        currentStepName = note
    }

    func cancelBuild() {
        guard app.isBuilding, buildService?.cancel() == true else { return }
        stopStageElapsedTimer()
        self.isCancellingBuild = true
        self.currentStageName = "Cancelling build..."
        app.logs.append(LogEntry(level: .warning, message: L10n.text("Cancelling build...")))
    }

    func openOutputInFinder() {
        guard let path = self.buildSuccessPath else { return }
        OutsideOort.reveal([URL(fileURLWithPath: path)])
    }

    func openBuildLog() {
        guard let url = app.buildLogURL else {
            app.lastError = "No build log is available yet."
            app.logs.append(LogEntry(level: .warning, message: app.lastError!))
            return
        }
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: url.path) {
            OutsideOort.reveal([url])
        } else {
            OutsideOort.reveal([directory])
        }
    }

    func retryLastBuild() {
        guard let id = app.lastBuildGameID,
              let game = app.libraryGames.first(where: { $0.id == id }) else {
            app.lastError = "The last built game is no longer in the library."
            app.logs.append(LogEntry(level: .error, message: app.lastError!))
            return
        }
        if app.canRetryReadyInstall {
            app.installPendingBuilds(only: id, automatic: false)
            return
        }
        startBuild(for: game)
    }
}
