#!/usr/bin/env python3
"""A locked profile is not opened from the picker before its code is accepted."""
from pathlib import Path

from audit_probe_host import run_host

ROOT = Path(__file__).resolve().parents[4]
PROFILES = ROOT / "apps/mac/OortMac/Views/Shell/AppShellView+Profiles.swift"
# The picker keeps these decisions in the view's @State: the probe compiles the shipped declarations in a plain host.
DECISIONS = (
    "    func closeProfile()",
    "    func chooseProfile(",
    "    private var profileRunningGames:",
    "    private func profileSwitchBlocked()",
    "    private func requestProfile(",
    "    private func verifiedProfile(",
    "    private func confirmProfileChange(",
    "    private func cancelProfileChange()",
    "    private func finishProfileChange(",
)


def declaration(signature):
    source = PROFILES.read_text(encoding="utf-8")
    start = source.index(signature)
    depth, end = 1, source.index("{", start) + 1
    while depth:
        depth += (source[end] == "{") - (source[end] == "}")
        end += 1
    return source[start:end]


HOST = r'''
import AppKit
import Foundation
@testable import OortMac
import OortLibrary
import NxnativeAdapter

@MainActor final class PickerHost {
    let profiles: LocalProfileStore
    let viewModel: AppViewModel
    let runningGames = RunningGameMonitor()
    let router = AppRouter()
    var profileFlow: ProfileFlow?
    var applied = 0

    init(profiles: LocalProfileStore, viewModel: AppViewModel) {
        self.profiles = profiles
        self.viewModel = viewModel
    }

    func applyActiveProfile() { applied += 1 }
    func accept(_ change: ProfileFlow.Change) { verifiedProfile(change) }
    func cancel() { cancelProfileChange() }

    // DECISIONS
}

@main struct Check {
    @MainActor static func main() async throws {
        assertFixtureHome()
        suppressProbeNotifications()
        let data = AppData.supportRoot
        let settings = AppSettingsStore(fileURL: data.appendingPathComponent("settings.json"))
        settings.settings.checkEngineAtLaunch = false
        settings.settings.refreshLibraryAtLaunch = false
        AppData.preferences.set(true, forKey: AppViewModel.StorageKeys.setupCompleted)
        AppData.preferences.set(data.appendingPathComponent("Apps").path, forKey: AppViewModel.StorageKeys.savedLibraryFolder)
        let profiles = LocalProfileStore(directory: data, settings: settings.settings, name: "Alex")
        let alex = profiles.active!
        var sam = LocalProfile(name: "Sam", look: alex.look)
        precondition(sam.setPIN("1234") && profiles.update(sam), "The locked fixture profile must be saved")
        let kim = LocalProfile(name: "Kim", look: alex.look)
        precondition(profiles.update(kim), "The open fixture profile must be saved")
        let viewModel = AppViewModel(settingsStore: settings, catalog: .init(),
                                     repository: .init(store: .init(directory: data)), localProfiles: profiles)
        let host = PickerHost(profiles: profiles, viewModel: viewModel)

        // Without the code gate, choosing a locked profile in the picker opens it with no code.
        host.profileFlow = ProfileFlow(page: .picker)
        host.chooseProfile(sam.id)
        precondition(profiles.active?.id == alex.id && host.applied == 0,
                     "A locked profile became active before its code was accepted")
        precondition(host.profileFlow?.change?.step == .unlock && host.profileFlow?.change?.target.id == sam.id,
                     "Choosing a locked profile must ask for its code")

        // Without the pending-change match, a late answer for another profile opens the one waiting for its code.
        host.accept(ProfileFlow.Change(target: kim, startsGuest: false, step: .unlock))
        precondition(profiles.active?.id == alex.id && host.profileFlow?.change?.target.id == sam.id,
                     "An answer for another profile must not open the profile waiting for its code")

        host.cancel()
        precondition(host.profileFlow?.change == nil && profiles.active?.id == alex.id,
                     "A cancelled code request must leave the active profile unchanged")

        // The accepted code is the only way in: the same request then opens the profile.
        host.chooseProfile(sam.id)
        host.accept(host.profileFlow!.change!)
        precondition(profiles.active?.id == sam.id && host.applied == 1 && host.profileFlow == nil,
                     "The accepted code must open the locked profile and close the picker")

        // Without the startup condition, the locked profile that was active at launch opens with no code.
        host.profileFlow = ProfileFlow(page: .picker, atStartup: true)
        host.chooseProfile(sam.id)
        precondition(host.profileFlow?.change?.step == .unlock && host.applied == 1,
                     "At startup, even the profile that was active must ask for its code")
        print("Profile picker: a locked profile asks for its code, a stale answer is ignored, the code opens it")
    }
}
'''

if __name__ == "__main__":
    run_host(HOST.replace("// DECISIONS", "\n".join(declaration(signature) for signature in DECISIONS)), save_model=True)
