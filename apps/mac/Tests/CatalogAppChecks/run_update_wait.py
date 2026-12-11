#!/usr/bin/env python3
"""Check the real update coordinator against an offline, synthetic release bundle."""
import os
from pathlib import Path
import plistlib
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[4]
import sys  # noqa: E402
sys.path.insert(0, str(ROOT / "scripts"))
import names  # noqa: E402  architecture/names.json
import probe_start  # noqa: E402  every probe that links the core starts in ProbeStart.swift
BIN = ROOT / ".build/debug"
HOST = r'''
import AppKit
import Combine
import OortLibrary

enum SeleneConfirmButton { case confirm, cancel }
enum AppDelegate { @MainActor static var relaunchScheduled = false }

@main struct UpdateWaitProbe {
    @MainActor static func main() async throws {
        let scratch = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let folder = scratch.appendingPathComponent("Update")
        let staged = folder.appendingPathComponent("unpacked/Oort NX.app")
        let zip = folder.appendingPathComponent("Oort-NX-9.0.0.zip")
        try FileManager.default.createDirectory(at: staged, withIntermediateDirectories: true)
        try Data("verified fixture".utf8).write(to: zip)
        let release = AppUpdate.parseRelease(Data("""
        {"tag_name":"v9.0.0","assets":[{"name":"Oort-NX-9.0.0.zip","size":16,
          "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v9.0.0/Oort-NX-9.0.0.zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8))!
        let updater = AppUpdater()
        precondition(updater.installation == .ok)
        updater.blockedReason = { "Fixture game is running" }
        updater.acquireInstallLease = { fatalError("The game is running; do not acquire a lease") }
        updater.install(staged: staged, folder: folder, release: release)
        guard FileManager.default.fileExists(atPath: zip.path) else {
            fputs("FAIL: a game blocked installation and the verified archive was deleted.\n", stderr)
            exit(1)
        }
        precondition(updater.state == .readyToInstall(release) && updater.canInstallRelease)
        updater.checkNow()
        precondition(updater.state == .readyToInstall(release))
        updater.confirmDialog() // Still blocked. No download, verification or swap.
        precondition(FileManager.default.fileExists(atPath: zip.path))
        updater.blockedReason = { nil }
        updater.acquireInstallLease = { nil } // Another operation wins the lease.
        updater.install(staged: staged, folder: folder, release: release)
        precondition(updater.state == .readyToInstall(release))
        precondition(FileManager.default.fileExists(atPath: zip.path))
        updater.acquireInstallLease = { fatalError("A changed archive must not reach installation") }
        updater.confirmDialog()
        precondition(updater.state == .verifying, "retry uses the existing archive, not a new download")
        // The changed archive fails verification off the main actor: wait for that state, up to 20 s on a slow runner.
        let failedBy = ContinuousClock.now + .seconds(20)
        while ContinuousClock.now < failedBy {
            if case .failed = updater.state { break }
            try await Task.sleep(for: .milliseconds(10))
        }
        guard case .failed = updater.state else {
            fputs("FAIL: verification of the changed archive did not fail within 20 s, state: \(updater.state)\n", stderr)
            exit(1)
        }
        precondition(!FileManager.default.fileExists(atPath: zip.path))
        // The release needs a macOS no Mac has: refused when Update is pressed, with nothing downloaded and no Retry.
        let tooNew = AppUpdate.parseRelease(Data("""
        {"tag_name":"v9.0.0","body":"Notes.\\n<!-- nxlibrary-requires xcode=27.1 engine=abc macos=9999 -->",
          "assets":[{"name":"Oort-NX-9.0.0.zip","size":16,
          "browser_download_url":"https://github.com/Bium23/NxLibrary/releases/download/v9.0.0/Oort-NX-9.0.0.zip",
          "digest":"sha256:0000000000000000000000000000000000000000000000000000000000000000"}]}
        """.utf8))!
        updater.state = .available(tooNew)
        updater.offerFocus = .cancel // Pressed with the pointer on an offer that opened by itself.
        precondition(updater.canInstallRelease)
        updater.confirmDialog()
        let refusal = updater.state
        guard case .needsNewerMacOS(version: "9.0.0", minimum: "9999", running: let running) = refusal, !running.isEmpty,
              !updater.dialogHasSecondaryButton else {
            fputs("FAIL: a macOS too old is shown as a failure with Retry: \(updater.state)\n", stderr)
            exit(1)
        }
        precondition(updater.isCheckPresented && updater.offerFocus == .confirm, "OK is the only answer and has the focus")
        precondition(!FileManager.default.fileExists(atPath: folder.path), "nothing is downloaded")
        updater.confirmDialog()
        precondition(!updater.isCheckPresented && updater.state == refusal, "OK closes the dialog and starts nothing")
        print("Verified update survives a running game and lease contention; retry rejects a changed ZIP; "
              + "a macOS too old downloads nothing: PASS")
    }
}
'''

with tempfile.TemporaryDirectory(prefix="oort-update-wait-") as path:
    scratch = Path(path).resolve()
    app = scratch / "Fixture.app/Contents"
    executable = app / "MacOS/probe"
    executable.parent.mkdir(parents=True)
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleIdentifier": "invalid.oort.update-fixture",
        "CFBundleExecutable": "probe", "CFBundlePackageType": "APPL",
        "CFBundleShortVersionString": "1.0.0", "NXLibraryRelease": True,
    }))
    main = scratch / "Probe.swift"
    main.write_text(HOST)
    updater = scratch / "AppUpdater.swift"
    # Expose only the already-verified boundary in this test copy.
    source = (ROOT / "apps/mac/OortMac/Services/AppUpdater.swift").read_text()
    updater.write_text(source.replace("private func install(staged:", "func install(staged:")
                       .replace("@Published private(set) var state: State", "@Published var state: State")
                       .replace('AppData.supportRoot.appendingPathComponent("Temp/Update")',
                                'URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Update")'))
    env = dict(os.environ, HOME=str(scratch), CFFIXED_USER_HOME=str(scratch), PACKAGE_RESOURCE_BUNDLE_PATH=str(BIN))
    subprocess.run(["xcrun", "swiftc", "-j", "1", "-parse-as-library", "-I", str(BIN),
                    str(main), str(updater), str(ROOT / "apps/mac/OortMac/Services/AppUpdate+Install.swift"),
                    *probe_start.core(BIN),
                    "-o", str(executable)], cwd=ROOT, env=env, check=True)
    subprocess.run([str(executable), str(scratch)], cwd=scratch, env=env, check=True, timeout=30)
