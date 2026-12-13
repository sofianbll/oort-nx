import Foundation
import OSLog

/// One local Switch launch trace. Only a fresh attempt ID, elapsed time and fixed milestones reach either log.
@MainActor
final class LaunchTiming {
    enum Stage: String {
        case play
        case preparationBegan = "preparation-began"
        case waitingForInstallation = "waiting-for-installation"
        case waitingForIcon = "waiting-for-icon"
        case waitingForConfirmation = "waiting-for-confirmation"
        case engineSaveCheckBegan = "engine-save-check-began"
        case engineSaveCheckPassed = "engine-save-check-passed"
        case engineSaveCloudSendObserved = "engine-save-cloud-send-observed"
        case engineSaveConcurrentRefused = "engine-save-concurrent-refused"
        case saveGateAcquired = "save-gate-acquired"
        case saveGateBlocked = "save-gate-blocked"
        case nextendoBegan = "nextendo-began"
        case nextendoOnline = "nextendo-online"
        case nextendoOffline = "nextendo-offline-fallback"
        case nextendoSkipped = "nextendo-skipped"
        case preparationEnded = "preparation-ended"
        case launchRefused = "launch-refused"
        case opening
        case openFailed = "open-failed"
        case alreadyOpen = "already-open"
        case handedOff = "handed-off"
        case appOpened = "app-opened"
        case appExited = "app-exited"
        case windowObserved = "window-observed"
        case windowTimedOut = "window-timed-out"
        case windowObservationCancelled = "window-observation-cancelled"
    }

    private static let log = Logger(subsystem: "io.github.sofianbll.oortnx", category: "launch-timing")
    private let attempt = UUID().uuidString
    private let started = DispatchTime.now()
    private let append: (LogEntry) -> Void

    init(append: @escaping (LogEntry) -> Void) {
        self.append = append
        record(.play, at: started)
    }

    func record(_ stage: Stage, at instant: DispatchTime = .now()) {
        let milliseconds = (instant.uptimeNanoseconds - started.uptimeNanoseconds) / 1_000_000
        let message = "Launch timing \(attempt) +\(milliseconds) ms \(stage.rawValue)"
        Self.log.notice("\(message, privacy: .public)")
        append(LogEntry(level: .step, message: message))
    }
}
