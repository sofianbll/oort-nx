import Foundation

/// Why a cloud change for one game cannot start now, in the order Oort checks it. The game's page says it under
/// Download instead of "Download unavailable": each case names what to wait for or what to do.
public enum CloudChangeWait: Equatable, Sendable {
    case gameRunning, savesInUse, libraryRefresh, appUpdate, buildOfTheseFiles, gameIcon, storageCleanup
    /// Refused for a reason with no words of its own (a connection change, an install in progress).
    case other

    public var downloadKey: String {
        switch self {
        case .gameRunning: return "Close the game to download"
        case .savesInUse: return "Saves in use. Try again in a moment"
        case .libraryRefresh: return "Wait for the library refresh"
        case .appUpdate: return "Wait for the app update"
        case .buildOfTheseFiles: return "Wait for the build of these files"
        case .gameIcon: return "Preparing the game icon…"
        case .storageCleanup: return "Wait for the storage cleanup"
        case .other: return "Download unavailable"
        }
    }
}

/// Why Settings → Cloud library cannot change now: its buttons stay dim and one line under them says what to wait for.
public enum CloudSettingsWait: Equatable, Sendable {
    case build(String), appUpdate, cloudTransfers

    public func message(context: AppLocale = L10n.context) -> String {
        switch self {
        case .build(let name):
            return L10n.format("Wait for the build of %@ to finish to change the cloud library.", [name], context: context)
        case .appUpdate: return L10n.text("Wait for the app update to finish to change the cloud library.", context: context)
        case .cloudTransfers: return L10n.text("Wait for the cloud transfers to finish to change the cloud library.", context: context)
        }
    }
}
