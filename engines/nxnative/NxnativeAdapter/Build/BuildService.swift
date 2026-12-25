import Foundation
import Darwin
import IOKit.pwr_mgt
import OortLibrary

public struct BuildResult: Equatable {
    public var success: Bool
    public var exitCode: Int32
    public var cancelled: Bool
    public var logURL: URL
    public var outputURL: URL?
    /// A valid compiled app waiting for installation. The caller must keep its folder.
    public var heldApp: URL?
    public var heldForSave: Bool
    public var error: String?
    public var expectedDestination: BuildOutputInstaller.DestinationExpectation?

    public var installationFailed: Bool { !success && !cancelled && heldApp != nil }

    public init(success: Bool, exitCode: Int32, cancelled: Bool,
                logURL: URL, outputURL: URL? = nil, heldApp: URL? = nil, error: String? = nil,
                expectedDestination: BuildOutputInstaller.DestinationExpectation? = nil, heldForSave: Bool = false) {
        self.success = success
        self.exitCode = exitCode
        self.cancelled = cancelled
        self.logURL = logURL
        self.outputURL = outputURL
        self.heldApp = heldApp
        self.heldForSave = heldForSave
        self.error = error
        self.expectedDestination = expectedDestination
    }
}

// @unchecked: `stateLock` guards the process and its callbacks, `ioQueue` owns the log, buffers and sleep assertion once it runs.
public final class BuildService: @unchecked Sendable {
    /// A build reads only enabled patches, copied out of the live folders so later edits target the next build.
    public static func stageCodeMods(_ store: ModStore?, in temp: URL, engineSupportsMods: Bool) throws -> URL? {
        guard let store else { return nil }
        let selected = try store.enabledCodeMods()
        guard !selected.isEmpty else { return nil }
        guard engineSupportsMods else {
            throw ModStoreError.writeFailed(L10n.text("The selected engine cannot build code mods. Switch engines or turn them off."))
        }
        // nxnative splits --mods on commas, and the patch paths on colons.
        let folder = temp.appendingPathComponent("code-mods")
        guard !folder.path.contains(","), folder.path.rangeOfCharacter(from: ModSupport.patchSeparators) == nil else {
            throw ModStoreError.writeFailed(L10n.text("Code mods can't build in a path containing a comma, colon or line break."))
        }
        _ = try store.codeMods(selected, stage: folder)
        return folder
    }

    private let fm: FileManager
    private let ioQueue = DispatchQueue(label: "io.github.sofianbll.oortnx.build.io")
    private let stateLock = NSLock()
    private var process: Process?
    private var logHandle: FileHandle?
    private var stdoutBuffer = Data()
    private var stderrBuffer = Data()
    private var cancelled = false
    /// From the moment an installation starts until it succeeds, the build's temporary folder can hold the app it replaces.
    private var tempFolderInUse = false
    private var eventHandler: ((BuildEvent) -> Void)?
    private var completion: ((BuildResult) -> Void)?
    private var sleepAssertion: IOPMAssertionID?
    /// How long a stop waits before it kills what is left. Since nxnative 0b124486 every tool the build script
    /// runs leads a session of its own, which a signal to the build's process group does not reach: on SIGTERM
    /// the script stops that session itself, killing what is left of it after 5 s (dm/tools/proc_group.py GRACE),
    /// then exits with 143. Killing the script before then would leave its tools running with no parent.
    private let stopGrace: TimeInterval

    public init(fileManager: FileManager = .default, stopGrace: TimeInterval = 8) {
        self.fm = fileManager
        self.stopGrace = stopGrace
    }

    deinit {
        // A backstop for callers that drop the service without cancelling.
        stateLock.lock()
        let running = process
        stateLock.unlock()
        if let running, running.isRunning {
            Self.kill(tree: running.processIdentifier)
        }
    }

    public var isRunning: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return process?.isRunning == true
    }

    public func start(
        command: BuildCommand,
        logURL: URL,
        tempApp: URL,
        finalApp: URL,
        expectedDestination: BuildOutputInstaller.DestinationExpectation? = nil,
        holdInstall: @escaping @Sendable () -> Bool = { false },
        acquireInstall: @escaping @Sendable () throws -> (() -> Void)? = { {} },
        onInstalling: @escaping @Sendable () -> Void = {},
        eventHandler: @escaping (BuildEvent) -> Void,
        completion: @escaping (BuildResult) -> Void
    ) {
        stateLock.lock()
        let alreadyRunning = process?.isRunning == true
        if !alreadyRunning {
            cancelled = false
            tempFolderInUse = false
            self.eventHandler = eventHandler
            self.completion = completion
        }
        stateLock.unlock()
        guard !alreadyRunning else { return }
        let destination = expectedDestination ?? BuildOutputInstaller.expectedDestination(at: finalApp, fileManager: fm)
        stdoutBuffer.removeAll(keepingCapacity: true)
        stderrBuffer.removeAll(keepingCapacity: true)

        try? fm.createDirectory(at: logURL.deletingLastPathComponent(),
                                withIntermediateDirectories: true)
        fm.createFile(atPath: logURL.path, contents: nil)
        logHandle = try? FileHandle(forWritingTo: logURL)
        if logHandle == nil { reportLogWriteFailure() }

        var assertion = IOPMAssertionID(0)
        if IOPMAssertionCreateWithName(
            kIOPMAssertionTypeNoIdleSleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Arcane build" as CFString,
            &assertion
        ) == kIOReturnSuccess {
            sleepAssertion = assertion
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        // set -m makes the wrapper its own process-group leader, so cancel()
        // can signal the compiler and every tool it spawned.
        process.arguments = ["-c", "set -m; exec \"$@\"", "nxbuild",
                             command.executable.path] + command.arguments
        process.currentDirectoryURL = command.workingDirectory
        process.environment = command.environment
        self.process = process

        let out = Pipe()
        let err = Pipe()
        let outputClosed = DispatchGroup()
        outputClosed.enter()
        outputClosed.enter()
        process.standardOutput = out
        process.standardError = err
        out.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                outputClosed.leave()
            } else {
                self?.consume(data, isError: false)
            }
        }
        err.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                outputClosed.leave()
            } else {
                self?.consume(data, isError: true)
            }
        }
        process.terminationHandler = { [weak self] proc in
            self?.finish(proc: proc, logURL: logURL,
                         tempApp: tempApp, finalApp: finalApp, expectedDestination: destination, holdInstall: holdInstall,
                         acquireInstall: acquireInstall, onInstalling: onInstalling, outputClosed: outputClosed)
        }

        do {
            try process.run()
        } catch {
            // Nothing will reach EOF or the termination handler: close the log and both pipes here.
            for pipe in [out, err] {
                pipe.fileHandleForReading.readabilityHandler = nil
                try? pipe.fileHandleForReading.close()
                try? pipe.fileHandleForWriting.close()
            }
            try? logHandle?.close()
            logHandle = nil
            releaseAssertion()
            stateLock.lock()
            let done = self.completion
            self.process = nil
            self.completion = nil
            self.eventHandler = nil
            stateLock.unlock()
            done?(BuildResult(success: false, exitCode: -1, cancelled: false,
                              logURL: logURL, outputURL: nil,
                              error: error.localizedDescription))
        }
    }

    @discardableResult
    public func cancel() -> Bool {
        stateLock.lock()
        guard let process, !cancelled else { stateLock.unlock(); return false }
        cancelled = true
        stateLock.unlock()
        if process.isRunning {
            killpg(process.processIdentifier, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + stopGrace) {
                if process.isRunning { Self.kill(tree: process.processIdentifier) }
            }
        }
        return true
    }

    /// Synchronous stop for app termination: the same SIGTERM as a cancel, so the engine stops its tools, waiting at
    /// most `stopGrace` (a build that stops normally ends in well under a second), then everything still running.
    /// `tempFolder` is removed unless an installation is using it. `cancelled` and `tempFolderInUse` change under the same
    /// lock, so an installation either has started, and the folder stays, or never will.
    public func terminateNow(removing tempFolder: URL? = nil) {
        stateLock.lock()
        cancelled = true
        let process = self.process
        let keepsFolder = tempFolderInUse
        stateLock.unlock()
        if let process, process.isRunning {
            killpg(process.processIdentifier, SIGTERM)
            let deadline = Date().addingTimeInterval(stopGrace)
            while process.isRunning, Date() < deadline { usleep(50_000) }
            if process.isRunning { Self.kill(tree: process.processIdentifier) }
        }
        // ignored: the app is closing, and what is left is only an unfinished build
        if let tempFolder, !keepsFolder { try? fm.removeItem(at: tempFolder) }
    }

    /// SIGKILL to the build's process group and to every process descended from its leader, listed before any
    /// is killed: a tool in a session of its own is still the script's child while the script runs.
    static func kill(tree leader: pid_t) {
        var found: [pid_t] = []
        var pending = [leader]
        while let parent = pending.popLast() {
            let count = proc_listchildpids(parent, nil, 0)
            guard count > 0 else { continue }
            var children = [pid_t](repeating: 0, count: Int(count) + 32)
            let listed = proc_listchildpids(parent, &children, Int32(children.count * MemoryLayout<pid_t>.size))
            for child in children.prefix(max(0, Int(listed))) where child > 0 && !found.contains(child) {
                found.append(child)
                pending.append(child)
            }
        }
        killpg(leader, SIGKILL)
        for pid in found { Darwin.kill(pid, SIGKILL) }
    }

    private func consume(_ data: Data, isError: Bool) {
        guard !data.isEmpty else { return }
        ioQueue.async { [weak self] in
            guard let self else { return }
            do { try self.logHandle?.write(contentsOf: data) }
            catch {
                try? self.logHandle?.close()
                self.logHandle = nil
                self.reportLogWriteFailure()
            }
            if isError {
                self.stderrBuffer.append(data)
                self.drain(&self.stderrBuffer, asError: true)
            } else {
                self.stdoutBuffer.append(data)
                self.drain(&self.stdoutBuffer, asError: false)
            }
        }
    }

    private func reportLogWriteFailure() {
        eventHandler?(.log(L10n.text("The build log could not be written. Porting continues.")))
    }

    private func drain(_ buffer: inout Data, asError: Bool, atEOF: Bool = false) {
        while let newline = buffer.firstIndex(of: 0x0a) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            emit(line, asError: asError)
        }
        if atEOF, !buffer.isEmpty {
            emit(buffer, asError: asError)
            buffer.removeAll(keepingCapacity: true)
        }
    }

    private func emit(_ data: Data, asError: Bool) {
        // Decode complete lines, so a pipe read may safely split any UTF-8 character.
        // Malformed text stays visible; the disk log always keeps the original bytes.
        let line = String(decoding: data, as: UTF8.self)
        if asError { eventHandler?(.log(line)) }
        else if let event = BuildEventParser.parse(line) { eventHandler?(event) }
    }

    /// `holdInstall` is asked once the build succeeds: true keeps the new app at `tempApp` (its game is running and
    /// replacing the app under it can crash it).
    private func finish(proc: Process, logURL: URL, tempApp: URL, finalApp: URL,
                        expectedDestination: BuildOutputInstaller.DestinationExpectation,
                        holdInstall: @escaping @Sendable () -> Bool, acquireInstall: @escaping @Sendable () throws -> (() -> Void)?,
                        onInstalling: @escaping @Sendable () -> Void,
                        outputClosed: DispatchGroup) {
        // The process may exit before the last pipe callback. Finish only after
        // both streams reached EOF and all their queued bytes were consumed.
        outputClosed.notify(queue: ioQueue) { [weak self] in
            guard let self else { return }
            self.drain(&self.stdoutBuffer, asError: false, atEOF: true)
            self.drain(&self.stderrBuffer, asError: true, atEOF: true)
            try? self.logHandle?.close()
            self.logHandle = nil
            self.releaseAssertion()

            self.stateLock.lock()
            let wasCancelled = self.cancelled
            let installs = !wasCancelled && proc.terminationStatus == 0
            self.tempFolderInUse = installs
            let done = self.completion
            self.completion = nil
            self.eventHandler = nil
            self.process = nil
            self.stateLock.unlock()

            var success = false
            var held: URL?
            var heldForSave = false
            var error: String?
            if installs {
                do {
                    guard self.fm.fileExists(atPath: tempApp.appendingPathComponent("Contents/Info.plist").path) else {
                        throw BuildInstallError.invalidApp(tempApp.path)
                    }
                    onInstalling()
                    held = tempApp
                    let running = holdInstall()
                    let release = try (running ? nil : acquireInstall())
                    defer { release?() }
                    if release != nil {
                        try BuildOutputInstaller.install(tempApp: tempApp, finalApp: finalApp,
                                                         fileManager: self.fm, requiresExistingParent: true,
                                                         expectedDestination: expectedDestination)
                        held = nil
                    } else {
                        // The lease also checks for a game that opened after the first check.
                        heldForSave = !running && !holdInstall()
                    }
                    success = true
                } catch let failure {
                    error = failure.localizedDescription
                }
            } else if !wasCancelled {
                error = "Build exited with status \(proc.terminationStatus)"
            }
            if held == nil {
                self.stateLock.lock()
                self.tempFolderInUse = false
                self.stateLock.unlock()
            }
            let result = BuildResult(
                success: success, exitCode: proc.terminationStatus,
                cancelled: wasCancelled, logURL: logURL,
                outputURL: success && held == nil ? finalApp : nil, heldApp: held, error: error,
                expectedDestination: held == nil ? nil : expectedDestination, heldForSave: heldForSave
            )
            done?(result)
        }
    }

    private func releaseAssertion() {
        if let sleepAssertion {
            IOPMAssertionRelease(sleepAssertion)
            self.sleepAssertion = nil
        }
    }
}
