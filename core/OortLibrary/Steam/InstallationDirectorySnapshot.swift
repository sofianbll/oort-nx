import Foundation

typealias InstallationDirectoryReader = @Sendable (URL, Int, () -> Bool) throws -> InstallationDirectorySnapshot

/// One directory-read boundary shared by library inventory and app discovery.
struct InstallationDirectorySnapshot: Sendable {
    let entries: [URL]
    let isComplete: Bool
    let observation: InstallationFileObservation

    static func read(at url: URL, maximumEntries: Int, cancelled: () -> Bool) throws -> Self {
        if cancelled() { throw CancellationError() }
        let listing = try OortSystem.listDirectory(url, atMost: min(max(0, maximumEntries), 10_000), cancelled: cancelled)
        let entries = listing.names.filter { !$0.hasPrefix(".") }.map { url.appendingPathComponent($0) }
        let observation = InstallationFileObservation(url: url, identity: listing.observation)
        try observation.verifyUnchanged()
        return Self(entries: entries, isComplete: listing.complete, observation: observation)
    }
}
