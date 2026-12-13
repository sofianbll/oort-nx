import Foundation

public enum AppUpdateState: Equatable {
    case hidden, developer, readOnly, idle, checking, upToDate
    case available(AppUpdate.Release)
    case readyToInstall(AppUpdate.Release)
    case downloading(Double), verifying, installing
    case failed(String), offline, outOfSpace
    /// The new version is in place but did not open by itself: the player quits and opens it. Never checked again
    /// meanwhile, since this copy would offer the version it already installed.
    case installed(version: String)
    /// This Mac's macOS (`running`) is too old for the release: nothing was downloaded, and trying again changes
    /// nothing.
    case needsNewerMacOS(version: String, minimum: String, running: String)
}

extension AppUpdate {
    /// A manual release check is safe for development/read-only copies; replacing those copies is not.
    public static func mayInstall(_ release: Release, runningVersion: String, installation: Installability) -> Bool {
        installation == .ok && isNewer(release.version, than: runningVersion)
    }
}
