#!/usr/bin/env python3
"""Exercise Steam's process matching and session ownership with synthetic observations."""
import re

from audit_probe_host import ROOT, run_host

HOST = r'''
import Foundation
@testable import OortMac
import OortLibrary

@main struct Check {
    @MainActor static func main() async throws {
        assertFixtureHome()
        let data = AppData.supportRoot
        let root = data.appendingPathComponent("fake-steam")
        let gameURL = root.appendingPathComponent("Fixture.app")
        let executable = gameURL.appendingPathComponent("Contents/MacOS/Game")
        let app = try JSONDecoder().decode(CatalogNativeApplication.self, from: JSONSerialization.data(withJSONObject: [
            "url": gameURL.absoluteString, "executableURL": executable.absoluteString, "name": "Fixture",
            "architectures": ["arm64"], "isDeclaredGame": true,
        ]))
        var record = SteamCatalogGame(appID: 440, name: "Fixture")
        record.installations = [.init(libraryURL: root, contentURL: root, applications: [app], availability: .available)]
        let game = CatalogGame(steam: record)
        let on = CatalogSourceConfiguration(integration: .steam, isEnabled: true, rootURL: root)
        let off = CatalogSourceConfiguration(integration: .steam, isEnabled: false, rootURL: root)
        let store = PlaySessionStore()
        let coordinator = FixtureSteamPlayCoordinator()
        coordinator.start(sessions: store, settings: .init(fileURL: data.appendingPathComponent("settings.json")))
        defer { coordinator.stop() }
        coordinator.setGames([game], sources: [on])
        coordinator.fixtureProcesses = [.init(pid: 999_999, bundleURL: gameURL, executableURL: executable)]
        coordinator.refresh()
        precondition(store.isRunning(gameID: game.id))
        coordinator.setGames([game], sources: [off])
        precondition(store.isRunning(gameID: game.id), "An existing session should not be ended by disabling the source")
        coordinator.fixtureProcesses = []
        coordinator.refresh()
        precondition(!store.isRunning(gameID: game.id) && store.sessions.count == 1)
        coordinator.fixtureProcesses = [.init(pid: 999_998, bundleURL: gameURL, executableURL: executable)]
        coordinator.refresh()
        guard !store.isRunning(gameID: game.id), store.sessions.count == 1 else {
            fputs("A disabled Steam source starts another session for a known game\n", stderr)
            exit(1)
        }
        print("Disabling Steam closes finished sessions but does not track another launch")

        let a = UUID(), b = UUID()
        @MainActor func sessionOwner(accepted: Bool, retries: Bool = false) -> UUID? {
            let store = PlaySessionStore(fileURL: data.appendingPathComponent("\(UUID()).json"),
                                         now: { Date(timeIntervalSince1970: 1_600_000_000) })
            let coordinator = FixtureSteamPlayCoordinator()
            coordinator.start(sessions: store, settings: .init(fileURL: data.appendingPathComponent("settings.json")))
            defer { coordinator.stop() }
            coordinator.setGames([game], sources: [on])

            store.profileID = a
            let generation = coordinator.fixtureSubmittedHandOff(game.id, appID: record.appID)
            coordinator.cancel(game)
            precondition(coordinator.phase(of: game) == .idle, "Cancelling must stop the initial wait")
            if retries {
                store.profileID = b
                _ = coordinator.fixtureSubmittedHandOff(game.id, appID: record.appID)
            }
            coordinator.finishHandOff(game.id, accepted: accepted, generation: generation)
            // Observe with a different profile active from the most recent Play.
            store.profileID = retries ? a : b
            coordinator.fixtureProcesses = [
                NativeProcessObservation(pid: 999_999, bundleURL: gameURL, executableURL: executable).canonical(),
            ]
            coordinator.refresh()
            precondition(store.isRunning(gameID: game.id), "The synthetic game process must start a session")
            for profile in [a, b] {
                store.profileID = profile
                if let session = store.sessions.first { return session.profileID }
            }
            return nil
        }

        // Clearing the owner on cancel would credit another player when Steam does open the game.
        precondition(sessionOwner(accepted: true) == a, "A sent request keeps its owner after cancel if accepted")
        // Clearing the owner unconditionally on a stale refusal would credit the active profile instead of the retry.
        precondition(sessionOwner(accepted: false, retries: true) == b, "A stale refusal must preserve the newer request's owner")
        // Ignoring a stale refusal would credit the first player for the next launch directly from Steam.
        precondition(sessionOwner(accepted: false) == b, "After a late refusal, an external launch belongs to the active profile")
        print("Late Steam hand-offs leave play time with the right profile")

        // Play itself, up to the reservation, needs a real bundle and a recognized game.
        try FileManager.default.createDirectory(at: executable.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: executable)
        try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": "test.steam.fixture", "CFBundleExecutable": "Game",
        ], format: .xml, options: 0).write(to: gameURL.appendingPathComponent("Contents/Info.plist"))
        record.hasBeenRecognized = true
        let playable = CatalogGame(steam: record)

        /// The profile credited when `a` cancels while the hand-off is being reserved, then the game opens from Steam.
        @MainActor func ownerAfterCancelledReservation(retries: Bool = false) async throws -> UUID? {
            let store = PlaySessionStore(fileURL: data.appendingPathComponent("\(UUID()).json"),
                                         now: { Date(timeIntervalSince1970: 1_600_000_000) })
            let coordinator = FixtureSteamPlayCoordinator()
            coordinator.start(sessions: store, settings: .init(fileURL: data.appendingPathComponent("settings.json")))
            defer { coordinator.stop() }
            coordinator.setGames([playable], sources: [on])
            let engine = PlayEngine([coordinator], directory: data.appendingPathComponent("requests-\(UUID())"))

            store.profileID = a
            var refused = false
            let receipt = engine.play(PlayTarget(game: playable, sourceEnabled: true),
                                      profile: PlayProfile(id: a, isGuest: false, blocksPlay: false),
                                      request: RequestID(UUID())) { fact in
                if fact.event == .result(.refused(.notStarted)) { refused = true }
            }
            precondition(receipt.admission == .accepted(.pending), "Play must reach the hand-off wait")
            coordinator.launchCoverPrepared(for: playable.id)
            // The main actor resumes here before the reservation's answer, which comes from another task.
            while !coordinator.fixtureIsReserving(playable.id) { await Task.yield() }
            coordinator.cancel(playable)
            precondition(coordinator.phase(of: playable) == .idle, "Cancelling must stop the wait")
            if retries {
                store.profileID = b
                _ = coordinator.fixtureSubmittedHandOff(playable.id, appID: record.appID)
            }
            for _ in 0..<1_000 where !refused { try await Task.sleep(nanoseconds: 10_000_000) }
            precondition(refused, "The cancelled request must end as not started")

            store.profileID = retries ? a : b
            coordinator.fixtureProcesses = [
                NativeProcessObservation(pid: 999_999, bundleURL: gameURL, executableURL: executable).canonical(),
            ]
            coordinator.refresh()
            precondition(store.isRunning(gameID: playable.id), "The synthetic game process must start a session")
            for profile in [a, b] {
                store.profileID = profile
                if let session = store.sessions.first { return session.profileID }
            }
            return nil
        }

        // Clearing the owner whatever the state would credit the active profile instead of the retry.
        let retried = try await ownerAfterCancelledReservation(retries: true)
        precondition(retried == b, "A cancelled reservation must preserve the newer request's owner")
        // Nothing was sent: keeping the owner would credit the first player for the next launch directly from Steam.
        guard try await ownerAfterCancelledReservation() == b else {
            fputs("A Play cancelled during its reservation still owns the next launch from Steam\n", stderr)
            exit(1)
        }
        print("A Play cancelled during its reservation leaves the next launch to the active profile")
    }
}
'''

HANDOFF_FIXTURE = r'''
extension FixtureSteamPlayCoordinator {
    // shortcut: start at a submitted hand-off; use a native-launch fixture to test delivery itself.
    func fixtureSubmittedHandOff(_ id: UUID, appID: UInt32) -> Int {
        precondition(pendingHandOff == nil)
        var state = states[id] ?? SteamPlayState()
        guard case .handOff(_, let generation) = state.requestPlay(
            target: .steam(appID: appID), clientAvailable: true, now: Date(timeIntervalSince1970: 1_600_000_000)
        ) else { preconditionFailure("The fixture must enter the hand-off wait") }
        states[id] = state
        sessions?.expectStart(gameID: id)
        return generation
    }

    func fixtureIsReserving(_ id: UUID) -> Bool { playGestures[id]?.hasSubmitted == true }
}
'''


def swap(source, pattern, replacement):
    """Replace the one place `pattern` matches: a probe that misses it could reach the player's Steam."""
    source, count = re.subn(pattern, lambda _: replacement, source, flags=re.S)
    if count != 1:
        raise SystemExit(f"Expected one match for {pattern!r}, found {count}")
    return source


if __name__ == "__main__":
    coordinator = (ROOT / "apps/mac/OortMac/Services/SteamPlayCoordinator.swift").read_text()
    coordinator = "@testable import OortMac\n" + coordinator.replace("SteamPlayCoordinator", "FixtureSteamPlayCoordinator")
    start = coordinator.index("        var resolved: [Int32: NativeProcessObservation]")
    end = coordinator.index("        let now = Date()", start)
    coordinator = coordinator[:start] + "        let processes = fixtureProcesses\n" + coordinator[end:]
    coordinator = coordinator.replace("    func refresh(heartbeat:", "    var fixtureProcesses: [NativeProcessObservation] = []\n\n    func refresh(heartbeat:")
    coordinator = coordinator.replace("    private func finishHandOff(", "    func finishHandOff(", 1) + HANDOFF_FIXTURE
    # No probe looks for the player's Steam or sends it anything.
    coordinator = swap(coordinator, r"static var steamClientURL: URL\? \{.*?\n    \}",
                       'static var steamClientURL: URL? { AppData.supportRoot.appendingPathComponent("Steam.app") }')
    coordinator = swap(coordinator, r"NSWorkspace\.shared\.open\(\[url\], withApplicationAt: client, configuration: configuration\) \{.*?\n {20}\}",
                       r'preconditionFailure("A cancelled request must not send \(url) to \(client)")')
    # The copied coordinator reaches package-level Play types, as its own module does.
    package_name = re.search(r'"SWIFT_PACKAGE_NAME"\s*:\s*"([^"]+)"', (ROOT / ".build/manifest.pif").read_text())[1]
    run_host(HOST, coordinator, package_name=package_name, environment={"OORT_HEADLESS_INPUT": "1"})
