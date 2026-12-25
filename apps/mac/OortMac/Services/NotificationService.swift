import Foundation
import UserNotifications
import AppKit
import OortLibrary
import NxnativeAdapter
import os

extension Notification.Name {
    /// A porting notification was clicked; userInfo carries "gameID" and "outcome" ("ready" or "failed").
    static let nxLibraryPortingNoticeOpened = Notification.Name("NXLibraryPortingNoticeOpened")
}

/// Sends the end-of-porting notification (`PortingNotice` decides when) and routes its click.
final class NotificationService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationService()
    /// The notification center exists only for a bundled app: an executable run alone (a probe, a test host) gets an
    /// exception from `UNUserNotificationCenter.current()`, so nothing may touch `shared` there.
    static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }
    private static let log = Logger(subsystem: "io.github.sofianbll.oortnx", category: "notifications")

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    func requestAuthorization() {
        Task { _ = await authorize() }
    }

    /// The macOS request, answered: also the one Settings → Permissions makes. macOS asks once; a refusal stays.
    func authorize() async -> Bool {
        do {
            return try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            Self.log.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// What macOS says now, without asking.
    func status() async -> NotificationStatus {
        switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        case .authorized, .provisional, .ephemeral: .allowed
        @unknown default: .notAsked
        }
    }

    func sendPortingEnded(gameID: UUID, gameName: String, success: Bool, reason: PortingFailureReason?,
                                 held: Bool = false, heldForSave: Bool = false) {
        let text = PortingNotice.text(game: gameName, success: success, reason: reason, held: held, heldForSave: heldForSave)
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        content.userInfo = ["gameID": gameID.uuidString, "outcome": success ? "ready" : "failed"]
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let error = error {
                Self.log.error("Scheduling a notification failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                       didReceive response: UNNotificationResponse,
                                       withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        DispatchQueue.main.async {
            NSApp.activate(ignoringOtherApps: true)
            NotificationCenter.default.post(name: .nxLibraryPortingNoticeOpened, object: nil, userInfo: info)
        }
        completionHandler()
    }
}
