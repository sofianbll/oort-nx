#!/usr/bin/env python3
"""Exercise Steam's process matching and session ownership with synthetic observations."""
import re

from audit_probe_host import ROOT, run_host

HOST = r'''
import Foundation
@testable import OortMac
import OortLibrary

@main struct Check {
    @MainActor static func main() throws {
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
}
'''

if __name__ == "__main__":
    coordinator = (ROOT / "apps/mac/OortMac/Services/SteamPlayCoordinator.swift").read_text()
    coordinator = "@testable import OortMac\n" + coordinator.replace("SteamPlayCoordinator", "FixtureSteamPlayCoordinator")
    start = coordinator.index("        var resolved: [Int32: NativeProcessObservation]")
    end = coordinator.index("        let now = Date()", start)
    coordinator = coordinator[:start] + "        let processes = fixtureProcesses\n" + coordinator[end:]
    coordinator = coordinator.replace("    func refresh(heartbeat:", "    var fixtureProcesses: [NativeProcessObservation] = []\n\n    func refresh(heartbeat:")
    coordinator = coordinator.replace("    private func finishHandOff(", "    func finishHandOff(", 1) + HANDOFF_FIXTURE
    # The copied coordinator reaches package-level Play types, as its own module does.
    package_name = re.search(r'"SWIFT_PACKAGE_NAME"\s*:\s*"([^"]+)"', (ROOT / ".build/manifest.pif").read_text())[1]
    run_host(HOST, coordinator, package_name=package_name, environment={"OORT_HEADLESS_INPUT": "1"})
